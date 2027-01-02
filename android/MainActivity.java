package org.flexscript.collie;

import android.app.Activity;
import android.content.Intent;
import android.content.pm.ApplicationInfo;
import android.net.Uri;
import android.os.Bundle;
import android.speech.RecognitionListener;
import android.speech.RecognizerIntent;
import android.speech.SpeechRecognizer;
import android.util.AtomicFile;
import android.view.View;
import android.view.WindowInsets;
import android.widget.*;
import java.io.*;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.UUID;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;
import org.json.*;

/**
 * Android owns lifecycle, TLS and widgets. Shared Flexscript owns the protocol,
 * compiler, checked VM, database, limits and compaction format.
 */
public class MainActivity extends Activity {
    static {
        System.loadLibrary("collie");
        System.loadLibrary("collie_ui");
    }
    private static native long nativeCall(
        long op, ByteBuffer input, long size, ByteBuffer output, ByteBuffer session);
    private static native long nativeUiCall(ByteBuffer input,long size,ByteBuffer output);
    private static native long nativeUiVmCall(
        ByteBuffer image, long imageSize, long op, ByteBuffer input, long size, ByteBuffer output);
    private static native void nativeCancel();
    private static native void nativeBegin();
    // Called synchronously by the trusted native broker, never by raw guest FFI.
    private static volatile SelfUiManager SELF_UI;
    private static volatile MiniAppManager MINI_APPS;
    private static byte[] vmHttpGet(byte[] url) { return VmInternet.get(url); }
    private static byte[] vmHardware(byte[] request) { return VmHardware.call(request); }
    private static byte[] vmSelfUi(byte[] request) {
        try {
            String raw = new String(request, StandardCharsets.UTF_8);
            if (raw.contains("\"self_app_\"")) {
                MiniAppManager apps = MINI_APPS;
                return apps == null ? "{\"error\":\"Mini-app manager unavailable.\"}".getBytes(StandardCharsets.UTF_8) : apps.handleBridge(request);
            }
            JSONObject obj = new JSONObject(raw);
            if (obj.optString("op", "").startsWith("self_app_")) {
                MiniAppManager apps = MINI_APPS;
                return apps == null ? "{\"error\":\"Mini-app manager unavailable.\"}".getBytes(StandardCharsets.UTF_8) : apps.handleBridge(request);
            }
        } catch (Exception ignored) {}
        SelfUiManager m = SELF_UI;
        return m == null ? "{\"error\":\"Self-UI manager unavailable.\"}".getBytes(StandardCharsets.UTF_8) : m.handleBridge(request);
    }
    private static byte[] vmViewImage(byte[] bytes) { return VmViews.capture(bytes); }
    private static byte[] vmImageBytes(byte[] id) {
        try {
            return VmViews.snapshotBytes(id);
        } catch (Exception e) {
            return null;
        }
    }
    private static final Object ENGINE = new Object(), UI_ENGINE = new Object();
    private static final ByteBuffer UI_OUTPUT = ByteBuffer.allocateDirect(8*1024*1024);
    private static final int LIMIT = 8 * 1024 * 1024;
    private static final ByteBuffer NATIVE_OUTPUT = ByteBuffer.allocateDirect(LIMIT);
    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private volatile boolean stopped, busy, destroyed;
    private volatile Thread nativeThread, turnThread;
    private CollieUi ui;
    AppWindowHost appWindows() { return ui.windows; }
    StreamPlayback streams;
    JSONObject streamCall(JSONObject request) throws Exception {
        return stockUiCall(request.put("action",request.has("sdp") ? "stream_offer" : "stream_pairing"));
    }
    final ClockActions clockActions = new ClockActions(this);
    void clockCard(JSONObject value) { ui.update(CollieUi.object("clock_alarm", value)); }
    private boolean canOpenChat() {
        return !browser.busy() && pendingExecution == null && !accountBusy()
            && !openAiLogin.isRunning() && !miniApps.isRunning();
    }
    boolean canStartVoiceChat() {
        if (!canOpenChat() || !ui.acceptsVoice(0) || harness.optJSONObject("pending") != null) return false;
        try { return !hasChat(messages, archive, cards, pendingAttachments, ui.drafts()); }
        catch (JSONException error) { return false; }
    }
    boolean voiceIdle() {
        return !busy && !savingGoKey && !changingDesktop && pendingExecution == null &&
            !selfUi.usingCustomUi() && !miniApps.isRunning() && !openAiLogin.isRunning();
    }
    boolean liveTaskAvailable(boolean ownsTurn) {
        // A foreground tool may have a pending execution while it runs.
        // Speech never resolves a prompt or takes over an unrelated turn.
        return workers != null && !permissionPrompts.pending() && (voiceIdle() ||
            (ownsTurn && busy && !savingGoKey && !changingDesktop && !selfUi.usingCustomUi() &&
                !miniApps.isRunning() && !openAiLogin.isRunning()));
    }
    WorkerManager voiceWorkers() { return workers; }
    boolean onLiveCall() { return ui!=null && ui.voice.live(); }

    LivePeer livePeer(LivePeer.Listener listener) throws Exception {
        if (!desktopAccounts.enabled() && !accounts.hasAuthentication()) return null;
        cancelIdleSummary();
        JSONArray recent = new JSONArray();
        for (int i = cards.length() - 1; i >= 0 && recent.length() < 8; --i) {
            JSONObject row = cards.optJSONObject(i);
            if (row == null || row.optInt("thread_id") != 0 || row.has("attachments") &&
                    row.optJSONArray("attachments") != null && row.optJSONArray("attachments").length() != 0) continue;
            String role = row.optString("kind"), text = row.optString("text");
            if (("assistant".equals(role) || "user".equals(role)) && !text.isEmpty() && text.length() <= 4096)
                recent.put(new JSONObject().put("kind", role).put("text", text));
        }
        JSONArray history = new JSONArray();
        for (int i = recent.length() - 1; i >= 0; --i) history.put(recent.get(i));
        PlatformTask job = new PlatformTask(this, session, -1, null);
        return new LivePeer(this, new LivePeer.Signal() {
            public String exchange(JSONObject offer) throws Exception {
                try { return modelClient.live(offer, job); }
                finally { job.close(); }
            }
            public void cancel() { job.cancel(); }
        }, history, listener, null);
    }

    // Conversation-only voice turns need no extra model request. Append only
    // finalized text, never in the middle of a tool call and its observation.
    private final java.util.concurrent.LinkedBlockingQueue<JSONObject> voiceLines = new java.util.concurrent.LinkedBlockingQueue<>();
    void voiceLine(String role, String text) throws JSONException {
        voiceLine(role,text,null);
    }
    void voiceLine(String role,String text,JSONObject browserResult) throws JSONException {
        if (text.isEmpty() || destroyed) return;
        voiceLines.add(new JSONObject().put("kind", role).put("text", text).put("browser_result",browserResult)
            .put("local_stamp", java.time.LocalDateTime.now().format(MESSAGE_TIME)));
        flushVoiceLines();
    }
    private void previewVoiceLines() {
        // These are temporary until the coordinator reaches a safe boundary.
        JSONArray preview = new JSONArray();
        int skip = voiceLines.size() - 6;
        for (JSONObject card : voiceLines) if (skip-- <= 0) preview.put(card);
        ui.update(CollieUi.object("voice_preview", preview));
    }
    private boolean appendVoiceLines(JSONArray added) throws JSONException {
        java.util.ArrayList<JSONObject> batch = new java.util.ArrayList<>();
        if (voiceLines.drainTo(batch) == 0) return false;
        JSONArray history = messages, saved = archive;
        if (harness.optInt("active_thread") != 0) {
            JSONObject main = harness.getJSONObject("thread_contexts").getJSONObject("0");
            history = main.getJSONArray("messages");
            saved = main.getJSONArray("archive");
        }
        harness.remove("idle_summary");
        // Keep the model's completed turn intact. Only the unpublished final
        // card can move, so existing thread links retain their card numbers.
        Object answer = added == null ? null : cards.remove(cards.length() - 1);
        if (added != null) added.remove(added.length() - 1);
        for (JSONObject card : batch) {
            JSONObject message = new JSONObject().put("role", card.getString("kind")).put("content", card.getString("text"));
            history.put(message);
            saved.put(message);
            cards.put(card);
            if (added != null) added.put(card);
            else renderCard(card);
        }
        if (added != null) {
            cards.put(answer);
            added.put(answer);
        }
        return true;
    }
    private void flushVoiceLines() {
        if (voiceLines.isEmpty() || destroyed) return;
        if (busy || pendingExecution != null) {
            previewVoiceLines();
            return;
        }
        cancelIdleSummary();
        try {
            appendVoiceLines(null);
            previewVoiceLines();
            save();
        } catch (Exception failed) {
            voiceLines.clear();
            showError("Couldn’t save the call transcript.");
        }
    }

