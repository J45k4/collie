package org.flexscript.collie;

import android.content.res.AssetManager;
import android.util.AtomicFile;
import java.io.*;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.*;
import org.json.*;

/**
 * Layer-1 supervisor for Collie's self-modifiable Flexscript UI layer.
 * Owns stock source extraction, work/revision trees, cached .fui bytecode,
 * smoke-testing, crash-loop watchdog, trial mode, and Safe Boot fallback.
 */
final class SelfUiManager {
    interface Listener {
        void onUiRuntimeChanged();
    }

    private final MainActivity host;
    private final Listener listener;
    final File root, stockDir, workDir, revisionsDir, cacheDir, bootFile, customStateFile;

    private volatile ByteBuffer activeImage;
    private volatile int activeImageSize;
    private volatile boolean safeMode;
    private volatile boolean trialActive;
    private volatile String activeRev = "";
    private volatile String lastGoodRev = "";
    private volatile String pendingRev = "";
    private volatile String lastError = "";
    private volatile int bootAttempts;
    private volatile String previousRev = "";

    SelfUiManager(MainActivity host, Listener listener) {
        this.host = host;
        this.listener = listener;
        this.root = new File(host.getFilesDir(), "self");
        this.stockDir = new File(root, "stock");
        this.workDir = new File(root, "work");
        this.revisionsDir = new File(root, "revisions");
        this.cacheDir = new File(root, "cache");
        this.bootFile = new File(root, "boot.json");
        this.customStateFile = new File(root, "ui-state.json");
    }

    synchronized void beginBoot(boolean forceSafeMode) {
        root.mkdirs();
        revisionsDir.mkdirs();
        cacheDir.mkdirs();
        try {
            syncStockAssets();
            if (!new File(workDir, "entry.flex").isFile()) {
                copyDirectory(stockDir, workDir);
            } else {
                ensureSdkInWork();
            }
        } catch (Exception error) {
            android.util.Log.e("Collie", "SelfUi stock sync failed", error);
            safeMode = true;
            lastError = "Cannot initialize stock UI sources: " + MainActivity.safe(error);
            activeImage = null;
            activeImageSize = 0;
            return;
        }

        loadBootState();
        if (forceSafeMode) {
            safeMode = true;
            trialActive = false;
            bootAttempts = 0;
            lastError = "Safe Boot requested manually. Stock UI is active.";
            activeImage = null;
            activeImageSize = 0;
            saveBootState();
            return;
        }

        if (safeMode || activeRev.isEmpty()) {
            activeImage = null;
            activeImageSize = 0;
            return;
        }

        if (trialActive || bootAttempts >= 2) {
            String failed = activeRev;
            safeMode = true;
            trialActive = false;
            bootAttempts = 0;
            lastError = "Custom UI (" + failed + ") failed to boot cleanly; switched to Safe Boot stock UI.";
            activeImage = null;
            activeImageSize = 0;
            saveBootState();
            return;
        }

        bootAttempts++;
        saveBootState();
        if (!loadRevisionImage(activeRev)) {
            String failed = activeRev;
            safeMode = true;
            trialActive = false;
            bootAttempts = 0;
            lastError = "Custom UI bytecode (" + failed + ") could not be loaded; switched to Safe Boot stock UI.";
            activeImage = null;
            activeImageSize = 0;
            saveBootState();
        }
    }

    synchronized void markHealthy() {
        if (!safeMode && !trialActive && activeImage != null && bootAttempts > 0) {
            bootAttempts = 0;
            saveBootState();
        }
    }

    boolean usingCustomUi() {
        return !safeMode && activeImage != null && activeImageSize >= 64;
    }

    ByteBuffer activeImage() { return activeImage; }
    int activeImageSize() { return activeImageSize; }
    boolean isSafeMode() { return safeMode; }
    boolean isTrialActive() { return trialActive; }
    String activeRevision() { return activeRev; }
    String lastGoodRevision() { return lastGoodRev; }
    String lastError() { return lastError; }

    String modeName() {
        if (safeMode) return "safe_boot";
        if (trialActive && usingCustomUi()) return "trial";
        if (usingCustomUi()) return "custom";
        return "stock";
    }

    synchronized void enterSafeBoot(String reason) {
        activeImage = null;
        activeImageSize = 0;
        safeMode = true;
        trialActive = false;
        bootAttempts = 0;
        lastError = (reason == null || reason.isEmpty()) ? "Custom UI failed." : reason;
        saveBootState();
        if (listener != null) listener.onUiRuntimeChanged();
    }

