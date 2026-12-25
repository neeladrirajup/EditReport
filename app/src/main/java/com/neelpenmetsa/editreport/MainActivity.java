package com.neelpenmetsa.editreport;
import android.app.*;
import android.content.*;
import android.net.Uri;
import android.os.Bundle;
import android.print.*;
import android.util.Base64;
import android.view.*;
import android.webkit.*;
import android.widget.Toast;
import java.io.*;

public class MainActivity extends Activity {
    private WebView web;
    private TakeStore store;
    private ValueCallback<Uri[]> picker;
    private byte[] pending;
    private boolean share;
    private String type;
    private void note(String text){Toast.makeText(this,text,Toast.LENGTH_LONG).show();}
    @Override public void onCreate(Bundle state){
        super.onCreate(state);
        web = new WebView(this);
        // Resize the viewport itself so fixed HTML bars stay inside the usable area.
        Window window = getWindow();
        android.widget.FrameLayout root = new android.widget.FrameLayout(this);
        root.setBackgroundColor(android.graphics.Color.WHITE);
        root.addView(web, -1, -1);
        if (android.os.Build.VERSION.SDK_INT >= 30) {
            window.setDecorFitsSystemWindows(false);
            root.setOnApplyWindowInsetsListener((v, insets) -> {
                android.graphics.Insets safe = insets.getInsets(WindowInsets.Type.systemBars()
                        | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
                v.setPadding(safe.left, safe.top, safe.right, safe.bottom);
                return WindowInsets.CONSUMED;
            });
        } else {
            // Legacy decor fits the bars and adjustResize handles the keyboard.
            window.setStatusBarColor(android.graphics.Color.WHITE);
            window.setNavigationBarColor(android.graphics.Color.WHITE);
            window.getDecorView().setSystemUiVisibility(View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR
                    | View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR);
        }
        setContentView(root);
        if (android.os.Build.VERSION.SDK_INT >= 30) {
            int light = WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                    | WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
            window.getInsetsController().setSystemBarsAppearance(light, light);
            root.requestApplyInsets();
        }
        WebSettings s=web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setAllowFileAccess(false);
        s.setBlockNetworkLoads(true);
        web.setWebViewClient(new WebViewClient(){
            @Override public boolean shouldOverrideUrlLoading(WebView w,WebResourceRequest request){return true;}
        });
        web.setWebChromeClient(new WebChromeClient(){
            @Override public boolean onShowFileChooser(WebView w,ValueCallback<Uri[]> cb,FileChooserParams params){
                if(picker!=null)picker.onReceiveValue(null);
                picker=cb;
                startActivityForResult(new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*").addCategory(Intent.CATEGORY_OPENABLE),1);
                return true;
            }
        });
        web.addJavascriptInterface(new Bridge(),"Device");
        store = new TakeStore(getApplicationContext());
        web.addJavascriptInterface(store,"FinalTakeDB");
        try(BufferedReader b=new BufferedReader(new InputStreamReader(getAssets().open("EditReport.html"),"UTF-8"))){
            StringBuilder page=new StringBuilder();
            String line;
            while((line=b.readLine())!=null)page.append(line).append('\n');
            web.loadDataWithBaseURL("https://editreport.invalid/",page.toString(),"text/html","utf-8",null);
        }catch(IOException err){note("Unable to open FinalTake");}
    }
    @Override protected void onDestroy(){
        if(web!=null) web.destroy();
        if(store!=null) store.close();
        super.onDestroy();
    }
    public class Bridge {
        @JavascriptInterface public void backupDatabase(String name){
            runOnUiThread(()->startActivityForResult(new Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE).setType("application/octet-stream").putExtra(Intent.EXTRA_TITLE,name),3));
        }
        @JavascriptInterface public void write(String name,String mime,String data,boolean send){
            byte[] bytes=Base64.decode(data,Base64.DEFAULT);
            runOnUiThread(()->{
                pending=bytes;type=mime;share=send;
                startActivityForResult(new Intent(Intent.ACTION_CREATE_DOCUMENT).addCategory(Intent.CATEGORY_OPENABLE).setType(type).putExtra(Intent.EXTRA_TITLE,name),2);
            });
        }
        @JavascriptInterface public void printReport(){
            runOnUiThread(()->web.postDelayed(()->{
                PrintManager mgr=(PrintManager)getSystemService(PRINT_SERVICE);
                mgr.print("FinalTake",web.createPrintDocumentAdapter("FinalTake"),new PrintAttributes.Builder().setMediaSize(PrintAttributes.MediaSize.ISO_A4.asPortrait()).build());
            },300));
        }
    }
    @Override protected void onActivityResult(int id,int result,Intent data){
        super.onActivityResult(id,result,data);
        Uri u=result==RESULT_OK && data!=null?data.getData():null;
        if(id==3 && u!=null)new Thread(()->{
            try{
                store.exportDatabase(u);
                runOnUiThread(()->{if(!isDestroyed())web.evaluateJavascript("databaseExported()",null);});
            }catch(Exception e){runOnUiThread(()->note("Could not save database. Check space and the 32 MiB limit."));}
        }).start();
        if(id==1 && picker!=null){picker.onReceiveValue(u==null?null:new Uri[]{u});picker=null;}
        if(id==2 && pending!=null){
            byte[] bytes=pending;pending=null;
            if(u==null)return;
            try(OutputStream stream=getContentResolver().openOutputStream(u,"wt")){stream.write(bytes);}
            catch(Exception err){note("Could not save file");return;}
            note("File saved");
            if(share)startActivity(Intent.createChooser(new Intent(Intent.ACTION_SEND).setType(type).putExtra(Intent.EXTRA_STREAM,u).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),"Share report"));
        }
    }
    @Override public void onBackPressed(){
        web.evaluateJavascript("(function(){if(pop.open){pop.close();return true}let b=document.querySelector('header button[aria-label=Back]');if(b){b.click();return true}if(p&&page!=='Takes'){home();return true}return false})()",v->{if("false".equals(v))moveTaskToBack(true);});
    }
}
