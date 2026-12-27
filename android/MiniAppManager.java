package org.flexscript.collie;

import android.content.res.AssetManager;
import android.os.Handler;
import android.os.Looper;
import android.util.AtomicFile;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import java.io.*;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.util.*;
import org.json.*;

/**
 * Collie Mini-OS App Gallery manager and isolated Mini-App host.
 * Each mini-app lives under files/apps/<id>/, compiles on-device via op 12,
 * runs in its own sandboxed UI VM (nativeUiVmCall), and persists state.json.
 */
final class MiniAppManager {
    private static final String[] BUILTIN_IDS = {"pomodoro", "notes", "tally"};
    private static final String ENTRY_SOURCE = "import \"../_sdk/sdk.flex\";\nimport \"app.flex\";\n";

    private final MainActivity host;
    private final Set<String> stockSources = Collections.synchronizedSet(new HashSet<>());
    private volatile JSONArray menu = new JSONArray();
    final File appsRoot, sdkDir;
    private final Handler main = new Handler(Looper.getMainLooper());
    private String pendingId;
    private JSONObject pendingDraft;
    private final Runnable writeDraft = this::flushDraft;

    // Live OS App Host UI (Layer-1 chrome + dedicated UiRenderer)
    private LinearLayout container;
    private TextView headerTitle;
    private FrameLayout bodySlot;
    private UiRenderer appRenderer;
    private LinearLayout errorPanel;
    private TextView errorText;

    private String runningId;
    private String runningTitle = "";
    private ByteBuffer runningImage;
    private int runningImageSize;
    private JSONObject runningState = new JSONObject();
    private boolean runningInitialized;
    private Runnable tickRunnable;

    MiniAppManager(MainActivity host) {
        this.host = host;
        this.appsRoot = new File(host.getFilesDir(), "apps");
        this.sdkDir = new File(appsRoot, "_sdk");
    }

    synchronized void init(File stockUiDir) {
        appsRoot.mkdirs();
        sdkDir.mkdirs();
        try {
            syncSdk(stockUiDir);
            seedBuiltinApps();
            // Compare bytes, not just the built-in flag. The user may already
            // have customized a bundled app. Never replace those sources.
            for (String id : BUILTIN_IDS) {
                try (InputStream in = host.getAssets().open("collie-apps/apps/" + id + "/app.flex")) {
                    if (Arrays.equals(readStream(in, 65536), readBytes(new File(appDir(id), "app.flex"), 65536)))
                        stockSources.add(id);
                } catch (IOException ignored) { /* Custom or missing app */ }
            }
        } catch (Exception error) {
            android.util.Log.e("Collie", "MiniAppManager init failed", error);
        }
    }

