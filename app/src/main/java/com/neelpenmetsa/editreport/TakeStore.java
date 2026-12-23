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

// Only the two methods annotated below are accessible to the bundled WebView.
public final class TakeStore extends SQLiteOpenHelper {
    TakeStore(Context context) {
        // Never use Android's delete-and-recreate recovery for shooting data.
        super(context, "finaltake.db", null, 1,
            database -> { throw new android.database.sqlite.SQLiteException("Database damaged"); });
    }

    @Override public void onCreate(SQLiteDatabase db) {
        db.execSQL("CREATE TABLE records (path TEXT PRIMARY KEY NOT NULL, payload TEXT NOT NULL)");
        db.execSQL("CREATE TABLE state (id INTEGER PRIMARY KEY CHECK(id=1), revision INTEGER NOT NULL)");
        db.execSQL("INSERT INTO state VALUES(1,0)");
    }

    @Override public void onUpgrade(SQLiteDatabase db, int oldVersion, int newVersion) {
        throw new IllegalStateException("Unsupported FinalTake database version");
    }

    private long revision(SQLiteDatabase db) {
        try (SQLiteStatement s = db.compileStatement("SELECT revision FROM state WHERE id=1")) {
            return s.simpleQueryForLong();
        }
    }

    @JavascriptInterface public synchronized String readRows() {
        try {
            SQLiteDatabase db = getWritableDatabase();
            db.beginTransaction();
            try {
                JSONArray rows = new JSONArray();
                try (Cursor c = db.rawQuery("SELECT path,payload FROM records", null)) {
                    while (c.moveToNext()) {
                        rows.put(new JSONArray().put(c.getString(0)).put(c.getString(1)));
                    }
                }
                String result = new JSONObject().put("revision",revision(db)).put("rows",rows).toString();
                db.setTransactionSuccessful();
                return result;
            } finally { db.endTransaction(); }
        } catch (Exception e) {
            Log.e("FinalTake","Database read failed: "+e.getClass().getSimpleName());
            return null;
        }
    }

    @JavascriptInterface public synchronized boolean commitRows(String json) {
        try {
            JSONObject patch = new JSONObject(json);
            JSONArray writes = patch.getJSONArray("writes"), deletes = patch.getJSONArray("deletes");
            SQLiteDatabase db = getWritableDatabase();
            db.beginTransaction();
            try {
                long current = revision(db);
                if (current != patch.getLong("revision")) return false;
                try (SQLiteStatement put = db.compileStatement("INSERT OR REPLACE INTO records VALUES(?,?)");
                     SQLiteStatement del = db.compileStatement("DELETE FROM records WHERE path=?")) {
                    for (int i=0; i<deletes.length(); ++i) {
                        del.bindString(1,deletes.getString(i));
                        del.execute();
                    }
                    for (int i=0; i<writes.length(); ++i) {
                        JSONArray row = writes.getJSONArray(i);
                        put.bindString(1,row.getString(0));
                        put.bindString(2,row.getString(1));
                        put.execute();
                    }
                }
                if (current == 0 || patch.optBoolean("restore")) {
                    try (SQLiteStatement check = db.compileStatement("SELECT COUNT(*) FROM records")) {
                        if (check.simpleQueryForLong()!=patch.getInt("count")) return false;
                    }
                    try (SQLiteStatement read = db.compileStatement("SELECT payload FROM records WHERE path=?")) {
                        for (int i=0; i<writes.length(); ++i) {
                            JSONArray row = writes.getJSONArray(i);
                            read.bindString(1,row.getString(0));
                            if (!read.simpleQueryForString().equals(row.getString(1))) return false;
                        }
                    }
                }
                db.execSQL("UPDATE state SET revision=revision+1 WHERE id=1");
                db.setTransactionSuccessful();
            } finally { db.endTransaction(); }
            return true;
        } catch (Exception e) {
            Log.e("FinalTake","Transaction failed: "+e.getClass().getSimpleName());
            return false;
        }
    }
}
