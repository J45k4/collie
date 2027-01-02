package org.flexscript.collie;

import android.app.AlertDialog;
import android.content.Context;
import android.graphics.*;
import android.graphics.drawable.GradientDrawable;
import android.text.*;
import android.view.*;
import android.view.inputmethod.*;
import android.widget.*;

/** Native chrome stays outside the web page and the model's input surface. */
final class BrowserPanel {
    private static final int PAPER=0xff101619, SURFACE=0xff1e2b2d, INK=0xffecf3f0,
        MUTED=0xffafbfbd, GREEN=0xffc5e3ae, RED=0xffffb9ad;
    private final BrowserSessions sessions;
    private final MainActivity context;
    private final LinearLayout strip, panel;
    private final FrameLayout stage;
    private final LinearLayout shell;
    private ScrollView approval;
    private final TextView label, toggle;
    private ImageView image;
    private Bitmap preview;
    private TextView title, pause, message;
    private EditText url;
    private AlertDialog clearDialog;
    private BrowserGrant watching;
    private LinearLayout tabs;

    BrowserPanel(BrowserSessions sessions,LinearLayout shell,FrameLayout stage) {
        this.sessions=sessions;
        context=sessions.activity;
        this.stage=stage;
        this.shell=shell;
        strip=row();
        strip.setBackgroundColor(SURFACE);
        strip.setVisibility(View.GONE);
        shell.addView(strip,new LinearLayout.LayoutParams(-1,-2));
        label=label(strip,"Browser");
        button(strip,"View",GREEN,() -> sessions.selected().showPreview());
        toggle=button(strip,"Pause",INK,() -> sessions.selected().togglePause());
        button(strip,"Stop",RED,() -> sessions.selected().stop(false));
        panel=new LinearLayout(context);
        panel.setVisibility(View.GONE);
        panel.setBackgroundColor(PAPER);
        panel.setOrientation(LinearLayout.VERTICAL);
        panel.setClickable(true);
        stage.addView(panel,new FrameLayout.LayoutParams(-1,-1));
    }

    private int dp(int size) { return Math.round(context.getResources().getDisplayMetrics().density*size); }

