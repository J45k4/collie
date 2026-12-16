// Sidebar activity, project grouping, divider and scrollbar regressions.
import "lib/qa-desktop.flex";
global sb_rows=0;
global sb_now=0;
global sb_settings=0;
fn sb_add(id,project,title,reply){
    let seed=qa_nav(h_cat("Draft for ",id));qa_str(seed,"project_id",project);qa_num(seed,"last_activity",sb_now-h_count(sb_rows)*3600000);
    qa_num(j_need(seed,"navigation"),"workspace_mode",1);
    j_set(seed,"messages",j_push(qa_one(qa_history("user",title)),qa_history("assistant",reply)));
    j_set(seed,"cards",j_push(qa_one(qa_card("user",title)),qa_card("assistant",reply)));qa_session(id,seed);h_add(sb_rows,id);
}
fn sb_project(id,name){return qa_str(qa_str(qa_str(j_object(),"id",id),"name",name),"path",qa_dir(name));}
fn sb_run(name){qa_width=1280;qa_replay(h_cat("desktop-sidebar-",name),65);}
fn sb_seed(){
    sb_now=qa_now()*1000;sb_rows=h_vec();sb_settings=h_join(qa_data,"settings.json");
    j_save(h_join(qa_data,"projects.json"),j_push(qa_one(sb_project("alpha","Collie desktop")),sb_project("beta","Garden planner")));
    sb_add("alpha-plan","alpha","Plan the desktop layout","A clear sidebar and a readable conversation.");
    sb_add("beta-notes","beta","Plan next spring","Choose plants and organize the garden.");
    sb_add("personal","","Weekend notes","A few ideas to come back to.");
    sb_add("alpha-rendering","alpha","Improve text rendering","Check selection, fonts, and message tables.");qa_select("alpha-plan");
}
fn sb_fold(){return cj_int(j_need(qa_state,"sidebar_closed"),"beta");}
fn sb_open(){qa_click(220,"desktop-session-beta-notes","desktop_open_session");}
fn sb_chats(){
    sb_run("projects");qa_shows("sidebar-group- sidebar-group-alpha sidebar-group-beta sidebar-projects-add sidebar-new-alpha");
    h_assert(qa_is(qa_state,"sidebar_mode","projects") && qa_y("sidebar-group-alpha")<qa_y("desktop-session-alpha-plan") && qa_y("desktop-session-alpha-plan")<qa_y("desktop-session-alpha-rendering") && qa_y("desktop-session-alpha-rendering")<qa_y("sidebar-group-beta"),"Wrong project groups");
    h_assert(qa_y("desktop-brand")<=qa_y("desktop-new") && qa_y("desktop-new")<qa_bottom("desktop-brand") && qa_right("desktop-new")<=qa_x("desktop-new-project"),"Header controls overlap");
    qa_pass("Grouped projects have separate chat and project actions");
    qa_click_id(100,"sidebar-mode-timeline","sidebar_mode",1);sb_run("timeline");qa_hides("sidebar-group-alpha");
    h_assert(qa_is(qa_state,"sidebar_mode","timeline"),"Expected timeline");let i=0;let last=-1;
    while i<h_count(sb_rows){
        let key=h_cat("desktop-session-",h_at(sb_rows,i));
        h_assert(qa_y(key)>=last && qa_visible(h_cat(key,"-project")) && qa_visible(h_cat(key,"-date")),"Unexpected timeline order or metadata");last=qa_y(key);i=i+1;
    }
    qa_pass("Timeline combines chats in activity order with project names and dates");
    sb_open();sb_run("cross-project");
    h_assert(qa_is(qa_state,"sidebar_mode","timeline") && qa_is(qa_state,"session_id","beta-notes") && qa_is(qa_state,"project_id","beta"),"Wrong session selected");
    qa_shows("desktop-session-alpha-plan desktop-session-alpha-rendering desktop-session-personal desktop-session-beta-notes");
    h_assert(qa_is(qa_load(sb_settings),"sidebar_mode","timeline") && qa_is(j_need(qa_load(h_join(qa_data,"sessions/alpha-plan/session.json")),"navigation"),"draft","Draft for alpha-plan"),"Lost draft or mode");
    sb_run("timeline-restored");h_assert(qa_is(qa_state,"sidebar_mode","timeline") && qa_is(qa_state,"project_id","beta"),"Lost current project");
    qa_pass("Timeline and outgoing draft survive a cross-project switch and restart");
    qa_click(100,"sidebar-mode-projects","sidebar_mode");qa_click(180,"sidebar-fold-beta","sidebar_group");qa_click(220,"sidebar-fold-alpha","sidebar_group");
    qa_click(300,"sidebar-new-alpha","project_new_chat");sb_run("groups-restored");let id=j_s(qa_state,"session_id");
    h_assert(qa_is(qa_state,"sidebar_mode","projects") && sb_fold() && !cj_int(j_need(qa_state,"sidebar_closed"),"alpha") && qa_is(qa_state,"project_id","alpha"),"Group state changed");
    i=0;while i<h_count(sb_rows){h_assert(!h_equal(h_at(sb_rows,i),id),"New action reused an existing session");i=i+1;}
    qa_hides("desktop-session-beta-notes");h_assert(qa_visible(h_cat("desktop-session-",id)) && qa_is(qa_load(h_join(qa_data,h_cat3("sessions/",id,"/session.json"))),"project_id","alpha"),"Wrong new project");
    sb_run("fold-restored");qa_hides("desktop-session-beta-notes");h_assert(sb_fold() && qa_is(qa_state,"sidebar_mode","projects"),"Lost fold preference");qa_pass("New project chat and global group preferences");
    qa_edit(100,"desktop-search","query","Garden");sb_run("search");qa_shows("desktop-session-beta-notes");qa_hides("desktop-session-alpha-plan");
    h_assert(sb_fold(),"Search changed group collapse preference");qa_pass("Search reveals matches inside collapsed projects");
}
fn sb_drag(at,x,to){qa_mouse(at,1025,1,x,450);qa_move(at+40,to,450);qa_mouse(at+80,1026,1,to,450);}
fn sb_width(w){h_assert(j_n(qa_load(sb_settings),"sidebar_width")==w,"Wrong stored sidebar width");}
fn sb_resize(){
    qa_edit(80,"desktop-search","query","");qa_move(120,255,450);sb_drag(160,255,403);sb_run("resized");
    h_assert(qa_w("desktop-sidebar")==400 && qa_x("desktop-main")==406,"Divider position");sb_width(400);
    qa_move(120,403,450);qa_click(160,"sidebar-fold-beta","sidebar_group");sb_open();sb_run("resize-restored");
    h_assert(qa_is(qa_state,"session_id","beta-notes") && qa_w("desktop-sidebar")==400,"Lost width");qa_pass("Divider drag persists across switching and restart");
    sb_drag(100,403,-100);sb_drag(240,223,2000);sb_run("resize-limits");
    h_assert(qa_w("desktop-sidebar")==520 && qa_w("desktop-main")>=520,"Bad divider limits");qa_resize(100,960,1000);sb_run("resize-window");
    h_assert(qa_w("desktop-sidebar")==434 && qa_w("desktop-main")==520,"Main pane too narrow");sb_width(520);sb_run("resize-wide");
    h_assert(qa_w("desktop-sidebar")==520,"Lost width in wide window");qa_pass("Width limits preserve chat space and restore preferred width");
    qa_mouse(100,1025,1,523,450);qa_move(140,363,450);qa_num(qa_input(180,"focus"),"focused",0);
    qa_move(220,803,450);qa_mouse(260,1026,1,803,450);qa_num(qa_input(300,"focus"),"focused",1);qa_key(340,79,0);sb_run("resize-focus");
    h_assert(qa_w("desktop-sidebar")==376,"Lost keyboard adjustment");qa_focused("desktop-sidebar-divider");sb_width(376);qa_pass("Focus loss releases resize capture and keyboard adjustment works");
}
fn sb_scroll(){
    let i=0;while i<24{
        let text=h_cat("Earlier conversation ",h_int(i));let row=qa_num(qa_str(j_object(),"project_id",""),"last_activity",sb_now+i*1000);
        j_set(row,"messages",qa_one(qa_history("user",text)));j_set(row,"cards",qa_one(qa_card("user",text)));qa_session(h_cat("overflow-",h_int(i)),row);i=i+1;
    }
    j_save(sb_settings,qa_str(qa_num(qa_load(sb_settings),"sidebar_width",252),"sidebar_mode","timeline"));
    sb_run("scrollbar");qa_active();let key="desktop-sessions-scroll";let x=qa_right(key);let top=qa_y(key);let bottom=qa_bottom(key);
    h_assert(j_n(qa_box(key),"content_height")>qa_h(key) && x==qa_w("desktop-sidebar") && qa_rgb(x-6,top+8)==0x708780,"Sidebar thumb not visible");
    let session=j_s(qa_state,"session_id");let original=qa_layout;qa_mouse(100,1025,1,x-6,top+10);qa_move(160,x-6,bottom-1);qa_mouse(220,1026,1,x-6,bottom-1);
    sb_run("scrollbar-drag");qa_active();h_assert(j_n(qa_box(key),"scroll_y")==j_n(qa_box(key),"content_height")-qa_h(key),"Drag missed bottom");
    h_assert(qa_is(qa_state,"session_id",session) && j_n(qa_box("chat-scroll"),"scroll_y")==j_n(j_need(original,"chat-scroll"),"scroll_y"),"Moved conversation");
    let controls=qa_words("desktop-search desktop-sidebar-mode desktop-tools");i=0;
    while i<h_count(controls){let k=h_at(controls,i);h_assert(qa_y(k)==j_n(j_need(original,k),"y"),"Sidebar control moved");i=i+1;}
    qa_pass("Scrollbar reaches older chats without moving search, tools or conversation");
}
fn main(argc,argv){
    qa_gui(argc,argv,1280,1000);qa_multi=1;if !qa_capture{qa_capture=qa_out;}sb_seed();sb_chats();sb_resize();sb_scroll();qa_report("sidebar");return 0;
}
