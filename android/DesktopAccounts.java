package org.flexscript.collie;

import java.io.*;
import java.net.*;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.concurrent.TimeUnit;
import javax.net.ssl.SSLException;
import okhttp3.*;
import org.json.*;

/** A revocable model-only grant. Never import the desktop's provider tokens,
 * run desktop commands, or expose the grant to the UI model or Flexscript VM. */
final class DesktopAccounts {
    private static final int CHUNK = 60 * 1024, LIMIT = 8 * 1024 * 1024;
    private static final MediaType JSON = MediaType.parse("application/json");
    private static final MediaType PART = MediaType.parse("application/octet-stream");
    private static final byte[] EMPTY = "{}".getBytes(StandardCharsets.UTF_8);
    private final PairingFile storage;
    private final OkHttpClient client, probes;
    private final Runnable changed;
    private volatile Link link;
    private volatile String state = "saved", provider = "", label = "";
    private volatile int count;

    private static final class Link {
        final String address, token;
        final boolean enabled;
        Link(String address, String token, boolean enabled) throws IOException {
            this.address = origin(address);
            if (!token.matches("[a-f0-9]{64}")) throw new IOException("Invalid desktop link.");
            this.token = token;
            this.enabled = enabled;
        }
    }

    DesktopAccounts(PairingFile storage, OkHttpClient network, Runnable changed) {
        this.storage = storage;
        this.changed = changed;
        // The system network can reach private VPN addresses. Never follow a
        // redirect with a pairing code, grant, prompt or attachment.
        client = network.newBuilder().followRedirects(false).followSslRedirects(false)
            .retryOnConnectionFailure(false).connectTimeout(4, TimeUnit.SECONDS)
            .readTimeout(17, TimeUnit.SECONDS).writeTimeout(8, TimeUnit.SECONDS)
            .callTimeout(22, TimeUnit.SECONDS).build();
        // A proxy can retire the connection while the caller is speaking.
        // Status carries only a size and cannot start a model request. Never
        // replay the offer, a prompt, or any of the single-use upload parts.
        probes = client.newBuilder().retryOnConnectionFailure(true).build();
        byte[] raw = null;
        try {
            raw = storage.load(2048);
            if (raw != null) {
                JSONObject saved = new JSONObject(new String(raw, StandardCharsets.UTF_8));
                link = new Link(saved.getString("address"), saved.getString("token"), saved.getBoolean("enabled"));
            }
        } catch (Exception ignored) {
            state = "broken";
        } finally { if (raw != null) Arrays.fill(raw, (byte)0); }
    }

    static String origin(String input) throws IOException {
        String address = input.trim();
        if (address.endsWith("/")) address = address.substring(0, address.length() - 1);
        HttpUrl url = HttpUrl.parse(address);
        if (!address.matches("https://[a-zA-Z0-9.-]{1,253}(:[0-9]{1,5})?") || url == null
                || !url.isHttps() || url.host().endsWith(".") || url.host().contains(".."))
            throw new IOException("Use the HTTPS address shown on your desktop.");
        return "https://" + url.host() + (url.port() == 443 ? "" : ":" + url.port());
    }

    boolean enabled() { Link current = link; return current != null && current.enabled; }
    boolean usingGo(boolean localGo) {
        return enabled() && !"offline".equals(state) ? ModelAccounts.GO.equals(provider) : localGo;
    }
    String address() { Link current = link; return current == null ? "" : current.address; }
    JSONObject facts() throws JSONException {
        return new JSONObject().put("linked", link != null).put("enabled", enabled())
            .put("address", address()).put("state", state).put("provider", provider)
            .put("label", label).put("account_count", count);
    }
    private void update(String next, String route, String name, int accounts) {
        if (state.equals(next) && provider.equals(route) && label.equals(name) && count == accounts) return;
        provider = route; label = name; count = accounts; state = next;
        changed.run();
    }
    private void state(String value) { update(value, "", "", 0); }
    private void save(Link next) throws Exception {
        byte[] raw = new JSONObject().put("address", next.address).put("token", next.token)
            .put("enabled", next.enabled).toString().getBytes(StandardCharsets.UTF_8);
        try { storage.save(raw); link = next; }
        finally { Arrays.fill(raw, (byte)0); }
    }

