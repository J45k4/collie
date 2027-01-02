package org.flexscript.collie;

import android.content.Context;
import android.content.MutableContextWrapper;
import android.content.pm.ApplicationInfo;
import android.graphics.Bitmap;
import android.net.Uri;
import android.os.Message;
import android.view.View;
import android.view.ViewGroup;
import android.webkit.*;
import androidx.webkit.WebViewCompat;
import androidx.webkit.WebViewFeature;
import java.net.URI;
import java.util.Locale;

/** One tab in Collie's app-private WebView profile. No bridge or external intents. */
final class BrowserPage {
    final WebView web;
    final CookieManager cookies;
    final WebStorage storage;
    final MutableContextWrapper context;
    private final LocalBrowser host;
    private final boolean emulatorTest;
    private boolean closed;
    String status = "";

    static boolean profilesAvailable() {
        try { return WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE); }
        catch (RuntimeException | LinkageError unavailable) { return false; }
    }

    BrowserPage(LocalBrowser host, Context base) {
        this.host = host;
        emulatorTest = (base.getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) != 0
            && "ranchu".equals(android.os.Build.HARDWARE);
        context = new MutableContextWrapper(base);
        if (host.slot>1 && !profilesAvailable()) throw new IllegalStateException("Separate profiles unavailable.");
        web = new WebView(context);
        // The default profile belongs to existing Collie installations. Set
        // the additional profile before using any other WebView API. An
        // unsupported or failed switch must never borrow the default jar.
        try {
            if (host.slot==1) {
                cookies=CookieManager.getInstance();
                storage=WebStorage.getInstance();
            } else {
                String name="CollieBrowser"+host.slot;
                WebViewCompat.setProfile(web,name);
                androidx.webkit.Profile profile=WebViewCompat.getProfile(web);
                if (!name.equals(profile.getName())) throw new IllegalStateException("Incorrect browser profile.");
                cookies=profile.getCookieManager();
                storage=profile.getWebStorage();
            }
        } catch (RuntimeException | LinkageError failure) {
            web.destroy();
            throw new IllegalStateException("Cannot isolate browser storage.",failure);
        }
        WebSettings settings = web.getSettings();
        settings.setAllowFileAccess(false);
        settings.setAllowContentAccess(false);
        settings.setMixedContentMode(WebSettings.MIXED_CONTENT_NEVER_ALLOW);
        settings.setGeolocationEnabled(false);
        settings.setMediaPlaybackRequiresUserGesture(true);
        settings.setSupportMultipleWindows(true);
        settings.setJavaScriptCanOpenWindowsAutomatically(false);
        settings.setDomStorageEnabled(true);
        settings.setJavaScriptEnabled(true);
        settings.setBuiltInZoomControls(true);
        settings.setDisplayZoomControls(false);
        cookies.setAcceptThirdPartyCookies(web, false);
        web.setDownloadListener((url, agent, disposition, type, size) -> message("Downloads are disabled"));
        web.setWebChromeClient(new WebChromeClient() {
            @Override public void onPermissionRequest(PermissionRequest request) { request.deny(); }
            @Override public boolean onCreateWindow(WebView view, boolean dialog, boolean gesture, Message msg) {
                message("New windows are disabled");
                return false;
            }
            @Override public boolean onShowFileChooser(WebView view, ValueCallback<Uri[]> cb, FileChooserParams params) {
                cb.onReceiveValue(null);
                return true;
            }
            // Never open a site's modal dialogs on the physical display.
            @Override public boolean onJsAlert(WebView v,String url,String text,JsResult r) { r.cancel(); return true; }
            @Override public boolean onJsConfirm(WebView v,String url,String text,JsResult r) { r.cancel(); return true; }
            @Override public boolean onJsPrompt(WebView v,String url,String text,String value,JsPromptResult r) {
                r.cancel(); return true;
            }
            @Override public boolean onJsBeforeUnload(WebView v,String url,String text,JsResult r) {
                r.confirm(); return true;
            }
        });
        web.setWebViewClient(new WebViewClient() {
            @Override public boolean shouldOverrideUrlLoading(WebView v, WebResourceRequest request) {
                if (allowed(request.getUrl().toString())) return false;
                if (request.isForMainFrame()) message("Only HTTPS pages can open here");
                return true;
            }
            @Override public WebResourceResponse shouldInterceptRequest(WebView v, WebResourceRequest req) {
                String scheme = req.getUrl().getScheme();
                if (("https".equals(scheme) || "http".equals(scheme) || req.isForMainFrame())
                        && !allowed(req.getUrl().toString()))
                    return new WebResourceResponse("text/plain", "utf-8", new java.io.ByteArrayInputStream(new byte[0]));
                return null;
            }
            @Override public void onPageStarted(WebView v,String url,Bitmap icon) {
                if (!allowed(url)) {
                    v.stopLoading();
                    message("Blocked unsupported page");
                } else message("Loading");
            }
            @Override public void onPageFinished(WebView v,String url) {
                if (closed) return;
                if (status.equals("Loading")) message("");
                cookies.flush();
            }
            @Override public void doUpdateVisitedHistory(WebView v,String url,boolean reload) {
                if (!closed) host.pageChanged(BrowserPage.this);
            }
            @Override public void onReceivedError(WebView v,WebResourceRequest req,WebResourceError error) {
                if (req.isForMainFrame()) message("Couldn’t load this page");
            }
            @Override public void onReceivedHttpAuthRequest(WebView v,HttpAuthHandler handler,String site,String realm) {
                handler.cancel();
                message("Browser authentication unavailable");
            }
            @Override public boolean onRenderProcessGone(WebView v, RenderProcessGoneDetail detail) {
                if (!closed) host.rendererLost(BrowserPage.this);
                return true;
            }
        });
    }

    boolean allowed(String url) {
        try {
            URI uri = URI.create(url);
            if (uri.getHost() == null || uri.getRawUserInfo() != null || uri.getPort() > 65535) return false;
            // Only a debug AVD may use the emulator alias for the test host's loopback.
            return "https".equalsIgnoreCase(uri.getScheme()) || (emulatorTest && "http".equalsIgnoreCase(uri.getScheme())
                && "10.0.2.2".equals(uri.getHost()) && uri.getPort() > 0);
        } catch (RuntimeException invalid) { return false; }
    }

    void navigate(String input) {
        String text = input.trim();
        if (text.isEmpty()) return;
        String url = text;
        if (!text.matches("(?i)^[a-z][a-z0-9+.-]*:.*")) {
            if (text.contains(".") && !text.contains(" ")) url = "https://" + text;
            else url = "https://www.google.com/search?q=" + Uri.encode(text);
        }
        if (!allowed(url)) { message("Enter an HTTPS address or search"); return; }
        message("Loading");
        web.loadUrl(url);
    }

    String origin() {
        String url = web.getUrl();
        if (!allowed(url)) return "";
        return URI.create(url).getRawAuthority().toLowerCase(Locale.ROOT);
    }

    private void message(String text) {
        if (closed) return;
        status = text;
        host.pageChanged(this);
    }

    void detach() {
        if (web.getParent() instanceof ViewGroup) ((ViewGroup)web.getParent()).removeView(web);
    }

    void mount(Context base, ViewGroup container, boolean manual) {
        detach();
        context.setBaseContext(base);
        web.setImportantForAutofill(manual ? View.IMPORTANT_FOR_AUTOFILL_AUTO : View.IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS);
        web.setLongClickable(manual);
        web.setOnLongClickListener(manual ? null : v -> true);
        container.addView(web, new ViewGroup.LayoutParams(-1,-1));
        web.onResume();
    }

    void destroy(boolean crashed) {
        closed = true;
        detach();
        if (!crashed) {
            web.stopLoading();
            cookies.flush();
        }
        web.destroy();
    }
}
