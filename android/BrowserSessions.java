package org.flexscript.collie;

import android.widget.FrameLayout;
import android.widget.LinearLayout;
import java.io.File;
import java.io.IOException;
import org.json.*;

/**
 * Three isolated WebViews share one native preview, never an input surface.
 * Tab selection, display lifetime and reservations are main-looper operations.
 * Jobs see only immutable grant bindings and volatile liveness, never the
 * selected tab. No guest-provided URL, token or profile name is trusted.
 */
final class BrowserSessions {
    static final int COUNT=3;
    final MainActivity activity;
    final LocalBrowser[] tabs=new LocalBrowser[COUNT];
    final BrowserPanel panel;
    private volatile LocalBrowser selected;
    private final java.util.concurrent.Semaphore approval=new java.util.concurrent.Semaphore(1,true);
    private int reservations;
    private boolean closing;

    BrowserSessions(MainActivity activity,LinearLayout shell,FrameLayout stage) {
        this.activity=activity;
        panel=new BrowserPanel(this,shell,stage);
        for (int i=0;i<COUNT;i++) tabs[i]=new LocalBrowser(this,i+1);
        selected=tabs[0];
    }

    static int slot(String id) {
        switch (id) {
            case "browser": return 1;
            case "browser:2": return 2;
            case "browser:3": return 3;
            default: return 0;
        }
    }

    boolean reserve() {
        if (reservations==0 && !HardwareAccessibility.enterExclusive()) return false;
        reservations++;
        return true;
    }

    void release() {
        if (--reservations==0) HardwareAccessibility.leaveExclusive();
    }

    boolean busy() {
        for (LocalBrowser tab:tabs) if (tab.busy()) return true;
        return false;
    }

    boolean asking() {
        for (LocalBrowser tab:tabs) if (tab.asking()) return true;
        return false;
    }

    boolean visible() { return panel.visible(); }
    boolean focused(LocalBrowser tab) { return selected==tab; }
    LocalBrowser selected() { return selected; }
    boolean multiple() {
        int n=0;
        for (LocalBrowser tab:tabs) if (tab.canShow() && ++n>1) return true;
        return false;
    }

    boolean shared(PlatformTask task,int slot) {
        BrowserGrant grant=tabs[slot-1].grant;
        return grant!=null && grant.owner==task && grant.active();
    }

    // Only the engine sees these short-lived bindings. displayId is distinct
    // from the private token used for the Android notification actions.
    void configure(JSONObject config,PlatformTask owner,File workspace) throws JSONException {
        JSONObject sessions=new JSONObject();
        JSONObject apps=config.optJSONObject("launch_apps");
        boolean available=apps!=null && config.optBoolean("local_browser");
        boolean profiles=available && BrowserPage.profilesAvailable();
        int first=0;
        for (LocalBrowser tab:tabs) {
            int n=tab.slot;
            BrowserGrant g=tab.grant;
            boolean shared=g!=null && workspace.equals(g.owner.root) && g.active();
            if (shared) {
                sessions.put(Integer.toString(n),new JSONObject().put("display",g.displayId)
                    .put("turn",g.owner.turn).put("owner",g.owner.id).put("saved",true));
                if (g.owner==owner && first==0) first=n;
            }
            if (available) {
                String id=n==1 ? "browser" : "browser:"+n;
                if ((n>1 && !profiles) || (owner.id!=0 && owner.voiceSlot!=n)) apps.remove(id);
                else if ((shared && g.owner==owner) || (!tab.busy() && !owner.triedBrowser(n) && !owner.browserDeclined))
                    apps.put(id,n==1 ? "Collie Browser" : "Collie Browser "+n);
                else apps.remove(id);
            }
        }
        if (sessions.length()>0) config.put("browser_sessions",sessions).put("browser_control",true);
        // A takeover cannot silently redirect an earlier unnumbered request.
        // Other call tasks have their own reservations and explicit numbers.
        if (owner!=null && Integer.bitCount(owner.browserAttempts)>1) config.put("parallel_browsers",true);
        else if (first>0) config.put("browser_default",first).put("delegation_target","browser");
    }

    BrowserGrant route(PlatformTask parent,JSONObject cmd) throws IOException {
        int n=cmd.optInt("browser_slot");
        BrowserGrant grant=n>0 && n<=COUNT ? tabs[n-1].grant : null;
        if (grant==null || grant.owner!=parent || !grant.active() || parent.id!=cmd.optLong("owner",-1)
                || !grant.displayId.equals(cmd.optString("display")))
            throw new IOException("That browser session ended. Leave control with the user.");
        return grant;
    }