    synchronized void keepTrial() {
        if (!trialActive) return;
        lastGoodRev = activeRev;
        pendingRev = "";
        previousRev = "";
        trialActive = false;
        bootAttempts = 0;
        lastError = "";
        saveBootState();
        if (listener != null) listener.onUiRuntimeChanged();
    }

    synchronized void revertTrial() {
        String target = !previousRev.isEmpty() ? previousRev : lastGoodRev;
        trialActive = false;
        pendingRev = "";
        previousRev = "";
        bootAttempts = 0;
        safeMode = false;
        lastError = "";
        activateOrStock(target);
        saveBootState();
        if (listener != null) listener.onUiRuntimeChanged();
    }

    synchronized void retryCustom() {
        if (activeRev.isEmpty()) {
            safeMode = false;
            lastError = "";
            saveBootState();
            if (listener != null) listener.onUiRuntimeChanged();
            return;
        }
        safeMode = false;
        trialActive = false;
        bootAttempts = 1;
        lastError = "";
        if (!loadRevisionImage(activeRev)) {
            safeMode = true;
            bootAttempts = 0;
            lastError = "Failed to load custom UI revision " + activeRev + ".";
            activeImage = null;
            activeImageSize = 0;
        }
        saveBootState();
        if (listener != null) listener.onUiRuntimeChanged();
    }

    synchronized JSONObject rollback() throws Exception {
        String target = (!lastGoodRev.isEmpty() && !lastGoodRev.equals(activeRev)) ? lastGoodRev : "";
        safeMode = false;
        trialActive = false;
        pendingRev = "";
        previousRev = "";
        bootAttempts = 0;
        lastError = "";
        activateOrStock(target);
        if (!activeRev.isEmpty()) {
            File revDir = new File(revisionsDir, activeRev);
            if (revDir.isDirectory()) copyDirectory(revDir, workDir);
        }
        saveBootState();
        if (listener != null) listener.onUiRuntimeChanged();
        return statusJson();
    }

    synchronized JSONObject resetToStock() throws Exception {
        copyDirectory(stockDir, workDir);
        activeImage = null;
        activeImageSize = 0;
        activeRev = "";
        lastGoodRev = "";
        pendingRev = "";
        previousRev = "";
        safeMode = false;
        trialActive = false;
        bootAttempts = 0;
        lastError = "";
        saveBootState();
        if (listener != null) listener.onUiRuntimeChanged();
        return statusJson();
    }

    synchronized JSONObject loadCustomState() {
        if (!customStateFile.isFile()) return new JSONObject();
        try {
            return new JSONObject(readUtf8(customStateFile, 262144));
        } catch (Exception ignored) {
            return new JSONObject();
        }
    }

    synchronized void saveCustomState(JSONObject custom) throws IOException {
        String text = custom == null ? "{}" : custom.toString();
        if (text.length() > 262144) throw new IOException("Custom UI state exceeds 256 KiB.");
        writeAtomic(customStateFile, text.getBytes(StandardCharsets.UTF_8));
    }

    private void activateOrStock(String rev) {
        if (rev != null && !rev.isEmpty() && loadRevisionImage(rev)) {
            activeRev = rev;
        } else {
            activeRev = "";
            activeImage = null;
            activeImageSize = 0;
        }
    }

    JSONObject statusJson() throws JSONException {
        return new JSONObject()
            .put("mode", modeName())
            .put("safe_mode", safeMode)
            .put("trial_active", trialActive)
            .put("active_rev", activeRev)
            .put("last_good_rev", lastGoodRev)
            .put("pending_rev", pendingRev)
            .put("boot_attempts", bootAttempts)
            .put("last_error", lastError);
    }