    View buildHostView() {
        container = new LinearLayout(host);
        container.setOrientation(LinearLayout.VERTICAL);
        container.setBackgroundColor(0xFF10151A);
        container.setVisibility(View.GONE);
        container.setClickable(true);

        LinearLayout bar = new LinearLayout(host);
        bar.setOrientation(LinearLayout.HORIZONTAL);
        bar.setGravity(Gravity.CENTER_VERTICAL);
        bar.setBackgroundColor(0xFF141A20);
        bar.setPadding(dp(10), dp(8), dp(12), dp(8));

        Button closeBtn = chromeButton("← Apps", "Close mini-app", 0xFF242D34, 0xFFC5E3AE, this::closeApp);
        bar.addView(closeBtn);

        headerTitle = new TextView(host);
        headerTitle.setTextSize(17);
        headerTitle.setTextColor(0xFFEDF2ED);
        headerTitle.setPadding(dp(12), 0, dp(8), 0);
        LinearLayout.LayoutParams titleLp = new LinearLayout.LayoutParams(0, -2, 1f);
        bar.addView(headerTitle, titleLp);

        Button askBtn = chromeButton("Ask Collie", "Ask Collie about this app", 0xFF223029, 0xFFC5E3AE, () -> {
            String id = runningId;
            closeApp();
            if (id != null) host.openChatDraft("Edit my mini-app '" + id + "': ");
        });
        bar.addView(askBtn);

        bodySlot = new FrameLayout(host);
        appRenderer = new UiRenderer(host, event -> dispatchApp("event", event));
        bodySlot.addView(appRenderer, new FrameLayout.LayoutParams(-1, -1));

        errorPanel = new LinearLayout(host);
        errorPanel.setOrientation(LinearLayout.VERTICAL);
        errorPanel.setGravity(Gravity.CENTER);
        errorPanel.setPadding(dp(24), dp(24), dp(24), dp(24));
        errorPanel.setBackgroundColor(0xFF10151A);
        errorPanel.setVisibility(View.GONE);
        TextView crashTitle = new TextView(host);
        crashTitle.setText("Mini-App Stopped");
        crashTitle.setTextSize(22);
        crashTitle.setTextColor(0xFFF1AAA6);
        errorPanel.addView(crashTitle);
        errorText = new TextView(host);
        errorText.setTextSize(14);
        errorText.setTextColor(0xFFEDF2ED);
        errorText.setPadding(0, dp(12), 0, dp(18));
        errorPanel.addView(errorText);
        LinearLayout crashActions = new LinearLayout(host);
        crashActions.setOrientation(LinearLayout.HORIZONTAL);
        crashActions.addView(chromeButton("Ask Collie to Fix", "Ask Collie to fix broken mini-app", 0xFFC5E3AE, 0xFF10151A, () -> {
            String id = runningId;
            String err = errorText.getText().toString();
            closeApp();
            if (id != null) host.openChatDraft("Fix my mini-app '" + id + "' which failed with: " + err);
        }));
        crashActions.addView(chromeButton("Close", "Close crashed mini-app", 0xFF242D34, 0xFFEDF2ED, this::closeApp));
        errorPanel.addView(crashActions);
        bodySlot.addView(errorPanel, new FrameLayout.LayoutParams(-1, -1));

        container.addView(bodySlot, new LinearLayout.LayoutParams(-1, 0, 1f));
        container.addView(bar, new LinearLayout.LayoutParams(-1, -2));
        return container;
    }

    boolean isRunning() {
        return runningId != null && container != null && container.getVisibility() == View.VISIBLE;
    }

    void onPause() {
        flushDraft();
        stopTicker();
    }

    void onResume() {
        if (isRunning()) scheduleTicker();
    }

    void back() {
        if (!isRunning()) return;
        if (errorPanel != null && errorPanel.getVisibility() == View.VISIBLE) {
            closeApp();
            return;
        }
        dispatchApp("back", null);
    }

    void closeApp() {
        main.post(() -> {
            stopTicker();
            if (runningId != null) {
                try { saveAppState(runningId, runningState); } catch (Exception ignored) {}
            }
            runningId = null;
            runningTitle = "";
            runningImage = null;
            runningImageSize = 0;
            runningState = new JSONObject();
            runningInitialized = false;
            if (appRenderer != null) appRenderer.reset();
            if (errorPanel != null) errorPanel.setVisibility(View.GONE);
            if (container != null) {
                container.setVisibility(View.GONE);
                host.appWindows().unmount(container);
            }
            host.refreshAppsGallery();
        });
    }

    void launchAsync(String id) {
        new Thread(() -> {
            try {
                ensureBuilt(id, false);
                launchCompiled(id);
            } catch (Exception error) {
                main.post(() -> host.showNotice("Cannot open app '" + id + "': " + MainActivity.safe(error)));
            }
        }, "collie-app-launch").start();
    }

    private void launchCompiled(String id) throws Exception {
        main.post(prepareCompiled(id,false));
    }

    // Load bytecode and private state off the UI thread. The active chat
    // and foreground Activity are checked again before mounting the app.
    private Runnable prepareCompiled(String id,boolean fromChat) throws Exception {
        File dir = appDir(id);
        JSONObject meta = readMeta(dir);
        File fui = new File(dir, "app.fui");
        if (!fui.isFile()) throw new IOException("Mini-app is not compiled: " + id);
        byte[] bytes = readBytes(fui, 33554432);
        ByteBuffer direct = ByteBuffer.allocateDirect(bytes.length);
        direct.put(bytes);
        direct.rewind();
        JSONObject saved = loadAppState(id);
        String title = meta.optString("title", id);
        String icon = meta.optString("icon", "◆");
        return () -> {
            stopTicker();
            runningId = id;
            runningTitle = title;
            runningImage = direct;
            runningImageSize = bytes.length;
            runningState = saved;
            runningInitialized = false;
            errorPanel.setVisibility(View.GONE);
            appRenderer.setVisibility(View.VISIBLE);
            appRenderer.reset();
            container.setVisibility(View.VISIBLE);
            boolean mounted=host.appWindows().mount(container,"app",title,fromChat,this::closeApp);
            headerTitle.setText(mounted ? "" : icon + "  " + title);
            dispatchApp("update", null);
        };
    }

