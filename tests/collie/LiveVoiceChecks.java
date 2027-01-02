package org.flexscript.collie;

import android.Manifest;
import android.content.pm.PackageManager;
import android.os.SystemClock;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.util.Collections;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;
import org.json.JSONArray;
import org.json.JSONObject;
import org.webrtc.*;
import org.webrtc.audio.JavaAudioDeviceModule;
import static org.flexscript.collie.ClockVoiceTest.check;

/** Separate instrumentation APK only. Two real WebRTC peers, no provider
 * credentials, no remote server, and a deterministic Collie agent reply. */
public final class LiveVoiceChecks extends MainActivity {
    private static final String REQUEST = "How many tasks are open?";
    private static final String MAIN = "Check my calendar for tomorrow.";
    private static final String SLOW = "Check my reading list.";
    private static final String FAST = "What is six times seven?";
    private static final String STOP = "Count the notes.";
    private static final String LATE = "Read the shopping list.";
    private static final String NORTH = "Check the north browser screen.";
    private static final String TYPED = "What does A0042 mean in Finnish?";
    private static final String UNMUTED = "Which gate should I go to?";
    private static final String SOUTH = "Check the south browser screen.";
    private final CountDownLatch north=new CountDownLatch(1),south=new CountDownLatch(1),
        releaseNorth=new CountDownLatch(1),releaseSouth=new CountDownLatch(1);
    private LocalPeer other = new LocalPeer();
    private final CountDownLatch foreground = new CountDownLatch(1), slow = new CountDownLatch(1),
        fast = new CountDownLatch(1), cancelled = new CountDownLatch(1), late = new CountDownLatch(1);
    private final CountDownLatch releaseForeground = new CountDownLatch(1), releaseSlow = new CountDownLatch(1),
        releaseFast = new CountDownLatch(1), releaseLate = new CountDownLatch(1);
    private final AtomicInteger started = new AtomicInteger(), tools = new AtomicInteger();
    private final AtomicInteger recorded = new AtomicInteger(), played = new AtomicInteger();
    private volatile LivePeer peer;
    private volatile boolean refuse, androidMic;
    private volatile int turns;

    @Override LivePeer livePeer(LivePeer.Listener listener) {
        StreamPeer.initialize(this);
        LivePeer.Signal signal = refuse ? new LivePeer.Signal() {
            public String exchange(JSONObject offer) throws Exception { throw new IOException("test-only failure"); }
            public void cancel() {}
        } : other;
        peer = new LivePeer(this, signal, new JSONArray(), listener, JavaAudioDeviceModule.builder(this)
            .setSamplesReadyCallback(samples -> recorded.incrementAndGet())
            .setPlaybackSamplesReadyCallback(samples -> played.incrementAndGet()));
        return peer;
    }

    @Override boolean needsChatLogin() { return false; }
    @Override Runnable listenForCall(android.speech.RecognitionListener mic) {
        check(refuse && !androidMic && !peer.isAlive(), "overlapping microphones");
        androidMic = true;
        mic.onReadyForSpeech(new android.os.Bundle());
        return () -> androidMic = false;
    }
    @Override void turn(String text, JSONArray unused) throws Exception {
        ++turns;
        if (UNMUTED.equals(text)) {
            super.turn(text,new JSONArray().put(answer("Gate seven.")));
            return;
        }
        if (TYPED.equals(text)) {
            super.turn(text,new JSONArray().put(answer("A0042 is a code.")));
            return;
        }
        if (NORTH.equals(text)) {
            super.turn(text,new JSONArray().put(browse(1)).put(answer("North verified.")));
            return;
        }
        if (!REQUEST.equals(text) && !MAIN.equals(text)) throw new IOException("unexpected delegation text");
        super.turn(text, new JSONArray().put(answer(MAIN.equals(text) ? "Calendar checked." : "There are **seven** open tasks.")));
    }

