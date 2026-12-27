package org.flexscript.collie;

import android.os.SystemClock;
import android.util.Log;
import java.io.BufferedReader;
import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.net.SocketTimeoutException;
import java.net.URLDecoder;
import java.net.URLEncoder;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.TimeUnit;
import okhttp3.Call;
import okhttp3.MediaType;
import okhttp3.OkHttpClient;
import okhttp3.Request;
import okhttp3.RequestBody;
import okhttp3.Response;
import okhttp3.ResponseBody;
import org.json.JSONException;
import org.json.JSONObject;

/** Direct OpenAI ChatGPT OAuth (PKCE browser, device code) and token refresh. */
final class OpenAiLogin implements AutoCloseable {
    static final String DEFAULT_ISSUER = "https://auth.openai.com";
    private static final String MODELS_URL = "https://chatgpt.com/backend-api/codex/models?client_version=0.1.0";
    static final int DEFAULT_CALLBACK_PORT = 1455;
    static final String CLIENT_ID = "app_EMoamEEZ73f0CkXaXp7hrann";
    private static final String SCOPE_ENCODED =
        "openid+profile+email+offline_access+api.connectors.read+api.connectors.invoke";
    private static final long ATTEMPT_TIMEOUT_MS = TimeUnit.MINUTES.toMillis(15);
    private static final long PROACTIVE_REFRESH_LEEWAY_SEC = 300;
    private static final int MAX_HTTP_BYTES = 262144;
    private static final int MAX_HEADER_BYTES = 16384;
    private static final MediaType JSON_TYPE = MediaType.parse("application/json; charset=utf-8");
    private static final MediaType FORM_TYPE = MediaType.parse("application/x-www-form-urlencoded");
    private static final SecureRandom RANDOM = new SecureRandom();

    interface Host {
        JSONObject validateAuth(JSONObject auth) throws Exception;
        OkHttpClient httpClient(int timeoutMs);
        boolean openUrl(String url);
        void bringToForeground();
        void onStateChanged(JSONObject loginView, boolean loginUpdated, boolean restored);
    }

    private enum Check { VERIFY, RECOVER, REFRESH }

    private static final class Attempt {
        final String method;
        final long deadline = SystemClock.elapsedRealtime() + ATTEMPT_TIMEOUT_MS;
        boolean browserAway;
        volatile boolean cancelled;
        volatile ServerSocket serverSocket;
        volatile Call activeCall;
        Thread thread;

        Attempt(String method) {
            this.method = method;
        }
    }

    private final AccountStore store;
    private final Host host;
    private final String issuer;
    private final int callbackPort;
    private final Object stateLock = new Object();
    private final Object refreshLock = new Object();
    private boolean resumed;
    private Attempt active;
    private JSONObject view = new JSONObject();
    private String currentUrl = "";

    OpenAiLogin(AccountStore store, Host host) {
        this(store, host, DEFAULT_ISSUER, DEFAULT_CALLBACK_PORT);
    }

    OpenAiLogin(AccountStore store, Host host, String issuerOverride, int callbackPort) {
        this.store = store;
        this.host = host;
        this.issuer = issuerOverride == null || issuerOverride.isEmpty() ? DEFAULT_ISSUER : trimTrailingSlash(issuerOverride);
        this.callbackPort = callbackPort;
    }

    boolean isRunning() {
        synchronized (stateLock) {
            return active != null && !active.cancelled;
        }
    }

    // The presence of a refresh token doesn't guarantee that OpenAI will
    // accept it. Match the recovery action shown for the selected account.
    boolean needsSignIn() {
        synchronized (stateLock) {
            AccountStore.Entry selected = store.activeEntry();
            return selected == null || selected.needsSignIn()
                || ("rejected".equals(view.optString("status")) && !view.optBoolean("can_refresh"));
        }
    }

    String currentUrl() {
        synchronized (stateLock) {
            return currentUrl;
        }
    }

    JSONObject currentState() {
        synchronized (stateLock) {
            try {
                return new JSONObject(view.toString());
            } catch (JSONException ignored) {
                return new JSONObject();
            }
        }
    }

    void clearResult() {
        synchronized (stateLock) {
            if (active == null) view = new JSONObject();
        }
    }

    void start(String method) {
        if (!"browser".equals(method) && !"device".equals(method)) {
            publishError(method == null ? "" : method, "Unknown sign-in method.");
            return;
        }
        begin(method, null);
    }

    void checkSelected() {
        if (!isRunning()) begin("check", Check.VERIFY);
    }

    void recoverSelected() {
        if (!isRunning()) begin("check", Check.RECOVER);
    }

    void refreshSelected() {
        synchronized (stateLock) {
            if (active != null || !view.optBoolean("can_refresh")) return;
        }
        begin("check", Check.REFRESH);
    }