    private void dispatchApp(String action, JSONObject event) {
        if (runningId == null || runningImage == null || host.platformClosed()) return;
        try {
            JSONObject req = new JSONObject()
                .put("action", action)
                .put("state", runningState)
                .put("reset", !runningInitialized)
                .put("now_ms", System.currentTimeMillis());
            if (event != null) req.put("event", event);
            JSONObject reply = host.uiVmCall(runningImage, runningImageSize, 11, req);
            runningState = reply.getJSONObject("state");
            appRenderer.apply(reply);
            runningInitialized = true;
            saveAppState(runningId, runningState);
            handleAppCommand(reply.optJSONObject("command"));
            scheduleTicker();
        } catch (Exception error) {
            android.util.Log.e("Collie", "Mini-app failed: " + runningId, error);
            showAppCrash(MainActivity.safe(error));
        }
    }

    private void handleAppCommand(JSONObject cmd) {
        if (cmd == null) return;
        String kind = cmd.optString("kind", "none");
        switch (kind) {
        case "none":
            return;
        case "close":
            closeApp();
            return;
        case "copy":
            ((android.content.ClipboardManager) host.getSystemService(MainActivity.CLIPBOARD_SERVICE))
                .setPrimaryClip(android.content.ClipData.newPlainText("", cmd.optString("text", "")));
            return;
        case "notice":
            host.showNotice(cmd.optString("text", ""));
            return;
        case "ask_collie": {
            String prompt = cmd.optString("prompt", "");
            closeApp();
            if (!prompt.isEmpty()) host.openChatDraft(prompt);
            return;
        }
        default:
            return;
        }
    }

    private void showAppCrash(String message) {
        stopTicker();
        if (appRenderer != null) appRenderer.setVisibility(View.GONE);
        if (errorText != null) errorText.setText(message);
        if (errorPanel != null) errorPanel.setVisibility(View.VISIBLE);
    }

    private void stopTicker() {
        if (tickRunnable != null) {
            main.removeCallbacks(tickRunnable);
            tickRunnable = null;
        }
    }

    private void scheduleTicker() {
        stopTicker();
        if (!isRunning() || errorPanel.getVisibility() == View.VISIBLE) return;
        int ms = runningState.optInt("_tick_ms", 0);
        if (ms <= 0) return;
        final int interval = Math.max(100, Math.min(60000, ms));
        tickRunnable = () -> {
            if (!isRunning()) return;
            dispatchApp("tick", null);
        };
        main.postDelayed(tickRunnable, interval);
    }

    private boolean stock(String id) {
        return stockSources.contains(id) && !host.selfUi.usingCustomUi();
    }

    synchronized JSONObject stockData(String id) throws Exception {
        if (!stock(id)) throw new IOException("This app was edited. Reopen it from Apps.");
        if (id.equals(pendingId)) return pendingDraft;
        File file = new File(appDir(id), "state.json");
        return file.isFile() ? new JSONObject(readUtf8(file, 262144)) : new JSONObject();
    }

    // Typing a note should not fsync the whole state on every keystroke.
    // Commits supersede pending edits. Flush on backgrounding or switching apps.
    synchronized void saveStock(String id, JSONObject state, boolean editing) throws Exception {
        if (!stock(id)) throw new IOException("This app changed. Reopen it from Apps.");
        if (pendingId != null && !pendingId.equals(id)) flushDraft();
        main.removeCallbacks(writeDraft);
        if (editing) {
            pendingId = id;
            pendingDraft = state;
            main.postDelayed(writeDraft, 350);
        } else {
            pendingId = null;
            pendingDraft = null;
            saveAppState(id, state);
        }
    }