    void cancelDelegate(File workspace,String turn,long id) {
        for (LocalBrowser tab:tabs) {
            BrowserGrant g=tab.grant;
            if (g!=null && workspace.equals(g.owner.root)) g.cancelDelegate(turn,id);
        }
    }

    void request(PlatformTask task,int slot) throws Exception {
        while (!approval.tryAcquire(200,java.util.concurrent.TimeUnit.MILLISECONDS)) task.check();
        try { task.check(); tabs[slot-1].request(task); }
        finally { approval.release(); }
    }

    void voiceResult(PlatformTask task) {
        BrowserGrant g=tabs[task.voiceSlot-1].grant;
        if (g==null || g.owner!=task || !g.active() || g.result==null) return;
        task.browserCardIds[task.voiceSlot-1]=g.result.optString("browser_id",null);
        task.voiceJob.browserResult=g.result;
    }

    void attachResults(PlatformTask task,JSONObject event) throws JSONException {
        JSONArray results=new JSONArray();
        for (LocalBrowser tab:tabs) {
            BrowserGrant g=tab.grant;
            if (g==null || g.owner!=task) continue;
            JSONObject result=g.result;
            if (result!=null && g.active()) results.put(result);
        }
        if (results.length()==1) event.put("browser_result",results.getJSONObject(0));
        else if (results.length()>1) event.put("browser_result",results);
    }

    void finish(PlatformTask task,boolean complete) {
        for (LocalBrowser tab:tabs) tab.finish(task,complete);
    }

    void stopped(PlatformTask owner) {
        owner.browserDeclined=true;
        for (LocalBrowser tab:tabs) if (shared(owner,tab.slot) || tab.requestedBy(owner)) return;
        activity.cancelBrowserTurn(owner);
    }

    void show(LocalBrowser next) {
        if (selected!=next) {
            selected.deselect();
            selected=next;
        }
    }

    // A user switch keeps the existing inline/floating window and its bounds.
    void select(LocalBrowser next) {
        if (next.asking() || (!next.canShow() && !selected.manual()) || next==selected && visible()) return;
        if (next.grant!=null && next.grant.active()) {
            show(next);
            panel.preview(next.grant);
            return;
        }
        next.openManual();
    }

    void started(LocalBrowser tab) {
        if (!selected.canShow() || (!visible() && !panel.shortcut())) show(tab);
        if (selected==tab) panel.preview(tab.grant);
        else panel.tabsChanged();
    }

    // When one call task finishes, keep its result card and let the next
    // running task use the inline preview (or a user-collapsed shortcut).
    void leavePreview(LocalBrowser tab) {
        if (closing || selected!=tab || (!panel.inline() && !panel.shortcut())) return;
        for (LocalBrowser next:tabs) if (next!=tab && next.grant!=null && next.grant.active()) {
            boolean hidden=panel.shortcut();
            show(next);
            if (hidden) panel.status(next.grant);
            else panel.preview(next.grant);
            return;
        }
    }

    void changed(LocalBrowser tab) {
        if (closing) return;
        if (selected==tab && !tab.canShow()) {
            for (LocalBrowser next:tabs) if (next.grant!=null && next.grant.active()) {
                show(next);
                panel.preview(next.grant);
                return;
            }
        }
        panel.tabsChanged();
    }

    void publishTabs() {
        JSONObject ids=new JSONObject();
        String first="";
        try {
            for (LocalBrowser tab:tabs) if (tab.resultId!=null) {
                ids.put(tab.resultId,true);
                if (first.isEmpty()) first=tab.resultId;
            }
        } catch (JSONException impossible) { throw new IllegalStateException(impossible); }
        activity.browserTabs(first,ids);
    }

    void openResult(String id) {
        for (LocalBrowser tab:tabs) if (id.equals(tab.resultId)) { tab.openResult(id); return; }
        activity.showNotice("This browser tab is no longer open.");
    }

    void openManual() { selected.openManual(); }
    boolean back() { return selected.back(); }
    void hide() { selected.hide(); }
    void restore() { selected.restore(); }
    void discardRetained() { for (LocalBrowser tab:tabs) tab.discardRetained(); }
    void permissionChanged() { for (LocalBrowser tab:tabs) tab.permissionChanged(); }
    void notificationResult() { for (LocalBrowser tab:tabs) tab.notificationResult(); }
    void resumed() { for (LocalBrowser tab:tabs) tab.resumed(); }
    void hidden() { selected.hidden(); }
    void close() {
        closing=true;
        for (LocalBrowser tab:tabs) tab.close();
    }
}
