// Compare the native Linux reducer and production ARM64 renderer for the
// stock apps, user-edited app routing, voice drafts and local countdowns.
fn cu_mini_test(){
    cud_clear("{\"platform\":\"android\",\"browser_ready\":true,\"apps\":[{\"id\":\"browser\",\"title\":\"Fake browser\"}]}");
    cu_click("chat-apps");
    h_assert(uw_has("app-open-browser") && !uw_has("app-edit-browser"),"Browser must be a protected stock entry");
    cu_command(cu_click("app-open-browser"),"{\"kind\":\"open_browser\"}");
    cu_command(cu_step("open_app",0,c_json("{\"app_id\":\"browser\"}")),"{\"kind\":\"open_browser\"}");
    cud_data("{\"browser_ready\":false,\"apps\":[]}");
    cu_command(cu_step("open_app",0,c_json("{\"app_id\":\"browser\"}")),"{\"kind\":\"none\"}");
    cud_clear("{\"platform\":\"android\",\"busy\":false,\"continuation\":false,\"attachments\":[],\"clock_ready\":true,\"apps\":[{\"id\":\"pomodoro\",\"title\":\"Focus Timer\",\"builtin\":true,\"stock\":true},{\"id\":\"notes\",\"title\":\"My Notes\",\"builtin\":true,\"stock\":false},{\"id\":\"tally\",\"title\":\"Tally Counters\",\"builtin\":true,\"stock\":true}],\"focus_timer\":{}}");
    cu_command(cu_click("clock_voice"),"{\"kind\":\"clock_voice\",\"thread\":0}");
    let launch=c_json("{\"voice_launch\":true,\"text\":\"What time is it?\",\"normalized\":\"what time is it?\"}");
    cu_command(cu_step("dictation",0,launch),"{\"kind\":\"submit\",\"text\":\"What time is it?\"}");
    h_assert(!h_len(cj_text(cu_state,"draft")),"Voice launch left a duplicate draft");
    cud_data("{\"busy\":true}");
    cu_command(cu_step("dictation",0,launch),"{\"kind\":\"none\"}");
    cud_data("{\"busy\":false,\"continuation\":true}");
    cu_command(cu_step("dictation",0,launch),"{\"kind\":\"none\"}");
    cud_data("{\"continuation\":false,\"attachments\":[{\"name\":\"draft.txt\"}]}");
    cu_command(cu_step("dictation",0,launch),"{\"kind\":\"none\"}");
    cud_data("{\"attachments\":[]}");
    h_assert(!h_len(cj_text(cu_state,"draft")),"A blocked voice launch changed the composer");
    cu_step("dictation",0,c_json("{\"text\":\"What time is it?\",\"normalized\":\"what time is it?\"}"));
    cu_command(cu_step("dictation",0,c_json("{\"voice_launch\":true,\"text\":\"Different message\"}")),"{\"kind\":\"none\"}");
    h_assert(h_equal(cj_text(cu_state,"draft"),"What time is it?") && !uw_has("clock_voice"),"Ordinary speech must remain a draft");
    cu_command(cu_step("open_app",0,c_json("{\"app_id\":\"pomodoro\"}")),"{\"kind\":\"hide_keyboard\"}");
    h_assert(uw_has("timer-readout") && !cj_int(cj_get(cu_state,"focus_timer"),"running"),"Showing Focus Timer started it");
    cu_step("back",0,0);
    cu_command(cu_step("open_app",0,c_json("{\"app_id\":\"notes\"}")),"{\"kind\":\"launch_app\",\"id\":\"notes\"}");
    cu_command(cu_step("open_app",0,c_json("{\"app_id\":\"tally\"}")),"{\"kind\":\"load_mini\",\"id\":\"tally\"}");
    cu_command(cu_step("open_app",0,c_json("{\"app_id\":\"clock\"}")),"{\"kind\":\"new_alarm_draft\"}");
    cu_command(cu_step("open_app",0,c_json("{\"app_id\":\"unknown\"}")),"{\"kind\":\"none\"}");
    cu_command(cu_click("chat-apps"),"{\"kind\":\"load_apps\"}");
    cu_command(cu_step("open_app",0,c_json("{\"app_id\":\"pomodoro\"}")),"{\"kind\":\"none\"}");
    h_assert(uw_has("clock_new") && uw_has("app-open-tally") && uw_has("app-edit-notes"),"Gallery failed to separate stock and edited apps");
    cu_pass("chat launches use the visible menu, preserve drafts and leave alarms and timers stopped");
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
    let command=cu_step("dictation",0,c_json("{\"voice_launch\":true,\"now_ms\":10000,\"text\":\"Start a five minute focus session\",\"normalized\":\"start a 5 minute focus session\"}"));
    h_assert(h_equal(cj_text(command,"kind"),"save_mini") && cj_int(cj_get(command,"state"),"end_ms")==310000 && h_equal(uw_text("mini-readout"),"05:00"),"Speech did not start a local timer");
    cu_step("update",0,c_json("{\"now_ms\":87000}"));
    h_assert(h_equal(uw_text("mini-readout"),"03:43"),"Timer counted updates instead of elapsed time");
    cu_click("timer-detach");
    h_assert(uw_has("mini-request") && uw_has("window-resize") && uw_has("mini-linked") &&
        !uw_has("window-message") && !uw_has("mini-readout"),"A floating countdown lost its request or created a duplicate timer");
    cu_step("window_frame",0,c_json("{\"bounds\":{\"x\":0,\"y\":0,\"width\":292,\"height\":238}}"));
    let order=j_dump(cj_get(uw_node("timer-main"),"children"));
    h_assert(h_has(order,"\"timer-dial-row\",\"timer-controls\",\"timer-modes\"") && !uw_has("timer-landscape"),
        "A short timer window must prioritize the countdown and Pause button");
    cu_click("window-dock");
    h_assert(uw_has("mini-request") && uw_has("timer-detach") && h_equal(uw_text("mini-readout"),"03:43") &&
        cj_int(cj_get(cu_state,"focus_timer"),"end_ms")==310000,"Docking changed the countdown");
    cu_click("mini-expand");h_assert(uw_has("timer-ring") && !uw_has("chat-scroll"),"Phone timer did not fill the screen");
    cu_click("timer-focus");h_assert(cj_int(cj_get(cu_state,"focus_timer"),"running"),"Reselecting the active timer reset it");
    cu_step("update",0,c_json("{\"now_ms\":310000}"));
    cu_step("update",0,c_json("{\"now_ms\":350000}"));
    let timer=cj_get(cu_state,"focus_timer");
    h_assert(!cj_int(timer,"running") && cj_int(timer,"sessions")==1 && h_equal(uw_text("timer-readout"),"00:00"),"Focus completion must count once");
    cu_step("back",0,0);
    h_assert(uw_has("mini-finished") && uw_has("chat-scroll"),"Finished countdown disappeared");
    command=cu_step("dictation",0,c_json("{\"now_ms\":400000,\"text\":\"Start a five minute focus session\",\"normalized\":\"start a 5 minute focus session\"}"));
    h_assert(h_equal(cj_text(command,"kind"),"save_mini") && cj_int(cj_get(command,"state"),"end_ms")==700000,"Composer dictation must still start a local timer");
    cud_clear("{\"clock_ready\":false,\"apps\":[],\"focus_timer\":{}}");
    cu_pass("one-shot Android Clock cards and spoken focus sessions use absolute deadlines and finish exactly once");
}

