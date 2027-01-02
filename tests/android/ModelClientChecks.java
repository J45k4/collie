package org.flexscript.collie;

import android.net.Network;
import java.io.*;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.cert.Certificate;
import java.util.*;
import javax.net.ssl.HttpsURLConnection;
import okhttp3.Request;
import okhttp3.WebSocket;
import okio.ByteString;
import org.json.*;

/** Debug APK only. The real task, ARM64 engine and Keystore run on Android.
 * Only the remote peers are scripted, with no route to a live provider. */
public final class ModelClientChecks {
    private static final String KEY = "dummy-go-credential-android-test";
    private static final String START = "{\"type\":\"response.created\",\"response\":{\"id\":\"resp_test\"}}";
    private static final String TEXT = "{\"type\":\"response.output_text.delta\",\"delta\":\"partial\"}";
    private static final String TOOL = "{\"type\":\"response.output_item.added\",\"item\":{\"type\":\"custom_tool_call\",\"name\":\"flexscript\",\"id\":\"tool_test\"}}";
    private static final String PROMPT = "Run the local calculation once";
    private static final String SOURCE = "fn main(){syscall(1,1,\"calculated42\",12,0,0,0);return 0;}";
    private static final String DONE = "data: [DONE]\n\n";
    private static final String ANSWER = "data: {\"choices\":[{\"delta\":{\"content\":\"Calculation finished\"},\"finish_reason\":\"stop\"}]}\n\n" + DONE;

    private static void check(boolean ok, String message) throws IOException {
        if (!ok) throw new IOException(message);
    }

    private static JSONObject credential(String id, long expires) throws Exception {
        JSONObject claims = new JSONObject().put("sub", id).put("exp", expires);
        String token = "e30." + Base64.getUrlEncoder().withoutPadding()
            .encodeToString(claims.toString().getBytes(StandardCharsets.UTF_8)) + ".test";
        return new JSONObject().put("auth_mode", "chatgpt")
            .put("tokens", new JSONObject().put("account_id", id).put("access_token", token));
    }

    private static String quota(long reset) {
        return "{\"type\":\"error\",\"status\":429,\"error\":{\"code\":\"usage_limit_reached\",\"resets_at\":" + reset + "}}";
    }

    private static String program(boolean finished) throws Exception {
        JSONObject function = new JSONObject().put("name","flexscript")
            .put("arguments", new JSONObject().put("source", SOURCE).toString());
        JSONObject call = new JSONObject().put("index",0).put("id","call_test").put("function",function);
        JSONObject choice = new JSONObject().put("delta", new JSONObject().put("tool_calls",new JSONArray().put(call)));
        if (finished) choice.put("finish_reason", "tool_calls");
        return "data: " + new JSONObject().put("choices", new JSONArray().put(choice)) + "\n\n" + DONE;
    }

    private static final class Exchange extends HttpsURLConnection {
        final ByteArrayOutputStream data = new ByteArrayOutputStream();
        final int status;
        final byte[] response;
        boolean disconnected;

        Exchange(URL url, int status, String body) {
            super(url);
            this.status = status;
            this.response = body.getBytes(StandardCharsets.UTF_8);
        }
        public void connect() {}
        public void disconnect() { disconnected = true; }
        public boolean usingProxy() { return false; }
        public int getResponseCode() { return status; }
        public String getContentType() { return "text/event-stream; charset=utf-8"; }
        public OutputStream getOutputStream() { return data; }
        public InputStream getInputStream() { return new ByteArrayInputStream(response); }
        public InputStream getErrorStream() { return getInputStream(); }
        public String getCipherSuite() { return ""; }
        public Certificate[] getLocalCertificates() { return null; }
        public Certificate[] getServerCertificates() { return null; }

