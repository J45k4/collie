package org.flexscript.collie;

import java.io.BufferedReader;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.URL;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Base64;
import java.util.HashMap;
import java.util.List;
import java.util.Map;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import okhttp3.OkHttpClient;
import org.json.JSONArray;
import org.json.JSONObject;

/** Debug-only loopback checks for OpenAiLogin and AccountStore. Runnable via app_process. */
public final class OpenAiLoginChecks {
    private static final String CLIENT_ID = "app_EMoamEEZ73f0CkXaXp7hrann";

    private static void require(boolean value, String message) {
        if (!value) throw new AssertionError(message);
    }

    private static String jwt(String sub, String userId, String email, String name,
                              String accountId, String plan, long exp) throws Exception {
        JSONObject header = new JSONObject().put("alg", "none");
        JSONObject auth = new JSONObject()
            .put("chatgpt_account_id", accountId)
            .put("chatgpt_plan_type", plan)
            .put("chatgpt_user_id", userId);
        JSONObject profile = new JSONObject().put("name", name).put("email", email);
        JSONObject payload = new JSONObject()
            .put("sub", sub)
            .put("email", email)
            .put("name", name)
            .put("exp", exp)
            .put("https://api.openai.com/auth", auth)
            .put("https://api.openai.com/profile", profile);
        Base64.Encoder enc = Base64.getUrlEncoder().withoutPadding();
        return enc.encodeToString(header.toString().getBytes(StandardCharsets.UTF_8))
            + "." + enc.encodeToString(payload.toString().getBytes(StandardCharsets.UTF_8))
            + ".sig";
    }

    private static Map<String, String> parseParams(String raw) {
        Map<String, String> out = new HashMap<>();
        if (raw == null || raw.isEmpty()) return out;
        for (String pair : raw.split("&")) {
            int eq = pair.indexOf('=');
            if (eq < 0) continue;
            try {
                out.put(URLDecoder.decode(pair.substring(0, eq), "UTF-8"),
                        URLDecoder.decode(pair.substring(eq + 1), "UTF-8"));
            } catch (Exception ignored) {}
        }
        return out;
    }

    private static final class MockServer implements AutoCloseable {
        final ServerSocket server;
        final String origin;
        final Thread thread;
        volatile boolean closed;
        volatile JSONObject nextTokenResponse;
        volatile int tokenStatus = 200;
        volatile int tokenDelayMs;
        final AtomicInteger devicePolls = new AtomicInteger();
        final AtomicInteger refreshHits = new AtomicInteger();
        final CountDownLatch firstToken = new CountDownLatch(1);
        final CountDownLatch firstDevicePoll = new CountDownLatch(1);
        final List<String> tokenBodies = new ArrayList<>();
        final List<String> tokenTypes = new ArrayList<>();

        MockServer() throws IOException {
            server = new ServerSocket();
            server.bind(new InetSocketAddress(InetAddress.getByName("127.0.0.1"), 0));
            origin = "http://127.0.0.1:" + server.getLocalPort();
            thread = new Thread(this::serve, "mock-oauth");
            thread.setDaemon(true);
            thread.start();
        }

        private void serve() {
            while (!closed) {
                try (Socket client = server.accept()) {
                    handle(client);
                } catch (IOException ignored) {}
            }
        }

        private void handle(Socket client) throws IOException {
            client.setSoTimeout(5000);
            InputStream in = client.getInputStream();
            ByteArrayOutputStream headerBytes = new ByteArrayOutputStream();
            int prev3 = 0, prev2 = 0, prev1 = 0, b;
            while ((b = in.read()) != -1) {
                headerBytes.write(b);
                if (prev3 == '\r' && prev2 == '\n' && prev1 == '\r' && b == '\n') break;
                prev3 = prev2; prev2 = prev1; prev1 = b;
            }
            String headerText = new String(headerBytes.toByteArray(), StandardCharsets.US_ASCII);
            String[] lines = headerText.split("\r\n");
            if (lines.length == 0) return;
            String[] req = lines[0].split(" ");
            if (req.length < 2) return;
            String path = req[1];
            int contentLen = 0;
            String contentType = "";
            for (int i = 1; i < lines.length; i++) {
                String line = lines[i];
                int colon = line.indexOf(':');
                if (colon < 0) continue;
                String name = line.substring(0, colon).trim().toLowerCase(java.util.Locale.ROOT);
                String val = line.substring(colon + 1).trim();
                if (name.equals("content-length")) contentLen = Integer.parseInt(val);
                else if (name.equals("content-type")) contentType = val;
            }
            byte[] bodyBuf = new byte[contentLen];
            int read = 0;
            while (read < contentLen) {
                int n = in.read(bodyBuf, read, contentLen - read);
                if (n < 0) break;
                read += n;
            }
            String body = new String(bodyBuf, StandardCharsets.UTF_8);

            if (path.equals("/api/accounts/deviceauth/usercode")) {
                require(body.contains(CLIENT_ID), "Missing client_id in device usercode request");
                sendJson(client, 200, "{\"device_auth_id\":\"da-1\",\"user_code\":\"ABCD-EFGH\",\"interval\":\"1\"}");
            } else if (path.equals("/api/accounts/deviceauth/token")) {
                firstDevicePoll.countDown();
                int poll = devicePolls.incrementAndGet();
                if (poll == 1) {
                    sendJson(client, 403, "{\"error\":\"authorization_pending\"}");
                } else {
                    sendJson(client, 200, "{\"authorization_code\":\"dev-code-1\",\"code_verifier\":\"dev-ver-1\"}");
                }
            } else if (path.equals("/oauth/token")) {
                firstToken.countDown();
                synchronized (tokenBodies) {
                    tokenBodies.add(body);
                    tokenTypes.add(contentType);
                }
                if (body.contains("refresh_token")) {
                    refreshHits.incrementAndGet();
                }
                int delay = tokenDelayMs;
                if (delay > 0) {
                    try { Thread.sleep(delay); } catch (InterruptedException ignored) {}
                }
                JSONObject resp = nextTokenResponse;
                sendJson(client, tokenStatus, resp.toString());
            } else {
                sendJson(client, 404, "{\"error\":\"not_found\"}");
            }
        }