    /** A single Android recognition session. The caller owns its cancellation. */
    Runnable listenForCall(RecognitionListener listener) {
        SpeechRecognizer mic = SpeechRecognizer.createSpeechRecognizer(this);
        Runnable release = () -> {
            try { mic.cancel(); } catch (RuntimeException ignored) {}
            try { mic.destroy(); } catch (RuntimeException ignored) {}
        };
        try {
            mic.setRecognitionListener(listener);
            mic.startListening(new Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
                .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
                .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, false)
                .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1));
            return release;
        } catch (RuntimeException unavailable) {
            release.run();
            throw unavailable;
        }
    }

    void submitSpoken(String text, java.util.function.Consumer<String> reply) {
        if (!voiceIdle()) { reply.accept(null); return; }
        if (clockActions.offer(text, 0)) { reply.accept(clockActions.spokenReceipt()); return; }
        if (needsChatLogin()) {
            reply.accept(null);
            if (pendingAttachments.length() == 0) ui.restoreDraft(session, text, 0);
            showNotice("Sign in with ChatGPT before sending a message");
            return;
        }
        // A spoken turn never submits or clears the composer's draft or attachments.
        begin(0, () -> {
            try { turn(text, null); }
            catch (Exception e) { throw new RuntimeException(e); }
        }, reply);
    }
    void voiceResult(String text, int lane, boolean send) {
        if (send) {
            if (lane != 0 || !canStartVoiceChat()) {
                showNotice("Chat changed. Open Collie Voice again to send a request.");
                return;
            }
        } else if (busy || pendingExecution != null || pendingAttachments.length() > 0 || !ui.acceptsVoice(lane)) return;
        if (!clockActions.offer(text, lane)) ui.dictation(text, send);
        ui.page.post(() -> ui.toBottom(true));
    }
    @Override public void onWindowFocusChanged(boolean focused) {
        super.onWindowFocusChanged(focused);
        if (ui != null) {
            if (focused) ui.voice.resume(); else ui.voice.pause();
        }
        if (focused) clockActions.resumeVoice();
    }
    SelfUiManager selfUi;
    MiniAppManager miniApps;
    private FrameLayout navigation;
    private LinearLayout selfUiBanner;
    private TextView selfUiBannerText;
    private LinearLayout selfUiBannerActions;
    private Runnable trialCountdown;
    private int trialSecondsLeft;
    private WorkerManager workers;
    private String lastWorkers = "";
    private boolean lastWorkersActive;
    private AccountStore accounts;
    private ModelAccounts modelAccounts;
    private DesktopAccounts desktopAccounts;
    private boolean changingDesktop;
    ModelClient modelClient;
    private boolean savingGoKey;
    private OpenAiLogin openAiLogin;
    private ApprovalWatcher approvalWatcher;
    private PhoneControlBar phoneControls;
    BrowserSessions browser;
    private android.window.OnBackInvokedCallback uiBack;
    private JSONObject pendingExecution;
    private JSONObject harness = new JSONObject();
    private volatile PlatformTask activeTask;
    private final android.os.Handler summaryTimer = new android.os.Handler(android.os.Looper.getMainLooper());
    private final Runnable summaryWake = this::startIdleSummary;
    // Serialize local commits with cancellation and workspace switches. Never
    // hold this lock while calling the engine or waiting for the network.
    private final Object summaryGuard = new Object();
    private volatile PlatformTask summaryTask;
    PhonePixels phoneTurn(File workspace) {
        PlatformTask task=activeTask;
        return task!=null && task.root.equals(workspace) && ownsPermissionRequest(workspace) ? task.phone : null;
    }
    final HardwareConsent hardwareConsent = new HardwareConsent(this);
    volatile boolean hardwareVisible,hardwareResumed;
    final PermissionPrompts permissionPrompts = new PermissionPrompts(this);
    private volatile JSONObject permissions = new JSONObject();
    private volatile HardwareNetwork.ModelRoute modelRoute;
    private String modelNetwork = "default";
    private String sessionId;
    private File session;
    private JSONArray messages = new JSONArray(), archive = new JSONArray(),
                      cards = new JSONArray();
    private JSONArray pendingAttachments = new JSONArray();
    private JSONObject usage;
    private int anchor;

    private static ByteBuffer buffer(byte[] bytes, boolean nul) {
        ByteBuffer b = ByteBuffer.allocateDirect(bytes.length + (nul ? 1 : 0));
        b.put(bytes);
        if (nul)
            b.put((byte) 0);
        b.rewind();
        return b;
    }
    private JSONObject engine(int op, JSONObject request) throws Exception {
        return engineAt(session, op, request);
    }
    JSONObject engineAt(File workspace, int op, JSONObject request) throws Exception {
        byte[] input = request.toString().getBytes(StandardCharsets.UTF_8);
        ByteBuffer out = NATIVE_OUTPUT;
        long n;
        byte[] bytes;
        synchronized (ENGINE) {
            out.clear();
            nativeThread = Thread.currentThread();
            nativeBegin();
            if (request.optBoolean("_cancel_before_run"))
                nativeCancel();
            if (op == 3) { VmInternet.begin();VmHardware.startProgram(); }
            VmViews.begin(workspace);VmHardware.begin(this,workspace);
            try {
                n = nativeCall(
                    op, buffer(input, true), input.length, out,
                    buffer(workspace.getAbsolutePath().getBytes(StandardCharsets.UTF_8), true));
                if (n < 0 || n > LIMIT)
                    throw new IOException("Native engine failed (" + n + ").");
                bytes = new byte[(int)n];
                out.get(bytes);
            } finally {
                VmViews.end();VmHardware.end();
                nativeThread = null;
            }
        }

        JSONObject result = new JSONObject(new String(bytes, StandardCharsets.UTF_8));
        if (result.has("error")) {
            if (op == 8 && "stream".equals(request.optString("action"))) {
                if (result.optBoolean("key_rejected")) throw new ModelClient.Rejected(403);
                if (result.optBoolean("usage_limit"))
                    throw new ModelAccounts.Limit(result.getString("error"), result.optLong("resets_at"));
            }
            throw new IOException(result.getString("error"));
        }
        return result;
    }
    JSONObject uiVmCall(ByteBuffer image, int imageSize, int op, JSONObject request) throws Exception {
        byte[] input=request.toString().getBytes(StandardCharsets.UTF_8), bytes;
        synchronized(UI_ENGINE) {
            UI_OUTPUT.clear();
            long size=nativeUiVmCall(image,imageSize,op,buffer(input,true),input.length,UI_OUTPUT);
            if(size<0 || size>LIMIT) throw new IOException("Custom UI VM failed ("+size+").");
            bytes=new byte[(int)size];UI_OUTPUT.get(bytes);
        }
        JSONObject result=new JSONObject(new String(bytes,StandardCharsets.UTF_8));
        if(result.has("error")) throw new IOException(result.getString("error"));
        return result;
    }
    static JSONObject stockUiCall(JSONObject request) throws Exception {
        byte[] input=request.toString().getBytes(StandardCharsets.UTF_8), bytes;
        synchronized(UI_ENGINE) {
            UI_OUTPUT.clear();long size=nativeUiCall(buffer(input,true),input.length,UI_OUTPUT);
            if(size<0 || size>LIMIT) throw new IOException("Native UI failed ("+size+").");
            bytes=new byte[(int)size];UI_OUTPUT.get(bytes);
        }
        JSONObject result=new JSONObject(new String(bytes,StandardCharsets.UTF_8));
        if(result.has("error")) throw new IOException(result.getString("error"));
        return result;
    }
    JSONObject uiCall(JSONObject request) throws Exception {
        if (selfUi != null && selfUi.usingCustomUi()) {
            try {
                return uiVmCall(selfUi.activeImage(), selfUi.activeImageSize(), 11, request);
            } catch (Exception error) {
                android.util.Log.e("Collie", "Custom UI VM failed; entering Safe Boot", error);
                selfUi.enterSafeBoot("Custom UI VM failed: " + safe(error));
            }
        }
        return stockUiCall(request);
    }
    private JSONObject providerConfig() throws JSONException {
        JSONObject config = new JSONObject().put("has_local_utc_offset", true)
            .put("local_utc_offset", java.time.OffsetDateTime.now().getOffset().getTotalSeconds());
        if (modelAccounts != null && (desktopAccounts == null ? modelAccounts.usingGo()
                : desktopAccounts.usingGo(modelAccounts.usingGo()))) config.put("provider", ModelAccounts.GO);
        return config;
    }
    JSONObject workerConfig(File workspace, long id) throws JSONException {
        JSONObject config = providerConfig()
            .put("permissions", new JSONObject(permissions.toString()))
            .put("agent_id", id)
            .put("local_phone", id==0 && android.os.Build.VERSION.SDK_INT>=34)
            .put("workspace_file", new File(workspace, "agent.flexdb").getAbsolutePath());
        if (id == 0) config.put("local_stamp", java.time.LocalDateTime.now().format(MESSAGE_TIME));
        PlatformTask voice=workers!=null && id>0 ? workers.runningTask(id) : null;
        if (voice!=null && voice.voiceBrowser() && workspace.equals(voice.root) && ownsPermissionRequest(workspace)
                && browser!=null && !selfUi.usingCustomUi()) {
            config.put("voice_browser",voice.voiceSlot).put("delegation_turn",voice.turn)
                .put("local_browser",true).put("launch_apps",new JSONObject());
            browser.configure(config,voice,workspace);
            return config;
        }
        PlatformTask owner=activeTask;
        if (owner!=null && !owner.cancelled && !owner.closed &&
                workspace.equals(owner.root) && ownsPermissionRequest(workspace)) {
            config.put("delegation_turn",owner.turn);
            if (id == 0 && miniApps != null && !selfUi.usingCustomUi()) {
                config.put("local_browser",browser!=null && !owner.phone.requested());
                miniApps.addLaunchApps(config, streams != null);
            }
            if (browser!=null) browser.configure(config,owner,workspace);
            if (owner.browserAttempts!=0 || (browser!=null && browser.busy())) {
                config.put("local_phone",false);
            } else if (owner.phone.available()) config.put("delegation_target","this_phone");
            else if (id==0 && owner.phone.requested()) config.put("phone_control_error",owner.phone.endReason());
        } else if (browser!=null && ownsPermissionRequest(workspace)) browser.configure(config,null,workspace);
        return config;
    }
    void openAppFromChat(PlatformTask task, JSONObject signal) throws Exception {
        String id = signal.getString("app_id");
        int slot=BrowserSessions.slot(id);
        boolean local=slot!=0;
        if (task!=delegationOwner(task.root,signal.getString("turn"),task.id) ||
                (task.id!=0 && (!local || !task.voiceBrowser() || slot!=task.voiceSlot)))
            throw new IOException("Only the active chat or an assigned call browser can open apps.");
        if (local && signal.optBoolean("custom")) throw new IOException("Invalid browser launch.");
        if (local && browser.shared(task,slot)) return;
        Runnable prepared = local ? null : miniApps.prepareFromChat(id, signal.optBoolean("custom"));
        FutureTask<Boolean> launch = new FutureTask<>(() -> {
            boolean owner=task.id==0 ? activeTask==task : task.voiceBrowser() && onLiveCall();
            if (!owner || task.cancelled || task.closed || !ownsPermissionRequest(task.root)
                || !hardwareResumed || !hasWindowFocus() || selfUi.usingCustomUi() || miniApps.isRunning()
                || (!local && browser.visible()))
                return false;
            if (local && browser.visible()) return true;
            return ui.openFromChat(local ? "browser" : id, prepared);
        });
        runOnUiThread(launch);
        try {
            if (!launch.get(8, TimeUnit.SECONDS))
                throw new IOException("Keep the main Collie chat visible to open this app.");
        } finally {
            launch.cancel(false);
        }
        if (local) browser.request(task,slot);
    }
    void cancelBrowserTurn(PlatformTask task) {
        if (activeTask==task && !task.cancelled) cancel();
        else if (task.id>0 && workers!=null && workers.runningTask(task.id)==task) workers.action("cancel",task.id);
    }
    void cancelBrowserWorker(File root,String turn,long id) {
        if (browser!=null) browser.cancelDelegate(root,turn,id);
    }
    PlatformTask delegationOwner(File workspace,String turn,long id) throws Exception {
        PlatformTask owner=id==0 ? activeTask : workers!=null ? workers.runningTask(id) : null;
        if (id!=0 && (owner==null || !owner.voiceBrowser())) throw new IOException("Call browser has ended.");
        if (owner==null || !workspace.equals(owner.root) || !owner.turn.equals(turn) || !ownsPermissionRequest(workspace))
            throw new IOException("The original conversation turn has ended.");
        owner.checkTurn();
        return owner;
    }
    private JSONObject loadPermissions(Object saved) throws Exception {
        JSONObject result = engine(8, new JSONObject()
                                          .put("config", config())
                                          .put("action", "permissions")
                                          .put("saved", saved == null ? JSONObject.NULL : saved));
        return result.getJSONObject("policy");
    }
    boolean workersAllowed() { return permissions.optBoolean("workers"); }
    boolean permissionNeedsPrompt(String key) { return "ask".equals(permissions.opt(key)) && !"auto_review".equals(permissions.opt("approval_reviewer")); }
    boolean ownsPermissionRequest(File workspace) { return workspace.equals(session) && !destroyed; }

    void browserTabs(String id,JSONObject ids) {
        if (destroyed || ui==null) return;
        JSONObject data=CollieUi.object("browser_tab",id);
        try { data.put("browser_tabs",ids); }
        catch (JSONException impossible) { throw new IllegalStateException(impossible); }
        ui.update(data);
        if (!id.isEmpty()) ui.toBottom(false);
    }
    void showPermissionRequest(JSONObject request) {
        if (!destroyed) ui.update(CollieUi.object("permission_request",request));
    }
    void savePermission(String key,Object value) throws Exception {
        cancelIdleSummary();
        harness.remove("idle_summary");
        JSONObject previous=permissions;
        try {
            // A running program holds ENGINE, possibly while waiting for the
            // device being revoked. Use the independent, trusted stock host
            // to evaluate the same policy before cancelling that program.
            JSONObject change=stockUiCall(new JSONObject()
                .put("action","permission_update").put("saved",previous)
                .put("key",key).put("value",value));
            JSONArray revoked=change.getJSONArray("revoked");
            boolean backgroundCleanupFailed=false;
            for(int i=0;i<revoked.length();i++) if(revoked.getString(i).equals("nfc")) {
                try { HardwareHceBackground.revoke(this,session); }
                catch(Exception cleanup) { backgroundCleanupFailed=true; }
            }
            permissions=change.getJSONObject("policy");save();
            if(revoked.length()>0 && nativeThread!=null) {
                nativeCancel();VmInternet.cancel();VmHardware.cancel();
            }
            for(int i=0;i<revoked.length();i++) {
                String name=revoked.getString(i);
                PhonePixels phone=phoneTurn(session);
                if(phone!=null && (name.equals("accessibility") || name.equals("screen_capture"))) phone.end();
                if (browser!=null && (name.equals("workers") || name.equals("internet"))) browser.permissionChanged();
                VmHardware.revoke(session,name);
            }
            updateUiFacts();if(key.equals("permission_profile") || key.equals("approval_reviewer")) permissionPrompts.changed();
            if(backgroundCleanupFailed) ui.notice("NFC access is disabled. Android could not finish removing the background card.");
        } catch(Exception error) { permissions=previous;updateUiFacts();throw error; }
    }
    boolean accountBusy() {
        return busy || savingGoKey || changingDesktop || (workers != null && workers.hasActive());
    }
    void releaseStatus(JSONObject facts) { ui.update(CollieUi.object("app_update",facts)); }
    boolean prepareReleaseInstall() {
        if (destroyed || !hardwareResumed || selfUi.usingCustomUi()) return false;
        // Imports persist their files and attachment list with the conversation.
        // Flush the composer without cancelling work before Android's confirmation.
        try { saveDrafts(); return true; }
        catch (Exception failed) { ui.notice("Couldn’t save your draft. Installation paused."); return false; }
    }
    boolean hasAuthentication() {
        return hasPhoneLogin() || (desktopAccounts != null && desktopAccounts.enabled());
    }
    private boolean hasPhoneLogin() {
        return accounts != null && (accounts.hasAuthentication() || modelAccounts.usingGo());
    }
    // Keep recovery attached to the saved transcript. A new rejection appends a
    // new card and must never inherit permission to retry the previous one.
    private void saveLoginRecovery(boolean restored) throws JSONException {
        int through = restored ? cards.length() : 0;
        if (through == harness.optInt("login_restored_through")) return;
        harness.put("login_restored_through", through);
        final File owner = session;
        final JSONObject conversation = harness;
        worker.execute(() -> {
            if (destroyed || session != owner || harness != conversation) return;
            try { save(); }
            catch (Exception error) { showNotice("Couldn’t save the sign-in status for this conversation."); }
        });
    }

    private void publishAccount(boolean loginUpdated) throws JSONException {
        JSONObject facts = modelAccounts.facts(new JSONObject())
                .put("desktop_link", desktopAccounts.facts()).put("phone_login", hasPhoneLogin())
            .put("authenticated", hasAuthentication())
            .put("account", accounts.activeDetails())
            .put("accounts", accounts.displayList())
            .put("account_busy", accountBusy())
            .put("account_login", openAiLogin.currentState())
            .put("login_updated", loginUpdated)
            .put("login_restored_through", harness.optInt("login_restored_through"));
        ui.update(facts);
    }
    private static final java.time.format.DateTimeFormatter MESSAGE_TIME =
        java.time.format.DateTimeFormatter.ofPattern("yyyy-MM-dd HH:mm", java.util.Locale.ROOT);
    private JSONObject config() throws JSONException {
        return providerConfig()
            .put("agent_id", 0)
            .put("local_phone", android.os.Build.VERSION.SDK_INT>=34)
            .put("local_stamp", java.time.LocalDateTime.now().format(MESSAGE_TIME))
            .put("permissions", new JSONObject(permissions.toString()))
            .put("workspace_file", new File(session, "agent.flexdb").getAbsolutePath());
    }
    private JSONObject request() throws JSONException {
        return new JSONObject().put("config", config()).put("messages", messages);
    }
    private int dp(int v) {
        return (int) (v * getResources().getDisplayMetrics().density + .5f);
    }
    @Override
    public void onCreate(Bundle state) {
        super.onCreate(state);
        synchronized (ENGINE) {
            nativeBegin();
            VmInternet.begin();
        }
        accounts = new AccountStore(this);
        modelAccounts = new ModelAccounts(accounts,
            new PairingFile(this, "collie.model.opencode.go.v1", "opencode-go"));
        openAiLogin = new OpenAiLogin(accounts, new OpenAiLogin.Host() {
            @Override public JSONObject validateAuth(JSONObject auth) throws Exception {
                return MainActivity.this.validateAuth(auth);
            }
            @Override public okhttp3.OkHttpClient httpClient(int timeoutMs) {
                return authHttpClient(timeoutMs);
            }
            @Override public boolean openUrl(String url) {
                return openAuthUrl(url, true);
            }
            @Override public void bringToForeground() {
                MainActivity.this.bringToForeground();
            }
            @Override public void onStateChanged(JSONObject loginView, boolean loginUpdated, boolean restored) {
                runOnUiThread(() -> {
                    if (destroyed || ui == null || !loginView.toString().equals(openAiLogin.currentState().toString())) return;
                    try {
                        if (loginUpdated) {
                            AccountStore.Entry entry = accounts.activeEntry();
                            modelAccounts.changed(entry == null ? null : entry.id);
                        }
                        if (!busy && (restored || "rejected".equals(loginView.optString("status"))))
                            saveLoginRecovery(restored);
                        publishAccount(loginUpdated);
                    } catch (JSONException error) {
                        throw new IllegalArgumentException(error);
                    }
                });
            }
        });
        desktopAccounts = new DesktopAccounts(
            new PairingFile(this, "collie.desktop.models.v1", "desktop-models"),
            new okhttp3.OkHttpClient(), () -> providerChanged(null));
        modelClient = new ModelClient(this, modelAccounts, openAiLogin, new ModelClient.Wire(), desktopAccounts);
        selfUi = new SelfUiManager(this, () -> runOnUiThread(this::onSelfUiRuntimeChanged));
        SELF_UI = selfUi;
        boolean forceSafe = getIntent() != null && getIntent().getBooleanExtra("safe_mode", false);
        selfUi.beginBoot(forceSafe);
        miniApps = new MiniAppManager(this);
        MINI_APPS = miniApps;
        miniApps.init(selfUi.stockDir);
        ui = new CollieUi(this);
        streams = new StreamPlayback(this, ui);
        navigation = new FrameLayout(this);
        LinearLayout shell = new LinearLayout(this);
        shell.setOrientation(LinearLayout.VERTICAL);
        selfUiBanner = new LinearLayout(this);
        selfUiBanner.setOrientation(LinearLayout.VERTICAL);
        selfUiBanner.setPadding(dp(14), dp(10), dp(14), dp(10));
        selfUiBanner.setVisibility(View.GONE);
        selfUiBannerText = new TextView(this);
        selfUiBannerText.setTextSize(13);
        selfUiBannerText.setTextColor(0xFFEDF2ED);
        selfUiBanner.addView(selfUiBannerText);
        selfUiBannerActions = new LinearLayout(this);
        selfUiBannerActions.setOrientation(LinearLayout.HORIZONTAL);
        selfUiBannerActions.setPadding(0, dp(8), 0, 0);
        selfUiBanner.addView(selfUiBannerActions);
        shell.addView(selfUiBanner, new LinearLayout.LayoutParams(-1, -2));
        approvalWatcher = new ApprovalWatcher(this);
        shell.addView(approvalWatcher.banner, new LinearLayout.LayoutParams(-1, -2));
        phoneControls = new PhoneControlBar(this);
        shell.addView(phoneControls, new LinearLayout.LayoutParams(-1, -2));
        FrameLayout stage = new FrameLayout(this);
        stage.addView(ui.page, new FrameLayout.LayoutParams(-1, -1));
        stage.addView(miniApps.buildHostView(), new FrameLayout.LayoutParams(-1, -1));
        browser = new BrowserSessions(this, shell, stage);
        shell.addView(stage, new LinearLayout.LayoutParams(-1, 0, 1f));
        navigation.addView(shell, new FrameLayout.LayoutParams(-1,-1));
        setContentView(navigation);
        if (android.os.Build.VERSION.SDK_INT >= 29) getWindow().setNavigationBarContrastEnforced(false);
        shell.setOnApplyWindowInsetsListener((view,insets) -> {
            if (android.os.Build.VERSION.SDK_INT >= 30) {
                android.graphics.Insets bars=insets.getInsets(WindowInsets.Type.systemBars());
                view.setPadding(bars.left,bars.top,bars.right,
                    Math.max(bars.bottom,insets.getInsets(WindowInsets.Type.ime()).bottom));
            } else view.setPadding(insets.getSystemWindowInsetLeft(),insets.getSystemWindowInsetTop(),
                                   insets.getSystemWindowInsetRight(),insets.getSystemWindowInsetBottom());
            return insets;
        });
        updateSelfUiBanner();
        ui.page.postDelayed(() -> { if (!destroyed && selfUi != null) selfUi.markHealthy(); }, 3000);
        modelNetwork=getPreferences(0).getString("model_network","default");
        try{modelRoute=new HardwareNetwork.ModelRoute(this,modelNetwork);}catch(Exception error){modelNetwork="default";try{modelRoute=new HardwareNetwork.ModelRoute(this,modelNetwork);}catch(Exception ignored){}}
        Launch launch = state == null ? launchMode(getIntent(), true) : Launch.OTHER;
        try {
            String id=getPreferences(0).getString("session",null);
            if (id==null) newSession(); else loadSession(id, launch != Launch.OTHER);
        } catch(Exception error) { newSession(); showError("Previous session could not be loaded: "+safe(error)); }
        try { ui.update(CollieUi.object("focus_timer", miniApps.stockData("pomodoro"))); }
        catch (Exception ignored) { /* Customized timers run inside the mini-app host. */ }
        if (state!=null) {
            clockActions.restore(state);
            try { String saved=state.getString("ui_navigation"); if(saved!=null) ui.restore(new JSONObject(saved)); }
            catch(JSONException ignored) {}
        }
        if (android.os.Build.VERSION.SDK_INT >= 33) {
            uiBack = this::onBackPressed;
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT,uiBack);
        }
        HardwareWifi.recoverAsync(this);
        HardwareHce.recoverAsync(this);
        onTestIntent(getIntent());
        permissionRationale(getIntent());
        if (launch == Launch.VOICE) clockActions.requestVoiceLaunch();
    }
    @Override
    public boolean dispatchTouchEvent(android.view.MotionEvent event){if (browser==null || !browser.busy()) HardwareInput.motion(this,event,1);return super.dispatchTouchEvent(event);}
    @Override
    public boolean dispatchGenericMotionEvent(android.view.MotionEvent event){if (browser==null || !browser.busy()) HardwareInput.motion(this,event,4);return super.dispatchGenericMotionEvent(event);}
    @Override
    public boolean dispatchKeyEvent(android.view.KeyEvent event){if (browser==null || !browser.busy()) HardwareInput.key(this,event);return super.dispatchKeyEvent(event);}
    @Override
    protected void onStart(){super.onStart();hardwareVisible=true;}
    @Override
    protected void onResume() {
        super.onResume();
        scheduleIdleSummary();
        hardwareResumed = true;
        if (browser != null) browser.resumed();
        if (approvalWatcher != null) approvalWatcher.resume();
        if (openAiLogin != null) openAiLogin.onResume();
        if (phoneControls != null) phoneControls.watch();
        if (miniApps != null) miniApps.onResume();
        clockActions.publish();
        clockActions.resumeVoice();
        if (ui != null) {
            ui.voice.resume();
            ui.update(CollieUi.object("local_day", java.time.LocalDate.now().toString()));
            ui.resumeTimer();
            ReleaseUpdates.get(this).resume(this);
        }
    }
    @Override
    protected void onPause() {
        hardwareResumed = false;
        if (ui != null) ui.voice.pause();
        clockActions.cancelVoiceLaunch();
        ReleaseUpdates.get(this).pause(this);
        if (browser != null) browser.hidden();
        if (openAiLogin != null) openAiLogin.onPause();
        if (streams != null) streams.pause();
        if (approvalWatcher != null) approvalWatcher.pause();
        if (phoneControls != null) phoneControls.stopWatching();
        if (miniApps != null) miniApps.onPause();
        if (ui != null) ui.pauseTimer();
        HardwareHce.hidden();
        super.onPause();
    }
    @Override
    protected void onStop(){
        hardwareVisible=false;
        if (ui != null) ui.voice.end();
        try { saveDrafts(); }
        catch (Exception error) { ui.notice("Could not save your draft."); }
        VmHardware.appHidden();super.onStop();
    }
    private enum Launch { OTHER, CHAT, VOICE }

    private Launch launchMode(Intent intent, boolean initial) {
        if (intent == null || !Intent.ACTION_MAIN.equals(intent.getAction())
                || (intent.getFlags() & Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0
                || intent.hasExtra("test_case") || intent.hasExtra("safe_mode")) return Launch.OTHER;
        boolean launcher = intent.hasCategory(Intent.CATEGORY_LAUNCHER);
        if (launcher && intent.getComponent() != null &&
                (getPackageName() + ".CollieVoice").equals(intent.getComponent().getClassName())) return Launch.VOICE;
        // Google can open the main entry with or without the launcher category.
        if ((launcher || intent.getCategories() == null) && intent.getData() == null && openedByGoogle(intent, initial))
            return Launch.VOICE;
        return launcher ? Launch.CHAT : Launch.OTHER;
    }

    private boolean openedByGoogle(Intent intent, boolean initial) {
        // The original caller can differ from the current one on a singleTop relaunch.
        String source = null;
        if (initial && android.os.Build.VERSION.SDK_INT >= 34) source = getLaunchedFromPackage();
        if (!initial && android.os.Build.VERSION.SDK_INT >= 35) {
            android.app.ComponentCaller caller = getCurrentCaller();
            if (caller != null) source = caller.getPackage();
        }
        // Some launchers do not share their identity. Use the framework referrer
        // only as a hint to show the speech UI. Ignore app-supplied referrers.
        if (source == null && !intent.hasExtra(Intent.EXTRA_REFERRER) && !intent.hasExtra(Intent.EXTRA_REFERRER_NAME)) {
            Uri origin = getReferrer();
            if (origin != null && "android-app".equals(origin.getScheme())) source = origin.getEncodedAuthority();
        }
        return "com.google.android.googlequicksearchbox".equals(source)
            || "com.google.android.apps.bard".equals(source)
            || "com.google.android.apps.googleassistant".equals(source);
    }
    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        if (ui != null) ui.voice.end();
        clockActions.cancelVoice();
        if (CollieBrowserService.view(intent)) return;
        setIntent(intent);
        if (intent != null && intent.getBooleanExtra("safe_mode", false) && selfUi != null) {
            selfUi.enterSafeBoot("Safe Boot requested manually.");
        }
        Launch launch = launchMode(intent, false);
        if (launch != Launch.OTHER) {
            if (canOpenChat()) startFreshChat();
            if (launch == Launch.VOICE) clockActions.requestVoiceLaunch();
        }
        onTestIntent(intent);
        permissionRationale(intent);
    }
    private void onSelfUiRuntimeChanged() {
        if (destroyed || ui == null) return;
        updateSelfUiBanner();
        ui.reloadRuntime();
        updateUiFacts();
        if (hardwareResumed) ReleaseUpdates.get(this).resume(this);
    }
    private Button bannerButton(String label, String description, int bg, int fg, Runnable action) {
        Button b = new Button(this);
        b.setText(label);
        b.setContentDescription(description);
        b.setAllCaps(false);
        b.setTextSize(12);
        b.setTextColor(fg);
        android.graphics.drawable.GradientDrawable shape = new android.graphics.drawable.GradientDrawable();
        shape.setColor(bg);
        shape.setCornerRadius(dp(8));
        b.setBackground(shape);
        b.setPadding(dp(12), dp(6), dp(12), dp(6));
        b.setMinimumHeight(dp(36));
        b.setMinimumWidth(0);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, -2);
        lp.rightMargin = dp(8);
        b.setLayoutParams(lp);
        b.setOnClickListener(v -> action.run());
        return b;
    }
    private void stopTrialTimer() {
        if (trialCountdown != null && selfUiBanner != null) {
            selfUiBanner.removeCallbacks(trialCountdown);
            trialCountdown = null;
        }
    }
    private void updateSelfUiBanner() {
        if (selfUiBanner == null || selfUi == null) return;
        stopTrialTimer();
        selfUiBannerActions.removeAllViews();
        if (selfUi.isSafeMode()) {
            selfUiBanner.setBackgroundColor(0xFF4A2520);
            String reason = selfUi.lastError();
            if (reason == null || reason.isEmpty()) reason = "Stock UI active for recovery.";
            selfUiBannerText.setText("SAFE BOOT (Stock UI) · " + reason);
            if (!selfUi.activeRevision().isEmpty()) {
                selfUiBannerActions.addView(bannerButton("Retry", "Retry custom UI", 0xFF2D3942, 0xFFEDF2ED, () -> selfUi.retryCustom()));
            }
            if (!selfUi.lastGoodRevision().isEmpty() && !selfUi.lastGoodRevision().equals(selfUi.activeRevision())) {
                selfUiBannerActions.addView(bannerButton("Rollback", "Rollback to last good UI", 0xFFC5E3AE, 0xFF10151A, () -> {
                    try { selfUi.rollback(); } catch (Exception err) { ui.notice(safe(err)); }
                }));
            }
            selfUiBannerActions.addView(bannerButton("Reset Stock", "Reset UI to stock", 0xFF2D3942, 0xFFF1AAA6, () -> {
                try { selfUi.resetToStock(); } catch (Exception err) { ui.notice(safe(err)); }
            }));
            selfUiBanner.setVisibility(View.VISIBLE);
            return;
        }
        if (selfUi.isTrialActive()) {
            selfUiBanner.setBackgroundColor(0xFF22352A);
            trialSecondsLeft = 30;
            selfUiBannerText.setText("Testing modified UI (" + selfUi.activeRevision() + ") · Reverting in " + trialSecondsLeft + "s");
            selfUiBannerActions.addView(bannerButton("Keep", "Keep modified UI", 0xFFC5E3AE, 0xFF10151A, () -> selfUi.keepTrial()));
            selfUiBannerActions.addView(bannerButton("Revert", "Revert modified UI", 0xFF2D3942, 0xFFF1AAA6, () -> selfUi.revertTrial()));
            selfUiBanner.setVisibility(View.VISIBLE);
            trialCountdown = new Runnable() {
                @Override public void run() {
                    if (destroyed || selfUi == null || !selfUi.isTrialActive()) return;
                    trialSecondsLeft--;
                    if (trialSecondsLeft <= 0) {
                        selfUi.revertTrial();
                        return;
                    }
                    selfUiBannerText.setText("Testing modified UI (" + selfUi.activeRevision() + ") · Reverting in " + trialSecondsLeft + "s");
                    selfUiBanner.postDelayed(this, 1000);
                }
            };
            selfUiBanner.postDelayed(trialCountdown, 1000);
            return;
        }
        selfUiBanner.setVisibility(View.GONE);
    }
    private void permissionRationale(Intent intent) {
        if(intent!=null && ("android.intent.action.VIEW_PERMISSION_USAGE".equals(intent.getAction()) || "androidx.health.ACTION_SHOW_PERMISSIONS_RATIONALE".equals(intent.getAction()))) ui.healthRationale();
    }
    private void discardLoginCheck() {
        if ("check".equals(openAiLogin.currentState().optString("method"))) {
            if (openAiLogin.isRunning()) openAiLogin.cancel();
            openAiLogin.clearResult();
            ui.update(CollieUi.object("account_login", new JSONObject()));
        }
    }
    private static boolean hasDraft(JSONObject drafts) {
        if (!drafts.optString("draft").isEmpty()) return true;
        JSONObject threads = drafts.optJSONObject("thread_drafts");
        if (threads != null) {
            for (java.util.Iterator<String> it = threads.keys(); it.hasNext(); )
                if (!threads.optString(it.next()).isEmpty()) return true;
        }
        return false;
    }
    private static boolean hasChat(JSONArray messages, JSONArray archive, JSONArray cards,
                                   JSONArray attachments, JSONObject drafts) {
        if (messages.length() > 0 || archive != null && archive.length() > 0
                || attachments != null && attachments.length() > 0 || hasDraft(drafts)) return true;
        // Older versions saved a hidden onboarding card even in a blank chat.
        if (cards != null) for (int i = 0; i < cards.length(); i++) {
            JSONObject card = cards.optJSONObject(i);
            if (card == null || !"info".equals(card.optString("kind"))
                    || !card.optString("text").startsWith("App-private workspace ready.")) return true;
        }
        return false;
    }
    private JSONObject readDrafts(File root) throws Exception {
        File file = new File(root, "drafts.json");
        if (!file.isFile()) return new JSONObject();
        return CollieUi.draftFields(new JSONObject(read(new AtomicFile(file).openRead(), LIMIT)));
    }
    private void saveDrafts() throws Exception {
        if (ui == null || session == null || android.os.Looper.myLooper() != android.os.Looper.getMainLooper()) return;
        File file = new File(session, "drafts.json");
        JSONObject drafts = ui.drafts();
        if (!file.isFile() && !hasDraft(drafts) && drafts.optInt("thread_id") == 0) return;
        atomic(file, drafts.toString());
    }
    private void startFreshChat() {
        if (accountBusy()) return;
        try {
            if (pendingExecution != null || hasChat(messages, archive, cards, pendingAttachments, ui.drafts())) {
                newSession();
            } else {
                ui.update(CollieUi.object("page", "chat"));
            }
        } catch (Exception error) { ui.notice("Could not start a new chat. " + safe(error)); }
    }
    private void prepareSession(String id) throws Exception {
        ui.voice.end();
        voiceLines.clear();
        if (!id.matches("[A-Za-z0-9-]{1,80}"))
            throw new IOException("Invalid session ID.");
        saveDrafts();
        cancelIdleSummary();
        discardLoginCheck();
        if (workers != null)
            workers.close();
        if(session!=null)VmHardware.closeWorkspace(session);
        sessionId = id;
        session = new File(getFilesDir(), "workspaces/" + id);
        ui.workspace(session);
        if (!new File(session, "files").isDirectory() && !new File(session, "files").mkdirs())
            throw new IOException("Cannot create workspace.");
        getPreferences(0).edit().putString("session", id).apply();
    }
    private void newSession() {
        if (busy)
            return;
        try {
            prepareSession(UUID.randomUUID().toString());
            permissions = loadPermissions(null);
            harness = new JSONObject();
            messages = new JSONArray();
            archive = new JSONArray();
            cards = new JSONArray();
            pendingAttachments = new JSONArray();
            refreshAttachments();
            usage = null;
            anchor = 0;
            pendingExecution = null;
            clockActions.clear();
            if (streams != null) streams.pause();
            if (browser!=null) browser.discardRetained();
            ui.clear();
            ui.continuation(false);
            save();
            startWorkers();
            updateUiFacts();
            updateContext();
        } catch (Exception e) {
            showError(safe(e));
        }
    }
    private void loadSession(String id) throws Exception {
        loadSession(id, false);
    }
    private void loadSession(String id, boolean fresh) throws Exception {
        if (!id.matches("[A-Za-z0-9-]{1,80}")) throw new IOException("Invalid session ID.");
        File root = new File(getFilesDir(), "workspaces/" + id);
        File file = new File(root, "session.json");
        JSONObject saved = file.isFile() ? new JSONObject(read(new FileInputStream(file), LIMIT)) : null;
        JSONObject drafts = readDrafts(root);
        if (fresh && saved != null && saved.optJSONObject("pending_execution") == null && saved.optJSONObject("pending") == null
                && !openAiLogin.isRunning() && hasChat(saved.getJSONArray("messages"), saved.optJSONArray("archive"),
                    saved.optJSONArray("cards"), saved.optJSONArray("pending_attachments"), drafts)) {
            newSession();
            ui.update(CollieUi.object("check_saved_login", true));
            return;
        }
        prepareSession(id);
        if (saved != null) {
            harness = saved;
            permissions = loadPermissions(saved.opt("permissions"));
            messages = saved.getJSONArray("messages");
            archive = saved.optJSONArray("archive");
            if (archive == null)
                archive = new JSONArray();
            cards = saved.optJSONArray("cards");
            if (cards == null)
                cards = new JSONArray();
            pendingAttachments = saved.optJSONArray("pending_attachments");
            if (pendingAttachments == null) pendingAttachments = new JSONArray();
            usage = saved.optJSONObject("usage");
            anchor = saved.optInt("anchor", 0);
            pendingExecution = saved.optJSONObject("pending_execution");
        } else {
            harness = new JSONObject();
            permissions = loadPermissions(null);
            messages = new JSONArray();
            archive = new JSONArray();
            cards = new JSONArray();
            pendingAttachments = new JSONArray();
            usage = null;
            anchor = 0;
            pendingExecution = null;
        }
        if (pendingExecution != null)
            pendingExecution.put("restored", true);
        startWorkers();
        final JSONArray visible = new JSONArray(cards.toString());
        refreshAttachments();
        runOnUiThread(() -> {
            clockActions.clear();
            if (streams != null) streams.pause();
            if (browser!=null) browser.discardRetained();
            ui.clear();
            ui.cards(visible);
            if (drafts.length() > 0) ui.update(drafts);
            ui.continuation(pendingExecution != null);
            ui.update(CollieUi.object("reply_thread", harness.optInt("active_thread")));
            ui.update(CollieUi.object("check_saved_login", true));
            updateUiFacts();
            scheduleIdleSummary();
        });
        updateContext();
    }
    private JSONObject savedConversation() throws JSONException {
        JSONObject data = snapshotConversation()
                              .put("pending_attachments", pendingAttachments)
                              .put("permissions", permissions);
        if (pendingExecution == null) data.remove("pending_execution");
        return data;
    }
    private void save() throws Exception {
        synchronized (summaryGuard) {
            File owner = session;
            JSONObject data = savedConversation();
            if (owner == session) atomic(new File(owner, "session.json"), data.toString());
        }
    }
    static void atomic(File file, String text) throws IOException {
        AtomicFile atomic = new AtomicFile(file);
        FileOutputStream out = null;
        try {
            out = atomic.startWrite();
            out.write(text.getBytes(StandardCharsets.UTF_8));
            atomic.finishWrite(out);
        } catch (IOException e) {
            if (out != null)
                atomic.failWrite(out);
            throw e;
        }
    }
    static String read(InputStream in, int limit) throws IOException {
        try (InputStream stream = in; ByteArrayOutputStream out = new ByteArrayOutputStream()) {
            byte[] buf = new byte[8192];
            int n;
            while ((n = stream.read(buf)) != -1) {
                if (out.size() + n > limit)
                    throw new IOException("File exceeds size limit.");
                out.write(buf, 0, n);
            }
            return new String(out.toByteArray(), StandardCharsets.UTF_8);
        }
    }
    private void renderCard(JSONObject card) {
        ui.render(card);
    }
    private void addResult(JSONObject observation) {
        try {
            JSONObject card = new JSONObject()
                                  .put("kind", "result")
                                  .put("text", resultText(observation))
                                  .put("observation", observation);
            cards.put(card);
            runOnUiThread(() -> renderCard(card));
        } catch (JSONException impossible) {
            throw new IllegalStateException(impossible);
        }
    }
    private void addCard(String kind, String value) {
        addCard(kind, value, 0);
    }
    private void addCard(String kind, String value, int threadId) {
        try {
            JSONObject card = new JSONObject().put("kind", kind).put("text", value);
            if (threadId > 0) card.put("thread_id", threadId);
            cards.put(card);
            runOnUiThread(() -> renderCard(card));
        } catch (JSONException impossible) {
            throw new IllegalStateException(impossible);
        }
    }
    private void showError(String value) {
        addCard("error", value);
    }
    private void working(boolean value) {
        busy = value;
        runOnUiThread(() -> {
            ui.working(value);
            ui.update(CollieUi.object("account_busy", accountBusy()));
            if (!value) { flushVoiceLines(); scheduleIdleSummary(); }
        });
    }
    private void cancel() {
        stopped = true;
        PlatformTask task = activeTask;
        if (task != null)
            task.cancel();
        if (nativeThread == turnThread) {
            nativeCancel();
            VmInternet.cancel();VmHardware.cancel();
        }
        ui.status("Stopping…");
    }
    private void checkStop() throws IOException {
        if (stopped || destroyed)
            throw new IOException("Cancelled.");
    }
    private void begin(Runnable action) {
        begin(0, action);
    }
    private void begin(int threadId, Runnable action) {
        begin(threadId, action, null);
    }
    private void begin(int threadId, Runnable action, java.util.function.Consumer<String> spoken) {
        if (busy)
            return;
        cancelIdleSummary();
        // A delayed check of an older failure must not resolve this new turn.
        discardLoginCheck();
        VmInternet.begin();
        working(true);
        stopped = false;
        nativeBegin();
        worker.execute(() -> {
            turnThread = Thread.currentThread();
            String answer = null;
            try {
                action.run();
                // Only this completed turn's final answer may be spoken. Progress
                // messages, tool output and other workers also add chat cards.
                if (spoken != null && !stopped && pendingExecution == null && "done".equals(harness.optString("phase"))
                        && harness.optInt("active_thread") == 0) {
                    answer = stockUiCall(new JSONObject().put("action", "spoken_reply")
                        .put("text", harness.optString("last_result", ""))).getString("text").trim();
                }
            } catch (Exception e) {
                // A failed model transition may already have emitted this card.
                String message = safe(e);
                JSONObject last = cards.optJSONObject(cards.length() - 1);
                if (last == null || !last.optString("kind").equals("error")
                    || last.optInt("thread_id") != threadId || !last.optString("text").equals(message))
                    addCard("error", message, threadId);
            } finally {
                try {
                    save();
                } catch (Exception e) {
                    showError("Cannot save session: " + safe(e));
                }
                if (!destroyed)
                    nativeBegin();
                turnThread = null;
                ui.continuation(pendingExecution != null);
                working(false);
                if (spoken != null && !destroyed) {
                    // Stop cancels just this reply. Hang-up invalidates the call
                    // independently and never interrupts a task already in chat.
                    String result = stopped && pendingExecution == null ? "" : answer;
                    runOnUiThread(() -> spoken.accept(result));
                }
                updateContext();
            }
        });
    }
    boolean needsChatLogin() {
        return !desktopAccounts.enabled() && !modelAccounts.usingGo() && openAiLogin.needsSignIn();
    }
    private void submit(String text, int threadId, boolean composer) {
        if (busy || (text.isEmpty() && pendingAttachments.length()==0)) return;
        if (composer && pendingExecution == null && pendingAttachments.length() == 0 && clockActions.offer(text, threadId)) {
            hideKeyboard();
            ui.page.post(() -> ui.toBottom(true));
            return;
        }
        // Local actions above work offline. Keep the draft and attachments
        // when the login can't be renewed or renewal was already rejected.
        if (needsChatLogin()) {
            ui.update(CollieUi.object("draft", text));
            ui.notice("Sign in with ChatGPT before sending a message");
            return;
        }
        final JSONArray attached=pendingAttachments;
        begin(threadId, () -> {
            try { if (pendingExecution!=null) continueTurn(null); turn(text,null,attached,threadId); }
            catch(Exception error) { throw new RuntimeException(error); }
        });
    }
    private JSONObject authentication() throws Exception {
        AccountStore.Entry entry = accounts.activeEntry();
        if (entry == null || entry.auth == null)
            throw new IOException("Sign in with ChatGPT before sending a message");
        JSONObject activeAuth = openAiLogin.refreshIfNeeded(entry);
        return validateAuth(activeAuth);
    }
    private okhttp3.OkHttpClient authHttpClient(int timeoutMs) {
        HardwareNetwork.ModelRoute route = modelRoute;
        android.net.Network network = null;
        try { network = route == null ? HardwareVpn.modelNetwork() : route.network(); }
        catch (Exception ignored) {}
        okhttp3.OkHttpClient.Builder builder = new okhttp3.OkHttpClient.Builder()
            .followRedirects(false)
            .followSslRedirects(false)
            .retryOnConnectionFailure(false)
            .connectTimeout(timeoutMs, java.util.concurrent.TimeUnit.MILLISECONDS)
            .readTimeout(timeoutMs, java.util.concurrent.TimeUnit.MILLISECONDS)
            .writeTimeout(timeoutMs, java.util.concurrent.TimeUnit.MILLISECONDS);
        if (network != null) {
            final android.net.Network bound = network;
            builder.socketFactory(bound.getSocketFactory())
                .dns(host -> java.util.Arrays.asList(bound.getAllByName(host)))
                .proxy(java.net.Proxy.NO_PROXY);
        }
        return builder.build();
    }
    private boolean openAuthUrl(String url, boolean customTab) {
        if (url == null || !(url.startsWith("https://auth.openai.com/") || url.startsWith("https://chatgpt.com/")))
            return false;
        try {
            Intent intent = new Intent(Intent.ACTION_VIEW, Uri.parse(url));
            if (customTab) {
                Bundle extras = new Bundle();
                extras.putBinder("android.support.customtabs.extra.SESSION", null);
                intent.putExtras(extras);
                intent.putExtra("android.support.customtabs.extra.TOOLBAR_COLOR", 0xFF10151A);
            }
            startActivity(intent);
            return true;
        } catch (android.content.ActivityNotFoundException | SecurityException ignored) {
            return false;
        }
    }
    private void bringToForeground() {
        runOnUiThread(() -> {
            if (destroyed) return;
            Intent intent = new Intent(this, MainActivity.class)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            try { startActivity(intent); } catch (RuntimeException ignored) {}
        });
    }
    private JSONObject validateAuth(JSONObject auth) throws Exception {
        return engine(8, new JSONObject()
                             .put("config", config())
                             .put("action", "authenticate")
                             .put("auth", auth));
    }
    static String safe(Throwable e) {
        while (e.getCause() != null) e = e.getCause();
        String text = e.getMessage();
        return text == null ? e.getClass().getSimpleName() : text;
    }
    HardwareNetwork.ModelRoute modelRoute() { return modelRoute; }

    void providerChanged(String message) {
        runOnUiThread(() -> {
            if (destroyed || ui == null) return;
            try { publishAccount(false); }
            catch (JSONException ignored) {}
            if (message != null) Toast.makeText(this, message, Toast.LENGTH_LONG).show();
        });
    }

    JSONObject responseAt(JSONObject body, boolean compact, JSONArray fixture, int index,
                          File workspace, JSONObject baseRequest, PlatformTask job)
        throws Exception {
        job.check();
        final long streamId=baseRequest.getJSONObject("config").optLong("agent_id");
        final boolean feedback=baseRequest.optBoolean("feedback");
        Object token=null;
        if(!compact && !job.idleSummary && !baseRequest.optBoolean("autoreview") && !baseRequest.optBoolean("delegated")) {
            java.util.concurrent.FutureTask<Object> start=new java.util.concurrent.FutureTask<>(() -> ui.beginStream(streamId));
            runOnUiThread(start);token=start.get();
        }
        final Object preview=token;
        try {
        if (fixture != null) {
            if (index >= fixture.length())
                throw new IOException("Fixture ran out of responses.");
            JSONObject event = fixture.getJSONObject(index);
            JSONArray events=event.optJSONArray("_events");
            if(events!=null) {
                JSONObject stream=new JSONObject();
                for(int n=0;n<events.length();n++) {
                    int delay=Math.max(0,Math.min(20000,event.optInt("_event_delay_ms")));
                    for(int elapsed=0;elapsed<delay;elapsed+=100) { job.check();Thread.sleep(100); }
                    JSONObject processed=streamPacket(workspace,baseRequest,compact,stream,events.getJSONObject(n).toString(),streamId,preview,feedback);
                    stream=processed.getJSONObject("stream");
                    if(processed.optBoolean("complete")) return processed.getJSONObject("reply");
                }
                throw new IOException("Fixture stream ended without a completed response.");
            }
            // Coordinator feedback and approval fixtures also need an
            // interruptible window in which to inspect the saved session.
            int delay = Math.max(0, Math.min(20000, event.optInt("_delay_ms")));
            for (int elapsed = 0; elapsed < delay; elapsed += 100) {
                job.check();
                Thread.sleep(100);
            }
            return engineAt(workspace, compact ? 5 : 2,
                            new JSONObject(baseRequest.toString()).put("event", event));
        }
        return job.client.response(body, compact, baseRequest, job, preview);
        } finally { if(preview!=null) runOnUiThread(() -> ui.removeStream(streamId,preview)); }
    }
    JSONObject streamPacket(File workspace,JSONObject base,boolean compact,JSONObject stream,
                                    String event,long id,Object preview,boolean feedback) throws Exception {
        JSONObject packet=new JSONObject().put("config",base.getJSONObject("config"))
            .put("action","stream").put("stream",stream).put("event_json",event).put("compact",compact).put("feedback",feedback);
        if(compact) packet.put("messages",base.getJSONArray("messages"));
        if(base.optBoolean("delegated")) packet.put("delegated", true);
        JSONObject result;
        try { result = engineAt(workspace, 8, packet); }
        catch (ModelAccounts.Limit limit) {
            // Metadata and response.created are safe. Once the model has
            // produced output or started a tool call, don't try another key.
            limit.partial = stream.has("text") || stream.has("source") || stream.has("key")
                || stream.has("call_id") || stream.has("tool_name") || stream.has("tool_args")
                || stream.optJSONArray("summaries") != null && stream.optJSONArray("summaries").length() > 0;
            throw limit;
        }
        JSONObject visible=result.getJSONObject("display");
        if(preview!=null) runOnUiThread(() -> ui.stream(id,preview,visible));
        return result;
    }
    private JSONObject limits() throws Exception {
        JSONObject r = request().put("anchor", anchor);
        if (usage != null)
            r.put("usage", usage);
        JSONObject result = engine(6, r);

        return result;
    }
    private void updateContext() {
        if (destroyed)
            return;
        worker.execute(() -> {
            try {
                JSONObject l = limits();
                long n = l.getJSONObject("usage").optLong("total_tokens");
                boolean estimated = l.getJSONObject("usage").optBoolean("estimated");
                long total = l.getLong("usable_context_window");
                runOnUiThread(() -> ui.context(n, total, estimated));
            } catch (Exception e) {
                runOnUiThread(() -> ui.contextUnavailable());
            }
        });
    }
    private JSONObject snapshotConversation() throws JSONException {
        JSONObject state = new JSONObject(harness.toString())
                               .put("messages", messages)
                               .put("archive", archive)
                               .put("cards", cards)
                               .put("anchor", anchor)
                               .put("usage", usage == null ? JSONObject.NULL : usage)
                               .put("pending", JSONObject.NULL)
                               .put("pending_execution",
                                    pendingExecution == null ? JSONObject.NULL : pendingExecution);
        return state;
    }
    private void applyConversation(JSONObject state, JSONArray added) throws Exception {
        harness = state;
        messages = state.getJSONArray("messages");
        archive = state.getJSONArray("archive");
        cards = state.getJSONArray("cards");
        usage = state.optJSONObject("usage");
        anchor = state.optInt("anchor");
        pendingExecution = state.optJSONObject("pending_execution");
        JSONObject last = added.optJSONObject(added.length() - 1);
        boolean merged = !voiceLines.isEmpty() && pendingExecution == null && "done".equals(state.optString("phase"))
            && state.optInt("active_thread") == 0 && last != null && last.optInt("thread_id") == 0
            && "assistant".equals(last.optString("kind")) && last.optString("text").equals(state.optString("last_result"))
            && appendVoiceLines(added);
        save();
        runOnUiThread(() -> {
            if (merged) previewVoiceLines();
            for (int i = 0; i < added.length(); i++)
                try {
                    renderCard(added.getJSONObject(i));
                } catch (JSONException ignored) {
                }
            ui.continuation(pendingExecution != null && !busy);
        });
    }
    boolean platformClosed() { return destroyed; }
    void steerable(PlatformTask task, String id) {
        if (task==activeTask && ownsPermissionRequest(task.root)) ui.update(CollieUi.object("steer_id",id));
    }
    void unsentSteering(PlatformTask task, String text, int lane) {
        if (ownsPermissionRequest(task.root)) ui.restoreDraft(task.root, text, lane);
    }
    private void runConversation(String action, JSONObject input, JSONArray fixture)
        throws Exception {
        PlatformTask task = new PlatformTask(this, session, 0, this::checkStop);
        activeTask = task;
        boolean completed = false;
        try {
            task.run(action, snapshotConversation(), input, fixture, this::applyConversation);
            completed = true;
        } finally {
            if (browser!=null && task.browserAttempts!=0) browser.finish(task, completed);
            activeTask = null;
            task.phone.end();
        }
    }
    private void compact() throws Exception { runConversation("compact", new JSONObject(), null); }

    // Scheduled on the main looper so leaving the activity doesn't cancel
    // the timer. Recheck wall time on resume after device sleep or a restart.
    private void scheduleIdleSummary() {
        summaryTimer.removeCallbacks(summaryWake);
        JSONObject ticket = harness.optJSONObject("idle_summary");
        if (destroyed || busy || summaryTask != null || ticket == null || ticket.optLong("due_at") <= 0) return;
        long wait = ticket.optLong("due_at") * 1000L - System.currentTimeMillis();
        summaryTimer.postDelayed(summaryWake, Math.max(0, wait));
    }
    private void cancelIdleSummary() {
        summaryTimer.removeCallbacks(summaryWake);
        PlatformTask job;
        synchronized (summaryGuard) {
            job = summaryTask;
            summaryTask = null;
        }
        if (job != null) job.cancel();
    }
    private void startIdleSummary() {
        JSONObject owner = harness;
        JSONObject ticket = owner.optJSONObject("idle_summary");
        if (destroyed || busy || summaryTask != null || session == null || ticket == null) return;
        if (ticket.optLong("due_at") > System.currentTimeMillis() / 1000L) {
            scheduleIdleSummary();
            return;
        }
        File workspace = session;
        PlatformTask job = new PlatformTask(this, workspace, 0, () -> {
            if (destroyed || busy || session != workspace || harness != owner || changingDesktop ||
                    savingGoKey || openAiLogin.isRunning()) throw new IOException("Chat changed.");
        });
        job.idleSummary = true;
        job.summaryRoute = ticket.optString("route");
        summaryTask = job;
        Runnable timeout = job::cancel;
        summaryTimer.postDelayed(timeout, 180000);
        worker.execute(() -> {
            try (PlatformTask ignored = job) {
                job.check();
                JSONObject request = new JSONObject().put("action", "summarize").put("state", snapshotConversation())
                    .put("summary_route", job.summaryRoute).put("config", workerConfig(workspace, 0));
                JSONObject result = engineAt(workspace, 8, request);
                JSONObject state = result.getJSONObject("state");
                JSONObject command = result.getJSONObject("command");
                // Consume the timer durably before any model traffic. Only
                // commit a replacement context after the shared parser accepts it.
                synchronized (summaryGuard) {
                    if (summaryTask != job) return;
                    job.check();
                    owner.put("idle_summary", state.opt("idle_summary"));
                    save();
                }
                if (!"summary".equals(command.getString("kind"))) return;
                JSONObject reply = job.summarize(state, command);
                job.check();
                result = engineAt(workspace, 8, request.put("action", "summarized")
                    .put("state", state).put("reply", reply));
                if (result.getJSONObject("command").optBoolean("summarized")) {
                    JSONObject updated = result.getJSONObject("state");
                    synchronized (summaryGuard) {
                        if (summaryTask != job) return;
                        job.check();
                        // Keep any UI changes made during the request. Publish
                        // the new context only after the atomic write succeeds.
                        JSONObject live = savedConversation();
                        live.remove("idle_summary");
                        if (ticket.optLong("thread_id") == 0) {
                            live.put("messages", updated.getJSONArray("messages"))
                                .put("usage", JSONObject.NULL).put("anchor", 0);
                        } else live.put("thread_contexts", updated.getJSONObject("thread_contexts"));
                        atomic(new File(workspace, "session.json"), live.toString());
                        harness = live;
                        messages = live.getJSONArray("messages");
                        usage = live.optJSONObject("usage");
                        anchor = live.optInt("anchor");
                    }
                    updateContext();
                }
            } catch (Exception ignored) {
                // Best effort only. Never add error cards or retry in the background.
            } finally {
                summaryTimer.removeCallbacks(timeout);
                runOnUiThread(() -> {
                    if (summaryTask == job) summaryTask = null;
                });
            }
        });
    }
    void turn(String text, JSONArray fixture) throws Exception {
        turn(text, fixture, new JSONArray(), 0);
    }
    private void turn(String text, JSONArray fixture, JSONArray attached, int threadId) throws Exception {
        if (fixture == null && !modelAccounts.usingGo()) {
            File owner = session;
            try {
                if (!desktopAccounts.enabled()) authentication();
                else if (!hasPhoneLogin() || openAiLogin.needsSignIn()) {
                    // Check before consuming attachments when this phone has no
                    // usable fallback. No conversation or prompt is sent here.
                    desktopAccounts.requireAvailable();
                    checkStop();
                }
            } catch (Exception failed) {
                if (!destroyed && attached == pendingAttachments) ui.restoreDraft(owner, text, threadId);
                throw failed;
            }
        }
        if (attached == pendingAttachments) {
            pendingAttachments = new JSONArray();
            refreshAttachments();
        }
        runConversation("begin", new JSONObject().put("text", text).put("attachments", attached).put("thread_id", threadId),
                        fixture);
    }
    private void continueTurn(JSONArray fixture) throws Exception {
        runConversation("resume", new JSONObject(), fixture);
    }
    private static String resultText(JSONObject r) {
        return r.optString("state") + " (exit " + r.optInt("exit_code", -1) + ")\n"
            + r.optString("stdout")
            + (r.optString("stderr").isEmpty() ? "" : "\n" + r.optString("stderr"))
            + (r.optBoolean("output_truncated") ? "\n[output truncated]" : "");
    }
    private void importLogin() {
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.setType("*/*");
        intent.addCategory(Intent.CATEGORY_OPENABLE);
        startActivityForResult(intent, 1);
    }
    private void pickFile() {
        Intent intent = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        intent.setType("*/*");intent.addCategory(Intent.CATEGORY_OPENABLE);
        startActivityForResult(intent, 2);
    }
    private void pickPhoto() {
        Intent intent = new Intent("android.provider.action.PICK_IMAGES").setType("image/*");
        try { startActivityForResult(intent, 3); }
        catch (android.content.ActivityNotFoundException unavailable) {
            intent = new Intent(Intent.ACTION_OPEN_DOCUMENT).setType("image/*").addCategory(Intent.CATEGORY_OPENABLE);
            startActivityForResult(intent, 3);
        }
    }
    private void takePhoto() {
        // A new explicit photo action replaces any interrupted pending capture,
        // including when its next Android permission request is declined.
        clearCameraCapture();
        if(checkSelfPermission(android.Manifest.permission.CAMERA)!=android.content.pm.PackageManager.PERMISSION_GRANTED){
            // This is the user's attachment action, independent of the agent's
            // conversation Camera grant. Do not create an output before consent.
            if(!getPreferences(0).edit().putString("manual_camera_session",sessionId).commit()){ui.notice("Cannot save the pending camera action.");return;}
            requestPermissions(new String[]{android.Manifest.permission.CAMERA},57);return;
        }
        takePhotoGranted();
    }
    private void takePhotoGranted() {
        String name = UUID.randomUUID().toString() + ".jpg";
        try {
            clearCameraCapture();
            if (!CameraAttachmentProvider.file(this, name).createNewFile())
                throw new IOException("Cannot create camera output.");
            getPreferences(0).edit().putString("camera_file", name).putString("camera_session", sessionId).commit();
            Uri uri = CameraAttachmentProvider.uri(name);
            Intent intent = new Intent(android.provider.MediaStore.ACTION_IMAGE_CAPTURE)
                .putExtra(android.provider.MediaStore.EXTRA_OUTPUT, uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
            intent.setClipData(android.content.ClipData.newRawUri("Camera attachment", uri));
            startActivityForResult(intent, 4);
        } catch (Exception error) {
            clearCameraCapture();
            ui.notice("Cannot open camera: " + safe(error));
        }
    }
    private void clearCameraCapture() {
        String name = getPreferences(0).getString("camera_file", null);
        getPreferences(0).edit().remove("camera_file").remove("camera_session").commit();
        if (name != null) {
            revokeUriPermission(CameraAttachmentProvider.uri(name), Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
            try { CameraAttachmentProvider.file(this, name).delete(); } catch (IOException ignored) {}
        }
    }
    private void refreshAttachments() {
        final JSONArray files = pendingAttachments;
        runOnUiThread(() -> ui.attachments(files));
    }
    private void removeAttachment(int index) {
        if (busy || index < 0 || index >= pendingAttachments.length()) return;
        begin(() -> {
            try {
                String path = pendingAttachments.getJSONObject(index).getString("path");
                File root = new File(session, "files").getCanonicalFile();
                File file = new File(root, path.substring(1));
                if (!root.equals(file.getCanonicalFile().getParentFile()))
                    throw new IOException("Invalid attachment path.");
                if (file.exists() && !file.delete()) throw new IOException("Cannot remove attachment.");
                pendingAttachments.remove(index);
                refreshAttachments();
            } catch (Exception error) { throw new RuntimeException(error); }
        });
    }
    private String attachmentName(Uri uri) {
        String name = "imported-file";
        try (android.database.Cursor cursor = getContentResolver().query(uri,
            new String[] {android.provider.OpenableColumns.DISPLAY_NAME}, null, null, null)) {
            if (cursor != null && cursor.moveToFirst() && !cursor.isNull(0)) name = cursor.getString(0);
        } catch (RuntimeException unavailable) { /* Providers may omit metadata. */ }
        return name;
    }
    private void copyPhoto(Uri uri, String name) throws Exception {
        File temporary = File.createTempFile("photo-import-", ".img", getCacheDir());
        try {
            try (InputStream in = getContentResolver().openInputStream(uri);
                 FileOutputStream out = new FileOutputStream(temporary)) {
                if (in == null) throw new IOException("Cannot open selected photo.");
                byte[] buffer = new byte[8192]; int n, total = 0;
                while ((n = in.read(buffer)) != -1) {
                    checkStop(); total += n;
                    if (total > 33554432) throw new IOException("Photos must be at most 32 MiB.");
                    out.write(buffer, 0, n);
                }
            }
            JSONObject preview;
            VmViews.begin(session);
            try { preview = new JSONObject(new String(VmViews.capturePhoto(temporary), StandardCharsets.UTF_8)); }
            finally { VmViews.end(); }
            if (preview.has("error")) throw new IOException(preview.getString("error"));
            checkStop();
            int dot = name.lastIndexOf('.');
            if (dot > 0) name = name.substring(0, dot);
            byte[] bytes = java.nio.file.Files.readAllBytes(VmViews.image(session, preview.getString("image_id")).toPath());
            storeAttachment(name + ".jpg", bytes, preview);
        } finally { temporary.delete(); }
    }
    private void copyWorkspaceFile(Uri uri) throws Exception {
        String name = attachmentName(uri);
        ByteArrayOutputStream bytes = new ByteArrayOutputStream();
        try (InputStream input = getContentResolver().openInputStream(uri)) {
            if (input == null) throw new IOException("Cannot open selected file.");
            byte[] buffer = new byte[8192];int n;
            while ((n=input.read(buffer))!=-1) {
                checkStop();
                if (bytes.size()+n>2097152) throw new IOException("Imported files must be at most 2 MiB.");
                bytes.write(buffer,0,n);
            }
        }
        JSONObject attachment = new JSONObject();
        VmViews.begin(session);
        try {
            JSONObject preview = new JSONObject(new String(VmViews.capture(bytes.toByteArray()), StandardCharsets.UTF_8));
            if (!preview.has("error")) attachment = preview;
        } finally { VmViews.end(); }
        storeAttachment(name, bytes.toByteArray(), attachment);
    }
    private void storeAttachment(String name, byte[] bytes, JSONObject attachment) throws Exception {
        checkStop();
        if (pendingAttachments.length() >= 4) throw new IOException("Attach up to four files per message.");
        name = name.replaceAll("[^\\p{L}\\p{N}._ -]", "_");
        if (name.length() > 100) name = name.substring(0,100);
        if (name.isEmpty() || name.equals(".") || name.equals("..")) name = "imported-file";
        File root = new File(session,"files");File target = new File(root,name);
        int suffix=1;
        while (!target.createNewFile()) {
            if (suffix>1000) throw new IOException("Cannot choose an unused workspace filename.");
            target=new File(root,"import-"+(suffix++)+"-"+name);
        }
        try (FileOutputStream output = new FileOutputStream(target)) {output.write(bytes);output.getFD().sync();}
        catch (Exception error) {target.delete();throw error;}
        String path="/"+target.getName();
        attachment.put("path", path).put("file_bytes", bytes.length);
        pendingAttachments.put(attachment);
        refreshAttachments();
    }
    private void hideKeyboard() {
        ((android.view.inputmethod.InputMethodManager)getSystemService(INPUT_METHOD_SERVICE))
            .hideSoftInputFromWindow(navigation.getWindowToken(),0);
    }
    @Override public void onBackPressed() {
        if (ui != null && ui.voice.active()) { ui.voice.end(); return; }
        if (ui!=null && ui.windows.back()) return;
        if (browser!=null && browser.back()) return;
        if (miniApps != null && miniApps.isRunning()) { miniApps.back(); return; }
        ui.back();
    }
    @Override protected void onSaveInstanceState(Bundle state) {
        super.onSaveInstanceState(state);
        state.putString("ui_navigation",ui.navigation().toString());
        clockActions.save(state);
    }
    void waitingFor(long id) {
        runOnUiThread(()->{
            PlatformTask job=workers==null?null:workers.runningTask(id);
            String status=job==null?null:job.progress;
            ui.status(status==null?"Waiting for worker #"+id+"…":status);
        });
    }
    private void resumeMain() {
        if (busy || pendingExecution==null) return;
        begin(harness.optInt("active_thread"), () -> {
            try { continueTurn(null); } catch(Exception error) { throw new RuntimeException(error); }
        });
    }
    private void startWorkers() {
        if (workers!=null) workers.close();
        lastWorkers="";
        workers=new WorkerManager(this,session,() -> runOnUiThread(this::refreshWorkers));
        refreshWorkers();
    }
    private void refreshWorkers() {
        if (destroyed || workers==null) return;
        JSONArray rows=workers.snapshot(); String error=workers.problem();
        boolean active = workers.hasActive();
        String signature=rows.toString()+error+active;
        if (signature.equals(lastWorkers)) return;
        lastWorkers=signature; ui.workers(rows,error);
        if (active != lastWorkersActive) {
            lastWorkersActive = active;
            ui.update(CollieUi.object("account_busy", accountBusy()));
        }
    }
    private void updateUiFacts() {
        try {
            JSONObject facts = modelAccounts.facts(new JSONObject())
                .put("desktop_link", desktopAccounts.facts()).put("phone_login", hasPhoneLogin())
                .put("policy",permissions)
                .put("authenticated",hasAuthentication())
                .put("account",accounts != null ? accounts.activeDetails() : new JSONObject())
                .put("accounts",accounts != null ? accounts.displayList() : new JSONArray())
                .put("account_busy",accountBusy())
                .put("account_login",openAiLogin != null ? openAiLogin.currentState() : new JSONObject())
                .put("login_restored_through",harness.optInt("login_restored_through"))
                .put("idle_summary_disabled",harness.optBoolean("idle_summary_disabled"))
                .put("model_network",modelNetwork);
            if (selfUi != null) {
                facts.put("custom", selfUi.loadCustomState())
                     .put("self_ui_mode", selfUi.modeName());
            }
            facts.put("browser_ready",browser!=null && !selfUi.usingCustomUi());
            if (streams != null && !selfUi.usingCustomUi()) {
                facts.put("streams_ready",true).put("media_sources",streams.sources());
            } else facts.put("streams_ready",false).put("media_sources",new JSONArray());
            if (miniApps != null) {
                facts.put("apps", miniApps.listApps()).put("clock_ready", !selfUi.usingCustomUi())
                    .put("voice_ready", !selfUi.usingCustomUi());
            }
            ui.update(facts);
        } catch(JSONException error) { throw new IllegalArgumentException(error); }
    }
    void displayMiniApp(JSONObject facts) {
        runOnUiThread(() -> {
            if (!destroyed && ui != null) { hideKeyboard(); ui.update(facts); }
        });
    }
    void refreshAppsGallery() {
        if (destroyed || ui == null || miniApps == null) return;
        ui.update(CollieUi.object("apps", miniApps.listApps()));
    }
    void openChatDraft(String text) {
        if (destroyed || ui == null) return;
        runOnUiThread(() -> {
            try {
                ui.update(new JSONObject().put("page", "chat").put("draft", text));
                ui.page.post(ui::focusComposer);
            } catch (JSONException ignored) {}
        });
    }
    void changeDesktop(String action, String address, String code) {
        if (accountBusy() || openAiLogin.isRunning() || selfUi.usingCustomUi()) return;
        if (summaryTask != null) cancelIdleSummary();
        changingDesktop = true;
        updateUiFacts();
        worker.execute(() -> {
            String result = null;
            try {
                switch (action) {
                    case "desktop_pair":
                        desktopAccounts.pair(address, code);
                        result = "Desktop linked. Your phone logins are still saved.";
                        break;
                    case "desktop_disable": desktopAccounts.enable(false); break;
                    case "desktop_enable": desktopAccounts.enable(true); break;
                    case "desktop_check": desktopAccounts.check(); break;
                    case "desktop_forget":
                        result = desktopAccounts.forget() ? "Desktop disconnected."
                            : "Link removed here. Revoke phones on your desktop to remove its grant.";
                        break;
                }
            } catch (DesktopAccounts.Problem e) { result = e.getMessage(); }
            catch (Exception ignored) { result = "Couldn’t update the link. Check the desktop address and private network."; }
            String message = result;
            runOnUiThread(() -> {
                changingDesktop = false;
                if (destroyed) return;
                updateUiFacts();
                if (message != null) Toast.makeText(this, message, Toast.LENGTH_LONG).show();
            });
        });
    }

    void changeGoKey(String value) {
        if (destroyed || accountBusy() || openAiLogin.isRunning() || selfUi.usingCustomUi()) return;
        savingGoKey = true;
        updateUiFacts();
        worker.execute(() -> {
            String result;
            try {
                if (value == null) modelAccounts.removeKey();
                else modelAccounts.saveKey(value);
                result = value == null ? "OpenCode Go key removed." : "OpenCode Go key saved on this phone.";
            } catch (Exception ignored) {
                result = "Couldn’t update the OpenCode Go key. Try again.";
            }
            String message = result;
            runOnUiThread(() -> {
                savingGoKey = false;
                if (destroyed) return;
                updateUiFacts();
                Toast.makeText(this, message, Toast.LENGTH_LONG).show();
            });
        });
    }
    void showNotice(String text) {
        if (destroyed || ui == null) return;
        ui.notice(text);
    }
    // Android services execute effects chosen by the shared UI reducer.
    void uiEffect(JSONObject command) { uiEffect(command, false); }
    void uiEffect(JSONObject command, boolean composer) {
        try {
            if(command.optString("keyboard").equals("hide")) hideKeyboard();
            switch(command.optString("kind")) {
            case "none": return;
            case "hide_keyboard": hideKeyboard(); return;
            case "desktop_approvals": hideKeyboard(); startActivity(new Intent(this, DesktopApprovals.class)); return;
            case "share_app": hideKeyboard(); startActivity(new Intent(this, ShareAppActivity.class)); return;
            case "share_device": hideKeyboard(); startActivity(new Intent(this, ShareAppActivity.class).putExtra("device",true)); return;
            case "exit": finish(); return;
            case "focus": ui.page.focus(command.getString("key")); return;
            case "submit": submit(command.getString("text"), command.optInt("thread_id"), composer); return;
            case "steer": {
                if (!composer) return;
                PlatformTask task=activeTask;
                if (!busy || task==null || !ownsPermissionRequest(task.root) || !task.steer(command)) {
                    ui.restoreDraft(session,command.getString("text"),command.getInt("thread_id"));
                    showNotice("This update wasn’t sent. Try again when the reply is ready.");
                } else ui.page.post(() -> ui.toBottom(true));
                return;
            }
            case "retry_reply": {
                int threadId = command.getInt("thread_id");
                JSONObject input = new JSONObject().put("thread_id", threadId)
                        .put("card_id", command.getInt("card_id"));
                begin(threadId, () -> {
                    try { runConversation("retry_reply", input, null); }
                    catch (Exception error) { throw new RuntimeException(error); }
                });
                return;
            }
            case "cancel": cancel(); return;
            case "new_session": startFreshChat(); return;
            case "open_session": if (!accountBusy()) loadSession(command.getString("id")); return;
            case "load_sessions": hideKeyboard(); loadConversationEntries(); return;
            case "load_apps": hideKeyboard(); refreshAppsGallery(); return;
            case "load_mini": miniApps.openStock(command.getString("id")); return;
            case "save_mini": miniApps.saveStock(command.getString("id"), command.getJSONObject("state"), command.optBoolean("editing")); return;
            case "launch_app": hideKeyboard(); if (miniApps != null) miniApps.launchAsync(command.getString("id")); return;
            case "delete_app":
                if (miniApps != null) { miniApps.deleteApp(command.getString("id")); refreshAppsGallery(); }
                return;
            case "load_worker": {
                long id=command.getLong("id"); File owner=session; WorkerManager manager=workers;
                if(manager!=null) manager.messages(id, rows -> {
                    if (!destroyed && owner.equals(session)) {
                        try { ui.update(new JSONObject().put("worker_owner",id).put("worker_messages",rows)); }
                        catch(JSONException error) { throw new IllegalArgumentException(error); }
                    }
                });
                return;
            }
            case "worker_action": if(workers!=null) workers.action(command.getString("action"),command.getLong("id")); return;
            case "permission": {
                savePermission(command.getString("key"),command.get("allowed"));
                return;
            }
            case "permission_decision": permissionPrompts.resolve(command); return;
            case "save_model_network": {
                String next=command.getString("network");HardwareNetwork.ModelRoute route=new HardwareNetwork.ModelRoute(this,next);
                if(!getPreferences(0).edit().putString("model_network",next).commit()){route.close();throw new IOException("Cannot save model network preference.");}
                HardwareNetwork.ModelRoute old=modelRoute;modelRoute=route;modelNetwork=next;if(old!=null)old.close();updateUiFacts();return;
            }
            case "copy":
                ((android.content.ClipboardManager)getSystemService(CLIPBOARD_SERVICE))
                    .setPrimaryClip(android.content.ClipData.newPlainText("",command.getString("text"))); return;
            case "open_link": {
                JSONObject target=uiCall(new JSONObject().put("action","link_target").put("href",command.getString("href")));
                if(target.getString("kind").equals("web")) {
                    Uri uri=Uri.parse(target.getString("href"));
                    if(uri.getHost()==null || uri.getHost().isEmpty()) throw new IOException("Invalid web link.");
                    startActivity(new Intent(Intent.ACTION_VIEW,uri));
                } else readPreview(target.getJSONObject("file"));
                return;
            }
            case "read_preview": readPreview(command.getJSONObject("file")); return;
            case "remove_attachment": removeAttachment(command.getInt("index")); return;
            case "resume_main": resumeMain(); return;
            case "idle_summary_setting": {
                if (busy) return;
                boolean disabled = command.getBoolean("disabled");
                if (disabled) {
                    cancelIdleSummary();
                    harness.remove("idle_summary");
                }
                harness.put("idle_summary_disabled", disabled);
                save();
                ui.update(CollieUi.object("idle_summary_disabled", disabled));
                return;
            }
            case "compact": begin(() -> { try { compact(); } catch(Exception error) { throw new RuntimeException(error); } }); return;
            case "refresh_account":
                updateUiFacts();
                if (desktopAccounts.enabled()) changeDesktop("desktop_check", null, null);
                return;
            case "desktop_pair":
            case "desktop_forget":
                if (accountBusy() || openAiLogin.isRunning() || selfUi.usingCustomUi()) return;
                hideKeyboard();
                DesktopAccountDialog.show(this, desktopAccounts.address(), "desktop_forget".equals(command.optString("kind")));
                return;
            case "desktop_enable":
            case "desktop_disable":
            case "desktop_check":
                changeDesktop(command.getString("kind"), null, null);
                return;
            case "check_account":
                if (!accountBusy() && accounts.hasAuthentication()) {
                    if (command.optBoolean("recover")) openAiLogin.recoverSelected();
                    else openAiLogin.checkSelected();
                }
                return;
            case "refresh_login":
                if (!accountBusy() && accounts.hasAuthentication()) openAiLogin.refreshSelected();
                return;
            case "start_account_login":
                if (accountBusy()) {
                    ui.notice("Stop active replies and workers before adding or switching accounts.");
                    return;
                }
                if (summaryTask != null) cancelIdleSummary();
                hideKeyboard();
                openAiLogin.start(command.optString("method", "browser"));
                return;
            case "cancel_account_login": openAiLogin.cancel(); return;
            case "open_account_login": {
                if (!openAuthUrl(openAiLogin.currentUrl(), false)) {
                    ui.notice("Could not open a browser automatically. Copy the sign-in link or try device code.");
                }
                return;
            }
            case "select_account": {
                if (accountBusy() || openAiLogin.isRunning()) return;
                if (summaryTask != null) cancelIdleSummary();
                String id = command.getString("id");
                if (!accounts.select(id)) throw new IOException("Saved account no longer exists.");
                modelAccounts.changed(id);
                openAiLogin.clearResult();
                AccountStore.Entry selected = accounts.activeEntry();
                boolean ready = selected != null && !selected.needsSignIn();
                saveLoginRecovery(ready);
                publishAccount(ready);
                return;
            }
            case "remove_account": {
                if (accountBusy() || openAiLogin.isRunning()) return;
                if (summaryTask != null) cancelIdleSummary();
                String id = command.getString("id");
                if (!accounts.remove(id)) throw new IOException("Saved account no longer exists.");
                modelAccounts.changed(id);
                openAiLogin.clearResult();
                if (!hasAuthentication()) saveLoginRecovery(false);
                updateUiFacts();
                return;
            }
            case "opencode_key":
            case "opencode_remove":
                if (accountBusy() || openAiLogin.isRunning() || selfUi.usingCustomUi()) return;
                hideKeyboard();
                OpenCodeDialog.show(this, modelAccounts.hasGo(), "opencode_remove".equals(command.optString("kind")));
                return;
            case "import_auth":
                if (accountBusy() || openAiLogin.isRunning()) {
                    ui.notice("Stop active replies and workers before adding or switching accounts.");
                    return;
                }
                if (summaryTask != null) cancelIdleSummary();
                hideKeyboard(); importLogin(); return;
            case "gallery": hideKeyboard(); pickPhoto(); return;
            case "camera": hideKeyboard(); takePhoto(); return;
            case "files": hideKeyboard(); pickFile(); return;
            case "save_custom_state":
                if (selfUi != null) { selfUi.saveCustomState(command.optJSONObject("custom")); updateUiFacts(); }
                return;
            case "system_bars": {
                if (command.has("status_bar")) getWindow().setStatusBarColor(android.graphics.Color.parseColor(command.getString("status_bar")));
                if (command.has("nav_bar")) getWindow().setNavigationBarColor(android.graphics.Color.parseColor(command.getString("nav_bar")));
                if (command.has("light") && android.os.Build.VERSION.SDK_INT >= 30 && getWindow().getInsetsController() != null) {
                    int mask = android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                    getWindow().getInsetsController().setSystemBarsAppearance(command.optBoolean("light") ? mask : 0, mask);
                }
                return;
            }
            default: throw new IOException("Unknown platform UI effect.");
            }
        } catch(Exception error) { ui.notice(safe(error)); }
    }
    private void readPreview(JSONObject descriptor) {
        File owner=session;
        worker.execute(() -> {
            try {
                String path=descriptor.getString("path");
                File root=new File(owner,"files").getCanonicalFile();
                File file=new File(root,path.startsWith("/")?path.substring(1):path).getCanonicalFile();
                if(!file.getPath().startsWith(root.getPath()+File.separator) || !file.isFile()) throw new IOException("Preview file is unavailable.");
                if(descriptor.optString("type").equals("image")) {
                    if(file.length()<1 || file.length()>2097152) throw new IOException("Images must be at most 2 MiB.");
                    byte[] pixels=new byte[(int)file.length()];
                    try(DataInputStream in=new DataInputStream(new FileInputStream(file))) { in.readFully(pixels); }
                    JSONObject image;
                    VmViews.begin(owner);
                    try { image=new JSONObject(new String(VmViews.capture(pixels),StandardCharsets.UTF_8)); }
                    finally { VmViews.end(); }
                    if(image.has("error")) throw new IOException(image.getString("error"));
                    image.put("path",path).put("file_bytes",file.length());
                    if(owner.equals(session)) ui.preview(image);
                    return;
                }
                byte[] bytes=new byte[16385]; int count;
                try(InputStream in=new FileInputStream(file)) { count=in.read(bytes); }
                if(count<0) count=0;
                int length=Math.min(count,16384);
                for(int i=0;i<length;i++) if(bytes[i]>=0 && bytes[i]<32 && bytes[i]!=9 && bytes[i]!=10 && bytes[i]!=13) throw new IOException("This file contains binary data.");
                JSONObject view=new JSONObject(descriptor.toString()).put("type","file").put("text",new String(bytes,0,length,StandardCharsets.UTF_8)).put("offset",0).put("bytes",length).put("truncated",count>length);
                if(owner.equals(session)) ui.preview(view);
            } catch(Exception error) { ui.notice(safe(error)); }
        });
    }
    private void loadConversationEntries() {
        File owner=session;
        worker.execute(() -> {
            JSONArray rows=new JSONArray();
            try {
                File[] files=new File(getFilesDir(),"workspaces").listFiles(File::isDirectory);
                if(files!=null) {
                    java.util.Arrays.sort(files,(a,b) -> Long.compare(new File(b,"session.json").lastModified(),new File(a,"session.json").lastModified()));
                    for(File dir:files) {
                        if(!dir.getName().matches("[A-Za-z0-9-]{1,80}")) continue;
                        File saved=new File(dir,"session.json"); if(!saved.isFile()) continue;
                        JSONObject summary;
                        try {
                            JSONObject data = new JSONObject(read(new FileInputStream(saved),LIMIT));
                            if (data.getJSONArray("messages").length() == 0 && hasDraft(readDrafts(dir)))
                                data.put("has_draft", true);
                            summary = uiCall(new JSONObject().put("action","summary").put("saved",data));
                        }
                        catch(Exception unavailable) { summary=new JSONObject().put("title",dir.getName()).put("preview",""); }
                        summary.put("id",dir.getName()).put("updated",saved.lastModified()).put("current",dir.getName().equals(sessionId));
                        rows.put(summary);
                    }
                }
                if(owner.equals(session)) ui.update(new JSONObject().put("sessions",rows).put("sessions_loading",false).put("sessions_error",""));
            } catch(Exception error) {
                try { ui.update(new JSONObject().put("sessions_loading",false).put("sessions_error",safe(error))); }
                catch(JSONException impossible) { throw new IllegalArgumentException(impossible); }
            }
        });
    }
    @Override
    protected void onActivityResult(int requestCode, int resultCode, Intent data) {
        super.onActivityResult(requestCode, resultCode, data);
        if (streams != null && streams.result(requestCode, resultCode, data)) return;
        if (clockActions.result(requestCode, resultCode, data)) return;
        if(hardwareConsent.activityResult(requestCode,resultCode,data))return;
        if (requestCode == 4) {
            String name = getPreferences(0).getString("camera_file", null);
            String owner = getPreferences(0).getString("camera_session", "");
            if (resultCode == RESULT_OK && name != null && owner.equals(sessionId) && !busy) {
                begin(() -> {
                    try {
                        copyPhoto(CameraAttachmentProvider.uri(name), "Camera-" + new java.text.SimpleDateFormat("yyyyMMdd-HHmmss", java.util.Locale.ROOT).format(new java.util.Date()));
                    } catch (Exception error) { throw new RuntimeException(error); }
                    finally { clearCameraCapture(); }
                });
            } else clearCameraCapture();
            return;
        }
        if (requestCode == 3 && resultCode == RESULT_OK && data != null && data.getData() != null) {
            Uri uri = data.getData();
            begin(() -> {try {copyPhoto(uri, attachmentName(uri));}catch(Exception error){throw new RuntimeException(error);}});
            return;
        }
        if (requestCode == 2 && resultCode == RESULT_OK && data != null && data.getData() != null) {
            Uri uri=data.getData();
            begin(() -> {try {copyWorkspaceFile(uri);}catch(Exception error){throw new RuntimeException(error);}});
            return;
        }
        if (requestCode == 1 && resultCode == RESULT_OK && data != null) {
            Uri uri = data.getData();
            if (uri == null)
                return;
            begin(() -> {
                try {
                    String text = read(getContentResolver().openInputStream(uri), 1048576);
                    JSONObject auth = new JSONObject(text);
                    validateAuth(auth);
                    AccountStore.AddResult added = accounts.addOrUpdate(auth, true);
                    modelAccounts.changed(added.id);
                    boolean expired = new AccountStore.Entry(added.id, auth, true).needsSignIn();
                    if (added.updatedActive) {
                        harness.put("login_restored_through", expired ? 0 : cards.length());
                    }
                    openAiLogin.clearResult();
                    publishAccount(added.updatedActive && !expired);
                    String toast = expired ? "Imported login expired. Sign in again on this phone."
                        : added.updatedActive ? "ChatGPT login updated" : "ChatGPT account added";
                    runOnUiThread(() -> android.widget.Toast.makeText(this, toast,
                            android.widget.Toast.LENGTH_SHORT).show());
                } catch (Exception e) {
                    // JSON parse errors can contain the contents of the credential file.
                    ui.notice("Couldn’t import that login. Choose a valid Codex auth.json file or sign in with ChatGPT.");
                }
            });
        }
    }
    private void onTestIntent(Intent intent) {
        // Development builds only. Files are read exclusively from app-private
        // test/; neither an endpoint override nor arbitrary host paths exist.
        if ((getApplicationInfo().flags & ApplicationInfo.FLAG_DEBUGGABLE) == 0 || intent == null)
            return;
        String name = intent.getStringExtra("test_case");
        if (name == null || !name.matches("[a-zA-Z0-9_-]{1,64}") || busy)
            return;
        // A configuration change must restore UI state, not replay this fixture.
        intent.removeExtra("test_case");
        // Keep only this debug fixture window awake; never change device settings.
        getWindow().addFlags(android.view.WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
        ui.restore(CollieUi.object("page","chat"));
        begin(() -> {
            JSONObject report = new JSONObject();
            try {
                File testDir = new File(getFilesDir(), "test");
                JSONObject test = new JSONObject(
                    read(new FileInputStream(new File(testDir, name + ".json")), LIMIT));
                String id = test.optString("session", "android-test");
                boolean existingSession=new File(getFilesDir(),"workspaces/"+id+"/session.json").isFile();
                if(!test.optBoolean("hardware_preserve_handles") || !id.equals(sessionId))loadSession(id);
                // Explicit fixture grants keep transport-focused tests separate
                // from the lazy-permission tests. Existing grants are untouched.
                if (!existingSession && test.has("initial_permissions")) {
                    permissions=loadPermissions(test.get("initial_permissions"));
                    save();updateUiFacts();
                }
                workers.fixtures = test.optJSONObject("worker_responses");
                if (test.has("desktop_account_tests")) {
                    Class<?> checks = Class.forName("org.flexscript.collie.ModelClientChecks");
                    JSONObject result = (JSONObject) checks.getMethod("desktop", MainActivity.class, File.class, JSONObject.class)
                        .invoke(null, this, session, test.getJSONObject("desktop_account_tests"));
                    report.put("desktop_accounts", result);
                    if (!result.optBoolean("ok")) throw new IOException("Desktop account checks failed.");
                } else if (test.optBoolean("model_account_tests")) {
                    Class<?> checks = Class.forName("org.flexscript.collie.ModelClientChecks");
                    JSONObject result = (JSONObject) checks.getMethod("run", MainActivity.class, File.class)
                        .invoke(null, this, session);
                    report.put("model_accounts", result);
                    if (!result.optBoolean("ok")) throw new IOException("Model account checks failed.");
                } else if (test.optBoolean("hardware_tests")) {
                    Class<?> checks=Class.forName(test.optBoolean("hardware_hid_adapter_tests")?"org.flexscript.collie.HardwareHidAdapterChecks":
                            test.optBoolean("hardware_bluetooth_loss_tests")?"org.flexscript.collie.HardwareBluetoothLossChecks":test.optBoolean("hardware_bluetooth_io_tests")?"org.flexscript.collie.HardwareBluetoothIoChecks":test.optBoolean("hardware_bluetooth_deadline_tests")?"org.flexscript.collie.HardwareBluetoothDeadlineChecks":test.optBoolean("hardware_usb_iso_tests")?"org.flexscript.collie.HardwareUsbIsoChecks":test.optBoolean("hardware_sensor_tests")?"org.flexscript.collie.HardwareSensorChecks":test.optBoolean("hardware_document_provider_tests")?"org.flexscript.collie.HardwareDocumentProviderChecks":test.optBoolean("hardware_haptic_tests")?"org.flexscript.collie.HardwareHapticChecks":test.optBoolean("hardware_uwb_aosp_tests")?"org.flexscript.collie.HardwareUwbAospChecks":test.optBoolean("hardware_uwb_gms_tests")?"org.flexscript.collie.HardwareUwbGmsChecks":test.optBoolean("hardware_hce_control_tests")?"org.flexscript.collie.HardwareHceControlChecks":test.optBoolean("hardware_ble_set_tests")?"org.flexscript.collie.HardwareBleSetChecks":test.optBoolean("hardware_accessibility_tests")?"org.flexscript.collie.HardwareAccessibilityChecks":test.optBoolean("hardware_screen_tests")?"org.flexscript.collie.HardwareScreenChecks":test.optBoolean("hardware_hce_tests")?"org.flexscript.collie.HardwareHceChecks":test.optBoolean("hardware_camera_tests")?"org.flexscript.collie.HardwareCameraChecks":test.optBoolean("hardware_document_tests")?"org.flexscript.collie.HardwareDocumentChecks":test.optBoolean("hardware_uwb_tests")?"org.flexscript.collie.HardwareUwbChecks":test.optBoolean("hardware_biometric_tests")?"org.flexscript.collie.HardwareBiometricChecks":test.optBoolean("hardware_input_tests")?"org.flexscript.collie.HardwareInputChecks":"org.flexscript.collie.HardwareNetworkChecks");
                    JSONObject result=(JSONObject)checks.getMethod(test.optBoolean("hardware_bluetooth_radio_tests")?"runRadio":test.optBoolean("hardware_bluetooth_revoke_tests")?"runRevoke":test.optBoolean("hardware_usb_iso_prepare_tests")?"runPrepare":test.optBoolean("hardware_sensor_prepare_tests")?"runPrepare":test.optBoolean("hardware_document_provider_write_tests")?"runWrite":test.optBoolean("hardware_document_provider_binder_tests")?"runBinder":test.optBoolean("hardware_document_provider_death_tests")?"runDeath":test.optBoolean("hardware_document_provider_recovered_tests")?"runRecovered":test.optBoolean("hardware_document_provider_baseline_tests")?"runBaseline":test.optBoolean("hardware_document_provider_prepare_tests")?"runPrepare":test.optBoolean("hardware_document_provider_cleanup_tests")?"runCleanup":test.optBoolean("hardware_hce_control_restore_tests")?"runRestore":test.optBoolean("hardware_hce_control_recovered_tests")?"runRecovered":test.optBoolean("hardware_hce_control_orphan_tests")?"runOrphan":test.optBoolean("hardware_ble_hidden_tests")?"runHidden":test.optBoolean("hardware_ble_startup_deadline_tests")?"runStartupDeadline":test.optBoolean("hardware_ble_request_deadline_tests")?"runRequestDeadline":test.optBoolean("hardware_screen_background_tests")?"runBackground":test.optBoolean("hardware_screen_frame_tests")?"runFrame":test.optBoolean("hardware_screen_video_tests")?"runVideo":test.optBoolean("hardware_hce_background_tests")?"runBackground":test.optBoolean("hardware_hce_orphan_tests")?"runOrphan":test.optBoolean("hardware_hce_recovered_tests")?"runRecovered":test.optBoolean("hardware_camera_yuv_tests")?"runYuv":test.optBoolean("hardware_camera_lifecycle_tests")?"runLifecycle":test.optBoolean("hardware_camera_physical_tests")?"runPhysical":test.optBoolean("hardware_camera_manual_tests")?"runManual":test.optBoolean("hardware_camera_video_tests")?"runVideo":test.optBoolean("hardware_document_read_grant_tests")?"runReadGrant":test.optBoolean("hardware_document_live_tests")?"runLive":test.optBoolean("hardware_document_revoke_tests")?"runRevoke":test.optBoolean("hardware_uwb_lifecycle_tests")?"runLifecycle":test.optBoolean("hardware_biometric_late_tests")?"runLate":test.optBoolean("hardware_biometric_live_tests")?"runLive":test.optBoolean("hardware_nfc_tests")?"runNfc":test.optBoolean("hardware_bluetooth_tests")?"runBluetooth":test.optBoolean("hardware_aware_tests")?"runAware":test.optBoolean("hardware_revocation_tests")?"runRevocation":test.optBoolean("hardware_wifi_tests")?"runWifi":test.optBoolean("hardware_wifi_request_tests")?"runWifiRequest":test.optBoolean("hardware_wifi_recovery_tests")?"runWifiRecovery":test.optBoolean("hardware_cellular_tests")?"runCellular":test.optBoolean("hardware_microphone_tests")?"runMicrophone":test.optBoolean("hardware_vpn_tests")?"runVpn":"run",MainActivity.class,File.class).invoke(null,this,session);
                    report.put("hardware",result);if(!result.optBoolean("ok"))throw new IOException(result.toString());
                } else if (test.has("ui_packets")) {
                    java.util.concurrent.CountDownLatch ready = new java.util.concurrent.CountDownLatch(1);
                    runOnUiThread(() -> {
                        try {
                            Class<?> checks = Class.forName("org.flexscript.collie.UiRendererChecks");
                            JSONObject result = (JSONObject)checks.getMethod("run", Activity.class,
                                android.view.ViewGroup.class, JSONArray.class)
                                .invoke(null, this, navigation, test.getJSONArray("ui_packets"));
                            report.put("ui", result);
                        } catch (Exception error) {
                            try { report.put("ui", new JSONObject().put("ok", false).put("error", (error.getCause() == null ? error : error.getCause()).toString())); }
                            catch (Exception ignored) {}
                        } finally { ready.countDown(); }
                    });
                    if (!ready.await(20, java.util.concurrent.TimeUnit.SECONDS)) throw new IOException("UI checks timed out.");
                    if (!report.getJSONObject("ui").optBoolean("ok")) throw new IOException(report.getJSONObject("ui").toString());
                } else if (test.optBoolean("resume_pending")) {
                    continueTurn(test.optJSONArray("responses"));
                } else if (test.optBoolean("resume_only")) {
                    // Restore an existing conversation for UI/lifecycle verification.
                } else if (test.has("source")) {
                    if (test.optBoolean("cancel_before_run"))
                        nativeCancel();
                    JSONObject r = engine(
                        3, new JSONObject()
                               .put("config", config())
                               .put("source", test.getString("source"))
                               .put("_cancel_before_run", test.optBoolean("cancel_before_run"))
                               .put("history", archive));
                    addCard("source", test.getString("source"));
                    addResult(r);
                    report.put("observation", r);
                } else
                    turn(test.getString("prompt"), test.optJSONArray("responses"));
                report.put("ok", true).put("messages", messages).put("session", sessionId);
                if (selfUi != null) {
                    try { report.put("self_ui", selfUi.statusJson()); } catch (Exception ignored) {}
                }
                try {
                    report.put("workers", workers.data("list", 0).getJSONArray("workers"));
                } catch (Exception ignored) {
                }
            } catch (Exception e) {
                try {
                    report.put("ok", false).put("error", safe(e));
                } catch (Exception ignored) {
                }
                showError(safe(e));
            } finally {
                // A result hands control back to the external debug driver.
                // Publish on this single-thread executor after begin() finishes
                // saving the conversation and clears busy; otherwise the next
                // test intent can arrive during that cleanup and be ignored.
                String resultText=report.toString();
                worker.execute(() -> {
                    try {
                        File dir = new File(getFilesDir(), "test");
                        dir.mkdirs();
                        atomic(new File(dir, name + ".result.json"), resultText);
                    } catch (Exception e) {
                        showError("Cannot save test result.");
                    }
                });
            }
        });
    }
    @Override
    public void onRequestPermissionsResult(int requestCode,String[] requested,int[] results) {
        super.onRequestPermissionsResult(requestCode,requested,results);
        if (requestCode == VoiceCall.PERMISSION) { if (ui != null) ui.voice.permissionResult(); return; }
        if(requestCode==LocalBrowser.NOTIFICATIONS){ if(browser!=null) browser.notificationResult(); return; }
        if(requestCode==57){
            String owner=getPreferences(0).getString("manual_camera_session","");getPreferences(0).edit().remove("manual_camera_session").commit();
            if(!destroyed&&owner.equals(sessionId)){
                if(checkSelfPermission(android.Manifest.permission.CAMERA)==android.content.pm.PackageManager.PERMISSION_GRANTED)takePhotoGranted();
                else ui.notice("Camera permission was not granted.");
            }return;
        }
        hardwareConsent.result(requestCode,requested,results);
    }
    @Override
    protected void onDestroy() {
        if (ui != null) ui.voice.end();
        if (browser != null) browser.close();
        if (streams != null) streams.close();
        destroyed = true;
        cancelIdleSummary();
        stopTrialTimer();
        if (SELF_UI == selfUi) SELF_UI = null;
        if (MINI_APPS == miniApps) MINI_APPS = null;
        if (miniApps != null) miniApps.onPause();
        if (approvalWatcher != null) approvalWatcher.close();
        if (openAiLogin != null) openAiLogin.close();
        hardwareConsent.close();
        if (activeTask != null)
            activeTask.close();
        stopped = true;
        nativeCancel();
        VmInternet.cancel();VmHardware.cancel();VmHardware.closeWorkspace(null);
        if(modelRoute!=null)modelRoute.close();
        if (workers != null)
            workers.close();
        worker.shutdown();
        super.onDestroy();
    }
}