        void verifyGo(File workspace, boolean toolResult) throws Exception {
            check(disconnected && !getInstanceFollowRedirects() && "POST".equals(getRequestMethod()), "Go connection lifecycle");
            check("https://opencode.ai/inference/go/openai/v1/chat/completions".equals(url.toString()), "Go URL");
            check(("Bearer " + KEY).equals(getRequestProperty("Authorization"))
                && getRequestProperty("ChatGPT-Account-ID") == null, "Cross-provider headers");
            check(("ses_" + workspace.getName()).equals(getRequestProperty("x-opencode-session"))
                && getRequestProperty("x-opencode-request").startsWith("req_"), "Go session headers");
            String raw = data.toString("UTF-8");
            JSONObject body = new JSONObject(raw);
            check("glm-5.4".equals(body.getString("model")) && body.getBoolean("stream")
                && !body.has("type") && !body.has("input") && !raw.contains(KEY)
                && body.getJSONArray("tools").length() > 0, "Incorrect GLM request");
            String messages = body.getJSONArray("messages").toString();
            check(messages.contains(PROMPT) && messages.contains("calculated42") == toolResult, "GLM conversation history");
        }
    }

    private static final class Wire extends ModelClient.Wire {
        final ArrayDeque<String[]> sockets = new ArrayDeque<>();
        final ArrayDeque<String> bodies = new ArrayDeque<>();
        final ArrayDeque<Integer> codes = new ArrayDeque<>();
        final ArrayList<Exchange> sent = new ArrayList<>();
        final ArrayList<Request> upgrades = new ArrayList<>();
        final ArrayList<String> creates = new ArrayList<>();
        void http(int code, String body) { codes.add(code); bodies.add(body); }
        void socket(String... events) { sockets.add(events); }

        @Override HttpsURLConnection connect(URL url, Network network) throws Exception {
            check(!codes.isEmpty(), "Unexpected model request");
            Exchange exchange = new Exchange(url, codes.remove(), bodies.remove());
            sent.add(exchange);
            return exchange;
        }
        @Override WebSocket.Factory sockets(Network network, int connectMs) {
            return (request, listener) -> {
                upgrades.add(request);
                String[] events = sockets.remove();
                WebSocket socket = new WebSocket() {
                    public Request request() { return request; }
                    public long queueSize() { return 0; }
                    public boolean send(String data) {
                        creates.add(data);
                        for (String event : events) listener.onMessage(this, event);
                        return true;
                    }
                    public boolean send(ByteString data) { return false; }
                    public boolean close(int code, String reason) { return true; }
                    public void cancel() {}
                };
                if (events.length == 0) listener.onFailure(socket, new IOException("Upgrade unavailable"), null);
                else listener.onOpen(socket, null);
                return socket;
            };
        }
    }

    private final MainActivity host;
    private final File workspace;
    private final AccountStore store;
    private final PairingFile key;
    private final OpenAiLogin login;
    private long now = System.currentTimeMillis() / 1000;
    private String first, next;
    private ModelAccounts accounts;
    private ModelClient client;
    private Wire wire;

    private ModelClientChecks(MainActivity host, File workspace, File credentials) {
        this.host = host;
        this.workspace = workspace;
        store = new AccountStore(credentials);
        key = new PairingFile(host, "collie.test.model." + credentials.getName(), credentials.getName());
        login = new OpenAiLogin(store, null); // Imported synthetic tokens cannot refresh.
    }

    private void reset() throws Exception {
        if (first != null) check(store.select(first), "Cannot select initial test account");
        accounts = new ModelAccounts(store, key, () -> now);
        wire = new Wire();
        client = new ModelClient(host, accounts, login, wire);
    }

    private PlatformTask task() {
        return new PlatformTask(host, workspace, 0, null, client);
    }

    private JSONObject send(boolean compact, boolean delegated) throws Exception {
        try (PlatformTask task = task()) {
            JSONObject base = new JSONObject().put("config", host.workerConfig(workspace, 0))
                .put("messages", new JSONArray().put(new JSONObject().put("role", "user").put("content",PROMPT)))
                .put("defer_format",true).put("delegated", delegated);
            JSONObject body = host.engineAt(workspace, 1, base);
            return client.response(body, compact, base, task, null);
        }
    }

    private IOException failure(boolean compact, boolean delegated) throws Exception {
        try { send(compact, delegated); }
        catch (IOException expected) { return expected; }
        throw new IOException("Unexpected model success");
    }

