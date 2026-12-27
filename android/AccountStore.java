package org.flexscript.collie;

import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.SecureRandom;
import java.time.Instant;
import java.util.Base64;
import java.util.HashSet;
import java.util.Locale;
import java.util.Set;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

/** App-private multi-account Codex credential store. Keeps legacy auth.json synced. */
final class AccountStore {
    static final String LEGACY_ID = "legacy";
    static final int MAX_ACCOUNTS = 32;
    private static final int MAX_FILE_BYTES = 1048576;
    private static final SecureRandom RANDOM = new SecureRandom();

    static final class Entry {
        final String id;
        final JSONObject auth;
        final boolean external;

        Entry(String id, JSONObject auth, boolean external) {
            this.id = id;
            this.auth = auth;
            this.external = external;
        }

        boolean canRefresh() {
            return !external && !refreshToken(auth).isEmpty();
        }

        boolean expired() {
            long expiry = accessExpirySeconds(auth);
            return expiry > 0 && expiry <= System.currentTimeMillis() / 1000L;
        }

        boolean needsSignIn() {
            return expired() && !canRefresh();
        }

        JSONObject display() {
            JSONObject row = details(auth);
            try {
                row.put("id", id);
                row.put("imported", external);
                row.put("can_refresh", canRefresh());
            } catch (JSONException impossible) { throw new IllegalStateException(impossible); }
            return row;
        }
    }

    static final class AddResult {
        final String id;
        final boolean updatedActive;
        final boolean firstAccount;

        AddResult(String id, boolean updatedActive, boolean firstAccount) {
            this.id = id;
            this.updatedActive = updatedActive;
            this.firstAccount = firstAccount;
        }
    }

    private final File credentialsDir;
    private final File accountsDir;
    private final File accountsFile;
    private final File legacyFile;

    AccountStore(MainActivity host) {
        this(new File(host.getFilesDir(), "credentials"));
    }

    AccountStore(File credentialsDir) {
        this.credentialsDir = credentialsDir;
        this.accountsDir = new File(credentialsDir, "accounts");
        this.accountsFile = new File(credentialsDir, "accounts.json");
        this.legacyFile = new File(credentialsDir, "auth.json");
    }

    synchronized boolean hasAuthentication() {
        Entry entry = activeEntryLocked();
        return entry != null && entry.auth != null;
    }

    synchronized Entry activeEntry() {
        return activeEntryLocked();
    }

    synchronized JSONObject activeDetails() {
        Entry entry = activeEntryLocked();
        if (entry == null || entry.auth == null) return new JSONObject();
        return entry.display();
    }

    synchronized JSONArray displayList() {
        JSONArray out = new JSONArray();
        if (!accountsFile.isFile()) {
            JSONObject auth = readJsonSafe(legacyFile);
            if (auth != null) {
                try {
                    JSONObject row = new Entry(LEGACY_ID, auth, true).display();
                    row.put("active", true);
                    row.put("available", true);
                    out.put(row);
                } catch (JSONException ignored) {}
            }
            return out;
        }
        JSONObject registry = readRegistryOrEmpty();
        String active = registry.optString("active", "");
        JSONArray entries = registry.optJSONArray("entries");
        if (entries == null) return out;
        for (int i = 0; i < entries.length(); i++) {
            JSONObject item = entries.optJSONObject(i);
            if (item == null) continue;
            String id = item.optString("id", "");
            String expectedKey = item.optString("key", "");
            if (!isValidHex(id, 32) || !isValidHex(expectedKey, 64)) continue;
            JSONObject auth = readJsonSafe(accountFile(id));
            String actualKey = auth == null ? "" : identityKey(auth);
            boolean available = auth != null && expectedKey.equals(actualKey);
            JSONObject row = available ? new Entry(id, auth, item.optBoolean("external")).display() : new JSONObject();
            try {
                row.put("id", id);
                row.put("active", id.equals(active));
                row.put("available", available);
                out.put(row);
            } catch (JSONException ignored) {}
        }
        return out;
    }

    synchronized AddResult addOrUpdate(JSONObject auth) throws IOException {
        return addOrUpdate(auth, false);
    }