    private LinearLayout row() {
        LinearLayout row=new LinearLayout(context);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(8),dp(4),dp(8),dp(4));
        return row;
    }

    private GradientDrawable shape(int color) {
        GradientDrawable bg=new GradientDrawable();
        bg.setColor(color);
        bg.setCornerRadius(dp(18));
        return bg;
    }

    private TextView label(LinearLayout row,String text) {
        TextView view=new TextView(context);
        view.setText(text);
        view.setTypeface(Typeface.DEFAULT_BOLD);
        view.setTextColor(INK);
        view.setTextSize(15);
        view.setMaxLines(2);
        view.setGravity(Gravity.CENTER_VERTICAL);
        view.setPadding(dp(8),0,dp(4),0);
        view.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
        row.addView(view,new LinearLayout.LayoutParams(0,-2,1));
        return view;
    }

    private TextView button(LinearLayout row,String text,int color,Runnable click) {
        Button b=new Button(context, null, android.R.attr.borderlessButtonStyle);
        b.setAllCaps(false);
        b.setText(text);
        b.setTextSize(14);
        b.setTextColor(color);
        b.setMinWidth(dp(48)); b.setMinimumWidth(dp(48));
        b.setPadding(dp(9),0,dp(9),0);
        b.setMinHeight(dp(48));
        b.setFilterTouchesWhenObscured(true);
        b.setOnClickListener(v -> click.run());
        row.addView(b,new LinearLayout.LayoutParams(-2,-2));
        return b;
    }

    boolean visible() { return panel.getVisibility()==View.VISIBLE; }

    // A separate dialog takes focus away from the call. Keep the consent
    // inside the trusted activity so Android can still stop the microphone
    // on every actual loss of focus. No WebView can reach these buttons.
    void requestDuringCall(String heading,String detail,Runnable deny,Runnable allow) {
        clearApproval();
        int max=context.getResources().getDisplayMetrics().heightPixels/2;
        approval=new ScrollView(context) {
            @Override protected void onMeasure(int width,int height) {
                super.onMeasure(width,MeasureSpec.makeMeasureSpec(max,MeasureSpec.AT_MOST));
            }
        };
        approval.setBackgroundColor(SURFACE);
        approval.setFilterTouchesWhenObscured(true);
        LinearLayout form=new LinearLayout(context);
        form.setOrientation(LinearLayout.VERTICAL);
        form.setPadding(dp(18),dp(12),dp(18),dp(8));
        TextView question=new TextView(context);
        question.setText(heading);question.setTextColor(INK);question.setTextSize(17);
        question.setTypeface(Typeface.DEFAULT_BOLD);
        question.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_ASSERTIVE);
        form.addView(question);
        TextView body=new TextView(context);
        body.setPadding(0,dp(6),0,dp(4));body.setText(detail);body.setTextSize(14);body.setTextColor(MUTED);
        form.addView(body);
        LinearLayout actions=row();
        button(actions,"Don’t allow",INK,deny);
        actions.addView(new View(context),new LinearLayout.LayoutParams(0,0,1));
        button(actions,"Allow this turn",PAPER,allow).setBackground(shape(GREEN));
        form.addView(actions);
        approval.addView(form);
        shell.addView(approval,shell.indexOfChild(stage),new LinearLayout.LayoutParams(-1,-2));
    }

    void clearApproval() {
        if (approval!=null) shell.removeView(approval);
        approval=null;
    }

    private void addTabs() {
        tabs=row();
        panel.addView(tabs);
        tabsChanged();
    }

    void tabsChanged() {
        if (tabs==null) return;
        tabs.removeAllViews();
        LocalBrowser host=sessions.selected();
        // People can open and clear individual profiles before ever
        // granting chat access. A preview offers only existing tabs.
        boolean profiles=host.manual() && BrowserPage.profilesAvailable();
        if (!profiles && !sessions.multiple()) { tabs.setVisibility(View.GONE); return; }
        tabs.setVisibility(View.VISIBLE);
        for (LocalBrowser tab:sessions.tabs) {
            if (!profiles && !tab.canShow()) continue;
            boolean selected=tab==host;
            String name="Browser "+tab.slot;
            TextView key=button(tabs,name,selected ? PAPER : INK,() -> sessions.select(tab));
            key.setLayoutParams(new LinearLayout.LayoutParams(0,dp(48),1));
            key.setPadding(dp(2),0,dp(2),0);
            key.setSelected(selected);
            if (selected) key.setBackground(shape(GREEN));
            BrowserGrant grant=tab.grant;
            String state=grant!=null ? (grant.paused ? "paused" : "live") : (tab.canShow() ? "yours" : "open profile");
            key.setContentDescription(name+", "+state);
        }
    }

    private boolean show(String caption,boolean inline) {
        LocalBrowser host=sessions.selected();
        BrowserGrant target=watching;
        View chat=stage.getChildAt(0);
        if (!inline || !context.onLiveCall()) chat.clearFocus();
        panel.setVisibility(View.VISIBLE);
        Runnable close=() -> {
            if (target!=null) host.stop(target,false);
            else host.closeManual();
        };
        String kind=target==null ? "browser" : "preview";
        if (context.appWindows().owns(panel)) {
            context.appWindows().handoff(panel,kind,caption,close);
            return true;
        }
        boolean embedded=context.appWindows().mount(panel,kind,caption,inline,close);
        if (!embedded) chat.setVisibility(View.INVISIBLE);
        return embedded;
    }

    void expand() { context.appWindows().expand(panel); }
    boolean inline() { return context.appWindows().inline(panel); }
    boolean shortcut() { return context.appWindows().hasBrowserShortcut(); }

    void status(BrowserGrant grant) {
        String text=grant.paused ? "Browser paused" : "Browser live";
        if (grant.host.slot>1 || sessions.multiple()) text="Browser "+grant.host.slot+(grant.paused ? " paused" : " live");
        String action=grant.paused ? "Resume" : "Pause";
        label.setText(text);
        toggle.setText(action);
        if (shortcut()) context.appWindows().browserShortcutTitle(text);
        strip.setVisibility(visible() || shortcut()?View.GONE:View.VISIBLE);
        if (title!=null) {
            title.setText(text);
            context.appWindows().title(panel,text);
        }
        if (pause!=null) pause.setText(action);
        tabsChanged();
        if (grant.paused) unwatch(); else if (visible()) watch();
    }

    void preview(BrowserGrant grant) {
        if (visible()) return;
        LocalBrowser host=grant.host;
        watching=grant;
        hideKeyboard();
        LinearLayout top=row();
        title=label(top,"Browser");
        button(top,"Chat",GREEN,() -> collapse(grant));
        panel.addView(top);
        addTabs();
        image=new ImageView(context);
        image.setScaleType(ImageView.ScaleType.FIT_CENTER);
        image.setContentDescription("Live browser preview. Take over to interact.");
        image.setBackgroundColor(0xff080c0e);
        panel.addView(image,new LinearLayout.LayoutParams(-1,0,1));
        LinearLayout bottom=row();
        pause=button(bottom,"Pause",INK,host::togglePause);
        bottom.addView(new View(context),new LinearLayout.LayoutParams(0,0,1));
        button(bottom,"Stop",RED,() -> host.stop(false));
        TextView take=button(bottom,"Take over",PAPER,() -> host.stop(true));
        take.setBackground(shape(GREEN));
        take.setPadding(dp(16),0,dp(16),0);
        panel.addView(bottom);
        if (show(grant.paused ? "Browser paused" : "Browser live",true)) top.setVisibility(View.GONE);
        status(grant);
        if (grant.paused) drawPreview();
    }

    private void drawPreview() {
        if (image==null || watching==null || !watching.active()) return;
        LocalBrowser host=watching.host;
        if (host.display==null || !sessions.focused(host)) return;
        try {
            preview=host.display.snapshot(preview);
            if (preview!=null) image.setImageBitmap(preview);
        } catch (Exception failed) { host.failed(watching,"Browser preview unavailable."); }
    }
    private final Runnable tick=new Runnable() {
        @Override public void run() {
            if (watching==null || !watching.active() || watching.paused || !context.hardwareResumed) return;
            drawPreview();
            if (image!=null) panel.postDelayed(this,125);
        }
    };
    void watch() { unwatch(); panel.post(tick); }
    void unwatch() { panel.removeCallbacks(tick); }

    void collapse(BrowserGrant grant) {
        if (grant==null || grant!=watching) return;
        clear(true);
        status(grant);
    }

    private void hideKeyboard() {
        if (context.onLiveCall() && !panel.hasFocus()) return;
        context.getSystemService(InputMethodManager.class).hideSoftInputFromWindow(panel.getWindowToken(),0);
    }

    void manual(BrowserPage page,boolean fromChat) {
        LocalBrowser host=sessions.selected();
        if (fromChat) {
            strip.setVisibility(View.GONE);
            clearContent();
        } else hideKeyboard();
        LinearLayout header=row();
        label(header,"Your browser");
        button(header,"Clear data",MUTED,() -> confirmClear(page));
        button(header,"Done",GREEN,host::closeManual);
        panel.addView(header);
        addTabs();
        LinearLayout line=row();
        url=new EditText(context);
        url.setSingleLine(true);
        url.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_URI | InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        url.setHint("Search or enter an address");
        url.setContentDescription("Browser address");
        url.setTextColor(INK); url.setHintTextColor(MUTED);
        url.setTextSize(15); url.setBackground(shape(SURFACE));
        url.setPadding(dp(14),0,dp(14),0);
        url.setSelectAllOnFocus(true);
        url.setImeOptions(EditorInfo.IME_ACTION_GO | EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING);
        line.addView(url,new LinearLayout.LayoutParams(0,dp(48),1));
        Runnable go=() -> {
            String input=url.getText().toString();
            hideKeyboard();
            page.navigate(input);
            page.web.requestFocus();
        };
        url.setOnEditorActionListener((v,action,event) -> {
            if (action==EditorInfo.IME_ACTION_GO || (event!=null && event.getAction()==KeyEvent.ACTION_DOWN && event.getKeyCode()==KeyEvent.KEYCODE_ENTER)) {
                go.run(); return true;
            }
            return false;
        });
        url.setOnFocusChangeListener((v,focus) -> {
            if (url==null) return;
            String value=page.web.getUrl();
            if (focus && page.allowed(value)) { url.setText(value); url.selectAll(); }
            else if (!focus) address(page);
        });
        button(line,"Go",GREEN,go);
        panel.addView(line);
        message=new TextView(context);
        message.setTextColor(MUTED);
        message.setTextSize(13);
        message.setPadding(dp(16),dp(6),dp(16),dp(12));
        panel.addView(message);
        FrameLayout body=new FrameLayout(context);
        panel.addView(body,new LinearLayout.LayoutParams(-1,0,1));
        page.mount(context,body,true);
        LinearLayout actions=row();
        actions.setGravity(Gravity.CENTER);
        button(actions,"Back",INK,() -> { if (page.web.canGoBack()) page.web.goBack(); });
        button(actions,"Forward",INK,() -> { if (page.web.canGoForward()) page.web.goForward(); });
        button(actions,"Reload",GREEN,page.web::reload);
        panel.addView(actions);
        if (show(host.slot==1 ? "Your browser" : "Browser "+host.slot,fromChat)) {
            header.setVisibility(View.GONE);
            button(line,"Done",GREEN,host::closeManual);
            button(actions,"Clear data",MUTED,() -> confirmClear(page));
        }
        address(page);
        if (!fromChat) page.web.requestFocus();
    }

    void address(BrowserPage page) {
        if (url==null) return;
        String origin=page.origin();
        if (!url.hasFocus()) url.setText(origin);
        boolean empty=origin.isEmpty() && page.status.isEmpty();
        message.setText(empty ? "Sign in here to remember sites in Collie. Chat needs your permission each turn." : page.status);
        message.setVisibility(empty || !page.status.isEmpty() ? View.VISIBLE : View.GONE);
        page.web.setVisibility(empty ? View.INVISIBLE : View.VISIBLE);
    }

    private void confirmClear(BrowserPage page) {
        LocalBrowser host=sessions.selected();
        clearDialog=new AlertDialog.Builder(context).setTitle("Clear browser data?")
            .setMessage("Close this tab and remove cookies, web storage and cache from Browser "+host.slot+". You’ll need to sign in to sites again in this profile.")
            .setNegativeButton("Cancel",null)
            .setPositiveButton("Clear data",(d,b) -> {
                if (host.page!=page || !host.manual()) return;
                page.web.stopLoading();
                page.web.clearCache(true);
                host.closeManual();
                page.storage.deleteAllData();
                page.cookies.removeAllCookies(done -> page.cookies.flush());
            }).show();
        clearDialog.getButton(AlertDialog.BUTTON_POSITIVE).setFilterTouchesWhenObscured(true);
    }

    void clear() { clear(false); }

    void clear(boolean keepShortcut) {
        unbind();
        context.appWindows().unmount(panel,keepShortcut);
        if (!keepShortcut) context.appWindows().browserShortcutTitle("");
        stage.getChildAt(0).setVisibility(View.VISIBLE);
    }

    // Leave the native content slot attached across a tab change.
    void unbind() {
        unwatch();
        if (clearDialog!=null) clearDialog.dismiss();
        clearDialog=null;
        if (visible()) hideKeyboard();
        strip.setVisibility(View.GONE);
        panel.setVisibility(View.GONE);
        clearContent();
    }

    private void clearContent() {
        tabs=null;
        watching=null; image=null; preview=null; title=null; pause=null; url=null; message=null;
        panel.removeAllViews();
    }
}