    private void begin(String method, Check check) {
        cancelInternal(false);
        final Attempt attempt = new Attempt(method);
        synchronized (stateLock) {
            active = attempt;
            currentUrl = "";
            view = check != null
                ? makeView("checking", method, "Checking the selected account with OpenAI…", true, "", "")
                : makeView("starting", method, "Starting OpenAI sign-in…", true, "", "");
        }
        emitView(currentState(), false, false);
        Thread thread = new Thread(() -> {
            if (check != null) runCheck(attempt, check);
            else if ("browser".equals(method)) runBrowser(attempt);
            else runDevice(attempt);
        }, "collie-openai-login");
        thread.setDaemon(true);
        attempt.thread = thread;
        thread.start();
    }

    void cancel() {
        cancelInternal(true);
    }

    void onPause() {
        synchronized (stateLock) {
            resumed = false;
            if (active != null && "browser".equals(active.method) && !currentUrl.isEmpty())
                active.browserAway = true;
        }
    }

    void onResume() {
        JSONObject returned;
        synchronized (stateLock) {
            resumed = true;
            stateLock.notifyAll();
            if (active == null || !active.browserAway || currentUrl.isEmpty()) return;
            active.browserAway = false;
            // A late callback still belongs to this attempt. Keep the listener and verifier.
            returned = makeView("returned", "browser",
                "Collie hasn’t received a sign-in yet. Reopen the link in your browser or use a device code.",
                true, currentUrl, "");
            view = returned;
        }
        emitView(copyJson(returned), false, false);
    }

    @Override
    public void close() {
        cancelInternal(false);
    }

    // A saved rejection may refer to another login. Only renew the phone's
    // current grant if it is expired or the current catalog request gets 401.
    // Explicit Check sign-in remains read-only. Never replay a chat here.
    private void runCheck(Attempt attempt, Check check) {
        boolean refreshed = false;
        try {
            AccountStore.Entry selected = store.activeEntry();
            if (selected == null || AccountStore.identityKey(selected.auth).isEmpty()) {
                failAttempt(attempt, "No usable login is saved. Sign in with ChatGPT.");
                return;
            }
            if (check == Check.RECOVER && selected.needsSignIn()) {
                finishCheck(attempt, selected, "rejected", "Your saved login has expired. Sign in again on this phone.", false);
                return;
            }
            boolean automatic = check == Check.RECOVER && selected.canRefresh();
            if (check != Check.REFRESH && !(automatic && selected.expired())) {
                try (Response response = catalog(attempt, selected)) {
                    if (!automatic || response.code() != 401) {
                        finishCatalog(attempt, selected, response, selected.canRefresh());
                        return;
                    }
                }
            }
            if (!selected.canRefresh()) {
                failAttempt(attempt, "Sign in again on this phone to replace the saved login.");
                return;
            }
            JSONObject progress;
            synchronized (stateLock) {
                if (active != attempt || attempt.cancelled) return;
                view = makeView("checking", attempt.method, "Renewing your login without resending your message.", true, "", "");
                view.put("refreshing", true);
                progress = copyJson(view);
            }
            emitView(progress, false, false);
            JSONObject renewed;
            try {
                renewed = refreshInternal(selected, attempt);
            } catch (Exception unavailable) {
                finishCheck(attempt, selected, "error", "Couldn’t renew your login. Check your connection and try again.", true);
                return;
            }
            if (!isCurrent(attempt)) return;
            if (renewed == null) {
                finishCheck(attempt, selected, "rejected", "Couldn’t refresh this login. Sign in again on this phone.", false);
                return;
            }
            refreshed = true;
            selected = new AccountStore.Entry(selected.id, renewed, false);
            try (Response response = catalog(attempt, selected)) {
                finishCatalog(attempt, selected, response, false);
            }
        } catch (Exception unavailable) {
            failAttempt(attempt, refreshed ? "Login renewed, but Collie couldn’t verify it. Check sign-in again."
                : "Couldn’t check your account. Check your connection and try again.");
        }
    }

    private Response catalog(Attempt attempt, AccountStore.Entry selected) throws Exception {
        JSONObject headers = host.validateAuth(selected.auth).getJSONObject("headers");
        Request request = new Request.Builder().url(MODELS_URL)
            .header("Authorization", headers.getString("Authorization"))
            .header("ChatGPT-Account-ID", headers.getString("ChatGPT-Account-ID"))
            .header("User-Agent", headers.getString("User-Agent"))
            .header("originator", headers.getString("originator"))
            .header("Accept", "application/json").get().build();
        return execute(attempt, request, 10000);
    }