    // Imported files can be shared with a desktop client. Only logins obtained
    // by this phone are known to own their rotating refresh token.
    synchronized AddResult addOrUpdate(JSONObject auth, boolean imported) throws IOException {
        String key = identityKey(auth);
        if (key.isEmpty()) throw new IOException("Login is missing a valid ChatGPT access token or account ID.");
        String authText = serializeAuth(auth);

        boolean registryExisted = accountsFile.isFile();
        JSONObject registry = registryExisted ? readRegistryStrict() : emptyRegistry();
        boolean hadActive = !registry.optString("active", "").isEmpty();

        if (!registryExisted) {
            JSONObject existingLegacy = readJsonSafe(legacyFile);
            if (existingLegacy != null) {
                String legacyKey = identityKey(existingLegacy);
                if (!legacyKey.isEmpty()) {
                    putEntryLocked(registry, legacyKey, existingLegacy);
                    hadActive = true;
                }
            }
        }

        boolean firstAccount = !hadActive;
        String activeBefore = registry.optString("active", "");
        JSONObject existing = findEntryByKey(registry, key);
        String id;
        boolean updatedActive;
        if (existing != null) {
            id = existing.optString("id", "");
            try { existing.put("external", imported); } catch (JSONException e) { throw new IOException(e); }
            atomicWrite(accountFile(id), authText);
            updatedActive = id.equals(activeBefore) || firstAccount;
            if (firstAccount) {
                putActiveLocked(registry, id);
            }
        } else {
            JSONArray entries = registry.optJSONArray("entries");
            if (entries == null) {
                entries = new JSONArray();
                try { registry.put("entries", entries); } catch (JSONException e) { throw new IOException(e); }
            }
            if (entries.length() >= MAX_ACCOUNTS) throw new IOException("Up to 32 accounts can be saved.");
            id = randomHex(16);
            atomicWrite(accountFile(id), authText);
            try {
                entries.put(new JSONObject().put("id", id).put("key", key).put("external", imported));
            } catch (JSONException e) {
                throw new IOException(e);
            }
            if (firstAccount) {
                putActiveLocked(registry, id);
            }
            updatedActive = firstAccount;
        }
        syncLegacyLocked(registry);
        saveRegistryLocked(registry);
        return new AddResult(id, updatedActive, firstAccount);
    }

    synchronized boolean select(String id) throws IOException {
        if (id == null || id.isEmpty()) return false;
        if (!accountsFile.isFile()) {
            return LEGACY_ID.equals(id) && readJsonSafe(legacyFile) != null;
        }
        JSONObject registry = readRegistryStrict();
        JSONObject entry = findEntryById(registry, id);
        if (entry == null) return false;
        JSONObject auth = readJsonSafe(accountFile(id));
        if (auth == null || !entry.optString("key", "").equals(identityKey(auth))) {
            throw new IOException("Saved login does not match this account; sign in again.");
        }
        putActiveLocked(registry, id);
        syncLegacyLocked(registry);
        saveRegistryLocked(registry);
        return true;
    }

    synchronized boolean remove(String id) throws IOException {
        if (id == null || id.isEmpty()) return false;
        if (!accountsFile.isFile()) {
            if (!LEGACY_ID.equals(id)) return false;
            return !legacyFile.exists() || legacyFile.delete();
        }
        JSONObject registry = readRegistryStrict();
        JSONArray entries = registry.optJSONArray("entries");
        if (entries == null) return false;
        JSONArray next = new JSONArray();
        boolean removed = false;
        for (int i = 0; i < entries.length(); i++) {
            JSONObject item = entries.optJSONObject(i);
            if (item == null) continue;
            if (id.equals(item.optString("id", ""))) {
                removed = true;
            } else {
                next.put(item);
            }
        }
        if (!removed) return false;
        File stored = accountFile(id);
        if (stored.exists() && !stored.delete()) {
            throw new IOException("Cannot remove saved account file.");
        }
        String active = registry.optString("active", "");
        if (id.equals(active)) {
            active = next.length() > 0 ? next.optJSONObject(0).optString("id", "") : "";
        }
        try {
            registry.put("entries", next);
            registry.put("active", active);
        } catch (JSONException e) {
            throw new IOException(e);
        }
        syncLegacyLocked(registry);
        saveRegistryLocked(registry);
        return true;
    }