    private synchronized void flushDraft() {
        main.removeCallbacks(writeDraft);
        String id = pendingId;
        JSONObject data = pendingDraft;
        pendingId = null;
        pendingDraft = null;
        if (id == null || !stock(id)) return;
        try { saveAppState(id, data); }
        catch (IOException error) { host.showNotice("Couldn’t save your draft. " + MainActivity.safe(error)); }
    }

    void openStock(String id) throws Exception {
        JSONObject data = stockData(id);
        JSONObject facts = new JSONObject().put("page", "chat").put("mini_open", id);
        facts.put("pomodoro".equals(id) ? "focus_timer" : "mini_data", data);
        host.displayMiniApp(facts);
    }

    JSONArray listApps() {
        JSONArray out = new JSONArray();
        File[] dirs = appsRoot.listFiles(File::isDirectory);
        if (dirs == null) return out;
        List<JSONObject> rows = new ArrayList<>();
        for (File dir : dirs) {
            String name = dir.getName();
            if (name.startsWith("_") || !validId(name)) continue;
            if (!new File(dir, "app.flex").isFile()) continue;
            try {
                JSONObject meta = readMeta(dir);
                meta.put("compiled", new File(dir, "app.fui").isFile());
                meta.put("stock", stock(name));
                rows.add(meta);
            } catch (Exception ignored) {}
        }
        rows.sort((a, b) -> {
            boolean ba = a.optBoolean("builtin", false), bb = b.optBoolean("builtin", false);
            if (ba != bb) return ba ? 1 : -1; // Custom apps first!
            if (ba) {
                List<String> order = Arrays.asList(BUILTIN_IDS);
                return Integer.compare(order.indexOf(a.optString("id")), order.indexOf(b.optString("id")));
            }
            return Long.compare(b.optLong("updated_at", 0), a.optLong("updated_at", 0));
        });
        for (JSONObject row : rows) out.put(row);
        menu = out;
        return out;
    }

    void addLaunchApps(JSONObject config, boolean streams) throws JSONException {
        JSONArray entries = menu;
        JSONObject names = new JSONObject(), custom = new JSONObject();
        names.put("clock", "New alarm");
        if (config.optBoolean("local_browser")) names.put("browser", "Collie Browser");
        if (streams) names.put("streams", "Streams");
        for (int i = 0; i < entries.length(); ++i) {
            JSONObject row = entries.getJSONObject(i);
            String id = row.optString("id");
            if (!validId(id) || names.has(id) || "browser".equals(id)) continue;
            String title = row.optString("title");
            names.put(id, title.isEmpty() || title.length() > 80 ? id : title);
            if (!stock(id)) custom.put(id, true);
        }
        config.put("launch_apps", names).put("launch_custom", custom);
    }

    Runnable prepareFromChat(String id, boolean custom) throws Exception {
        if (!custom) return null;
        if (stock(id)) throw new IOException("That app has changed.");
        ensureBuilt(id, false);
        return prepareCompiled(id,true);
    }

    /** Synchronous bridge for self_app_* guest operations. */
    byte[] handleBridge(byte[] requestBytes) {
        try {
            JSONObject req = new JSONObject(new String(requestBytes, StandardCharsets.UTF_8));
            String op = req.getString("op");
            JSONArray args = req.optJSONArray("args");
            if (args == null) args = new JSONArray();
            JSONObject reply = new JSONObject();
            switch (op) {
            case "self_app_list":
                reply.put("value", listApps().toString());
                break;
            case "self_app_read_sdk":
                reply.put("value", readUtf8(new File(sdkDir, "sdk.flex"), 32768));
                break;
            case "self_app_read": {
                if (args.length() != 1) throw new IOException("app_read requires (id).");
                File dir = appDir(args.getString(0));
                File src = new File(dir, "app.flex");
                if (!src.isFile()) throw new IOException("Mini-app not found: " + args.getString(0));
                reply.put("value", readUtf8(src, 32768));
                break;
            }
            case "self_app_save": {
                if (args.length() != 6) throw new IOException("app_save requires (id, title, subtitle, icon, color, source).");
                saveApp(args.getString(0), args.getString(1), args.getString(2),
                        args.getString(3), args.getString(4), args.getString(5));
                reply.put("ok", true);
                break;
            }
            case "self_app_replace": {
                if (args.length() != 3) throw new IOException("app_replace requires (id, target, replacement).");
                replaceInApp(args.getString(0), args.getString(1), args.getString(2));
                reply.put("ok", true);
                break;
            }
            case "self_app_delete": {
                if (args.length() != 1) throw new IOException("app_delete requires (id).");
                deleteApp(args.getString(0));
                reply.put("ok", true);
                break;
            }
            default:
                throw new IOException("Unknown mini-app operation: " + op);
            }
            return reply.toString().getBytes(StandardCharsets.UTF_8);
        } catch (Exception error) {
            try {
                return new JSONObject().put("error", MainActivity.safe(error)).toString().getBytes(StandardCharsets.UTF_8);
            } catch (JSONException impossible) {
                return "{\"error\":\"Mini-app error.\"}".getBytes(StandardCharsets.UTF_8);
            }
        }
    }