    private static final String AUDIO = "v=0\r\nm=audio 9 UDP/TLS/RTP/SAVPF 111\r\na=sendrecv\r\n" +
        "a=ice-ufrag:test\r\na=ice-pwd:synthetic\r\na=fingerprint:sha-256 12:34\r\n" +
        "m=application 9 UDP/DTLS/SCTP webrtc-datachannel\r\na=sctp-port:5000\r\n";

    private String live() throws Exception {
        JSONArray recent = new JSONArray()
            .put(new JSONObject().put("kind", "user").put("text", "Hello"))
            .put(new JSONObject().put("kind", "result").put("text", "private-tool-result"))
            .put(new JSONObject().put("kind", "assistant").put("thread_id", 9).put("text", "other-thread"));
        JSONObject offer = MainActivity.stockUiCall(new JSONObject().put("action", "live_offer")
            .put("sdp", AUDIO).put("recent", recent));
        try (PlatformTask task = task()) { return client.live(offer, task); }
    }

    private void voiceLogin() throws Exception {
        reset();
        wire.http(201, AUDIO);
        check(AUDIO.equals(live()) && wire.sent.size() == 1 && wire.upgrades.isEmpty(), "Voice session allocation");
        Exchange http = wire.sent.get(0);
        JSONObject body = new JSONObject(http.data.toString("UTF-8"));
        JSONObject session = body.getJSONObject("session");
        check(http.disconnected && !http.getInstanceFollowRedirects() && "POST".equals(http.getRequestMethod())
            && "https://chatgpt.com/backend-api/codex/realtime/calls?intent=quicksilver&architecture=avas".equals(http.getURL().toString())
            && "quicksilver=v2".equals(http.getRequestProperty("OpenAI-Alpha"))
            && "start".equals(http.getRequestProperty("ChatGPT-Account-ID"))
            && http.getRequestProperty("Authorization").startsWith("Bearer e30."), "Wrong voice login");
        java.util.HashSet<UUID> ids = new java.util.HashSet<>();
        for (String name : new String[]{"session-id", "thread-id", "x-session-id"})
            ids.add(UUID.fromString(http.getRequestProperty(name)));
        check(ids.size() == 3 && !body.toString().contains(KEY) && !body.toString().contains("e30.")
            && "gpt-live-1.1-codex".equals(session.getString("model"))
            && "client".equals(session.getJSONObject("delegation").getString("type"))
            && "cove".equals(session.getJSONObject("audio").getJSONObject("output").getString("voice"))
            && session.getJSONArray("initial_items").length() == 1 && session.toString().contains("Hello")
            && !session.toString().contains("private-tool-result") && !session.toString().contains("other-thread"),
            "Unbounded or incorrect voice session");
        wire.http(429, "private diagnostic");
        try { live(); throw new IOException("Unexpected voice replay"); }
        catch (ModelClient.Rejected expected) { check(expected.status == 429, "Voice quota status"); }
        check(wire.sent.size() == 2 && first.equals(store.activeEntry().id), "Replayed voice call on another account");
    }