    synchronized boolean updateTokensIfMatching(String id, String expectedAccessToken, JSONObject refreshedAuth)
            throws IOException {
        if (id == null || expectedAccessToken == null || refreshedAuth == null) return false;
        String newKey = identityKey(refreshedAuth);
        if (newKey.isEmpty()) return false;
        String text = serializeAuth(refreshedAuth);

        if (LEGACY_ID.equals(id)) {
            if (accountsFile.isFile()) return false;
            JSONObject current = readJsonSafe(legacyFile);
            if (current == null || !expectedAccessToken.equals(accessToken(current))) return false;
            if (!newKey.equals(identityKey(current))) return false;
            atomicWrite(legacyFile, text);
            return true;
        }
        if (!accountsFile.isFile()) return false;
        JSONObject registry = readRegistryStrict();
        JSONObject entry = findEntryById(registry, id);
        if (entry == null || entry.optBoolean("external") || !entry.optString("key", "").equals(newKey)) return false;
        JSONObject current = readJsonSafe(accountFile(id));
        if (current == null || !expectedAccessToken.equals(accessToken(current))) return false;
        atomicWrite(accountFile(id), text);
        if (id.equals(registry.optString("active", ""))) {
            syncLegacyLocked(registry);
            saveRegistryLocked(registry);
        }
        return true;
    }

    static String accessToken(JSONObject auth) {
        if (auth == null) return "";
        JSONObject tokens = auth.optJSONObject("tokens");
        if (tokens == null) return "";
        return tokens.optString("access_token", "");
    }

    static String refreshToken(JSONObject auth) {
        if (auth == null) return "";
        JSONObject tokens = auth.optJSONObject("tokens");
        Object value = tokens == null ? null : tokens.opt("refresh_token");
        return value instanceof String ? ((String)value).trim() : "";
    }

    static long accessExpirySeconds(JSONObject auth) {
        String token = accessToken(auth);
        if (token.isEmpty()) return 0;
        JSONObject claims = decodeJwtPayload(token);
        long exp = claims.optLong("exp", 0);
        return exp > 0 ? exp : 0;
    }

    static JSONObject buildCodexAuth(String idToken, String accessToken, String refreshToken, JSONObject previous)
            throws IOException {
        JSONObject prevTokens = previous == null ? null : previous.optJSONObject("tokens");
        String resolvedId = nonEmpty(idToken, prevTokens == null ? "" : prevTokens.optString("id_token", ""));
        String resolvedAccess = nonEmpty(accessToken, "");
        String resolvedRefresh = nonEmpty(refreshToken, prevTokens == null ? "" : prevTokens.optString("refresh_token", ""));

        String accountId = claimAccountId(resolvedId);
        if (accountId.isEmpty()) accountId = claimAccountId(resolvedAccess);
        if (accountId.isEmpty() && prevTokens != null) accountId = prevTokens.optString("account_id", "");

        if (!isTokenFieldValid(resolvedAccess, 65536) || !isTokenFieldValid(accountId, 256)) {
            throw new IOException("OpenAI response is missing a valid ChatGPT access token or account ID.");
        }
        try {
            JSONObject tokens = new JSONObject();
            if (!resolvedId.isEmpty()) tokens.put("id_token", resolvedId);
            tokens.put("access_token", resolvedAccess);
            if (!resolvedRefresh.isEmpty()) tokens.put("refresh_token", resolvedRefresh);
            tokens.put("account_id", accountId);

            JSONObject auth = new JSONObject();
            auth.put("auth_mode", "chatgpt");
            auth.put("OPENAI_API_KEY", JSONObject.NULL);
            auth.put("tokens", tokens);
            auth.put("last_refresh", Instant.now().toString());
            return auth;
        } catch (JSONException e) {
            throw new IOException(e);
        }
    }

    static JSONObject decodeJwtPayload(String token) {
        if (token == null || token.isEmpty() || token.length() > 65536) return new JSONObject();
        int first = token.indexOf('.');
        if (first < 0) return new JSONObject();
        int second = token.indexOf('.', first + 1);
        if (second < 0 || token.indexOf('.', second + 1) >= 0) return new JSONObject();
        String segment = token.substring(first + 1, second);
        if (segment.isEmpty()) return new JSONObject();
        int rem = segment.length() % 4;
        if (rem == 2) segment += "==";
        else if (rem == 3) segment += "=";
        else if (rem == 1) return new JSONObject();
        try {
            byte[] decoded = Base64.getUrlDecoder().decode(segment);
            return new JSONObject(new String(decoded, StandardCharsets.UTF_8));
        } catch (RuntimeException | JSONException ignored) {
            return new JSONObject();
        }
    }

