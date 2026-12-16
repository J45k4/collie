// Desktop behavior through the actual service protocol, platform broker and renderer.
// The native suite also exercises approval, worker feedback, attachments and restart.
import "lib/qa-desktop.flex";
import "lib/qa-host.flex";
import "../tests/collie/host-adapters.flex";

fn dt_program(source,id){
    adapter_open(qh_root(),qa_bin("engine"),0);j_set(sv,"permissions",qh_field("policy"));
    let req=qa_str(qa_str(j_object(),"call_id",id),"source",source);
    j_set(req,"history",j_need(qh_saved(),"archive"));
    let result=sv_call(3,0,req);
    if !result{qa_line(se);}else if j_n(result,"exit_code"){qa_line(j_dump(result));}
    h_assert(result && !j_n(result,"exit_code"),h_cat("Platform VM test failed ",id));return result;
}
fn dt_platform(){
    let checkpoint="desktop-opaque-checkpoint";
    let compact=qa_done(qa_str(qa_str(j_object(),"type","compaction"),"encrypted_content",checkpoint));
    qh_test("facts",j_push(qa_one(qh_message("Remembered")),compact));qh_submit("Desktop end to end");
    qh_permission("history",1);
    dt_program("fn main(){let p=memory_search(\"Desktop end to end\",\"\",0,20);if(!p){return 9;}return db_count(db_at(p,0))<1;}","recall");
    qh_permission("device_status",1);
    dt_program("fn main(){let v=battery_info();if(!v){return 9;}return db_kind(v)-5;}","battery");
    let result=dt_program("fn main(){let v=hardware_access_info();if(!v){return 9;}let p=device_field(v,\"platform\");db_io(0,1,db_word(p),db_bytes(p));return 0;}","facts");
    h_assert(qa_is(result,"stdout","linux"),"Wrong device platform");
    qa_pass("VM history search, battery data and hardware service on Linux");
    let archive=j_need(qh_saved(),"archive");qh_round(qh_command("compact"));qh_quiet();let state=qh_saved();
    h_assert(qa_is(qa_last(j_need(state,"messages")),"encrypted_content",checkpoint) && qa_same(j_need(state,"archive"),archive),"Compaction changed the archive or lost its checkpoint");
    qh_close();qa_pass("Manual compaction preserves history");
}
fn dt_worker(status){
    let end=net_now()+6900;
    while net_now()<end{
        if qh_active("workers"){
            let fields=j_at(j_at(qh_field("workers"),0),1);
            if h_equal(j_value(j_at(fields,2)),status){return 1;}
        }
        qh_poll();
    }
    qh_quiet();if qh_field("workers"){qa_line(j_dump(qh_field("workers")));}
    h_die(h_cat("Expected worker state ",status));return 0;
}
fn dt_background(){
    let parent=qh_tool("fn main(){return worker_start(\"Background\",\"Wait\")-1;}","background");
    let fixture=qa_main(j_push(qa_one(parent),qh_message("Worker started")));
    j_set(fixture,"workers",j_set(j_object(),"1",qh_lag("Finished",60)));qh_test("background",fixture);
    qh_permission("workers",1);let id=j_s(qh_view,"session_id");
    qh_submit("Background work");qh_quiet();dt_worker("running");
    qh_action("new_session");while !qh_active("session_id") || qa_is(qh_view,"session_id",id){qh_poll();}
    qh_text("open_session","id",id);qh_wait_text("session_id",id);
    dt_worker("paused");
    qh_send(qa_num(qa_str(qh_command("worker_action"),"action","resume"),"id",1));
    dt_worker("done");
    qh_quiet();qh_close();qa_pass("Switching chats pauses background work and reopening allows resume");
}
fn dt_cancel(){
    qh_test("vm-stop",qa_one(qh_tool("fn main(){while 1{}return 0;}","cancel")));
    qh_text("submit","text","Cancel the program");while !h_starts(cj_text(qh_view,"status"),"Running Flexscript"){qh_poll();}qh_action("cancel");qh_idle();
    h_assert(!qa_present(j_get(qh_saved(),"pending_execution")),"Cancelled code left pending");qh_close();
    let code="fn main(){return fs_write(\"must-not-exist\",db_text(\"not written\"));}";
    qh_test("first-use",qa_one(qh_tool(code,"deny-write")));qh_text("submit","text","Stop at first use");
    qh_decide(qh_request("files_write"),0,1);qh_idle();
    h_assert(qa_is(qh_field("policy"),"files_write","ask") && !h_exists(h_join(qh_root(),"files/must-not-exist")),"Stopping approval changed grants or wrote file");
    let id=j_s(qh_view,"session_id");let cards=j_need(qh_saved(),"cards");qh_close();qh_test("first-use",j_array());
    h_assert(qa_is(qh_view,"session_id",id) && !qh_busy() && qa_same(j_need(qh_saved(),"cards"),cards),"Restart changed cancelled state");
    qh_close();qa_pass("Stop a running VM or first-use approval with no replay on restart");
}
fn dt_thinking(){
    let text="Checking the inputs before calculating the result.";
    let reasoning=c_json("{\"type\":\"reasoning\",\"id\":\"rs_desktop\",\"encrypted_content\":\"private-reasoning-fixture\"}");
    j_set(reasoning,"summary",qa_one(qa_str(qa_str(j_object(),"type","summary_text"),"text",text)));
    let last=qa_done_usage(reasoning);j_push(j_need(j_need(last,"response"),"output"),qa_message("The answer is 42."));
    let events=j_array();let i=0;
    while i<21{
        let item=qa_str(j_object(),"type","response.in_progress");
        if i==8{item=qa_str(c_json("{\"type\":\"response.reasoning_summary_text.delta\",\"item_id\":\"rs_desktop\",\"summary_index\":0}"),"delta",text);}
        j_push(events,item);i=i+1;
    }
    j_push(events,last);qh_test("thinking",qa_one(j_set(j_object(),"events",events)));qh_submit("Calculate");qh_quiet();
    let started=0;let visible=0;i=0;
    while i<j_count(qh_packets){
        let data=cj_get(j_at(qh_packets,i),"data");let live=cj_get(data,"live");let summaries=cj_get(live,"summaries");
        if summaries{
            if !j_count(summaries){started=1;}
            else if started && qa_is(j_at(summaries,0),"text",text) && !h_len(cj_text(live,"text")){visible=1;}
        }
        i=i+1;
    }
    h_assert(visible && !h_has(j_dump(qh_packets),"private-reasoning-fixture"),"Live summary missing or encrypted reasoning exposed");
    let cards=qh_field("cards");h_assert(qa_is(qa_last(cards),"text","The answer is 42.") && qa_is(qh_card("thinking"),"text",text),"Lost answer or thinking card");
    qh_close();qh_test("thinking",j_array());
    h_assert(qa_is(qh_card("thinking"),"text",text) && qa_count_where(qh_field("cards"),"kind","thinking")==1,"Duplicated or missing thinking card");
    qh_close();qa_pass("Live summary, public cards and restored reasoning without private content");
}
fn dt_path(id){return h_join(qa_data,h_cat3("sessions/",id,"/session.json"));}
fn dt_seed(folder,initial){
    qa_data=qa_dir(folder);qa_select(initial);let ids=qa_words("oldest middle newest");let i=0;
    while i<3{
        let id=h_at(ids,i);let saved=qa_nav("");qa_num(j_need(saved,"navigation"),"workspace_mode",1);
        let messages=j_push(qa_one(qa_history("user",id)),qa_history("assistant","Saved reply"));
        j_set(saved,"messages",messages);j_set(saved,"archive",messages);
        j_set(saved,"cards",j_push(qa_one(qa_card("user",id)),qa_card("assistant","Saved reply")));qa_session(id,saved);
        let stamp=h_take(16);store64(stamp,1700000000+i);store64(stamp+8,1700000000+i);
        h_assert(!syscall(132,dt_path(id),stamp,0,0,0,0),"Cannot date fixture");i=i+1;
    }
}
fn dt_ordered(rows,changed){
    let ids=qa_words("newest middle oldest");if changed{ids=qa_words("oldest newest middle");}
    h_assert(j_count(rows)==3,"Missing or extra conversations");let i=0;
    while i<3{h_assert(qa_is(j_at(rows,i),"id",h_at(ids,i)),"Unexpected conversation order");i=i+1;}
}
fn dt_sessions(){
    let i=j_count(qh_packets);qh_action("load_sessions");
    while 1{
        qh_poll();while i<j_count(qh_packets){
            let rows=cj_get(cj_get(j_at(qh_packets,i),"data"),"sessions");
            if rows{return rows;}i=i+1;
        }
    }
    return 0;
}
fn dt_switch(id){qh_text("open_session","id",id);qh_wait_text("session_id",id);}
fn dt_activity(){
    dt_seed("activity","oldest");let args=h_args("--fixture",qa_fixture,0,0,0,0);
    j_save(qa_fixture,qa_one(qh_message("A new reply")));qh_open(qa_data,args);dt_ordered(dt_sessions(),0);
    qh_navigation(j_need(qa_nav("An unsent draft"),"navigation"));qh_permission("files_read",1);
    h_assert(qa_is(qh_view,"model","gpt-6.3-astra") && j_n(qh_saved(),"last_activity")==1700000000000,"Settings changed legacy activity");
    dt_switch("middle");dt_ordered(dt_sessions(),0);qh_close();qh_open(qa_data,args);
    h_assert(qa_is(qh_view,"session_id","middle"),"Lost selected conversation");
    dt_switch("oldest");dt_ordered(dt_sessions(),0);qh_submit("An actual new message");qh_quiet();
    let activity=j_n(qh_saved(),"last_activity");
    h_assert(activity>1700000000000 && qa_is(qa_last(qh_field("cards")),"text","A new reply"),"Activity not updated");
    dt_ordered(dt_sessions(),1);qh_close();qh_open(qa_data,args);dt_ordered(dt_sessions(),1);
    h_assert(j_n(qh_saved(),"last_activity")==activity,"Restart changed activity");qh_close();
    j_save(qa_fixture,j_array());qa_pass("Opening, editing drafts and restarting keep date order until an actual new turn");
}
fn dt_inode(file){let st=sh_stat(file,1);h_assert(st,"Missing saved data");return load64(st+8);}
fn dt_cache(){
    dt_seed("cache","oldest");let root=h_join(qa_data,"sessions/oldest");adapter_open(root,qa_bin("engine"),0);
    sh_s(sv,"data",qa_data);j_set(sv,"permissions",j_object());j_set(sv,"state",qa_load(dt_path("oldest")));
    j_set(sv,"navigation",j_need(qa_nav(""),"navigation"));
    h_assert(sv_load_sessions(0),"Initial summary failed");dt_ordered(sv_get("sessions"),0);
    // A cached read must succeed even if starting another engine is impossible.
    let engine=sv_s("engine");sh_s(sv,"engine","/bin/false");
    h_assert(sv_load_sessions(0),"Unchanged summaries ran the engine");sh_s(sv,"engine",engine);
    let path=dt_path("newest");let saved=qa_load(path);
    qa_str(j_at(j_need(saved,"messages"),0),"content","Changed title");
    h_assert(sh_save_json(path,saved) && sv_load_sessions(0),"Reload failed");
    h_assert(qa_is(qa_find(sv_get("sessions"),"id","newest"),"title","Changed title"),"Stale sidebar title");
    h_assert(!syscall(87,path,0,0,0,0,0) && sv_load_sessions(0) && !j_get(sv_get("sessions_cache"),"newest") && j_count(sv_get("sessions"))==2,"Stale deleted conversation");
    qa_pass("Cached summaries reuse, update after replacement and disappear on deletion");

    let settings=h_join(qa_data,"settings.json");path=dt_path("oldest");h_assert(sv_save(),"Initial save failed");
    let inode=dt_inode(path);let old=dt_inode(settings);
    h_assert(sv_save() && dt_inode(path)==inode && dt_inode(settings)==old,"Rewrote unchanged state");
    qa_str(sv_get("navigation"),"draft","Persist this draft");
    h_assert(sv_save() && dt_inode(path)!=inode && dt_inode(settings)==old,"Draft did not change just the session");
    inode=dt_inode(path);qa_num(sv_get("settings"),"sidebar_width",327);
    // Fail only the settings rename. A retry must skip the successful session save.
    h_assert(!syscall(82,settings,qa_path("settings-backup"),0,0,0,0),"Cannot stage settings failure");
    h_mkdir(settings);h_assert(!sv_save() && se,"Storage failure hidden");se=0;
    h_assert(!syscall(84,settings,0,0,0,0,0) && sv_save() && dt_inode(path)==inode,"Retry rewrote session or failed");
    h_assert(j_n(qa_load(settings),"sidebar_width")==327 && qa_is(j_need(qa_load(path),"navigation"),"draft","Persist this draft"),"Lost retry or draft");
    qa_pass("Unchanged saves skip disk writes and failed settings writes retry independently");
}
// Delay exactly one message on the real service's stdin. The service inherits
// stdout, so the renderer still consumes its unmodified state updates.
fn dt_delay(argc,argv,service){
    h_setenv("COLLIE_TEST_SLOW_SERVICE",0);let fd=h_take(8);
    h_assert(!syscall(293,fd,0x80000,0,0,0,0),"Cannot create service pipe");
    let input=load64(fd)&0xffffffff;let output=load64(fd)>>32;let child=syscall(57,0,0,0,0,0,0);
    h_assert(child>=0,"Cannot start service");
    if !child{
        syscall(157,1,9,0,0,0,0);store64(argv,service);syscall(33,input,0,0,0,0,0);
        syscall(59,service,argv,h_env,0,0,0);return 127;
    }
    h_close(input);let buf=h_take(8388608);let n=0;let wait=1;
    while wait{
        let r=syscall(0,0,buf+n,8388608-n,0,0,0);if r<1{wait=0;}
        else{
            let end=n+r;let from=0;
            while n<end{
                if load8(buf+n)==10{
                    if qa_is(c_json(h_slice(buf+from,n-from)),"kind","chat_open"){h_sleep(1100);}
                    h_write(output,buf+from,n+1-from);from=n+1;
                }
                n=n+1;
            }
            n=end-from;if from && n{h_copy(buf,buf+from,n);}
        }
    }
    h_close(output);let status=h_take(8);syscall(61,child,status,0,0,0,0);return load64(status)>>8;
}
fn dt_sidebar(){
    dt_seed("sidebar","newest");qa_width=1280;qa_height=860;qa_multi=1;
    qa_click(150,"desktop-session-oldest","desktop_open_session");qa_replay("desktop-selection",70);
    h_assert(qa_is(qa_state,"session_id","oldest"),"Sidebar selection failed");dt_ordered(j_need(qa_state,"sessions"),0);
    h_assert(qa_y("desktop-session-newest")<qa_y("desktop-session-middle") && qa_y("desktop-session-middle")<qa_y("desktop-session-oldest"),"Opening a chat moved its row");
    let path=dt_path("oldest");let saved=qa_load(path);let draft="Keep with oldest";
    qa_str(j_need(saved,"navigation"),"draft",draft);j_save(path,saved);
    let env=h_env;h_setenv("COLLIE_TEST_SLOW_SERVICE",qa_bin("service-native"));
    qa_pair(qa_extra,"--service",h_absolute(load64(qa_argv)));
    qa_click(170,"desktop-session-middle","desktop_open_session");qa_replay("desktop-selection-loading",35);
    h_env=env;qa_extra=h_vec();qa_multi=0;
    h_assert(qa_is(qa_state,"session_id","middle") && qa_is(qa_state,"pending_session_id","opening"),"New chat not pending");
    let panels=j_need(j_need(qa_state,"workspace"),"panels");let previous=qa_find(panels,"session_id","oldest");
    h_assert(qa_is(j_need(previous,"chat"),"draft",draft),"Outgoing draft lost");
    let prefix=h_cat3("chat-panel-",h_int(j_n(qa_state,"chat_active")),"::");
    qa_shows(h_cat(prefix,"desktop-session-loading-label"));qa_hides(h_cat(prefix,"composer-draft"));
    let key="desktop-session-middle";let stale="desktop-session-oldest";
    h_assert(qa_rgb(qa_center_x(key),qa_y(key)+3)!=qa_rgb(qa_center_x(stale),qa_y(stale)+3),"No active chat highlight");
    h_assert(qa_is(j_need(qa_load(path),"navigation"),"draft",draft) && !h_len(cj_text(j_need(qa_load(dt_path("middle")),"navigation"),"draft")),"Draft crossed a session boundary");
    qa_pass("Native sidebar order and immediate highlight during a delayed switch preserve the outgoing draft");
}
fn dt_panel(){
    let key="card-thinking-0";qa_shows("card-thinking-0-title card-thinking-0-preview");
    h_assert(qa_h(key)>40 && qa_y(key)>=qa_y("chat-scroll") && qa_bottom(key)<=qa_bottom("chat-scroll"),"Summary clipped");
}
fn dt_summaries(){
    qa_data=qh_data;qa_replay("desktop-thinking",45);dt_panel();qa_hides("card-1-body");
    qa_click(100,"card-thinking-0-toggle","fold");qa_replay("desktop-thinking-expanded",45);qa_shows("card-1-body card-2-body");
    qa_data=qa_dir("waiting");let events=j_array();let i=0;
    while i<120{j_push(events,qa_str(j_object(),"type","response.in_progress"));i=i+1;}
    j_push(events,qh_message("Done"));j_save(qa_fixture,qa_one(j_set(j_object(),"events",events)));
    qa_edit(110,"composer-draft","draft","How does it work?");qa_click(160,"composer-send","send");qa_replay("desktop-thinking-waiting",45);
    h_assert(cj_int(qa_state,"busy") && !qa_present(cj_get(cj_get(qa_state,"live"),"summaries")) && !qa_find(j_need(qa_state,"cards"),"kind","thinking"),"Expected a waiting state before a summary");
    dt_panel();j_save(qa_fixture,j_array());qa_pass("Summary preview, full answer and waiting state before the first summary");
}
fn dt_render(){
    qa_data=qa_dir("composer");qa_width=1000;qa_height=800;
    let tool=qh_tool("fn main(){let text=\"42\\n\";db_io(0,1,text,3);return 0;}","desktop");
    let answer="The result is **42**.";j_save(qa_fixture,j_push(qa_one(tool),qh_message(answer)));
    qa_edit(150,"composer-draft","draft","Calculate 6 × 7");qa_click(190,"composer-send","send");qa_replay("desktop-chat",120);
    let cards=j_need(qa_state,"cards");let result=qa_find(cards,"kind","result");
    h_assert(qa_is(qa_last(cards),"text",answer) && qa_is(j_need(result,"observation"),"stdout","42\n"),"VM result not rendered");
    h_assert(qa_colors(0,0,1000,800,51)>50,"Blank transcript capture");qa_pass("Native composer, checked VM and final rendered transcript");
    if qa_visible("desktop-settings"){qa_click(150,"desktop-settings","menu");}else{qa_click(150,"chat-menu","menu");}
    qa_click_id(240,"settings-nav-access","settings_section",1);
    qa_click(320,"allow-files_read","files_read");qa_click(420,"deny-files_read","files_read");qa_replay("desktop-permissions",64);
    h_assert(qa_is(qa_state,"page","settings") && qa_is(qa_state,"settings_section","access") && qa_same(j_get(j_need(qa_state,"policy"),"files_read"),j_bool(0)),"Denied grant not saved");
    qa_pass("Changing access repeatedly keeps the saved denied grant");j_save(qa_fixture,j_array());
}
fn dt_body(name,body,minheight){
    qa_data=qa_dir(name);qa_select("main");let state=qa_nav("");
    j_set(state,"messages",qa_one(qa_history("user","Show an example")));j_set(state,"cards",j_push(qa_one(qa_card("user","Show an example")),qa_card("assistant",body)));
    qa_session("main",state);qa_replay(h_cat("desktop-",name),45);qa_focused("composer-draft");
    h_assert(qa_h("card-1-body")>minheight && qa_painted("card-1-body"),"Formatted answer missing");
}
fn dt_format(){
    qa_width=1280;qa_height=860;
    dt_body("markdown","## Your Tetris game\n\nCreated [**tetris.html**](tetris.html) — a self-contained game with:\n\n- *Keyboard* and on-screen controls\n- Next-piece preview and ghost piece\n- Score, levels, and saved best score\n- ~~Old controls~~ replaced by `arrow keys`\n\nOpen the file link and click **Start / Restart** to play.\n\n[Read the guide](https://example.com/guide).",200);
    dt_body("tables","| No. | President | Years in office |\n| ---: | :--- | :---: |\n| 1 | George Washington | 1789–1797 |\n| 2 | John Adams | 1797–1801 |\n| 3 | Thomas Jefferson | 1801–1809 |\n| 4 | James Madison | 1809–1817 |\n| 5 | James Monroe | 1817–1825 |\n\nDrag to select cells, then press **Ctrl+C** to copy.",250);
    let x=qa_x("card-1-body")+2;let y=qa_y("card-1-body")+2;
    h_assert(qa_rgb(x,y)==0x25352e,"Expected a shaded table header");
    qa_pass("Markdown styles, workspace links, table header and focused composer");
}
fn main(argc,argv){
    h_environment(argc,argv);let backend=h_getenv("COLLIE_TEST_SLOW_SERVICE");if backend{return dt_delay(argc,argv,backend);}
    qa_gui(argc,argv,1000,800);if !qa_capture{qa_capture=qa_out;}
    if !qa_arg("--ui-only"){dt_platform();dt_background();dt_cancel();dt_activity();dt_cache();dt_sidebar();}
    dt_thinking();dt_summaries();dt_render();dt_format();qa_report("desktop");return 0;
}