    private JSONObject browse(int slot) throws Exception {
        String program="fn main(){if !browser_open("+slot+"){return 1;}"+
            "let w=browser_start("+slot+",\"Check studio "+slot+"\",\"Verify the screen\",4);"+
            "if !w || !delegate_wait(w){return 2;}return 0;}";
        JSONObject call=new JSONObject().put("type","custom_tool_call").put("id","ctc_browser"+slot)
            .put("call_id","call_browser"+slot).put("name","flexscript").put("input",program);
        JSONObject response=new JSONObject().put("status","completed").put("output",new JSONArray().put(call));
        return new JSONObject().put("type","response.completed").put("response",response);
    }

    private void verifyScreen(JSONArray messages,int slot) throws Exception {
        JSONObject call=messages.getJSONObject(messages.length()-1);
        check(("call_browser"+slot).equals(call.getString("call_id")),"mixed browser replies");
        JSONObject out=new JSONObject(call.getString("output"));
        check(out.optInt("exit_code",-1)==0 && out.getString("stdout").contains("studio "+slot),"wrong browser result "+out);
    }

    private JSONObject answer(String text) throws Exception {
        JSONObject part = new JSONObject().put("type", "output_text").put("text", text);
        JSONObject msg = new JSONObject().put("type", "message").put("role", "assistant")
            .put("content", new JSONArray().put(part));
        JSONObject response = new JSONObject().put("status", "completed").put("output", new JSONArray().put(msg));
        return new JSONObject().put("type", "response.completed").put("response", response).put("_delay_ms", 300);
    }

    private static void hold(PlatformTask job, CountDownLatch ready, CountDownLatch gate) throws Exception {
        ready.countDown();
        long end = SystemClock.uptimeMillis() + 90000;
        while (!gate.await(50, TimeUnit.MILLISECONDS)) {
            job.check();
            if (SystemClock.uptimeMillis() > end) throw new IOException("test gate timeout");
        }
    }

    @Override JSONObject responseAt(JSONObject body, boolean compact, JSONArray fixture, int index,
            java.io.File root, JSONObject base, PlatformTask job) throws Exception {
        if (job.id == 0 && turns == 2) hold(job, foreground, releaseForeground);
        if (base.optBoolean("delegated")) {
            JSONArray content=body.getJSONArray("input").getJSONObject(0).getJSONArray("content");
            JSONObject image=content.getJSONObject(1);
            String wire=content.getJSONObject(0).getString("text");
            check("input_image".equals(image.getString("type")) &&
                image.getString("image_url").startsWith("data:image/jpeg;base64,"),"missing browser pixels");
            int slot=wire.contains("Check studio 1") ? 1 : 2;
            check(wire.contains("Check studio "+slot) && !wire.contains("Check studio "+(3-slot)),"mixed goals");
            if (slot==1) hold(job,north,releaseNorth); else hold(job,south,releaseSouth);
            JSONObject reply=answer("[\"done\",\"studio "+slot+"\"]");
            reply.getJSONObject("response").put("model","gpt-6.1-terra")
                .getJSONArray("output").getJSONObject(0).put("status","completed");
            fixture=new JSONArray().put(reply);
        } else if (job.id>0 && job.voiceBrowser() && SOUTH.equals(job.voiceJob.browserRequest())) {
            check(job.voiceSlot==2 && body.getString("instructions").contains("browser_open(2)"),"voice browser assignment");
            if (index>0) verifyScreen(base.getJSONArray("messages"),2);
            fixture=new JSONArray().put(browse(2)).put(answer("South verified."));
        } else if (job.id==0 && turns==3 && index>0) {
            verifyScreen(base.getJSONArray("messages"),1);
        } else if (job.id > 0) {
            JSONArray messages = base.getJSONArray("messages");
            String task = messages.getJSONObject(0).getString("content");
            if (index == 0) {
                if (messages.length() != 1) throw new IOException("worker inherited another task");
                started.incrementAndGet();
            }
            fixture = new JSONArray();
            if (SLOW.equals(task)) {
                hold(job, slow, releaseSlow);
                fixture.put(answer("Reading list checked."));
            } else if (FAST.equals(task)) {
                if (index == 0) {
                    hold(job, fast, releaseFast);
                    JSONObject tool = new JSONObject().put("type", "custom_tool_call").put("id", "ctc_calc")
                        .put("call_id", "call_calc").put("name", "flexscript")
                        .put("input", "fn main(){let n=6*7;let p=alloc(2);store8(p,48+n/10);store8(p+1,48+n%10);db_io(0,1,p,2);return 0;}");
                    JSONObject response = new JSONObject().put("status", "completed").put("output", new JSONArray().put(tool));
                    fixture.put(new JSONObject().put("type", "response.completed").put("response", response));
                } else {
                    JSONObject tool = messages.getJSONObject(messages.length()-1);
                    if (!"custom_tool_call_output".equals(tool.getString("type")) || !"call_calc".equals(tool.getString("call_id")))
                        throw new IOException("wrong calculator call");
                    JSONObject observation = new JSONObject(tool.getString("output"));
                    if (!"42".equals(observation.getString("stdout")) || observation.getInt("exit_code") != 0)
                        throw new IOException("missing calculator output");
                    tools.incrementAndGet();
                    fixture.put(1, answer("Six times seven is **42**."));
                }
            } else if (STOP.equals(task)) {
                hold(job, cancelled, new CountDownLatch(1));
            } else if (LATE.equals(task)) {
                hold(job, late, releaseLate);
                fixture.put(answer("Shopping list ready."));
            } else throw new IOException("wrong background transcript");
        }
        if (fixture == null) throw new IOException("this test never contacts providers");
        return super.responseAt(body, compact, fixture, index, root, base, job);
    }