    static JSONObject details(JSONObject auth) {
        JSONObject out = new JSONObject();
        if (auth == null) return out;
        String mode = auth.isNull("auth_mode") ? "" : auth.optString("auth_mode", "");
        if (!mode.isEmpty() && !"chatgpt".equals(mode)) return out;
        JSONObject tokens = auth.optJSONObject("tokens");
        if (tokens == null) return out;
        String access = tokens.optString("access_token", "");
        if (access.isEmpty()) return out;
        String idToken = tokens.optString("id_token", "");

        JSONObject accessClaims = decodeJwtPayload(access);
        JSONObject idClaims = decodeJwtPayload(idToken);
        JSONObject profile = accessClaims.optJSONObject("https://api.openai.com/profile");

        String name = cleanText(profile == null ? null : profile.opt("name"), 160);
        if (name.isEmpty()) name = cleanText(idClaims.opt("name"), 160);
        String email = cleanText(profile == null ? null : profile.opt("email"), 254);
        if (email.isEmpty()) email = cleanText(idClaims.opt("email"), 254);
        String accountId = cleanText(tokens.opt("account_id"), 256);

        try {
            // Only display metadata crosses into the UI. The ID token can
            // expire at a different time from the token used for requests.
            long expiry = accessClaims.optLong("exp", 0);
            if (expiry > 0 && expiry <= 253402300799L) out.put("expires_at", expiry);
            if (!name.isEmpty()) out.put("name", name);
            if (!email.isEmpty()) out.put("email", email);
            if (!accountId.isEmpty()) out.put("account_id", accountId);
            JSONObject[] sources = new JSONObject[]{accessClaims, idClaims};
            for (JSONObject claims : sources) {
                JSONObject extra = claims.optJSONObject("https://api.openai.com/auth");
                if (extra != null && accountId.equals(extra.optString("chatgpt_account_id", ""))) {
                    String plan = cleanText(extra.opt("chatgpt_plan_type"), 64);
                    if (!plan.isEmpty()) {
                        out.put("plan", titleCasePlan(plan));
                        break;
                    }
                }
            }
        } catch (JSONException ignored) {}
        return out;
    }

    static String identityKey(JSONObject auth) {
        if (auth == null) return "";
        String mode = auth.isNull("auth_mode") ? "" : auth.optString("auth_mode", "");
        if (!mode.isEmpty() && !"chatgpt".equals(mode)) return "";
        JSONObject tokens = auth.optJSONObject("tokens");
        if (tokens == null) return "";
        String account = tokens.optString("account_id", "");
        String token = tokens.optString("access_token", "");
        if (!isTokenFieldValid(account, 256) || !isTokenFieldValid(token, 65536)) return "";

        JSONObject accessClaims = decodeJwtPayload(token);
        JSONObject idClaims = decodeJwtPayload(tokens.optString("id_token", ""));
        JSONObject authExtra = accessClaims.optJSONObject("https://api.openai.com/auth");
        String user = authExtra == null ? "" : authExtra.optString("chatgpt_user_id", "");
        if (user.isEmpty()) user = accessClaims.optString("sub", "");
        if (user.isEmpty()) user = idClaims.optString("sub", "");
        if (user.isEmpty()) user = details(auth).optString("email", "").toLowerCase(Locale.ROOT);
        if (user.isEmpty()) user = sha256Hex(token.getBytes(StandardCharsets.UTF_8));

        ByteArrayOutputStream raw = new ByteArrayOutputStream();
        byte[] a = account.getBytes(StandardCharsets.UTF_8);
        byte[] u = user.getBytes(StandardCharsets.UTF_8);
        raw.write(a, 0, a.length);
        raw.write(0);
        raw.write(u, 0, u.length);
        return sha256Hex(raw.toByteArray());
    }

    private Entry activeEntryLocked() {
        if (!accountsFile.isFile()) {
            JSONObject auth = readJsonSafe(legacyFile);
            return auth == null ? null : new Entry(LEGACY_ID, auth, true);
        }
        JSONObject registry = readRegistryOrEmpty();
        String syncedSha = registry.optString("synced_sha256", "");
        if (legacyFile.isFile()) {
            byte[] legacyBytes = readBytesSafe(legacyFile);
            if (legacyBytes != null) {
                String legacySha = sha256Hex(legacyBytes);
                if (!legacySha.equals(syncedSha)) {
                    try {
                        JSONObject external = new JSONObject(new String(legacyBytes, StandardCharsets.UTF_8));
                        return new Entry(LEGACY_ID, external, true);
                    } catch (JSONException ignored) {}
                }
            }
        }
        String active = registry.optString("active", "");
        if (!isValidHex(active, 32)) return null;
        JSONObject auth = readJsonSafe(accountFile(active));
        JSONObject entry = findEntryById(registry, active);
        if (auth == null || entry == null || !entry.optString("key", "").equals(identityKey(auth))) return null;
        return new Entry(active, auth, entry.optBoolean("external"));
    }