    private Call call(String address, String token, String action, String ticket, byte[] bytes, int at, int length) {
        boolean part = "part".equals(action);
        Request.Builder request = new Request.Builder().url(address + "/api/models/" + action)
            .header("X-Collie-Phone", "1").header("Accept-Encoding", "identity")
            .post(RequestBody.create(part ? PART : JSON, bytes, at, length));
        if (token != null) request.header("Authorization", "Bearer " + token);
        if (ticket != null) request.header("X-Collie-Ticket", ticket);
        if (part) request.header("X-Collie-Offset", Integer.toString(at));
        Call call = ("status".equals(action) ? probes : client).newCall(request.build());
        if (!part && !"next".equals(action)) call.timeout().timeout(7, TimeUnit.SECONDS);
        return call;
    }

    private static JSONObject read(Response response) throws Exception {
        if (response.body() == null) throw new IOException();
        byte[] raw = PairingFile.read(response.body().byteStream(), 8192);
        try { return new JSONObject(new String(raw, StandardCharsets.UTF_8)); }
        finally { Arrays.fill(raw, (byte)0); }
    }
    static final class Problem extends IOException {
        final String voiceHint;
        Problem(String text) { this(text, "Check desktop link"); }
        Problem(String text, String voiceHint) { super(text); this.voiceHint = voiceHint; }
    }
    private Problem rejection(int code) {
        if (code == 401) {
            state("revoked");
            return new Problem("Desktop access was revoked. Open Accounts to link again or use phone accounts.", "Link desktop again");
        }
        if (code == 429) return new Problem("The desktop is busy. Try again shortly.");
        state("error");
        return new Problem("Desktop request failed. Check the link in Accounts.");
    }

    // Only display local messages. A provider diagnostic can include request
    // details and must never be treated as an Android login rejection.
    private Problem modelError(String reason, boolean live) {
        if (live) {
            // A voice limit does not exhaust the desktop's text quota.
            switch (reason) {
                case "quota": return new Problem("Desktop voice quota exhausted.", "Voice limit reached");
                case "login":
                case "unavailable": return new Problem("Check desktop ChatGPT login.", "Sign in on desktop");
                case "unsupported": return new Problem("Unsupported desktop request.", "Update desktop");
                default: return new Problem("Desktop voice setup failed.", "Couldn’t connect");
            }
        }
        switch (reason) {
            case "login":
                state("login");
                return new Problem("The desktop provider rejected its login. Check the account on your computer.");
            case "quota":
                state("empty");
                return new Problem("Desktop accounts reached their usage limits. Try later or choose Use phone accounts.");
            case "unsupported": return new Problem("Unsupported desktop request. Update Collie on both devices.");
            case "unavailable": return new Problem("This request needs an available ChatGPT account on your desktop.");
            case "timeout": return new Problem("Desktop model request timed out. No retry was sent.");
            default: return new Problem("Desktop model request failed. Check the connection and account on your computer.");
        }
    }

