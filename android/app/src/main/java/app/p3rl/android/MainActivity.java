package app.p3rl.android;

import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.app.NotificationManager;
import android.content.ComponentName;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.graphics.Color;
import android.graphics.Insets;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.Message;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.webkit.CookieManager;
import android.webkit.RenderProcessGoneDetail;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebResourceError;
import android.webkit.WebResourceRequest;
import android.webkit.WebSettings;
import android.webkit.WebView;
import android.webkit.WebViewClient;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import androidx.webkit.JavaScriptReplyProxy;
import androidx.webkit.WebViewCompat;
import androidx.webkit.WebViewFeature;
import java.util.Collections;
import java.util.Set;
import org.json.JSONException;
import org.json.JSONObject;

/** P3RL for Android: a full-screen web view of the P3RL web app, so it always runs the newest version. */
public class MainActivity extends Activity {
    static final String HOME = "https://p3rl-app.github.io/P3RL/", ORIGIN = "https://p3rl-app.github.io";
    private static final Set<String> SIGN_IN = Set.of("p3rl-f2bd4.firebaseapp.com", "accounts.google.com", "accounts.youtube.com");
    private static final int PICK = 1, ASK = 2;

    private FrameLayout root;
    private WebView web;
    private LinearLayout popup;
    private WebView popupWeb;
    private ValueCallback<Uri[]> picking;
    private JavaScriptReplyProxy asking;
    private int icon = -1;
    private Handler files;

    @Override
    protected void onCreate(Bundle state) {
        super.onCreate(state);
        HandlerThread thread = new HandlerThread("widgets");
        thread.start();
        files = new Handler(thread.getLooper());
        root = new FrameLayout(this);
        root.setBackgroundColor(Color.BLACK);
        root.setOnApplyWindowInsetsListener((v, insets) -> {
            if (Build.VERSION.SDK_INT >= 30) {
                Insets i = insets.getInsets(WindowInsets.Type.systemBars() | WindowInsets.Type.displayCutout() | WindowInsets.Type.ime());
                v.setPadding(i.left, i.top, i.right, i.bottom);
                return WindowInsets.CONSUMED;
            }
            v.setPadding(insets.getSystemWindowInsetLeft(), insets.getSystemWindowInsetTop(), insets.getSystemWindowInsetRight(), insets.getSystemWindowInsetBottom());
            return insets.consumeSystemWindowInsets();
        });
        setContentView(root);
        open();
    }

    private void open() {
        web = newWebView();
        connect();
        root.addView(web, 0, new FrameLayout.LayoutParams(-1, -1));
        web.loadUrl(HOME);
    }

    private WebView newWebView() {
        WebView w = new WebView(this);
        w.setBackgroundColor(0xFF09132E);
        WebSettings s = w.getSettings();
        s.setJavaScriptEnabled(true);
        s.setDomStorageEnabled(true);
        s.setMediaPlaybackRequiresUserGesture(false);
        s.setSupportMultipleWindows(true);
        s.setJavaScriptCanOpenWindowsAutomatically(true);
        s.setAllowFileAccess(false);
        s.setAllowContentAccess(false);
        s.setSupportZoom(false);
        s.setTextZoom(100);   // the layout has fixed places, a larger system font would push the words into each other
        s.setUserAgentString(s.getUserAgentString().replace("; wv", ""));   // Google's sign-in page doesn't open for "wv"
        CookieManager.getInstance().setAcceptThirdPartyCookies(w, true);   // the sign-in pop-up needs them
        w.setWebViewClient(new Pages());
        w.setWebChromeClient(new Windows());
        return w;
    }