    private void expect(String id, String answer) throws Exception {
        String wire = other.messages.poll(16, TimeUnit.SECONDS);
        check(wire != null, "no answer for " + id + ", started " + started + ", tools " + tools);
        JSONObject reply = new JSONObject(wire);
        check("delegation.context.append".equals(reply.getString("type")) && "speakable".equals(reply.getString("channel")) &&
            id.equals(reply.getString("delegation_item_id")) &&
            answer.equals(reply.getJSONArray("content").getJSONObject(0).getString("text")), "unexpected reply for " + id + " " + wire);
    }

    private void checkTranscript() throws Exception {
        java.io.File file = new java.io.File(voiceWorkers().root, "session.json");
        JSONObject state = new JSONObject(read(new java.io.FileInputStream(file), 8388608));
        String[] sequence = { MAIN, SLOW, FAST, "Are you still there?", "Yes, I’m here.",
            "Task 2\n\nSix times seven is **42**.", "Task 1\n\nReading list checked.", "Calendar checked." };
        JSONArray cards = state.getJSONArray("cards");
        int next = 0;
        for (int i = 0; i < cards.length(); i++) {
            JSONObject card = cards.getJSONObject(i);
            String text = card.optString("text");
            check(!"Hang up.".equals(text) && !"untrusted rewrite".equals(text), "unexpected transcript");
            for (int j = 0; j < sequence.length; j++) if (sequence[j].equals(text)) {
                check(next == j, "saved call order " + j + " when expecting " + next);
                check(card.optString("local_stamp").length() == 16, "missing call time " + j);
                ++next;
            }
        }
        check(next == sequence.length, "missing saved call message " + next);
        for (String key : new String[] {"archive", "messages"}) {
            JSONArray items = state.getJSONArray(key);
            for (int j = 5; j <= 6; j++) {
                int count = 0;
                for (int i = 0; i < items.length(); i++)
                    if (sequence[j].equals(items.getJSONObject(i).optString("content"))) ++count;
                check(count == 1, "wrong task result count in " + key);
            }
        }
    }