    private void rotate() throws Exception {
        first = store.addOrUpdate(credential("start", now + 8000), true).id;
        store.addOrUpdate(credential("expired", now - 1000), true);
        next = store.addOrUpdate(credential("next", now + 8000), true).id;
        reset();
        check(!accounts.usingGo(), "ChatGPT should be preferred");
        wire.socket(START, quota(now + 60));
        wire.socket();  // Second login falls back to HTTPS before sending response.create.
        wire.http(429, quota(now + 900));
        wire.http(200, program(true));
        wire.http(200, ANSWER);
        JSONArray cards = new JSONArray();
        try (PlatformTask task = task()) {
            task.run("begin", new JSONObject(), new JSONObject().put("text", PROMPT).put("attachments", new JSONArray()),
                null, (state, added) -> {
                    check(!state.toString().contains(KEY), "Credential in session");
                    for (int i = 0; i < added.length(); i++) cards.put(added.get(i));
                });
        }
        check(wire.upgrades.size() == 2 && wire.creates.size() == 1 && wire.sent.size() == 3, "Duplicate request");
        check("start".equals(wire.upgrades.get(0).header("ChatGPT-Account-ID"))
            && "next".equals(wire.upgrades.get(1).header("ChatGPT-Account-ID"))
            && !wire.upgrades.get(0).header("Authorization").equals(wire.upgrades.get(1).header("Authorization")),
            "Incorrect saved account order");
        check("response.create".equals(new JSONObject(wire.creates.get(0)).getString("type")), "Codex WS body");
        Exchange second = wire.sent.get(0);
        check(second.disconnected && "chatgpt.com".equals(second.getURL().getHost())
            && "next".equals(second.getRequestProperty("ChatGPT-Account-ID"))
            && second.getRequestProperty("x-opencode-session") == null
            && !new JSONObject(second.data.toString("UTF-8")).has("type"), "Codex HTTPS body or headers");
        wire.sent.get(1).verifyGo(workspace, false);
        wire.sent.get(2).verifyGo(workspace, true);
        check(!wire.sent.get(1).getRequestProperty("x-opencode-request").equals(wire.sent.get(2)
            .getRequestProperty("x-opencode-request")), "Duplicate Go request ID");
        int executed = 0;
        for (int i = 0; i < cards.length(); i++)
            if ("result".equals(cards.getJSONObject(i).optString("kind"))) executed++;
        check(executed == 1 && cards.toString().contains("Calculation finished") && !cards.toString().contains(KEY),
            "Expected one VM result and the final reply");
        check(accounts.usingGo() && next.equals(store.activeEntry().id), "Missing quota cooldown");
        now += 61;
        check(!accounts.usingGo(), "ChatGPT reset was ignored");
        wire.socket();
        wire.http(401, "");
        IOException denied = failure(false,false);
        check(!(denied instanceof ModelAccounts.Limit) && first.equals(store.activeEntry().id)
            && wire.sent.size() == 4 && "start".equals(wire.sent.get(3).getRequestProperty("ChatGPT-Account-ID")),
            "401 caused failover or failed to return to the first available account");
    }

    private static String completed(String text) throws Exception {
        JSONObject part = new JSONObject().put("type","output_text").put("text",text);
        JSONObject item = new JSONObject().put("type","message").put("role","assistant")
            .put("status","completed").put("content",new JSONArray().put(part));
        JSONObject response = new JSONObject().put("id","resp_test").put("status","completed")
            .put("model","gpt-6.3-astra").put("output",new JSONArray().put(item))
            .put("usage",new JSONObject().put("input_tokens",33000).put("output_tokens",20));
        return new JSONObject().put("type","response.completed").put("response",response).toString();
    }