    /** The site talks to the app the way it does on iPhone. Only P3RL's own address gets this, no other page and no frame. */
    private void connect() {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.WEB_MESSAGE_LISTENER) || !WebViewFeature.isFeatureSupported(WebViewFeature.DOCUMENT_START_SCRIPT)) return;
        WebViewCompat.addWebMessageListener(web, "P3App", Collections.singleton(ORIGIN), (view, message, origin, mainFrame, reply) -> {
            if (!mainFrame || message.getData() == null) return;
            try {
                JSONObject o = new JSONObject(message.getData());
                receive(o.getString("n"), o, reply);
            } catch (JSONException e) {
                // not one of ours
            }
        });
        String script = "(()=>{if(window!==top||!window.P3App)return;const to=n=>({postMessage:b=>P3App.postMessage(JSON.stringify({n,b}))});"
            + "window.webkit={messageHandlers:{p3rem:to('p3rem'),p3icon:to('p3icon'),p3wid:to('p3wid')}};"
            + "let ask=[];P3App.onmessage=e=>{N.permission=e.data;ask.forEach(f=>f(e.data));ask=[]};"
            // a reminder already comes from Android itself, also while the app is closed
            + "function N(t,o){o=o||{};if(!/^p3rl-rm-/.test(o.tag||''))to('note').postMessage({t:String(t),b:String(o.body||''),tag:String(o.tag||'')});this.close=()=>{}}"
            + "N.permission='" + permission() + "';N.requestPermission=()=>new Promise(f=>{ask.push(f);to('ask').postMessage(0)});window.Notification=N})()";
        WebViewCompat.addDocumentStartJavaScript(web, script, Collections.singleton(ORIGIN));
    }

    private void receive(String name, JSONObject o, JavaScriptReplyProxy reply) throws JSONException {
        switch (name) {
            case "p3icon":
                icon = o.getInt("b");
                break;
            case "p3wid":
                JSONObject picture = o.getJSONObject("b");
                files.post(() -> Widgets.save(getApplicationContext(), picture));
                break;
            case "p3rem":
                Reminders.set(this, o.getJSONObject("b").getJSONArray("list"));
                break;
            case "note":
                JSONObject n = o.getJSONObject("b");
                Reminders.show(this, "messages", n.getString("tag"), n.getString("t"), n.getString("b"));
                break;
            case "ask":
                if (Build.VERSION.SDK_INT >= 33 && !mayNotify()) {
                    asking = reply;
                    requestPermissions(new String[] {Manifest.permission.POST_NOTIFICATIONS}, ASK);
                } else {
                    reply.postMessage(mayNotify() ? "granted" : "denied");
                }
                break;
        }
    }

    private boolean mayNotify() {
        return getSystemService(NotificationManager.class).areNotificationsEnabled();
    }

    private String permission() {
        return mayNotify() ? "granted" : Build.VERSION.SDK_INT >= 33 ? "default" : "denied";
    }

    @Override
    public void onRequestPermissionsResult(int request, String[] names, int[] results) {
        if (request == ASK && asking != null) {
            asking.postMessage(mayNotify() ? "granted" : "denied");
            asking = null;
        }
    }

    @Override
    protected void onStart() {
        super.onStart();
        StayOn.stop(this);
    }

    @Override
    protected void onStop() {
        super.onStop();
        if (isFinishing()) return;
        if (mayNotify()) StayOn.start(this);
        changeIcon();
    }

    /** The Home Screen icon follows the theme. It changes when you leave the app, because some launchers close an app whose icon changes. */
    private void changeIcon() {
        if (icon < 0 || icon > 10) return;
        PackageManager pm = getPackageManager();
        for (int step = 0; step < 2; step++) {   // first the new one on, then the others off: there is always one
            for (int i = 0; i < 11; i++) {
                if ((i == icon) != (step == 0)) continue;
                int want = i == icon ? PackageManager.COMPONENT_ENABLED_STATE_ENABLED : PackageManager.COMPONENT_ENABLED_STATE_DISABLED;
                ComponentName name = new ComponentName(this, "app.p3rl.android.Icon" + i);
                int now = pm.getComponentEnabledSetting(name);
                boolean isOn = now == PackageManager.COMPONENT_ENABLED_STATE_ENABLED || now == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT && i == 0;
                if (isOn != (i == icon)) pm.setComponentEnabledSetting(name, want, PackageManager.DONT_KILL_APP);
            }
        }
    }

    @Override
    public void onBackPressed() {
        if (popup != null) closePopup();
        else if (web.canGoBack()) web.goBack();
        else moveTaskToBack(true);
    }

    @Override
    protected void onActivityResult(int request, int result, Intent data) {
        if (request == PICK && picking != null) {
            Uri[] picked = WebChromeClient.FileChooserParams.parseResult(result, data);
            if (result == RESULT_OK && data != null && data.getClipData() != null) {
                picked = new Uri[data.getClipData().getItemCount()];
                for (int i = 0; i < picked.length; i++) picked[i] = data.getClipData().getItemAt(i).getUri();
            }
            picking.onReceiveValue(picked);
            picking = null;
        }
    }

    @Override
    protected void onDestroy() {
        StayOn.stop(this);
        files.getLooper().quitSafely();
        closePopup();
        web.destroy();
        super.onDestroy();
    }

    private static boolean isAllowed(Uri u) {
        String url = u.toString(), host = u.getHost();
        if (url.equals("about:blank") || "blob".equals(u.getScheme())) return true;
        if (!"https".equals(u.getScheme()) || host == null) return false;
        // Google passes through its country address while signing in, for example accounts.google.co.uk.
        return host.equals("p3rl-app.github.io") || SIGN_IN.contains(host) || host.matches("accounts\\.google\\.((com|co)\\.)?[a-z]{2}");
    }

    /** Only P3RL and its sign-in pages open in here. Links the player taps to other sites open in the browser, anything else is stopped. */
    private final class Pages extends WebViewClient {
        @Override
        public boolean shouldOverrideUrlLoading(WebView view, WebResourceRequest request) {
            if (!request.isForMainFrame() || isAllowed(request.getUrl())) return false;
            String scheme = request.getUrl().getScheme();
            if (request.hasGesture() && ("https".equals(scheme) || "http".equals(scheme))) {
                try {
                    startActivity(new Intent(Intent.ACTION_VIEW, request.getUrl()).addCategory(Intent.CATEGORY_BROWSABLE));
                } catch (RuntimeException e) {
                    // no browser
                }
            }
            return true;
        }

        @Override
        public void onPageStarted(WebView view, String url, android.graphics.Bitmap icon) {
            if (view == popupWeb && popup != null) ((TextView) popup.findViewWithTag("address")).setText(Uri.parse(url).getHost());
        }

        @Override
        public void onReceivedError(WebView view, WebResourceRequest request, WebResourceError error) {
            if (view != web || !request.isForMainFrame() || isFinishing()) return;
            view.setVisibility(View.INVISIBLE);
            new AlertDialog.Builder(MainActivity.this).setMessage("P3RL can't be reached. Check your internet connection.").setCancelable(false)
                .setPositiveButton("Try again", (d, i) -> {
                    web.setVisibility(View.VISIBLE);
                    web.loadUrl(HOME);
                }).setNegativeButton("Close", (d, i) -> finish()).show();
        }

        // If Android stops the page in the background, load it again.
        @Override
        public boolean onRenderProcessGone(WebView view, RenderProcessGoneDetail detail) {
            closePopup();
            if (view == web) {
                root.removeView(web);
                web.destroy();
                open();
            }
            return true;
        }
    }

    private final class Windows extends WebChromeClient {
        /** Sign-in pop-ups open on top of the app, with the address of the page and a Close button, and close themselves when done. */
        @Override
        public boolean onCreateWindow(WebView view, boolean dialog, boolean gesture, Message result) {
            closePopup();
            popupWeb = newWebView();
            popup = new LinearLayout(MainActivity.this);
            popup.setOrientation(LinearLayout.VERTICAL);
            popup.setBackgroundColor(0xFF09132E);
            popup.setClickable(true);
            LinearLayout bar = new LinearLayout(MainActivity.this);
            bar.setGravity(Gravity.CENTER_VERTICAL);
            Button close = new Button(MainActivity.this, null, android.R.attr.borderlessButtonStyle);
            close.setText("Close");
            close.setTextColor(Color.WHITE);
            close.setOnClickListener(v -> closePopup());
            TextView address = new TextView(MainActivity.this);
            address.setTag("address");
            address.setTextColor(Color.WHITE);
            address.setSingleLine();
            address.setEllipsize(TextUtils.TruncateAt.START);   // the end of an address says whose site it is
            address.setGravity(Gravity.END);
            int gap = Math.round(16 * getResources().getDisplayMetrics().density);
            address.setPadding(gap, 0, gap, 0);
            bar.addView(close);
            bar.addView(address, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1));
            popup.addView(bar);
            popup.addView(popupWeb, new LinearLayout.LayoutParams(-1, 0, 1));
            root.addView(popup, new FrameLayout.LayoutParams(-1, -1));
            ((WebView.WebViewTransport) result.obj).setWebView(popupWeb);
            result.sendToTarget();
            return true;
        }

        @Override
        public void onCloseWindow(WebView window) {
            if (window == popupWeb) closePopup();
        }

        @Override
        public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> callback, FileChooserParams params) {
            if (picking != null) picking.onReceiveValue(null);
            picking = callback;
            try {
                Intent pick = params.createIntent();
                if (params.getMode() == FileChooserParams.MODE_OPEN_MULTIPLE) pick.putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true);
                startActivityForResult(pick, PICK);
            } catch (RuntimeException e) {
                picking = null;
                return false;
            }
            return true;
        }
    }

    private void closePopup() {
        if (popup == null) return;
        root.removeView(popup);
        popupWeb.destroy();
        popup = null;
        popupWeb = null;
    }
}