    private void multitask(ClockVoiceTest test) throws Exception {
        test.runOnMainSync(() -> {
            voiceWorkers().fixtures = new JSONObject();
            try { savePermission("workers", "ask"); }
            catch (Exception failure) { throw new IllegalStateException(failure); }
        });
        other.request("main", MAIN);
        check(foreground.await(10, TimeUnit.SECONDS), "foreground model did not start");
        other.request("books", SLOW);
        test.await("Allow access?", false);
        check(started.get() == 0, "background task ran before grant");
        test.await("Mute microphone", true);
        test.await("Mic muted", false);
        test.await("Unmute microphone", true);
        test.await("Allow requested access", true);
        check(slow.await(12, TimeUnit.SECONDS), "first worker did not run");
        other.request("calc", FAST);
        other.request("calc", FAST);
        check(fast.await(12, TimeUnit.SECONDS) && started.get() == 2, "independent workers did not overlap");
        test.await("Stop background task 2", false);
        test.await("Hide background tasks", true);
        test.await("Show background tasks", true);
        other.user("talk", "Are you still there?");
        other.assistant("talk", "Yes, I’m here.");
        test.awaitVisible("Yes, I’m here.");
        test.screenshot("live-tasks");
        test.await("Mute microphone", true);
        test.await("Mic muted", false);
        other.user("ignored", "Hang up.");
        releaseFast.countDown();
        expect("work_calc", "Task 2. Six times seven is 42.");
        check(tools.get() == 1, "wrong tool count");
        other.send("{\"type\":\"turn.created\",\"turn\":{\"role\":\"assistant\",\"id\":\"answer_calc\"}}");
        releaseSlow.countDown();
        test.awaitVisible("Task 1\n\nReading list checked.");
        check(other.messages.isEmpty(), "two tasks spoke at once");
        test.screenshot("live-results");
        // Cross the missing-turn timeout while speech is still arriving.
        check(other.messages.poll(8, TimeUnit.SECONDS) == null, "overlapping announcements");
        other.send("{\"type\":\"output_transcript.added\",\"item\":{\"text\":\"Six times seven\"}}");
        check(other.messages.poll(8, TimeUnit.SECONDS) == null, "a long spoken result was cut off");
        other.assistant("calc", "Six times seven is forty-two.");
        expect("work_books", "Task 1. Reading list checked.");
        other.assistant("books", "Reading list checked.");
        test.await("Unmute microphone", true);
        other.request("stop", STOP);
        check(cancelled.await(12, TimeUnit.SECONDS), "cancellable worker never started");
        test.await("Stop background task 3", true);
        expect("work_stop", "Task 3. Task stopped.");
        other.assistant("stop", "Stopped.");
        other.request("late", LATE);
        check(late.await(12, TimeUnit.SECONDS), "late worker never started");
        releaseForeground.countDown();
        expect("work_main", "Calendar checked.");
        test.await("Listening", false);
        checkTranscript();
        check(turns == 2 && started.get() == 4, "duplicate task or unexpected foreground turn");
        test.await("End call", true);
        test.await("Call Collie", false);
        peer.join(6000);
        check(!peer.isAlive(), "old call peer still running");
        other.close();
        other = new LocalPeer();
        test.await("Call Collie", true);
        check(other.open.await(14, TimeUnit.SECONDS), "second WebRTC peer did not open");
        other.send("{\"type\":\"session.started\",\"session\":{}}");
        test.await("Listening", false);
        releaseLate.countDown();
        test.await("Task 4\n\nShopping list ready.", false);
        check(other.messages.poll(500, TimeUnit.MILLISECONDS) == null, "old task leaked into a different call");
    }

    private void typedReply(String question, String answer) throws Exception {
        String wire=other.messages.poll(16,TimeUnit.SECONDS);
        check(wire!=null, "typed call message received no reply");
        JSONObject reply=new JSONObject(wire);
        String text=reply.getJSONArray("content").getJSONObject(0).getString("text");
        check("session.context.append".equals(reply.getString("type")) && "speakable".equals(reply.getString("channel"))
            && !reply.has("delegation_item_id") && text.contains(question) && text.contains(answer), "typed result mismatch");
    }