    private void idleSummary() throws Exception {
        reset();
        wire.socket(START, completed("Sunday at ten."));
        JSONObject initial = new JSONObject().put("messages",new JSONArray()
            .put(new JSONObject().put("role","user").put("content","Which ferry?"))
            .put(new JSONObject().put("role","assistant").put("content",new String(new char[4096]).replace('\0','x'))));
        JSONObject[] last = {initial};
        try (PlatformTask task = task()) {
            task.run("begin",initial,new JSONObject().put("text","When?"),null,(state, cards) -> last[0] = state);
        }
        JSONObject ticket = last[0].getJSONObject("idle_summary");
        long due = System.currentTimeMillis() / 1000L - 1;
        String route = ticket.getString("route");
        check(route.equals(ModelAccounts.summaryRoute(store.activeEntry())), "Wrong phone account for summary");
        ticket.put("due_at",due).put("expires_at",due+300);
        JSONObject start = new JSONObject().put("action","summarize").put("summary_route",route)
            .put("config",host.workerConfig(workspace,0)).put("state",last[0]);
        JSONObject plan = host.engineAt(workspace,8,start);
        JSONObject state = plan.getJSONObject("state"), command = plan.getJSONObject("command");
        check("summary".equals(command.getString("kind")), "Summary not claimed");
        wire.socket(START, completed("The user chose the ferry for Sunday."));
        try (PlatformTask task = task()) {
            task.idleSummary = true;
            task.summaryRoute = route;
            JSONObject reply = task.summarize(state,command);
            JSONObject result = host.engineAt(workspace,8,start.put("state",state).put("action","summarized").put("reply",reply));
            check(result.getJSONObject("command").getBoolean("summarized") && result.getJSONArray("cards").length() == 0,
                "Summary escaped as a visible reply");
        }
        JSONObject before = new JSONObject(wire.creates.get(0)), after = new JSONObject(wire.creates.get(1));
        check(before.getString("instructions").equals(after.getString("instructions")) &&
            "none".equals(after.getString("tool_choice")) && after.getJSONArray("input").toString().contains("Sunday at ten."),
            "Missing context or enabled summary tools");
        check(store.select(next), "Switch fixture account");
        try (PlatformTask task = task()) {
            task.idleSummary = true;
            task.summaryRoute = route;
            try { task.summarize(state,command); throw new AssertionError("Summary followed account switch"); }
            catch (IOException expected) { check(wire.creates.size() == 2, "Unexpected summary upload"); }
        }
        wire.socket(START);
        try (CodexSocket socket = new CodexSocket()) {
            try {
                socket.start(wire.sockets(null, 2000), new Request.Builder().url("wss://example.test/").build(),
                    "test", "late summary", 2000, () -> { throw new IOException("Expired while connecting"); });
                throw new AssertionError("Late upgrade allowed an upload or fallback");
            } catch (IOException expected) {
                check("Expired while connecting".equals(expected.getMessage()) && wire.creates.size() == 2,
                    "Summary sent after a late upgrade");
            }
        }
        reset();
        wire.socket(START, quota(now+15));
        try (PlatformTask task = task()) {
            task.idleSummary = true;
            task.summaryRoute = route;
            try { task.summarize(state,command); throw new AssertionError("Retried summary"); }
            catch (ModelAccounts.Limit expected) {
                check(wire.upgrades.size()==1 && wire.sent.isEmpty() && first.equals(store.activeEntry().id),
                    "Background quota response switched accounts");
            }
        }
    }

    private void boundaries() throws Exception {
        for (String output : new String[]{TEXT, TOOL}) {
            reset();
            wire.socket(START, output, quota(now + 400));
            IOException failed = failure(false,false);
            check(failed instanceof ModelAccounts.Limit && ((ModelAccounts.Limit)failed).partial
                && wire.upgrades.size() == 1 && wire.sent.isEmpty() && first.equals(store.activeEntry().id),
                "Replayed partial model output");
        }
        reset();
        wire.socket();
        wire.http(503, "{}");
        check(!(failure(false,false) instanceof ModelAccounts.Limit) && wire.sent.size() == 1
            && first.equals(store.activeEntry().id), "Transport failure switched accounts");
        reset();
        try (PlatformTask cancelled = task()) {
            cancelled.cancel();
            try {
                accounts.run(cancelled, false, false, route -> { throw new IOException("Sent after cancellation"); });
                throw new IOException("Ignored cancellation");
            } catch (IOException expected) { check("Cancelled.".equals(expected.getMessage()), "Cancellation"); }
        }
        accounts.limited(first, now + 90);
        accounts.limited(next, now + 90);
        check(failure(true,false).getMessage().contains("compaction") && failure(false,true).getMessage().contains("Terra")
            && wire.upgrades.isEmpty() && wire.sent.isEmpty(), "Unsupported provider route");
        wire.http(429, quota(now + 80));
        check(failure(false,false) instanceof ModelAccounts.Limit && wire.sent.size() == 1, "Go quota handling");
        check(failure(false,false).getMessage().contains("usage limits") && wire.sent.size() == 1, "Quota loop");
        accounts.removeKey();
        reset();
        wire.socket(quota(now + 10));
        wire.socket(quota(now + 30));
        check(failure(false,false) instanceof ModelAccounts.Limit && wire.upgrades.size() == 2
            && wire.sent.isEmpty() && !accounts.usingGo(), "Missing key did not stop fallback");
    }