    private void finishCatalog(Attempt attempt, AccountStore.Entry selected, Response response,
                               boolean recoverable) throws IOException, JSONException {
        if (response.code() == 401) {
            String reason = selected.expired() ? "Your saved login has expired." : "OpenAI rejected the saved login.";
            String next = recoverable ? " Try refreshing it without resending your message."
                : selected.external ? " Sign in on this phone to replace the imported login."
                : " Sign in again or choose another account.";
            finishCheck(attempt, selected, "rejected", reason + next, recoverable);
        } else if (response.code() != 200 || response.body() == null) {
            failAttempt(attempt, "Couldn’t verify this login (HTTP " + response.code() + "). Try again later.");
        } else if (!hasCatalog(response)) {
            failAttempt(attempt, "OpenAI didn’t confirm model access. Check your account and try again.");
        } else {
            finishCheck(attempt, selected, "verified", "OpenAI accepted the selected account.", false);
        }
    }

    // Validate the response with a bounded streaming parser. A proxy sign-in
    // page, empty list or partial JSON response must not authorize a retry.
    private static boolean hasCatalog(Response response) throws IOException {
        int limit = 4 * 1024 * 1024;
        try (ResponseBody body = response.peekBody(limit + 1L);
             android.util.JsonReader reader = new android.util.JsonReader(body.charStream())) {
            if (body.contentLength() > limit) return false;
            boolean available = false;
            reader.beginObject();
            while (reader.hasNext()) {
                if (!"models".equals(reader.nextName())) {
                    reader.skipValue();
                    continue;
                }
                reader.beginArray();
                available = reader.peek() == android.util.JsonToken.BEGIN_OBJECT;
                while (reader.hasNext()) reader.skipValue();
                reader.endArray();
            }
            reader.endObject();
            return available && reader.peek() == android.util.JsonToken.END_DOCUMENT;
        } catch (IllegalStateException | android.util.MalformedJsonException invalid) {
            return false;
        }
    }

    private void finishCheck(Attempt attempt, AccountStore.Entry original, String status,
                             String message, boolean canRefresh) throws JSONException {
        JSONObject result;
        synchronized (stateLock) {
            if (active != attempt || attempt.cancelled) return;
            AccountStore.Entry selected = store.activeEntry();
            if (selected == null || !selected.id.equals(original.id)
                || !AccountStore.accessToken(selected.auth).equals(AccountStore.accessToken(original.auth))) {
                status = "cancelled";
                message = "Account changed. Check the selected account again.";
                canRefresh = false;
            }
            active = null;
            view = result = makeView(status, attempt.method, message, false, "", "");
            if (canRefresh) result.put("can_refresh", true);
        }
        emitView(copyJson(result), false, "verified".equals(status));
    }

    JSONObject refreshIfNeeded(AccountStore.Entry entry) {
        if (entry == null || !entry.canRefresh()) return entry == null ? null : entry.auth;
        long exp = AccountStore.accessExpirySeconds(entry.auth);
        long nowSec = System.currentTimeMillis() / 1000L;
        if (exp <= 0 || exp > nowSec + PROACTIVE_REFRESH_LEEWAY_SEC) return entry.auth;
        try {
            JSONObject refreshed = refreshInternal(entry, null);
            return refreshed != null ? refreshed : entry.auth;
        } catch (Exception ignored) {
            return entry.auth;
        }
    }

    JSONObject forceRefresh(AccountStore.Entry entry) {
        if (entry == null || !entry.canRefresh()) return null;
        try {
            return refreshInternal(entry, null);
        } catch (Exception ignored) {
            return null;
        }
    }

    // A terminal rejection of an expired grant supersedes the fact that the
    // account has a refresh token. Keep network failures and early refreshes
    // separate, and never replace a newer login or a pending browser attempt.
    private void automaticRefreshResult(AccountStore.Entry entry, boolean rejected) {
        JSONObject result;
        synchronized (stateLock) {
            if (active != null || (rejected && !entry.expired())) return;
            AccountStore.Entry selected = store.activeEntry();
            if (selected == null || !entry.id.equals(selected.id)
                || !AccountStore.accessToken(entry.auth).equals(AccountStore.accessToken(selected.auth))) return;
            if (rejected) {
                view = makeView("rejected", "check", "OpenAI declined automatic renewal. Sign in again on this phone.", false, "", "");
            } else if ("check".equals(view.optString("method"))) {
                view = new JSONObject();
            }
            result = copyJson(view);
        }
        emitView(result, false, false);
    }

