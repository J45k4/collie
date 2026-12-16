package org.flexscript.collie;

import android.os.Looper;
import java.io.File;
import org.json.*;

/** Android frame/event adapter. Every screen and interaction is in ui/app.flex. */
final class CollieUi {
    final UiRenderer page;
    private final MainActivity host;
    private File workspace;
    private JSONObject state=new JSONObject(), pending=new JSONObject();
    private JSONArray appended=new JSONArray();
    private boolean scheduled, initialized;
    private final Runnable timer = this::refreshTimer;

    void pauseTimer() { page.removeCallbacks(timer); }
    void resumeTimer() {
        JSONObject focus = state.optJSONObject("focus_timer");
        if (focus != null && focus.optInt("running") > 0) refreshTimer();
    }
    private void refreshTimer() {
        if (host.hardwareResumed && !host.platformClosed()) call("update", new JSONObject());
    }
    private final java.util.Map<Long,Object> streamTokens=new java.util.HashMap<>();
    private JSONObject workerStreams=new JSONObject();

    CollieUi(MainActivity owner) {
        host=owner;
        page=new UiRenderer(owner,event -> { flush(); call("event",object("event",event)); });
    }
    static JSONObject object(String key,Object value) {
        try { return new JSONObject().put(key,value); }
        catch (JSONException error) { throw new IllegalArgumentException(error); }
    }
    void workspace(File value) { workspace=value; page.workspace(value); }
    private void call(String action,JSONObject extras) {
        if (workspace==null || host.platformClosed()) return;
        boolean wasCustom=host.selfUi!=null && host.selfUi.usingCustomUi();
        try {
            JSONObject request=new JSONObject(extras.toString()).put("action",action).put("state",state).put("now_ms",System.currentTimeMillis()).put("reset",!initialized);
            JSONObject reply=host.uiCall(request);
            boolean nowCustom=host.selfUi!=null && host.selfUi.usingCustomUi();
            if (wasCustom && !nowCustom) {
                page.reset();
                initialized=false;
                request=new JSONObject(extras.toString()).put("action",action).put("state",state).put("now_ms",System.currentTimeMillis()).put("reset",true);
                reply=host.uiCall(request);
            }
            state=reply.getJSONObject("state"); page.apply(reply); initialized=true;
            pauseTimer();
            int wake = reply.optInt("wake_ms");
            if (wake > 0 && host.hardwareResumed) page.postDelayed(timer, Math.max(50, Math.min(1000, wake)));
            JSONObject command = reply.getJSONObject("command");
            JSONObject event = "event".equals(action) ? extras.optJSONObject("event") : null;
            boolean stock = !wasCustom && !nowCustom && "chat".equals(page());
            if (host.streams != null) host.streams.visibility(stock,state);
            if (command.optString("kind").startsWith("media_")) {
                if (host.streams != null && stock) host.streams.handle(command,event);
            } else if (command.optString("kind").startsWith("clock_")) {
                host.clockActions.handle(command, event, stock);
            } else host.uiEffect(command, stock && composerSubmit(event));
        } catch (Exception error) {
            android.util.Log.e("Collie", "UI bridge failed", error);
            if (host.selfUi!=null && host.selfUi.usingCustomUi()) {
                host.selfUi.enterSafeBoot("Custom UI renderer failed: "+MainActivity.safe(error));
                return;
            }
            // Platform failures feed the same shared notice view. Avoid a
            // recursive render if the flexscript/compiler/renderer itself is unavailable.
            if (initialized && !action.equals("notice")) call("notice",object("text",MainActivity.safe(error)));
        }
    }
    private boolean composerSubmit(JSONObject event) {
        if (event == null) return false;
        boolean thread = state.optInt("thread_id") > 0;
        String key = event.optString("key");
        return ("click".equals(event.optString("type")) && "send".equals(event.optString("action"))
                && key.equals(thread ? "thread-composer-send" : "composer-send"))
            || ("submit".equals(event.optString("type")) && "draft".equals(event.optString("action"))
                && key.equals(thread ? "thread-draft" : "composer-draft"));
    }
    boolean acceptsVoice(int lane) {
        flush();
        return "chat".equals(page()) && state.optInt("thread_id") == lane &&
            state.optString("draft").isEmpty() && state.optString("mini_open").isEmpty();
    }
    void dictation(String text) {
        try { call("dictation", object("text", text).put("normalized", ClockText.normalize(text))); }
        catch (JSONException error) { throw new IllegalArgumentException(error); }
    }
    void reloadRuntime() {
        onMain(() -> {
            page.reset();
            initialized=false;
            pending=new JSONObject();
            appended=new JSONArray();
            call("update",object("data",new JSONObject()));
        });
    }
    private void onMain(Runnable action) {
        if (Looper.myLooper()==Looper.getMainLooper()) action.run(); else host.runOnUiThread(action);
    }
    void update(JSONObject facts) {
        onMain(() -> {
            try {
                java.util.Iterator<String> keys=facts.keys();
                while(keys.hasNext()) { String key=keys.next(); pending.put(key,facts.get(key)); }
                schedule();
            } catch (JSONException error) { throw new IllegalArgumentException(error); }
        });
    }
    private void schedule() {
        if (scheduled) return;
        scheduled=true; page.postOnAnimation(this::flush);
    }
    private void flush() {
        scheduled=false;
        if (pending.length()==0 && appended.length()==0) return;
        JSONObject request=object("data",pending);
        try { if(appended.length()>0) request.put("append_cards",appended); }
        catch(JSONException error) { throw new IllegalArgumentException(error); }
        pending=new JSONObject(); appended=new JSONArray(); call("update",request);
    }
    void clear() { onMain(() -> { flush(); streamTokens.clear(); workerStreams=new JSONObject(); call("clear",new JSONObject()); }); }
    void cards(JSONArray cards) { onMain(() -> { appended=new JSONArray(); update(object("cards",cards)); }); }
    void render(JSONObject card) {
        onMain(() -> {
            appended.put(card);
            if (card.has("local_stamp")) update(object("local_day", java.time.LocalDate.now().toString()));
            schedule();
        });
    }
    void working(boolean value) { update(object("busy",value)); }
    void status(String text) { update(object("status",text)); }
    void context(long used,long total,boolean estimated) {
        try { update(new JSONObject().put("used",used).put("total",total).put("estimated",estimated).put("context_unavailable",false)); }
        catch(JSONException error) { throw new IllegalArgumentException(error); }
    }
    void contextUnavailable() { update(object("context_unavailable",true)); }
    void continuation(boolean value) { update(object("continuation",value)); }
    void attachments(JSONArray files) { update(object("attachments",files)); }
    void workers(JSONArray rows,String error) {
        try { update(new JSONObject().put("workers",rows).put("workers_error",error)); }
        catch(JSONException failure) { throw new IllegalArgumentException(failure); }
    }
    Object beginStream(long id) {
        Object token=new Object();streamTokens.put(id,token);
        // Render the actual pending request before its first SSE event, also
        // for workers (which do not use the main conversation's busy flag).
        try { stream(id,token,object("text","").put("active",true)); }
        catch(JSONException error) { throw new IllegalArgumentException(error); }
        return token;
    }
    void stream(long id,Object token,JSONObject live) {
        if (streamTokens.get(id)!=token) return;
        try {
            // Flexscript supplies the public display state; Android forwards it.
            if(id==0) update(new JSONObject().put("stream",live.getString("text")).put("live",live));
            else { workerStreams.put(Long.toString(id),live);update(object("worker_streams",new JSONObject(workerStreams.toString()))); }
        } catch(JSONException error) { throw new IllegalArgumentException(error); }
    }
    void removeStream(long id,Object token) {
        if(streamTokens.get(id)!=token) return;streamTokens.remove(id);
        if(id==0) { update(object("stream",""));update(object("live",new JSONObject())); }
        else { workerStreams.remove(Long.toString(id));update(object("worker_streams",workerStreams)); }
    }
    void toBottom(boolean force) {
        int thread = state.optInt("thread_id");
        page.bottom(thread > 0 ? "thread-scroll" : "chat-scroll", force);
    }
    void focusComposer() {
        page.focus(state.optInt("thread_id") > 0 ? "thread-draft" : "composer-draft");
    }
    void back() { flush(); call("back",new JSONObject()); }
    void healthRationale() { onMain(() -> { flush();call("health_rationale",new JSONObject()); }); }
    void notice(String text) { onMain(() -> { flush(); call("notice",object("text",text)); }); }
    void preview(JSONObject file) { onMain(() -> { flush(); call("preview",object("file",file)); }); }
    void restore(JSONObject navigation) { onMain(() -> { flush(); call("restore",object("data",navigation)); }); }
    JSONObject navigation() {
        flush();
        try { return host.uiCall(new JSONObject().put("action","navigation").put("state",state)); }
        catch(Exception error) { return new JSONObject(); }
    }
    String page() { return state.optString("page","chat"); }
}
