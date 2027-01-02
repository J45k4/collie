package org.flexscript.collie;

import android.Manifest;
import android.app.KeyguardManager;
import android.content.pm.PackageManager;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.speech.RecognitionListener;
import android.speech.SpeechRecognizer;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** Owns exactly one foreground voice session. All observer callbacks run on the main thread. */
final class VoiceCall {
    static final int PERMISSION = 188;
    private final MainActivity host;
    private final CollieUi ui;
    private final Handler main = new Handler(Looper.getMainLooper());
    private final Runnable listen = this::listen;
    private final Runnable timeout = () -> fail("Speech recognition stopped responding. Try calling again.");
    private int id, serial, retries;
    private boolean requesting, waitingForFocus, ready, muted;
    private String phase = "";
    private Utterance input;
    private CallSpeaker speaker;
    private LivePeer peer;
    private JSONObject conversation;
    private String primary = "", primaryText = "", fallback = "";
    private final LinkedHashMap<Integer, Background> jobs = new LinkedHashMap<>();
    private int sequence;
    private String announcing = "";
    private final Runnable advance = this::advanceSpeech;
    private String pendingRequest = "", endingTurn = "";
    private final Runnable expireRequest = this::discardSpeech;
    private final Runnable spokenEnd = this::end;

    private void advanceSpeech() {
        if (peer == null || !active()) return;
        if (!foreground() || !hasMic()) { end(); return; }
        try {
            JSONObject out = liveTransition("advance");
            if (out.has("assistant")) host.voiceLine("assistant", out.getString("assistant"));
            if (out.has("send")) peer.send(out.getJSONObject("send"));
            monitorSpeech();
        } catch (Exception failure) { fail("Couldn’t continue spoken results."); }
    }

    VoiceCall(MainActivity host, CollieUi ui) {
        this.host = host;
        this.ui = ui;
    }

    boolean active() { return id != 0; }
    boolean live() { return active() && peer!=null && ready; }

    private void publish(String state) {
        phase = state;
        JSONObject call = new JSONObject();
        try {
            if (active()) {
                call.put("id", id).put("phase", phase).put("ready", ready).put("muted", muted).put("live", peer != null);
                if (!jobs.isEmpty()) {
                    JSONArray rows = new JSONArray();
                    for (Background job : jobs.values())
                        rows.put(new JSONObject().put("number", job.number).put("text", job.text).put("status", job.status));
                    call.put("jobs", rows);
                }
                if (!fallback.isEmpty()) call.put("reason", fallback);
                if (conversation != null && !conversation.optBoolean("task_reply"))
                    call.put("caption", conversation.optString("spoken"));
            }
        } catch (JSONException error) { throw new IllegalStateException(error); }
        ui.update(CollieUi.object("voice_call", call));
    }

    private boolean foreground() {
        KeyguardManager lock = host.getSystemService(KeyguardManager.class);
        return host.hardwareResumed && host.hasWindowFocus() && !host.platformClosed() &&
            !host.selfUi.usingCustomUi() && lock != null && !lock.isKeyguardLocked() && !lock.isDeviceLocked();
    }

    void handle(JSONObject command, JSONObject tap, boolean stock) {
        String kind = command.optString("kind");
        if (!stock || tap == null || tap.optInt("action_id") != id) return;
        if ("voice_send".equals(kind)) { sendText(command, tap); return; }
        if (!"click".equals(tap.optString("type")) || !kind.equals(tap.optString("action"))) return;
        if ("voice_stop".equals(kind)) {
            Background job = jobs.get(command.optInt("number"));
            if (active() && foreground() && job != null && ("voice_stop-" + job.number).equals(tap.optString("key")))
                job.work.stop();
            return;
        }
        if (!kind.equals(tap.optString("key"))) return;
        if ("voice_end".equals(kind)) { end(); return; }
        if (!foreground()) return;
        if (!active()) {
            if ("voice_start".equals(kind) && !requesting) start();
            return;
        }
        if ("fallback".equals(phase)) {
            if ("voice_android".equals(kind) && hasMic() && host.voiceIdle()) {
                fallback = "";
                publish("connecting");
                androidVoice();
            }
        } else if (peer != null) {
            if ("voice_mute".equals(kind) || "voice_unmute".equals(kind)) {
                muted = "voice_mute".equals(kind);
                peer.mute(muted);
                if (muted) discardSpeech();
                if (!active()) return;
                publish(phase);
            }
        } else if ("voice_skip".equals(kind) && "speaking".equals(phase)) {
            speaker.stop();
            next(350);
        } else if ("voice_mute".equals(kind) && !muted) {
            muted = true;
            releaseInput();
            publish(inReply() ? phase : "muted");
        } else if ("voice_unmute".equals(kind) && muted) {
            muted = false;
            if (inReply()) publish(phase);
            else next(0);
        }
    }