    /** Called synchronously by MainActivity.vmSelfUi for non-compiling operations. */
    byte[] handleBridge(byte[] requestBytes) {
        try {
            JSONObject req = new JSONObject(new String(requestBytes, StandardCharsets.UTF_8));
            String op = req.getString("op");
            JSONArray args = req.optJSONArray("args");
            if (args == null) args = new JSONArray();
            JSONObject reply = new JSONObject();
            switch (op) {
            case "self_ui_status":
                reply.put("value", statusJson().toString());
                break;
            case "self_ui_list": {
                String path = args.length() > 0 ? args.getString(0) : "";
                reply.put("entries", listWork(path));
                break;
            }
            case "self_ui_read": {
                if (args.length() != 3) throw new IOException("ui_self_read requires (path, offset, limit).");
                reply.put("value", readSlice(workDir, args.getString(0), args.getInt(1), args.getInt(2)));
                break;
            }
            case "self_ui_read_stock": {
                if (args.length() != 3) throw new IOException("ui_self_read_stock requires (path, offset, limit).");
                reply.put("value", readSlice(stockDir, args.getString(0), args.getInt(1), args.getInt(2)));
                break;
            }
            case "self_ui_write": {
                if (args.length() != 2) throw new IOException("ui_self_write requires (path, text).");
                writeWorkFile(args.getString(0), args.getString(1));
                reply.put("ok", true);
                break;
            }
            case "self_ui_replace": {
                if (args.length() != 3) throw new IOException("ui_self_replace requires (path, target, replacement).");
                replaceInWorkFile(args.getString(0), args.getString(1), args.getString(2));
                reply.put("ok", true);
                break;
            }
            case "self_ui_delete": {
                if (args.length() != 1) throw new IOException("ui_self_delete requires (path).");
                deleteWorkFile(args.getString(0));
                reply.put("ok", true);
                break;
            }
            case "self_ui_rollback":
                reply.put("value", rollback().toString());
                break;
            case "self_ui_reset_stock":
                reply.put("value", resetToStock().toString());
                break;
            default:
                throw new IOException("Unknown self-UI operation: " + op);
            }
            return reply.toString().getBytes(StandardCharsets.UTF_8);
        } catch (Exception error) {
            try {
                return new JSONObject().put("error", MainActivity.safe(error)).toString().getBytes(StandardCharsets.UTF_8);
            } catch (JSONException impossible) {
                return "{\"error\":\"Self-UI error.\"}".getBytes(StandardCharsets.UTF_8);
            }
        }
    }

    /** Called by PlatformTask after VM suspends (ENGINE lock is free). */
    JSONObject runCompileSignal(JSONObject signal) throws Exception {
        String action = signal.optString("action", "check");
        String note = signal.optString("note", "");
        boolean apply = "apply".equals(action);
        File tempFui = new File(cacheDir, "staging-" + System.currentTimeMillis() + ".fui");
        try {
            File entry = new File(workDir, "entry.flex");
            if (!entry.isFile()) throw new IOException("Missing work/entry.flex.");
            JSONObject compileReq = new JSONObject()
                .put("entry", entry.getCanonicalPath())
                .put("output", tempFui.getCanonicalPath());
            JSONObject compiled = host.engineAt(root.getCanonicalFile(), 12, compileReq);
            byte[] bytes = readBytes(tempFui, 33554432);
            ByteBuffer direct = ByteBuffer.allocateDirect(bytes.length);
            direct.put(bytes);
            direct.rewind();
            int smokeOps = smokeTest(direct, bytes.length);

            if (!apply) {
                return new JSONObject()
                    .put("ok", true)
                    .put("action", "check")
                    .put("bytes", bytes.length)
                    .put("functions", compiled.optInt("functions"))
                    .put("code_size", compiled.optInt("code_size"))
                    .put("smoke_ops", smokeOps);
            }

            String hash = sha256Hex(bytes);
            File cachedFui = new File(cacheDir, hash + ".fui");
            if (!cachedFui.isFile()) {
                writeAtomic(cachedFui, bytes);
            }
            String revId;
            synchronized (this) {
                revId = nextRevisionId();
                File revDir = new File(revisionsDir, revId);
                copyDirectory(workDir, revDir);
                JSONObject meta = new JSONObject()
                    .put("revision", revId)
                    .put("note", note)
                    .put("sha256", hash)
                    .put("bytes", bytes.length)
                    .put("functions", compiled.optInt("functions"))
                    .put("created_at", System.currentTimeMillis());
                writeAtomic(new File(revDir, "meta.json"), meta.toString().getBytes(StandardCharsets.UTF_8));
                previousRev = safeMode ? lastGoodRev : activeRev;
                activeRev = revId;
                pendingRev = revId;
                trialActive = true;
                safeMode = false;
                bootAttempts = 0;
                lastError = "";
                activeImage = direct;
                activeImageSize = bytes.length;
                saveBootState();
            }
            if (listener != null) listener.onUiRuntimeChanged();
            return new JSONObject()
                .put("ok", true)
                .put("action", "apply")
                .put("revision", revId)
                .put("trial", true)
                .put("bytes", bytes.length)
                .put("functions", compiled.optInt("functions"))
                .put("smoke_ops", smokeOps);
        } finally {
            tempFui.delete();
        }
    }