    private JSONObject refreshInternal(AccountStore.Entry original, Attempt check) throws Exception {
        synchronized (refreshLock) {
            AccountStore.Entry current = store.activeEntry();
            if (current == null || current.external || !current.id.equals(original.id)) {
                return null;
            }
            String oldAccess = AccountStore.accessToken(original.auth);
            String currentAccess = AccountStore.accessToken(current.auth);
            if (!currentAccess.isEmpty() && !currentAccess.equals(oldAccess)) {
                return current.auth;
            }
            String refresh = AccountStore.refreshToken(current.auth);
            if (refresh.isEmpty()) return null;

            JSONObject body = new JSONObject()
                .put("client_id", CLIENT_ID)
                .put("grant_type", "refresh_token")
                .put("refresh_token", refresh);
            Request request = new Request.Builder()
                .url(issuer + "/oauth/token")
                .post(RequestBody.create(JSON_TYPE, body.toString()))
                .header("Accept", "application/json")
                .build();
            OkHttpClient client = host.httpClient(15000);
            // A cancelled check must not start a rotation after waiting for a
            // worker. Once sent, save any matching replacement even on cancel.
            if (check != null && !isCurrent(check)) return null;
            try (Response response = client.newCall(request).execute()) {
                if (response.code() == 400 || response.code() == 401) {
                    if (check == null) automaticRefreshResult(current, true);
                    return null;
                }
                if (!response.isSuccessful()) throw new IOException("Login refresh unavailable.");
                JSONObject json = new JSONObject(readBounded(response.body(), MAX_HTTP_BYTES));
                JSONObject refreshed = AccountStore.buildCodexAuth(
                    tokenField(json, "id_token"),
                    tokenField(json, "access_token"),
                    tokenField(json, "refresh_token"),
                    current.auth
                );
                host.validateAuth(refreshed);
                if (store.updateTokensIfMatching(current.id, currentAccess, refreshed)) {
                    if (check == null) automaticRefreshResult(new AccountStore.Entry(current.id, refreshed, false), false);
                    return refreshed;
                }
                return null;
            }
        }
    }

    private void cancelInternal(boolean emit) {
        Attempt prior;
        synchronized (stateLock) {
            prior = active;
            active = null;
            stateLock.notifyAll();
            currentUrl = "";
            if (emit) {
                view = makeView("cancelled", prior == null ? "" : prior.method,
                    prior != null && "check".equals(prior.method) ? "Account check cancelled." : "Sign-in cancelled.", false, "", "");
            }
        }
        if (prior != null) {
            prior.cancelled = true;
            closeQuietly(prior.serverSocket);
            Call call = prior.activeCall;
            if (call != null) call.cancel();
        }
        if (emit) {
            emitView(currentState(), false, false);
        }
    }

    private void runBrowser(Attempt attempt) {
        ServerSocket server = null;
        try {
            server = new ServerSocket();
            server.setReuseAddress(true);
            server.bind(new InetSocketAddress(InetAddress.getByName("127.0.0.1"), callbackPort));
            server.setSoTimeout(1000);
            attempt.serverSocket = server;
            if (!isCurrent(attempt)) return;

            int port = server.getLocalPort();
            String redirectUri = "http://127.0.0.1:" + port + "/auth/callback";
            String codeVerifier = randomBase64Url(64);
            String codeChallenge = base64Url(MessageDigest.getInstance("SHA-256")
                .digest(codeVerifier.getBytes(StandardCharsets.US_ASCII)));
            String expectedState = randomBase64Url(32);

            String authUrl = issuer + "/oauth/authorize"
                + "?response_type=code"
                + "&client_id=" + urlEncode(CLIENT_ID)
                + "&redirect_uri=" + urlEncode(redirectUri)
                + "&code_challenge=" + urlEncode(codeChallenge)
                + "&code_challenge_method=S256"
                + "&state=" + urlEncode(expectedState)
                + "&scope=" + SCOPE_ENCODED
                + "&id_token_add_organizations=true"
                + "&codex_cli_simplified_flow=true"
                + "&originator=collie";

            String message = "Complete sign-in in your browser. Your current account stays selected.";
            updateWaiting(attempt, authUrl, "", message);
            if (isCurrent(attempt) && !host.openUrl(authUrl) && isCurrent(attempt)) {
                updateWaiting(attempt, authUrl, "",
                    "Open the sign-in page below to continue. Your current account stays selected.");
            }

            while (isCurrent(attempt) && SystemClock.elapsedRealtime() < attempt.deadline) {
                Socket client;
                try {
                    client = server.accept();
                } catch (SocketTimeoutException timeout) {
                    continue;
                }
                try {
                    if (handleCallback(attempt, client, redirectUri, expectedState, codeVerifier)) {
                        return;
                    }
                } finally {
                    closeQuietly(client);
                }
            }
            if (isCurrent(attempt)) {
                failAttempt(attempt, "Sign-in timed out. Try again or use device code.");
            }
        } catch (IOException bindError) {
            if (isCurrent(attempt)) {
                if (attempt.serverSocket == null) {
                    failAttempt(attempt, "Browser callback port is unavailable. Finish the other login or use device code.");
                } else {
                    failAttempt(attempt, "Sign-in failed. Try again or use device code.");
                }
            }
        } catch (Exception error) {
            if (isCurrent(attempt)) {
                failAttempt(attempt, "Sign-in failed. Try again or use device code.");
            }
        } finally {
            closeQuietly(server);
            attempt.serverSocket = null;
        }
    }