    private void goOnly() throws Exception {
        reset();
        check(!accounts.hasGo() && !accounts.usingGo() && !ModelAccounts.validKey("a b")
            && !ModelAccounts.validKey("a\nb") && !ModelAccounts.validKey(""), "Initial key checks");
        accounts.saveKey("temporary");
        accounts.saveKey(KEY);
        reset();
        check(accounts.usingGo() && !accounts.facts(new JSONObject()).toString().contains(KEY), "Go key restart");
        boolean denied = false;
        try { live(); } catch (IOException expected) { denied = true; }
        check(denied && wire.sent.isEmpty() && wire.upgrades.isEmpty(), "Go credential used for voice");
        wire.http(200, ANSWER);
        check("Calculation finished".equals(send(false,false).getString("text"))
            && wire.upgrades.isEmpty(), "Go-only reply");
        wire.http(401, KEY);
        String message = failure(false,false).getMessage();
        check(message.contains("OpenCode Go") && !message.contains(KEY)
            && accounts.facts(new JSONObject()).getBoolean("opencode_rejected"), "Go key rejection");
        accounts.saveKey(KEY);
        wire.http(200, "data: {\"error\":{\"code\":\"api_key_expired\",\"message\":\"" + KEY + "\"}}\n\n");
        message = failure(false,false).getMessage();
        check(message.contains("replace the key") && !message.contains(KEY)
            && accounts.facts(new JSONObject()).getBoolean("opencode_rejected"), "In-stream key rejection");
        accounts.saveKey(KEY);
        wire.http(400, "{\"error\":{\"message\":\"could not process " + KEY + "\"}}");
        check(!failure(false,false).getMessage().contains(KEY), "Credential echoed to error card");
        wire.http(200, program(false));
        check(failure(false,false).getMessage().contains("finish reason"), "Incomplete Go tool was accepted");
        check(!accounts.facts(new JSONObject()).getBoolean("opencode_rejected"), "Go key replacement");
    }

    // The test CA and loopback endpoint are confined to the debug APK. Keep
    // normal hostname verification and the real desktop HTTP implementation.
    private static okhttp3.OkHttpClient loopback(String pem) throws Exception {
        Certificate cert = java.security.cert.CertificateFactory.getInstance("X.509")
            .generateCertificate(new ByteArrayInputStream(pem.getBytes(StandardCharsets.US_ASCII)));
        java.security.KeyStore store = java.security.KeyStore.getInstance(java.security.KeyStore.getDefaultType());
        store.load(null);
        store.setCertificateEntry("fixture", cert);
        javax.net.ssl.TrustManagerFactory trust = javax.net.ssl.TrustManagerFactory.getInstance(
            javax.net.ssl.TrustManagerFactory.getDefaultAlgorithm());
        trust.init(store);
        javax.net.ssl.SSLContext context = javax.net.ssl.SSLContext.getInstance("TLS");
        context.init(null, trust.getTrustManagers(), null);
        return new okhttp3.OkHttpClient.Builder().proxy(java.net.Proxy.NO_PROXY)
            .sslSocketFactory(context.getSocketFactory(), (javax.net.ssl.X509TrustManager)trust.getTrustManagers()[0]).build();
    }

    private JSONObject linked(String session, int size) throws Exception {
        File root = new File(workspace, session);
        if (!root.isDirectory() && !root.mkdir()) throw new IOException("Test workspace");
        try (PlatformTask task = new PlatformTask(host, root, 0, null, client)) {
            JSONArray history = new JSONArray();
            while (size > 0) {
                int n = Math.min(30000, size);
                history.put(new JSONObject().put("role", "user").put("content",new String(new char[n]).replace('\0','x')));
                history.put(new JSONObject().put("role", "assistant").put("content","OK"));
                size -= n;
            }
            history.put(new JSONObject().put("role", "user").put("content",PROMPT));
            JSONObject base = new JSONObject().put("config", host.workerConfig(root, 0))
                .put("messages", history).put("defer_format", true);
            return client.response(host.engineAt(root, 1, base), false, base, task, null);
        }
    }