    private void parallelBrowsers(ClockVoiceTest test) throws Exception {
        test.runOnMainSync(() -> {
            try { savePermission("workers",true); savePermission("internet",true); }
            catch (Exception failure) { throw new IllegalStateException(failure); }
        });
        check(CollieBrowserService.enabled(this),"grant emulator notifications before --webrtc");
        other.request("north",NORTH);
        test.await("Let Collie use your browser?",false);
        test.await("Allow this turn",true);
        check(north.await(12,TimeUnit.SECONDS),"foreground browser never saw its screen");
        int frames=recorded.get();
        test.typeCall(SOUTH,true,"live-typing");
        test.await("Let Collie use Browser 2?",false);
        test.awaitVisible("Allow this turn");
        test.await("Allow this turn",true);
        check(south.await(12,TimeUnit.SECONDS),"second browser never saw its screen");
        test.await("Browser 2, live",true);
        test.await("Browser 2 live",false);
        test.screenshot("live-browsers");
        check(peer.isAlive() && recorded.get()>frames,"approval broke the call");
        releaseSouth.countDown();
        typedReply(SOUTH,"Task 5. South verified.");
        test.await("Browser 1 live",false);
        other.assistant("south","South verified.");
        releaseNorth.countDown();
        expect("work_north","North verified.");
        other.assistant("north","North verified.");
        test.await("Listening",false);
        test.await("Open Collie’s browser 2",false);
        test.await("Open Collie’s browser",false);
        check(turns==3 && peer.isAlive(),"browser damaged the active conversation");
        test.await("Mute microphone",true);
        test.await("Mic muted",false);
        test.typeCall(TYPED,false,"live-typing-muted");
        typedReply(TYPED,"A0042 is a code.");
        other.assistant("typed","A0042 is a code.");
        test.await("Mic muted",false);
        test.await("A0042 is a code.",false);
        test.await("Unmute microphone",true);
        test.await("Listening",false);
        check(turns==4 && peer.isAlive() && other.messages.poll(250,TimeUnit.MILLISECONDS)==null,"typed input duplicated or ended call");
    }

    private void typeWhileListening(ClockVoiceTest test) throws Exception {
        test.await("Listening",false);
        test.awaitVisible("Mute microphone");
        int frames=recorded.get();
        test.typeCall(UNMUTED,false,"live-typing-listening");
        typedReply(UNMUTED,"Gate seven.");
        other.assistant("unmuted","Gate seven.");
        test.await("Gate seven.",false);
        test.await("Listening",false);
        test.awaitVisible("Mute microphone");
        check(peer.isAlive() && recorded.get()>frames,"typed input interrupted the live microphone");
        check(turns==5 && other.messages.poll(250,TimeUnit.MILLISECONDS)==null,"extra unmuted turn");
    }