    private boolean handleCallback(Attempt attempt, Socket client, String redirectUri,
                                   String expectedState, String codeVerifier) {
        try {
            client.setSoTimeout(5000);
            InputStream in = client.getInputStream();
            String requestLine = readRequestLineAndHeaders(in);
            if (requestLine == null) {
                sendHttp(client, 400, "Bad Request", htmlPage("Invalid request", "Return to Collie and try again."));
                return false;
            }
            String[] parts = requestLine.split(" ");
            if (parts.length < 2) {
                sendHttp(client, 400, "Bad Request", htmlPage("Invalid request", "Return to Collie and try again."));
                return false;
            }
            String method = parts[0];
            String target = parts[1];
            int queryIndex = target.indexOf('?');
            String path = queryIndex >= 0 ? target.substring(0, queryIndex) : target;
            String query = queryIndex >= 0 ? target.substring(queryIndex + 1) : "";

            if (!"/auth/callback".equals(path)) {
                sendHttp(client, 404, "Not Found", htmlPage("Not found", "Return to Collie to finish signing in."));
                return false;
            }
            if (!"GET".equals(method)) {
                sendHttp(client, 405, "Method Not Allowed", htmlPage("Unsupported method", "Return to Collie and try again."));
                return false;
            }

            Map<String, String> params = parseQuery(query);
            String state = params.get("state");
            if (state == null || !MessageDigest.isEqual(
                    expectedState.getBytes(StandardCharsets.UTF_8),
                    state.getBytes(StandardCharsets.UTF_8))) {
                sendHttp(client, 400, "Bad Request", htmlPage("Sign-in state mismatch", "Return to Collie and try again."));
                return false;
            }
            if (params.containsKey("error")) {
                sendHttp(client, 400, "Bad Request", htmlPage("Sign-in was not completed", "Return to Collie to retry or use device code."));
                if (isCurrent(attempt)) {
                    failAttempt(attempt, "Sign-in was not completed. Try again or use device code.");
                }
                return true;
            }
            String code = params.get("code");
            if (code == null || code.isEmpty()) {
                sendHttp(client, 400, "Bad Request", htmlPage("Missing authorization code", "Return to Collie and try again."));
                if (isCurrent(attempt)) {
                    failAttempt(attempt, "OpenAI did not return an authorization code.");
                }
                return true;
            }
            exchangeAndStore(attempt, code, redirectUri, codeVerifier, client);
            return true;
        } catch (IOException ignored) {
            return false;
        }
    }

    private void runDevice(Attempt attempt) {
        try {
            JSONObject startBody = new JSONObject().put("client_id", CLIENT_ID);
            Request startReq = new Request.Builder()
                .url(issuer + "/api/accounts/deviceauth/usercode")
                .post(RequestBody.create(JSON_TYPE, startBody.toString()))
                .header("Accept", "application/json")
                .build();
            String deviceAuthId;
            String userCode;
            int intervalSec;
            try (Response response = execute(attempt, startReq, 15000)) {
                if (!response.isSuccessful()) {
                    failAttempt(attempt, "Could not start device sign-in. Try browser sign-in instead.");
                    return;
                }
                JSONObject json = new JSONObject(readBounded(response.body(), MAX_HTTP_BYTES));
                deviceAuthId = json.optString("device_auth_id", "");
                userCode = json.optString("user_code", "");
                if (userCode.isEmpty()) userCode = json.optString("usercode", "");
                if (!isPrintableCode(deviceAuthId, 128) || !isPrintableCode(userCode, 64)) {
                    failAttempt(attempt, "OpenAI returned an invalid device sign-in code.");
                    return;
                }
                intervalSec = parseInterval(json.opt("interval"));
            }
            if (!isCurrent(attempt)) return;

            String verifyUrl = issuer + "/codex/device";
            updateWaiting(attempt, verifyUrl, userCode,
                "Enter this code on the sign-in page, then return to Collie to finish. Your current account stays selected.");

            String tokenUrl = issuer + "/api/accounts/deviceauth/token";
            String pollPayload = new JSONObject()
                .put("device_auth_id", deviceAuthId)
                .put("user_code", userCode)
                .toString();
            String redirectUri = issuer + "/deviceauth/callback";

            long delay = intervalSec * 1000L;
            while (awaitForeground(attempt, delay)) {
                delay = intervalSec * 1000L;
                Request pollReq = new Request.Builder()
                    .url(tokenUrl)
                    .post(RequestBody.create(JSON_TYPE, pollPayload))
                    .header("Accept", "application/json")
                    .build();
                try (Response response = execute(attempt, pollReq, 15000)) {
                    int status = response.code();
                    if (status == 403 || status == 404) {
                        continue;
                    }
                    if (status == 429 || status >= 500) {
                        delay += Math.min(15, intervalSec + 2) * 1000L;
                        continue;
                    }
                    if (status != 200) {
                        failAttempt(attempt, "Device sign-in was not completed. Try again or use browser sign-in.");
                        return;
                    }
                    JSONObject json = new JSONObject(readBounded(response.body(), MAX_HTTP_BYTES));
                    String authCode = tokenField(json, "authorization_code");
                    String codeVerifier = tokenField(json, "code_verifier");
                    if (authCode.isEmpty() || codeVerifier.isEmpty()) {
                        failAttempt(attempt, "OpenAI returned an incomplete device sign-in response.");
                        return;
                    }
                    exchangeAndStore(attempt, authCode, redirectUri, codeVerifier, null);
                    return;
                } catch (IOException networkError) {
                    if (!isCurrent(attempt)) return;
                    delay += Math.min(15, intervalSec + 2) * 1000L;
                }
            }
        } catch (Exception error) {
            if (isCurrent(attempt)) {
                failAttempt(attempt, "Device sign-in failed. Try browser sign-in instead.");
            }
        }
    }