    /** Suspending build/launch signal handled by PlatformTask (ENGINE lock free). */
    JSONObject runSignal(JSONObject signal) throws Exception {
        String action = signal.optString("action", "app_build");
        String id = signal.getString("app_id");
        JSONObject built = ensureBuilt(id, true);
        if ("app_launch".equals(action)) {
            if (stock(id)) openStock(id);
            else launchCompiled(id);
            built.put("launched", true);
        }
        return built;
    }

    synchronized JSONObject ensureBuilt(String id, boolean forceRebuild) throws Exception {
        File dir = appDir(id);
        File src = new File(dir, "app.flex");
        if (!src.isFile()) throw new IOException("Mini-app not found: " + id);
        File entry = new File(dir, "entry.flex");
        writeAtomic(entry, ENTRY_SOURCE.getBytes(StandardCharsets.UTF_8));
        File fui = new File(dir, "app.fui");
        File stamp = new File(dir, ".source.sha256");
        String hash = sourceHash(src);
        if (!forceRebuild && fui.isFile() && stamp.isFile() && hash.equals(readUtf8(stamp, 128).trim())) {
            return new JSONObject().put("ok", true).put("id", id).put("cached", true).put("bytes", fui.length());
        }
        File tempFui = new File(dir, "staging.fui");
        try {
            JSONObject compileReq = new JSONObject()
                .put("entry", entry.getCanonicalPath())
                .put("output", tempFui.getCanonicalPath());
            JSONObject compiled = host.engineAt(appsRoot.getCanonicalFile(), 12, compileReq);
            byte[] bytes = readBytes(tempFui, 33554432);
            ByteBuffer direct = ByteBuffer.allocateDirect(bytes.length);
            direct.put(bytes);
            direct.rewind();
            int smokeOps = smokeTestApp(direct, bytes.length);
            writeAtomic(fui, bytes);
            writeAtomic(stamp, hash.getBytes(StandardCharsets.UTF_8));
            host.refreshAppsGallery();
            return new JSONObject()
                .put("ok", true)
                .put("id", id)
                .put("bytes", bytes.length)
                .put("functions", compiled.optInt("functions"))
                .put("smoke_ops", smokeOps);
        } finally {
            tempFui.delete();
        }
    }

    private int smokeTestApp(ByteBuffer image, int size) throws Exception {
        JSONObject initReply = host.uiVmCall(image, size, 11, new JSONObject()
            .put("action", "update")
            .put("reset", true)
            .put("state", new JSONObject())
            .put("now_ms", System.currentTimeMillis()));
        if (initReply.optInt("version") != 1) throw new IOException("Mini-app smoke test: ABI version != 1.");
        JSONArray ops = initReply.optJSONArray("ops");
        if (ops == null || ops.length() == 0) throw new IOException("Mini-app smoke test: rendered zero ops.");
        JSONObject state = initReply.getJSONObject("state");
        JSONObject backReply = host.uiVmCall(image, size, 11, new JSONObject()
            .put("action", "back")
            .put("state", state)
            .put("now_ms", System.currentTimeMillis()));
        if (backReply.optInt("version") != 1) throw new IOException("Mini-app smoke test: back failed.");
        return ops.length();
    }