    private boolean hasPrimary() { return !primary.isEmpty() || !primaryText.isEmpty(); }

    // Only the stock editor's Send key or arrow can submit a typed turn.
    // The microphone's mute state never suppresses deliberate keyboard input.
    private void sendText(JSONObject command, JSONObject tap) {
        if (!active() || !ready || !foreground() || !hasMic()) return;
        String action = tap.optString("action"), key = tap.optString("key"), type = tap.optString("type");
        if (!("voice_send".equals(action) && "voice-send".equals(key) && "click".equals(type)) &&
            !("voice_draft".equals(action) && "voice-draft".equals(key) && "submit".equals(type))) return;
        String text = command.optString("text");
        if (text.trim().isEmpty() || text.getBytes(java.nio.charset.StandardCharsets.UTF_8).length > 16384) return;
        boolean background = live() && hasPrimary();
        if (live() ? !host.liveTaskAvailable(background) || (background && jobs.size() >= 8) || tooManyReplies()
                   : !host.voiceIdle() || "thinking".equals(phase) || speaker == null) {
            android.widget.Toast.makeText(host, "Wait a moment and tap Send again.", android.widget.Toast.LENGTH_SHORT).show();
            return;
        }
        try {
            if (background) {
                host.voiceLine("user", text);
                Background job = new Background("", text);
                jobs.put(job.number, job);
                publish(phase);
                ui.update(CollieUi.object("voice_draft", ""));
            } else {
                if (peer == null) {
                    releaseInput();
                    if ("speaking".equals(phase)) speaker.stop();
                } else primaryText = text;
                ui.update(CollieUi.object("voice_draft", ""));
                publish("thinking");
                ui.callInput(id, text, ClockText.normalize(text));
            }
            host.uiEffect(CollieUi.object("kind", "hide_keyboard"));
            ui.toBottom(true);
        } catch (JSONException failed) { fail("Couldn’t send the typed message."); }
    }

    private boolean inReply() { return "thinking".equals(phase) || "speaking".equals(phase); }

    private void start() {
        if (!host.voiceIdle()) {
            host.showNotice("Finish the current task before starting a call.");
            return;
        }
        id = ++serial;
        retries = 0;
        host.clockActions.cancelVoiceLaunch();
        host.uiEffect(CollieUi.object("kind", "hide_keyboard"));
        ui.page.setKeepScreenOn(true);
        publish("connecting");
        ui.toBottom(true);
        if (hasMic()) connect();
        else {
            requesting = true;
            try { host.requestPermissions(new String[]{Manifest.permission.RECORD_AUDIO}, PERMISSION); }
            catch (RuntimeException error) { requesting = false; fail("Couldn’t request microphone access."); }
        }
    }

    private boolean hasMic() {
        return host.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED;
    }

    void permissionResult() {
        if (!requesting) return;
        requesting = false;
        if (!active()) return;
        if (!hasMic()) {
            fail("Allow microphone access for Collie in Android settings to start a call.");
            return;
        }
        waitingForFocus = true;
        resume();
    }

    // The permission dialog can pause the activity and return before focus.
    // No other trip away from chat may automatically reopen the microphone.
    void resume() {
        if (!waitingForFocus || !host.hardwareResumed || !host.hasWindowFocus()) return;
        waitingForFocus = false;
        if (foreground()) connect(); else end();
    }

    void pause() {
        if (!active() || requesting || waitingForFocus) return;
        // Android can deliver an activity result (e.g. Clock) by pausing and
        // resuming a still-focused activity in one main-loop transaction.
        // Only a reply with the mic already closed may wait for that transaction.
        if (peer == null && inReply() && !host.hardwareResumed && host.hasWindowFocus()) {
            int owner = id;
            main.post(() -> { if (owner == id && !foreground()) end(); });
        } else end();
    }