    void exercise(ClockVoiceTest test) throws Exception {
        check(!hasAuthentication(), "requires a signed-out emulator");
        check(checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED, "grant virtual mic");
        test.await("Call Collie", true);
        try {
            check(other.open.await(14, TimeUnit.SECONDS), "control channel did not open: " + other.stage);
            check(recorded.get() == 0, "mic opened before session acknowledgement");
            other.send("{\"type\":\"session.started\",\"session\":{}}");
            test.await("GPT-Live · Talk anytime", false);
            long until = SystemClock.uptimeMillis() + 5000;
            while ((recorded.get() < 5 || played.get() < 5) && SystemClock.uptimeMillis() < until) SystemClock.sleep(40);
            check(recorded.get() >= 5 && played.get() >= 5, "no duplex audio " + recorded + "/" + played);
            other.user("one", "Hello Collie.");
            other.send("{\"type\":\"output_transcript.added\",\"item\":{\"text\":\"Hello!\"}}");
            test.await("Hello!", false);
            other.send("{\"type\":\"turn.done\",\"turn\":{\"role\":\"assistant\",\"id\":\"a1\",\"transcript\":\"Hello!\"}}");
            test.await("Mute microphone", true);
            test.await("Mic muted", false);
            other.user("two", "Hang up.");
            SystemClock.sleep(400);
            test.await("Unmute microphone", true);
            test.await("Listening", false);
            other.open("three");
            String delegated = "{\"type\":\"delegation.created\",\"item\":{\"type\":\"delegation\",\"target\":\"client\"," +
                "\"id\":\"task_1\",\"user_bidi_turn_id\":\"three\",\"content\":[{\"type\":\"input_text\",\"text\":\"untrusted rewrite\"}]}}";
            other.send(delegated);
            other.send(delegated);
            SystemClock.sleep(250);
            check(turns == 0, "task ran on partial speech");
            other.done("three", REQUEST);
            other.done("three", REQUEST);
            String wire = other.messages.poll(14, TimeUnit.SECONDS);
            check(wire != null, "missing result from task, turns " + turns);
            JSONObject reply = new JSONObject(wire);
            check(turns == 1 && "delegation.context.append".equals(reply.getString("type")) &&
                "task_1".equals(reply.getString("delegation_item_id")) &&
                "There are seven open tasks.".equals(reply.getJSONArray("content").getJSONObject(0).getString("text")),
                "wrong delegation response");
            test.await("Listening", false);
            test.screenshot("live-call");
            multitask(test);
            parallelBrowsers(test);
            typeWhileListening(test);
            JSONObject prompt = new JSONObject().put("request_id", 43).put("title", "Model tools and workers")
                .put("operation", "agent_ask").put("detail", "Run a helper for this task.");
            test.runOnMainSync(() -> showPermissionRequest(prompt));
            test.await("Allow access?", false);
            test.await("Mute microphone", true);
            test.await("Mic muted", false);
            test.await("Allow requested access", false);
            test.screenshot("live-approval");
            test.await("Unmute microphone", true);
            test.await("Deny requested access", false);
            test.runOnMainSync(() -> showPermissionRequest(new JSONObject()));
            // Partial speech may be extended or corrected before closing.
            other.open("four");
            other.words("Hang up");
            other.send("{\"type\":\"output_transcript.added\",\"item\":{\"text\":\"Okay\"}}");
            other.words(" the picture.");
            SystemClock.sleep(1200);
            check(peer.isAlive(), "a partial command ended a longer sentence");
            other.done("four", "Hang up the picture.");
            // The provider may delegate a short hang-up and then withhold
            // turn.done until we respond. No task should run in that case.
            other.open("five");
            other.words("Hang");
            other.words(" up");
            other.send(delegated.replace("task_1", "task_end").replace("three", "five"));
            test.await("Call Collie", false);
            peer.join(6000);
            check(!peer.isAlive(), "peer survived hang-up");
            int after = recorded.get();
            SystemClock.sleep(300);
            check(recorded.get() == after && turns == 5, "late input after hang-up");
        } finally { other.close(); }
        refuse = true;
        test.await("Call Collie", true);
        test.await("Use Android speech", false);
        test.screenshot("live-fallback");
        check(!androidMic, "fallback started without permission");
        test.await("Use Android speech", true);
        test.await("Speak to send", false);
        check(androidMic, "fallback never listened");
        test.await("End call", true);
        test.await("Call Collie", false);
        check(!androidMic, "fallback microphone survived hang-up");
    }

