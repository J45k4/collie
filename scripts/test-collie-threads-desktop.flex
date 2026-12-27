// Real renderer, pointer events, narrow layout and migration from tabbed chats.
import "lib/qa-desktop.flex";
global td_day=0;
global td_cards=0;
global td_messages=0;
global td_saved=0;
fn td_add(role,text){
    let stamp=h_cat3(td_day," 08:",h_int(j_count(td_cards)+20));
    j_push(td_cards,qa_str(qa_card(role,text),"local_stamp",stamp));j_push(td_messages,qa_history(role,text));
}
fn td_run(name){
    qa_replay(name,75);if qa_capture{j_save(h_join(qa_capture,h_cat(name,".json")),qa_state);}
}
fn td_seed(){
    qa_select("main");td_cards=j_array();td_messages=j_array();td_day=h_trim(h_out(h_ok(h_args("date","+%F",0,0,0,0))));
    td_add("user","Can we plan a weekend in Helsinki?");
    td_add("assistant","Start at the **Market Square**, then take the ferry to Suomenlinna. Leave the afternoon open for a walk by the sea.");
    td_add("user","What about Sunday?");td_add("assistant","Visit Oodi library and have lunch near Töölönlahti.");
    let session=qa_nav("Main draft");j_set(session,"messages",td_messages);j_set(session,"archive",td_messages);j_set(session,"cards",td_cards);
    td_saved=h_join(qa_session("main",session),"session.json");
    let text="The ferry takes about 15 minutes.";let events=qa_one(qa_str(qa_str(j_object(),"type","response.output_text.delta"),"delta",text));
    j_push(events,qa_done(qa_message(text)));j_save(qa_fixture,qa_main(qa_one(j_set(j_object(),"events",events))));
}
fn td_reply(){
    td_run("main");h_assert(qa_is(qa_state,"local_day",td_day),"Wrong local day");
    qa_shows("card-0-thread card-1-thread card-2-thread card-3-thread card-0-day-label card-1-time composer-draft");
    qa_hides("card-1-day-label card-2-day-label card-3-day-label workspace-toolbar workspace-sidebar thread-lane");
    qa_press(150,"card-1-thread");qa_submit(300,"thread-draft","draft","How long is the ferry ride?");td_run("reply");
    qa_shows("thread-lane chat-scroll");qa_hides("composer-draft");qa_focused("thread-draft");
    h_assert(j_n(qa_state,"thread_id")==2 && qa_right("main-lane")<=qa_x("thread-lane") && qa_right("thread-lane")==1280,"Bad desktop split");
    let saved=qa_load(td_saved);let replies=j_need(saved,"cards");
    h_assert(qa_same(j_need(saved,"messages"),td_messages) && qa_same(j_need(saved,"archive"),td_messages),"Reply changed main conversation");
    h_assert(j_count(replies)==6,"Expected two thread cards");let i=4;
    while i<6{
        let card=j_at(replies,i);h_assert(j_n(card,"thread_id")==2 && h_len(j_s(card,"local_stamp"))==16,"Bad thread reference");i=i+1;
    }
    let history=j_need(j_need(j_need(saved,"thread_contexts"),"2"),"messages");
    h_assert(qa_prefix(history,j_push(qa_one(j_at(td_messages,0)),j_at(td_messages,1)),2) && qa_is(qa_last(history),"content","The ferry takes about 15 minutes."),"Wrong parent context");
    qa_pass("Reply uses the selected turn and preserves main history");
    qa_edit(150,"thread-draft","draft","Thread draft");qa_click(300,"thread-close","close_thread");td_run("closed");
    qa_draft("Main draft");qa_hides("thread card-5");qa_shows("card-1-thread");
    qa_click_id(150,"card-1-thread","open_thread",2);td_run("reopened");qa_draft("Thread draft");qa_shows("card-5");
    qa_pass("Separate drafts, closed transcript and saved thread survive restart");
    qa_click_id(150,"card-2-thread","open_thread",3);td_run("other");qa_draft("");qa_shows("thread-empty");qa_hides("card-5");
    h_assert(j_n(qa_state,"thread_id")==3,"Wrong parent");
    qa_width=640;qa_request(150,"back");qa_click(300,"chat-threads","threads");td_run("index");qa_shows("thread-item-2");qa_hides("thread-item-3");
    qa_click(150,"chat-threads","threads");qa_click_id(300,"thread-item-2","open_thread",2);td_run("narrow");qa_draft("Thread draft");
    qa_shows("card-5");qa_hides("chat-scroll");h_assert(qa_w("thread-lane")==640,"Thread should fill a narrow viewport");
    qa_pass("Switching parents, Back, thread list and full-width narrow view");
    qa_width=1280;
}
fn td_sidebar(name){qa_click(150,"thread-close","close_thread");qa_click(300,"desktop-toggle","desktop_sidebar");td_run(name);}
fn td_one_chat(ws,id){
    let panels=j_need(ws,"panels");let n=0;let i=0;
    while i<j_count(panels){
        let panel=j_at(panels,i);if qa_is(panel,"kind","chat"){n=n+1;h_assert(qa_is(panel,"session_id",id) && j_n(panel,"id")==32,"Wrong active panel");}
        i=i+1;
    }
    h_assert(n==1,"Expected a single chat");
}
fn td_history(id,draft,name){
    qa_key(150,14,64);qa_click(350,h_cat("session-",id),"open_session");td_run(name);
    h_assert(qa_is(qa_state,"session_id",id),"History switched to wrong conversation");qa_draft(draft);td_one_chat(j_need(qa_state,"workspace"),id);
}
fn td_restore(){
    td_sidebar("workspace");qa_shows("workspace-sidebar sidebar-main workspace-side-threads sidebar-thread-2");
    qa_hides("workspace-toolbar workspace-tab-1 workspace-side-chats desktop-new");
    qa_press(150,"sidebar-thread-2");td_run("sidebar-reply");qa_draft("Thread draft");qa_shows("thread-lane");qa_hides("workspace-sidebar");
    h_assert(j_n(qa_state,"thread_id")==2,"Sidebar opened wrong thread");
    td_sidebar("workspace-again");qa_click(150,"sidebar-main","workspace_chat");td_run("returned");qa_hides("workspace-toolbar workspace-sidebar");qa_draft("Main draft");
    qa_pass("Workspace stays accessible and Chat returns to the main conversation");
    let other=qa_nav("Other draft");qa_num(j_need(other,"navigation"),"workspace_mode",1);
    j_set(other,"messages",qa_one(j_at(td_messages,0)));j_set(other,"cards",qa_one(j_at(td_cards,0)));
    let ids=c_json("[1,30,31,33,34,32]");let names=qa_words("other old-a old-b old-c old-d main");
    let panels=j_array();let paths=h_vec();let i=0;
    while i<6{
        let sid=h_at(names,i);if i<5{h_add(paths,h_join(qa_session(sid,other),"session.json"));}
        let panel=qa_num(c_json("{\"kind\":\"chat\",\"title\":\"Chat\"}"),"id",j_value(j_at(ids,i)));
        j_push(panels,qa_str(panel,"session_id",sid));i=i+1;
    }
    let before=h_read(h_at(paths,0));j_push(panels,c_json("{\"id\":11,\"kind\":\"file\",\"title\":\"note.txt\",\"path\":\"note.txt\",\"text\":\"Unsaved edits\",\"saved\":\"Old\",\"dirty\":true}"));
    let ws=c_json("{\"version\":1,\"next\":34,\"focused\":32,\"side\":\"chats\",\"root\":{\"id\":17,\"axis\":\"column\",\"ratio\":700,\"first\":{\"id\":26,\"tabs\":[1,30,31,32,33,34],\"active\":32},\"second\":{\"id\":16,\"tabs\":[11],\"active\":11}}}");
    let path=h_join(qa_data,"workspaces/desktop.json");j_save(path,j_set(ws,"panels",panels));td_run("restored");
    h_assert(j_n(qa_state,"chat_active")==32,"Wrong restored panel");qa_draft("Main draft");
    qa_hides("workspace-toolbar composer-draft");qa_shows("chat-panel-32::composer-draft");
    qa_press(250,"chat-panel-32::card-1-thread");td_run("restored-reply");qa_focused("chat-panel-32::thread-draft");qa_draft("Thread draft");
    qa_key(250,41,0);td_run("escape");qa_draft("Main draft");qa_focused("chat-panel-32::composer-draft");
    ws=qa_load(path);td_one_chat(ws,"main");let root=j_need(ws,"root");let file=qa_find(j_need(ws,"panels"),"kind","file");
    h_assert(qa_same(j_need(j_need(root,"first"),"tabs"),c_json("[32]")) && qa_same(j_need(j_need(root,"second"),"tabs"),c_json("[11]")) && qa_is(file,"text","Unsaved edits"),"Restoring tabs lost dirty editor");
    i=0;while i<5{h_assert(h_equal(h_read(h_at(paths,i)),before),"Changed a background session");i=i+1;}
    qa_pass("Six legacy tabs reopen as the active chat with thread drafts and a dirty editor intact");
    qa_click(150,"chat-panel-32::desktop-toggle","desktop_sidebar");td_run("single-workspace");
    qa_shows("workspace-tab-32 workspace-tab-11 workspace-side-threads");qa_hides("workspace-side-chats");td_one_chat(j_need(qa_state,"workspace"),"main");
    h_assert(!qa_count("desktop-session-") && h_count(h_entries(h_join(qa_data,"sessions")))==6,"Workspace toggle created a chat");
    qa_click(120,"workspace-chat","workspace_chat");qa_key(270,14,64);td_run("history");
    qa_shows("conversations-query session-other conversations-new");
    td_history("other","Other draft","history-return");h_assert(qa_is(j_need(qa_load(td_saved),"navigation"),"draft","Main draft"),"Lost main draft");
    td_history("main","Main draft","history-back");qa_pass("History replaces the main chat in place and preserves both drafts");
    qa_key(180,17,64);td_run("fresh");let fresh=j_s(qa_state,"session_id");
    h_assert(h_len(fresh) && !h_equal(fresh,"main") && !j_count(j_need(qa_state,"cards")) && h_count(h_entries(h_join(qa_data,"sessions")))==7,"Ctrl+N did not open a fresh conversation");
    qa_focused("chat-panel-32::composer-draft");qa_draft("");td_one_chat(j_need(qa_state,"workspace"),fresh);
    td_history("main","Main draft","fresh-return");
    qa_press(180,"chat-panel-32::chat-new");td_run("new-button");
    h_assert(!qa_is(qa_state,"session_id","main") && !j_count(j_need(qa_state,"cards")),"New chat header did not switch conversations");
    qa_focused("chat-panel-32::composer-draft");qa_draft("");td_one_chat(j_need(qa_state,"workspace"),j_s(qa_state,"session_id"));
    td_history("main","Main draft","new-return");qa_pass("Ctrl+N and New chat preserve the prior draft and reuse the main panel");
}
fn main(argc,argv){qa_gui(argc,argv,1280,800);td_seed();td_reply();td_restore();return 0;}