    private void connect() {
        int owner = id;
        try {
            peer = host.livePeer(new LivePeer.Listener() {
                @Override public void event(String wire) {
                    if (owner == id && peer != null) receive(wire);
                }
                @Override public void failed(String reason) {
                    if (owner == id && peer != null) unavailable(reason);
                }
            });
            if (peer == null) { androidVoice(); return; }
            conversation = new JSONObject();
            publish("connecting");
            peer.start();
        } catch (Exception | LinkageError failure) { unavailable("Couldn’t connect"); }
    }

    private void unavailable(String reason) {
        if (ready || !foreground() || !hasMic()) {
            fail("GPT-Live call ended. " + reason + ".");
            return;
        }
        closeLive();
        muted = false;
        fallback = reason;
        publish("fallback");
    }

    private void receive(String wire) {
        if (!foreground() || !hasMic()) { end(); return; }
        try {
            String previous = conversation.optString("spoken");
            JSONObject result = MainActivity.stockUiCall(new JSONObject().put("action", "live_event")
                .put("wire", wire).put("call", conversation).put("muted", muted)
                .put("foreground_task", hasPrimary())
                .put("busy", !host.liveTaskAvailable(hasPrimary()) ||
                    (hasPrimary() && jobs.size() >= 8) || tooManyReplies()));
            conversation = result.getJSONObject("call");
            if (result.optBoolean("ended")) { unavailable("Session closed"); return; }
            monitorSpeech(result.optBoolean("speaking"));
            if (result.optBoolean("ready")) {
                ready = true;
                peer.startAudio(muted);
                publish("listening");
            }
            if (result.has("send")) peer.send(result.getJSONObject("send"));
            if (result.has("assistant")) host.voiceLine("assistant", result.getString("assistant"));
            if (result.has("user")) {
                String text = result.getString("user");
                String normalized = ClockText.normalize(text);
                if (hangup(normalized)) { end(); return; }
                if (result.has("task") && !muted) {
                    String request = result.getString("task");
                    if (primary.equals(request)) return;
                    for (Background job : jobs.values()) if (job.request.equals(request)) return;
                    if (result.optBoolean("background")) {
                        host.voiceLine("user", text);
                        Background job = new Background(request, text);
                        jobs.put(job.number, job);
                        publish(phase);
                    } else {
                        primary = request;
                        publish("thinking");
                        ui.callInput(id, text, normalized);
                    }
                    ui.toBottom(true);
                    return;
                }
                host.voiceLine("user", text);
            }
            if (!previous.equals(conversation.optString("spoken"))) publish(phase);
            if (result.has("assistant") || result.has("user")) ui.toBottom(true);
        } catch (Exception bad) { fail("Couldn’t continue the GPT-Live call."); }
    }

    // Reserve room for every accepted task even if the caller has paused
    // playback or the peer has stopped sending assistant turn boundaries.
    private boolean tooManyReplies() {
        JSONArray pending = conversation.optJSONArray("answers");
        return pending != null && pending.length() + jobs.size() + (hasPrimary() ? 1 : 0) >= 16;
    }

    // For a short "hang up" GPT-Live can acknowledge the phrase and wait
    // for the client before sending turn.done. Only a local disconnect may
    // use provisional words, after a reply and a pause for corrections.
    private void monitorSpeech() { monitorSpeech(false); }
    private void monitorSpeech(boolean speaking) {
        String current = conversation.optString("announcing");
        JSONArray pending = conversation.optJSONArray("answers");
        if (current.isEmpty() && pending != null && pending.length() != 0 &&
                conversation.optString("user").isEmpty()) current = "waiting.";
        if (!announcing.equals(current) || (speaking && !current.isEmpty())) {
            main.removeCallbacks(advance);
            announcing = current;
            // Only expire a silent peer. A long spoken answer can produce
            // transcript events for much longer than fifteen seconds.
            if (!current.isEmpty()) main.postDelayed(advance, 15000);
        }
        String request = conversation.optString("request");
        if (!pendingRequest.equals(request)) {
            pendingRequest = request;
            main.removeCallbacks(expireRequest);
            if (!request.isEmpty()) main.postDelayed(expireRequest, 15000);
        }
        boolean replying = !request.isEmpty() || !conversation.optString("spoken").isEmpty();
        String ending = replying && !muted && hangup(ClockText.normalize(conversation.optString("heard")))
            ? conversation.optString("user") : "";
        if (!endingTurn.equals(ending)) {
            endingTurn = ending;
            main.removeCallbacks(spokenEnd);
            if (!ending.isEmpty()) main.postDelayed(spokenEnd, 1000);
        }
    }