    private void exchangeAndStore(Attempt attempt, String code, String redirectUri, String codeVerifier,
                                  Socket browser) {
        JSONObject finishing;
        synchronized (stateLock) {
            if (active != attempt || attempt.cancelled) return;
            currentUrl = "";
            attempt.browserAway = false;
            view = finishing = makeView("finishing", attempt.method, "Finishing sign-in…", true, "", "");
        }
        emitView(copyJson(finishing), false, false);
        if (browser != null) {
            // Samsung Internet can receive the loopback redirect while Android
            // blocks the background app's outbound connections. Don't make the
            // browser wait for a token request that needs Collie to be visible.
            closeQuietly(attempt.serverSocket);
            try {
                sendHttp(browser, 200, "OK", htmlPage("Return to Collie",
                    "Close this tab and return to Collie to finish signing in."));
            } catch (IOException gone) {
                // Closing the tab after the validated callback is fine.
            } finally {
                closeQuietly(browser);
            }
            if (!isCurrent(attempt)) return;
            try { host.bringToForeground(); }
            catch (RuntimeException unavailable) { /* The user can close the tab. */ }
        }
        if (!awaitForeground(attempt, 0)) return;
        try {
            exchange(attempt, code, redirectUri, codeVerifier);
        } catch (Exception error) {
            String category = error instanceof java.net.UnknownHostException ? "dns"
                : error instanceof javax.net.ssl.SSLException ? "tls"
                : error instanceof SocketTimeoutException ? "timeout" : "connection";
            loginFailure(attempt, category, "Couldn’t reach OpenAI to finish signing in. Check your connection and start a new sign-in.");
        }
    }

    // Only fixed stage names and numeric HTTP statuses go to logcat. Exception
    // messages, URLs, response bodies and credentials must never be logged.
    private void loginFailure(Attempt attempt, String stage, String message) {
        if (!isCurrent(attempt)) return;
        Log.w("CollieLogin", "method=" + attempt.method + " failure=" + stage);
        failAttempt(attempt, message);
    }

