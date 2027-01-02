package org.flexscript.collie;

import android.net.Network;
import java.io.*;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.util.UUID;
import javax.net.ssl.HttpsURLConnection;
import org.json.*;

/** Native Android connections only. The shared engine creates both providers'
 * headers, translates requests and decides which failures are quota errors. */
final class ModelClient {
    private static final int LIMIT = 8 * 1024 * 1024;
    private final MainActivity host;
    private final ModelAccounts accounts;
    private final OpenAiLogin login;
    private final Wire wire;
    private final DesktopAccounts desktop;

    ModelClient(MainActivity host, ModelAccounts accounts, OpenAiLogin login, Wire wire) {
        this(host, accounts, login, wire, null);
    }

    ModelClient(MainActivity host, ModelAccounts accounts, OpenAiLogin login, Wire wire, DesktopAccounts desktop) {
        this.desktop = desktop;
        this.host = host;
        this.accounts = accounts;
        this.login = login;
        this.wire = wire;
    }

    static class Wire {
        HttpsURLConnection connect(URL url, Network network) throws Exception {
            return (HttpsURLConnection) (network == null ? HardwareVpn.modelConnection(url) : network.openConnection(url));
        }

        okhttp3.WebSocket.Factory sockets(Network network, int connectMs) {
            return (request, listener) -> {
                okhttp3.OkHttpClient.Builder client = CodexSocket.client(connectMs);
                if (network != null) {
                    client.socketFactory(network.getSocketFactory())
                        .dns(name -> java.util.Arrays.asList(network.getAllByName(name)))
                        .proxy(java.net.Proxy.NO_PROXY);
                }
                return client.build().newWebSocket(request, listener);
            };
        }
    }

    JSONObject response(JSONObject original, boolean compact, JSONObject base,
                        PlatformTask job, Object preview) throws Exception {
        boolean linked = desktop != null && desktop.enabled();
        if (job.idleSummary && linked != job.summaryRoute.startsWith("desktop:"))
            throw new IOException("The original account connection changed.");
        if (linked) {
            JSONObject reply = desktop.response(original, compact, base, job, preview);
            if (reply != null) return reply;
            if (job.idleSummary) throw new IOException("The original desktop is offline.");
            // Only an unreachable preflight can reach this branch. Never retry
            // an upload, provider error or interrupted desktop response locally.
            job.check();
        }
        ModelAccounts.Send send = route -> {
            boolean go = route.go();
            if (!job.idleSummary) job.summaryRoute = ModelAccounts.summaryRoute(route.entry);
            if (route.switched) {
                if (!go) login.clearResult();
                host.providerChanged(go ? "ChatGPT limit reached. Using OpenCode Go · GLM-5.4."
                    : "Switched to an available ChatGPT account.");
            }
            if (go) job.socket.close();
            JSONObject config = base.getJSONObject("config");
            JSONObject body = go ? host.engineAt(job.root, 8, new JSONObject().put("config", config)
                .put("action", "format_request").put("body", original)) : original;
            JSONObject auth = go ? accounts.goAuth() : login.refreshIfNeeded(route.entry);
            for (int attempt = 0; ; attempt++) {
                job.check();
                if (ModelAccounts.GO.equals(auth.optString("auth_mode")) != go)
                    throw new IOException("The login does not match the selected provider.");
                JSONObject transport = host.engineAt(job.root, 8, new JSONObject()
                    .put("config", config).put("action", "authenticate").put("auth", auth)
                    .put("session_id", job.root.getName()).put("request_id", UUID.randomUUID().toString()));
                try {
                    return exchange(body, transport, base, job, preview, compact, go);
                } catch (Rejected denied) {
                    if (go) {
                        accounts.rejectKey();
                        host.providerChanged(null);
                        throw new IOException("OpenCode Go rejected this key. Check your subscription or replace the key in Accounts.");
                    }
                    // Renew a phone-owned credential once. A rejected login
                    // never authorizes switching providers or replaying a turn.
                    if (!job.idleSummary && denied.status == 401 && attempt == 0) {
                        JSONObject fresh = login.forceRefresh(route.entry);
                        if (fresh != null) { auth = fresh; continue; }
                    }
                    throw error(job.root, base, "codex", denied.status, "");
                } catch (IOException failure) {
                    // A provider or proxy can echo a credential in an error.
                    // Never let that value enter a saved error card.
                    if (go && failure.getMessage() != null && failure.getMessage().contains(auth.getString("key"))) {
                        if (failure instanceof ModelAccounts.Limit) {
                            ModelAccounts.Limit originalLimit = (ModelAccounts.Limit) failure;
                            ModelAccounts.Limit clean = new ModelAccounts.Limit("OpenCode Go usage limit reached.", originalLimit.reset);
                            clean.partial = originalLimit.partial;
                            throw clean;
                        }
                        throw new IOException("OpenCode Go request failed. Check your subscription and key in Accounts.");
                    }
                    throw failure;
                }
            }
        };
        if (job.idleSummary) return send.request(accounts.summaryAccount(job.summaryRoute));
        return accounts.run(job, compact, base.optBoolean("delegated"), send);
    }