    private void discardSpeech() {
        if (peer == null || conversation == null) return;
        try {
            JSONObject result = liveTransition("discard");
            monitorSpeech();
            if (result.has("send")) peer.send(result.getJSONObject("send"));
        } catch (Exception failed) { fail("Couldn’t pause the GPT-Live call."); }
    }

    private JSONObject liveTransition(String action) throws Exception {
        JSONObject result = MainActivity.stockUiCall(new JSONObject().put("action", "live_event")
            .put("call", conversation).put(action, true));
        conversation = result.getJSONObject("call");
        return result;
    }

    private void closeLive() {
        main.removeCallbacks(advance);
        announcing = "";
        for (Background job : jobs.values()) job.work.detach();
        if (host.browser!=null) for (LocalBrowser tab:host.browser.tabs) tab.callEnded();
        jobs.clear();
        main.removeCallbacks(expireRequest);
        main.removeCallbacks(spokenEnd);
        pendingRequest = endingTurn = "";
        LivePeer old = peer;
        peer = null;
        if (old != null) old.cancel();
        if (conversation != null && !conversation.optString("spoken").isEmpty()) {
            try { host.voiceLine("assistant", liveTransition("closing").optString("assistant")); }
            catch (Exception ignored) {}
        }
        primary = primaryText = fallback = "";
        conversation = null;
    }

    private void androidVoice() {
        if (!SpeechRecognizer.isRecognitionAvailable(host)) {
            fail("Enable a speech recognition service in Android settings to use Android voice.");
            return;
        }
        int owner = id;
        try {
            speaker = new CallSpeaker(host, () -> {
                if (owner == id) { ready = true; next(0); }
            }, () -> {
                if (owner == id) next(350);
            }, reason -> {
                if (owner == id) fail(reason);
            });
        } catch (RuntimeException unavailable) { fail("Check Android’s text-to-speech settings, then call again."); }
    }

    private void next(long delay) {
        publish(muted ? "muted" : "connecting");
        if (ready && !muted) main.postDelayed(listen, delay);
    }

    private void listen() {
        if (!active() || muted || !ready || input != null || inReply()) return;
        if (!foreground() || !hasMic() || !host.voiceIdle()) { end(); return; }
        try {
            Utterance active = new Utterance();
            input = active;
            main.postDelayed(timeout, 15000);
            Runnable release = host.listenForCall(active);
            if (input == active) active.release = release; else release.run();
        } catch (RuntimeException unavailable) { fail("Couldn’t start Android speech recognition."); }
    }