    private void linkedTest(PairingFile file, JSONObject input) throws Exception {
        String address = input.getString("address");
        check(address.matches("https://127\\.0\\.0\\.1:[0-9]{2,5}"), "Loopback address required");
        for (String invalid : new String[] {"http://127.0.0.1", "https://a@b", "https://a/redirect",
                                            "https://a#q", "https://a?name=b", "https://a:0"}) {
            try { DesktopAccounts.origin(invalid); throw new AssertionError("Invalid address accepted"); }
            catch (IOException expected) {}
        }
        okhttp3.OkHttpClient http = loopback(input.getString("cert"));
        DesktopAccounts link = new DesktopAccounts(file, http, () -> {});
        link.pair(address, input.getString("code"));
        check(link.enabled() && "online".equals(link.facts().getString("state")), "Pair");
        check(!link.facts().has("token") && !link.facts().toString().contains(input.getString("code")), "UI credential exposure");
        link = new DesktopAccounts(file, http, () -> {});
        check(link.enabled(), "Keystore restore");
        reset();
        client = new ModelClient(host, accounts, login, wire, link);
        check(!store.hasAuthentication() && !accounts.hasGo(), "Unexpected local login");
        check(AUDIO.replace("synthetic", "answer").equals(live()) && wire.sent.isEmpty(), "Desktop voice offer");
        link.requireAvailable();
        JSONArray cards = new JSONArray();
        try (PlatformTask task = task()) {
            task.run("begin", new JSONObject(), new JSONObject().put("text", PROMPT).put("attachments", new JSONArray()),
                null, (s, added) -> {
                    for (int i = 0; i < added.length(); i++) cards.put(added.get(i));
                });
        }
        check(cards.toString().contains("from desktop") && !cards.toString().contains(input.getString("code")),
            "Desktop-only native turn");
        try (PlatformTask task = new PlatformTask(host, new File(workspace,"summary"), 0, null, client)) {
            task.idleSummary = true;
            task.summaryRoute = "desktop:first";
            JSONObject ticket = new JSONObject().put("thread_id",0).put("scope",new JSONObject()).put("route",task.summaryRoute)
                .put("claimed",true).put("expires_at",System.currentTimeMillis()/1000L+300);
            JSONObject state = new JSONObject().put("turn_started",now).put("idle_summary",ticket)
                .put("messages",new JSONArray().put(new JSONObject().put("role","user").put("content",PROMPT)));
            JSONObject command = new JSONObject().put("response_index",1);
            check("summary via desktop".equals(task.summarize(state,command).getString("message")), "Linked summary");
            task.summaryRoute = "desktop:second";
            ticket.put("route",task.summaryRoute);
            try { task.summarize(state,command); throw new AssertionError("Changed desktop account accepted"); }
            catch (DesktopAccounts.Problem expected) { check(wire.upgrades.isEmpty(), "Summary replayed locally"); }
        }
        check("chunked".equals(linked("chunks", 138000).getString("text")), "Multi-part request");
        check(linked("tool", 0).toString().contains("calculated42"), "Tool delivery");
        accounts.saveKey(KEY);
        check("other login".equals(linked("rotate", 0).getString("text")), "Shared quota rotation");
        check("desktop GLM".equals(linked("go", 0).getString("text")), "GLM routing");
        check(link.usingGo(false) && wire.sent.isEmpty() && wire.upgrades.isEmpty(), "Unexpected local run");
        wire.http(200, ANSWER);
        try { linked("drop", 0); throw new AssertionError("Uncertain response replayed"); }
        catch (DesktopAccounts.Problem expected) { check(wire.sent.isEmpty(), "Replayed after upload"); }

        // A reachable but untrusted endpoint must not silently switch billing.
        okhttp3.OkHttpClient untrusted = http.newBuilder().addInterceptor(chain -> {
            throw new javax.net.ssl.SSLPeerUnverifiedException("Test certificate");
        }).build();
        DesktopAccounts refused = new DesktopAccounts(file, untrusted, () -> {});
        client = new ModelClient(host, accounts, login, wire, refused);
        try { send(false,false); throw new AssertionError("Certificate failure replayed"); }
        catch (DesktopAccounts.Problem expected) {
            check("error".equals(refused.facts().getString("state")) && wire.sent.isEmpty(), "TLS fallback");
        }
        // Exercise unreachable preflight, then restore the same grant.
        okhttp3.OkHttpClient disconnected = http.newBuilder().addInterceptor(chain -> {
            throw new java.net.ConnectException("Test desktop offline");
        }).build();
        DesktopAccounts offline = new DesktopAccounts(file, disconnected, () -> {});
        client = new ModelClient(host, accounts, login, wire, offline);
        check("Calculation finished".equals(send(false,false).getString("text"))
            && "offline".equals(offline.facts().getString("state")), "Offline local fallback");
        check(offline.enabled() && wire.sent.size() == 1, "Local request count");
        link.enable(false);
        check(!new DesktopAccounts(file, http, () -> {}).enabled(), "Use phone setting not persisted");
        wire.http(200, ANSWER);
        client = new ModelClient(host, accounts, login, wire, link);
        check("Calculation finished".equals(send(false,false).getString("text")), "Manual local");
        link.enable(true);
        check("online".equals(link.facts().getString("state")), "Reconnection");
        DesktopAccounts old = new DesktopAccounts(file, http, () -> {});
        check(link.forget() && !file.exists() && accounts.hasGo(), "Disconnect changed phone logins");
        client = new ModelClient(host, accounts, login, wire, old);
        try { send(false,false); throw new AssertionError("Revoked grant accepted"); }
        catch (DesktopAccounts.Problem expected) {
            check("revoked".equals(old.facts().getString("state")) && wire.sent.size()==2, "Revoked grant replayed");
        }
        http.connectionPool().evictAll();
    }

