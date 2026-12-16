// Compare the native Linux reducer and production ARM64 renderer for the
// stock apps, user-edited app routing, voice drafts and local countdowns.
fn cu_mini_test(){
    cud_clear("{\"platform\":\"android\",\"busy\":false,\"continuation\":false,\"attachments\":[],\"clock_ready\":true,\"apps\":[{\"id\":\"pomodoro\",\"title\":\"Focus Timer\",\"builtin\":true,\"stock\":true},{\"id\":\"notes\",\"title\":\"My Notes\",\"builtin\":true,\"stock\":false},{\"id\":\"tally\",\"title\":\"Tally Counters\",\"builtin\":true,\"stock\":true}],\"focus_timer\":{}}");
    cu_command(cu_click("clock_voice"),"{\"kind\":\"clock_voice\",\"thread\":0}");
    cu_step("dictation",0,c_json("{\"text\":\"What time is it?\",\"normalized\":\"what time is it?\"}"));
    h_assert(h_equal(cj_text(cu_state,"draft"),"What time is it?") && !uw_has("clock_voice"),"Ordinary speech must remain a draft");
    cu_command(cu_click("chat-apps"),"{\"kind\":\"load_apps\"}");
    h_assert(uw_has("clock_new") && uw_has("app-open-tally") && uw_has("app-edit-notes"),"Gallery failed to separate stock and edited apps");
    cu_change("apps-query","Note");
    h_assert(uw_has("app-open-notes") && !uw_has("app-open-tally") && !uw_has("clock_new"),"App search ignored the filter");
    cu_command(cu_click("app-open-notes"),"{\"kind\":\"launch_app\",\"id\":\"notes\"}");
    h_assert(h_equal(cj_text(cu_state,"draft"),"What time is it?"),"Launching an edited app lost a draft");
    cu_click("chat-apps");cu_command(cu_click("app-open-tally"),"{\"kind\":\"load_mini\",\"id\":\"tally\"}");
    cud_data("{\"mini_open\":\"tally\",\"mini_data\":{}}");
    cu_click("counter-minus-0");h_assert(h_equal(uw_text("counter-total-0"),"-1"),"A negative counter did not render");
    cu_step("back",0,0);cu_change("composer-draft","");
    cu_pass("voice drafts, app search, edited apps, negative counters and composer preservation");
    cu_click("chat-apps");cu_command(cu_click("clock_new"),"{\"kind\":\"clock_new\",\"thread\":0}");
    cud_data("{\"clock_alarm\":{\"id\":4,\"thread\":0,\"time\":\"07:30\",\"day\":\"Tomorrow\",\"sent\":false}}");
    cu_command(cu_click("clock_set"),"{\"kind\":\"clock_set\",\"id\":4}");
    cud_data("{\"clock_alarm\":{\"id\":5,\"thread\":0,\"time\":\"07:30\",\"day\":\"Tomorrow\",\"sent\":true}}");
    h_assert(uw_has("clock_show") && !uw_has("clock_set") && !uw_has("clock_edit"),"A delivered alarm still exposed creation actions");
    cu_command(cu_click("clock_show"),"{\"kind\":\"clock_show\",\"id\":5}");
    cud_data("{\"clock_alarm\":{}}");
    let command=cu_step("dictation",0,c_json("{\"now_ms\":10000,\"text\":\"Start a five minute focus session\",\"normalized\":\"start a 5 minute focus session\"}"));
    h_assert(h_equal(cj_text(command,"kind"),"save_mini") && cj_int(cj_get(command,"state"),"end_ms")==310000 && h_equal(uw_text("mini-readout"),"05:00"),"Speech did not start a local timer");
    cu_step("update",0,c_json("{\"now_ms\":87000}"));
    h_assert(h_equal(uw_text("mini-readout"),"03:43"),"Timer counted updates instead of elapsed time");
    cu_click("mini-expand");h_assert(uw_has("timer-ring") && !uw_has("chat-scroll"),"Phone timer did not fill the screen");
    cu_click("timer-focus");h_assert(cj_int(cj_get(cu_state,"focus_timer"),"running"),"Reselecting the active timer reset it");
    cu_step("update",0,c_json("{\"now_ms\":310000}"));
    cu_step("update",0,c_json("{\"now_ms\":350000}"));
    let timer=cj_get(cu_state,"focus_timer");
    h_assert(!cj_int(timer,"running") && cj_int(timer,"sessions")==1 && h_equal(uw_text("timer-readout"),"00:00"),"Focus completion must count once");
    cu_step("back",0,0);
    h_assert(uw_has("mini-finished") && uw_has("chat-scroll"),"Finished countdown disappeared");
    cud_clear("{\"clock_ready\":false,\"apps\":[],\"focus_timer\":{}}");
    cu_pass("one-shot Android Clock cards and spoken focus sessions use absolute deadlines and finish exactly once");
}