        private static void sendJson(Socket client, int status, String json) throws IOException {
            byte[] bytes = json.getBytes(StandardCharsets.UTF_8);
            String hdr = "HTTP/1.1 " + status + " Status\r\n"
                + "Content-Type: application/json\r\n"
                + "Content-Length: " + bytes.length + "\r\n"
                + "Connection: close\r\n\r\n";
            OutputStream out = client.getOutputStream();
            out.write(hdr.getBytes(StandardCharsets.US_ASCII));
            out.write(bytes);
            out.flush();
        }

        @Override public void close() throws IOException {
            closed = true;
            server.close();
        }
    }

    private static final class TestHost implements OpenAiLogin.Host {
        final Object lock = new Object();
        final CountDownLatch foreground = new CountDownLatch(1);
        String openedUrl = "";
        int foregroundCount;
        JSONObject lastView = new JSONObject();
        boolean lastUpdated;
        boolean lastRestored;
        final List<String> statuses = new ArrayList<>();
        final AtomicInteger accountChecks = new AtomicInteger();
        volatile int catalogStatus = 200;
        volatile String catalogBody = "{\"models\":[{\"slug\":\"example\"}]}";
        volatile String expectedAccess, rejectedAccess;
        boolean sawRenewal;
        volatile boolean rejectValidation;
        volatile boolean offline;
        volatile CountDownLatch checkStarted, releaseCheck;

        @Override public JSONObject validateAuth(JSONObject auth) throws Exception {
            if (rejectValidation) throw new IOException("PRIVATE-VALIDATION-MARKER");
            JSONObject tokens = auth.getJSONObject("tokens");
            require(!tokens.getString("access_token").isEmpty(), "Missing access token");
            require(!tokens.getString("account_id").isEmpty(), "Missing account id");
            return new JSONObject().put("headers", new JSONObject()
                .put("Authorization", "Bearer " + tokens.getString("access_token"))
                .put("ChatGPT-Account-ID", tokens.getString("account_id"))
                .put("originator", "collie").put("User-Agent", "collie/0.1"));
        }

        @Override public OkHttpClient httpClient(int timeoutMs) {
            return new OkHttpClient.Builder()
                .addInterceptor(chain -> {
                    okhttp3.Request request = chain.request();
                    if (offline) throw new java.net.UnknownHostException("PRIVATE-DNS-MARKER");
                    if ("127.0.0.1".equals(request.url().host())) return chain.proceed(request);
                    require("https://chatgpt.com/backend-api/codex/models?client_version=0.1.0".equals(request.url().toString()),
                        "Unexpected non-loopback request");
                    require("GET".equals(request.method()) && request.body() == null, "Checking sent a conversation");
                    boolean reject = rejectedAccess != null && ("Bearer " + rejectedAccess).equals(request.header("Authorization"));
                    require((reject || ("Bearer " + expectedAccess).equals(request.header("Authorization")))
                        && "acct-alex".equals(request.header("ChatGPT-Account-ID")), "Checked the wrong login");
                    accountChecks.incrementAndGet();
                    if (checkStarted != null) {
                        checkStarted.countDown();
                        try { require(releaseCheck.await(5, TimeUnit.SECONDS), "Test check stalled"); }
                        catch (InterruptedException stopped) { throw new IOException("Cancelled"); }
                    }
                    if (catalogStatus == 0) throw new IOException("Offline");
                    return new okhttp3.Response.Builder().request(request).protocol(okhttp3.Protocol.HTTP_1_1)
                        .code(reject ? 401 : catalogStatus).message("Mock")
                        .body(okhttp3.ResponseBody.create(okhttp3.MediaType.parse("application/json"), catalogBody)).build();
                })
                .followRedirects(false)
                .followSslRedirects(false)
                .retryOnConnectionFailure(false)
                .connectTimeout(timeoutMs, TimeUnit.MILLISECONDS)
                .readTimeout(timeoutMs, TimeUnit.MILLISECONDS)
                .writeTimeout(timeoutMs, TimeUnit.MILLISECONDS)
                .build();
        }

        @Override public boolean openUrl(String url) {
            synchronized (lock) {
                openedUrl = url;
                lock.notifyAll();
            }
            return true;
        }

        @Override public void bringToForeground() {
            synchronized (lock) {
                foregroundCount++;
                foreground.countDown();
            }
        }

        @Override public void onStateChanged(JSONObject loginView, boolean loginUpdated, boolean restored) {
            synchronized (lock) {
                lastView = loginView;
                sawRenewal |= loginView.optBoolean("refreshing");
                lastUpdated = loginUpdated;
                lastRestored = restored;
                statuses.add(loginView.optString("status"));
                lock.notifyAll();
            }
        }

