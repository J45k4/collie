package org.flexscript.collie;

import android.os.Looper;
import java.io.File;
import org.json.*;

/** Android frame/event adapter. Every screen and interaction is in ui/app.flex. */
final class CollieUi {
    final UiRenderer page;
    final AppWindowHost windows;
    final VoiceCall voice;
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
        windows=new AppWindowHost(this);
        voice=new VoiceCall(owner,this);
    }
    static JSONObject object(String key,Object value) {
        try { return new JSONObject().put(key,value); }
        catch (JSONException error) { throw new IllegalArgumentException(error); }
    }
    void workspace(File value) { workspace=value; page.workspace(value); }
    private void call(String action,JSONObject extras) {
        call(action,extras,null);
    }
    boolean windowRequest(String action,JSONObject extras) {
        if (host.selfUi!=null && host.selfUi.usingCustomUi()) return false;
        flush();
        return call(action,extras,null);
    }
    boolean openFromChat(String id,Runnable prepared) {
        flush();
        boolean opened=call("open_app",object("app_id",id),prepared);
        flush();
        return opened;
    }
    private boolean call(String action,JSONObject extras,Runnable prepared) {
        if (workspace==null || host.platformClosed()) return false;
        boolean wasCustom=host.selfUi!=null && host.selfUi.usingCustomUi();
        try {
            JSONObject request=new JSONObject(extras.toString()).put("action",action).put("state",state).put("now_ms",System.currentTimeMillis()).put("reset",!initialized);
            if (!wasCustom) windows.viewport(request);
            JSONObject reply=host.uiCall(request);
            boolean nowCustom=host.selfUi!=null && host.selfUi.usingCustomUi();
            if (wasCustom && !nowCustom) {
                page.reset();
                initialized=false;
                request=new JSONObject(extras.toString()).put("action",action).put("state",state).put("now_ms",System.currentTimeMillis()).put("reset",true);
                windows.viewport(request);
                reply=host.uiCall(request);
            }
            state=reply.getJSONObject("state"); page.apply(reply); initialized=true;
            windows.sync(state,!nowCustom);
            pauseTimer();
            // Stock UI may schedule one update hours away for login expiry.
            // Do not turn that deadline into a per-second timer.
            long wake = reply.optLong("wake_ms");
            if (wake > 0 && host.hardwareResumed)
                page.postOnAnimationDelayed(timer, Math.max(50L, Math.min(nowCustom ? 1000L : 86400000L, wake)));
            JSONObject command = reply.getJSONObject("command");
            JSONObject event = "event".equals(action) ? extras.optJSONObject("event") : null;
            boolean stock = !wasCustom && !nowCustom && "chat".equals(page());
            if (voice.active() && (!stock || !mainChat() || "clear".equals(action) || "restore".equals(action))) voice.end();
            if ("call_input".equals(action)) {
                if (!voice.active()) return false;
                int id = extras.getInt("call_id");
                if ("spoken_turn".equals(command.optString("kind"))) {
                    host.submitSpoken(extras.getString("text"), answer -> voice.answer(id, answer));
                } else if ("save_mini".equals(command.optString("kind")) && "pomodoro".equals(command.optString("id"))) {
                    host.miniApps.saveStock("pomodoro", command.getJSONObject("state"), false);
                    voice.answer(id, "Focus timer started.");
                } else voice.end();
                return true;
            }
            // A cold start can mount the transcript before its first layout,
            // when the renderer cannot tell that the user was at the end.
            // Follow only a full history load, never a later account check.
            JSONObject data = extras.optJSONObject("data");
            if (stock && "update".equals(action) && data != null && data.has("cards")) {
                final File loaded = workspace;
                page.post(() -> {
                    if (!host.platformClosed() && workspace == loaded && "chat".equals(page())
                        && state.optInt("thread_id") == 0 && state.optInt("card_offset") == 0)
                        toBottom(true);
                });
            }
            if (host.streams != null) host.streams.visibility(stock,state);
            if ("hide_browser".equals(command.optString("kind"))) {
                if (stock && event!=null && "window-hide".equals(event.optString("key")))
                    host.browser.hide();
                return true;
            }
            if ("restore_browser".equals(command.optString("kind"))) {
                if (stock && event!=null && "browser-shortcut".equals(event.optString("key")))
                    host.browser.restore();
                return true;
            }
            if ("open_browser_result".equals(command.optString("kind"))) {
                if (stock && event!=null && "preview".equals(event.optString("action")))
                    host.browser.openResult(command.optString("browser_id"));
                return true;
            }
            if ("open_browser".equals(command.optString("kind"))) {
                if ("open_app".equals(action))
                    return stock && reply.optBoolean("launch_ok") && "browser".equals(extras.optString("app_id"));
                if (stock && event!=null && "app-open-browser".equals(event.optString("key")))
                    host.browser.openManual();
                return true;
            }
            if ("open_app".equals(action)) {
                if (!stock || !reply.optBoolean("launch_ok")) return false;
                String kind=command.optString("kind");
                if ("new_alarm_draft".equals(kind)) {
                    host.clockActions.newDraft(0);
                    return true;
                }
                if ("launch_app".equals(kind)) {
                    if (prepared==null || !extras.getString("app_id").equals(command.optString("id"))) return false;
                    host.uiEffect(object("kind","hide_keyboard"));
                    prepared.run();
                    return true;
                }
                if (prepared!=null) return false;
            }
            if (command.optString("kind").startsWith("voice_")) {
                voice.handle(command, event, stock && mainChat());
            } else if (command.optString("kind").startsWith("release_")) {
                if (!wasCustom && !nowCustom && event != null)
                    ReleaseUpdates.get(host).event(host,event,command);
            } else if (command.optString("kind").startsWith("media_")) {
                if (host.streams != null && stock) host.streams.handle(command,event);
            } else if (command.optString("kind").startsWith("clock_")) {
                host.clockActions.handle(command, event, stock);
            } else host.uiEffect(command, stock && composerSubmit(event));
            return true;
        } catch (Exception error) {
            voice.end();
            android.util.Log.e("Collie", "UI bridge failed", error);
            if (host.selfUi!=null && host.selfUi.usingCustomUi()) {
                host.selfUi.enterSafeBoot("Custom UI renderer failed: "+MainActivity.safe(error));
                return false;
            }
            // Platform failures feed the same shared notice view. Avoid a
            // recursive render if the flexscript/compiler/renderer itself is unavailable.
            if (initialized && !action.equals("notice")) call("notice",object("text",MainActivity.safe(error)));
            return false;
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
    private boolean mainChat() {
        return state.optInt("thread_id") == 0 && state.optBoolean("voice_ready") &&
            (state.optString("mini_open").isEmpty() || "inline".equals(state.optString("window_mode")) ||
             "float".equals(state.optString("window_mode")));
    }
    boolean acceptsVoice(int lane) {
        flush();
        return !voice.active() && "chat".equals(page()) && state.optInt("thread_id") == lane &&
            state.optString("draft").isEmpty() && (state.optString("mini_open").isEmpty()
                || "inline".equals(state.optString("window_mode")) || "float".equals(state.optString("window_mode")));
    }
    void restoreDraft(File owner, String text, int lane) {
        onMain(() -> {
            if (!owner.equals(workspace)) return;
            flush();
            try { call("update", object("unsent", text).put("unsent_thread", lane)); }
            catch (JSONException error) { throw new IllegalArgumentException(error); }
        });
    }
    void dictation(String text, boolean send) {
        try { call("dictation", object("text", text).put("normalized", ClockText.normalize(text)).put("voice_launch", send)); }
        catch (JSONException error) { throw new IllegalArgumentException(error); }
    }
    void callInput(int id, String text, String normalized) {
        flush();
        if (!voice.active()) return;
        try { call("call_input", object("text", text).put("normalized", normalized).put("call_id", id)); }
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
        if (force && voice.active()) {
            flush();
            // The call panel and the new transcript can both change height
            // in this frame. Let Android measure them before following chat.
            page.postOnAnimation(() -> { if (voice.active()) page.bottom("chat-scroll", true); });
            return;
        }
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
    // Per-chat drafts survive switching workspaces. Menus, account screens
    // and permission prompts belong only to the current activity.
    JSONObject drafts() throws JSONException {
        flush();
        return draftFields(state);
    }
    static JSONObject draftFields(JSONObject data) throws JSONException {
        return new JSONObject().put("draft", data.optString("draft"))
            .put("thread_id", data.optInt("thread_id"))
            .put("thread_drafts", data.optJSONObject("thread_drafts"));
    }
    JSONObject navigation() {
        flush();
        try { return host.uiCall(new JSONObject().put("action","navigation").put("state",state)); }
        catch(Exception error) { return new JSONObject(); }
    }
    String page() { return state.optString("page","chat"); }
}