    private void exchange(Attempt attempt, String code, String redirectUri, String codeVerifier) throws Exception {
        String form = "grant_type=authorization_code"
            + "&client_id=" + urlEncode(CLIENT_ID)
            + "&code=" + urlEncode(code)
            + "&redirect_uri=" + urlEncode(redirectUri)
            + "&code_verifier=" + urlEncode(codeVerifier);
        Request request = new Request.Builder()
            .url(issuer + "/oauth/token")
            .post(RequestBody.create(FORM_TYPE, form))
            .header("Accept", "application/json")
            .build();
        JSONObject tokenResponse;
        try (Response response = execute(attempt, request, 15000)) {
            if (!response.isSuccessful()) {
                loginFailure(attempt, "token_http_" + response.code(),
                    "OpenAI couldn’t complete sign-in (HTTP " + response.code() + "). Start a new sign-in.");
                return;
            }
            try {
                tokenResponse = new JSONObject(readBounded(response.body(), MAX_HTTP_BYTES));
            } catch (JSONException invalid) {
                loginFailure(attempt, "response", "OpenAI returned an unreadable sign-in response. Try signing in again.");
                return;
            }
        }
        JSONObject auth;
        try {
            auth = AccountStore.buildCodexAuth(
                tokenField(tokenResponse, "id_token"), tokenField(tokenResponse, "access_token"),
                tokenField(tokenResponse, "refresh_token"), null);
        } catch (IOException invalid) {
            loginFailure(attempt, "account", "The sign-in response was missing valid ChatGPT account details. Try another sign-in method.");
            return;
        }
        try {
            host.validateAuth(auth);
        } catch (Exception invalid) {
            loginFailure(attempt, "validation", "Collie couldn’t validate this ChatGPT login. Try another sign-in method.");
            return;
        }

        AccountStore.AddResult added;
        JSONObject completedView;
        try {
            synchronized (stateLock) {
                if (active != attempt || attempt.cancelled) return;
                added = store.addOrUpdate(auth);
                String message;
                if (added.firstAccount) message = "Signed in. This account is now selected.";
                else if (added.updatedActive) message = "Login updated for the selected account.";
                else message = "Account added. Choose Use account to change the selected login.";
                active = null;
                currentUrl = "";
                completedView = makeView("completed", attempt.method, message, false, "", "");
                view = completedView;
            }
        } catch (IOException failure) {
            loginFailure(attempt, "storage", "Collie couldn’t save this account on the phone. Check available storage and saved accounts.");
            return;
        }
        emitView(copyJson(completedView), added.updatedActive, added.updatedActive);
    }

    private static String tokenField(JSONObject response, String name) {
        // Android optString can turn JSON null into the literal token "null".
        Object value = response.opt(name);
        return value instanceof String ? (String)value : "";
    }

    private Response execute(Attempt attempt, Request request, int timeoutMs) throws IOException {
        Call call = host.httpClient(timeoutMs).newCall(request);
        synchronized (stateLock) {
            if (active != attempt || attempt.cancelled) {
                throw new IOException("Sign-in cancelled.");
            }
            attempt.activeCall = call;
        }
        try {
            return call.execute();
        } finally {
            synchronized (stateLock) {
                if (attempt.activeCall == call) attempt.activeCall = null;
            }
        }
    }

    // Keep the one-time code only on the login thread. Repeated resumes wake
    // that same thread and cannot schedule a second exchange.
    private boolean awaitForeground(Attempt attempt, long delayMs) {
        long earliest = SystemClock.elapsedRealtime() + delayMs;
        synchronized (stateLock) {
            while (active == attempt && !attempt.cancelled) {
                long now = SystemClock.elapsedRealtime();
                if (now >= attempt.deadline) break;
                if (resumed && now >= earliest) return true;
                try {
                    stateLock.wait((resumed ? Math.min(attempt.deadline, earliest) : attempt.deadline) - now);
                } catch (InterruptedException interrupted) {
                    Thread.currentThread().interrupt();
                    break;
                }
            }
        }
        failAttempt(attempt, "Sign-in timed out. Start a new sign-in and return to Collie.");
        return false;
    }

    private boolean isCurrent(Attempt attempt) {
        synchronized (stateLock) {
            return active == attempt && !attempt.cancelled;
        }
    }

    private void updateWaiting(Attempt attempt, String url, String code, String message) {
        JSONObject next;
        synchronized (stateLock) {
            if (active != attempt || attempt.cancelled) return;
            currentUrl = url;
            next = makeView("waiting", attempt.method, message, true, url, code);
            view = next;
        }
        emitView(copyJson(next), false, false);
    }

    private void failAttempt(Attempt attempt, String message) {
        JSONObject next;
        synchronized (stateLock) {
            if (active != attempt || attempt.cancelled) return;
            active = null;
            currentUrl = "";
            next = makeView("error", attempt.method, message, false, "", "");
            view = next;
        }
        emitView(copyJson(next), false, false);
    }

    private void publishError(String method, String message) {
        JSONObject next;
        synchronized (stateLock) {
            currentUrl = "";
            next = makeView("error", method, message, false, "", "");
            view = next;
        }
        emitView(copyJson(next), false, false);
    }

    private void emitView(JSONObject loginView, boolean loginUpdated, boolean restored) {
        host.onStateChanged(loginView, loginUpdated, restored);
    }

    private static JSONObject makeView(String status, String method, String message,
                                       boolean running, String url, String code) {
        JSONObject obj = new JSONObject();
        try {
            obj.put("status", status);
            obj.put("method", method);
            obj.put("message", message);
            obj.put("running", running);
            if (!url.isEmpty()) obj.put("url", url);
            if (!code.isEmpty()) obj.put("code", code);
        } catch (JSONException ignored) {}
        return obj;
    }