    private int smokeTest(ByteBuffer image, int imageSize) throws Exception {
        JSONObject initReq = new JSONObject()
            .put("action", "update")
            .put("reset", true)
            .put("state", new JSONObject())
            .put("data", new JSONObject()
                .put("authenticated", true)
                .put("cards", new JSONArray())
                .put("workers", new JSONArray())
                .put("custom", loadCustomState()));
        JSONObject initReply = host.uiVmCall(image, imageSize, 11, initReq);
        if (initReply.optInt("version") != 1) throw new IOException("Smoke test: UI ABI version != 1.");
        JSONArray ops = initReply.optJSONArray("ops");
        if (ops == null || ops.length() == 0) throw new IOException("Smoke test: initial render emitted zero ops.");
        JSONObject state = initReply.getJSONObject("state");
        initReply.getJSONObject("command");

        JSONObject backReply = host.uiVmCall(image, imageSize, 11,
            new JSONObject().put("action", "back").put("state", state));
        if (backReply.optInt("version") != 1) throw new IOException("Smoke test: back action returned invalid ABI.");
        backReply.getJSONObject("command");

        JSONObject navReply = host.uiVmCall(image, imageSize, 11,
            new JSONObject().put("action", "navigation").put("state", state));
        if (navReply.has("error")) throw new IOException("Smoke test: navigation failed: " + navReply.getString("error"));
        return ops.length();
    }

    private boolean loadRevisionImage(String revId) {
        try {
            File revDir = new File(revisionsDir, revId);
            File metaFile = new File(revDir, "meta.json");
            if (!metaFile.isFile()) return false;
            JSONObject meta = new JSONObject(readUtf8(metaFile, 65536));
            String hash = meta.optString("sha256", "");
            File cached = hash.isEmpty() ? null : new File(cacheDir, hash + ".fui");
            if (cached == null || !cached.isFile()) {
                File entry = new File(revDir, "entry.flex");
                if (!entry.isFile()) return false;
                File temp = new File(cacheDir, "rebuilt-" + revId + ".fui");
                try {
                    host.engineAt(root.getCanonicalFile(), 12, new JSONObject()
                        .put("entry", entry.getCanonicalPath())
                        .put("output", temp.getCanonicalPath()));
                    byte[] built = readBytes(temp, 33554432);
                    String builtHash = sha256Hex(built);
                    cached = new File(cacheDir, builtHash + ".fui");
                    writeAtomic(cached, built);
                } finally {
                    temp.delete();
                }
            }
            byte[] bytes = readBytes(cached, 33554432);
            ByteBuffer direct = ByteBuffer.allocateDirect(bytes.length);
            direct.put(bytes);
            direct.rewind();
            activeImage = direct;
            activeImageSize = bytes.length;
            return true;
        } catch (Exception error) {
            android.util.Log.e("Collie", "Cannot load custom UI revision " + revId, error);
            return false;
        }
    }

    private String nextRevisionId() {
        int max = 0;
        File[] list = revisionsDir.listFiles(File::isDirectory);
        if (list != null) {
            for (File f : list) {
                String name = f.getName();
                if (name.startsWith("rev-")) {
                    try { max = Math.max(max, Integer.parseInt(name.substring(4))); }
                    catch (NumberFormatException ignored) {}
                }
            }
        }
        return String.format(Locale.ROOT, "rev-%04d", max + 1);
    }

    private File resolveSafe(File base, String rel, boolean allowRoot) throws IOException {
        String clean = rel == null ? "" : rel.trim();
        while (clean.startsWith("/")) clean = clean.substring(1);
        if (clean.isEmpty()) {
            if (!allowRoot) throw new IOException("File path cannot be empty.");
            return base.getCanonicalFile();
        }
        if (clean.contains("..") || clean.contains("\\") || clean.indexOf('\0') >= 0) {
            throw new IOException("Invalid UI source path: " + rel);
        }
        File canonicalBase = base.getCanonicalFile();
        File target = new File(canonicalBase, clean).getCanonicalFile();
        String basePath = canonicalBase.getPath();
        String targetPath = target.getPath();
        if (!targetPath.equals(basePath) && !targetPath.startsWith(basePath + File.separator)) {
            throw new IOException("Path escapes UI source directory.");
        }
        return target;
    }