    synchronized void saveApp(String id, String title, String subtitle, String icon, String color, String source) throws Exception {
        File dir = appDir(id);
        byte[] srcBytes = source.getBytes(StandardCharsets.UTF_8);
        if (srcBytes.length < 10 || srcBytes.length > 32768) throw new IOException("Mini-app source must be 10..32768 bytes.");
        boolean builtin = false;
        File metaFile = new File(dir, "app.json");
        if (metaFile.isFile()) {
            try { builtin = new JSONObject(readUtf8(metaFile, 16384)).optBoolean("builtin", false); }
            catch (Exception ignored) {}
        }
        dir.mkdirs();
        JSONObject meta = new JSONObject()
            .put("id", id)
            .put("title", clip(title, 60, id))
            .put("subtitle", clip(subtitle, 120, "Flexscript mini-app"))
            .put("icon", clip(icon, 8, "◆"))
            .put("color", (color != null && color.matches("#[0-9a-fA-F]{6}")) ? color : "#c5e3ae")
            .put("builtin", builtin)
            .put("updated_at", System.currentTimeMillis());
        writeAtomic(metaFile, meta.toString().getBytes(StandardCharsets.UTF_8));
        stockSources.remove(id);
        writeAtomic(new File(dir, "app.flex"), srcBytes);
        writeAtomic(new File(dir, "entry.flex"), ENTRY_SOURCE.getBytes(StandardCharsets.UTF_8));
        new File(dir, ".source.sha256").delete();
        host.refreshAppsGallery();
    }

    synchronized void replaceInApp(String id, String target, String replacement) throws Exception {
        if (target == null || target.isEmpty()) throw new IOException("Target text cannot be empty.");
        File dir = appDir(id);
        File src = new File(dir, "app.flex");
        if (!src.isFile()) throw new IOException("Mini-app not found: " + id);
        String original = readUtf8(src, 65536);
        int first = original.indexOf(target);
        if (first < 0) throw new IOException("Target text not found in " + id + "/app.flex.");
        if (original.indexOf(target, first + 1) >= 0) throw new IOException("Target text matches multiple places; provide more context.");
        String updated = original.substring(0, first) + replacement + original.substring(first + target.length());
        byte[] bytes = updated.getBytes(StandardCharsets.UTF_8);
        if (bytes.length > 32768) throw new IOException("Updated app.flex exceeds 32 KiB.");
        stockSources.remove(id);
        writeAtomic(src, bytes);
        new File(dir, ".source.sha256").delete();
        File metaFile = new File(dir, "app.json");
        if (metaFile.isFile()) {
            JSONObject meta = new JSONObject(readUtf8(metaFile, 16384));
            meta.put("updated_at", System.currentTimeMillis());
            writeAtomic(metaFile, meta.toString().getBytes(StandardCharsets.UTF_8));
        }
        host.refreshAppsGallery();
    }

    synchronized void deleteApp(String id) throws Exception {
        File dir = appDir(id);
        if (!dir.isDirectory()) throw new IOException("Mini-app not found: " + id);
        if (id.equals(runningId)) closeApp();
        stockSources.remove(id);
        deleteRecursive(dir);
        host.refreshAppsGallery();
    }

    private void syncSdk(File stockUiDir) throws Exception {
        AssetManager assets = host.getAssets();
        byte[] sdkBytes;
        try (InputStream in = assets.open("collie-apps/sdk.flex")) {
            sdkBytes = readStream(in, 262144);
        }
        writeAtomic(new File(sdkDir, "sdk.flex"), sdkBytes);
        File srcFlex = new File(stockUiDir, "flexscript");
        File srcLib = new File(stockUiDir, "lib");
        if (srcFlex.isDirectory()) copyTree(srcFlex, new File(sdkDir, "flexscript"));
        if (srcLib.isDirectory()) copyTree(srcLib, new File(sdkDir, "lib"));
    }

