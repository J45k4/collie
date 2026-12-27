// End-to-end native controller, checked VM and persistence tests.
import "../tests/collie/script-timing.flex";
import "lib/qa-desktop.flex";
import "lib/qa-system.flex";
fn nh_anonymous(){
    let mark=h_mark();let stat=h_read(qy_proc(load64(qh_proc),"smaps_rollup"));
    let anon=h_find(stat,"\nAnonymous:");let swap=h_find(stat,"\nSwap:");h_assert(anon>=0 && swap>=0,"Missing memory statistics");
    let amount=h_number(h_at(qa_words(stat+anon),1))+h_number(h_at(qa_words(stat+swap),1));
    h_reset(mark);return amount;
}
fn nh_idle(){
    qh_start("idle-multi",j_array(),h_args("--multi-chat",0,0,0,0,0));
    let active=j_s(qh_view,"session_id");let i=1;qa_data=qh_data;
    while i<6{
        let sid=h_cat("idle-",h_int(i));qa_session(sid,c_json("{\"messages\":[],\"cards\":[]}"));
        qh_send(qa_num(qa_str(qh_command("chat_load"),"id",sid),"chat_panel",i+1));
        let waiting=1;let index=0;
        while waiting{
            qh_poll();while index<j_count(qh_packets){
                let row=j_at(qh_packets,index);if qa_is(row,"chat_session",sid) && cj_int(cj_get(row,"data"),"total"){waiting=0;}
                index=index+1;
            }
        }
        i=i+1;
    }
    qh_drain(1800);let packets=j_count(qh_packets);let low=nh_anonymous();let growth=0;let end=net_now()+3500;qh_limit(6000);
    while net_now()<end{
        h_assert(!h_pump(qh_proc,200),"Service exited while idle");qh_read();let current=nh_anonymous();
        if current<low{low=current;}if current-low>growth{growth=current-low;}
    }
    qh_quiet();h_assert(j_count(qh_packets)==packets && growth<512,h_cat("Excessive idle service growth in KiB ",h_int(growth)));
    qh_text("load_sessions","chat_session",active);while j_count(qh_packets)==packets || !qh_active("sessions"){qh_poll();}
    qh_close();qa_pass(h_cat3("Six idle chats wake on input with ",h_int(growth)," KiB peak growth including swap"));
}
fn nh_privacy(){
    h_assert(qa_same(qh_field("accounts"),j_array()) && qa_same(qh_field("account"),j_object()),"Exposed host identity");
}
fn nh_begin(){
    let code="fn main(){let x=alloc(8);store64(x,42);if(!fs_write(\"native.txt\",db_text(\"Native persisted\"))){return 7;}progress(\"Saved a real file\");let answer=agent_ask(\"Check the result\");if(!answer){return 8;}db_io(0,1,db_word(answer),db_bytes(answer));return load64(x)-42;}";
    let turns=qa_one(qh_tool(code,"native"));j_push(turns,qh_message("Feedback verified"));j_push(turns,qh_message("Native completed"));qh_test("conversation",turns);
    let policy=qh_field("policy");let pairs=j_value(policy);
    h_assert(qa_is(policy,"approval_reviewer","user") && j_count(qh_field("permission_entries"))==12 && qa_find(qh_field("permission_entries"),"key","desktop_apps"),"Unexpected desktop permissions");
    let i=0;while i<h_count(pairs){
        let key=load64(h_at(pairs,i));if !h_equal(key,"approval_reviewer") && !h_equal(key,"permission_profile"){h_assert(qa_is(policy,key,"ask"),"Default grant should ask");}
        i=i+1;
    }
    nh_privacy();let count=j_count(qh_packets);qh_drain(650);h_assert(count==j_count(qh_packets),"Repeated idle updates");
    qa_pass("First-use grants, capability filtering and idle startup");
    qh_text("submit","text","Native end to end");let request=qh_request("files_write");let file=h_join(qh_root(),"files/native.txt");
    h_assert(!h_exists(file),"File written before approval");qh_decide(request,1,0);request=qh_request("workers");
    h_assert(h_equal(h_read(file),"Native persisted"),"Missing approved write");qh_decide(request,1,0);qh_idle();qh_quiet();
    let cards=j_need(qh_saved(),"cards");let result=qh_result();
    h_assert(qa_find(cards,"kind","progress") && qa_find(cards,"kind","feedback") && qa_is(result,"stdout","Feedback verified") && !j_n(result,"exit_code"),"Lost progress, feedback or VM locals");
    qa_pass("Lazy approvals, real writes, progress and feedback resume VM locals");
    let first=j_s(qh_view,"session_id");qh_permission("history",1);
    qh_navigation(c_json("{\"draft\":\"Keep 中文\",\"page\":\"chat\",\"sidebar_mode\":\"timeline\",\"sidebar_width\":310}"));qh_action("new_session");
    while !qh_active("session_id") || qa_is(qh_view,"session_id",first){qh_poll();}
    h_assert(!qh_active("cards"),"New session inherited cards");qh_send(qa_num(qa_str(qh_command("open_session"),"id",first),"request_id",1));qh_wait_text("session_id",first);
    h_assert(cj_int(qh_field("policy"),"history") && qa_is(qh_view,"draft","Keep 中文") && qa_find(qh_field("cards"),"text","Native completed"),"Lost session state");
    qa_pass("Reopening retains messages, grants and Unicode drafts");
}
fn nh_attachment(kind,path){
    qh_text(kind,"path",path);
    // Surface a rejected attachment immediately, including missing codecs.
    while !qh_active("attachments"){qh_poll();qh_quiet();}
    h_assert(j_count(qh_field("attachments"))==1,"Expected a single attachment");
    return j_at(qh_field("attachments"),0);
}
fn nh_remove(){qh_num("remove_attachment","index",0);qh_wait_len("attachments",0);}
fn nh_files(){
    let notes=qa_path("notes.txt");h_save(notes,"中文 café\nAttachment");
    h_assert(h_starts(j_s(nh_attachment("files",notes),"text"),"中文"),"Lost Unicode text");nh_remove();
    let photo=qa_path("photo.png");qa_solid(photo,1800,900,0xabc123);let img=nh_attachment("gallery",photo);
    h_assert(j_n(img,"width")==1536 && j_n(img,"height")==768 && j_n(img,"bytes")<=524288,"Bad snapshot dimensions");
    h_assert(h_exists(h_join(qh_root(),h_cat3("images/",j_s(img,"image_id"),".jpg"))),"Preview not persisted");
    let maps=h_read(qy_proc(load64(qh_proc),"maps"));
    h_assert(!h_has(maps,"libgdk_pixbuf") && !h_has(maps,"libgobject") && h_has(maps,"libturbojpeg") && h_has(maps,"libpng16"),"Unexpected image loader");nh_remove();
    qa_pass("Bounded native image snapshots and UTF-8 attachments");
    let movie=qa_path("My clip.MP4");let size=256*8193;let raw=h_take(size);let i=0;while i<size{store8(raw+i,i);i=i+1;}
    h_save_bytes(movie,raw,size,384);let clip=nh_attachment("files",movie);
    h_assert(qa_is(clip,"type","video") && j_n(clip,"bytes")==size && !j_get(clip,"text"),"Broken video attachment");
    let copy=h_join(h_join(qh_root(),"files"),j_s(clip,"path"));h_save(movie,"changed");let data=h_read(copy);
    h_assert(h_file_size==size && h_bytes(data,raw,size),"Video was not copied");qa_private(copy);nh_remove();
    h_assert(!syscall(76,movie,67108865,0,0,0,0),"Cannot create sparse test clip");qh_text("files","path",movie);qh_ui_notice("64 MiB");
    h_assert(!qh_active("attachments"),"Oversize clip accepted");qa_pass("Private video copies above 2 MiB and enforcement of 64 MiB limit");
    let project=qa_dir("host-project");qh_text("choose_project_folder","path",project);qh_wait_text("project_path",project);
    let id=j_s(qh_view,"project_id");h_assert(h_len(id) && qa_is(qh_view,"project_name","host-project"),"Project folder missing");
    qh_navigation(c_json("{\"draft\":\"Project draft\",\"page\":\"settings\",\"settings_section\":\"access\"}"));
    while !qa_is(cj_get(qh_saved(),"navigation"),"draft","Project draft"){qh_poll();}
    h_assert(qa_is(qh_view,"model","gpt-6.3-astra"),"Wrong model");qh_close();qa_pass("Project folder and settings navigation with fixed Astra model");
    qh_test("conversation",j_array());
    h_assert(qa_is(qh_view,"project_id",id) && qa_is(qh_view,"model","gpt-6.3-astra") && qa_is(qh_view,"draft","Project draft") && qa_is(qh_view,"sidebar_mode","timeline") && j_n(qh_view,"sidebar_width")==310,"Restart lost project or settings");
    qh_close();qa_pass("Service restart restores session, project and settings");
}
fn nh_programs(){
    let sequence=j_array();let i=0;while i<17{j_push(sequence,qh_tool("fn main(){return 0;}",h_int(i)));i=i+1;}
    j_push(sequence,qh_message("All steps checked"));qh_test("persistent",sequence);qh_submit("Exercise the complete tool loop");qh_quiet();
    let state=qh_saved();let cards=j_need(state,"cards");
    h_assert(qa_is(state,"model","gpt-6.3-astra") && j_n(state,"turn_started")>0 && qa_count_where(cards,"kind","result")==17 && qa_is(qa_last(cards),"text","All steps checked") && !h_has(j_dump(state),"<persistent_mode>"),"Tool loop stopped or leaked instructions");
    qh_close();qa_pass("17 real programs finish in one Astra turn without private reminders in history");
    let code="fn main(){let id=worker_start(\"Counter\",\"Calculate six times seven\");let x=alloc(8);store64(x,77);let row=worker_await(id);let value=worker_result(row);db_io(0,1,db_word(value),db_bytes(value));return load64(x)-77;}";
    let fixture=qa_main(j_push(qa_one(qh_tool(code,"delegate")),qh_message("Worker finished")));
    j_set(fixture,"workers",j_set(j_object(),"1",qa_one(qh_message("42"))));qh_test("workers",fixture);
    qh_permission("workers",1);qh_submit("Delegate");qh_quiet();let result=qh_result();
    h_assert(qa_is(result,"stdout","42") && !j_n(result,"exit_code"),"Worker did not resume parent VM");
    qh_num("load_worker","id",1);qh_wait_int("worker_owner",1);h_assert(h_has(j_dump(qh_field("worker_messages")),"42"),"Lost worker messages");qh_close();qa_pass("Worker scheduler restores parent heap and loads worker messages");
}
fn nh_cancel(){
    let events=qh_lag("Working",200);qh_test("cancel",events);qh_text("submit","text","Cancel this");qh_wait_text("stream","Working");
    let start=net_now();qh_action("cancel");qh_idle();
    h_assert(net_now()-start<1000 && !qh_active("stream") && !qh_active("permission_request"),"Slow or incomplete cancellation");qh_close();qa_pass("Stream cancellation promptly clears live state");
    qh_test("shutdown",events);qh_text("submit","text","Close during a response");qh_wait_text("stream","Working");let path=h_join(qh_root(),"session.json");qh_close();
    let state=qa_load(path);h_assert(qa_is(state,"phase","failed") && qa_is(state,"error","Cancelled.") && !qa_present(j_get(state,"pending_execution")),"Shutdown left active work");
    qa_pass("Shutdown persists cancellation before releasing the data lease");
}
fn main(argc,argv){
    qa_begin(argc,argv);qa_headless();qa_profile(qa_dir("home"));
    if !qa_arg("--skip-timing"){nt_suite();}
    nh_idle();nh_begin();nh_files();nh_programs();nh_cancel();
    qa_report("native");return 0;
}