    public static JSONObject desktop(MainActivity host, File workspace, JSONObject input) throws Exception {
        File dir = new File(host.getCacheDir(), "collie-link-check-" + UUID.randomUUID());
        ModelClientChecks test = new ModelClientChecks(host, workspace, dir);
        PairingFile file = new PairingFile(host, "collie.test.link." + dir.getName(), "link-" + dir.getName());
        try {
            test.linkedTest(file, input);
            return new JSONObject().put("ok", true).put("local_requests", 2);
        } catch (Exception failure) {
            StackTraceElement frame = failure.getStackTrace()[0];
            String detail = failure.getClass().getSimpleName() + " at " + frame.getMethodName() + ":" + frame.getLineNumber();
            for (StackTraceElement caller : failure.getStackTrace()) {
                if (caller.getClassName().equals(ModelClientChecks.class.getName()))
                    detail += " " + caller.getMethodName() + ":" + caller.getLineNumber();
            }
            if (failure instanceof DesktopAccounts.Problem || frame.getClassName().equals(ModelClientChecks.class.getName()))
                detail += " " + failure.getMessage();
            return new JSONObject().put("ok", false).put("failure", detail);
        } finally {
            file.forget();
            test.key.forget();
            delete(dir);
        }
    }

    public static JSONObject run(MainActivity host, File workspace) throws Exception {
        File dir = new File(host.getCacheDir(), "collie-model-check-" + UUID.randomUUID());
        ModelClientChecks test = new ModelClientChecks(host, workspace, dir);
        try {
            test.goOnly();
            test.rotate();
            test.voiceLogin();
            test.idleSummary();
            test.boundaries();
            check(!test.key.exists(), "Removed key still on disk");
            return new JSONObject().put("ok", true).put("vm_runs",1).put("idle_summary",true)
                .put("rotation","Codex WebSocket, Codex HTTPS, GLM-5.4, Codex after reset");
        } finally {
            test.key.forget();
            delete(dir);
        }
    }

    private static void delete(File dir) {
        File[] children = dir.listFiles();
        if (children != null) for (File child : children) delete(child);
        dir.delete();
    }
}