    void pair(String address, String code) throws Exception {
        address = origin(address);
        if (!code.matches("[0-9]{10}")) throw new Problem("Enter the 10-digit code from Link Android.");
        byte[] body = new JSONObject().put("code", code).toString().getBytes(StandardCharsets.UTF_8);
        Link next;
        try (Response response = call(address, null, "pair", null, body, 0, body.length).execute()) {
            if (response.code() == 401) throw new Problem("Code invalid or expired. Use Link Android on your computer.");
            if (response.code() == 429) throw new Problem("Wait a moment before trying again.");
            if (response.code() != 200) throw new Problem("Use the address shown in Link Android on an updated desktop.");
            next = new Link(address, read(response).getString("token"), true);
        } finally { Arrays.fill(body, (byte)0); }
        try { save(next); }
        catch (Exception failed) { logout(next); throw new Problem("Couldn’t save the link securely on this phone."); }
        state("saved");
        check();
    }
    void enable(boolean on) throws Exception {
        Link current = link;
        if (current == null) throw new Problem("Link your desktop first.");
        save(new Link(current.address, current.token, on));
        state("saved");
        if (on) check();
    }
    private boolean logout(Link current) {
        try (Response res = call(current.address, current.token, "logout", null, EMPTY, 0, EMPTY.length).execute()) {
            return res.code() == 200 || res.code() == 401;
        } catch (IOException ignored) { return false; }
    }
    boolean forget() throws Exception {
        Link current = link;
        boolean revoked = current != null && logout(current);
        storage.forget();
        link = null;
        state("saved");
        return revoked;
    }
    void requireAvailable() throws Exception {
        Link current = link;
        if (current != null && current.enabled && status(current, 0, null) == null)
            throw new Problem("Desktop offline. Add an account on this phone or reconnect to your computer.");
    }
    void check() throws Exception {
        if (enabled()) {
            state("checking");
            status(link, 0, null);
        }
    }

    private static void watch(PlatformTask job, Call call) throws Exception {
        if (job != null) { job.desktopCall = call; job.check(); }
    }
    // Only the side-effect-free status request may select local fallback.
    // A bad certificate, a revoked grant or a malformed response fails closed.
    private String status(Link current, int size, PlatformTask job) throws Exception {
        byte[] body = new JSONObject().put("size", size).toString().getBytes(StandardCharsets.UTF_8);
        Call probe = call(current.address, current.token, "status", null, body, 0, body.length);
        try {
            watch(job, probe);
            try (Response res = probe.execute()) {
                if (res.code() == 502 || res.code() == 503 || res.code() == 504) { state("offline"); return null; }
                if (res.code() != 200) throw rejection(res.code());
                JSONObject data = read(res);
                if (!data.getBoolean("available")) {
                    state("empty");
                    throw new Problem("No desktop accounts are available. Check the desktop or choose Use phone accounts.");
                }
                String route = data.getString("provider"), ticket = data.optString("ticket");
                if (!("codex".equals(route) || ModelAccounts.GO.equals(route))
                        || (size != 0 && !ticket.matches("[a-f0-9]{32}"))) throw new IOException();
                if (job != null && job.idleSummary && (!"codex".equals(route)
                        || !job.summaryRoute.equals(data.optString("summary_route")))) {
                    cancel(current, ticket);
                    throw new Problem("The original desktop account is unavailable.");
                }
                update("online", route, data.optString("label"), data.optInt("account_count"));
                return ticket;
            }
        } catch (Problem e) { throw e; }
        catch (SSLException e) {
            state("error");
            throw new Problem("Couldn’t verify the desktop HTTPS connection. Check its address and certificate.");
        } catch (UnknownHostException | SocketException | InterruptedIOException | EOFException e) {
            if (job != null) job.check();
            state("offline");
            return null;
        } catch (Exception e) {
            if (job != null) job.check();
            state("error");
            throw new Problem("Couldn’t verify the desktop response. Check the link in Accounts.");
        } finally { if (job != null) job.desktopCall = null; }
    }

    private void cancel(Link current, String ticket) {
        call(current.address, current.token, "cancel", ticket, EMPTY, 0, EMPTY.length).enqueue(new Callback() {
            public void onFailure(Call call, IOException ignored) {}
            public void onResponse(Call call, Response response) { response.close(); }
        });
    }

    JSONObject response(JSONObject body, boolean compact, JSONObject base, PlatformTask job,
                        Object preview) throws Exception {
        return exchange(body, compact, base, job, preview, false);
    }

    JSONObject live(JSONObject offer, PlatformTask job) throws Exception {
        return exchange(offer, false, null, job, null, true);
    }