        void resetEvents() {
            synchronized (lock) {
                openedUrl = "";
                lastView = new JSONObject();
                sawRenewal = false;
                lastUpdated = false;
                lastRestored = false;
                statuses.clear();
            }
        }

        String awaitUrl() throws InterruptedException {
            long until = System.currentTimeMillis() + 5000;
            synchronized (lock) {
                while (openedUrl.isEmpty() && System.currentTimeMillis() < until) {
                    lock.wait(100);
                }
                require(!openedUrl.isEmpty(), "Timed out waiting for authorize URL");
                return openedUrl;
            }
        }

        JSONObject awaitStatus(String target) throws InterruptedException {
            long until = System.currentTimeMillis() + 10000;
            synchronized (lock) {
                while (!target.equals(lastView.optString("status")) && System.currentTimeMillis() < until) {
                    lock.wait(100);
                }
                require(target.equals(lastView.optString("status")),
                    "Expected status " + target + " got " + lastView.toString());
                return lastView;
            }
        }
    }

    private static int httpGet(String urlText) throws IOException {
        java.net.HttpURLConnection conn = (java.net.HttpURLConnection) new URL(urlText).openConnection();
        conn.setConnectTimeout(4000);
        conn.setReadTimeout(4000);
        conn.setInstanceFollowRedirects(false);
        try {
            return conn.getResponseCode();
        } finally {
            conn.disconnect();
        }
    }

    private static void browserCallback(String uri, String state, String code) throws IOException {
        java.net.HttpURLConnection conn = (java.net.HttpURLConnection)
            new URL(uri + "?code=" + code + "&state=" + state).openConnection();
        conn.setConnectTimeout(4000);
        conn.setReadTimeout(4000);
        conn.setInstanceFollowRedirects(false);
        try {
            require(conn.getResponseCode() == 200, "Browser did not receive the callback acknowledgement");
            require("no-store".equals(conn.getHeaderField("Cache-Control")) &&
                "no-referrer".equals(conn.getHeaderField("Referrer-Policy")), "Callback can leak credentials");
            try (BufferedReader in = new BufferedReader(new InputStreamReader(conn.getInputStream(), StandardCharsets.UTF_8))) {
                String page = in.readLine();
                require(page.contains("Return to Collie") && !page.contains("Signed in to Collie")
                    && !page.contains(code) && !page.contains(state), "Callback revealed credentials or claimed success too early");
            }
        } finally {
            conn.disconnect();
        }
    }

    private static String readFile(File file) throws IOException {
        return new String(Files.readAllBytes(file.toPath()), StandardCharsets.UTF_8);
    }

    private static void deleteTree(File file) {
        if (file == null || !file.exists()) return;
        File[] children = file.listFiles();
        if (children != null) {
            for (File child : children) deleteTree(child);
        }
        file.delete();
    }

    private static void browserFailures(File tmpRoot, AccountStore store, MockServer server, String token) throws Exception {
        TestHost host = new TestHost();
        String original = AccountStore.accessToken(store.activeEntry().auth);
        try (OpenAiLogin login = new OpenAiLogin(store, host, server.origin, 0)) {
            login.onResume();
            for (String step : new String[]{"dns", "http", "account", "validation"}) {
                host.resetEvents();
                host.offline = step.equals("dns");
                host.rejectValidation = step.equals("validation");
                server.tokenStatus = step.equals("http") ? 400 : 200;
                server.nextTokenResponse = new JSONObject().put("error", "PRIVATE-RESPONSE-MARKER");
                server.nextTokenResponse.put("id_token", token)
                    .put("access_token", step.equals("account") ? JSONObject.NULL : token);
                login.start("browser");
                Map<String, String> query = parseParams(new URL(host.awaitUrl()).getQuery());
                browserCallback(query.get("redirect_uri"), query.get("state"), "PRIVATE-CODE-MARKER");
                JSONObject result = host.awaitStatus("error");
                String expected = step.equals("dns") ? "connection" : step.equals("http") ? "HTTP 400"
                    : step.equals("account") ? "account details" : "validate";
                require(result.getString("message").contains(expected) && !result.toString().contains("PRIVATE-")
                    && !result.toString().contains(token) && !result.toString().contains(query.get("state")),
                    "Unsafe or incorrect sign-in error for " + step);
                require(!login.isRunning() && login.currentUrl().isEmpty() && !host.lastUpdated && !host.lastRestored
                    && original.equals(AccountStore.accessToken(store.activeEntry().auth)), "Failed login replaced the account");
            }
        }
        File blockedDir = Files.createTempFile(tmpRoot.toPath(), "not-a-directory", ".tmp").toFile();
        host.resetEvents();
        host.rejectValidation = false;
        try (OpenAiLogin login = new OpenAiLogin(new AccountStore(blockedDir), host, server.origin, 0)) {
            login.onResume();
            login.start("browser");
            Map<String, String> query = parseParams(new URL(host.awaitUrl()).getQuery());
            browserCallback(query.get("redirect_uri"), query.get("state"), "PRIVATE-CODE-MARKER");
            require(host.awaitStatus("error").getString("message").contains("save") && !host.lastUpdated,
                "Storage failure was confused with a rejected authorization code");
        }
    }

