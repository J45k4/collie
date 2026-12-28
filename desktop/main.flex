// Native desktop presentation. The platform service owns TLS, lifecycle and
// dialogs; every screen and event policy comes from Collie's shared UI.
import "../flexscript/libs/ui/desktop.flex";
import "../lib/version.flex";
import "../ui/app.flex";
import "launch.flex";
import "updates.flex";
import "timer.flex";
import "surfaces.flex";
import "streams/viewer.flex";
import "container/viewer.flex";
import "container/input.flex";
import "wait.flex";
import "probe.flex";
import "workspace-native.flex";
import "app-window.flex";
import "chats-native.flex";
import "admin-input.flex";
import "../web/main.flex";
extend "../flexscript/libs/ui/syntax.flex";
global cd_trace_ui=0;
global cd_timer_at=0;
fn cd_wall_time(){let ts=h_take(16);syscall(228,0,ts,0,0,0,0);return load64(ts)*1000+load64(ts+8)/1000000;}
global cd_chat_tabs=0;
global cd_state=0;global cd_in=0;global cd_used=0;global cd_queue=0;global cd_queued=0;global cd_sent=0;global cd_child=0;global cd_running=1;global cd_ready=0;global cd_service_lost=0;global cd_script_start=-1;global cd_workspace_ready=0;
global cd_sidebar_drag=0;global cd_sidebar_grab=0;global cd_sidebar_hover=0;global cd_sidebar_cursor=0;global cd_sidebar_value=252;global cd_sidebar_pending=0;global cd_sidebar_x=0;
global cd_render_failed=0;global cd_error_eof=0;global cd_error_buffer=0;global cd_pidfd=-1;
fn cd_errors(){if cd_error_eof{return 0;}let budget=65536;while budget>0{let count=budget;if count>8192{count=8192;}let n=syscall(0,load64(cd_child+48),cd_error_buffer,count,0,0,0);if n>0{h_write(2,cd_error_buffer,n);budget=budget-n;}else if n==-4{}else{if !n{cd_error_eof=1;}else{h_assert(n==-11,"Desktop service error stream failed");}return 0;}}return 0;}
fn cd_sidebar_feedback(active){
    let node=ud_find("desktop-sidebar-divider");if !node{active=0;}if active==cd_sidebar_hover{return 0;}cd_sidebar_hover=active;
    let cursor=GUI_CURSOR_DEFAULT;if active{cursor=GUI_CURSOR_SIZE_HORIZONTAL;}gui_cursor(ud_window,cursor);
    if node{let color="#192329";if active{color="#78966d";}let op=j_object();j_set(op,"op",j_string("attribute"));j_set(op,"key",j_string("desktop-sidebar-divider"));j_set(op,"name",j_string("background"));j_set(op,"value",j_string(color));let packet=j_object();let ops=j_array();j_push(ops,op);j_set(packet,"version",j_int(1));j_set(packet,"ops",ops);ui_desktop_apply(packet);}return 0;
}
fn cd_sidebar_stop(){if cd_sidebar_drag{gui_pointer_capture(ud_window,0);}cd_sidebar_drag=0;cd_sidebar_pending=0;return 0;}
fn cd_sidebar_resize(x,done){
    let limit=gui_width(ud_window)-526;if limit>520{limit=520;}if limit<220{limit=220;}let width=x-cd_sidebar_grab;if width<220{width=220;}if width>limit{width=limit;}
    if !done && cd_sidebar_value==width{return 0;}
    let event=j_object();j_set(event,"key",j_string("desktop-sidebar-divider"));j_set(event,"action",j_string("sidebar_resize"));j_set(event,"value",j_int(width));let type="change";if done{type="submit";}j_set(event,"type",j_string(type));let request=j_object();j_set(request,"action",j_string("event"));j_set(request,"event",event);return cd_update(request);
}
// Coalesce motion within one event batch; reflow once per frame, never once
// per queued pixel. Release always applies the final pointer position.
fn cd_sidebar_flush(){if cd_sidebar_pending && cd_sidebar_drag{cd_sidebar_pending=0;cd_sidebar_resize(cd_sidebar_x,0);}return 0;}
fn cd_sidebar_event(event){
    let kind=gui_event_kind(event);let node=ud_find("desktop-sidebar-divider");let blocked=ud_focus_scope || !node;
    if !blocked && ud_focus==node && kind==GUI_KEY_DOWN && (gui_event_code(event)==80 || gui_event_code(event)==79){let delta=16;if gui_event_code(event)==80{delta=-16;}cd_sidebar_resize(cd_sidebar_value+cd_sidebar_grab+delta,1);return 1;}
    if cd_sidebar_drag && (blocked || kind==GUI_RESIZE || (kind==GUI_FOCUS && !gui_event_code(event)) || (kind==GUI_KEY_DOWN && gui_event_code(event)==GUI_KEY_ESCAPE)){
        cd_sidebar_flush();cd_sidebar_stop();cd_sidebar_feedback(0);let command=j_object();j_set(command,"kind",j_string("sidebar_width"));j_set(command,"width",j_int(cd_sidebar_value));cd_send(command);if kind==GUI_KEY_DOWN{return 1;}return 0;
    }
    if kind==GUI_MOUSE_MOVE || kind==GUI_MOUSE_DOWN || kind==GUI_MOUSE_UP{
        let x=gui_event_x(event);let y=gui_event_y(event);let hit=0;if !blocked{hit=x>=load64(node+64) && x<load64(node+64)+load64(node+80) && y>=load64(node+72) && y<load64(node+72)+load64(node+88);}
        if cd_sidebar_drag{
            if kind==GUI_MOUSE_MOVE{cd_sidebar_x=x;cd_sidebar_pending=1;cd_sidebar_feedback(1);return 1;}
            if kind==GUI_MOUSE_UP && gui_event_button(event)==1{cd_sidebar_stop();cd_sidebar_resize(x,1);cd_sidebar_feedback(hit);return 1;}
        }
        cd_sidebar_feedback(hit);
        if kind==GUI_MOUSE_DOWN && gui_event_button(event)==1 && hit && !ud_pressed && !ud_scroll_drag{
            ud_set_focus(node);cd_sidebar_grab=x-load64(node+64);cd_sidebar_drag=1;gui_pointer_capture(ud_window,1);return 1;
        }
    }
    if kind==GUI_FOCUS && !gui_event_code(event){cd_sidebar_feedback(0);}return 0;
}
fn cd_send(command){let text=h_cat(j_dump(command),"\n");let n=h_len(text);h_assert(cd_queued-cd_sent+n<8388608,"Desktop command queue exceeded limit");if cd_sent{h_copy(cd_queue,cd_queue+cd_sent,cd_queued-cd_sent);cd_queued=cd_queued-cd_sent;cd_sent=0;}h_copy(cd_queue+cd_queued,text,n);cd_queued=cd_queued+n;return 0;}
fn cd_effect(command){if h_starts(cj_text(command,"kind"),"box_"){return cd_box_effect(command);}
    if h_starts(cj_text(command,"kind"),"media_"){return cd_media_effect(command);}
    if h_equal(cj_text(command,"kind"),"workspace_restore_buffer"){let node=ud_find(cu_k("workspace-editor-",cj_int(command,"id")));if node{let text=cj_text(command,"text");store64(node+152,0);store64(node+144,h_len(ud_content(node)));ui_desktop_replace(load64(node),text);ud_dirty=1;}return 0;}if h_equal(cj_text(command,"kind"),"workspace_select"){let node=ud_find(cj_text(command,"key"));if node{ud_set_focus(node);store64(node+152,cj_int(command,"start"));store64(node+144,cj_int(command,"end"));ud_dirty=1;}return 0;}if h_len(cj_text(command,"focus_key")){ui_desktop_focus(cj_text(command,"focus_key"));}let kind=cj_text(command,"kind");if h_equal(kind,"none") || h_equal(kind,"hide_keyboard"){return 0;}if h_equal(kind,"exit"){cd_running=0;return 0;}if h_equal(kind,"focus"){ui_desktop_focus(cj_text(command,"key"));return 0;}if h_equal(kind,"workspace_terminal_start") && !cj_int(command,"from_chat"){ui_desktop_focus(cu_k("terminal-screen-",cj_int(command,"id")));gui_text_input(1);}if h_equal(kind,"copy"){gui_clipboard_copy(cj_text(command,"text"));return 0;}return cd_send(command);}
