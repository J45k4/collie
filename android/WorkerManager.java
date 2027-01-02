package org.flexscript.collie;

import java.io.*;
import java.util.concurrent.*;
import org.json.*;

/**
 * Android thread/lifecycle adapter. Flexscript chooses which jobs to start,
 * cancel or recover, and owns every worker conversation and its persistence.
 */
final class WorkerManager implements AutoCloseable {
    final MainActivity host;
    final File root;
    private final ScheduledExecutorService timer = Executors.newSingleThreadScheduledExecutor();
    private final ExecutorService threads = Executors.newCachedThreadPool();
    private final ConcurrentHashMap<Long, PlatformTask> running = new ConcurrentHashMap<>();
    private final java.util.Set<VoiceJob> liveJobs = ConcurrentHashMap.newKeySet();
    // Only the scheduler thread reads or writes this map.
    private final java.util.Map<Long, VoiceJob> voice = new java.util.LinkedHashMap<>();
    private final Runnable changed;
    private volatile boolean closed;
    private boolean recovered;
    private volatile JSONArray workers = new JSONArray();
    private volatile String problem = "";
    volatile JSONObject fixtures;
    WorkerManager(MainActivity host, File root, Runnable changed) {
        this.host = host;
        this.root = root;
        this.changed = changed;
        timer.scheduleWithFixedDelay(this::scan, 800, 800, TimeUnit.MILLISECONDS);
    }
    JSONObject data(String action, long id) throws Exception {
        return data(new JSONObject().put("action", action).put("id", id));
    }
    JSONObject data(JSONObject request) throws Exception {
        if (closed)
            throw new IOException("Worker environment closed.");
        return host.engineAt(root, 9, request.put("config", host.workerConfig(root, 0)));
    }
    JSONArray snapshot() {
        try {
            return new JSONArray(workers.toString());
        } catch (JSONException e) {
            return new JSONArray();
        }
    }
    String problem() { return problem; }
    boolean hasActive() { return !running.isEmpty() || !liveJobs.isEmpty(); }
    PlatformTask runningTask(long id) {return running.get(id);}
    private boolean authenticated() { return fixtures != null || host.hasAuthentication(); }