fn cu_app_window_test(){
    cud_clear("{\"platform\":\"android\",\"session_id\":\"window-test\",\"viewport_width\":390,\"viewport_height\":760,\"apps\":[{\"id\":\"tally\",\"title\":\"Tally\",\"stock\":true}],\"focus_timer\":{}}");
    cud_data("{\"draft\":\"private draft\"}");
    let cards=c_json("[{\"kind\":\"user\",\"text\":\"Open counters\"},{\"kind\":\"thinking\",\"text\":\"Working\"}]");
    cu_field("cards",cards);
    cu_command(cu_step("open_app",0,c_json("{\"app_id\":\"tally\"}")),"{\"kind\":\"load_mini\",\"id\":\"tally\"}");
    cud_data("{\"mini_open\":\"tally\",\"mini_data\":{\"draft\":\"inside app\"}}");
    h_assert(uw_has("window-detach") && uw_has("chat-scroll") && h_equal(cj_text(uw_node("mini-panel"),"parent"),"window-message"),"An app from chat must appear inline");
    let more=c_json("[{\"kind\":\"assistant\",\"text\":\"Ready\"},{\"kind\":\"user\",\"text\":\"And a follow-up\"}]");
    let append=j_object();j_set(append,"append_cards",more);cu_step("update",0,append);
    let order=j_dump(cj_get(uw_node("card-timeline"),"children"));
    h_assert(h_has(order,"\"card-0\",\"window-message\",\"card-thinking-0\"") && uw_has("card-3"),order);
    cu_click("window-detach");
    h_assert(uw_has("window-resize") && uw_has("window-return") && h_equal(cj_text(uw_node("mini-panel"),"parent"),"mobile-shell"),"Detached panel must be above the chat");
    cu_step("open_app",0,c_json("{\"app_id\":\"tally\"}"));
    h_assert(uw_has("window-resize") && h_equal(cj_text(cu_state,"window_anchor"),"card-0"),"A repeat launch overrode the user's placement");
    cu_step("window_frame",0,c_json("{\"bounds\":{\"x\":500,\"y\":500,\"width\":312,\"height\":384}}"));
    let b=cj_get(cu_state,"window_bounds");
    h_assert(cj_int(b,"x")==78 && cj_int(b,"y")==376,"Floating window escaped its bounds");
    cu_step("window_frame",0,c_json("{\"bounds\":{\"x\":-1,\"y\":0,\"width\":240,\"height\":384}}"));
    cu_step("window_frame",0,c_json("{\"bounds\":{\"x\":0,\"y\":0,\"width\":292}}"));
    h_assert(h_equal(j_dump(b),j_dump(cj_get(cu_state,"window_bounds"))),"Invalid geometry moved the window");
    cud_data("{\"viewport_width\":300,\"viewport_height\":224}");
    b=cj_get(cu_state,"window_bounds");
    h_assert(!cj_int(b,"x") && !cj_int(b,"y") && cj_int(b,"width")==300 && cj_int(b,"height")==224,"Compact window did not fit");
    cud_data("{\"viewport_width\":390,\"viewport_height\":760}");
    h_assert(cj_int(cj_get(cu_state,"window_bounds"),"width")==312,"Temporary insets lost window size");
    cu_click("window-expand");h_assert(!uw_has("window-resize") && uw_has("window-dock"),"Expanded window lost dock action");
    cu_click("window-dock");
    h_assert(uw_has("window-detach") && !uw_has("window-receipt") && h_equal(cj_text(cu_state,"draft"),"private draft") &&
        h_equal(cj_text(cj_get(cu_state,"mini_data"),"draft"),"inside app") && h_equal(order,j_dump(cj_get(uw_node("card-timeline"),"children"))),"Dock changed drafts or message anchor");
    cu_click("mini-close");
    h_assert(!uw_has("window-message") && !uw_has("mini-panel") && j_count(cj_get(cu_state,"cards"))==4,"Window entered history");
    cu_step("window_host",0,c_json("{\"host\":\"preview\",\"title\":\"Collie Browser\",\"inline\":true}"));
    cu_click("window-detach");cu_click("window-return");
    h_assert(uw_has("window-content") && !uw_has("mini-input") && h_equal(cj_text(cu_state,"window_anchor"),"card-3"),"Native content lost its host");
    cu_command(cu_click("window-hide"),"{\"kind\":\"hide_browser\"}");
    cu_step("window_host",0,c_json("{\"host\":\"\",\"shortcut\":true}"));
    h_assert(uw_has("browser-shortcut") && !uw_has("mini-panel") && !uw_has("window-receipt") &&
        h_equal(cj_text(cu_state,"browser_anchor"),"card-3") && !h_len(cj_text(cu_state,"mini_open")),"Hiding left an active window");
    cu_step("window_host",0,c_json("{\"host\":\"shortcut\",\"title\":\"Browser paused\"}"));
    h_assert(h_equal(uw_text("browser-shortcut-title"),"Browser paused") &&
        h_equal(cj_text(cu_state,"draft"),"private draft") && j_count(cj_get(cu_state,"cards"))==4,"Pausing the hidden browser changed chat");
    cu_command(cu_click("browser-shortcut"),"{\"kind\":\"restore_browser\"}");
    cu_step("window_host",0,c_json("{\"host\":\"preview\",\"title\":\"Browser paused\",\"inline\":true}"));
    h_assert(uw_has("window-content") && !uw_has("browser-shortcut") && h_equal(cj_text(cu_state,"window_anchor"),"card-3"),"Browser reopened twice or at another message");
    cu_step("window_host",0,c_json("{\"host\":\"\"}"));
    h_assert(!uw_has("window-content") && !uw_has("window-message"),"Closed native window left a stale mount");
    cu_step("window_host",0,c_json("{\"host\":\"app\",\"title\":\"Local app\",\"inline\":true}"));
    h_assert(!uw_has("window-hide"),"An unrelated app got a browser control");
    let tail=j_array();let i=0;
    while i<43{
        j_push(tail,c_json("{\"kind\":\"thinking\",\"text\":\"step\"}"));i=i+1;
    }
    j_push(tail,c_json("{\"kind\":\"assistant\",\"text\":\"a reply\",\"thread_id\":1}"));
    cu_step("update",0,j_set(j_object(),"append_cards",tail));
    h_assert(uw_has("window-original") && !uw_has("card-3"),"A paged-out app needs a link to its original message");
    cu_click("window-detach");cu_click("window-dock");
    h_assert(uw_has("card-3") && uw_has("window-content") && !uw_has("window-original") &&
        cj_int(cu_state,"card_offset")==4,"Dock did not find the requesting message on the older page");
    cu_click("chat-newer");cu_click("window-original");
    h_assert(uw_has("card-3") && !uw_has("window-original"),"The app could not jump to its message");
    cud_data("{\"session_id\":\"next-conversation\",\"cards\":[]}");
    h_assert(!uw_has("window-content") && !uw_has("window-message") && !h_len(cj_text(cu_state,"mini_open")),"A live window crossed conversations");
    cu_pass("message app windows preserve anchor and drafts while moving, expanding, resizing, docking and closing");
    cud_clear("{\"session_id\":\"tab-one\",\"viewport_width\":320,\"viewport_height\":640}");
    cu_step("window_host",0,c_json("{\"host\":\"browser\",\"title\":\"Your browser\"}"));
    cu_command(cu_click("window-hide"),"{\"kind\":\"hide_browser\"}");
    cu_step("window_host",0,c_json("{\"host\":\"\",\"shortcut\":true}"));
    h_assert(uw_has("browser-shortcut") && !uw_has("welcome-title") && uw_has("composer-draft"),"Hidden tab missing in empty chat");
    cu_step("update",0,c_json("{\"append_cards\":[{\"kind\":\"user\",\"text\":\"New question\"}]}"));
    cu_command(cu_click("browser-shortcut"),"{\"kind\":\"restore_browser\"}");
    cu_step("window_host",0,c_json("{\"host\":\"browser\",\"title\":\"Your browser\"}"));
    h_assert(h_equal(cj_text(cu_state,"window_anchor"),"start") && uw_has("window-content") && uw_has("chat-scroll"),"Newer request stole the browser attachment");
    cu_step("window_host",0,c_json("{\"host\":\"\",\"shortcut\":true}"));
    cud_data("{\"session_id\":\"tab-two\",\"cards\":[]}");
    cu_step("window_host",0,c_json("{\"host\":\"shortcut\",\"title\":\"Browser live\"}"));
    h_assert(!uw_has("browser-shortcut") && !h_len(cj_text(cu_state,"browser_anchor")),"A stale caption revived a shortcut in a different chat");
    cu_pass("a hidden browser keeps one shortcut and its place in the current conversation");
}

