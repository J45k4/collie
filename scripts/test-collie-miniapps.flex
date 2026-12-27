// Launch real mini apps, including the PTY, via chat and the Apps gallery.
import "lib/qa-desktop.flex";
global ma_saved=0;
global ma_messages=0;
global ma_term=0;
global ma_note=0;
fn ma_seed(){
    h_setenv("TZ","Europe/Helsinki");h_setenv("SHELL","/bin/sh");h_setenv("ENV","/dev/null");
    qa_select("main");let seed=qa_nav("Main draft");
    let user="What should I tackle first?";let answer="Start with one small task. Set aside 25 minutes to get it done.";
    ma_messages=j_push(qa_one(qa_history("user",user)),qa_history("assistant",answer));
    j_set(seed,"messages",ma_messages);j_set(seed,"archive",ma_messages);
    j_set(seed,"cards",j_push(qa_one(qa_card("user",user)),qa_card("assistant",answer)));
    ma_saved=h_join(qa_session("main",seed),"session.json");
}
fn ma_saved_app(name){return qa_load(h_join(qa_data,h_cat3("mini-",name,".json")));}
fn ma_frames(name,frames){
    qa_replay(name,frames);if qa_capture{j_save(h_join(qa_capture,h_cat(name,".json")),qa_state);}
    h_assert(j_count(j_need(qa_state,"cards"))==2,h_cat("Chat changed by ",name));
    qa_width=1280;qa_height=800;
}
fn ma_run(name){ma_frames(name,65);}
fn ma_open(app){qa_click(25,"chat-apps","apps");qa_click(150,h_cat("app-open-",app),"launch_app");}
fn ma_submit(text){qa_submit(40,"composer-draft","draft",text);}
fn ma_click(box){
    qa_click(30,"chat-apps","apps");qa_tap(180,j_n(box,"x")+j_n(box,"width")/2,j_n(box,"y")+j_n(box,"height")/2);
}
fn ma_pair(){
    ma_open("terminal");qa_type(300,"v=SECRET_MARKER\n");qa_click(440,"terminal-new","terminal_new");
    qa_type(600,"echo SECOND_$\n");qa_click(760,"terminal-picker","terminal_pick");
    qa_click_id(900,"terminal-select-1","terminal_select",1);qa_click_id(1030,"terminal-end","terminal_end",1);
    qa_click_id(1150,"terminal-cancel","terminal_cancel",1);
}
fn ma_terms(n){
    let rows=j_need(qa_state,"terminal_sessions");h_assert(j_count(rows)==n,"Wrong shell count");return rows;
}
fn ma_terminal(){
    ma_click(ma_term);qa_type(420,"echo APP_$\n");ma_run("terminal");
    qa_draft("Main draft");qa_focused("terminal-screen-1");
    h_assert(qa_is(qa_state,"mini_open","terminal") && qa_x("terminal-app")>qa_x("chat") && !qa_count("workspace-terminal") && qa_has(j_at(ma_terms(1),0),"output","\nAPP_"),"Terminal panel or shell output missing");
    ma_open("terminal");qa_width=380;qa_height=670;ma_run("terminal-narrow");qa_hides("chat-scroll");
    qa_focused("terminal-screen-1");qa_draft("Main draft");
    h_assert(qa_w("terminal-app")==380 && qa_right("terminal-new")<=qa_x("mini-close"),"Narrow controls overlap");
    qa_pass("Terminal opens beside chat or fills a narrow window");
    ma_pair();qa_click(1300,"mini-close","mini_close");qa_key(1500,13,64);qa_type(1690,"echo $v\n");ma_frames("terminal-switch",145);
    let sessions=ma_terms(2);let second=j_at(sessions,1);qa_focused("terminal-screen-1");qa_draft("Main draft");
    h_assert(j_n(qa_state,"terminal_id")==1 && qa_has(j_at(sessions,0),"output","\nSECRET_MARKER\n") && qa_has(second,"output","\nSECOND_") && !qa_has(second,"output","SECRET_MARKER"),"Lost shell state or mixed PTYs");
    h_assert(!h_has(h_read(ma_saved),"SECRET_MARKER") && !h_has(h_read(h_join(qa_data,"workspaces/desktop.json")),"SECRET_MARKER"),"Shell text persisted");
    ma_pair();qa_click_id(1300,"terminal-end","terminal_end",1);qa_click_id(1450,"terminal-confirm","terminal_end",1);
    qa_type(1600,"echo KEPT_$\n");ma_frames("terminal-end",145);let kept=j_at(ma_terms(1),0);
    h_assert(j_n(kept,"id")==2 && qa_has(kept,"output","\nKEPT_"),"Wrong terminal closed");qa_focused("terminal-screen-2");
    ma_open("terminal");qa_type(340,"exit\n");qa_click_id(780,"terminal-end","terminal_end",1);ma_frames("terminal-close",80);
    ma_terms(0);qa_hides("terminal-app");qa_focused("composer-draft");qa_draft("Main draft");
    qa_pass("Terminal selection, hide, cancel, end, exit, focus and transient output");
}
fn ma_tally(app,count){
    let items=j_need(app,"items");
    h_assert(j_count(items)==2 && j_n(j_at(items,0),"count")==1 && j_n(j_at(items,1),"count")==count,"Counter values changed");
}
fn ma_drag(at,key,dx,dy){
    let x=qa_center_x(key);let y=qa_center_y(key);
    qa_mouse(at,1025,1,x,y);
    qa_mouse(at+30,1024,x+dx,y+dy,dx);
    qa_mouse(at+55,1026,1,x+dx,y+dy);
}
fn ma_windows(){
    // Replay the real title, corner and dock hit targets. These coordinates
    // come from the preceding rendered layout, never from a reducer event.
    ma_open("notes");qa_edit(310,"mini-input","mini_draft","Unfinished");
    qa_click(420,"window-detach","window_detach");
    let start=qa_events;ma_run("notes-floating");qa_events=start;
    qa_shows("mini-title window-resize window-return chat-scroll composer-draft");
    let x=qa_x("mini-panel");let y=qa_y("mini-panel");let w=qa_w("mini-panel");let h=qa_h("mini-panel");
    h_assert(x>200 && qa_is(qa_state,"window_mode","float"),"Window was not placed over chat");
    // Queue each new press with the preceding placement change so the
    // pointer cannot rely on a frame being painted between the two.
    ma_drag(420,"mini-title",-170,62);
    start=qa_events;ma_run("notes-moved");qa_events=start;
    h_assert(qa_x("mini-panel")==x-170 && qa_y("mini-panel")==y+62,"Title drag did not move the window");
    ma_drag(475,"window-resize",102,-75);
    start=qa_events;ma_run("notes-resized");qa_events=start;
    h_assert(qa_w("mini-panel")==w+102 && qa_h("mini-panel")==h-75,"Resize did not adjust panel bounds");
    h_assert(qa_right("window-resize")<=qa_right("mini-panel") && qa_y("window-resize")>qa_y("note-text-0"),"Misplaced resize grip");
    qa_press(530,"window-dock");ma_frames("notes-inline",78);
    qa_shows("window-message window-detach note-text-0 chat-scroll");qa_hides("window-resize window-return");
    h_assert(qa_is(qa_state,"window_mode","inline") && qa_is(j_need(qa_state,"mini_data"),"draft","Unfinished") &&
        qa_x("mini-panel")==qa_x("window-message") && qa_y("mini-panel")>=qa_y("chat-scroll"),"Dock lost the app draft or its inline position");
    qa_draft("Main draft");
    qa_pass("Drag, resize and dock a live Notes window with both drafts preserved");
}
fn ma_gallery(){
    ma_run("main");qa_press(120,"chat-apps");ma_run("gallery");
    qa_shows("app-open-terminal app-open-clock app-open-pomodoro app-open-notes app-open-tally");qa_focused("apps-query");qa_draft("Main draft");
    ma_term=qa_box("app-open-terminal");ma_note=qa_box("app-open-notes");
    qa_click(25,"chat-apps","apps");qa_edit(160,"apps-query","apps_query","nOTe");ma_run("search");
    h_assert(qa_count("app-open-")==1 && qa_visible("app-open-notes"),"Bad app filter");qa_pass("Searchable app gallery and native toolbar click");
    ma_terminal();ma_click(ma_note);qa_submit(480,"mini-input","mini_draft","Check the train schedule");ma_run("notes");
    qa_shows("note-text-0");qa_draft("Main draft");
    h_assert(qa_same(j_need(ma_saved_app("notes"),"notes"),qa_one(j_string("Check the train schedule"))),"Note missing");
    ma_open("notes");qa_width=615;ma_run("notes-narrow");qa_shows("note-text-0");qa_hides("chat-scroll");
    ma_windows();
    ma_open("notes");qa_edit(450,"mini-input","mini_draft","Unfinished");qa_click(610,"mini-close","mini_close");ma_run("notes-draft");
    h_assert(qa_is(ma_saved_app("notes"),"draft","Unfinished"),"Lost notes draft");qa_hides("mini-panel");qa_draft("Main draft");
    ma_open("tally");qa_click(450,"counter-plus-0","mini_plus");qa_click_id(550,"counter-minus-1","mini_minus",1);ma_run("counters");ma_tally(ma_saved_app("tally"),-1);
    ma_open("tally");qa_click_id(490,"counter-reset-1","mini_zero",1);ma_run("counter-reset");ma_tally(j_need(qa_state,"mini_data"),0);
    qa_pass("Notes, counter changes and resets survive restart and narrow layouts");
}
fn ma_timer(){return j_need(qa_state,"focus_timer");}
fn ma_focus(){
    ma_submit("Start a 25-minute focus session.");let start=qa_events;ma_frames("inline",90);let focus=ma_timer();let remaining=j_n(focus,"remaining");
    h_assert(cj_int(focus,"running") && remaining>=1495 && remaining<1500,"Focus timer did not count down");qa_shows("mini-readout");
    qa_events=start;qa_press(430,"timer-detach");start=qa_events;ma_frames("timer-floating",75);
    qa_shows("mini-request mini-linked timer-readout window-dock window-resize");qa_hides("window-message mini-clock");
    h_assert(qa_is(qa_state,"window_anchor","timer") && qa_y("timer-toggle")+qa_h("timer-toggle")<=qa_y("window-resize"),
        "The floating countdown lost its request or hid the Pause button");
    qa_events=start;qa_press(820,"window-dock");ma_frames("timer-returned",95);focus=ma_timer();
    qa_shows("mini-request mini-readout timer-detach");qa_hides("window-dock window-resize mini-linked timer-readout");
    h_assert(cj_int(focus,"running"),"Docking paused the countdown");
    qa_click(160,"mini-expand","mini_expand");ma_run("focus-panel");
    h_assert(j_n(ma_timer(),"end_ms")==j_n(focus,"end_ms") && qa_x("mini-lane")==qa_right("main-lane")+qa_w("mini-divider"),"Timer changed during expansion");
    qa_shows("timer-ring");qa_hides("mini-readout");qa_click(90,"mini-toggle","mini_toggle");ma_run("paused");
    let paused=j_n(ma_timer(),"remaining");h_assert(!cj_int(ma_timer(),"running") && !cj_int(ma_saved_app("pomodoro"),"end_ms"),"Timer still running");
    ma_open("pomodoro");qa_width=651;ma_run("timer-narrow");h_assert(j_n(ma_timer(),"remaining")==paused,"Lost paused timer");
    qa_shows("timer-ring");qa_hides("chat-scroll");ma_open("pomodoro");qa_click(350,"timer-break","mini_break");ma_run("break");
    h_assert(j_n(ma_timer(),"remaining")==300,"Wrong break length");qa_click(130,"mini-hide","mini_pin");ma_run("unpinned");
    h_assert(!cj_int(ma_saved_app("pomodoro"),"pinned"),"Timer still pinned");qa_pass("Inline timer, expanded dial, countdown after restart, pause, break and unpin");
}
fn ma_clocks(n){
    let clocks=j_need(qa_state,"clocks");h_assert(j_count(clocks)==n,"Unexpected timer count");return j_at(clocks,0);
}
fn ma_clock(){
    ma_submit("Hey Collie, could you wake me up at seven thirty five AM?");ma_run("alarm");let alarm=ma_clocks(1);
    let due=j_n(alarm,"due");let local=h_out(h_ok(h_args("date","-d",h_cat("@",h_int(due/1000)),"+%T",0,0)));
    h_assert(h_equal(h_trim(local),"07:35:00") && due>j_n(alarm,"id"),"Wrong local alarm time");qa_shows("clock-current-time");qa_hides("mini-readout");
    ma_submit("Set a timer for five minutes and ten seconds.");ma_run("timer");let timer=ma_clocks(2);
    h_assert(j_n(timer,"seconds")==310 && j_n(timer,"due")-j_n(timer,"id")==310000 && qa_same(alarm,qa_last(j_need(qa_state,"clocks"))),"Timer length or alarm changed");
    qa_click(160,"clock-show","desktop_clock_show");ma_run("clocks");qa_shows("clock-input clock-list-0-time clock-list-1-time clock-linked");qa_hides("clock-current-remove");
    ma_open("clock");qa_click_id(370,"clock-list-1-remove","desktop_clock_remove",j_n(alarm,"id"));ma_run("cancelled");
    h_assert(qa_same(ma_clocks(1),timer) && qa_same(ma_saved_app("clocks"),qa_one(timer)),"Alarm cancellation did not persist");
    ma_submit("/timer 1s");ma_frames("finished",111);let expired=ma_clocks(2);
    h_assert(cj_int(expired,"fired") && cj_int(j_at(ma_saved_app("clocks"),0),"fired"),"Timer failed to fire");
    qa_click_id(210,"clock-current-remove","desktop_clock_remove",j_n(expired,"id"));ma_run("dismiss");h_assert(qa_same(ma_clocks(1),timer),"Wrong clock dismissed");
    ma_open("clock");qa_submit(320,"clock-input","desktop_clock_draft","45 seconds");ma_run("manual");h_assert(j_n(ma_clocks(2),"seconds")==45,"Manual timer missing");
    ma_submit("Wake me at seven");ma_run("ambiguous");ma_clocks(2);
    h_assert(qa_is(qa_state,"page","notice") && qa_has(qa_state,"notice","AM or PM") && qa_same(j_need(qa_load(ma_saved),"messages"),ma_messages),"Ambiguous alarm was scheduled or history changed");
    ma_submit("Can you create a timer for half an hour, please?");ma_run("polite");h_assert(j_n(ma_clocks(3),"seconds")==1800,"Polite timer request failed");
    qa_pass("Local alarms and timers without extra taps, calendar resolution, expiry, cancellation and dismissal");
}
fn ma_chat(id,allow){
    qa_data=qa_dir(h_cat3("from-chat-",id,h_int(allow)));qa_select("main");
    let saved=qa_nav(h_cat("Please show me ",id));let policy=qa_flag(j_object(),"self_ui",0);
    if allow>=0{qa_flag(policy,"desktop_apps",allow);}j_set(saved,"permissions",policy);
    let session=qa_session("main",saved);
    h_save(h_join(qa_data,"mini-notes.json"),"{\"notes\":[\"PRIVATE_MARKER\"]}");
    let source=h_cat3("fn main(){if !app_open(",j_dump(j_string(id)),"){let e=db_error();db_io(0,1,e,db_len(e));return 1;}return 0;}");
    let replies=qa_one(qa_done(qa_tool(source,"show")));j_push(replies,qa_done(qa_message("Finished.")));
    j_save(qa_fixture,replies);qa_click(230,"composer-send","send");
    if allow==1 && h_equal(id,"terminal"){qa_type(1150,"Unsent draft");}
    qa_replay(h_cat3("chat-",id,h_int(allow)),-1550);
    if allow<0{
        qa_shows("permission-request-deny permission-request-allow");qa_hides("terminal-app");
        let ask=j_need(qa_state,"permission_request");
        h_assert(qa_is(ask,"key","desktop_apps") && qa_has(ask,"detail","Terminal"),"Terminal prompt does not identify its target");
        return 0;
    }
    let text=h_read(h_join(session,"session.json"));let results=qa_result(j_need(c_json(text),"messages"));
    h_assert(!h_has(text,"PRIVATE_MARKER"),"An app launch leaked private data into the chat");
    // Streams is an optional build target. Exercise the same granted request
    // on minimal packages and require an explicit rejection without a panel.
    let refused=!allow;
    if h_equal(id,"streams"){
        let streams=h_exists(qa_bin("collie-stream"));
        h_assert(streams==h_exists(qa_bin("media.so")),"Incomplete Streams package");
        if !streams{
            h_assert(j_count(results)==1 && qa_is(j_at(results,0),"stdout","Choose an available app in the active chat."),"Missing Streams was not reported");
            qa_hides("window-message mini-panel");refused=1;
        }
    }
    h_assert(j_count(results)==1 && cj_int(j_at(results,0),"exit_code")==refused,h_cat3("Unexpected app result for ",id,j_dump(results)));
    if refused{
        h_assert(!h_len(cj_text(qa_state,"mini_open")) && !j_count(cj_array(qa_state,"terminal_sessions")),"Refused app appeared");return 0;
    }
    h_assert(qa_is(qa_state,"mini_open",id) && !cj_int(qa_state,"busy"),h_cat("Did not open ",id));
    qa_shows("mini-close window-message window-detach chat-scroll");qa_hides("apps-panel window-resize");
    h_assert(qa_is(qa_state,"window_mode","inline") && qa_is(qa_state,"window_anchor","card-0") &&
        qa_x("mini-panel")==qa_x("window-message"),"App should open inline with the requesting message");
    if h_equal(id,"notes"){h_assert(h_has(j_dump(j_need(qa_state,"mini_data")),"PRIVATE_MARKER"),"Saved notes were not displayed");}
    if h_equal(id,"streams"){h_assert(!cj_int(qa_state,"media_video") && !cj_int(qa_state,"media_audio"),"Opening a panel started a stream");}
    if h_equal(id,"terminal"){
        let session=j_at(ma_terms(1),0);qa_shows("terminal-screen-1");
        h_assert(!c_flag(qa_box("terminal-screen-1"),"focused") && !qa_has(session,"output","Unsent draft"),"The shell received chat keystrokes");
        qa_draft("Unsent draft");
    }
    if h_equal(id,"clock"){qa_shows("clock-input");}
}
fn ma_entry(folder,id,name,extra){
    let body=h_cat3("[Desktop Entry]\nType=Application\nName=",name,"\nTerminal=false\nExec=/usr/bin/touch ");
    h_save(h_join(folder,h_cat(id,".desktop")),h_cat3(body,qa_path(h_cat(id,"-seen")),h_cat("\n",extra)));
}
fn ma_linux(name,workspace){
    let args=h_args(qa_bin("service-native"),"--launch-menu-app",name,workspace,0,0);
    return c_json(h_out(h_ok(args)));
}
fn ma_menu(){
    let folder=qa_dir("applications");let env=h_env;h_setenv("XDG_DATA_HOME",qa_work);h_setenv("XDG_DATA_DIRS",qa_dir("empty"));
    h_setenv("DBUS_SESSION_BUS_ADDRESS","disabled:");let root=qa_dir("project");
    ma_entry(folder,"example.test","Test Application","");
    ma_entry(folder,"private","Private","NoDisplay=true\n");
    ma_entry(folder,"other","Different Name","Hidden=true\n");
    ma_entry(folder,"one","Duplicate","");ma_entry(folder,"two","Duplicate","");
    let hint=ma_linux("appli",root);
    h_assert(!cj_int(hint,"ok") && qa_has(hint,"error","Test Application"),"A partial menu name should produce a hint only");
    h_assert(!cj_int(ma_linux("PRIVATE",root),"ok") && !cj_int(ma_linux("other.desktop",root),"ok") &&
        !cj_int(ma_linux("Test Application --arg",root),"ok") && !cj_int(ma_linux("example.test",folder),"ok"),"Untrusted launch accepted");
    h_assert(qa_has(ma_linux("Duplicate",root),"error","More than one") && !h_exists(qa_path("one-seen")) && !h_exists(qa_path("two-seen")),"Ambiguous match launched");
    h_assert(!h_exists(qa_path("example.test-seen")) && !h_exists(qa_path("private-seen")) && !h_exists(qa_path("other-seen")),"Disallowed entry activated");
    h_assert(cj_int(ma_linux("test application",root),"ok") && cj_int(ma_linux("two.desktop",root),"ok"),"Exact menu resolution failed");
    let until=net_now()+2000;while net_now()<until && (!h_exists(qa_path("example.test-seen")) || !h_exists(qa_path("two-seen"))){h_sleep(10);}
    h_assert(h_exists(qa_path("example.test-seen")) && h_exists(qa_path("two-seen")) && !h_exists(qa_path("one-seen")),"GIO did not start the exact apps");
    h_env=env;qa_pass("GIO launched only the exact visible menu name or ID without arguments in an isolated application menu");
}
fn main(argc,argv){
    qa_gui(argc,argv,1280,800);ma_seed();
    if !qa_arg("--chat-only"){ma_gallery();ma_focus();ma_clock();}
    ma_chat("notes",1);ma_chat("tally",1);ma_chat("pomodoro",1);ma_chat("clock",1);ma_chat("streams",1);ma_chat("terminal",1);
    qa_pass("Chat opens each available desktop panel using saved app data without sharing contents");
    ma_chat("terminal",0);ma_chat("terminal",-1);ma_chat("linux:Example",0);
    qa_pass("Desktop permission prompts name the target, denial and headless replays cannot start Linux programs");
    ma_menu();return 0;
}