    private JSONObject exchange(JSONObject body, boolean compact, JSONObject base, PlatformTask job,
                                Object preview, boolean live) throws Exception {
        Link current = link;
        if (current == null || !current.enabled) return null;
        job.check();
        JSONObject envelope = new JSONObject().put("session", job.root.getName()).put("body", body);
        if (job.idleSummary) envelope.put("summary_route", job.summaryRoute);
        byte[] data = envelope.toString().getBytes(StandardCharsets.UTF_8);
        if (data.length > LIMIT - 1024) throw new Problem("Desktop model request is too large. Compact context first.");
        String ticket = status(current, data.length, job);
        if (ticket == null) return null;
        job.socket.close();
        boolean complete = false;
        try {
            JSONObject stream = null;
            int at = 0, received = 0;
            long deadline = android.os.SystemClock.elapsedRealtime() + (live ? 25000 : 300000);
            while (android.os.SystemClock.elapsedRealtime() < deadline) {
                boolean uploading = at < data.length;
                if (uploading && job.guardedUpload()) job.checkUpload();
                int length = uploading ? Math.min(CHUNK, data.length - at) : EMPTY.length;
                Call poll = call(current.address, current.token, uploading ? "part" : "next",
                    ticket, uploading ? data : EMPTY, uploading ? at : 0, length);
                watch(job, poll);
                try (Response res = poll.execute()) {
                    job.check();
                    if (uploading) at += length;
                    if (res.code() == 204) continue;
                    if (res.code() != 200) throw rejection(res.code());
                    if (at < data.length || res.body() == null) throw new IOException();
                    okio.BufferedSource source = res.body().source();
                    if (source.exhausted()) throw new IOException();
                    while (!source.exhausted()) {
                        job.check();
                        long end = source.indexOf((byte)'\n', 0, LIMIT - received);
                        if (end < 1) throw new IOException();
                        received += (int)end + 1;
                        JSONObject item = new JSONObject(source.readUtf8(end + 1));
                        if (item.has("error")) throw modelError(item.optString("reason"), live);
                        String route = item.getString("provider");
                        if (live) {
                            if (!"codex".equals(route) || !source.exhausted() || link != current ||
                                    !(item.opt("sdp") instanceof String) || item.getString("sdp").length() > 24576)
                                throw new IOException();
                            complete = true;
                            return item;
                        }
                        boolean websocket = item.getBoolean("websocket");
                        if (stream == null) {
                            if (!"codex".equals(route) && !ModelAccounts.GO.equals(route)) throw new IOException();
                            if (ModelAccounts.GO.equals(route) && (compact || base.optBoolean("delegated"))) throw new IOException();
                            String pinned = item.optString("summary_route");
                            if (job.idleSummary && (!"codex".equals(route) || !pinned.equals(job.summaryRoute)))
                                throw new IOException();
                            job.summaryRoute = "codex".equals(route) && pinned.matches("desktop:[a-zA-Z0-9_.-]{1,80}") ? pinned : "";
                            update("online", route, item.optString("label"), count);
                            stream = new JSONObject().put("provider", route).put("websocket", websocket);
                        }
                        if (!route.equals(stream.optString("provider")) || websocket != stream.optBoolean("websocket"))
                            throw new IOException();
                        JSONObject packet = job.host.streamPacket(job.root, base, compact, stream, item.getString("event"),
                            job.id, preview, base.optBoolean("feedback"));
                        stream = packet.getJSONObject("stream");
                        if (packet.optBoolean("complete")) {
                            complete = true;
                            return packet.getJSONObject("reply");
                        }
                    }
                }
            }
            throw new Problem("Desktop model request timed out. No retry was sent.");
        } catch (Problem e) { throw e; }
        catch (Exception e) {
            job.check();
            state("error");
            throw new Problem("Desktop response interrupted. No retry was sent. Check the connection before trying again.");
        } finally {
            job.desktopCall = null;
            if (!complete) cancel(current, ticket);
        }
    }
}