    // Permission waits must never occupy the scheduler, the foreground turn
    // or the native engine. The scheduler binds the job to its committed ID
    // before notifying the caller or checking for a result.
    final class VoiceJob {
        private final PlatformTask admission = new PlatformTask(host, root, -1, null);
        private final String key = "@voice/" + java.util.UUID.randomUUID();
        private final String text;
        volatile boolean detached;
        volatile JSONObject browserResult;
        String browserRequest() { return text; }
        private final java.util.function.Consumer<JSONObject> observer;
        private volatile long id;
        private String status = "";
        VoiceJob(String text, java.util.function.Consumer<JSONObject> observer) {
            this.text = text;
            this.observer = observer;
        }
        void stop() {
            admission.cancel();
            if (id > 0) action("cancel", id);
        }
        void detach() {
            // Text work can finish after a call. A browser grant and any
            // pending browser approval are bound to this live caller.
            detached=true;
            PlatformTask task=running.get(id);
            if (id==0 || (task!=null && task.browserAttempts!=0)) stop();
        }
        void post(JSONObject event) {
            host.runOnUiThread(() -> {
                if (event.optBoolean("finished") || event.has("declined")) liveJobs.remove(this);
                if (!closed && host.ownsPermissionRequest(root)) observer.accept(event);
            });
        }
        private void unavailable() {
            post(CollieUi.object("declined", admission.cancelled ? "Task stopped before it started."
                : "Couldn’t start a background task. Check the connection and permissions."));
            changed.run();
        }
        // Run on the same thread as plan/claim. A job must never be picked
        // up between its database commit and binding its call observer.
        void submit(JSONObject review) {
            if (closed) return;
            try {
                admission.check();
                JSONObject result = data(new JSONObject().put("action", "voice_start").put("key", key)
                    .put("text", text).put("authenticated", authenticated()).put("review", review));
                if (result.has("permission") || result.has("body")) {
                    threads.execute(() -> approve(result));
                    return;
                }
                if (result.has("declined")) {
                    post(result);
                    changed.run();
                    return;
                }
                id = result.getLong("id");
                voice.put(id, this);
                if (admission.cancelled) data("cancel", id);
                scan();
            } catch (Exception failure) { unavailable(); }
        }
        private void approve(JSONObject request) {
            try {
                admission.check();
                if (request.has("permission")) {
                    host.permissionPrompts.await(admission, request.getJSONObject("permission"));
                    schedule(() -> submit(null));
                    return;
                }
                JSONObject base = new JSONObject().put("config", host.workerConfig(root, 0))
                    .put("messages", new JSONArray()).put("feedback", true).put("autoreview", true);
                JSONArray fixture = fixtures == null ? null : fixtures.optJSONArray("voice_review");
                if (fixtures != null && fixture == null) fixture = new JSONArray();
                JSONObject reply = host.responseAt(request.getJSONObject("body"), false, fixture, 0, root, base, admission);
                request.remove("body");
                request.put("reply", reply);
                schedule(() -> submit(request));
            } catch (Exception failure) { unavailable(); }
            finally { admission.socket.close(); }
        }
    }
    private void schedule(Runnable action) {
        if (closed) return;
        try { timer.execute(action); }
        catch (RejectedExecutionException stopped) { if (!closed) throw stopped; }
    }
    VoiceJob startVoice(String text, java.util.function.Consumer<JSONObject> observer) {
        VoiceJob job = new VoiceJob(text, observer);
        liveJobs.add(job);
        schedule(() -> job.submit(null));
        return job;
    }
    private void reportVoice(JSONArray results) throws JSONException {
        for (int i = 0; i < results.length(); ++i) {
            JSONObject item = results.getJSONObject(i);
            long id = item.getLong("id");
            VoiceJob job = voice.get(id);
            if (job == null) continue;
            // The final browser evidence is published by the task's
            // cleanup below. Wait for that handoff before notifying chat.
            if (item.getBoolean("finished") && running.containsKey(id)) continue;
            if (item.getBoolean("finished")) voice.remove(id);
            String status = item.getString("status");
            if (!status.equals(job.status)) {
                job.status = status;
                job.post(item);
            }
        }
    }
    private void scan() {
        if (closed)
            return;
        try {
            JSONArray active = new JSONArray();
            for (Long id : running.keySet())
                active.put(id);
            JSONArray watch = new JSONArray();
            for (VoiceJob job : voice.values()) {
                PlatformTask task=running.get(job.id);
                watch.put(new JSONObject().put("id", job.id).put("key", job.key)
                    .put("waiting_for",task!=null && task.voiceBrowser() ? task.waitingFor : 0));
            }
            JSONObject plan =
                data(new JSONObject()
                         .put("action", "plan")
                         .put("active", active)
                         .put("voice", watch)
                         .put("recover", !recovered)
                         .put("allowed", host.workersAllowed())
                         .put("authenticated", authenticated()));
            recovered = true;
            workers = plan.getJSONArray("workers");
            reportVoice(plan.getJSONArray("voice"));
            problem = "";
            JSONArray cancel = plan.getJSONArray("cancel");
            for (int i = 0; i < cancel.length(); i++) {
                PlatformTask task = running.get(cancel.getLong(i));
                if (task != null)
                    task.cancel();
            }
            JSONArray start = plan.getJSONArray("start");
            for (int i = 0; i < start.length(); i++) {
                JSONObject entry = start.getJSONObject(i);
                long id = entry.getLong("id");
                PlatformTask task = new PlatformTask(host, root, id, null);
                VoiceJob speech=voice.get(id);
                if (speech!=null && !speech.detached && host.browser!=null) {
                    task.voiceJob=speech;
                    // Keep Browser 1 available to the chat. Concurrent
                    // requests get distinct optional profiles. Reservation
                    // here is a name only, never permission to see the tab.
                    int count=BrowserPage.profilesAvailable() ? BrowserSessions.COUNT : 1;
                    for (int n=2;n<=count;n++) {
                        boolean used=host.browser.tabs[n-1].busy();
                        for (PlatformTask activeJob:running.values())
                            if (activeJob.voiceBrowser() && activeJob.voiceSlot==n) used=true;
                        if (!used) { task.voiceSlot=n; break; }
                    }
                }
                running.put(id, task);
                JSONArray fixture =
                    fixtures == null ? null : fixtures.optJSONArray(Long.toString(id));
                final JSONArray replies =
                    fixtures != null && fixture == null ? new JSONArray() : fixture;
                threads.execute(() -> {
                    boolean completed=false;
                    try {
                        task.run("open_worker", new JSONObject(), entry, replies,
                                 (state, cards) -> changed.run());
                        completed=true;
                    } catch (Exception error) {
                        if (!closed)
                            problem = MainActivity.safe(error);
                    } finally {
                        if (task.browserAttempts!=0 && host.browser!=null) {
                            if (completed && task.voiceBrowser()) host.browser.voiceResult(task);
                            host.browser.finish(task,completed);
                        }
                        running.remove(id, task);
                        changed.run();
                        schedule(this::scan);
                    }
                });
            }
            changed.run();
        } catch (Exception error) {
            if (!closed) {
                problem = MainActivity.safe(error);
                changed.run();
            }
        }
    }
    void action(String action, long id) {
        if (closed)
            return;
        if ("cancel".equals(action)) {
            PlatformTask task=running.get(id);
            if (task!=null) task.cancel();
        }
        schedule(() -> {
            try {
                data(action, id);
                scan();
            } catch (Exception e) {
                problem = MainActivity.safe(e);
                changed.run();
            }
        });
    }
    void messages(long id, java.util.function.Consumer<JSONArray> done) {
        if (closed)
            return;
        schedule(() -> {
            JSONArray rows = new JSONArray();
            try {
                rows = data("messages", id).getJSONArray("messages");
            } catch (Exception e) {
                problem = MainActivity.safe(e);
            }
            done.accept(rows);
        });
    }
    public void close() {
        closed = true;
        for (VoiceJob job : liveJobs) job.admission.close();
        liveJobs.clear();
        for (PlatformTask task : running.values())
            task.close();
        timer.shutdownNow();
        threads.shutdown();
    }
}