    private void checkWritablePath(String rel) throws IOException {
        String clean = rel == null ? "" : rel.trim();
        while (clean.startsWith("/")) clean = clean.substring(1);
        if (clean.isEmpty() || clean.equals("entry.flex") || clean.equals("manifest.txt") ||
            clean.equals("flexscript") || clean.startsWith("flexscript/") ||
            // Older saved UI revisions can still import the hidden SDK.
            clean.equals(".flexscript") || clean.startsWith(".flexscript/")) {
            throw new IOException("Protected UI system file cannot be modified: " + rel);
        }
    }

    private JSONArray listWork(String path) throws Exception {
        File dir = resolveSafe(workDir, path, true);
        if (!dir.isDirectory()) throw new IOException("Directory not found: " + path);
        File[] children = dir.listFiles();
        JSONArray out = new JSONArray();
        if (children == null) return out;
        Arrays.sort(children, Comparator.comparing(File::getName));
        for (File f : children) {
            String name = f.getName();
            if (name.equals("manifest.txt") || name.equals("meta.json")) continue;
            out.put(f.isDirectory() ? name + "/" : name);
            if (out.length() >= 128) break;
        }
        return out;
    }

    private String readSlice(File base, String path, int offset, int limit) throws IOException {
        if (offset < 0 || limit < 1 || limit > 32768) throw new IOException("Read offset >= 0 and limit 1..32768 required.");
        File file = resolveSafe(base, path, false);
        if (!file.isFile()) throw new IOException("UI source file not found: " + path);
        byte[] all = readBytes(file, 1048576);
        if (offset >= all.length) return "";
        int count = Math.min(limit, all.length - offset);
        return new String(all, offset, count, StandardCharsets.UTF_8);
    }

    private void writeWorkFile(String path, String text) throws IOException {
        checkWritablePath(path);
        byte[] bytes = text.getBytes(StandardCharsets.UTF_8);
        if (bytes.length > 65536) throw new IOException("UI source file exceeds 64 KiB limit.");
        File file = resolveSafe(workDir, path, false);
        File parent = file.getParentFile();
        if (parent != null && !parent.isDirectory() && !parent.mkdirs()) {
            throw new IOException("Cannot create UI source directory.");
        }
        writeAtomic(file, bytes);
    }

    private void replaceInWorkFile(String path, String target, String replacement) throws IOException {
        checkWritablePath(path);
        if (target == null || target.isEmpty()) throw new IOException("Replacement target cannot be empty.");
        File file = resolveSafe(workDir, path, false);
        if (!file.isFile()) throw new IOException("UI source file not found: " + path);
        String original = readUtf8(file, 262144);
        int first = original.indexOf(target);
        if (first < 0) throw new IOException("Target text not found in " + path + ".");
        if (original.indexOf(target, first + 1) >= 0) {
            throw new IOException("Target text matches multiple places in " + path + "; provide more context.");
        }
        String updated = original.substring(0, first) + replacement + original.substring(first + target.length());
        byte[] bytes = updated.getBytes(StandardCharsets.UTF_8);
        if (bytes.length > 65536) throw new IOException("Updated UI source file exceeds 64 KiB limit.");
        writeAtomic(file, bytes);
    }

    private void deleteWorkFile(String path) throws IOException {
        checkWritablePath(path);
        File file = resolveSafe(workDir, path, false);
        if (!file.isFile()) throw new IOException("UI source file not found: " + path);
        if (!file.delete()) throw new IOException("Cannot delete UI source file: " + path);
    }

    private void syncStockAssets() throws Exception {
        AssetManager assets = host.getAssets();
        String manifest = readAssetString(assets, "collie-ui/manifest.txt");
        String manifestHash = sha256Hex(manifest.getBytes(StandardCharsets.UTF_8));
        File stamp = new File(stockDir, ".manifest.sha256");
        if (stamp.isFile() && manifestHash.equals(readUtf8(stamp, 128).trim())) {
            return;
        }
        deleteRecursive(stockDir);
        stockDir.mkdirs();
        for (String line : manifest.split("\n")) {
            String rel = line.trim();
            if (rel.isEmpty()) continue;
            File out = resolveSafe(stockDir, rel, false);
            File parent = out.getParentFile();
            if (parent != null) parent.mkdirs();
            try (InputStream in = assets.open("collie-ui/" + rel)) {
                writeAtomic(out, readStream(in, 2097152));
            }
        }
        writeAtomic(stamp, manifestHash.getBytes(StandardCharsets.UTF_8));
    }

