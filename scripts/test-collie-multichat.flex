// Optional multi-chat mode. Check concurrent host tasks and the real desktop.
import "lib/qa-workspace.flex";
import "lib/qa-host.flex";
import "lib/qa-system.flex";
global mc_a=0;
global mc_b=0;
global mc_display=0;
fn mc_turn(label,delay){
    let text=h_cat(label," reply");let events=qa_one(qa_str(qa_str(j_object(),"type","response.output_text.delta"),"delta",text));
    let i=0;while i<delay{j_push(events,qa_str(j_object(),"type","response.created"));i=i+1;}
    j_push(events,qa_done(qa_message(text)));return j_set(j_object(),"events",events);
}
fn mc_fixture(ui,again){
    let chats=j_object();let alpha=j_array();let delay=55;if ui{delay=25;}
    if !again{j_push(alpha,mc_turn("Alpha",delay));}if ui{j_push(alpha,mc_turn("Alpha again",45));}
    j_set(chats,"alpha",alpha);j_set(chats,"beta",qa_one(mc_turn("Beta",delay)));
    let fixture=j_set(j_object(),"chats",chats);if ui{j_set(fixture,"main",qa_one(mc_turn("New",0)));}
    j_save(qa_fixture,fixture);
}
fn mc_seed(dir){
    qa_data=qa_dir(dir);let names=qa_words("alpha beta gamma");let i=0;
    while i<3{
        let name=h_at(names,i);let seed=qa_nav(h_cat(name," draft"));qa_num(j_need(seed,"navigation"),"workspace_mode",1);
        let text=h_cat(name," original");qa_str(seed,"model",h_cat("old-",name));j_set(seed,"messages",qa_one(qa_history("user",text)));
        j_set(seed,"cards",qa_one(qa_card("user",text)));qa_session(name,seed);i=i+1;
    }
    j_save(h_join(qa_data,"settings.json"),c_json("{\"current\":\"alpha\",\"model\":\"gpt-6.1-sol\"}"));
}
fn mc_tag(kind,session){return qa_str(qh_command(kind),"chat_session",session);}
fn mc_says(view,text){return qa_find(j_need(view,"cards"),"text",text)!=0;}
fn mc_nav(sid,draft){
    let item=qa_nav(draft);qa_num(j_need(item,"navigation"),"workspace_mode",1);return qa_str(item,"session_id",sid);
}
fn mc_host(){
    mc_seed("host");mc_fixture(0,0);qh_views=j_object();
    qh_open(qa_data,h_args("--multi-chat","--fixture",qa_fixture,0,0,0));
    qh_send(qa_num(qa_str(qh_command("chat_open"),"id","beta"),"chat_panel",3));
    while !cj_int(j_get(qh_views,"beta"),"total"){qh_poll();}
    let alpha=j_need(qh_views,"alpha");let beta=j_need(qh_views,"beta");
    h_assert(qa_is(alpha,"model","gpt-6.3-astra") && qa_is(beta,"model","gpt-6.3-astra"),"Saved model overrode Astra");
    qa_pass("Old global and per-chat model choices are ignored");
    qh_send(qa_str(mc_tag("submit","alpha"),"text","Alpha task"));qh_send(qa_str(mc_tag("submit","beta"),"text","Beta task"));
    while !cj_int(alpha,"busy") || !cj_int(beta,"busy"){qh_poll();}
    while !qa_is(alpha,"stream","Alpha reply") || !qa_is(beta,"stream","Beta reply"){qh_poll();}
    qa_pass("Two conversations run and stream concurrently with independent tags");
    qh_send(mc_tag("cancel","alpha"));while cj_int(alpha,"busy"){qh_poll();}
    h_assert(cj_int(beta,"busy"),"Cancelling Alpha stopped Beta");while cj_int(beta,"busy"){qh_poll();}
    h_assert(mc_says(beta,"Beta reply") && !mc_says(alpha,"Beta task"),"Mixed chat histories");qa_pass("Cancellation is local to the selected chat");
    let navs=j_push(qa_one(mc_nav("alpha","Alpha kept")),mc_nav("beta","Beta kept"));
    let data=c_json("{\"active_session\":\"beta\",\"draft\":\"Beta kept\",\"page\":\"chat\"}");j_set(data,"chat_navigation",navs);
    qh_send(j_set(qh_command("navigation"),"data",data));qh_close();qh_views=0;
    let i=0;while i<2{
        let nav=j_at(navs,i);let path=h_join(qa_data,h_cat3("sessions/",j_s(nav,"session_id"),"/session.json"));
        h_assert(qa_is(j_need(qa_load(path),"navigation"),"draft",j_s(j_need(nav,"navigation"),"draft")),"Lost chat draft");i=i+1;
    }
    qa_pass("Per-chat drafts and sessions persist at shutdown");
}
fn mc_run(name,frames){
    let id=h_cat("multichat-",name);let path=qa_bin(h_cat(id,"-window.json"));
    qa_extra=h_args("--dump-window",path,0,0,0,0);qw_replay(id,frames);qw_fresh();
    if mc_display{let window=qa_load(path);h_assert(qa_is(window,"backend","wayland") && !cj_int(window,"sdl_loaded"),"Unexpected backend");}
}
fn mc_panel(sid){return qa_find(qw_panels(),"session_id",sid);}
fn mc_view(sid){return j_need(mc_panel(sid),"chat");}
fn mc_key(id,suffix){if id==1{return suffix;}return h_cat(qa_panel(id),suffix);}
fn mc_open(at,sid){qa_click(at,h_cat("desktop-session-",sid),"desktop_open_session");}
fn mc_split(id,target,below){
    let tab=h_cat("workspace-tab-",h_int(id));let box=h_cat("workspace-group-",h_int(qw_group(target)));
    let x=qa_right(box)-20;let y=qa_center_y(box);if below{x=qa_center_x(box);y=qa_bottom(box)-20;}
    qw_drag(200,qa_x(tab)+15,qa_y(tab)+15,x,y);
}
fn mc_type(at,id,text){
    let key=mc_key(id,"composer-draft");qa_tap(at,qa_x(key)+30,qa_center_y(key));qa_key(at+80,4,64);qa_type(at+120,text);
}
fn mc_drafts(){h_assert(qa_is(mc_view("alpha"),"draft","Alpha edited") && qa_is(mc_view("beta"),"draft","Beta edited"),"Independent drafts changed");}
fn mc_div(node){return h_cat("workspace-divider-",h_int(j_n(node,"id")));}
fn mc_chats(){
    mc_seed("ui");mc_fixture(1,0);mc_open(250,"beta");mc_run("open-beta",70);
    mc_a=j_n(mc_panel("alpha"),"id");mc_b=j_n(mc_panel("beta"),"id");
    h_assert(qa_is(mc_view("alpha"),"draft","alpha draft") && qa_is(mc_view("beta"),"draft","beta draft"),"Lost loaded drafts");qa_pass("Saved chats open with independent drafts");
    mc_split(mc_b,mc_a,0);mc_run("side-by-side",70);
    h_assert(qa_x(mc_key(mc_b,"composer-draft"))>qa_x(mc_key(mc_a,"composer-draft")) && qa_visible(mc_key(mc_a,"card-0-user")) && qa_visible(mc_key(mc_b,"card-0-user")),"Expected two independently keyed panes");qa_pass("Side-by-side messages and composers have independent widget keys");
    mc_type(600,mc_a,"Alpha edited");mc_type(900,mc_b,"Beta edited");mc_run("drafts",110);mc_drafts();mc_run("drafts-restart",70);mc_drafts();
    qa_pass("Editing either composer preserves both drafts across restart");
    let div=mc_div(qw_root());let x=qa_x(div)-3;let y=qa_y(div)+150;qw_drag(200,x,y,x-130,y);mc_run("resize-side-by-side",70);
    h_assert(j_n(qw_root(),"ratio")<500,"Missed divider");qa_pass("Split can be resized beside visible divider");
    qa_click(200,mc_key(mc_a,"composer-send"),"send");qa_click(300,mc_key(mc_b,"composer-send"),"send");mc_open(450,"gamma");mc_open(470,"beta");mc_run("stream-and-open-gamma",230);
    h_assert(mc_says(mc_view("alpha"),"Alpha reply") && mc_says(mc_view("beta"),"Beta reply") && !mc_says(mc_view("alpha"),"Beta reply"),"Mixed responses");
    h_assert(qa_is(mc_view("gamma"),"draft","gamma draft") && j_n(qa_state,"chat_active")==mc_b,"Delayed open stole focus");qa_pass("Concurrent replies stay with their panels while another chat opens");
    let gamma=j_n(mc_panel("gamma"),"id");mc_open(200,"beta");mc_run("reopen-beta",70);h_assert(j_count(qw_panels())==3,"Duplicate panel");
    qw_middle(200,gamma);mc_run("close-gamma",70);h_assert(!mc_panel("gamma") && mc_says(mc_view("beta"),"Beta reply"),"Lost remaining chat");
    qa_pass("Middle close keeps the remaining conversation intact");
    mc_fixture(1,1);qa_edit(200,mc_key(mc_a,"composer-draft"),"draft","Alpha background");qa_click(280,mc_key(mc_a,"composer-send"),"send");
    qw_close(450,mc_a);mc_run("close-running-alpha",220);h_assert(!mc_panel("alpha") && !mc_says(mc_view("beta"),"Alpha again reply"),"Background result leaked");
    mc_open(200,"alpha");mc_run("reopen-completed-alpha",70);h_assert(mc_says(mc_view("alpha"),"Alpha again reply"),"Missing background completion");
    qa_pass("Reopening a running chat restores its background result");
}
fn mc_nested(){
    mc_a=j_n(mc_panel("alpha"),"id");mc_split(mc_a,mc_b,1);mc_run("chat-below",70);
    h_assert(qa_is(qw_root(),"axis","column"),"Missing horizontal split");let bar=mc_div(qw_root());let x=qa_center_x(bar);let y=qa_y(bar)-3;
    qw_drag(200,x,y,x,y-100);qa_key(450,82,0);mc_run("resize-horizontal",70);let ratio=j_n(qw_root(),"ratio");mc_run("resize-restart",70);
    h_assert(ratio<450 && j_n(qw_root(),"ratio")==ratio,"Horizontal resize did not persist");qa_pass("Horizontal dividers take mouse and arrow keys and persist");
    qa_key(200,17,64);mc_run("new-chat",70);
    h_assert(j_count(qw_panels())==3 && j_count(j_need(mc_view("alpha"),"cards")) && j_count(j_need(mc_view("beta"),"cards")),"Ctrl+N lost a chat");
    let fresh=0;let i=0;while i<3{
        let item=j_at(qw_panels(),i);if !qa_is(item,"session_id","alpha") && !qa_is(item,"session_id","beta"){fresh=item;}i=i+1;
    }
    let chat=j_need(fresh,"chat");
    h_assert(h_len(j_s(fresh,"session_id")) && cj_int(chat,"total")>0 && !j_count(j_need(chat,"cards")),"New chat is not empty");
    qa_pass("New chat retains existing panels");
    mc_split(j_n(fresh,"id"),mc_b,0);mc_run("nested-chat-split",70);let outer=qw_root();let inner=j_need(outer,"first");
    h_assert(qa_is(outer,"axis","column") && qa_is(inner,"axis","row"),"Wrong nested split");
    bar=mc_div(inner);x=qa_x(bar)+3;y=qa_y(bar)+70;qw_drag(200,x,y,x+100,y);mc_run("resize-nested",70);
    h_assert(j_n(qw_root(),"ratio")==j_n(outer,"ratio") && j_n(j_need(qw_root(),"first"),"ratio")>j_n(inner,"ratio"),"Resize changed adjacent split");
    qa_pass("Nested resize affects only that split and leaves no stale panels");
}
fn mc_term(){
    let rows=j_need(qa_state,"terminal_sessions");h_assert(j_count(rows)==1,"Wrong number of PTYs");return j_at(rows,0);
}
fn mc_terminal(){
    qw_tab(400,mc_a);qa_key(550,13,64);mc_run("chat-terminal",100);let term=mc_term();let root=h_join(qa_data,"sessions/alpha/files");
    h_assert(qa_is(term,"project_path",root),"Shell in wrong directory");let key=h_cat("terminal-screen-",h_int(j_n(term,"id")));
    let x=qa_x(key)+20;let y=qa_y(key)+20;qw_tab(150,mc_a);qa_key(250,13,64);qa_tap(400,x,y);
    qa_type(500,"echo PID:$$:BEFORE\n");mc_open(850,"beta");qa_tap(1100,x,y);qa_type(1200,"echo PID:$$:AFTER; pwd\n");mc_run("chat-terminal-origin",160);
    term=mc_term();let text=j_s(term,"output");let pos=h_find(text,"\nPID:");h_assert(pos>=0,"Missing first PID");
    let pid=qy_digit(text+pos+5);let marker=h_cat3("\nPID:",h_int(pid),":");
    h_assert(pid>0 && h_has(text,h_cat(marker,"BEFORE")) && h_has(text,h_cat(marker,"AFTER")) && qa_is(term,"cwd",root) && !cj_int(term,"exited"),"Switching chats replaced the shell");
    qa_pass("Terminal keeps its shell PID and original directory across chat switches");
}
fn main(argc,argv){
    qa_gui(argc,argv,1600,1000);qw_shell();qa_multi=1;mc_display=qa_opt("--wayland-session",0);
    if mc_display{qy_session(mc_display,0);}mc_host();mc_chats();mc_nested();mc_terminal();qa_report("multichat");return 0;
}
