package local.udocker.painel;

import android.app.Activity;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.webkit.JavascriptInterface;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Toast;

/** App "udocker": abre o painel do Debian (http://127.0.0.1:8090) em tela cheia. */
public class MainActivity extends Activity {
    static final String URL = "http://127.0.0.1:8090/";
    static final String PERM = "com.termux.permission.RUN_COMMAND";
    static final String TERMUX_HOME = "/data/data/com.termux/files/home";

    WebView web;
    boolean offline = false;
    final Handler h = new Handler(Looper.getMainLooper());

    @Override
    protected void onCreate(Bundle b) {
        super.onCreate(b);
        getWindow().setStatusBarColor(Color.parseColor("#0d1b2e"));
        getWindow().setNavigationBarColor(Color.parseColor("#1d1f24"));

        web = new WebView(this);
        web.setBackgroundColor(Color.parseColor("#17191d"));
        WebSettings s = web.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setDatabaseEnabled(true);
        s.setSupportMultipleWindows(false);
        s.setBuiltInZoomControls(false);
        s.setTextZoom(100);
        s.setUserAgentString(s.getUserAgentString() + " udocker-app/1.0");
        web.addJavascriptInterface(new Ponte(), "App");
        web.setWebChromeClient(new WebChromeClient());   // libera alert/confirm
        web.setWebViewClient(new WebViewClient() {
            @Override
            public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest r) {
                Uri u = r.getUrl();
                boolean painel = "127.0.0.1".equals(u.getHost()) && u.getPort() == 8090;
                if (painel) return false;
                // portas de containers e links externos abrem no navegador
                try { startActivity(new Intent(Intent.ACTION_VIEW, u)); } catch (Exception ignored) { }
                return true;
            }

            @Override
            public void onReceivedError(WebView v, WebResourceRequest r, WebResourceError e) {
                if (r.isForMainFrame()) mostrarOffline();
            }

            @Override
            public void onPageFinished(WebView v, String url) {
                if (url.startsWith("http")) offline = false;
            }
        });
        // Android 15+ desenha de borda a borda: afasta o conteúdo das barras do sistema e do teclado
        android.widget.FrameLayout raiz = new android.widget.FrameLayout(this);
        raiz.setBackgroundColor(Color.parseColor("#0d1b2e"));
        raiz.addView(web);
        raiz.setOnApplyWindowInsetsListener((v, ins) -> {
            android.graphics.Insets b2 = ins.getInsets(android.view.WindowInsets.Type.systemBars()
                    | android.view.WindowInsets.Type.displayCutout());
            android.graphics.Insets ime = ins.getInsets(android.view.WindowInsets.Type.ime());
            v.setPadding(b2.left, b2.top, b2.right, Math.max(b2.bottom, ime.bottom));
            return android.view.WindowInsets.CONSUMED;
        });
        setContentView(raiz);

        if (checkSelfPermission(PERM) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[]{PERM}, 1);
        }
        if (b != null) web.restoreState(b); else web.loadUrl(URL);
    }

    void mostrarOffline() {
        offline = true;
        String html = "<!DOCTYPE html><html><head><meta name='viewport' content='width=device-width,initial-scale=1'>"
            + "<style>body{margin:0;height:100vh;display:flex;align-items:center;justify-content:center;background:#17191d;color:#e8eaed;font-family:sans-serif;text-align:center}"
            + ".c{max-width:420px;padding:24px}h1{font-weight:500;font-size:22px;margin:18px 0 8px}p{color:#9aa1ac;line-height:1.5}"
            + "button{border:0;border-radius:8px;background:#1d63ed;color:#fff;font-size:16px;font-weight:500;padding:14px 26px;margin-top:18px}"
            + ".d{width:10px;height:10px;border-radius:50%;background:#f0565c;display:inline-block;margin-right:6px}"
            + "svg{width:64px;height:64px;stroke:#5b93ff;fill:none;stroke-width:1.6;stroke-linejoin:round}</style></head><body><div class='c'>"
            + "<svg viewBox='0 0 24 24'><path d='M21 8 12 3 3 8v8l9 5 9-5z'/><path d='m3 8 9 5 9-5M12 13v8'/></svg>"
            + "<h1><span class='d'></span>Engine stopped</h1><p>O Debian está desligado, então o painel dos containers não está no ar.</p>"
            + "<button id='b' onclick=\"this.textContent='Ligando…';this.disabled=true;App.ligar()\">Ligar Debian</button>"
            + "<p style='font-size:13px;margin-top:22px'>Tentando reconectar automaticamente…</p></div></body></html>";
        web.loadDataWithBaseURL("about:blank", html, "text/html", "utf-8", null);
        tentarDeNovo();
    }

    void tentarDeNovo() {
        h.postDelayed(() -> {
            if (!offline) return;
            new Thread(() -> {
                boolean ok;
                try {
                    java.net.HttpURLConnection c = (java.net.HttpURLConnection) new java.net.URL(URL + "api/sistema").openConnection();
                    c.setConnectTimeout(1500); c.setReadTimeout(3000);
                    ok = c.getResponseCode() == 200; c.disconnect();
                } catch (Exception e) { ok = false; }
                final boolean voltou = ok;
                h.post(() -> { if (voltou && offline) { offline = false; web.loadUrl(URL); } else tentarDeNovo(); });
            }).start();
        }, 3000);
    }

    void rodarNoTermux(String script) {
        if (checkSelfPermission(PERM) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[]{PERM}, 1);
            Toast.makeText(this, "Permita que o udocker execute comandos no Termux", Toast.LENGTH_LONG).show();
            return;
        }
        Intent i = new Intent("com.termux.RUN_COMMAND");
        i.setClassName("com.termux", "com.termux.app.RunCommandService");
        i.putExtra("com.termux.RUN_COMMAND_PATH", TERMUX_HOME + "/bin/" + script);
        i.putExtra("com.termux.RUN_COMMAND_WORKDIR", TERMUX_HOME);
        i.putExtra("com.termux.RUN_COMMAND_BACKGROUND", true);
        try {
            startService(i);
        } catch (Exception e) {
            Toast.makeText(this, "Não consegui falar com o Termux: " + e.getMessage(), Toast.LENGTH_LONG).show();
        }
    }

    class Ponte {
        @JavascriptInterface public void ligar() { h.post(() -> rodarNoTermux("debian-ligar.sh")); }
        @JavascriptInterface public void desligar() {
            h.post(() -> { rodarNoTermux("debian-desligar.sh"); h.postDelayed(MainActivity.this::mostrarOffline, 2500); });
        }
        @JavascriptInterface public String versao() { return "1.0"; }
    }

    @Override
    public void onBackPressed() {
        if (!offline && web.canGoBack()) web.goBack();
        else moveTaskToBack(true);
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (offline) tentarDeNovo();
    }

    @Override
    protected void onSaveInstanceState(Bundle o) {
        super.onSaveInstanceState(o);
        web.saveState(o);
    }
}
