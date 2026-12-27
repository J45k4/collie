// Check layout geometry, antialiasing and interactions from the real renderer.
import "lib/qa-desktop.flex";
import "lib/qa-net.flex";
fn dl_render(name,w,h,frames){
    qa_width=w;qa_height=h;let id=h_cat("desktop-layout-",name);qa_replay(id,frames);
    j_save(qa_bin(h_cat(id,"-state.json")),qa_state);j_save(qa_bin(h_cat(id,"-layout.json")),qa_rows);
}
fn dl_run(name){dl_render(name,1280,860,75);}
fn dl_wide(name){dl_render(name,1600,1000,75);}
fn dl_seed(){
    let titles=h_args("Desktop workspace","Plan a weekend trip","Review the compiler","Organize research","Write a project outline",0);
    let cards=qa_one(qa_card("user","Help me organize this project into a few clear steps."));
    j_push(cards,qa_card("assistant","## A practical starting point\n\n1. Gather the files and decide what you want to achieve.\n2. Work through one small task at a time.\n3. Review the result and choose the next step.\n\nYou can attach documents, return to earlier conversations, or ask a worker to investigate a separate question."));
    let i=0;while i<5{
        let rows=qa_one(qa_history("user",h_at(titles,i)));j_push(rows,qa_history("assistant","A focused place for your notes and next steps."));
        qa_chat_session(h_cat("conversation-",h_int(i)),rows,cards);i=i+1;
    }
    qa_select("conversation-0");
}
fn dl_chat(){
    let m="desktop-main";let c="composer";let t="chat-transcript";
    h_assert(!qa_y(m) && qa_h(m)==qa_height && qa_right(m)==qa_width,"Main lane should fill the window");
    let offset=qa_x(t)*2+qa_w(t)-qa_x(m)*2-qa_w(m);
    h_assert(qa_w(t)>=240 && qa_w(t)<=820 && offset>=-2 && offset<=2,"Transcript is off center");
    h_assert(qa_x(c)==qa_x(t) && qa_w(c)==qa_w(t) && qa_bottom(c)<=qa_height && qa_y(c)>qa_height-230,"Composer alignment");
    h_assert(qa_w("composer-draft")>150 && qa_bottom("composer-draft")<=qa_height,"Draft cut off");
}
fn dl_page(name){h_assert(qa_is(qa_state,"page",name),h_cat("Expected page ",name));}
fn dl_chat_checks(){
    dl_wide("chat");dl_chat();let sidebar="workspace-sidebar";
    h_assert(!qa_x(sidebar) && !qa_y(sidebar) && qa_h(sidebar)==1000 && qa_y("desktop-sidebar")==qa_h("workspace-sidebar-modes"),"Sidebar misaligned");
    qa_shows("desktop-session-conversation-4");h_assert(qa_y("card-0-user")<180,"First message too low");qa_pass("Full-height sidebar, centered transcript and aligned composer");
    let row="composer-input-row";let px=qa_center_x(row);let py=qa_y(row);
    qa_focused("composer-draft");h_assert(qa_rgb(px,py)==0xadd98f && qa_rgb(px,py+1)==0x131c22,"Focused composer stroke");
    h_assert(qa_rgb(qa_x(row),py)==qa_rgb(qa_x(row)-1,py) && qa_colors(qa_x(row),py,12,12,8)>=8 && qa_colors(qa_x("card-0-user"),qa_y("card-0-user"),12,12,6)>=6,"Aliased corner");
    let body="card-1-body";let sx=qa_x(body)-12;let sy=qa_y(body)+15;let ex=qa_x(body)+180;let ey=qa_y(body)+75;
    let copy=qa_box("card-1-copy");h_assert(!qa_painted("card-1-copy") && qa_painted("card-1-thread"),"Unexpected default reply controls");
    qa_move(160,ex,ey);dl_wide("message-hover");
    h_assert(qa_same(qa_box("card-1-copy"),copy) && qa_painted("card-1-copy"),"Hover shifted the copy control");
    qa_pass("Smooth composer and bubble corners, hover reveals Copy without shifting text");
    qa_mouse(100,1025,1,sx,sy);qa_motion(160,ex,ey,ex-sx,ey-sy);qa_mouse(200,1026,1,ex,ey);qa_key(240,6,64);
    dl_wide("gutter-selection");qa_focused(body);dl_page("chat");qa_draft("");
    h_assert(!j_n(qa_box(body),"anchor") && j_n(qa_box(body),"caret")>0,"Selection did not start at gutter");
    qa_pass("Drag from transcript padding selects text");
}
fn dl_settings(){
    qa_click(100,"desktop-settings","menu");qa_click_id(140,"settings-nav-access","settings_section",1);dl_run("access");dl_page("settings");
    h_assert(qa_is(qa_state,"settings_section","access") && j_count(j_need(qa_state,"permission_entries"))==12 && qa_find(j_need(qa_state,"permission_entries"),"key","desktop_apps"),"Unexpected desktop permission count");
    qa_hides("allow-nfc allow-bluetooth allow-uwb");let choice="allow-files_read";let row="permission-row-files_read";
    h_assert(qa_h(choice)<=40 && qa_x(choice)>qa_center_x(row) && qa_y(choice)>=qa_y(row) && qa_bottom(choice)<=qa_bottom(row),"Access choices misaligned");
    qa_pass("Desktop grants match implemented capabilities and fit their rows");
    let policy=j_need(qa_state,"policy");qa_press(120,"desktop-workers");dl_run("access-workers");dl_page("workers");
    h_assert(qa_same(j_need(qa_state,"policy"),policy),"Workers changed policy");qa_pass("Workers opens from restored access settings without changing grants");
    qa_click(100,"desktop-settings","menu");qa_click(160,"settings-nav-model","settings_section");dl_run("settings-model");dl_page("settings");
    qa_shows("settings-title script-auto");qa_hides("desktop-permissions script-time");
    h_assert(qa_right("settings-navigation")<=qa_x("settings-scroll"),"Settings panes overlap");
    let draft=j_s(qa_state,"draft");policy=j_need(qa_state,"policy");
    qa_click_id(110,"script-agent","script_mode",3);qa_edit(260,"script-time","script_time","750ms");qa_click(420,"script-apply","script_apply");dl_run("script");
    qa_shows("script-time");qa_draft(draft);
    h_assert(qa_is(qa_state,"script_mode","agent") && j_n(qa_state,"script_ms")==750 && qa_same(j_need(qa_state,"policy"),policy),"Timing override or grant changed");
    qa_click_id(150,"script-pause","script_mode",1);dl_render("script-narrow",620,700,75);
    h_assert(qa_is(qa_state,"script_mode","pause") && j_n(qa_state,"script_ms")==750 && qa_right("script-apply")<=620,"Narrow timing override");
    qa_click(150,"script-auto","script_mode");dl_run("script-reset");qa_hides("script-time");h_assert(!cj_int(qa_state,"script_ms"),"Override did not reset");
    qa_pass("Timing override persists, supports milliseconds and resets");
    qa_click_id(100,"settings-nav-account","settings_section",2);dl_run("settings-account");qa_shows("settings-account-login");
    h_assert(qa_is(qa_state,"settings_section","account"),"Account tab missing");qa_click_id(100,"settings-nav-access","settings_section",1);
    dl_render("settings-narrow",800,700,75);qa_draft(draft);
    h_assert(qa_w("settings-navigation")>600 && qa_y("settings-scroll")>qa_y("settings-navigation") && qa_same(j_need(qa_state,"policy"),policy),"Narrow settings navigation");
    qa_click(100,"settings-nav-model","settings_section");dl_run("settings-return");dl_page("settings");qa_shows("settings-model-current");qa_hides("settings-model-change");
    qa_draft(draft);h_assert(qa_is(qa_state,"model","gpt-6.3-astra"),"Unexpected model");qa_pass("Fixed model and draft across narrow tabs");
    qa_click(100,"desktop-session-conversation-1","desktop_open_session");qa_click(300,"desktop-session-conversation-0","desktop_open_session");
    dl_run("settings-open-chat");dl_page("chat");qa_draft(draft);qa_hides("desktop-model");
    h_assert(qa_is(qa_state,"session_id","conversation-0"),"Wrong restored conversation");qa_pass("Selecting chats leaves settings");
    qa_key(160,54,64);dl_run("settings-shortcut");dl_page("settings");qa_shows("settings-title");
    qa_hides("model-panel model-input settings-model-change model-network-wifi");qa_draft(draft);
    h_assert(qa_is(qa_state,"model","gpt-6.3-astra"),"Unexpected model");qa_pass("Ctrl+, opens settings without a model picker");
}
fn dl_keyboard(){
    qa_request(60,"back");qa_edit(100,"composer-draft","draft","abc");qa_key(140,80,0);qa_type(180,"X");qa_type(220,"Y");dl_run("editing");
    qa_draft("abXYc");qa_pass("Native text editing preserves the middle caret");
    qa_request(100,"back");dl_render("narrow",800,700,75);dl_chat();qa_hides("desktop-sidebar");qa_shows("workspace-toggle-sidebar");qa_pass("Compact navigation in narrow windows");
    let draft="A draft that survives resizing — 中文";qa_edit(120,"composer-draft","draft",draft);qa_resize(160,780,700);qa_key(240,14,64);
    qa_request(300,"back");qa_resize(360,1280,860);dl_wide("resized");dl_chat();qa_draft(draft);qa_shows("desktop-sidebar");
    h_assert(qa_width==1280,"Resize failed");qa_pass("Unicode drafts survive resizing across the sidebar breakpoint");
    qa_key(160,5,64);dl_run("collapsed");qa_hides("desktop-sidebar");dl_chat();h_assert(cj_int(qa_state,"sidebar_collapsed"),"Did not collapse");
    dl_run("restored");qa_hides("desktop-sidebar");h_assert(cj_int(qa_state,"sidebar_collapsed"),"Lost collapsed preference");
    qa_key(120,5,64);qa_key(200,14,64);dl_run("search");qa_focused("desktop-search");
    h_assert(!cj_int(qa_state,"sidebar_collapsed") && qa_rgb(qa_center_x("composer-input-row"),qa_y("composer-input-row"))==0x40515c,"Unfocused composer stroke");
    qa_pass("Ctrl+B preference persists and Ctrl+K focuses search");
    qa_key(140,17,64);dl_run("welcome");qa_active();dl_page("chat");qa_shows("desktop-welcome");dl_chat();
    h_assert(!j_count(j_need(qa_state,"cards")) && !qa_is(qa_state,"session_id","conversation-0"),"Ctrl+N did not open a new chat");
    qa_pass("Ctrl+N opens a centered welcome screen in multi-chat mode");
}
fn dl_timing(){
    qa_data=qa_dir("timing");qa_select("conversation-0");
    qa_session("conversation-0",j_set(qa_nav("Wait for the local socket"),"permissions",qa_flag(j_object(),"network",1)));
    let fd=qn_listener();
    let code=h_cat3("// collie: 300ms stop\nfn main(){let cx=net_tcp_connect(\"default\",\"127.0.0.1\",",h_int(qn_port(fd)),",1000);if !cx{return 1;}db_io(0,1,\"Started\",7);device_read(db_word(cx),1,1600);db_io(0,1,\" complete\",9);return 0;}");
    j_save(qa_fixture,j_push(qa_one(qa_done(qa_tool(code,"timer"))),qa_done(qa_message("Finished"))));
    qa_click(100,"composer-send","send");qa_click(680,"script-adjust-running","script_adjust");qa_click_id(860,"script-pause","script_mode",1);
    qa_edit(1030,"script-time","script_time","300ms");qa_click(1200,"script-apply","script_apply");qa_request(2200,"back");
    dl_render("script-paused",1000,740,-3100);
    h_assert(qa_is(qa_state,"script_mode","pause") && j_n(qa_state,"script_ms")==300 && cj_int(qa_state,"script_paused") && qa_is(qa_state,"script_output","Started") && qa_has(qa_state,"script_reason","300 ms"),"Live pause override did not take effect");
    qa_shows("script-resume script-discard script-adjust");qa_click(180,"script-resume","resume_main");dl_render("script-resumed",1000,740,75);
    h_close(fd);qa_hides("script-controls");
    h_assert(!cj_int(qa_state,"continuation") && !cj_int(qa_state,"script_paused") && j_n(qa_state,"script_ms")==300 && qa_is(qa_state,"script_mode","pause"),"Script still paused or lost policy");
    let cards=j_need(qa_state,"cards");let i=0;let results=0;
    while i<j_count(cards){
        let card=j_at(cards,i);if qa_is(card,"kind","result"){results=results+1;h_assert(qa_is(j_need(card,"observation"),"stdout","Started complete"),"Lost paused output");}
        i=i+1;
    }
    h_assert(results==1,"Script ran more or less than once");qa_pass("In-flight override pauses at the next checkpoint and resumes exactly once after reopening");
}
fn main(argc,argv){
    qa_gui(argc,argv,1280,860);qa_multi=1;if !qa_capture{qa_capture=qa_out;}dl_seed();
    dl_chat_checks();dl_settings();dl_keyboard();dl_timing();qa_report("desktop-layout");return 0;
}