    private void putEntryLocked(JSONObject registry, String key, JSONObject auth) throws IOException {
        String id = randomHex(16);
        atomicWrite(accountFile(id), serializeAuth(auth));
        try {
            JSONArray entries = registry.optJSONArray("entries");
            if (entries == null) {
                entries = new JSONArray();
                registry.put("entries", entries);
            }
            entries.put(new JSONObject().put("id", id).put("key", key).put("external", true));
            registry.put("active", id);
        } catch (JSONException e) {
            throw new IOException(e);
        }
    }

    private void putActiveLocked(JSONObject registry, String id) throws IOException {
        try { registry.put("active", id); } catch (JSONException e) { throw new IOException(e); }
    }

    private void syncLegacyLocked(JSONObject registry) throws IOException {
        String active = registry.optString("active", "");
        if (active.isEmpty()) {
            if (legacyFile.exists() && !legacyFile.delete()) {
                throw new IOException("Cannot remove active credential mirror.");
            }
            try { registry.put("synced_sha256", ""); } catch (JSONException e) { throw new IOException(e); }
            return;
        }
        byte[] bytes = readBytesSafe(accountFile(active));
        if (bytes == null) {
            try { registry.put("synced_sha256", ""); } catch (JSONException e) { throw new IOException(e); }
            return;
        }
        String text = new String(bytes, StandardCharsets.UTF_8);
        atomicWrite(legacyFile, text);
        try {
            registry.put("synced_sha256", sha256Hex(bytes));
        } catch (JSONException e) {
            throw new IOException(e);
        }
    }

    private void saveRegistryLocked(JSONObject registry) throws IOException {
        atomicWrite(accountsFile, registry.toString());
    }

    private File accountFile(String id) {
        return new File(accountsDir, id + ".json");
    }

    private JSONObject emptyRegistry() {
        JSONObject obj = new JSONObject();
        try {
            obj.put("active", "");
            obj.put("synced_sha256", "");
            obj.put("entries", new JSONArray());
        } catch (JSONException ignored) {}
        return obj;
    }

    private JSONObject readRegistryOrEmpty() {
        try {
            return readRegistryStrict();
        } catch (IOException ignored) {
            return emptyRegistry();
        }
    }

    private JSONObject readRegistryStrict() throws IOException {
        JSONObject registry = readJsonSafe(accountsFile);
        if (registry == null) throw new IOException("Invalid saved account registry.");
        JSONArray entries = registry.optJSONArray("entries");
        if (entries == null || entries.length() > MAX_ACCOUNTS) {
            throw new IOException("Invalid saved account registry.");
        }
        Set<String> ids = new HashSet<>();
        Set<String> keys = new HashSet<>();
        for (int i = 0; i < entries.length(); i++) {
            JSONObject item = entries.optJSONObject(i);
            if (item == null) throw new IOException("Invalid saved account entry.");
            String id = item.optString("id", "");
            String key = item.optString("key", "");
            if (!isValidHex(id, 32) || !isValidHex(key, 64) || !ids.add(id) || !keys.add(key)) {
                throw new IOException("Invalid saved account entry.");
            }
        }
        String active = registry.optString("active", "");
        if ((entries.length() > 0 && !ids.contains(active)) || (entries.length() == 0 && !active.isEmpty())) {
            throw new IOException("The selected account is missing from the registry.");
        }
        return registry;
    }

    private static JSONObject findEntryByKey(JSONObject registry, String key) {
        JSONArray entries = registry.optJSONArray("entries");
        if (entries == null) return null;
        for (int i = 0; i < entries.length(); i++) {
            JSONObject item = entries.optJSONObject(i);
            if (item != null && key.equals(item.optString("key", ""))) return item;
        }
        return null;
    }

    private static JSONObject findEntryById(JSONObject registry, String id) {
        JSONArray entries = registry.optJSONArray("entries");
        if (entries == null) return null;
        for (int i = 0; i < entries.length(); i++) {
            JSONObject item = entries.optJSONObject(i);
            if (item != null && id.equals(item.optString("id", ""))) return item;
        }
        return null;
    }

    private static String serializeAuth(JSONObject auth) throws IOException {
        try {
            return auth.toString(2);
        } catch (JSONException e) {
            throw new IOException(e);
        }
    }

    private static String claimAccountId(String jwt) {
        if (jwt == null || jwt.isEmpty()) return "";
        JSONObject claims = decodeJwtPayload(jwt);
        JSONObject extra = claims.optJSONObject("https://api.openai.com/auth");
        if (extra == null) return "";
        return extra.optString("chatgpt_account_id", "");
    }

