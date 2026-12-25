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
        "Cameras","ShotTypes","Takes","Drafts","Settings","Attributes"};
    private final Context context;

    TakeStore(Context context) {
        super(context,"finaltake.db",null,4,db -> {
            throw new android.database.sqlite.SQLiteException("Database damaged");
        });
        this.context=context;
    }
    @Override public void onConfigure(SQLiteDatabase db) {
        db.setForeignKeyConstraintsEnabled(true);
    }
    @Override public void onCreate(SQLiteDatabase db) { runScript(db,"schema.sql"); }
    private void runScript(SQLiteDatabase db,String file){
        try (BufferedReader in=new BufferedReader(new InputStreamReader(
                context.getAssets().open(file),"UTF-8"))) {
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
        if(oldVersion==3 && newVersion==4){runScript(db,"upgrade4.sql"); check(db); return;}
        if(newVersion!=4 || (oldVersion!=1 && oldVersion!=2))throw new IllegalStateException();
        if(oldVersion==2){
            for(String i:"scene visit type camera location draft history".split(" "))db.execSQL("DROP INDEX IF EXISTS idx_"+i);
            for(String t:TABLES)if(!t.equals("Attributes"))db.execSQL("ALTER TABLE "+t+" RENAME TO prior_"+t);
            db.execSQL("ALTER TABLE BackupHistory RENAME TO prior_BackupHistory");
        }
        onCreate(db);
        if(oldVersion==2)db.execSQL("INSERT INTO BackupHistory SELECT * FROM prior_BackupHistory");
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
            int n=c.getColumnCount()-(table.endsWith("Settings")?1:0);
            while(c.moveToNext()){
                JSONArray row=new JSONArray();
                for(int i=0;i<n;i++){
                    if(c.isNull(i)) row.put(JSONObject.NULL);
                    else if(c.getType(i)==Cursor.FIELD_TYPE_INTEGER) row.put(c.getLong(i));
                    else if(c.getType(i)==Cursor.FIELD_TYPE_FLOAT)row.put(c.getDouble(i));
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
                check(db);
                result.put("verified",true);
                if(rev==0 && prior(db)){
                    JSONObject old=new JSONObject();
                    for(String t:TABLES)if(!t.equals("Attributes"))old.put(t,rows(db,"prior_"+t));
                    if(old.getJSONArray("Settings").length()==1)result.put("v2",old);
                    else for(String t:TABLES)if(old.has(t)&&old.getJSONArray(t).length()!=0)throw new IllegalStateException();
                }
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
                    else if(row.get(j) instanceof Double)insert.bindDouble(j+1,row.getDouble(j));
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
                    if(prior(db)){
                        for(int i=TABLES.length-2;i>=0;i--)db.execSQL("DROP TABLE prior_"+TABLES[i]);
                        db.execSQL("DROP TABLE prior_BackupHistory");
                    }
                    if(!patch.isNull("history")){
                        db.execSQL("DELETE FROM BackupHistory");
                        apply(db,"BackupHistory",patch.getJSONArray("history"),new JSONArray(),0);
                    }
                    if(legacy(db)){
                        db.execSQL("DROP TABLE records");
                        db.execSQL("DROP TABLE state");
                    }
                }
                String event=rev==0?"migration":full?"restore":patch.optBoolean("backup")?"backup_saved":null;
                if(event!=null)db.execSQL("INSERT INTO BackupHistory(event_ms,event) VALUES(?,?)",
                    new Object[]{System.currentTimeMillis(),event});
                if(full)check(db);
                db.setTransactionSuccessful();
            }finally{db.endTransaction();}
            return true;
        }catch(Exception e){Log.e("FinalTake","Transaction failed: "+e.getClass().getSimpleName());return false;}
    }

    private boolean prior(SQLiteDatabase db){
        return scalar(db,"SELECT COUNT(*) FROM sqlite_master WHERE name='prior_Settings'")==1;
    }
    private void check(SQLiteDatabase db){
        try(Cursor c=db.rawQuery("PRAGMA quick_check",null)){
            if(!c.moveToFirst()||!"ok".equals(c.getString(0)))throw new IllegalStateException();
        }
        try(Cursor c=db.rawQuery("PRAGMA foreign_key_check",null)){
            if(c.moveToFirst())throw new IllegalStateException();
        }
    }
    private List<String> schema(SQLiteDatabase db){
        List<String> defs=new ArrayList<>();
        try(Cursor c=db.rawQuery("SELECT sql FROM sqlite_master WHERE name NOT GLOB 'sqlite_*' AND name!='android_metadata' ORDER BY name",null)){
            while(c.moveToNext())defs.add(c.getString(0));
        }
        return defs;
    }
    @JavascriptInterface public synchronized String inspectBackup(String encoded){
        File tmp=null;
        try{
            tmp=File.createTempFile("restore",".db",context.getCacheDir());
            try(OutputStream out=new FileOutputStream(tmp)){out.write(android.util.Base64.decode(encoded,0));}
            try(SQLiteDatabase db=SQLiteDatabase.openDatabase(tmp.getPath(),null,SQLiteDatabase.OPEN_READONLY)){
                List<String> expected=schema(getWritableDatabase());
                if(db.getVersion()==3){
                    expected.remove("CREATE UNIQUE INDEX completed_clip ON Takes(day_id,camera_id,card_number,clip_number) WHERE card_number<>'' AND clip_number<>''");
                    for(int i=0;i<expected.size();i++)if(expected.get(i).startsWith("CREATE TABLE Takes("))
                        expected.set(i,expected.get(i).replace("UNIQUE(day_id,position),","UNIQUE(day_id,position), UNIQUE(day_id,camera_id,card_number,clip_number),"));
                }else if(db.getVersion()!=4)return null;
                if(!schema(db).equals(expected))return null;
                check(db);
                JSONObject result=new JSONObject().put("verified",true).put("revision",revision(db));
                for(String t:TABLES)result.put(t,rows(db,t));
                return result.put("history",rows(db,"BackupHistory")).toString();
            }
        }catch(Exception e){return null;}
        finally{if(tmp!=null)SQLiteDatabase.deleteDatabase(tmp);}
    }
    public synchronized void exportDatabase(android.net.Uri uri)throws Exception{
        File tmp=File.createTempFile("backup",".db",context.getCacheDir());
        try{
            SQLiteDatabase src=getWritableDatabase();
            try(SQLiteDatabase dst=SQLiteDatabase.openOrCreateDatabase(tmp,null)){
                dst.disableWriteAheadLogging();
                onConfigure(dst);
                src.beginTransaction();
                try{
                    long rev=revision(src);
                    if(rev<=0)throw new IllegalStateException();
                    dst.beginTransaction();
                    try{
                        onCreate(dst);
                        dst.setVersion(4);
                        List<String> list=new ArrayList<>(Arrays.asList(TABLES));
                        list.add("BackupHistory");
                        for(String t:list){
                            JSONArray data=rows(src,t);
                            apply(dst,t,data,new JSONArray(),rev);
                            if(!byId(data).equals(byId(rows(dst,t))))throw new IllegalStateException();
                        }
                        check(dst);
                        dst.setTransactionSuccessful();
                    }finally{dst.endTransaction();}
                    src.setTransactionSuccessful();
                }finally{src.endTransaction();}
            }
            if(tmp.length()>33554432)throw new IOException();
            try(InputStream in=new FileInputStream(tmp);OutputStream out=context.getContentResolver().openOutputStream(uri,"wt")){
                byte[] buf=new byte[32768];
                int n;
                while((n=in.read(buf))!=-1)out.write(buf,0,n);
            }
        }finally{SQLiteDatabase.deleteDatabase(tmp);}
    }
}