    private void seedBuiltinApps() throws Exception {
        AssetManager assets = host.getAssets();
        for (String id : BUILTIN_IDS) {
            File dir = appDir(id);
            if (new File(dir, "app.flex").isFile()) continue;
            dir.mkdirs();
            try (InputStream in = assets.open("collie-apps/apps/" + id + "/app.json")) {
                JSONObject meta = new JSONObject(new String(readStream(in, 16384), StandardCharsets.UTF_8));
                meta.put("updated_at", System.currentTimeMillis());
                writeAtomic(new File(dir, "app.json"), meta.toString().getBytes(StandardCharsets.UTF_8));
            }
            try (InputStream in = assets.open("collie-apps/apps/" + id + "/app.flex")) {
                writeAtomic(new File(dir, "app.flex"), readStream(in, 65536));
            }
            writeAtomic(new File(dir, "entry.flex"), ENTRY_SOURCE.getBytes(StandardCharsets.UTF_8));
        }
    }

    private boolean validId(String id) {
        return id != null && id.matches("[a-z0-9][a-z0-9-]{0,39}");
    }

    private File appDir(String id) throws IOException {
        if (!validId(id)) throw new IOException("App id must be 1..40 lowercase letters, digits or hyphens.");
        return new File(appsRoot, id);
    }

    private JSONObject readMeta(File dir) throws Exception {
        File f = new File(dir, "app.json");
        if (!f.isFile()) return new JSONObject().put("id", dir.getName()).put("title", dir.getName());
        return new JSONObject(readUtf8(f, 16384));
    }

    private JSONObject loadAppState(String id) {
        try {
            File f = new File(appDir(id), "state.json");
            if (f.isFile()) return new JSONObject(readUtf8(f, 262144));
        } catch (Exception ignored) {}
        return new JSONObject();
    }

    private void saveAppState(String id, JSONObject state) throws IOException {
        File f = new File(appDir(id), "state.json");
        String text = state == null ? "{}" : state.toString();
        byte[] bytes = text.getBytes(StandardCharsets.UTF_8);
        if (bytes.length > 262144) throw new IOException("Mini-app state exceeds 256 KiB.");
        writeAtomic(f, bytes);
    }

    private String sourceHash(File src) throws Exception {
        MessageDigest md = MessageDigest.getInstance("SHA-256");
        md.update(readBytes(src, 65536));
        md.update(readBytes(new File(sdkDir, "sdk.flex"), 262144));
        StringBuilder sb = new StringBuilder();
        for (byte b : md.digest()) sb.append(String.format(Locale.ROOT, "%02x", b & 0xff));
        return sb.toString();
    }

    private Button chromeButton(String text, String desc, int bg, int fg, Runnable action) {
        Button b = new Button(host);
        b.setText(text);
        b.setContentDescription(desc);
        b.setAllCaps(false);
        b.setTextSize(13);
        b.setTextColor(fg);
        android.graphics.drawable.GradientDrawable shape = new android.graphics.drawable.GradientDrawable();
        shape.setColor(bg);
        shape.setCornerRadius(dp(10));
        b.setBackground(shape);
        b.setPadding(dp(12), dp(6), dp(12), dp(6));
        b.setMinimumHeight(dp(38));
        b.setMinimumWidth(0);
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(-2, -2);
        lp.rightMargin = dp(6);
        b.setLayoutParams(lp);
        b.setOnClickListener(v -> action.run());
        return b;
    }

    private int dp(int v) {
        return (int) (v * host.getResources().getDisplayMetrics().density + 0.5f);
    }

    private static String clip(String s, int max, String fallback) {
        if (s == null) return fallback;
        String t = s.trim();
        if (t.isEmpty()) return fallback;
        return t.length() > max ? t.substring(0, max) : t;
    }

    private static void copyTree(File src, File dst) throws IOException {
        if (src.isDirectory()) {
            dst.mkdirs();
            File[] list = src.listFiles();
            if (list != null) for (File c : list) copyTree(c, new File(dst, c.getName()));
        } else if (src.isFile()) {
            writeAtomic(dst, readBytes(src, 4194304));
        }
    }

    private static void deleteRecursive(File f) {
        if (f == null || !f.exists()) return;
        if (f.isDirectory()) {
            File[] list = f.listFiles();
            if (list != null) for (File c : list) deleteRecursive(c);
        }
        f.delete();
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
}
