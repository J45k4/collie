package org.flexscript.collie;

import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.function.LongSupplier;
import org.json.*;

/** Shared by the foreground task and workers. A retry is scoped to one model
 * request, never to the turn, VM execution or permission effects around it. */
final class ModelAccounts {
    static final String GO = "opencode_go";
    private final AccountStore accounts;
    private final PairingFile key;
    private final LongSupplier seconds;
    private final HashMap<String, Long> limits = new HashMap<>();
    private volatile long goUntil;
    private volatile boolean rejected;

    ModelAccounts(AccountStore accounts, PairingFile key) {
        this(accounts, key, () -> System.currentTimeMillis() / 1000L);
    }

    ModelAccounts(AccountStore accounts, PairingFile key, LongSupplier seconds) {
        this.seconds = seconds;
        this.accounts = accounts;
        this.key = key;
        resetChoice();
    }

    boolean hasGo() { return key.exists(); }
    boolean usingGo() { return goUntil > now(); }
    private long now() { return seconds.getAsLong(); }

    JSONObject facts(JSONObject out) throws JSONException {
        return out.put("opencode_enabled", hasGo()).put("opencode_active", usingGo())
                  .put("opencode_rejected", rejected);
    }

    // Only the native credential dialog calls this. The UI model sees booleans.
    synchronized void saveKey(String value) throws Exception {
        if (!validKey(value)) throw new IOException("Enter a valid OpenCode Go key.");
        byte[] raw = value.getBytes(StandardCharsets.US_ASCII);
        try { key.save(raw); }
        finally { Arrays.fill(raw, (byte)0); }
        limits.remove(GO);
        rejected = false;
        resetChoice();
    }

    static boolean validKey(String text) {
        if (text == null || text.isEmpty() || text.length() > 4096) return false;
        for (int i = 0; i < text.length(); i++)
            if (text.charAt(i) < 33 || text.charAt(i) > 126) return false;
        return true;
    }

    synchronized void removeKey() throws Exception {
        key.forget();
        limits.remove(GO);
        rejected = false;
        goUntil = 0;
    }

    synchronized JSONObject goAuth() throws IOException {
        byte[] raw = null;
        try {
            raw = key.load(4096);
            if (raw != null) {
                String value = new String(raw, StandardCharsets.US_ASCII);
                if (validKey(value)) return new JSONObject().put("auth_mode", GO).put("key", value);
            }
        } catch (Exception ignored) {
            // Neither parse errors nor the decrypted credential belong in a chat.
        } finally {
            if (raw != null) Arrays.fill(raw, (byte)0);
        }
        throw new IOException("Cannot read the OpenCode Go key. Replace it in Accounts.");
    }

    private void resetChoice() {
        goUntil = hasGo() && accounts.activeEntry() == null && accounts.displayList().length() == 0
            ? Long.MAX_VALUE : 0;
    }

    synchronized void changed(String id) {
        if (id != null) limits.remove(id);
        resetChoice();
    }

    static final class Limit extends IOException {
        final long reset;
        boolean partial;
        Limit(String message, long reset) { super(message); this.reset = reset; }
    }

    static final class Route {
        final AccountStore.Entry entry;
        final boolean switched;
        Route(AccountStore.Entry entry, boolean switched) {
            this.entry = entry;
            this.switched = switched;
        }
        boolean go() { return entry == null; }
        String id() { return go() ? GO : entry.id; }
    }

    interface Send { JSONObject request(Route route) throws Exception; }

    static String summaryRoute(AccountStore.Entry entry) {
        String identity = entry == null ? "" : AccountStore.identityKey(entry.auth);
        return identity.isEmpty() ? "" : "phone:" + identity;
    }

    // A background follow-up cannot change the foreground selection or
    // retry through another login, even if the original runs out of quota.
    synchronized Route summaryAccount(String route) throws IOException {
        AccountStore.Entry active = accounts.activeEntry();
        if (active == null || usingGo() || until(active.id) > now() || !route.equals(summaryRoute(active)))
            throw new IOException("The original ChatGPT account is unavailable.");
        return new Route(active, false);
    }

    private long until(String id) { return limits.getOrDefault(id, 0L); }

    // Always use the actual attempted ID when recording a limit. A different
    // worker may have selected the next account while this request was in flight.
    synchronized void limited(String id, long reset) {
        long time = now();
        limits.put(id, reset > time ? reset : time + 300);
    }

    private synchronized Route next(HashSet<String> tried, boolean codexOnly) throws Exception {
        long time = now();
        boolean wasGo = goUntil > 0;
        synchronized (accounts) {
            AccountStore.Entry active = accounts.activeEntry();
            if (active != null && until(active.id) <= time && !tried.contains(active.id)) {
                goUntil = 0;
                return new Route(active, wasGo);
            }
            JSONArray rows = accounts.displayList();
            // Don't replace a missing/corrupt selected login or overwrite a
            // separately updated external auth.json while rotating accounts.
            if (active == null && rows.length() > 0) return null;
            long retry = active == null ? Long.MAX_VALUE : until(active.id);
            if (active != null && !AccountStore.LEGACY_ID.equals(active.id)) {
                int start = 0;
                while (start < rows.length() && !rows.getJSONObject(start).optBoolean("active")) start++;
                for (int i = 1; i < rows.length(); i++) {
                    JSONObject row = rows.getJSONObject((start + i) % rows.length());
                    String id = row.getString("id");
                    long expires = row.optLong("expires_at");
                    if (!row.optBoolean("available") || (expires > 0 && expires <= time)) continue;
                    if (until(id) > time) {
                        retry = Math.min(retry, until(id));
                        continue;
                    }
                    if (tried.contains(id) || !accounts.select(id)) continue;
                    AccountStore.Entry entry = accounts.activeEntry();
                    if (entry == null || !entry.id.equals(id)) return null;
                    goUntil = 0;
                    return new Route(entry, true);
                }
            }
            // Codex checkpoints and Terra's restricted decision format are provider-specific.
            if (codexOnly || !hasGo() || tried.contains(GO) || until(GO) > time) return null;
            goUntil = retry;
            return new Route(null, !wasGo);
        }
    }

    JSONObject run(PlatformTask job, boolean compact, boolean delegated, Send send) throws Exception {
        HashSet<String> tried = new HashSet<>();
        Limit last = null;
        for (;;) {
            job.check();
            Route route = next(tried, compact || delegated);
            if (route == null) {
                if (last != null) throw last;
                if (delegated) throw new IOException("Terra delegation needs an available ChatGPT account.");
                if (compact) throw new IOException("Context compaction needs an available ChatGPT account.");
                if (!accounts.hasAuthentication() && !hasGo()) throw new IOException("Sign in with ChatGPT before sending a message");
                throw new IOException("All available accounts are still at their usage limits. Try again later.");
            }
            tried.add(route.id());
            job.check();
            try {
                JSONObject result = send.request(route);
                if (route.go()) rejected = false;
                return result;
            } catch (Limit limit) {
                limited(route.id(), limit.reset);
                job.check();
                if (limit.partial) throw limit;
                job.socket.close();
                last = limit;
            }
        }
    }

    void rejectKey() { rejected = true; }
}