    private static String nonEmpty(String value, String fallback) {
        if (value != null && !value.isEmpty()) return value;
        return fallback == null ? "" : fallback;
    }

    private static String cleanText(Object value, int limit) {
        if (!(value instanceof String)) return "";
        String source = (String) value;
        if (source.length() > limit) return "";
        StringBuilder out = new StringBuilder(source.length());
        for (int i = 0; i < source.length(); i++) {
            char c = source.charAt(i);
            if (c >= 32 && c != 127) out.append(c);
        }
        return out.toString().trim();
    }

    private static String titleCasePlan(String plan) {
        char[] chars = plan.toCharArray();
        boolean capital = true;
        for (int i = 0; i < chars.length; i++) {
            char c = chars[i];
            if (c == '_') {
                chars[i] = ' ';
                capital = true;
            } else {
                if (capital && c >= 'a' && c <= 'z') chars[i] = (char) (c - 32);
                capital = chars[i] == ' ';
            }
        }
        return new String(chars);
    }

    private static boolean isTokenFieldValid(String value, int maxLen) {
        if (value == null || value.isEmpty() || value.length() > maxLen) return false;
        for (int i = 0; i < value.length(); i++) {
            char c = value.charAt(i);
            if (c < 33 || c > 126) return false;
        }
        return true;
    }

    private static boolean isValidHex(String value, int expectedLength) {
        if (value == null || value.length() != expectedLength) return false;
        for (int i = 0; i < value.length(); i++) {
            char c = value.charAt(i);
            boolean hex = (c >= '0' && c <= '9') || (c >= 'a' && c <= 'f');
            if (!hex) return false;
        }
        return true;
    }

    private static byte[] readBytesSafe(File file) {
        if (file == null || !file.isFile()) return null;
        try (InputStream in = new FileInputStream(file); ByteArrayOutputStream out = new ByteArrayOutputStream()) {
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) != -1) {
                if (out.size() + n > MAX_FILE_BYTES) return null;
                out.write(buf, 0, n);
            }
            return out.toByteArray();
        } catch (IOException ignored) {
            return null;
        }
    }

    private static JSONObject readJsonSafe(File file) {
        byte[] bytes = readBytesSafe(file);
        if (bytes == null) return null;
        try {
            return new JSONObject(new String(bytes, StandardCharsets.UTF_8));
        } catch (JSONException ignored) {
            return null;
        }
    }

    private static void ensurePrivateDir(File dir) throws IOException {
        if (!dir.isDirectory() && !dir.mkdirs()) {
            throw new IOException("Cannot create credential directory.");
        }
        dir.setReadable(false, false);
        dir.setWritable(false, false);
        dir.setExecutable(false, false);
        dir.setReadable(true, true);
        dir.setWritable(true, true);
        dir.setExecutable(true, true);
    }

    private static void atomicWrite(File target, String text) throws IOException {
        File parent = target.getParentFile();
        if (parent != null) ensurePrivateDir(parent);
        File temp = new File(parent, ".tmp-" + randomHex(8));
        byte[] data = text.getBytes(StandardCharsets.UTF_8);
        try {
            try (FileOutputStream out = new FileOutputStream(temp)) {
                temp.setReadable(false, false);
                temp.setWritable(false, false);
                temp.setReadable(true, true);
                temp.setWritable(true, true);
                out.write(data);
                out.getFD().sync();
            }
            if (!temp.renameTo(target)) {
                throw new IOException("Cannot save credential file.");
            }
        } catch (IOException e) {
            temp.delete();
            throw e;
        }
    }

    private static String randomHex(int numBytes) {
        byte[] bytes = new byte[numBytes];
        RANDOM.nextBytes(bytes);
        return toHex(bytes);
    }

    private static String sha256Hex(byte[] bytes) {
        try {
            return toHex(MessageDigest.getInstance("SHA-256").digest(bytes));
        } catch (Exception e) {
            throw new IllegalStateException(e);
        }
    }

    private static String toHex(byte[] bytes) {
        char[] digits = "0123456789abcdef".toCharArray();
        char[] out = new char[bytes.length * 2];
        for (int i = 0; i < bytes.length; i++) {
            int v = bytes[i] & 0xFF;
            out[i * 2] = digits[v >>> 4];
            out[i * 2 + 1] = digits[v & 0x0F];
        }
        return new String(out);
    }
}
