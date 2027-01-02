package org.flexscript.collie;

import android.graphics.Rect;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.ViewTreeObserver;
import android.widget.FrameLayout;
import org.json.JSONException;
import org.json.JSONObject;

/** Translates stock UI placement into Android view geometry.
 * The app, WebView and player still belong to their original owners.
 */
final class AppWindowHost {
    private final CollieUi ui;
    private final UiRenderer page;
    private String mode="", app="", anchor="", title="", browserShortcut="";
    private boolean chat, mounting;
    private View panel, content;
    private View transcript;
    private ViewGroup home;
    private int index, offset;
    private Runnable lost;
    private JSONObject bounds;
    private Gesture gesture;

    AppWindowHost(CollieUi ui) {
        this.ui=ui;
        page=ui.page;
        page.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,or,ob) -> {
            if (r-l==or-ol && b-t==ob-ot) return;
            if (panel!=null) {
                gesture=null;
                scheduleRefit();
            }
        });
    }

    private final Runnable refit=() -> {
        if (panel!=null) refresh();
    };
    private void refresh() { ui.windowRequest("update",new JSONObject()); }
    private void scheduleRefit() {
        page.removeCallbacks(refit);
        page.post(refit);
    }
    private final View.OnLayoutChangeListener chatLayout=(v,l,t,r,b,ol,ot,or,ob) -> {
        if (b-t!=ob-ot && "inline".equals(mode) && panel!=null) {
            // Worker indicators, the keyboard and rotation can shrink chat.
            scheduleRefit();
            if (ob==ot || panel.getGlobalVisibleRect(new Rect())) revealAfterLayout(panel);
        }
    };
    private void revealAfterLayout(View target) {
        // A newly inserted child has no measured rectangle until this layout.
        // Request the whole panel including its bottom actions, once only.
        page.getViewTreeObserver().addOnPreDrawListener(new ViewTreeObserver.OnPreDrawListener() {
            @Override public boolean onPreDraw() {
                page.getViewTreeObserver().removeOnPreDrawListener(this);
                if (panel==target && "inline".equals(mode) && target.isShown())
                    target.requestRectangleOnScreen(new Rect(0,-px(5),target.getWidth(),target.getHeight()+px(5)),true);
                return true;
            }
        });
    }
    private float scale() { return page.getResources().getDisplayMetrics().density; }
    private int dp(float px) { return Math.round(px/scale()); }
    private int px(int dp) { return Math.round(dp*scale()); }

    void viewport(JSONObject request) throws JSONException {
        JSONObject data=request.optJSONObject("data");
        if (data==null) request.put("data",data=new JSONObject());
        android.content.res.Configuration config=page.getResources().getConfiguration();
        data.put("viewport_width",page.getWidth()>0 ? dp(page.getWidth()) : config.screenWidthDp);
        data.put("viewport_height",page.getHeight()>0 ? dp(page.getHeight()) : config.screenHeightDp);
        data.put("chat_height",transcript==null || !transcript.isShown() ? 0 : dp(transcript.getHeight()));
    }

    boolean mount(View view,String kind,String label,boolean inline,Runnable onLost) {
        if (content!=null || !(view.getParent() instanceof ViewGroup)) return false;
        home=(ViewGroup)view.getParent();
        index=home.indexOfChild(view);
        content=view;
        lost=onLost;
        JSONObject request=CollieUi.object("host",kind);
        try { request.put("title",label).put("inline",inline); }
        catch (JSONException error) { throw new IllegalArgumentException(error); }
        mounting=true;
        try {
            if (ui.windowRequest("window_host",request) && view.getParent()!=home && view==content) return true;
        } finally { mounting=false; }
        unmount(view);
        return false;
    }

    private void restore() {
        View view=content;
        page.nativeContent=null;
        if (view.getParent()!=home) {
            if (view.getParent() instanceof ViewGroup) ((ViewGroup)view.getParent()).removeView(view);
            home.addView(view,Math.min(index,home.getChildCount()),new FrameLayout.LayoutParams(-1,-1));
        }
        home=null;
        content=null;
        lost=null;
    }

    void unmount(View view) { unmount(view,false); }

    void unmount(View view,boolean keepShortcut) {
        if (content!=view) return;
        restore();
        JSONObject request=CollieUi.object("host","");
        try { request.put("shortcut",keepShortcut); }
        catch (JSONException error) { throw new IllegalArgumentException(error); }
        ui.windowRequest("window_host",request);
    }

    boolean hasBrowserShortcut() { return !browserShortcut.isEmpty(); }
    void browserShortcutTitle(String label) {
        if (!hasBrowserShortcut() || browserShortcut.equals(label)) return;
        JSONObject request=CollieUi.object("host","shortcut");
        try { request.put("title",label); }
        catch (JSONException error) { throw new IllegalArgumentException(error); }
        ui.windowRequest("window_host",request);
    }

    boolean owns(View view) { return view==content; }
    boolean inline(View view) { return owns(view) && "inline".equals(mode); }
    // Keep the anchor, geometry and scroll position on a browser switch
    // or takeover. Closing the window affects only the displayed tab.
    void handoff(View view,String kind,String label,Runnable onLost) {
        if (!owns(view)) return;
        lost=onLost;
        JSONObject data=CollieUi.object("window_host",kind);
        try { data.put("window_title",label); }
        catch (JSONException error) { throw new IllegalArgumentException(error); }
        ui.windowRequest("update",CollieUi.object("data",data));
    }
    void title(View view,String text) {
        if (owns(view) && !title.equals(text))
            ui.windowRequest("update",CollieUi.object("data",CollieUi.object("window_title",text)));
    }
    void expand(View view) {
        if (!owns(view) || !chat) return;
        JSONObject event=CollieUi.object("type","click");
        try { event.put("key","window-expand").put("action","window_expand"); }
        catch (JSONException error) { throw new IllegalArgumentException(error); }
        ui.windowRequest("event",CollieUi.object("event",event));
    }
    boolean back() {
        if (panel==null || (chat && !"float".equals(mode) && !"full".equals(mode))) return false;
        ui.back();
        return true;
    }

    // Only the stock renderer's dedicated slot accepts a native child. A
    // custom UI and a mini-app renderer never receive the browser's views.
    void sync(JSONObject state,boolean stock) {
        String next=stock ? state.optString("window_mode") : "";
        String id=stock ? state.optString("mini_open") : "";
        String key=state.optString("window_anchor");
        View surface=stock ? page.widget("mini-panel") : null;
        chat=stock && "chat".equals(state.optString("page"));
        int nextOffset=state.optInt("card_offset");
        boolean reveal="inline".equals(next) && (panel!=surface || !next.equals(mode) || !id.equals(app)
                || !key.equals(anchor) || (offset!=nextOffset && page.widget("window-original")==null));
        offset=nextOffset;
        if (panel!=surface || !"float".equals(next) || !chat) gesture=null;
        panel=surface;
        View scroll=stock ? page.widget("chat-scroll") : null;
        if (scroll!=transcript) {
            if (transcript!=null) transcript.removeOnLayoutChangeListener(chatLayout);
            transcript=scroll;
            if (scroll!=null) scroll.addOnLayoutChangeListener(chatLayout);
        }
        mode=next;
        app=id;
        title=state.optString("window_title");
        browserShortcut=stock ? state.optString("browser_shortcut") : "";
        anchor=key;
        bounds=state.optJSONObject("window_bounds");
        if (content!=null) {
            View slot="@native".equals(app) ? page.widget("window-content") : null;
            if (slot instanceof FrameLayout) {
                if (content.getParent()!=slot) {
                    if (content.getParent() instanceof ViewGroup) ((ViewGroup)content.getParent()).removeView(content);
                    page.nativeContent=content;
                    ((FrameLayout)slot).addView(content,new FrameLayout.LayoutParams(-1,-1));
                }
            } else if (!mounting && !"@native".equals(app)) {
                Runnable close=lost;
                content.setVisibility(View.GONE);
                restore();
                page.post(close);
            }
        }
        if (surface==null) return;
        boolean floating="float".equals(mode) && bounds!=null;
        surface.setClipToOutline(true);
        if (gesture==null) {
            surface.setTranslationX(floating ? px(bounds.optInt("x")) : 0);
            surface.setTranslationY(floating ? px(bounds.optInt("y")) : 0);
        }
        View handle=page.widget("mini-title"), grip=page.widget("window-resize");
        if (handle!=null) handle.setOnTouchListener(floating ? touch : null);
        if (grip!=null) grip.setOnTouchListener(floating ? touch : null);
        if (reveal) revealAfterLayout(surface);
    }

    private static final class Gesture {
        final boolean resize;
        final float downX,downY;
        final int left,top,w,h;
        Gesture(boolean resize,MotionEvent event,JSONObject box) {
            this.resize=resize;
            downX=event.getRawX(); downY=event.getRawY();
            left=box.optInt("x"); top=box.optInt("y");
            w=box.optInt("width"); h=box.optInt("height");
        }
    }

    private static int clamp(int value,int min,int max) { return Math.min(max,Math.max(min,value)); }
    private final View.OnTouchListener touch=this::drag;
    private boolean drag(View view,MotionEvent e) {
        if (panel==null || !"float".equals(mode) || bounds==null) return false;
        int action=e.getActionMasked();
        if (action==MotionEvent.ACTION_DOWN) {
            gesture=new Gesture(view==page.widget("window-resize"),e,bounds);
            view.getParent().requestDisallowInterceptTouchEvent(true);
            return true;
        }
        Gesture g=gesture;
        if (g==null) return true;
        if (action!=MotionEvent.ACTION_UP && action!=MotionEvent.ACTION_CANCEL && action!=MotionEvent.ACTION_MOVE) return true;
        int dx=action==MotionEvent.ACTION_CANCEL ? 0 : dp(e.getRawX()-g.downX);
        int dy=action==MotionEvent.ACTION_CANCEL ? 0 : dp(e.getRawY()-g.downY);
        int width=dp(page.getWidth()), height=dp(page.getHeight());
        int x=g.left,y=g.top,w=g.w,h=g.h;
        if (g.resize) {
            w=clamp(w+dx,292,width-x);
            h=clamp(h+dy,238,height-y);
            ViewGroup.LayoutParams lp=panel.getLayoutParams();
            lp.width=px(w); lp.height=px(h);
            panel.setLayoutParams(lp);
        } else {
            x=clamp(x+dx,0,width-w);
            y=clamp(y+dy,0,height-h);
            panel.setTranslationX(px(x));
            panel.setTranslationY(px(y));
        }
        if (action==MotionEvent.ACTION_MOVE) return true;
        gesture=null;
        if (view.getParent()!=null) view.getParent().requestDisallowInterceptTouchEvent(false);
        if (action==MotionEvent.ACTION_UP && (x!=g.left || y!=g.top || w!=g.w || h!=g.h)) {
            JSONObject box=CollieUi.object("x",x);
            try { box.put("y",y).put("width",w).put("height",h); }
            catch (JSONException error) { throw new IllegalArgumentException(error); }
            ui.windowRequest("window_frame",CollieUi.object("bounds",box));
        }
        return true;
    }
}
