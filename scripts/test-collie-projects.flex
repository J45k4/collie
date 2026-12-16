// Check folder-backed projects with the service, VM, worker and desktop.
import "lib/qa-desktop.flex";
import "lib/qa-host.flex";
import "../tests/collie/host-adapters.flex";
global pr_folder=0;
global pr_other=0;
global pr_personal=0;
global pr_first=0;
global pr_second=0;
global pr_id=0;
global pr_alt=0;
fn pr_select(id){
    qh_text("select_project","id",id);while !qa_is(qh_view,"project_id",id){qh_poll();}
}
fn pr_vm(code,id){
    adapter_open(qh_root(),qa_bin("engine"),pr_folder);j_set(sv,"permissions",qh_field("policy"));
    let req=qa_str(qa_str(j_object(),"source",code),"call_id",id);j_set(req,"history",j_array());
    let result=sv_call(3,0,req);h_assert(result && !j_n(result,"exit_code"),h_cat("Project VM operation failed ",id));return result;
}
fn pr_fixture(){
    let parent="fn main(){let id=worker_start(\"Writer\",\"Save a project file\");worker_await(id);return 0;}";
    let child="fn main(){return fs_write(\"worker.txt\",db_text(\"Worker in project\"))-1;}";
    let main=qa_main(j_push(qa_one(qh_tool(parent,"parent")),qh_message("Done")));
    let worker=j_push(qa_one(qh_tool(child,"worker")),qh_message("Saved"));return j_set(main,"workers",j_set(j_object(),"1",worker));
}
fn pr_seed(){
    pr_folder=qa_dir("Example playground");pr_other=qa_dir("Other project");h_save(h_join(pr_folder,"existing.txt"),"Existing host file");
    qh_test("projects",pr_fixture());pr_personal=j_s(qh_view,"session_id");
    h_save(h_join(qh_root(),"files/old.txt"),"Keep the original workspace");
    qh_text("choose_project_folder","path",pr_folder);qh_wait_text("project_path",pr_folder);
    pr_first=j_s(qh_view,"session_id");pr_id=j_s(qh_view,"project_id");
    h_assert(h_len(pr_id) && !h_equal(pr_personal,pr_first) && qa_is(qh_view,"project_name","Example playground") && j_count(qh_field("projects"))==1,"Folder selection or session creation failed");
    let policy=qh_field("policy");h_assert(qa_is(policy,"approval_reviewer","user") && qa_is(policy,"files_write","ask") && qa_is(policy,"files_read","ask"),"Project inherited file grants");
    qh_permission("files_write",0);pr_vm("fn main(){return fs_write(\"denied.txt\",db_text(\"No\"));}","denied");
    h_assert(!h_exists(h_join(pr_folder,"denied.txt")),"Denied write reached the folder");qh_permission("files_write",1);qh_permission("files_read",1);
    let code="fn main(){if(!fs_write(\"game.html\",db_text(\"<title>Example</title>\"))){return 8;}let v=fs_read(\"existing.txt\",0,32768);if(!v){return 9;}db_io(0,1,db_word(v),db_bytes(v));return 0;}";
    h_assert(qa_is(pr_vm(code,"host-files"),"stdout","Existing host file"),"Wrong file root");
    h_assert(h_equal(h_read(h_join(pr_folder,"game.html")),"<title>Example</title>") && !h_exists(h_join(qh_root(),"files/game.html")) && !h_exists(h_join(pr_folder,"agent.flexdb")),"Workspace/database isolation failed");
    let req=j_set(j_object(),"messages",qa_one(qa_history("user","Where are my files?")));let instructions=j_s(sv_call(1,0,req),"instructions");
    h_assert(h_has(instructions,pr_folder) && !h_has(instructions,"initially empty app-private"),"Model did not receive project folder");
    qa_pass("Chosen host folder is the VM filesystem with ordinary grants and the correct model path");
}
fn pr_links(){
    let outside=qa_dir("outside");h_save(h_join(outside,"secret.txt"),"Outside");
    h_assert(!syscall(88,outside,h_join(pr_folder,"escape"),0,0,0,0),"Cannot create fixture link");
    pr_vm("fn main(){return fs_read(\"../outside/secret.txt\",0,100)!=0;}","parent");
    pr_vm("fn main(){return fs_read(\"escape/secret.txt\",0,100)!=0;}","symlink");
    // Intercept the opener with an argv recorder on an otherwise empty PATH.
    let folder=qa_dir("opener");let opener=h_join(folder,"xdg-open");let record=qa_path("link.txt");
    h_save(opener,"#!/bin/sh\nprintf '%s\\n' \"$1\" >> \"$COLLIE_TEST_LINK\"\n");
    h_assert(!syscall(90,opener,448,0,0,0,0),"Cannot prepare test opener");
    let env=h_env;h_setenv("PATH",folder);h_setenv("COLLIE_TEST_LINK",record);h_setenv("COLLIE_HEADLESS","0");se=0;
    let web="https://example.com/guide_(desktop)?q=42#play";h_assert(sv_open_link("game.html") && sv_open_link(web),"Valid workspace or web link rejected");
    let expected=h_cat3("file://",h_replace(h_join(pr_folder,"game.html")," ","%20"),h_cat3("\n",web,"\n"));
    let invalid=qa_words("javascript:alert(1) file:///etc/passwd ../session.json %2e%2e/session.json missing.html escape/secret.txt");let i=0;
    while i<h_count(invalid){se=0;h_assert(!sv_open_link(h_at(invalid,i)) && se,"Invalid message link accepted");i=i+1;}
    h_env=env;se=0;h_assert(!sv_open_link("game.html") && se && h_has(se,"headless"),"Opener enabled in headless mode");se=0;
    h_assert(h_equal(h_read(record),expected),"Unexpected external link launch");
    let file=qa_path("notes.txt");h_save(file,"Attached to the project");qh_text("files","path",file);qh_wait_len("attachments",1);
    let item=j_at(qh_field("attachments"),0);
    h_assert(h_equal(h_read(h_join(pr_folder,j_s(item,"path"))),"Attached to the project"),"Attachment outside project");
    qh_send(j_set(qh_command("read_preview"),"file",c_json("{\"path\":\"game.html\",\"type\":\"file\"}")));
    while !qa_find(qh_packets,"action","preview"){qh_poll();}
    h_assert(qa_is(j_need(qa_find(qh_packets,"action","preview"),"file"),"text","<title>Example</title>"),"Wrong preview");
    qa_pass("Previews, attachments, links, symlink rejection and headless launch isolation");
}
fn pr_chats(){
    qh_action("new_session");while !qh_active("session_id") || qa_is(qh_view,"session_id",pr_first){qh_poll();}
    pr_second=j_s(qh_view,"session_id");
    h_assert(qa_is(qh_view,"project_id",pr_id) && qa_is(qh_field("policy"),"files_read","ask"),"Wrong project or permissions on new chat");
    qh_permission("files_read",1);qh_permission("files_write",1);qh_permission("workers",1);
    let code="fn main(){let v=fs_read(\"game.html\",0,100);if(!v){return 9;}db_io(0,1,db_word(v),db_bytes(v));return 0;}";
    h_assert(qa_is(pr_vm(code,"shared"),"stdout","<title>Example</title>"),"Chats did not share files");
    qh_submit("Write from a worker");qh_quiet();h_assert(h_equal(h_read(h_join(pr_folder,"worker.txt")),"Worker in project"),"Wrong worker root");
    qa_pass("New chats keep separate grants and workers share the selected folder");
    qh_text("choose_project_folder","path",pr_other);qh_wait_text("project_path",pr_other);pr_alt=j_s(qh_view,"project_id");
    h_assert(!h_equal(pr_id,pr_alt),"Folders conflated");pr_select(pr_id);qh_wait_text("session_id",pr_second);
    qh_text("choose_project_folder","path",pr_folder);qh_response();h_assert(j_count(qh_field("projects"))==2 && qa_is(qh_view,"project_id",pr_id),"Duplicate project");
    pr_select("");qh_wait_text("session_id",pr_personal);h_assert(h_equal(h_read(h_join(qh_root(),"files/old.txt")),"Keep the original workspace"),"Lost personal files");
    pr_select(pr_id);qh_wait_text("session_id",pr_second);qh_close();qh_test("projects",j_array());
    h_assert(qa_is(qh_view,"project_id",pr_id) && qa_is(qh_view,"session_id",pr_second) && qa_is(qh_view,"project_path",pr_folder),"Restart lost project");
    let moved=qa_path("temporarily moved");h_assert(!syscall(82,pr_folder,moved,0,0,0,0),"Cannot move test project");
    h_save(h_join(qh_root(),"files/game.html"),"Do not fall back here");
    pr_vm("fn main(){return fs_read(\"game.html\",0,100)!=0;}","missing-folder");
    h_assert(!syscall(82,moved,pr_folder,0,0,0,0),"Cannot restore test project");
    qa_data=qh_data;qh_close();qa_pass("Reopen the latest chat, deduplicate projects, preserve personal files and avoid fallback on missing folders");
}
fn pr_show(){
    qa_replay("desktop-project-start",24);
    if qa_visible("projects-add"){return 0;}
    if !qa_visible("sidebar-project"){
        let i=0;
        while i<j_count(qa_rows){
            let key=j_s(j_at(qa_rows,i),"key");
            if h_has(key,"desktop-toggle") || h_equal(key,"workspace-toggle-sidebar"){qa_press(100,key);i=j_count(qa_rows);}
            i=i+1;
        }
    }
    qa_click(230,"sidebar-project","projects");
}
fn pr_picker(name){
    pr_show();
    qa_replay(name,55);qa_focused("projects-add");
    h_assert(qa_is(qa_state,"page","projects") && qa_w("projects-panel")<=560 && qa_y("projects-panel")>=0 && qa_bottom("projects-panel")<=qa_height,"Project picker outside viewport");
    qa_shows(h_cat3("project-",pr_id,"-path"));qa_shows(h_cat3("project-",pr_alt,"-path"));
}
fn pr_ui(){
    pr_picker("desktop-projects");qa_pass("Project picker shows both folders and focuses the add action");
    pr_show();qa_click(380,h_cat("project-",pr_alt),"select_project");qa_replay("desktop-project-selected",65);
    h_assert(qa_is(qa_state,"project_id",pr_alt) && qa_is(qa_state,"page","chat"),"Project change did not return to chat");
    qa_multi=1;qa_key(160,17,64);qa_replay("desktop-project-new",65);
    h_assert(qa_is(qa_state,"project_id",pr_alt) && qa_count_where(j_need(qa_state,"sessions"),"project_id",pr_alt)==2,"New chat lost project membership");
    let path=h_join(qa_data,h_cat3("sessions/",j_s(qa_state,"session_id"),"/session.json"));
    h_assert(qa_is(qa_load(path),"project_id",pr_alt),"Project selection did not persist");
    qa_multi=0;qa_width=800;qa_height=700;pr_picker("desktop-project-narrow");qa_pass("Project selection, new-chat membership and narrow window layout");
}
fn main(argc,argv){
    qa_gui(argc,argv,1280,860);if !qa_capture{qa_capture=qa_out;}pr_seed();pr_links();pr_chats();pr_ui();qa_report("projects");return 0;
}