    private void ensureSdkInWork() throws IOException {
        File stockSdk = new File(stockDir, "flexscript");
        File workSdk = new File(workDir, "flexscript");
        if (stockSdk.isDirectory() && !workSdk.isDirectory()) {
            copyDirectory(stockSdk, workSdk);
        }
    }

    private void loadBootState() {
        if (!bootFile.isFile()) return;
        try {
            JSONObject s = new JSONObject(readUtf8(bootFile, 65536));
            activeRev = s.optString("active_rev", "");
            lastGoodRev = s.optString("last_good_rev", "");
            pendingRev = s.optString("pending_rev", "");
            previousRev = s.optString("previous_rev", "");
            safeMode = s.optBoolean("safe_mode", false);
            trialActive = s.optBoolean("trial_active", false);
            bootAttempts = s.optInt("boot_attempts", 0);
            lastError = s.optString("last_error", "");
        } catch (Exception error) {
            safeMode = true;
            lastError = "Corrupt boot.json; entered Safe Boot.";
        }
    }

    private void saveBootState() {
        try {
            JSONObject s = new JSONObject()
                .put("active_rev", activeRev)
                .put("last_good_rev", lastGoodRev)
                .put("pending_rev", pendingRev)
                .put("previous_rev", previousRev)
                .put("safe_mode", safeMode)
                .put("trial_active", trialActive)
                .put("boot_attempts", bootAttempts)
                .put("last_error", lastError);
            writeAtomic(bootFile, s.toString().getBytes(StandardCharsets.UTF_8));
        } catch (Exception error) {
            android.util.Log.e("Collie", "Cannot save self-UI boot state", error);
        }
    }

    private static void copyDirectory(File src, File dst) throws IOException {
        deleteRecursive(dst);
        copyTree(src, dst);
    }

    private static void copyTree(File src, File dst) throws IOException {
        if (src.isDirectory()) {
            dst.mkdirs();
            File[] list = src.listFiles();
            if (list != null) {
                for (File child : list) {
                    if (child.getName().equals(".manifest.sha256")) continue;
                    copyTree(child, new File(dst, child.getName()));
                }
            }
        } else if (src.isFile()) {
            writeAtomic(dst, readBytes(src, 4194304));
        }
    }

    private static void deleteRecursive(File f) {
        if (f == null || !f.exists()) return;
        if (f.isDirectory()) {
            File[] list = f.listFiles();
            if (list != null) for (File child : list) deleteRecursive(child);
        }
        f.delete();
    }

    private static String readAssetString(AssetManager assets, String name) throws IOException {
        try (InputStream in = assets.open(name)) {
            return new String(readStream(in, 1048576), StandardCharsets.UTF_8);
        }
    }

    private static byte[] readStream(InputStream in, int limit) throws IOException {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        byte[] buf = new byte[8192];
        int n;
        while ((n = in.read(buf)) != -1) {
            if (out.size() + n > limit) throw new IOException("Stream exceeds size limit.");
            out.write(buf, 0, n);
        }
        return out.toByteArray();
    }

    private static byte[] readBytes(File file, int limit) throws IOException {
        try (InputStream in = new FileInputStream(file)) {
            return readStream(in, limit);
        }
    }

    private static String readUtf8(File file, int limit) throws IOException {
        return new String(readBytes(file, limit), StandardCharsets.UTF_8);
    }

    private static void writeAtomic(File target, byte[] bytes) throws IOException {
        File parent = target.getParentFile();
        if (parent != null && !parent.isDirectory()) parent.mkdirs();
        AtomicFile file = new AtomicFile(target);
        FileOutputStream out = file.startWrite();
        try {
            out.write(bytes);
            out.getFD().sync();
            file.finishWrite(out);
        } catch (IOException error) {
            file.failWrite(out);
            throw error;
        }
    }

    private static String sha256Hex(byte[] bytes) throws Exception {
        byte[] digest = MessageDigest.getInstance("SHA-256").digest(bytes);
        StringBuilder sb = new StringBuilder(digest.length * 2);
        for (byte b : digest) sb.append(String.format(Locale.ROOT, "%02x", b & 0xff));
        return sb.toString();
    }
}