    private static void savedLoginRecovery(AccountStore store, MockServer server, String original,
                                           String expired, String replacement) throws Exception {
        TestHost host = new TestHost();
        JSONObject fresh = AccountStore.buildCodexAuth(original, original, "ref-original", null);
        JSONObject old = AccountStore.buildCodexAuth(original, expired, "ref-old", null);
        server.nextTokenResponse = new JSONObject().put("access_token", replacement).put("refresh_token", "ref-new");
        server.refreshHits.set(0);
        try (OpenAiLogin login = new OpenAiLogin(store, host, server.origin, 0)) {
            store.addOrUpdate(fresh);
            host.expectedAccess = original;
            for (int status : new int[]{200, 0, 403, 429, 503}) {
                host.resetEvents();
                host.catalogStatus = status;
                login.recoverSelected();
                host.awaitStatus(status == 200 ? "verified" : "error");
                require(!host.sawRenewal && server.refreshHits.get() == 0 && host.lastRestored == (status == 200),
                    "Saved failure rotated an unrelated or unverified login");
            }

            host.resetEvents();
            host.catalogStatus = 200;
            host.rejectedAccess = original;
            host.expectedAccess = replacement;
            int before = host.accountChecks.get();
            login.recoverSelected();
            host.awaitStatus("verified");
            require(host.sawRenewal && host.lastRestored && !host.lastUpdated && host.accountChecks.get() == before + 2
                && server.refreshHits.get() == 1 && "ref-new".equals(AccountStore.refreshToken(store.activeEntry().auth)),
                "Fresh-looking rejected login did not renew once and verify the replacement");

            store.addOrUpdate(old);
            host.resetEvents();
            host.rejectedAccess = null;
            before = host.accountChecks.get();
            login.recoverSelected();
            host.awaitStatus("verified");
            require(host.sawRenewal && host.lastRestored && host.accountChecks.get() == before + 1
                && server.refreshHits.get() == 2 && !login.needsSignIn(),
                "Known expiry should renew before making any catalog request");

            store.addOrUpdate(fresh);
            host.resetEvents();
            host.rejectedAccess = original;
            host.catalogStatus = 401;
            before = host.accountChecks.get();
            login.recoverSelected();
            require(!host.awaitStatus("rejected").optBoolean("can_refresh") && login.needsSignIn()
                && !host.lastRestored && server.refreshHits.get() == 3 && host.accountChecks.get() == before + 2,
                "A second rejection must stop without a refresh loop");

            store.addOrUpdate(old);
            host.rejectedAccess = null;
            before = host.accountChecks.get();
            host.resetEvents();
            server.tokenStatus = 503;
            login.recoverSelected();
            require(host.awaitStatus("error").optBoolean("can_refresh") && !login.needsSignIn() && !host.lastRestored
                && server.refreshHits.get() == 4 && host.accountChecks.get() == before
                && "ref-old".equals(AccountStore.refreshToken(store.activeEntry().auth)),
                "Temporary failure lost the retry option or submitted the expired token");
            host.resetEvents();
            server.tokenStatus = 401;
            login.refreshSelected();
            require(!host.awaitStatus("rejected").optBoolean("can_refresh") && login.needsSignIn() && !host.lastRestored
                && server.refreshHits.get() == 5 && host.accountChecks.get() == before,
                "A rejected refresh must stop without trying the expired access token");
            server.tokenStatus = 200;
            host.resetEvents();
            host.catalogStatus = 0;
            login.recoverSelected();
            require(!host.awaitStatus("error").optBoolean("can_refresh") && !host.lastRestored && !login.needsSignIn()
                && server.refreshHits.get() == 6 && host.accountChecks.get() == before + 1
                && replacement.equals(AccountStore.accessToken(store.activeEntry().auth)),
                "An unverified replacement must be kept for checking without rotating it again");
            store.addOrUpdate(old, true);
            host.resetEvents();
            host.catalogStatus = 401;
            host.expectedAccess = expired;
            login.recoverSelected();
            host.awaitStatus("rejected");
            require(!host.sawRenewal && server.refreshHits.get() == 6 && login.needsSignIn()
                && host.accountChecks.get() == before + 1, "Automatic recovery used an expired shared login");
        }
    }