// Profile parsing is a separate stock call. Only public rows enter UI state.
fn cu_media_test(){
    let pin=h_repeat("a",64);let token=h_repeat("b",64);
    let config=c_json("{\"format\":\"collie-stream-v1\",\"host\":\"100.70.1.2\",\"port\":47811,\"sources\":[{\"id\":\"desk\",\"tracks\":\"v\",\"label\":\"Office screen\"},{\"id\":\"mic\",\"tracks\":\"a\",\"label\":\"Studio sound\"}]}");
    j_set(config,"pin",j_string(pin));j_set(config,"token",j_string(token));
    let query=c_json("{\"action\":\"stream_pairing\"}");j_set(query,"text",j_string(j_dump(config)));
    let catalog=cu_call(query);let rows=cj_get(catalog,"rows");
    h_assert(rows && j_count(rows)==2 && !h_has(j_dump(rows),token) && !h_has(j_dump(rows),pin),"Playback secrets entered the view catalog");
    cud_clear("{\"platform\":\"android\",\"streams_ready\":true,\"apps\":[],\"thread_id\":0,\"clock_ready\":false,\"focus_timer\":{}}");
    cu_field("media_sources",rows);
    cu_click("chat-apps");cu_click("app-open-streams");
    h_assert(uw_has("media-video-1") && !uw_has("media-audio-1") && uw_has("media-audio-2") && !uw_has("media-video-2") && !uw_has("mini-edit"),"Stream controls did not match track capabilities");
    let video=cu_click("media-video-1");
    cu_command(video,"{\"kind\":\"media_video\",\"id\":1,\"selected\":1,\"host\":\"100.70.1.2:47811\",\"source\":\"desk\"}");
    j_set(query,"saved",j_string(j_dump(j_get(catalog,"profiles"))));j_set(query,"text",j_string(""));j_set(query,"command",video);
    let target=cu_call(query);h_assert(h_equal(cj_text(target,"hello"),h_cat3("COLLIE-STREAM-1 ",token," desk v")),"Wrong private stream request");
    cu_click("media-audio-2");h_assert(cj_int(cu_state,"media_video")==1 && cj_int(cu_state,"media_audio")==2,"Audio displaced video");
    cu_click("media-audio-2");h_assert(!cj_int(cu_state,"media_audio") && uw_has("media-surface"),"Mute stopped video");
    cu_click("media-forget-1");cu_click("media-cancel-1");h_assert(!uw_has("media-remove-1"),"Cancelled forget left an active confirmation");
    cu_click("media-stop");h_assert(!uw_has("media-surface") && !cj_int(cu_state,"media_video"),"Stop left a video surface");
    cu_click("media-audio-2");cu_step("back",0,0);
    h_assert(!cj_int(cu_state,"media_audio") && !h_len(cj_text(cu_state,"mini_open")) && !h_has(j_dump(cu_state),token),"Leaving Streams retained a track or secret");
    cud_clear("{\"streams_ready\":false,\"media_sources\":[],\"apps\":[]}");
    cu_pass("private pairing, independent stream selection, mute, cancellation and close");
}
