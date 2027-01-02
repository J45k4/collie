package org.flexscript.collie;

import java.io.*;
import java.net.HttpURLConnection;
import org.json.*;

/**
 * Executes platform effects requested by the shared Flexscript conversation
 * machine. No scheduling, tool/history mutation, compaction or resume policy.
 */
final class PlatformTask implements AutoCloseable {
    interface Check {
        void run() throws Exception;
    }
    interface Update {
        void apply(JSONObject state, JSONArray cards) throws Exception;
    }
    final MainActivity host;
    final File root;
    final ModelClient client;
    final long id;
    final String turn;
    WorkerManager.VoiceJob voiceJob;
    int voiceSlot;
    volatile long waitingFor;
    boolean voiceBrowser() {
        return id>0 && voiceJob!=null && voiceSlot>1 && !voiceJob.detached && !cancelled && !closed;
    }
    volatile String progress;
    // Opaque local or paired account identity. Never a token.
    String summaryRoute = "";
    boolean idleSummary;
    private long summaryExpiresAt;
    final PhonePixels phone;
    private PhonePixels delegatedPhone;
    volatile int browserAttempts;
    volatile boolean browserDeclined;
    final String[] browserCardIds=new String[BrowserSessions.COUNT];
    boolean triedBrowser(int slot) { return (browserAttempts & (1<<(slot-1)))!=0; }
    private void browserCard(JSONObject card) {
        if (card==null) return;
        int slot=card.optInt("browser_slot",1);
        if (slot>=1 && slot<=browserCardIds.length) browserCardIds[slot-1]=card.optString("browser_id",null);
    }
    private BrowserGrant delegatedBrowser;
    final CodexSocket socket = new CodexSocket();
    private final Check owner;
    volatile boolean closed, cancelled;
    volatile HttpURLConnection connection;
    volatile okhttp3.Call desktopCall;
    // The main looper can offer text while this job is waiting on the model
    // or running a tool. Only the engine commits text to a conversation.
    private String steerId = "";
    private int steerThread;
    private boolean accepting;
    private volatile boolean responding, redirect;
    private JSONArray updates = new JSONArray();
    PlatformTask(MainActivity host, File root, long id, Check owner) {
        this(host, root, id, owner, host.modelClient);
    }
    PlatformTask(MainActivity host, File root, long id, Check owner, ModelClient client) {
        this.client = client;
        this.host = host;
        this.root = root;
        this.id = id;
        turn = java.util.UUID.randomUUID().toString();
        phone = id == 0 ? new PhonePixels(this) : null;
        this.owner = owner;
    }
    void checkTurn() throws Exception {
        if (closed || cancelled || Thread.currentThread().isInterrupted())
            throw new IOException("Cancelled.");
        if (owner != null)
            owner.run();
    }
    void check() throws Exception {
        checkTurn();
        if (redirect) throw new IOException("Reply redirected.");
    }
    synchronized boolean steer(JSONObject command) {
        String text = command.optString("text");
        if (!accepting || closed || cancelled || steerId.isEmpty() || !steerId.equals(command.optString("steer_id"))
            || steerThread != command.optInt("thread_id", -1) || updates.length() >= 8 || text.trim().isEmpty()
            || text.getBytes(java.nio.charset.StandardCharsets.UTF_8).length > 32768) return false;
        updates.put(text);
        if (responding && !redirect) {
            // Interrupt only this request. cancel() would revoke this turn's
            // device grants and permanently close its transport.
            redirect = true;
            socket.close();
            okhttp3.Call linked = desktopCall;
            if (linked != null) linked.cancel();
            HttpURLConnection current = connection;
            if (current != null) current.disconnect();
        }
        return true;
    }
    private synchronized JSONObject prepareTransition(String action, JSONObject state, JSONObject event) throws JSONException {
        accepting = false;
        boolean replace = redirect;
        responding = redirect = false;
        if (updates.length() == 0 || cancelled || closed) return event;
        if ("failure".equals(action) && !replace && state.optJSONObject("pending_execution")==null) return event;
        if (replace) {
            // Even a reply that won the transport race must never execute.
            event = new JSONObject().put("agent_ticket", event.getJSONObject("agent_ticket"));
        }
        return event.put("steering", new JSONObject().put("run_id", steerId)
            .put("thread_id", steerThread).put("messages", updates));
    }
    private synchronized void nextEffect(JSONObject command, JSONObject state, boolean delivered) {
        if (delivered) updates = new JSONArray();
        String run = command.optString("steer_id");
        if (!run.equals(steerId)) host.steerable(this, run);
        steerId = run;
        steerThread = state.optInt("active_thread");
        responding = "model".equals(command.optString("kind")) && !command.optBoolean("compact");
        accepting = !run.isEmpty();
    }
    private synchronized void finishSteering() {
        accepting = false;
        if (!steerId.isEmpty()) host.steerable(this, "");
        if (updates.length() > 0 && !closed) {
            StringBuilder draft = new StringBuilder();
            for (int i=0;i<updates.length();i++) {
                if (i>0) draft.append('\n');
                draft.append(updates.optString(i));
            }
            host.unsentSteering(this, draft.toString(), steerThread);
        }
    }
    // A suspended phone can wake up after an account check or handshake.
    // Once sent, the response may finish outside the estimated warm window.
    boolean guardedUpload() { return responding || idleSummary || delegatedBrowser!=null; }
    void checkUpload() throws Exception {
        check();
        if (delegatedBrowser!=null) delegatedBrowser.checkUpload(this);
        if (idleSummary && System.currentTimeMillis() / 1000L >= summaryExpiresAt)
            throw new IOException("Idle summary window ended.");
    }
    void cancel() {
        cancelled = true;
        if (browserAttempts!=0 && host.browser!=null) host.browser.finish(this,false);
        socket.cancel();
        okhttp3.Call linked = desktopCall;
        if (linked != null) linked.cancel();
        if (phone != null) phone.end();
        HttpURLConnection c = connection;
        if (c != null)
            c.disconnect();
    }
    public void close() {
        closed = true;
        cancel();
    }
    // A summary is exactly one text request. It cannot enter runLoop, even
    // if a provider returns a tool call or a malformed response.
    JSONObject summarize(JSONObject state, JSONObject command) throws Exception {
        check();
        JSONObject ticket = state.getJSONObject("idle_summary");
        if (!idleSummary || id != 0 || summaryRoute.isEmpty() || !summaryRoute.equals(ticket.optString("route")))
            throw new IOException("Missing original chat account.");
        summaryExpiresAt = ticket.getLong("expires_at");
        long thread = ticket.getLong("thread_id");
        JSONObject context = thread == 0 ? state : state.getJSONObject("thread_contexts")
            .getJSONObject(Long.toString(thread));
        JSONObject base = new JSONObject().put("config", host.workerConfig(root, 0))
            .put("idle_summary", ticket).put("messages", context.getJSONArray("messages"))
            .put("turn_started", state.getLong("turn_started"));
        JSONObject body = host.engineAt(root, 1, base);
        checkUpload();
        return host.responseAt(body, false, null, command.getInt("response_index"), root, base, this);
    }
    void run(String action, JSONObject state, JSONObject input, JSONArray fixture, Update update)
        throws Exception {
        try {
            runLoop(action, state, input, fixture, update);
        } finally {
            if (id==0) finishSteering();
            socket.close();
            if (delegatedPhone!=null) delegatedPhone.release(this);
            if (delegatedBrowser!=null) delegatedBrowser.release(this);
        }
    }
    private void runLoop(String action, JSONObject state, JSONObject input, JSONArray fixture, Update update)
        throws Exception {
        JSONObject event = input;
        for (;;) {
            if (id==0) {
                event = prepareTransition(action, state, event);
                if (event != null && event.has("steering") && "model".equals(state.optString("phase"))) action = "steer";
            }
            JSONObject config = host.workerConfig(root, id);
            JSONObject request = new JSONObject()
                                     .put("config", config)
                                     .put("state", state)
                                     .put("action", action)
                                     .put("fixture", fixture != null);
            if (event != null)
                for (java.util.Iterator<String> keys = event.keys(); keys.hasNext();) {
                    String key = keys.next();
                    request.put(key, event.get(key));
                }
            JSONObject transition = host.engineAt(root, 8, request);
            state = transition.getJSONObject("state");
            JSONObject command = transition.getJSONObject("command");
            waitingFor=command.optLong("waiting_for",0);
            if (id==0) nextEffect(command, state, request.has("steering"));
            JSONArray added = transition.getJSONArray("cards");
            if (update != null)
                update.apply(state, added);
            if (action.equals("failure") && cancelled)
                return;
            if (command.getString("kind").equals("done")) {
                if (command.has("error"))
                    throw new IOException(command.getString("error"));
                // A checkpoint can end this loop without a final answer.
                // Only collapse the tab if chat actually received its card.
                if (browserAttempts!=0 && added.length()>0) {
                    JSONObject card=added.getJSONObject(added.length()-1);
                    browserCard(card.optJSONObject("browser_result"));
                    JSONArray results=card.optJSONArray("browser_results");
                    if (results!=null) for (int i=0;i<results.length();i++) browserCard(results.optJSONObject(i));
                }
                return;
            }
            try {
                check();
                event = new JSONObject();
                if (command.has("agent_ticket"))
                    event.put("agent_ticket", command.getJSONObject("agent_ticket"));
                switch (command.getString("kind")) {
                case "delegate_input":
                case "delegate_model":
                case "delegate_save": {
                    if (id<=0) throw new IOException("Missing delegated worker.");
                    String target=command.getString("target");
                    boolean browser=target.equals("browser");
                    PlatformTask parent=host.delegationOwner(root,command.getString("turn"),browser ? command.optLong("owner",0) : 0);
                    boolean visual=target.equals("this_phone") || browser;
                    if (browser) {
                        BrowserGrant grant=host.browser.route(parent,command);
                        if (delegatedBrowser!=null && delegatedBrowser!=grant) throw new IOException("Browser session changed.");
                        delegatedBrowser=grant;
                    } else if (visual) delegatedPhone=parent.phone;
                    else if (!target.equals("text")) throw new IOException("Unavailable delegation target.");
                    String kind=command.getString("kind");
                    if (kind.equals("delegate_model")) {
                        JSONObject body=command.getJSONObject("body");
                        if (visual) {
                            progress=(browser?"Terra · Browser "+delegatedBrowser.host.slot+" · Step ":"Terra · Using this phone · Step ")+(command.getInt("decision")+1);
                            if (browser) delegatedBrowser.attach(this,body);
                            else delegatedPhone.attach(this,body);
                        } else progress="Terra · Analyzing text…";
                        JSONObject base=new JSONObject().put("config",config).put("delegated",true);
                        event.put("reply",host.responseAt(body,false,fixture,command.getInt("response_index"),root,base,this));
                        action="delegate_reply";
                    } else if (!visual) throw new IOException("No screen was granted.");
                    else if (kind.equals("delegate_input")) {
                        JSONObject packet=command.getJSONObject("packet");
                        event.put("stale",browser ? delegatedBrowser.input(this,packet) : delegatedPhone.input(this,packet));
                        action="delegate_seen";
                    } else {
                        event.put("frame",browser ? delegatedBrowser.evidence(this,state.optString("report")) : delegatedPhone.evidence(this));
                        action="delegate_saved";
                    }
                    break;
                }
                case "model": {
                    JSONObject base = new JSONObject()
                                          .put("config", config)
                                          .put("defer_format", true)
                                          .put("turn_started", state.optLong("turn_started"))
                                          .put("messages", state.getJSONArray("messages"));
                    boolean compact = command.getBoolean("compact");
                    JSONObject body = host.engineAt(root, command.getInt("engine_op"), base);
                    if (phone != null && !compact) phone.decision(body);
                    JSONObject reply = host.responseAt(
                        body, compact, fixture,
                        command.getInt("response_index"), root, base, this);
                    event.put("reply", reply);
                    if (!compact && id==0 && browserAttempts!=0)
                        host.browser.attachResults(this,event);
                    if (!compact && id == 0 && !summaryRoute.isEmpty()) event.put("summary_route", summaryRoute);
                    action = compact ? "compacted" : "reply";
                    break;
                }
                case "feedback": {
                    JSONObject base = new JSONObject().put("config", config).put("defer_format", true)
                        .put("turn_started", state.optLong("turn_started"))
                        .put("messages", command.getJSONArray("messages")).put("feedback", true);
                    event.put("reply", host.responseAt(host.engineAt(root, 1, base), false, fixture,
                        command.getInt("response_index"), root, base, this));
                    action = "feedback";
                    break;
                }
                case "autoreview": {
                    JSONObject base = new JSONObject().put("config", config)
                        .put("messages", new JSONArray()).put("feedback", true).put("autoreview", true);
                    event.put("request_id", command.getLong("request_id"))
                        .put("call_id", command.getString("call_id"))
                        .put("attempt", command.getInt("attempt"));
                    event.put("reply", host.responseAt(command.getJSONObject("body"), false, fixture,
                        command.getInt("response_index"), root, base, this));
                    action = "reviewed";
                    break;
                }
                case "vm": {
                    JSONObject vm = command.getJSONObject("request")
                                        .put("config", config)
                                        .put("history", state.getJSONArray("archive"));
                    event.put("observation", host.engineAt(root, 3, vm));
                    action = "observation";
                    break;
                }
                case "platform_permission":
                    host.hardwareConsent.await(this,command.getJSONObject("signal"));
                    action = "platform_completed";
                    break;
                case "permission":
                    host.permissionPrompts.await(this,command.getJSONObject("signal"));
                    action = "next";
                    break;
                case "wait":
                    if (id == 0)
                        host.waitingFor(command.getLong("waiting_for"));
                    Thread.sleep(command.getInt("milliseconds"));
                    action = "next";
                    break;
                case "open_app":
                    host.openAppFromChat(this, command.getJSONObject("signal"));
                    action = "app_result";
                    break;
                case "self_ui": {
                    JSONObject signal = command.getJSONObject("signal");
                    try {
                        String act = signal.optString("action", "");
                        JSONObject res = act.startsWith("app_")
                            ? host.miniApps.runSignal(signal)
                            : host.selfUi.runCompileSignal(signal);
                        event.put("text", res.toString()).put("error", "");
                    } catch (Exception err) {
                        event.put("text", "").put("error", MainActivity.safe(err));
                    }
                    action = "self_ui_completed";
                    break;
                }
                default:
                    throw new IOException("Unknown platform effect.");
                }
            } catch (Exception error) {
                if (closed || host.platformClosed())
                    throw error;
                action = "failure";
                event = new JSONObject()
                            .put("error", MainActivity.safe(error))
                            .put("cancelled", cancelled);
                if (command.has("agent_ticket"))
                    event.put("agent_ticket", command.getJSONObject("agent_ticket"));
            }
        }
    }
}