    private static void runChecks() throws Exception {
        File tmpRoot = Files.createTempDirectory("collie-login-check-").toFile();
        try (MockServer server = new MockServer()) {
            long nowSec = System.currentTimeMillis() / 1000L;
            String alexId1 = jwt("sub-alex", "u-alex", "alex@example.test", "Alex Example", "acct-alex", "plus", nowSec + 3600);
            String alexAcc1 = jwt("sub-alex", "u-alex", "alex@example.test", "Alex Example", "acct-alex", "plus", nowSec + 3600);
            String alexAcc2 = jwt("sub-alex", "u-alex", "alex@example.test", "Alex Example", "acct-alex", "plus", nowSec + 7200);
            String blairId = jwt("sub-blair", "u-blair", "blair@example.test", "Blair Example", "acct-blair", "team", nowSec + 3600);
            String blairAcc = jwt("sub-blair", "u-blair", "blair@example.test", "Blair Example", "acct-blair", "team", nowSec + 3600);

            File credsDir = new File(tmpRoot, "credentials");
            AccountStore store = new AccountStore(credsDir);
            TestHost host = new TestHost();
            try (OpenAiLogin login = new OpenAiLogin(store, host, server.origin, 0)) {
                // 1. Browser PKCE end-to-end
                server.nextTokenResponse = new JSONObject()
                    .put("id_token", alexId1)
                    .put("access_token", alexAcc1)
                    .put("refresh_token", "ref-alex-1");
                login.start("browser");
                String authUrl = host.awaitUrl();
                login.onResume();
                require("waiting".equals(login.currentState().optString("status")), "Spurious browser return");
                login.onPause();
                login.onResume();
                JSONObject returned = host.awaitStatus("returned");
                require(returned.getBoolean("running") && authUrl.equals(login.currentUrl()),
                    "Returning without a callback lost the pending login");
                require(!host.lastUpdated && !host.lastRestored, "Browser return was treated as successful login");
                URL parsed = new URL(authUrl);
                Map<String, String> qs = parseParams(parsed.getQuery());
                require(CLIENT_ID.equals(qs.get("client_id")), "Wrong client_id");
                require("S256".equals(qs.get("code_challenge_method")), "Missing S256");
                require("true".equals(qs.get("codex_cli_simplified_flow")), "Missing simplified flow param");
                require("true".equals(qs.get("id_token_add_organizations")), "Missing org param");
                String redirectUri = qs.get("redirect_uri");
                String state = qs.get("state");
                String challenge = qs.get("code_challenge");
                URL redir = new URL(redirectUri);
                String origin = "http://127.0.0.1:" + redir.getPort();

                require(httpGet(origin + "/favicon.ico") == 404, "Expected 404 on /favicon.ico");
                require(httpGet(redirectUri + "?code=wrong&state=badstate") == 400, "Expected 400 on state mismatch");
                require(login.isRunning(), "Login stopped after ignored/bad callback");
                // The browser is still on top. Android can deny the app outbound
                // connections until the activity resumes, even on a valid callback.
                login.onPause();
                browserCallback(redirectUri, state, "br-code-1");
                host.awaitStatus("finishing");
                require(host.foreground.await(5, TimeUnit.SECONDS) && host.foregroundCount == 1,
                    "The callback did not request a return to the app");
                require(!server.firstToken.await(350, TimeUnit.MILLISECONDS) && !store.hasAuthentication()
                    && login.isRunning() && login.currentUrl().isEmpty(),
                    "An exchange ran before the phone returned to Collie");
                login.onResume();
                login.onResume();
                host.awaitStatus("completed");
                require(host.statuses.contains("finishing") && login.currentUrl().isEmpty(), "Missing exchange status");
                require(host.lastUpdated && host.lastRestored, "First login did not activate account");
                synchronized (server.tokenBodies) {
                    require(server.tokenBodies.size() == 1, "Repeated resume exchanged the code more than once");
                    Map<String, String> form = parseParams(server.tokenBodies.get(0));
                    require("authorization_code".equals(form.get("grant_type")), "Wrong browser grant_type");
                    require("br-code-1".equals(form.get("code")), "Wrong code exchanged");
                    require(redirectUri.equals(form.get("redirect_uri")), "Redirect mismatch in exchange");
                    String verifier = form.get("code_verifier");
                    String expectedChal = Base64.getUrlEncoder().withoutPadding().encodeToString(
                        MessageDigest.getInstance("SHA-256").digest(verifier.getBytes(StandardCharsets.US_ASCII)));
                    require(challenge.equals(expectedChal), "PKCE verifier does not match challenge");
                }

                JSONArray list = store.displayList();
                require(list.length() == 1, "Expected 1 saved account");
                JSONObject alexRow = list.getJSONObject(0);
                require(alexRow.getBoolean("active"), "Alex not active");
                require("Alex Example".equals(alexRow.getString("name")), "Wrong name");
                require("alex@example.test".equals(alexRow.getString("email")), "Wrong email");
                require("Plus".equals(alexRow.getString("plan")), "Wrong plan");
                require(alexRow.getLong("expires_at") == nowSec + 3600 && alexRow.getBoolean("can_refresh")
                    && !alexRow.getBoolean("imported") && !store.activeEntry().needsSignIn(),
                    "Fresh phone login incorrectly requires sign-in");
                require(!alexRow.toString().contains(alexAcc1) && !alexRow.toString().contains("ref-alex-1"),
                    "Saved account UI exposed a credential");
                String alexEntryId = alexRow.getString("id");
                require(new File(credsDir, "auth.json").isFile(), "Missing mirrored auth.json");
                require(readFile(new File(credsDir, "auth.json")).contains(alexAcc1), "Mirror missing Alex token");

                // Checking is read-only. Only a successful Codex catalog response can recover a rejection.
                String beforeCheck = readFile(new File(credsDir, "auth.json"));
                host.expectedAccess = alexAcc1;
                host.resetEvents();
                login.checkSelected();
                JSONObject verified = host.awaitStatus("verified");
                require(host.statuses.contains("checking") && host.lastRestored && !host.lastUpdated,
                    "Valid selected account did not recover the saved rejection");
                require(verified.optString("url").isEmpty() && !verified.toString().contains(alexAcc1),
                    "Account check exposed credentials");
                for (int status : new int[] {401, 403, 429, 500, 0, 200}) {
                    host.resetEvents();
                    host.catalogStatus = status;
                    host.catalogBody = "<html>Not a catalog</html>";
                    login.checkSelected();
                    JSONObject checked = host.awaitStatus(status == 401 ? "rejected" : "error");
                    require(checked.optBoolean("can_refresh") == (status == 401), "Wrong recovery action");
                    require(!host.lastRestored && !host.lastUpdated, "An unsuccessful check restored login");
                }
                host.resetEvents();
                host.catalogBody = "{\"models\":[{\"slug\":\"example\"}]}";
                host.checkStarted = new CountDownLatch(1);
                host.releaseCheck = new CountDownLatch(1);
                login.checkSelected();
                require(host.checkStarted.await(5, TimeUnit.SECONDS), "Check did not start");
                login.checkSelected();
                login.cancel();
                host.releaseCheck.countDown();
                host.awaitStatus("cancelled");
                require(!host.lastRestored && !login.isRunning() && host.accountChecks.get() == 8,
                    "Duplicate or cancelled account check activated the login");
                host.checkStarted = null;
                host.releaseCheck = null;
                for (String invalid : new String[] {"{}", "{\"models\":[]}", "{\"models\":[{"}) {
                    host.resetEvents();
                    host.catalogBody = invalid;
                    login.checkSelected();
                    host.awaitStatus("error");
                    require(!host.lastRestored, "An empty or incomplete catalog was accepted");
                }
                host.catalogBody = "{\"models\":[{\"slug\":\"example\"}]}";
                require(server.tokenBodies.size() == 1 && beforeCheck.equals(readFile(new File(credsDir, "auth.json"))),
                    "Checking rotated a credential");

                // 2. Second account via Device Code (must keep Alex selected)
                host.resetEvents();
                server.nextTokenResponse = new JSONObject()
                    .put("id_token", blairId)
                    .put("access_token", blairAcc)
                    .put("refresh_token", "ref-blair-1");
                login.start("device");
                JSONObject waiting = host.awaitStatus("waiting");
                login.onPause();
                require(!server.firstDevicePoll.await(1200, TimeUnit.MILLISECONDS),
                    "Device login polled while the browser was in front");
                login.onResume();
                require("waiting".equals(login.currentState().optString("status")), "Device code became a browser login");
                require("ABCD-EFGH".equals(waiting.optString("code")), "Wrong device code");
                require((server.origin + "/codex/device").equals(waiting.optString("url")), "Wrong verify URL");
                host.awaitStatus("completed");
                require(!host.lastUpdated && !host.lastRestored, "Adding second account switched selection");
                require(server.devicePolls.get() >= 2, "Device poll did not handle 403 pending");

                synchronized (server.tokenBodies) {
                    Map<String, String> form = parseParams(server.tokenBodies.get(1));
                    require("dev-code-1".equals(form.get("code")), "Wrong device code exchange");
                    require("dev-ver-1".equals(form.get("code_verifier")), "Wrong device verifier");
                    require((server.origin + "/deviceauth/callback").equals(form.get("redirect_uri")), "Wrong device redirect");
                }

                list = store.displayList();
                require(list.length() == 2, "Expected 2 saved accounts");
                String blairEntryId = "";
                for (int i = 0; i < list.length(); i++) {
                    JSONObject row = list.getJSONObject(i);
                    if (row.getString("id").equals(alexEntryId)) require(row.getBoolean("active"), "Alex lost selection");
                    else { blairEntryId = row.getString("id"); require(!row.getBoolean("active"), "Blair became active"); }
                }
                require(!blairEntryId.isEmpty(), "Missing Blair ID");

                // 3. Re-sign-in same account updates in-place; select & remove
                host.resetEvents();
                server.nextTokenResponse = new JSONObject()
                    .put("id_token", alexId1)
                    .put("access_token", alexAcc2)
                    .put("refresh_token", "ref-alex-2");
                login.start("browser");
                String reAuthUrl = host.awaitUrl();
                Map<String, String> rqs = parseParams(new URL(reAuthUrl).getQuery());
                require(httpGet(rqs.get("redirect_uri") + "?code=br-code-2&state=" + rqs.get("state")) == 200, "Re-auth failed");
                host.awaitStatus("completed");
                require(host.lastUpdated, "Re-auth active account did not report updated");
                require(store.displayList().length() == 2, "Re-auth created duplicate account");
                require(readFile(new File(credsDir, "auth.json")).contains(alexAcc2), "Mirror did not update");

                require(store.select(blairEntryId), "Select Blair failed");
                require(readFile(new File(credsDir, "auth.json")).contains(blairAcc), "Mirror did not switch to Blair");
                require(store.remove(blairEntryId), "Remove Blair failed");
                list = store.displayList();
                require(list.length() == 1 && list.getJSONObject(0).getBoolean("active"), "Fallback after remove failed");
                require(readFile(new File(credsDir, "auth.json")).contains(alexAcc2), "Mirror did not fall back to Alex");

                // 4. Cancel closes loopback port immediately
                host.resetEvents();
                login.start("browser");
                String cancelUrl = host.awaitUrl();
                int cancelPort = new URL(parseParams(new URL(cancelUrl).getQuery()).get("redirect_uri")).getPort();
                login.cancel();
                host.awaitStatus("cancelled");
                require(!login.isRunning(), "Still running after cancel");
                boolean refused = false;
                try { httpGet("http://127.0.0.1:" + cancelPort + "/auth/callback?code=late&state=x"); }
                catch (IOException expected) { refused = true; }
                require(refused, "Callback port stayed open after cancel");
                require(store.displayList().length() == 1, "Cancel changed account count");

                host.resetEvents();
                login.start("browser");
                Map<String, String> abandoned = parseParams(new URL(host.awaitUrl()).getQuery());
                login.onPause();
                int requests = server.tokenBodies.size();
                browserCallback(abandoned.get("redirect_uri"), abandoned.get("state"), "abandoned-code");
                host.awaitStatus("finishing");
                login.cancel();
                host.awaitStatus("cancelled");
                login.onResume();
                require(!login.isRunning() && server.tokenBodies.size() == requests
                    && alexAcc2.equals(AccountStore.accessToken(store.activeEntry().auth)),
                    "Cancelled handoff exchanged the code or changed the account");

                // 5. Concurrent refresh deduplication
                String expiringAcc = jwt("sub-alex", "u-alex", "alex@example.test", "Alex Example", "acct-alex", "plus", nowSec + 60);
                String rotatedAcc = jwt("sub-alex", "u-alex", "alex@example.test", "Alex Example", "acct-alex", "plus", nowSec + 10800);
                JSONObject expiringAuth = AccountStore.buildCodexAuth(alexId1, expiringAcc, "ref-exp", null);
                store.addOrUpdate(expiringAuth);
                AccountStore.Entry staleEntry = store.activeEntry();

                server.refreshHits.set(0);
                server.tokenDelayMs = 150;
                server.nextTokenResponse = new JSONObject()
                    .put("access_token", rotatedAcc)
                    .put("refresh_token", "ref-rotated");
                CountDownLatch startLatch = new CountDownLatch(1);
                CountDownLatch doneLatch = new CountDownLatch(4);
                final JSONObject[] results = new JSONObject[4];
                for (int i = 0; i < 4; i++) {
                    final int idx = i;
                    new Thread(() -> {
                        try {
                            startLatch.await();
                            results[idx] = login.forceRefresh(staleEntry);
                        } catch (Exception e) {
                            throw new RuntimeException(e);
                        } finally {
                            doneLatch.countDown();
                        }
                    }).start();
                }
                startLatch.countDown();
                require(doneLatch.await(10, TimeUnit.SECONDS), "Concurrent refresh timed out");
                server.tokenDelayMs = 0;
                require(server.refreshHits.get() == 1, "Expected 1 refresh call, got " + server.refreshHits.get());
                for (int i = 0; i < 4; i++) {
                    require(results[i] != null && rotatedAcc.equals(AccountStore.accessToken(results[i])),
                        "Thread " + i + " missed rotated token");
                }
                require("ref-rotated".equals(AccountStore.refreshToken(store.activeEntry().auth)), "Refresh token not rotated");
                require("acct-alex".equals(store.activeEntry().auth.getJSONObject("tokens").getString("account_id")), "Account ID lost");
                require(readFile(new File(credsDir, "auth.json")).contains(rotatedAcc), "Mirror missing rotated token");

                // A manual refresh after a rejection must re-check the new grant and leave the chat alone.
                host.resetEvents();
                host.expectedAccess = rotatedAcc;
                host.catalogStatus = 401;
                login.checkSelected();
                require(host.awaitStatus("rejected").optBoolean("can_refresh"), "Managed login lost recovery");
                require(!login.needsSignIn(), "A recoverable login was blocked before trying refresh");
                require(server.refreshHits.get() == 1, "Read-only check triggered a refresh");
                host.resetEvents();
                host.expectedAccess = alexAcc2;
                host.catalogStatus = 200;
                server.nextTokenResponse = new JSONObject().put("access_token", alexAcc2)
                    .put("refresh_token", "ref-after-recovery");
                login.refreshSelected();
                host.awaitStatus("verified");
                require(!host.lastUpdated && host.lastRestored && server.refreshHits.get() == 2,
                    "Manual refresh did not verify the new login");
                require("ref-after-recovery".equals(AccountStore.refreshToken(store.activeEntry().auth)),
                    "Manual refresh did not save rotated credentials");
                host.resetEvents();
                host.catalogStatus = 401;
                login.checkSelected();
                host.awaitStatus("rejected");
                host.resetEvents();
                server.tokenStatus = 401;
                login.refreshSelected();
                JSONObject refreshRefused = host.awaitStatus("rejected");
                require(!refreshRefused.optBoolean("can_refresh") && !host.lastRestored && server.refreshHits.get() == 3,
                    "Rejected refresh left a retry loop");
                server.tokenStatus = 200;
                String expiredAcc = jwt("sub-alex", "u-alex", "alex@example.test", "Alex Example", "acct-alex", "plus", nowSec - 60);
                store.addOrUpdate(AccountStore.buildCodexAuth(alexId1, expiredAcc, "ref-imported", null), true);
                JSONObject savedRow = store.displayList().getJSONObject(0);
                JSONObject selectedRow = store.activeDetails();
                for (JSONObject row : new JSONObject[]{savedRow, selectedRow}) {
                    require(row.getLong("expires_at") == nowSec - 60 && !row.getBoolean("can_refresh")
                        && row.getBoolean("imported"), "Expiry must follow the access token even when the ID token is fresh");
                    require(!row.toString().contains(expiredAcc) && !row.toString().contains("ref-imported"),
                        "Expired account UI exposed a credential");
                }
                require(store.hasAuthentication() && store.activeEntry().needsSignIn(),
                    "Saved imported login should remain listed and require sign-in");
                host.resetEvents();
                host.expectedAccess = expiredAcc;
                login.checkSelected();
                JSONObject imported = host.awaitStatus("rejected");
                require(!imported.optBoolean("can_refresh") && imported.optString("message").contains("imported")
                    && imported.optString("message").contains("expired"),
                    "Imported login offered to rotate a shared token");
                login.refreshSelected();
                require(!login.isRunning() && login.forceRefresh(store.activeEntry()) == null
                    && expiredAcc.equals(AccountStore.accessToken(login.refreshIfNeeded(store.activeEntry())))
                    && server.refreshHits.get() == 3, "Imported token was unexpectedly rotated");
                store.addOrUpdate(AccountStore.buildCodexAuth(alexId1, expiredAcc, "ref-phone", null));
                require(store.activeEntry().canRefresh() && !store.activeEntry().needsSignIn()
                    && store.activeDetails().getBoolean("can_refresh"), "Renewable login requested sign-in");
                login.clearResult();
                host.resetEvents();
                server.tokenStatus = 503;
                login.refreshIfNeeded(store.activeEntry());
                require(!login.needsSignIn() && !"rejected".equals(login.currentState().optString("status")),
                    "Temporary service failure forced sign-in");
                server.tokenStatus = 401;
                login.refreshIfNeeded(store.activeEntry());
                require(!host.awaitStatus("rejected").optBoolean("can_refresh") && !host.lastRestored && login.needsSignIn(),
                    "Rejected automatic refresh still claimed the login could be renewed");
                server.tokenStatus = 200;
                login.refreshIfNeeded(store.activeEntry());
                require(!login.needsSignIn() && !store.activeEntry().expired() && !"rejected".equals(login.currentState().optString("status")),
                    "Renewed login retained an expiry warning");
                JSONObject missingRefresh = AccountStore.buildCodexAuth(alexId1, expiredAcc, "", null);
                missingRefresh.getJSONObject("tokens").put("refresh_token", JSONObject.NULL);
                store.addOrUpdate(missingRefresh);
                require(store.activeEntry().needsSignIn() && !store.activeDetails().getBoolean("can_refresh"),
                    "An expired login without a refresh token appeared renewable");
                store.addOrUpdate(expiringAuth);
                require(store.activeEntry().canRefresh() && !store.activeEntry().needsSignIn()
                    && !store.activeDetails().getBoolean("imported"), "Phone sign-in did not replace imported login");
            }

            browserFailures(tmpRoot, store, server, alexAcc2);
            savedLoginRecovery(store, server, alexAcc1,
                jwt("sub-alex", "u-alex", "alex@example.test", "Alex Example", "acct-alex", "plus", nowSec - 60), alexAcc2);

            // 6. Legacy auth.json compatibility and migration
            File legacyDir = new File(tmpRoot, "legacy");
            legacyDir.mkdirs();
            JSONObject legacyAuth = AccountStore.buildCodexAuth(alexId1, alexAcc1, "ref-legacy", null);
            try (FileOutputStream out = new FileOutputStream(new File(legacyDir, "auth.json"))) {
                out.write(legacyAuth.toString().getBytes(StandardCharsets.UTF_8));
            }
            AccountStore legacyStore = new AccountStore(legacyDir);
            require(legacyStore.hasAuthentication(), "Legacy auth not detected");
            require(legacyStore.activeEntry().external, "Legacy auth not marked external");
            require(legacyStore.activeDetails().getBoolean("imported")
                && !legacyStore.displayList().getJSONObject(0).getBoolean("can_refresh")
                && !legacyStore.activeEntry().needsSignIn(), "Fresh legacy login displayed as expired or renewable");
            require(AccountStore.LEGACY_ID.equals(legacyStore.displayList().getJSONObject(0).getString("id")), "Wrong legacy row ID");
            require(!new File(legacyDir, "accounts.json").exists(), "Read unexpectedly created accounts.json");

            JSONObject blairAuth = AccountStore.buildCodexAuth(blairId, blairAcc, "ref-blair-2", null);
            AccountStore.AddResult migrated = legacyStore.addOrUpdate(blairAuth);
            require(!migrated.firstAccount && !migrated.updatedActive, "Migration did not preserve legacy active selection");
            require(new File(legacyDir, "accounts.json").isFile(), "accounts.json not created after add");
            require(legacyStore.displayList().length() == 2, "Legacy account was lost during migration");
            require(!legacyStore.activeEntry().canRefresh(), "Migration silently enabled refresh of a copied login");

            // External auth.json injection overrides active read without mutating accounts.json
            String injectedAcc = jwt("sub-ext", "u-ext", "ext@example.test", "Ext", "acct-ext", "plus", nowSec + 3600);
            JSONObject injectedAuth = AccountStore.buildCodexAuth(injectedAcc, injectedAcc, "", null);
            try (FileOutputStream out = new FileOutputStream(new File(legacyDir, "auth.json"))) {
                out.write(injectedAuth.toString().getBytes(StandardCharsets.UTF_8));
            }
            AccountStore.Entry extEntry = legacyStore.activeEntry();
            require(extEntry.external && injectedAcc.equals(AccountStore.accessToken(extEntry.auth)),
                "External auth.json injection was ignored");
            require(legacyStore.displayList().length() == 2, "External injection mutated accounts.json");
        } finally {
            deleteTree(tmpRoot);
        }
    }

    public static void main(String[] args) throws Exception {
        runChecks();
        System.out.println("PASS Android OpenAiLogin and AccountStore");
    }
}