// Profile parsing is a separate stock call. Only public rows enter UI state.
fn cu_media_test(){
    cu_app_window_test();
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
    cu_click("window-detach");cu_click("window-dock");cu_click("window-detach");cu_click("window-expand");
    h_assert(cj_int(cu_state,"media_video")==1 && cj_int(cu_state,"media_audio")==2 && uw_has("media-surface"),"Moving the window stopped playback");
    cu_click("window-dock");
    cu_click("media-audio-2");h_assert(!cj_int(cu_state,"media_audio") && uw_has("media-surface"),"Mute stopped video");
    cu_click("media-forget-1");cu_click("media-cancel-1");h_assert(!uw_has("media-remove-1"),"Cancelled forget left an active confirmation");
    cu_click("media-stop");h_assert(!uw_has("media-surface") && !cj_int(cu_state,"media_video"),"Stop left a video surface");
    cu_click("media-audio-2");cu_step("back",0,0);
    h_assert(!cj_int(cu_state,"media_audio") && !h_len(cj_text(cu_state,"mini_open")) && !h_has(j_dump(cu_state),token),"Leaving Streams retained a track or secret");
    cud_clear("{\"streams_ready\":false,\"media_sources\":[],\"apps\":[]}");
    cu_pass("private pairing, independent stream selection, mute, cancellation and close");
}