    static final class Rejected extends IOException {
        final int status;
        Rejected(int status) { this.status = status; }
    }

    // Only the offer uses the model connection. DTLS audio and the ordered
    // event channel terminate on this phone, including with a desktop login.
    String live(JSONObject offer, PlatformTask job) throws Exception {
        if (desktop != null && desktop.enabled()) {
            JSONObject reply = desktop.live(offer, job);
            if (reply != null) return reply.getString("sdp");
            job.check(); // Only an unreachable, read-only preflight falls back.
        }
        JSONObject answer = accounts.run(job, false, true, route -> {
            if (route.go()) throw new IOException();
            if (route.switched) { login.clearResult(); host.providerChanged(null); }
            JSONObject auth = login.refreshIfNeeded(route.entry);
            for (int attempt = 0; ; ++attempt) {
                job.check();
                JSONObject transport = host.engineAt(job.root, 8, new JSONObject().put("action", "live_transport")
                    .put("config", new JSONObject()).put("offer", offer).put("auth", auth));
                URL url = new URL(transport.getString("url"));
                if (!"https".equals(url.getProtocol()) || !"chatgpt.com".equals(url.getHost())) throw new IOException();
                HardwareNetwork.ModelRoute path = host.modelRoute();
                HttpsURLConnection c = wire.connect(url, path == null ? HardwareVpn.modelNetwork() : path.network());
                job.connection = c;
                try {
                    int status = upload(c, transport, transport.getJSONObject("body").toString()
                        .getBytes(StandardCharsets.UTF_8), 8000, 15000, job);
                    job.check();
                    if (status == 200 || status == 201)
                        return new JSONObject().put("sdp", MainActivity.read(c.getInputStream(), 24576));
                    // A usage limit on voice doesn't exhaust the chat quota.
                    if (status != 401 || attempt != 0) throw new Rejected(status);
                } finally {
                    job.connection = null;
                    c.disconnect();
                }
                auth = login.forceRefresh(route.entry);
                if (auth == null) throw new Rejected(401);
            }
        });
        return answer.getString("sdp");
    }

    private IOException error(File root, JSONObject base, String provider, int status, String body) throws Exception {
        JSONObject problem = host.engineAt(root, 8, new JSONObject().put("config", base.getJSONObject("config"))
            .put("action", "transport_error").put("provider", provider).put("status", status).put("body", body));
        if (problem.optBoolean("key_rejected")) return new Rejected(403);
        String message = problem.getString("message");
        if (problem.optBoolean("usage_limit")) return new ModelAccounts.Limit(message, problem.optLong("resets_at"));
        return new IOException(message);
    }

    private static String errorBody(HttpsURLConnection c) {
        try {
            InputStream in = c.getErrorStream();
            if (in == null) return "";
            byte[] raw = PairingFile.read(in, 65536);
            return new String(raw, StandardCharsets.UTF_8);
        } catch (IOException ignored) { return ""; }
    }

