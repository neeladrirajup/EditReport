package com.neelpenmetsa.editreport;

import android.content.Context;
import android.database.Cursor;
import android.database.sqlite.SQLiteDatabase;
import android.database.sqlite.SQLiteOpenHelper;
import android.database.sqlite.SQLiteStatement;
import android.util.Log;
import android.webkit.JavascriptInterface;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.*;
import java.util.*;

// Identifiers are fixed here. The WebView only supplies bound data values.
public final class TakeStore extends SQLiteOpenHelper {
    private static final String[] TABLES={"Projects","ShootingDays","Locations","LocationVisits",
        "Cameras","ShotTypes","Takes","Drafts","Settings"};
    private final Context context;

    TakeStore(Context context) {
        super(context,"finaltake.db",null,2,db -> {
            throw new android.database.sqlite.SQLiteException("Database damaged");
        });
        this.context=context;
    }
    @Override public void onConfigure(SQLiteDatabase db) {
        db.setForeignKeyConstraintsEnabled(true);
    }
    @Override public void onCreate(SQLiteDatabase db) {
        try (BufferedReader in=new BufferedReader(new InputStreamReader(
                context.getAssets().open("schema.sql"),"UTF-8"))) {
            StringBuilder sql=new StringBuilder();
            String line;
            while ((line=in.readLine())!=null) sql.append(line).append('\n');
            for(String part:sql.toString().split(";")) {
                String stmt=part.trim();
                if(!stmt.isEmpty() && !stmt.startsWith("PRAGMA")) db.execSQL(stmt);
            }
        } catch(IOException e) { throw new IllegalStateException(e); }
    }
    @Override public void onUpgrade(SQLiteDatabase db,int oldVersion,int newVersion) {
        if(oldVersion!=1 || newVersion!=2) throw new IllegalStateException("Unsupported database");
        // Keep v1 tables until the first verified import commits. A crash resumes migration.
        onCreate(db);
    }
    private long scalar(SQLiteDatabase db,String sql) {
        try(SQLiteStatement s=db.compileStatement(sql)){return s.simpleQueryForLong();}
    }
    private long revision(SQLiteDatabase db) {
        return scalar(db,"SELECT COALESCE(MAX(revision),0) FROM Settings");
    }
    private boolean legacy(SQLiteDatabase db) {
        return scalar(db,"SELECT COUNT(*) FROM sqlite_master WHERE type='table' AND name='records'")==1;
    }
    private JSONArray rows(SQLiteDatabase db,String table) throws Exception {
        JSONArray result=new JSONArray();
        try(Cursor c=db.rawQuery("SELECT * FROM "+table,null)){
            int n=c.getColumnCount()-(table.equals("Settings")?1:0);
            while(c.moveToNext()){
                JSONArray row=new JSONArray();
                for(int i=0;i<n;i++){
                    if(c.isNull(i)) row.put(JSONObject.NULL);
                    else if(c.getType(i)==Cursor.FIELD_TYPE_INTEGER) row.put(c.getLong(i));
                    else row.put(c.getString(i));
                }
                result.put(row);
            }
        }
        return result;
    }
    @JavascriptInterface public synchronized String readRows() {
        try {
            SQLiteDatabase db=getWritableDatabase();
            db.beginTransaction();
            try {
                long rev=revision(db);
                JSONObject result=new JSONObject().put("revision",rev);
                if(rev==0 && legacy(db)){
                    long prior=scalar(db,"SELECT revision FROM state WHERE id=1");
                    JSONArray old=rows(db,"records");
                    if((prior==0)!=(old.length()==0)) throw new IllegalStateException();
                    if(prior>0) result.put("legacy",old);
                }
                for(String t:TABLES) result.put(t,rows(db,t));
                String json=result.toString();
                db.setTransactionSuccessful();
                return json;
            } finally {db.endTransaction();}
        } catch(Exception e){Log.e("FinalTake","Read failed: "+e.getClass().getSimpleName());return null;}
    }
    private void apply(SQLiteDatabase db,String t,JSONArray updates,JSONArray removed,long next) throws Exception {
        if(updates.length()+removed.length()==0)return;
        // Deferred references allow replacing a parent without cascading into its children.
        try(SQLiteStatement del=db.compileStatement("DELETE FROM "+t+" WHERE id=?")){
            for(int i=0;i<removed.length();i++){
                del.bindString(1,removed.getString(i));del.execute();
            }
        }
        if(updates.length()==0)return;
        int n=updates.getJSONArray(0).length();
        boolean settings=t.equals("Settings");
        String args=String.join(",",Collections.nCopies(n+(settings?1:0),"?"));
        try(SQLiteStatement insert=db.compileStatement("INSERT INTO "+t+" VALUES("+args+")")){
            for(int i=0;i<updates.length();i++){
                JSONArray row=updates.getJSONArray(i);
                if(row.length()!=n)throw new IllegalArgumentException();
                for(int j=0;j<n;j++){
                    if(row.isNull(j))insert.bindNull(j+1);
                    else if(row.get(j) instanceof Number)insert.bindLong(j+1,row.getLong(j));
                    else insert.bindString(j+1,row.getString(j));
                }
                if(settings)insert.bindLong(n+1,next);
                insert.execute();
            }
        }
    }
    private Map<String,String> byId(JSONArray data)throws Exception{
        Map<String,String> map=new HashMap<>();
        for(int i=0;i<data.length();i++){
            JSONArray row=data.getJSONArray(i);
            map.put(row.getString(0),row.toString());
        }
        return map;
    }
    @JavascriptInterface public synchronized boolean commitRows(String json){
        try{
            JSONObject patch=new JSONObject(json);
            SQLiteDatabase db=getWritableDatabase();
            db.beginTransaction();
            try{
                long rev=revision(db);
                if(rev!=patch.getLong("revision"))return false;
                boolean full=rev==0||patch.optBoolean("restore");
                for(String t:TABLES){
                    JSONObject changes=patch.getJSONObject(t);
                    JSONArray writes=changes.getJSONArray("writes");
                    apply(db,t,writes,changes.getJSONArray("remove"),rev+1);
                    if(full&&!byId(rows(db,t)).equals(byId(writes)))return false;
                }
                if(revision(db)!=rev+1)return false;
                if(full){
                    try(Cursor c=db.rawQuery("PRAGMA foreign_key_check",null)){if(c.moveToFirst())return false;}
                    if(legacy(db)){
                        db.execSQL("DROP TABLE records");
                        db.execSQL("DROP TABLE state");
                    }
                }
                String event=rev==0?"migration":full?"restore":patch.optBoolean("backup")?"backup_requested":null;
                if(event!=null)db.execSQL("INSERT INTO BackupHistory(event_ms,event) VALUES(?,?)",
                    new Object[]{System.currentTimeMillis(),event});
                db.setTransactionSuccessful();
            }finally{db.endTransaction();}
            return true;
        }catch(Exception e){Log.e("FinalTake","Transaction failed: "+e.getClass().getSimpleName());return false;}
    }
}