    private static final class LocalPeer implements LivePeer.Signal, PeerConnection.Observer, DataChannel.Observer {
        private final CountDownLatch gathered = new CountDownLatch(1), open = new CountDownLatch(1);
        private final LinkedBlockingQueue<String> messages = new LinkedBlockingQueue<>();
        private PeerConnectionFactory factory;
        private PeerConnection pc;
        private AudioSource source;
        private AudioTrack track;
        private volatile DataChannel channel;
        private volatile String stage = "offer";
        public String exchange(JSONObject offer) throws Exception {
            check(offer.length() == 3 && "gpt-live-1.1-codex".equals(offer.getString("model")), "unexpected offer");
            stage = "create";
            PeerConnectionFactory.Options options = new PeerConnectionFactory.Options();
            options.disableNetworkMonitor = true;
            factory = PeerConnectionFactory.builder().setOptions(options).createPeerConnectionFactory();
            PeerConnection.RTCConfiguration config = new PeerConnection.RTCConfiguration(Collections.emptyList());
            config.sdpSemantics = PeerConnection.SdpSemantics.UNIFIED_PLAN;
            pc = factory.createPeerConnection(config, this);
            pc.setAudioRecording(false);
            pc.setAudioPlayout(false);
            source = factory.createAudioSource(new MediaConstraints());
            track = factory.createAudioTrack("silent", source);
            pc.addTrack(track, Collections.singletonList("remote"));
            stage = "answer";
            StreamPeer.Sdp remote = new StreamPeer.Sdp();
            pc.setRemoteDescription(remote, new SessionDescription(SessionDescription.Type.OFFER, offer.getString("sdp")));
            remote.await();
            StreamPeer.Sdp create = new StreamPeer.Sdp();
            pc.createAnswer(create, new MediaConstraints());
            StreamPeer.Sdp local = new StreamPeer.Sdp();
            pc.setLocalDescription(local, create.await());
            local.await();
            stage = "gather";
            if (!gathered.await(6, TimeUnit.SECONDS)) throw new IOException();
            stage = "ICE";
            return pc.getLocalDescription().description;
        }
        void send(String wire) {
            check(channel.send(new DataChannel.Buffer(ByteBuffer.wrap(wire.getBytes(StandardCharsets.UTF_8)), false)),
                "data channel send failed");
        }
        void open(String id) { send("{\"type\":\"turn.created\",\"turn\":{\"id\":\"" + id + "\",\"role\":\"user\"}}"); }
        void words(String text) {
            send("{\"type\":\"input_transcript.added\",\"item\":{\"text\":" + JSONObject.quote(text) + "}}");
        }
        void done(String id, String text) {
            send("{\"type\":\"turn.done\",\"turn\":{\"id\":\"" + id + "\",\"role\":\"user\",\"transcript\":" + JSONObject.quote(text) + "}}");
        }
        void user(String id, String text) { open(id); done(id, text); }
        void request(String id, String text) {
            open(id);
            send("{\"type\":\"delegation.created\",\"item\":{\"type\":\"delegation\",\"target\":\"client\"," +
                "\"id\":\"work_" + id + "\",\"user_bidi_turn_id\":\"" + id + "\",\"content\":[{\"type\":\"input_text\",\"text\":\"untrusted rewrite\"}]}}");
            done(id, text);
        }
        void assistant(String id, String text) {
            send("{\"type\":\"turn.done\",\"turn\":{\"role\":\"assistant\",\"id\":\"answer_" + id +
                "\",\"transcript\":" + JSONObject.quote(text) + "}}");
        }
        public void cancel() {}
        void close() {
            if (channel != null) { channel.unregisterObserver(); channel.close(); channel.dispose(); }
            if (pc != null) pc.dispose();
            if (track != null) track.dispose();
            if (source != null) source.dispose();
            if (factory != null) factory.dispose();
        }
        public void onDataChannel(DataChannel data) {
            channel = data;
            data.registerObserver(this);
            onStateChange();
        }
        public void onStateChange() { if (channel.state() == DataChannel.State.OPEN) open.countDown(); }
        public void onMessage(DataChannel.Buffer b) { messages.offer(StandardCharsets.UTF_8.decode(b.data).toString()); }
        public void onBufferedAmountChange(long before) {}
        public void onIceGatheringChange(PeerConnection.IceGatheringState s) {
            if (s == PeerConnection.IceGatheringState.COMPLETE) gathered.countDown();
        }
        public void onSignalingChange(PeerConnection.SignalingState s) {}
        public void onIceConnectionChange(PeerConnection.IceConnectionState s) { stage = s.name(); }
        public void onIceConnectionReceivingChange(boolean receiving) {}
        public void onIceCandidate(IceCandidate candidate) {}
        public void onIceCandidatesRemoved(IceCandidate[] candidates) {}
        public void onAddStream(MediaStream stream) {}
        public void onRemoveStream(MediaStream stream) {}
        public void onRenegotiationNeeded() {}
    }
}