    private JSONObject exchange(JSONObject body, JSONObject transport, JSONObject base,
                                PlatformTask job, Object preview, boolean compact, boolean go) throws Exception {
        HardwareNetwork.ModelRoute route = host.modelRoute();
        Network network = route == null ? HardwareVpn.modelNetwork() : route.network();
        int connectMs = transport.getInt("connect_timeout_ms");
        int readMs = transport.getInt("read_timeout_ms");
        String provider = go ? ModelAccounts.GO : "codex";
        if (!go) {
            // The default network may change while a tool runs.
            Object routeKey = java.util.Arrays.asList(route, network,
                network == null && route != null ? route.manager.getActiveNetwork() : null);
            okhttp3.Request.Builder upgrade = new okhttp3.Request.Builder().url(transport.getString("websocket_url"));
            JSONObject fields = transport.getJSONObject("websocket_headers");
            for (java.util.Iterator<String> keys = fields.keys(); keys.hasNext();) {
                String name = keys.next();
                upgrade.header(name, fields.getString(name));
            }
            String payload;
            try { payload = body.put("type","response.create").toString(); }
            finally { body.remove("type"); }
            if (payload.getBytes(StandardCharsets.UTF_8).length > LIMIT)
                throw new IOException("Model request exceeds 8 MiB. Compact context first.");
            job.check();
            try {
                if (job.socket.start(wire.sockets(network, connectMs), upgrade.build(), routeKey, payload,
                        connectMs, job.guardedUpload() ? job::checkUpload : null)) {
                    JSONObject stream = new JSONObject().put("websocket", true);
                    for (;;) {
                        String json = job.socket.next(readMs);
                        job.check();
                        JSONObject processed = host.streamPacket(job.root, base, compact, stream, json,
                            job.id, preview, base.optBoolean("feedback"));
                        stream = processed.getJSONObject("stream");
                        if (processed.optBoolean("complete")) {
                            JSONObject reply = processed.getJSONObject("reply");
                            job.socket.complete();
                            return reply;
                        }
                    }
                }
            } catch (CodexSocket.Rejected rejected) {
                job.socket.close();
                if (rejected.status == 401) throw new Rejected(401);
                throw error(job.root, base, provider, rejected.status, "");
            } catch (Exception failure) {
                job.socket.close();
                throw failure;
            }
        }
        // Go is HTTPS only. For Codex this path requires an unsuccessful
        // upgrade before response.create, never an ambiguous network failure.
        byte[] data = body.toString().getBytes(StandardCharsets.UTF_8);
        if (data.length > LIMIT) throw new IOException("Model request exceeds 8 MiB. Compact context first.");
        URL url = new URL(transport.getString("url"));
        if (!"https".equals(url.getProtocol()) || !(go ? "opencode.ai" : "chatgpt.com").equals(url.getHost()))
            throw new IOException("Unexpected model endpoint.");
        HttpsURLConnection c = wire.connect(url, network);
        job.connection = c;
        try {
            int status = upload(c, transport, data, connectMs, readMs, job);
            if (status == 401 || (go && status == 403)) throw new Rejected(status);
            if (status != 200) throw error(job.root, base, provider, status, errorBody(c));
            String type = c.getContentType();
            if (type != null && !type.toLowerCase(java.util.Locale.ROOT).startsWith("text/event-stream"))
                throw new IOException("Unexpected model response type.");
            return readEvents(c, provider, job, base, compact, preview);
        } finally {
            job.connection = null;
            c.disconnect();
        }
    }

    private static int upload(HttpsURLConnection c, JSONObject transport, byte[] data, int connectMs,
                              int readMs, PlatformTask job) throws Exception {
        c.setInstanceFollowRedirects(false);
        c.setConnectTimeout(connectMs);
        c.setReadTimeout(readMs);
        c.setRequestMethod(transport.getString("method"));
        c.setDoOutput(true);
        JSONObject headers = transport.getJSONObject("headers");
        for (java.util.Iterator<String> keys = headers.keys(); keys.hasNext();) {
            String name = keys.next();
            c.setRequestProperty(name, headers.getString(name));
        }
        c.setFixedLengthStreamingMode(data.length);
        job.checkUpload();
        try (OutputStream out = c.getOutputStream()) {
            job.checkUpload();
            out.write(data);
        }
        return c.getResponseCode();
    }

    private JSONObject readEvents(HttpsURLConnection c, String provider, PlatformTask job,
                                  JSONObject base, boolean compact, Object preview) throws Exception {
        try (InputStream in = new BufferedInputStream(c.getInputStream())) {
            ByteArrayOutputStream line = new ByteArrayOutputStream();
            StringBuilder event = new StringBuilder();
            JSONObject stream = new JSONObject().put("provider", provider);
            int total = 0;
            for (;;) {
                job.check();
                int b = in.read();
                if (b < 0)
                    throw new IOException("Model stream ended without a completed response.");
                if (++total > LIMIT)
                    throw new IOException("Model stream exceeds 8 MiB.");
                if (b == 0)
                    throw new IOException("Invalid SSE stream.");
                if (b != 10) {
                    line.write(b);
                    if (line.size() > 2097152)
                        throw new IOException("SSE line exceeds limit.");
                    continue;
                }
                String s = new String(line.toByteArray(), StandardCharsets.UTF_8);
                line.reset();
                if (s.endsWith("\r"))
                    s = s.substring(0, s.length() - 1);
                if (s.startsWith("data:")) {
                    if (event.length() > 0)
                        event.append('\n');
                    event.append(s.substring(s.startsWith("data: ") ? 6 : 5));
                } else if (s.isEmpty() && event.length() > 0) {
                    String json = event.toString();
                    event.setLength(0);
                    JSONObject processed = host.streamPacket(job.root, base, compact, stream, json, job.id, preview, base.optBoolean("feedback"));
                    stream = processed.getJSONObject("stream");
                    if (processed.optBoolean("complete")) {
                        return processed.getJSONObject("reply");
                    }
                }
            }
        }
    }
}