    private static JSONObject copyJson(JSONObject obj) {
        try {
            return new JSONObject(obj.toString());
        } catch (JSONException ignored) {
            return new JSONObject();
        }
    }

    private static int parseInterval(Object raw) {
        int seconds = 5;
        if (raw instanceof Number) {
            seconds = ((Number) raw).intValue();
        } else if (raw instanceof String) {
            try { seconds = Integer.parseInt(((String) raw).trim()); }
            catch (NumberFormatException ignored) {}
        }
        if (seconds < 1) return 1;
        if (seconds > 60) return 60;
        return seconds;
    }

    private static boolean isPrintableCode(String value, int maxLen) {
        if (value == null || value.isEmpty() || value.length() > maxLen) return false;
        for (int i = 0; i < value.length(); i++) {
            char c = value.charAt(i);
            if (c < 33 || c > 126) return false;
        }
        return true;
    }

    private static String readRequestLineAndHeaders(InputStream in) throws IOException {
        BufferedReader reader = new BufferedReader(new InputStreamReader(in, StandardCharsets.US_ASCII));
        String requestLine = reader.readLine();
        if (requestLine == null || requestLine.isEmpty()) return null;
        int total = requestLine.length();
        if (total > MAX_HEADER_BYTES) return null;
        String line;
        while ((line = reader.readLine()) != null && !line.isEmpty()) {
            total += line.length() + 2;
            if (total > MAX_HEADER_BYTES) return null;
        }
        return requestLine;
    }

    private static Map<String, String> parseQuery(String query) {
        Map<String, String> out = new HashMap<>();
        if (query == null || query.isEmpty()) return out;
        String[] pairs = query.split("&");
        for (String pair : pairs) {
            int eq = pair.indexOf('=');
            if (eq < 0) continue;
            try {
                String k = URLDecoder.decode(pair.substring(0, eq), "UTF-8");
                String v = URLDecoder.decode(pair.substring(eq + 1), "UTF-8");
                out.put(k, v);
            } catch (Exception ignored) {}
        }
        return out;
    }

    private static void sendHttp(Socket client, int status, String reason, String body) throws IOException {
        byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
        String header = "HTTP/1.1 " + status + " " + reason + "\r\n"
            + "Content-Type: text/html; charset=utf-8\r\n"
            + "Cache-Control: no-store\r\nReferrer-Policy: no-referrer\r\n"
            + "Content-Length: " + bytes.length + "\r\n"
            + "Connection: close\r\n\r\n";
        OutputStream out = client.getOutputStream();
        out.write(header.getBytes(StandardCharsets.US_ASCII));
        out.write(bytes);
        out.flush();
    }

    private static String htmlPage(String title, String body) {
        return "<!doctype html><html><head><meta charset=\"utf-8\">"
            + "<meta name=\"viewport\" content=\"width=device-width,initial-scale=1\">"
            + "<title>" + title + "</title>"
            + "<style>body{font-family:sans-serif;background:#10151a;color:#edf2ed;"
            + "display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0;padding:24px;}"
            + "main{background:#191f25;border:1px solid #2c353b;border-radius:16px;padding:24px;max-width:420px;}"
            + "h1{font-size:20px;margin:0 0 8px;color:#c5e3ae;}p{font-size:15px;margin:0;color:#c4cecf;line-height:1.4;}</style>"
            + "</head><body><main><h1>" + title + "</h1><p>" + body + "</p></main></body></html>";
    }

    private static String readBounded(ResponseBody body, int limit) throws IOException {
        if (body == null) throw new IOException("Empty response from OpenAI.");
        try (InputStream in = body.byteStream(); ByteArrayOutputStream out = new ByteArrayOutputStream()) {
            byte[] buf = new byte[4096];
            int n;
            while ((n = in.read(buf)) != -1) {
                if (out.size() + n > limit) throw new IOException("OpenAI response exceeds size limit.");
                out.write(buf, 0, n);
            }
            return new String(out.toByteArray(), StandardCharsets.UTF_8);
        }
    }

    private static String urlEncode(String value) throws IOException {
        return URLEncoder.encode(value, "UTF-8");
    }

    private static String randomBase64Url(int numBytes) {
        byte[] bytes = new byte[numBytes];
        RANDOM.nextBytes(bytes);
        return base64Url(bytes);
    }

    private static String base64Url(byte[] bytes) {
        return Base64.getUrlEncoder().withoutPadding().encodeToString(bytes);
    }

    private static String trimTrailingSlash(String value) {
        int end = value.length();
        while (end > 0 && value.charAt(end - 1) == '/') end--;
        return value.substring(0, end);
    }

    private static void closeQuietly(AutoCloseable c) {
        if (c == null) return;
        try { c.close(); } catch (Exception ignored) {}
    }
}