    // Per-listen identity discards late results after mute, hang-up or a retry.
    private final class Utterance implements RecognitionListener {
        Runnable release;
        @Override public void onReadyForSpeech(Bundle params) {
            if (input != this) return;
            main.removeCallbacks(timeout);
            main.postDelayed(timeout, 90000);
            publish("listening");
        }
        @Override public void onEndOfSpeech() {
            if (input != this) return;
            main.removeCallbacks(timeout);
            main.postDelayed(timeout, 15000);
            publish("processing");
        }
        @Override public void onResults(Bundle results) {
            if (input != this) return;
            releaseInput();
            retries = 0;
            ArrayList<String> words = results == null ? null : results.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION);
            String text = words == null || words.isEmpty() || words.get(0) == null ? "" : words.get(0).trim();
            if (text.isEmpty()) next(600); else heard(text);
        }
        @Override public void onError(int error) {
            if (input != this) return;
            releaseInput();
            if (error == SpeechRecognizer.ERROR_SPEECH_TIMEOUT || error == SpeechRecognizer.ERROR_NO_MATCH) {
                retries = 0;
                next(600);
            } else if ((error == SpeechRecognizer.ERROR_RECOGNIZER_BUSY || error == SpeechRecognizer.ERROR_NETWORK ||
                        error == SpeechRecognizer.ERROR_NETWORK_TIMEOUT) && ++retries <= 3) {
                publish("retry");
                main.postDelayed(listen, retries * 1000L);
            } else if (error == SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS || error == SpeechRecognizer.ERROR_AUDIO) {
                fail("Couldn’t use the microphone. Check microphone access and try again.");
            } else fail("Speech recognition is unavailable. Check your connection and Android speech settings.");
        }
        @Override public void onBeginningOfSpeech() {}
        @Override public void onRmsChanged(float rms) {}
        @Override public void onBufferReceived(byte[] bytes) {}
        @Override public void onPartialResults(Bundle partial) {}
        @Override public void onEvent(int type, Bundle params) {}
    }

    private static boolean hangup(String normalized) {
        return "hang up".equals(normalized) || "end call".equals(normalized) || "end the call".equals(normalized);
    }
    private void heard(String text) {
        String normalized = ClockText.normalize(text);
        if (hangup(normalized)) {
            end();
            return;
        }
        if (!foreground() || !hasMic() || !host.voiceIdle()) { end(); return; }
        if (text.length() > 4096) { fail("That message was too long. Try a shorter request."); return; }
        publish("thinking");
        ui.callInput(id, text, normalized);
        ui.toBottom(true);
    }

    private final class Background {
        final int owner = id, number = ++sequence;
        final String request, text;
        final WorkerManager.VoiceJob work;
        String status = "starting";
        Background(String request, String text) {
            this.request = request;
            this.text = text;
            work = host.voiceWorkers().startVoice(text, this::update);
        }
        void update(JSONObject event) {
            boolean here = owner == id && peer != null && jobs.get(number) == this;
            if (!event.optBoolean("finished") && !event.has("declined")) {
                status = event.optString("status");
                if (here) publish(phase);
                return;
            }
            if (here) jobs.remove(number);
            try {
                JSONObject result = MainActivity.stockUiCall(new JSONObject().put("action", "live_report")
                    .put("report", event).put("number", number));
                // The manager already verified the workspace. A previous
                // call can still write to chat but never to the new peer.
                host.voiceLine("assistant", result.getString("card"),
                    "done".equals(event.optString("status")) ? work.browserResult : null);
                if (here && owner == id && peer != null) {
                    announce(request, text, result.getString("speech"));
                    if (owner == id) { publish(phase); ui.toBottom(true); }
                }
            } catch (Exception failed) {
                if (here) fail("Couldn’t send the result to GPT-Live.");
            }
        }
    }
    private void announce(String request, String question, String text) throws Exception {
        if (!foreground() || !hasMic()) { end(); return; }
        JSONObject result = MainActivity.stockUiCall(new JSONObject().put("action", "live_event")
            .put("call", conversation).put(request.isEmpty() ? "typed" : "completed", request.isEmpty() ? question : request)
            .put("text", text));
        conversation = result.getJSONObject("call");
        if (result.has("send")) peer.send(result.getJSONObject("send"));
        monitorSpeech();
    }
    void answer(int owner, String reply) {
        if (owner != id || !"thinking".equals(phase)) return;
        if (!foreground()) { end(); return; }
        if (peer != null) {
            String result = reply == null ? "The task did not finish. Ask the caller to check chat."
                : reply.isEmpty() ? "The user stopped this task." : reply;
            try {
                String request = primary, question = primaryText;
                primary = primaryText = "";
                announce(request, question, result);
                if (owner == id) publish("listening");
            } catch (Exception failed) { fail("Couldn’t send the result to GPT-Live."); }
            return;
        }
        if (reply == null) { end(); return; }
        if (reply.isEmpty()) { next(350); return; }
        publish("speaking");
        speaker.speak(reply);
    }

    private void releaseInput() {
        main.removeCallbacks(listen);
        main.removeCallbacks(timeout);
        Utterance mic = input;
        input = null;
        if (mic != null && mic.release != null) mic.release.run();
    }

    private void fail(String reason) {
        end();
        host.showNotice(reason);
    }

    void end() {
        if (!active()) return;
        id = 0;
        ready = muted = waitingForFocus = false;
        closeLive();
        releaseInput();
        if (speaker != null) { speaker.close(); speaker = null; }
        ui.page.setKeepScreenOn(false);
        publish("");
    }
}