fn cd_navigation(state){let nav=j_object();j_set(nav,"action",j_string("navigation"));j_set(nav,"state",state);let command=j_object();j_set(command,"kind",j_string("navigation"));j_set(command,"view_snapshot",j_bool(1));j_set(command,"data",cu_window_host(nav));return cd_send(command);}
fn cd_selection_feedback(request){
    if !h_equal(cj_text(request,"action"),"event") || ud_focus_scope{return 0;}
    let event=cj_get(request,"event");if !h_equal(cj_text(event,"action"),"desktop_open_session") || !h_equal(cj_text(event,"type"),"click") || cj_int(event,"action_id"){return 0;}
    let key=cj_text(event,"key");let target=ud_find(key);if !target || !ud_enabled(target) || !h_equal(ud_string(load64(target+16),"action"),"desktop_open_session"){return 0;}
    let ops=j_array();let slot=0;while slot<2048{let node=ud_nodes+slot*256;
        if load64(node) && h_equal(ud_string(load64(node+16),"action"),"desktop_open_session"){
            let color="#151c21";if node==target{color="#28382d";}if !h_equal(ud_s(node,"background"),color){let op=j_object();j_set(op,"op",j_string("attribute"));j_set(op,"key",j_string(load64(node)));j_set(op,"name",j_string("background"));j_set(op,"value",j_string(color));j_push(ops,op);}
        }slot=slot+1;
    }
    if j_count(ops){let packet=j_object();j_set(packet,"version",j_int(1));j_set(packet,"ops",ops);ui_desktop_apply(packet);
        // Paint cached geometry before the shared reducer parses any message
        // Markdown. The reducer then owns the durable selection/loading state.
        let root=ud_need("app-root");if load64(root+80)==gui_width(ud_window) && load64(root+88)==gui_height(ud_window){ui_desktop_repaint();}else{cd_aw_draw();}ui_desktop_present();
    }return 0;
}
fn cd_trace_clock(){if cd_trace_ui{return gui_monotonic_ns();}return 0;}
fn cd_trace_update(request,command,start,reduced,applied,serialized){
    if !cd_trace_ui{return 0;}let row=j_object();j_set(row,"trace",j_string("ui-update"));j_set(row,"action",j_string(cj_text(request,"action")));j_set(row,"event",j_string(cj_text(cj_get(request,"event"),"action")));j_set(row,"command",j_string(cj_text(command,"kind")));j_set(row,"reduce_ns",j_int(reduced-start));j_set(row,"apply_ns",j_int(applied-reduced));j_set(row,"serialize_ns",j_int(serialized-applied));j_set(row,"effects_ns",j_int(gui_monotonic_ns()-serialized));j_set(row,"queued_bytes",j_int(cd_queued-cd_sent));h_print(2,h_cat(j_dump(row),"\n"));return 0;
}
// Only the packaged window supplies the app catalog. An external service,
// legacy tab layout or replay cannot opt into launching real Linux programs.
fn cd_launch_args(args,argc,argv){
    if cd_chat_tabs || cd_has_option(argc,argv,"--service"){return 0;}
    let prior=cu_state;cu_state=j_object();cu_set("platform","linux");cu_int("box_available",cd_linux_available && cd_box_shared);
    if cd_phone_serial && cd_box_shared{cu_set("phone_serial",cd_phone_serial);}
    cu_int("streams_ready",cd_media_tool!=0);
    let apps=mini_catalog();let ids=j_object();let i=0;
    while i<j_count(apps){let row=j_at(apps,i);j_set(ids,cj_text(row,"id"),j_need(row,"title"));i=i+1;}
    if cu_n("box_available"){sh_s(ids,"browser","Firefox in the container");}
    cu_state=prior;h_add(args,"--chat-apps");h_add(args,j_dump(ids));
    if !cd_has_option(argc,argv,"--hidden") && !cd_has_option(argc,argv,"--events") && !cd_has_option(argc,argv,"--frames") &&
        !cd_has_option(argc,argv,"--fixture") && !h_len(h_getenv("COLLIE_HEADLESS")){
        h_add(args,"--linux-apps");h_add(args,"1");
    }
    return 0;
}
fn cd_launch_reply(request,result){
    let id=cj_text(request,"chat_session");let ok=cj_int(result,"launch_ok");
    if h_equal(cj_text(request,"app_id"),"browser") && (!cd_box_armed || cd_box_phone || !h_equal(cd_box_session,id)){ok=0;}
    let reply=cu_command("app_ready");sh_s(reply,"chat_session",id);
    sh_s(reply,"ticket",cj_text(request,"ticket"));sh_b(reply,"ok",ok);return cd_send(reply);
}
fn cd_update(request){if cd_chats_defer(request){return 0;}cd_chats_flush();let trace_start=cd_trace_clock();
    let data=cu_copy(cj_get(request,"data"));j_set(data,"platform",j_string("linux"));j_set(data,"multi_chat",j_bool(1));j_set(data,"chat_tabs",j_bool(cd_chat_tabs));j_set(data,"viewport_width",j_int(gui_width(ud_window)));j_set(data,"viewport_height",j_int(gui_height(ud_window)));j_set(request,"data",data);
    cd_media_facts(data);if cd_box_shared{
        if cd_linux_available{j_set(data,"box_available",j_bool(1));}
        if cd_phone_serial{j_set(data,"phone_serial",j_string(cd_phone_serial));}
    }
    if cd_sidebar_drag{j_set(data,"sidebar_width",j_int(cd_sidebar_value));}
    j_set(request,"now_ms",j_int(cd_wall_time()));
    cd_selection_feedback(request);let prior=j_parse(cd_state);let first=!cd_ready;let prior_page=cj_text(prior,"page");let prior_session=cd_visible_session(prior);let prior_prompt=cj_int(cj_get(prior,"permission_request"),"request_id");j_set(request,"state",prior);j_set(request,"reset",j_bool(!cd_ready));let result=cu_window_host(request);let trace_reduced=cd_trace_clock();
    h_assert(!cj_get(result,"error"),cj_text(result,"error"));ui_desktop_apply(result);
    let wake=cj_int(result,"wake_ms");cd_timer_at=0;if wake>0{cd_timer_at=gui_ticks()+wake;}
    let trace_applied=cd_trace_clock();let next=j_need(result,"state");cd_timer_dial(next);cd_media_visible(next);cd_box_visible(next);cd_workspace_sync(next);cd_aw_sync(prior,next);cd_sidebar_value=cj_int(next,"sidebar_width");if cd_sidebar_value<1{cd_sidebar_value=304;if cd_chat_tabs{cd_sidebar_value=252;}}let state=j_dump(next);h_assert(h_len(state)<67108864,"Desktop UI state limit");h_copy(cd_state,state,h_len(state)+1);let trace_serialized=cd_trace_clock();cd_ready=1;if cj_get(cj_get(request,"data"),"workspace"){cd_workspace_ready=1;}if cd_script_start<0 && cd_workspace_ready && cd_chats_ready(next){cd_script_start=gui_ticks();}cd_focus(next,first,prior_page,prior_prompt,prior_session);let command=j_need(result,"command");let kind=cj_text(command,"kind");let switching=h_equal(kind,"open_session") || h_equal(kind,"new_session") || h_equal(kind,"select_project") || h_equal(kind,"choose_project_folder");
    if switching{
        // Present the lightweight selection/loading frame before starting disk
        // or engine work. Save navigation against the conversation being left.
        cd_aw_draw();cd_workspace_paint();ui_desktop_present();if !h_len(cj_text(prior,"pending_session_id")){let nav=cu_copy(prior);if h_equal(cj_text(nav,"page"),"projects") || h_equal(cj_text(nav,"page"),"settings") || h_equal(cj_text(nav,"page"),"conversations"){j_set(nav,"page",j_string("chat"));}let mode=cj_get(next,"sidebar_mode");if mode{j_set(nav,"sidebar_mode",mode);}let closed=cj_get(next,"sidebar_closed");if closed{j_set(nav,"sidebar_closed",closed);}let width=cj_get(next,"sidebar_width");if width{j_set(nav,"sidebar_width",width);}cd_navigation(nav);}
    }
    let request_action=cj_text(request,"action");if cm_enabled() && cj_int(next,"chat_active")!=cj_int(prior,"chat_active") && !h_equal(kind,"chat_open") && !h_equal(kind,"chat_activate") && (h_equal(request_action,"event") || h_equal(request_action,"shortcut")){let panel=cws_panel(cj_int(next,"chat_active"));if panel && h_len(cj_text(panel,"session_id")){let activate=cm_command(cu_command("chat_activate"),panel);cd_send(activate);}}
    if h_starts(kind,"release_"){dr_event(request,command);}else{cd_effect(command);}
    if h_equal(request_action,"open_app"){cd_launch_reply(request,result);}
    let transient=cd_sidebar_drag || (h_equal(cj_text(cj_get(request,"event"),"action"),"sidebar_resize") && h_equal(cj_text(cj_get(request,"event"),"type"),"change"));
    if !switching && !transient && (cm_enabled() || !h_len(cj_text(next,"pending_session_id"))) && (h_equal(cj_text(request,"action"),"event") || h_equal(cj_text(request,"action"),"back") || h_equal(cj_text(request,"action"),"shortcut")){cd_navigation(next);}cd_trace_update(request,command,trace_start,trace_reduced,trace_applied,trace_serialized);return 0;
}
fn cd_visible_session(state){
    // The host can publish a new ID before its composer has been mounted.
    if cd_chat_tabs || cj_int(state,"workspace_mode") || h_len(cj_text(state,"pending_session_id")){return "";}
    return cj_text(state,"session_id");
}
fn cd_focus(state,first,prior_page,prior_prompt,prior_session){
    let id=cd_visible_session(state);
    if h_len(id) && !h_equal(prior_session,id){first=1;}
    let was_admin=cd_admin_id;cd_admin_focus(cj_get(state,"admin_request"));
    if cd_admin_id{return 0;}if was_admin{first=1;}
    let page=cj_text(state,"page");let prompt=cj_int(cj_get(state,"permission_request"),"request_id");let scope="";let focus="";
    if prompt{scope="permission-request-panel";focus="permission-request-deny";}
    else if h_equal(page,"projects"){scope="projects-panel";focus="projects-add";}
    else if h_equal(page,"settings"){focus="settings-back";}
    else if h_equal(page,"apps"){scope="apps-panel";focus="apps-query";}
    else if h_equal(page,"attachments"){scope="attachment-panel";focus="attachment-gallery";}
    else if h_equal(page,"notice"){scope="notice-panel";focus="notice-close";if login_required(cj_text(state,"notice")){focus="notice-login-signin";}}
    else if h_equal(page,"chat"){let key="composer-draft";if cj_int(state,"thread_id"){key="thread-draft";}focus=key;if cj_int(state,"chat_active"){focus=cm_key(cj_int(state,"chat_active"),key);}}
    else if h_equal(page,"conversations"){focus="conversations-query";}
    else if h_equal(page,"threads"){focus="threads-back";}
    else if h_equal(page,"permissions"){focus="permissions-back";}
    else if h_equal(page,"workers"){focus="workers-back";}
    else if h_equal(page,"preview"){focus="preview-close";}
    if !prompt && h_equal(page,"chat"){if cj_int(state,"workspace_close"){scope="workspace-close-dialog";focus="workspace-close-cancel";}else if cj_int(state,"workspace_menu"){scope="workspace-menu";focus="workspace-menu-close";}else if cj_int(state,"workspace_drawer") && cj_int(state,"viewport_width")<960{scope="workspace-sidebar";focus="workspace-drawer-close";}}
    let changed_scope=0;if h_len(scope){changed_scope=ud_focus_scope!=ud_find(scope);}ui_desktop_focus_scope(scope);if (changed_scope || first || !h_equal(page,prior_page) || prompt!=prior_prompt) && h_len(focus){ui_desktop_focus(focus);}return 0;
}
fn cd_receive(){
    let fd=load64(cd_child+40);let more=1;
    while more{h_assert(cd_used<8388608,"Desktop service message limit");let n=syscall(0,fd,cd_in+cd_used,8388608-cd_used,0,0,0);if n>0{cd_used=cd_used+n;}else{more=0;if n==0{cd_running=0;cd_service_lost=1;}else{h_assert(n==-11 || n==-4,"Desktop service read failed");}}}
    let at=0;let start=0;while at<cd_used{if load8(cd_in+at)==10{store8(cd_in+at,0);let request=j_parse(cd_in+start);let images=cj_get(request,"images");if images && j_kind(images)==4{let fields=j_value(images);let i=0;while i<h_count(fields){let pair=h_at(fields,i);ui_desktop_image(load64(pair),j_value(load64(pair+8)));i=i+1;}}cd_update(request);let data=cj_get(request,"data");if cj_int(data,"login_updated") || cj_get(data,"workspace_file") || cj_get(data,"workspace_saved") || (cj_int(request,"chat_opened") && cj_int(data,"total")){cd_navigation(j_parse(cd_state));}start=at+1;}at=at+1;}
    if start{h_copy(cd_in,cd_in+start,cd_used-start);cd_used=cd_used-start;}return 0;
}
fn cd_native_event(event){cd_surface_event(event);if cd_admin_event(event) || cd_aw_event(event) || cd_box_event(event){return 0;}cd_chats_before_event(event);cd_chat_pointer(event);if cd_workspace_event(event){return 0;}if cd_workspace_editor_event(event){return 0;}if cd_workspace_terminal_event(event){return 0;}if cd_sidebar_event(event){return 0;}cd_resize_cursor(event);let kind=gui_event_kind(event);if kind==GUI_QUIT || kind==GUI_CLOSE{cd_running=0;}else if kind==GUI_RESIZE{ud_dirty=1;let resize=j_object();j_set(resize,"action",j_string("update"));cd_update(resize);}else if kind==GUI_KEY_DOWN && gui_event_code(event)==GUI_KEY_ESCAPE && ud_ime_node{ui_desktop_event(event);}else if kind==GUI_KEY_DOWN && cd_shortcut(gui_event_code(event),gui_event_modifiers(event)){}else if kind==GUI_KEY_DOWN && gui_event_code(event)==GUI_KEY_ESCAPE{let request=j_object();j_set(request,"action",j_string("back"));cd_update(request);}else{let input=ui_desktop_event(event);if input{let request=j_object();j_set(request,"action",j_string("event"));j_set(request,"event",input);dr_native=1;cd_update(request);dr_native=0;}}return 0;}
fn cd_script(request){
    let action=cj_text(request,"action");
    if h_equal(action,"native_probe"){h_assert(gui__metrics_on && !cd_probe_path && h_len(cj_text(request,"path")),"Replay probe needs --dump-loop, a path and a distinct event-loop iteration");cd_probe_path=cj_text(request,"path");return 0;}
    if h_equal(action,"native_resize"){gui_resize(ud_window,cj_int(request,"width"),cj_int(request,"height"));ud_dirty=1;let update=j_object();j_set(update,"action",j_string("update"));return cd_update(update);}
    if h_equal(action,"native_text") || h_equal(action,"native_key") || h_equal(action,"native_mouse") || h_equal(action,"native_focus"){
        // Script replay uses the public normalized event ABI. Separate platform
        // acceptance tests exercise actual display-server input delivery.
        let event=gui_event();store64(event+8,ud_window);
        if h_equal(action,"native_text"){store64(event,GUI_TEXT);h_assert(gui_event_text_set(event,cj_text(request,"text")),gui_error);}
        else if h_equal(action,"native_focus"){store64(event,GUI_FOCUS);store64(event+16,cj_int(request,"focused"));}
        else if h_equal(action,"native_key"){store64(event,GUI_KEY_DOWN);store64(event+16,cj_int(request,"code"));store64(event+72,cj_int(request,"modifiers"));}
        else{
            let kind=cj_int(request,"kind");let a=cj_int(request,"a");let b=cj_int(request,"b");let c=cj_int(request,"c");
            if kind==1024{store64(event,GUI_MOUSE_MOVE);store64(event+24,a);store64(event+32,b);store64(event+40,c);store64(event+48,cj_int(request,"d"));}
            else if kind==1025 || kind==1026{let type=GUI_MOUSE_DOWN;if kind==1026{type=GUI_MOUSE_UP;}store64(event,type);store64(event+56,a);store64(event+24,b);store64(event+32,c);}
            else if kind==1027{store64(event,GUI_WHEEL);if c==1{a=-a;b=-b;}store64(event+40,a);store64(event+48,b);}
            else{h_die("Unknown legacy replay event kind");}
        }
        h_assert(gui_event_enqueue(event),gui_error);while gui_poll(event){cd_native_event(event);}syscall(11,event,128,0,0,0,0);return 0;
    }
    return cd_update(request);
}
fn cd_dump_layout(path){
    let rows=j_array();let i=0;while i<2048{let node=ud_nodes+i*256;if load64(node){let visible=1;let parent=node;while parent && parent!=ud_mount{if ud_hidden(parent){visible=0;}parent=load64(parent+24);}if visible{let row=j_object();j_set(row,"key",j_string(load64(node)));j_set(row,"focused",j_bool(node==ud_focus));if load64(node+8)==8 || ud_n(node,"selectable",0){j_set(row,"caret",j_int(load64(node+144)));j_set(row,"anchor",j_int(load64(node+152)));}if load64(node+8)==4 || load64(node+8)==5{j_set(row,"scroll_x",j_int(load64(node+128)));j_set(row,"scroll_y",j_int(load64(node+136)));j_set(row,"content_width",j_int(load64(node+112)));j_set(row,"content_height",j_int(load64(node+120)));}j_set(row,"x",j_int(load64(node+64)));j_set(row,"y",j_int(load64(node+72)));j_set(row,"width",j_int(load64(node+80)));j_set(row,"height",j_int(load64(node+88)));j_push(rows,row);}}i=i+1;}return h_save(path,j_dump(rows));
}
fn cd_shortcut(code,mods){
    if !(mods&0xc0){return 0;}if code==20{cd_running=0;return 1;}
    let key="";if code==17{key="new";}else if code==14{key="search";}else if code==5{key="sidebar";}else if code==18{key="attach";}else if code==54{key="settings";}else if code==15{key="composer";}else if code==13{key="terminal";}else if code==22{key="save";}else if code==9{key="find";}else if code==29{key="undo";if mods&3{key="redo";}}else if code==28{key="redo";}
    if !h_len(key){return 0;}let request=j_object();j_set(request,"action",j_string("shortcut"));j_set(request,"shortcut",j_string(key));cd_update(request);return 1;
}
fn cd_option(argc,argv,key,fallback){let i=1;while i<argc{if h_equal(load64(argv+i*8),key){h_assert(i+1<argc,"Option needs a value");return load64(argv+(i+1)*8);}i=i+1;}return fallback;}
// Collie uses the native canvas on Wayland; other GUI consumers keep their
// existing selection policy. Explicit backend/SDL-driver overrides win.
fn cd_backend(){
    let explicit=h_getenv("FLEX_GUI_BACKEND");if h_len(explicit){return gui_backend_select(explicit);}
    if h_len(h_getenv("SDL_VIDEODRIVER")) || h_len(h_getenv("SDL_VIDEO_DRIVER")){return gui_backend_select("sdl2");}
    if h_len(h_getenv("WAYLAND_DISPLAY")){return gui_backend_select("wayland");}
    return gui_backend_select("sdl2");
}
fn cd_video_report(){
    let keys=h_args("WAYLAND_DISPLAY","DISPLAY","XDG_RUNTIME_DIR","XDG_SESSION_TYPE","SDL_VIDEODRIVER","SDL_VIDEO_DRIVER");let i=0;
    while i<h_count(keys){let key=h_at(keys,i);h_print(2,h_cat3(key,"=",h_getenv(key)));h_print(2,"\n");i=i+1;}
    if gui_init(){let n=gui_video_driver_count();h_print(2,"GUI video backends:");i=0;while i<n{h_print(2," ");h_print(2,gui_video_driver_at(i));i=i+1;}h_print(2,h_cat3("\nGUI backend: ",gui_backend_name(),"\nSelected backend: "));h_print(2,gui_video_driver());h_print(2,"\n");}return 0;
}
fn cd_window_report(window,path){
    let report=j_object();j_set(report,"backend",j_string(gui_backend_name()));j_set(report,"width",j_int(gui_width(window)));j_set(report,"height",j_int(gui_height(window)));j_set(report,"pixel_width",j_int(gui_pixel_width(window)));j_set(report,"pixel_height",j_int(gui_pixel_height(window)));j_set(report,"scale",j_int(gui_scale(window)));let maps=h_read("/proc/self/maps");j_set(report,"sdl_loaded",j_bool(h_find(maps,"libSDL2")>=0));return h_save(path,j_dump(report));
}
fn main(argc,argv){
    // Dispatch before touching the window system. The server and pairing
    // commands also work from a login-independent systemd user service.
    let action="";if argc>1{action=load64(argv+8);}
    if h_equal(action,"--version"){return collie_show_version();}
    if h_equal(action,"serve") || h_equal(action,"pair") || h_equal(action,"revoke") ||
        h_equal(sh_leaf(load64(argv)),"collie-web"){return wr_main(argc,argv);}
    if h_equal(action,"--help"){wr_help();}
    h_environment(argc,argv);cd_chat_tabs=cd_has_option(argc,argv,"--multi-chat");cd_setenv("FLEXSCRIPT_APP_ID","org.flexscript.Collie");cd_trace_ui=h_len(h_getenv("COLLIE_TRACE_UI"))>0;cd_display_environment(argc,argv);h_assert(cd_backend(),gui_error);if cd_has_option(argc,argv,"--display-environment"){return cd_display_report();}let help=1;while help<argc{if h_equal(load64(argv+help*8),"--help"){h_print(1,"Usage: collie [--data DIRECTORY] [--auth auth.json] [--width W] [--height H]\nOptional temporary stream pairing: --stream-profile FILE\nOptional Android app sharing: --android-device SERIAL [--android-adb-port PORT]\nOptional phone approvals: --approvals /absolute/profile (create with collie-pair)\nResume the current conversation: --resume\nOptional legacy conversation tabs: --multi-chat\nShortcuts: Ctrl+N new chat, Ctrl+K chat history, Ctrl+B workspace, Ctrl+J Terminal app, Ctrl+S save, Ctrl+F find, Ctrl+O attach, Ctrl+, settings, Ctrl+Q quit\nVideo initialization only (no window): --video-diagnostics\nHeadless checks: --hidden --frames N --capture FILE.rgba --dump-state FILE.json\nEvent-loop diagnostics: --run-ms N --dump-loop FILE.json\n");return 0;}if h_equal(load64(argv+help*8),"--video-diagnostics"){let ok=gui_init();if !ok{h_print(2,h_cat("GUI initialization failed: ",gui_error));h_print(2,"\n");}cd_video_report();gui_quit();return !ok;}help=help+1;}
    // A shell may pass just "collie" as argv[0]. Always resolve adapters
    // beside the running executable, independent of the working directory.
    let here=h_dir(h_real("/proc/self/exe"));let root=h_real(h_join(here,"../.."));let service=cd_option(argc,argv,"--service",h_join(here,"service-native"));let app=h_join(here,"resources/collie/desktop");if !h_isdir(app){app=h_join(root,"desktop");}app=cd_option(argc,argv,"--app",app);
    let flags=GUI_RESIZABLE|GUI_HIGH_DPI;let i=1;while i<argc{if h_equal(load64(argv+i*8),"--hidden"){flags=flags|GUI_HIDDEN;}i=i+1;}
    let width=h_number(cd_option(argc,argv,"--width","1280"));let height=h_number(cd_option(argc,argv,"--height","860"));
    // Native FreeType selects the requested weight. SDL_ttf adds its
    // own bold stroke, so start it from the regular face.
    ud_sans="Inter,Adwaita Sans,sans-serif";
    let window=ui_desktop_open("Collie",width,height,flags);if !gui__native{ud_sans="Inter,Adwaita Sans,sans-serif:weight=regular";}if !window{h_print(2,h_cat("Collie could not open a window: ",gui_error));h_print(2,"\n");cd_video_report();h_print(2,"Run Collie from a graphical terminal, or set WAYLAND_DISPLAY/DISPLAY for the intended session.\n");gui_quit();return 1;}
    cd_media_init(argc,argv,here,root);
    rt_cache_open();
    let args=h_args(service,"--engine",h_join(here,"engine"),"--app",app,"--multi-chat");i=1;while i<argc{let arg=load64(argv+i*8);if h_equal(arg,"--data") || h_equal(arg,"--auth") || h_equal(arg,"--fixture") || h_equal(arg,"--approvals"){h_assert(i+1<argc,"Option needs a value");h_add(args,arg);i=i+1;h_add(args,load64(argv+i*8));}i=i+1;}
    cd_admin_connect(args,argc,argv);cd_box_connect(args,argc,argv,here);cd_launch_args(args,argc,argv);
    // Keep external service adapters and automation isolated by default.
    let isolated=cd_has_option(argc,argv,"--fixture") || cd_has_option(argc,argv,"--events") ||
        cd_has_option(argc,argv,"--hidden") || cd_has_option(argc,argv,"--frames") || h_len(h_getenv("COLLIE_HEADLESS"));
    if cd_has_option(argc,argv,"--service") || cd_has_option(argc,argv,"--app") || (isolated && !cd_has_option(argc,argv,"--shared")){
        cd_child=h_spawn(args,0,root);
    }else{
        cd_child=cl_desktop(here,args,argc,argv);cd_error_eof=1;
    }
    if h_inherit_fd2>=0{h_close(h_inherit_fd2);h_inherit_fd2=-1;}
    if h_inherit_fd>=0{h_close(h_inherit_fd);h_inherit_fd=-1;}
    if !isolated && !cd_has_option(argc,argv,"--app") && !cd_has_option(argc,argv,"--service"){dr_init(here);}
    cd_state=alloc(67108865);store8(cd_state,123);store8(cd_state+1,125);store8(cd_state+2,0);cd_in=alloc(8388609);cd_queue=alloc(8388609);
    cd_error_buffer=alloc(8192);if cl_socket<0{cd_pidfd=syscall(434,load64(cd_child),0,0,0,0,0);}let sources=alloc(4*24);let waits=0;let source_wakes=0;let zero_waits=0;let duration=h_number(cd_option(argc,argv,"--run-ms","0"));h_assert(duration>=0 && duration<=2147483647,"Invalid run duration");let loop_dump=cd_option(argc,argv,"--dump-loop","");if h_len(loop_dump){gui_metrics_reset(1);}let limit=h_number(cd_option(argc,argv,"--frames","0"));let capture=cd_option(argc,argv,"--capture","");let events_path=cd_option(argc,argv,"--events","");let events_text="[]";if h_len(events_path){events_text=h_read(events_path);}let events=h_slice(events_text,h_len(events_text));let event_index=0;let status=alloc(8);let event=gui_event();let frame=0;let start=gui_ticks();let base=h_mark();
    while cd_running && (!limit || frame<limit) && (!duration || gui_ticks()-start<duration){
        cd_receive();cd_errors();cd_media_tick();cd_box_tick();dr_tick();
        if cd_timer_at && gui_ticks()>=cd_timer_at{let tick=j_object();j_set(tick,"action",j_string("update"));cd_update(tick);}
        let scripted=j_parse(events);while cd_script_start>=0 && event_index<j_count(scripted) && cj_int(j_at(scripted,event_index),"at")<=gui_ticks()-cd_script_start{cd_script(j_need(j_at(scripted,event_index),"request"));event_index=event_index+1;}
        // Yield to rendering, service I/O and frame-arena cleanup under an event flood.
        let input_count=0;while input_count<64 && gui_poll(event){cd_native_event(event);input_count=input_count+1;}cd_chats_flush();cd_sidebar_flush();cd_workspace_flush();
        if cd_ready{if cd_chat_tabs{cd_chats_load();}cd_workspace_terminals();cd_workspace_gutters();cd_box_keyboard();}
        if cd_sent<cd_queued{let n=syscall(1,load64(cd_child+32),cd_queue+cd_sent,cd_queued-cd_sent,0,0,0);if n>0{cd_sent=cd_sent+n;}else if n==-32{cd_running=0;cd_service_lost=1;}else{h_assert(n==-11 || n==-4,"Desktop service closed");}}
        if cd_running && cd_ready && (!gui__native || limit || gui_frame_ready(window)) && ui_desktop_needs_draw(){if !cd_workspace_draw() || !ui_desktop_present(){cd_running=0;cd_render_failed=1;h_print(2,"Collie rendering failed: ");if gui_error{h_print(2,gui_error);}h_print(2,"\n");}}
        if cl_socket<0 && syscall(61,load64(cd_child),status,1,0,0,0)>0{store64(cd_child+8,load64(status));cd_running=0;}
        if cd_probe_path{cd_probe_report(window,cd_probe_path,frame,waits,source_wakes,zero_waits);cd_probe_path=0;}
        let wait=16;let count=0;if gui__native && !limit{wait=2147483647;if cd_ready && gui_frame_ready(window){wait=ui_desktop_wait_ms(wait);}let pending=event_index<j_count(scripted);let next_at=0;if pending{next_at=cj_int(j_at(scripted,event_index),"at");}wait=cd_wait_limit(gui_ticks(),wait,cd_script_start,next_at,pending,start,duration,cd_pidfd);if cd_timer_at{let until_tick=cd_timer_at-gui_ticks();if until_tick<0{until_tick=0;}if until_tick<wait{wait=until_tick;}}
        count=cd_wait_set(cd_child,cd_sent<cd_queued,!cd_error_eof,cd_pidfd,sources);}
        wait=dr_wait(cd_media_wait(wait));if cd_box_armed && (wait<0 || wait>20){wait=20;}
        m_reset(0);h_reset(base);if cd_running{if limit{gui_delay(16);}else if gui__native{waits=waits+1;if !wait{zero_waits=zero_waits+1;}gui_wait_sources(wait,sources,count);let ready=0;let source=0;while source<count{if load64(sources+source*24+16){ready=1;}source=source+1;}source_wakes=source_wakes+ready;}else{gui_wait(16);}}frame=frame+1;
    }
    if h_len(loop_dump){let facts=j_object();j_set(facts,"backend",j_string(gui_backend_name()));j_set(facts,"iterations",j_int(frame));j_set(facts,"waits",j_int(waits));j_set(facts,"source_wakes",j_int(source_wakes));j_set(facts,"zero_waits",j_int(zero_waits));j_set(facts,"elapsed_ms",j_int(gui_ticks()-start));j_set(facts,"pidfd",j_bool(cd_pidfd>=0));j_set(facts,"presents",j_int(gui_metrics_value(7)));j_set(facts,"uploads",j_int(gui_metrics_value(3)));j_set(facts,"uploaded_bytes",j_int(gui_metrics_value(4)));h_save(loop_dump,j_dump(facts));}
    if cd_ready && h_len(capture){cd_aw_draw();let pw=gui_pixel_width(window);let ph=gui_pixel_height(window);let bytes=pw*ph*4;let pixels=alloc(bytes);h_assert(gui_read_pixels(window,pixels,pw*4,bytes),gui_error);let fd=syscall(2,capture,0x241,384,0,0,0);h_assert(fd>=0,"Cannot save capture");h_write(fd,pixels,bytes);h_close(fd);}
    sh_process_close(dr_process);cd_media_stop();cd_sound_stop();cd_admin_wipe();if cd_admin_page{syscall(11,cd_admin_page,4096,0,0,0,0);}if cd_admin_fd>=0{h_close(cd_admin_fd);}
    // Closing stdin gives the service a chance to cancel, journal and release
    // native resources before a bounded forced shutdown.
    cd_workspace_stop();cd_sidebar_stop();cd_sidebar_feedback(0);let flush_until=gui_ticks()+1500;while cd_sent<cd_queued && gui_ticks()<flush_until{cd_receive();let count=syscall(1,load64(cd_child+32),cd_queue+cd_sent,cd_queued-cd_sent,0,0,0);if count>0{cd_sent=cd_sent+count;}else if count!=-11 && count!=-4{flush_until=0;}gui_delay(5);}
    if cl_socket>=0{
        if cd_service_lost && !cd_ready{h_print(2,"Could not join Collie. Check for an open window or incompatible login or fixture options.\n");}
        cl_disconnect();
    }else{
    h_close(load64(cd_child+32));store64(cd_child+32,-1);let until=gui_ticks()+4000;let ended=load64(cd_child+8)!=-999;
    let scratch=alloc(8192);
    while !ended && gui_ticks()<until{
        let channel=0;while channel<2{let n=syscall(0,load64(cd_child+40+channel*8),scratch,8192,0,0,0);while n>0{if channel{h_write(2,scratch,n);}n=syscall(0,load64(cd_child+40+channel*8),scratch,8192,0,0,0);}channel=channel+1;}
        if syscall(61,load64(cd_child),status,1,0,0,0)>0{store64(cd_child+8,load64(status));ended=1;}gui_delay(10);
    }
    let error_bytes=syscall(0,load64(cd_child+48),scratch,8192,0,0,0);if error_bytes>0{h_write(2,scratch,error_bytes);}
    syscall(11,scratch,8192,0,0,0,0);
    h_stop(cd_child);}
    let layout=cd_option(argc,argv,"--dump-layout","");if cd_ready && h_len(layout){cd_aw_draw();cd_dump_layout(layout);}
    let dump=cd_option(argc,argv,"--dump-state","");if cd_ready && h_len(dump){h_save(dump,cd_state);}let window_dump=cd_option(argc,argv,"--dump-window","");if h_len(window_dump){cd_window_report(window,window_dump);}if cd_pidfd>=0{h_close(cd_pidfd);cd_pidfd=-1;}syscall(11,sources,4*24,0,0,0,0);syscall(11,cd_error_buffer,8192,0,0,0,0);rt_cache_close();cd_surface_close();ui_desktop_close();gui_quit();if !cd_ready || cd_service_lost || cd_render_failed || load64(cd_child+8)!=0{return 1;}return 0;
}
