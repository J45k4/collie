// Entire Collie application UI: declarative screens, navigation and event policy.
import "workspace-events.flex";
import "apps.flex";
import "admin.flex";
import "live-voice.flex";
fn cu_notice(text){cu_set("notice_return",cu_s("page"));cu_set("notice",text);cu_set("page","notice");return 0;}
view notice_screen(){
    column("notice-overlay",height:-1,background:cu_overlay_bg()){
        column("notice-spacer",weight:1,action:"back");
        column("notice-panel",padding:24,gap:16,background:"#191f25",radius:24){
            if login_required(cu_s("notice")){
                use cu_login_recovery("notice-login");
                button("notice-close",text:"Not now",action:"back",min_height:40,align:"center",size:14,color:"#c4cecf");
            }else{
                text("notice-message",text:cu_s("notice"),size:16,color:"#edf2ed");
                use cu_action("notice-close","Got it","back",0);
            }
        }
        if cu_desktop(){use cu_spacer("notice-desktop-bottom");}
    }
}
view permission_request_screen(){
    let request=cj_get(cu_state,"permission_request");
    column("permission-request-overlay",height:-1,background:cu_overlay_bg(),padding:20,gap:16){
        use cu_spacer("permission-request-spacer");
        column("permission-request-panel",padding:24,gap:16,background:"#191f25",radius:24){
            text("permission-request-heading",text:"Allow access?",size:24,font:"medium",color:"#edf2ed");
            text("permission-request-title",text:cj_text(request,"title"),size:18,font:"medium",color:"#c5e3ae");
            text("permission-request-detail",text:cj_text(request,"detail"),size:15,color:"#edf2ed");
            text("permission-request-operation",text:m_cat("Requested by: ",cj_text(request,"operation")),size:13,color:"#8e9d9f");
            text("permission-request-scope",text:"Your choice applies to this conversation and its workers. Change it later in Permissions.",size:13,color:"#8e9d9f");
            row("permission-request-actions",gap:12){
                button("permission-request-deny",text:"Deny",description:"Deny requested access",action:"permission_decision",action_id:cj_int(request,"request_id"),weight:1,min_height:52,align:"center",background:"#242d34",color:"#edf2ed",radius:12);
                button("permission-request-allow",text:"Allow",description:"Allow requested access",action:"permission_decision",action_id:cj_int(request,"request_id"),weight:1,min_height:52,align:"center",background:"#c5e3ae",color:"#10151a",radius:12);
            }
            button("permission-request-stop",text:"Stop this task",action:"permission_stop",action_id:cj_int(request,"request_id"),min_height:48,color:"#f1aaa6",align:"center");
        }
        use cu_spacer("permission-request-bottom");
    }
}
view mobile_app_view(){
    stack("mobile-shell",height:-1,background:"#10151a"){
        use chat_screen();
        if (aw_float() || aw_full()) && !cu_call_review(){use mini_screen();}
        if h_equal(cu_s("page"),"conversations"){use conversations_screen();}
        if h_equal(cu_s("page"),"threads"){use thread_list_screen();}
        if h_equal(cu_s("page"),"apps"){use apps_screen();}
        if h_equal(cu_s("page"),"workers"){use workers_screen();}
        if h_equal(cu_s("page"),"permissions"){use permission_screen();}
        if h_equal(cu_s("page"),"accounts"){use mobile_accounts_screen();}
        if h_equal(cu_s("page"),"preview"){use preview_screen();}
        if h_equal(cu_s("page"),"menu"){use menu_screen();}
        if h_equal(cu_s("page"),"attachments"){use attachment_menu();}
        if h_equal(cu_s("page"),"connection"){use connection_screen();}
        if h_equal(cu_s("page"),"notice"){use notice_screen();}
        if cj_int(cj_get(cu_state,"permission_request"),"request_id") && !cu_call_review(){use permission_request_screen();}
    }
}
view app_view(){
    stack("app-root",height:-1,background:"#10151a"){
        if cu_desktop(){
            row("desktop-shell",height:-1){
                if cu_sidebar(){use workspace_sidebar();column("desktop-sidebar-divider",width:6,height:-1,background:"#192329",focus_background:"#78966d",action:"sidebar_resize",description:"Resize sidebar · Drag or use Left/Right when focused");}
                stack("desktop-main",weight:1,height:-1){
                    use desktop_workspace();
                    if aw_float() || aw_full(){use mini_screen();}
                    if h_equal(cu_s("page"),"conversations"){use conversations_screen();}
                    if h_equal(cu_s("page"),"threads"){use thread_list_screen();}
                    if h_equal(cu_s("page"),"apps"){use apps_screen();}
                    if h_equal(cu_s("page"),"workers"){use workers_screen();}
                    if h_equal(cu_s("page"),"permissions"){use permission_screen();}
                    if h_equal(cu_s("page"),"preview"){use preview_screen();}
                    if cu_settings_visible(){use desktop_settings_screen();}
                    if h_equal(cu_s("page"),"attachments") || h_equal(cu_s("page"),"notice") || h_equal(cu_s("page"),"projects"){
                        stack("desktop-dialog-dimmer",height:-1,background:"#88000000"){
                            stack("desktop-dialog-slot",width:cu_dialog_width(),height:-1,position:"center"){
                                if h_equal(cu_s("page"),"attachments"){use attachment_menu();}
                                if h_equal(cu_s("page"),"notice"){use notice_screen();}
                                if h_equal(cu_s("page"),"projects"){use desktop_projects_screen();}
                            }
                        }
                    }
                }
            }
            if !cu_sidebar() && cu_n("workspace_drawer"){
                stack("workspace-drawer-overlay",height:-1,background:"#88000000",action:"workspace_drawer_close"){
                    stack("workspace-drawer-slot",width:cu_sidebar_width(),height:-1){use workspace_sidebar();}
                }
            }
            if cj_int(cj_get(cu_state,"permission_request"),"request_id"){
                stack("desktop-permission-dimmer",height:-1,background:"#aa000000"){
                    stack("desktop-permission-slot",width:cu_dialog_width(),height:-1,position:"center"){use permission_request_screen();}
                }
            }
            if cj_int(cj_get(cu_state,"admin_request"),"id"){
                stack("admin-dimmer",height:-1,background:"#bb000000"){
                    stack("admin-slot",width:cu_dialog_width(),height:-1,position:"center"){use admin_screen();}
                }
            }
        }else{use mobile_app_view();}
    }
}

fn cu_prepare(){cws_prepare();cm_prepare();aw_fit();cu_policy=j_get(cp_permissions(cj_get(cu_state,"policy")),"policy");cu_entries=cj_get(cu_state,"permission_entries");cu_platform=cu_s("platform");let width=cu_main_width();if cu_settings_visible(){width=cu_settings_content_width();}cu_permission_compact=cu_desktop() && width>=700;cu_previews=ui_items();cu_copies=ui_items();return app_view();}
fn cu_restore_settings(){
    cu_set("model",collie_model());
    // Older builds saved the picker as an open page.
    if h_equal(cu_s("page"),"model"){cu_set("page","chat");}
    if cu_desktop(){if h_equal(cu_s("page"),"menu"){cu_set("page","settings");}if h_equal(cu_s("page"),"permissions"){cu_set("page","settings");cu_set("settings_section","access");}if h_equal(cu_s("page"),"accounts"){cu_set("page","settings");cu_set("settings_section","account");}}return 0;}
fn cu_command(kind){let command=j_object();j_set(command,"kind",j_string(kind));
    if h_equal(kind,"new_session") || h_equal(kind,"open_session") || h_equal(kind,"read_preview"){j_set(command,"keyboard",j_string("hide"));}return command;}
fn cu_back(){
    if cj_int(cj_get(cu_state,"permission_request"),"request_id"){return cu_permission_decision(0,0);}
    let page=cu_s("page");
    if h_equal(page,"workers") && cu_n("worker"){cu_int("worker",0);j_set(cu_state,"worker_messages",j_array());return cu_command("none");}
    if h_equal(page,"preview"){
        let parent=cj_get(cu_state,"preview_parent");
        if parent && j_kind(parent)==4{j_set(cu_state,"preview",parent);j_set(cu_state,"preview_parent",cj_null());return cu_command("none");}
        let back=cu_s("preview_back");if !h_len(back){back="chat";}cu_set("page",back);return cu_command("none");}
    if h_equal(page,"notice"){let back=cu_s("notice_return");if !h_len(back){back="chat";}cu_set("page",back);return cu_command("none");}
    if !h_equal(page,"chat"){cu_set("page","chat");return cu_command("hide_keyboard");}
    if aw_full() || aw_float(){return aw_action("window_dock","");}
    if mini_open(){return mini_close();}
    if cu_thread_open(){return cu_thread_switch(0);}
    if cu_desktop(){let command=cu_command("focus");j_set(command,"key",j_string("composer-draft"));return command;}
    return cu_command("exit");
}
fn cu_permission_decision(allow,stop){
    let pending=cj_get(cu_state,"permission_request");let id=cj_int(pending,"request_id");if !id{return c_error("No access request is pending.");}
    let command=cu_command("permission_decision");j_set(command,"request_id",j_int(id));j_set(command,"allowed",j_bool(allow));j_set(command,"stop",j_bool(stop));return command;
}
fn cu_event(event){
    let action=cj_text(event,"action");let key=cj_text(event,"key");let value=cj_get(event,"value");let id=cj_int(event,"action_id");let type=cj_text(event,"type");let command=cu_command("none");
    let pending_id=cj_int(cj_get(cu_state,"permission_request"),"request_id");
    if h_equal(action,"permission_decision") || h_equal(action,"permission_stop"){
        if !pending_id || id!=pending_id{return c_error("Stale permission request.");}
        return cu_permission_decision(h_equal(key,"permission-request-allow"),h_equal(action,"permission_stop"));
    }
    if pending_id{
        if h_equal(action,"back"){return cu_permission_decision(0,0);}
        if cu_call_review() && (h_equal(action,"voice_end") || h_equal(action,"voice_mute") || h_equal(action,"voice_unmute")){
            return cu_call_event(action,key,type,id);
        }
        return command;
    }
    if h_equal(action,"voice_draft") || h_equal(action,"voice_send"){return cu_call_text(event);}
    if h_starts(action,"voice_"){return cu_call_event(action,key,type,id);}
    if h_starts(action,"release_"){return cu_release_event(action,type,key);}
    if cu_desktop() && h_starts(action,"terminal_"){return term_event(action,id);}
    if cu_desktop() && h_starts(action,"workspace_"){return cws_event(event);}
    if cu_desktop() && cu_session_loading() && !h_equal(action,"desktop_open_session") && !h_equal(action,"query") && !h_equal(action,"sessions_next") && !h_equal(action,"sessions_previous") && !h_equal(action,"desktop_sidebar") && !h_equal(action,"desktop_search") && !h_equal(action,"sidebar_resize"){return command;}
    if cu_desktop() && h_equal(action,"sidebar_resize"){
        if h_equal(type,"click"){return command;}
        if !value || j_kind(value)!=1{return c_error("Invalid sidebar width.");}let width=j_value(value);if width<220{width=220;}if width>520{width=520;}cu_int("sidebar_width",width);if h_equal(type,"submit"){command=cu_command("sidebar_width");j_set(command,"width",j_int(width));}return command;
    }
    if cu_desktop() && h_equal(action,"sidebar_mode"){
        if id<0 || id>1{return c_error("Invalid sidebar mode.");}let mode="projects";if id{mode="timeline";}cu_set("sidebar_mode",mode);cu_int("session_offset",0);return command;
    }
    if cu_desktop() && h_equal(action,"sidebar_group"){
        if !h_starts(key,"sidebar-fold-"){return c_error("Invalid project group.");}let closed=cu_copy(cj_get(cu_state,"sidebar_closed"));j_set(closed,key+13,j_bool(!cj_int(closed,key+13)));j_set(cu_state,"sidebar_closed",closed);return command;
    }
    if (h_equal(cu_s("page"),"permissions") || (cu_desktop() && h_equal(cu_s("page"),"settings") && h_equal(cu_settings_section(),"access"))) && cj_get(cu_policy,action){
        // Navigation can share a grant name (Workers). Only an actual
        // Ask/Allow/Deny binding changes policy; other controls keep routing.
        let choice=cp_choice(action,key);if choice{
            if !h_equal(type,"click"){return c_error("Invalid permission choice.");}
            let change=cp_update(cu_policy,action,choice);if cj_get(change,"error"){return change;}let next=j_get(change,"policy");j_set(cu_state,"policy",next);command=cu_command("permission");j_set(command,"key",j_string(action));j_set(command,"allowed",choice);return command;
        }
    }
    if cu_desktop() && h_equal(action,"script_adjust"){
        cu_set("page","settings");cu_set("settings_section","model");return command;
    }
    if cu_desktop() && h_equal(action,"script_time"){
        if value && j_kind(value)==2{cu_set("script_draft",j_value(value));cu_int("script_editing",1);}
        if !h_equal(type,"submit"){return command;}action="script_apply";
    }
    if cu_desktop() && (h_equal(action,"script_mode") || h_equal(action,"script_apply")){
        let mode=cu_script_mode();
        if h_equal(action,"script_mode"){
            if id==0{mode="auto";}else if id==1{mode="pause";}else if id==2{mode="stop";}
            else if id==3{mode="agent";}else{return command;}
        }
        let ms=0;
        if !h_equal(mode,"auto"){
            let text=h_trim(cu_script_text());
            let policy=timing_parse(m_cat(m_cat("// collie: ",text)," pause"));
            if !policy || h_has(text,"\n"){cu_notice("Choose a time from 250ms to 300s, such as 5s or 750ms.");return command;}
            ms=cj_int(policy,"ms");
        }
        // The host may still be waiting on a device. Allow editing the
        // interval immediately while the ordered overrides are in flight.
        cu_set("script_mode",mode);cu_int("script_ms",ms);
        cu_int("script_editing",0);cu_set("script_draft","");
        command=cu_command("script_timing");j_set(command,"mode",j_string(mode));j_set(command,"ms",j_int(ms));return command;
    }
    if cu_desktop() && h_equal(action,"discard_script") && cu_n("script_paused") && !cu_n("busy"){return cu_command(action);}
    let linked=cu_link_event(action);if linked{return linked;}
    if cu_desktop() && h_equal(action,"settings_section"){
        if id<0 || id>2{return c_error("Invalid settings section.");}let section="model";if id==1{section="access";}if id==2{section="account";command=cu_command("refresh_account");}cu_set("settings_section",section);return command;
    }
    if h_equal(action,"select_account"){
        if cu_n("busy") || cu_n("account_busy") || cu_account_login_running(){return command;}if !h_starts(key,"settings-account-use-"){return c_error("Invalid account selection.");}
        let rows=cu_a("accounts");let i=0;while i<j_count(rows){let row=j_at(rows,i);if h_equal(cj_text(row,"id"),key+21) && cj_int(row,"available") && !cj_int(row,"active"){command=cu_command("select_account");j_set(command,"id",j_need(row,"id"));return command;}i=i+1;}return c_error("Saved account is no longer available.");
    }
    if !cu_desktop() && h_equal(action,"remove_account"){
        if cu_n("busy") || cu_n("account_busy") || cu_account_login_running(){return command;}if !h_starts(key,"settings-account-remove-"){return c_error("Invalid account removal.");}
        let rows=cu_a("accounts");let i=0;while i<j_count(rows){let row=j_at(rows,i);if h_equal(cj_text(row,"id"),key+24){command=cu_command("remove_account");j_set(command,"id",j_need(row,"id"));return command;}i=i+1;}return c_error("Saved account no longer exists.");
    }
    if h_equal(action,"cancel_account_login") || h_equal(action,"open_account_login"){return cu_command(action);}
    if h_equal(action,"copy_account_login"){
        let url=cj_text(cj_get(cu_state,"account_login"),"url");if !h_len(url){return command;}command=cu_command("copy");j_set(command,"text",j_string(url));return command;
    }
    if h_equal(action,"copy_account_code"){
        let code=cj_text(cj_get(cu_state,"account_login"),"code");if !h_len(code){return command;}command=cu_command("copy");j_set(command,"text",j_string(code));return command;
    }
    if cu_desktop() && h_equal(action,"desktop_sidebar"){
        if cu_n("viewport_width")<960{cu_int("workspace_drawer",!cu_n("workspace_drawer"));return command;}
        if cu_chat_only(){cu_int("workspace_mode",1);cu_int("sidebar_collapsed",0);return command;}
        cu_int("sidebar_collapsed",!cu_n("sidebar_collapsed"));return command;
    }
    if cu_desktop() && (h_equal(action,"desktop_chat") || h_equal(action,"desktop_search")){
        cu_set("page","chat");command=cu_command("focus");let focus=cu_input_key();
        if h_equal(action,"desktop_search"){
            if cu_single_chat() || !cu_sidebar(){cu_int("workspace_drawer",0);cu_set("page","conversations");command=cu_command("load_sessions");focus="conversations-query";}else{focus="desktop-search";}
        }
        j_set(command,"focus_key",j_string(focus));j_set(command,"key",j_string(focus));return command;
    }
    if cu_desktop() && h_equal(action,"desktop_open_session"){
        if cu_n("busy"){return command;}if !h_starts(key,"desktop-session-"){return c_error("Invalid desktop conversation binding.");}
        cu_set("page","chat");if h_equal(key+16,cu_selected_session()){return command;}cu_set("pending_session_id",key+16);cu_int("session_request",cu_n("session_request")+1);command=cu_command("open_session");j_set(command,"id",j_string(key+16));j_set(command,"request_id",j_int(cu_n("session_request")));return command;
    }
    if h_equal(action,"table_page"){let n=h_len(key);let suffix=5;if n>9 && h_equal(key+n-9,"-previous"){suffix=9;}if n<=suffix || id<0 || id%20{return c_error("Invalid table page.");}let offsets=cu_copy(cj_get(cu_state,"table_offsets"));j_set(offsets,h_slice(key,n-suffix),j_int(id));j_set(cu_state,"table_offsets",offsets);return command;}
    if h_equal(action,"fold"){cu_toggle(key);return command;}
    if h_equal(action,"back"){return cu_back();}
    if h_equal(action,"copy"){
        if id<1 || id>load64(cu_copies){return c_error("Invalid clipboard binding.");}
        command=cu_command("copy");j_set(command,"text",j_string(load64(cu_copies+id*8)));return command;
    }
    if h_equal(action,"preview"){
        if id<1 || id>load64(cu_previews){return c_error("Invalid preview binding.");}
        let file=load64(cu_previews+id*8);let image=h_len(cj_text(file,"image_id"));
        if !cu_desktop() && cu_live_browser(file){
            command=cu_command("open_browser_result");j_set(command,"browser_id",j_string(cj_text(file,"browser_id")));return command;
        }
        if !image && !cj_get(file,"text"){command=cu_command("read_preview");j_set(command,"file",file);return command;}
        if h_equal(cu_s("page"),"preview"){j_set(cu_state,"preview_parent",cj_get(cu_state,"preview"));}
        else{cu_set("preview_back",cu_s("page"));j_set(cu_state,"preview_parent",cj_null());}
        cu_set("page","preview");j_set(cu_state,"preview",file);return cu_command("hide_keyboard");
    }
    if h_equal(action,"threads"){cu_set("page","threads");cu_int("threads_page",0);return cu_command("hide_keyboard");}
    if h_equal(action,"threads_page"){cu_int("threads_page",id);return command;}
    if h_equal(action,"open_thread"){
        if cu_desktop() && cu_single_chat() && h_starts(key,"sidebar-thread-"){
            cu_int("workspace_drawer",0);cu_int("workspace_mode",0);cws_focus(cm_first());
        }
        if id && mini_open(){mini_close();}
        return cu_thread_switch(id);
    }
    if h_equal(action,"close_thread"){return cu_thread_switch(0);}
    if h_equal(action,"retry_reply"){
        if cu_n("busy") || cu_n("continuation") || cu_login_blocked() || !login_retryable(cu_state,id){return command;}
        let target=cj_int(j_at(cu_a("cards"),id-1),"thread_id");
        cu_int("reply_thread",target);
        command=cu_command("retry_reply");j_set(command,"card_id",j_int(id));j_set(command,"thread_id",j_int(target));return command;
    }
    if h_equal(action,"thread_older") || h_equal(action,"thread_newer"){return cu_lane_page(cu_thread(),h_equal(action,"thread_older"));}
    if h_equal(action,"draft"){
        if !value || j_kind(value)!=2{return c_error("Draft event requires text.");}cu_set("draft",j_value(value));
        if !h_equal(type,"submit"){return command;}action="send";
    }
    if h_equal(action,"stop_response") && cu_can_stop(){return cu_command("cancel");}
    if h_equal(action,"send"){
        if cu_can_steer(){
            let text=h_trim(cu_s("draft"));if !h_len(text){return command;}
            if h_len(text)>32768{cu_notice("Shorten this update to 32 KiB or less.");return command;}
            command=cu_command("steer");j_set(command,"text",j_string(text));
            j_set(command,"steer_id",j_string(cu_s("steer_id")));j_set(command,"thread_id",j_int(cu_thread()));
            if cu_thread_open(){cu_int("thread_offset",0);}else{cu_int("card_offset",0);}
            cu_set("draft","");return command;
        }
        if cu_n("busy"){if !cu_can_stop() || h_equal(type,"submit"){return command;}return cu_command("cancel");}
        let text=h_trim(cu_s("draft"));if !h_len(text) && !j_count(cu_a("attachments")){return command;}
        if cu_n("continuation"){cu_notice("Resume the saved program before sending another message.");return command;}
        if cu_single_chat() && !cu_thread_open() && !j_count(cu_a("attachments")){
            if cu_desktop(){
                let clock=clock_command(text);
                if clock{
                    if h_equal(cj_text(clock,"kind"),"ask_clock_time"){cu_notice("AM or PM? Add AM, PM, or use a 24-hour time like 07:00.");return command;}
                    cu_set("draft","");cu_int("card_offset",0);cu_int("clock_hidden",0);
                    if mini_open() && !aw_attached(){mini_close();}return clock;
                }
            }
            let minutes=mini_focus_request(text);
            if minutes && mini_stock("pomodoro"){
                cu_set("focus_request",text);cu_set("draft","");cu_int("card_offset",0);
                if mini_open() && !aw_attached(){mini_close();}
                command=mini_timer_action("mini_toggle",minutes);
                j_set(command,"keyboard",j_string("hide"));return command;
            }
        }
        cu_set("focus_request","");
        command=cu_command("submit");j_set(command,"text",j_string(text));
        cu_int("reply_thread",cu_thread());
        if cu_thread_open(){j_set(command,"thread_id",j_int(cu_thread()));cu_int("thread_offset",0);}else{cu_int("card_offset",0);}
        cu_set("draft","");return command;
    }
    if h_equal(action,"suggest_plan"){cu_set("draft","Help me break down a project into clear next steps.");command=cu_command("focus");j_set(command,"key",j_string("composer-draft"));return command;}
    if h_equal(action,"suggest_workspace"){cu_set("draft","Show me what’s in my workspace.");command=cu_command("focus");j_set(command,"key",j_string("composer-draft"));return command;}
    if h_equal(action,"workers"){if cu_desktop(){cu_int("workspace_drawer",0);}cu_set("page","workers");cu_int("worker",0);return cu_command("hide_keyboard");}
    if h_equal(action,"worker"){
        cu_int("worker",id);j_set(cu_state,"worker_messages",j_array());command=cu_command("load_worker");j_set(command,"id",j_int(id));return command;
    }
    if h_equal(action,"resume_worker") || h_equal(action,"cancel_worker"){
        command=cu_command("worker_action");let operation="resume";if h_equal(action,"cancel_worker"){operation="cancel";}j_set(command,"action",j_string(operation));j_set(command,"id",j_int(id));return command;
    }
    if h_equal(action,"query"){if !value || j_kind(value)!=2{return c_error("Search event requires text.");}cu_set("query",j_value(value));cu_int("session_offset",0);return command;}
    if h_equal(action,"clear_search"){cu_set("query","");cu_int("session_offset",0);return command;}
    if !cu_desktop() && h_starts(action,"clock_") && h_equal(type,"click"){return cu_alarm_command(action,id);}
    if cu_desktop() && h_starts(action,"desktop_clock_"){return desktop_clock_event(action,id,type,value);}
    if h_starts(action,"box_"){return cu_box_event(action,type,key);}
    if h_starts(action,"media_"){return cu_media_event(action,id,type,key);}
    if h_starts(action,"window_"){return aw_action(action,key);}
    if h_starts(action,"mini_"){return mini_event(action,id,type,value);}
    if h_equal(action,"apps"){
        cu_set("page","apps");cu_set("apps_query","");
        if cu_desktop(){return cu_command("none");}return cu_command("load_apps");
    }
    if h_equal(action,"apps_query"){if !value || j_kind(value)!=2{return c_error("App search requires text.");}cu_set("apps_query",j_value(value));return command;}
    if h_equal(action,"clear_apps_search"){cu_set("apps_query","");return command;}
    if h_equal(action,"launch_app"){
        if !h_starts(key,"app-open-"){return c_error("Invalid app launch binding.");}
        return mini_launch(key+9);
    }
    if h_equal(action,"edit_app"){
        if !h_starts(key,"app-edit-"){return c_error("Invalid app edit binding.");}
        return mini_compose(m_cat("Edit my mini-app '",m_cat(key+9,"': ")));
    }
    if h_equal(action,"delete_app"){
        if !h_starts(key,"app-delete-"){return c_error("Invalid app delete binding.");}
        command=cu_command("delete_app");j_set(command,"id",j_string(key+11));return command;
    }
    if h_equal(action,"new_app"){
        return mini_compose("Build a new Flexscript mini-app for my App Gallery: ");
    }
    if h_equal(action,"sessions_next"){cu_int("session_offset",cu_n("session_offset")+50);return command;}
    if h_equal(action,"sessions_previous"){let n=cu_n("session_offset")-50;if n<0{n=0;}cu_int("session_offset",n);return command;}
    if h_equal(action,"open_session"){
        if !h_starts(key,"session-"){return c_error("Invalid conversation binding.");}command=cu_command("open_session");j_set(command,"id",j_string(key+8));cu_set("page","chat");return command;
    }
    if h_equal(action,"older") || h_equal(action,"newer"){return cu_lane_page(0,h_equal(action,"older"));}
    if h_equal(action,"remove_attachment"){
        if cu_n("busy"){return command;}if id<1 || id>j_count(cu_a("attachments")){return c_error("Invalid attachment binding.");}command=cu_command("remove_attachment");j_set(command,"index",j_int(id-1));return command;
    }
    if h_equal(action,"model_network"){
        if cu_desktop() || !h_equal(cu_s("page"),"connection") || id<0 || id>3{return c_error("Invalid model network choice.");}
        let modes=h_args("default","wifi","cellular","ethernet",0,0);let mode=h_at(modes,id);cu_set("model_network",mode);command=cu_command("save_model_network");j_set(command,"network",j_string(mode));return command;
    }
    // Settings/session changes and file pickers are gated by the shared model.
    if cu_n("busy"){cu_notice("Stop the current reply to change conversations or settings.");return command;}
    if !cu_desktop() && h_equal(cu_s("page"),"accounts") && (h_equal(action,"opencode_key") || h_equal(action,"opencode_remove")){
        if cu_n("account_busy") || cu_account_login_running() || (h_equal(action,"opencode_remove") && !cu_n("opencode_enabled")){return command;}
        return cu_command(action);
    }
    if h_equal(action,"check_account") || h_equal(action,"refresh_login"){
        if cu_desktop() || cu_n("account_busy") || !cu_n("authenticated") || cu_account_login_running(){return command;}
        if h_equal(action,"refresh_login") && !cj_int(cj_get(cu_state,"account_login"),"can_refresh"){return command;}
        return cu_command(action);
    }
    if h_equal(action,"relogin"){
        if cu_n("account_busy"){return command;}
        cu_int("login_return",1);
        if cu_desktop(){cu_set("page","settings");cu_set("settings_section","account");}
        else{cu_set("page","accounts");}
        if cu_account_login_running() && id!=1{return command;}
        action="start_account_login";
    }
    if h_equal(action,"start_account_login"){
        if cu_n("account_busy"){return command;}if id<0 || id>1{return c_error("Invalid sign-in method.");}let method="browser";if id==1{method="device";}
        if cu_desktop(){cu_set("page","settings");cu_set("settings_section","account");}
        else{cu_set("page","accounts");}
        command=cu_command("start_account_login");j_set(command,"method",j_string(method));return command;
    }
    if cu_desktop() && h_equal(action,"projects"){cu_int("workspace_drawer",0);cu_set("page","projects");return cu_command("hide_keyboard");}
    if cu_desktop() && h_equal(action,"project_new_chat"){
        if !h_starts(key,"sidebar-new-"){return c_error("Invalid project chat binding.");}cu_sidebar_reveal(key+12);cu_set("page","chat");command=cu_command("new_session");j_set(command,"project_id",j_string(key+12));return command;
    }
    if cu_desktop() && h_equal(action,"choose_project_folder"){cu_set("query","");cu_int("session_offset",0);return cu_command("choose_project_folder");}
    if cu_desktop() && h_equal(action,"select_project"){
        let project="";if !h_equal(key,"project-personal"){if !h_starts(key,"project-"){return c_error("Invalid project binding.");}project=key+8;}
        cu_sidebar_reveal(project);cu_set("page","chat");command=cu_command("select_project");j_set(command,"id",j_string(project));return command;
    }
    if h_equal(action,"menu"){let page="menu";if cu_desktop(){cu_int("workspace_drawer",0);page="settings";}cu_set("page",page);if cu_desktop() && h_equal(cu_settings_section(),"account"){return cu_command("refresh_account");}return cu_command("hide_keyboard");}
    if h_equal(action,"attachments"){
        if j_count(cu_a("attachments"))>=4{cu_notice("Attach up to four files per message.");return command;}cu_set("page","attachments");return cu_command("hide_keyboard");
    }
    if h_equal(action,"conversations"){cu_set("page","conversations");cu_int("sessions_loading",1);cu_set("sessions_error","");return cu_command("load_sessions");}
    if h_equal(action,"idle_summary_toggle") && !cu_n("busy"){
        command=cu_command("idle_summary_setting");j_set(command,"disabled",j_bool(!cu_n("idle_summary_disabled")));return command;
    }
    if h_equal(action,"permissions"){let page="permissions";if cu_desktop(){page="settings";cu_set("settings_section","access");}cu_set("page",page);return cu_command("hide_keyboard");}
    if !cu_desktop() && h_equal(action,"accounts"){cu_set("page","accounts");command=cu_command("refresh_account");j_set(command,"keyboard",j_string("hide"));return command;}
    if !cu_desktop() && h_equal(action,"connection"){cu_set("page","connection");return cu_command("hide_keyboard");}
    if !cu_desktop() && (h_equal(action,"desktop_approvals") || h_equal(action,"share_app") || h_equal(action,"share_device")){cu_set("page","chat");return cu_command(action);}
    if h_equal(action,"new_session") || h_equal(action,"compact") || h_equal(action,"resume_main") || h_equal(action,"import_auth") || h_equal(action,"gallery") || h_equal(action,"camera") || h_equal(action,"files"){
        if cu_desktop() && h_equal(action,"new_session"){cu_sidebar_reveal(cu_s("project_id"));}
        let keep_accounts=(cu_desktop() && h_equal(cu_s("page"),"settings")) || (!cu_desktop() && h_equal(cu_s("page"),"accounts"));
        if !(keep_accounts && h_equal(action,"import_auth")){cu_set("page","chat");}return cu_command(action);
    }
    return c_error("Unknown UI action.");
}
// The composer mic dictates. The Voice launcher submits a single request.
// Live calls share the local shortcuts but never use the composer's contents.
fn cu_dictation(request){
    let launch=cj_int(request,"voice_launch");
    let call=h_equal(cj_text(request,"action"),"call_input");
    if call && (!cu_call_active() || cj_int(request,"call_id")!=cu_call_id() || !cu_call_phase("thinking") ||
            !h_equal(cu_s("page"),"chat") || cu_thread() || cu_n("busy") || cu_n("continuation") ||
            cj_int(cj_get(cu_state,"permission_request"),"request_id")){return cu_command("none");}
    if launch && (!h_equal(cu_s("page"),"chat") || cu_thread_open() || h_len(cu_s("draft")) ||
            j_count(cu_a("attachments")) || cu_n("busy") || cu_n("continuation") ||
            cj_int(cj_get(cu_state,"permission_request"),"request_id")){return cu_command("none");}
    let text=cj_text(request,"text");let minutes=mini_focus_request(cj_text(request,"normalized"));
    if minutes && mini_stock("pomodoro") && !cu_thread_open(){
        cu_set("focus_request",text);cu_int("card_offset",0);return mini_timer_action("mini_toggle",minutes);
    }
    if call{
        cu_set("focus_request","");cu_int("card_offset",0);cu_int("reply_thread",0);
        return cu_command("spoken_turn");
    }
    cu_set("draft",text);
    if !launch{return cu_command("none");}
    let send=j_object();j_set(send,"action",j_string("send"));j_set(send,"type",j_string("submit"));
    return cu_event(send);
}
fn cu_session_summary(saved){
    let history=cu_array(saved,"messages");if cj_int(saved,"active_thread"){history=cu_array(cj_get(cj_get(saved,"thread_contexts"),"0"),"messages");}let title="New conversation";let preview="No messages yet";let titled=0;let i=0;
    while i<j_count(history){let item=j_at(history,i);let role=cj_text(item,"role");let text=cj_text(item,"content");if (h_equal(role,"user") || h_equal(role,"assistant")) && h_len(h_trim(text)){if !titled && h_equal(role,"user"){title=text;titled=1;}preview=rt_plain(text);}i=i+1;}
    // History is shared with paired browsers. Never copy unsent text into a preview.
    if !titled && (cj_int(saved,"has_draft") || h_len(cj_text(cj_get(saved,"navigation"),"draft")) || j_count(cu_array(saved,"pending_attachments"))){
        title="Draft";preview="Unsent message";titled=1;
    }
    let result=j_object();if !titled{j_set(result,"empty",j_bool(1));}j_set(result,"title",j_string(cu_clip(title,256)));j_set(result,"preview",j_string(cu_clip(preview,180)));return result;
}
fn cu_link_hex(c){if c>=48 && c<=57{return c-48;}if c>=65 && c<=70{return c-55;}if c>=97 && c<=102{return c-87;}return -1;}
fn cu_link_target(href){
    if !rt_href(href){return c_error("Invalid message link.");}let out=j_object();
    if h_starts(href,"http://") || h_starts(href,"https://"){j_set(out,"kind",j_string("web"));j_set(out,"href",j_string(href));return out;}
    let b=h_buffer();let i=0;while load8(href+i) && load8(href+i)!=63 && load8(href+i)!=35{let c=load8(href+i);if c==37{let a=cu_link_hex(load8(href+i+1));if a<0 || !load8(href+i+1){return c_error("Invalid file link escape.");}let d=cu_link_hex(load8(href+i+2));if d<0{return c_error("Invalid file link escape.");}c=a*16+d;i=i+2;}if c<32 || c==127 || c==92 || c==58{return c_error("Invalid workspace file link.");}let byte=h_take(1);store8(byte,c);h_append(b,byte,1);i=i+1;}
    let path=h_data(b);if !h_len(path) || load8(path)==47{return c_error("Choose a file inside this workspace.");}let start=0;i=0;let length=h_len(path);while i<=length{if i==length || load8(path+i)==47{let part=h_slice(path+start,i-start);if h_equal(part,".."){return c_error("File link escapes this workspace.");}start=i+1;}i=i+1;}
    let kind="file";let lower=cu_lower(path);let n=h_len(lower);if (n>=4 && (h_equal(lower+n-4,".png") || h_equal(lower+n-4,".jpg"))) || (n>=5 && (h_equal(lower+n-5,".jpeg") || h_equal(lower+n-5,".webp"))){kind="image";}let file=j_object();j_set(file,"type",j_string(kind));j_set(file,"path",j_string(h_cat("/",path)));j_set(out,"kind",j_string("file"));j_set(out,"file",file);return out;
}
fn cu_open_link(node,event){
    let href=cj_text(event,"value");if !rt_href(href){return c_error("Invalid message link.");}
    let attr=load64(node+96);while attr{if h_equal(load64(attr),"runs"){let runs=j_parse(load64(attr+8));let i=0;while i<j_count(runs){if h_equal(cj_text(j_at(runs,i),"href"),href){let command=cu_command("open_link");j_set(command,"href",j_string(href));return command;}i=i+1;}}attr=load64(attr+16);}return c_error("Stale message link.");
}
// The native Linux window receives release facts from a separate process.
// Keep network metadata parsing out of its render path.
fn cu_ui_host(request){
    let action=cj_text(request,"action");
    if h_equal(action,"live_offer"){return lv_offer(request);}
    if h_equal(action,"live_answer"){
        let out=j_object();j_set(out,"allowed",j_bool(lv_sdp(cj_text(request,"sdp"),0)));return out;
    }
    if h_equal(action,"live_event"){return lv_event(request);}
    if h_equal(action,"live_report"){return lv_report(request);}
    if h_equal(action,"live_reply"){return lv_reply(cj_text(request,"id"),cj_text(request,"text"));}
    if h_equal(cj_text(request,"action"),"release_policy"){return ur_mobile(request);}
    if h_equal(cj_text(request,"action"),"spoken_reply"){
        let out=j_object();j_set(out,"text",j_string(rt_plain(cj_text(request,"text"))));return out;
    }
    return cu_window_host(request);
}
fn cu_window_host(request){
    let action=cj_text(request,"action");
    if h_equal(action,"permission_update"){
        return cp_update(cj_get(request,"saved"),cj_text(request,"key"),cj_get(request,"value"));
    }
    if h_equal(action,"stream_offer"){
        let out=j_object();j_set(out,"allowed",j_bool(stream_sdp(cj_text(request,"sdp"),cj_int(request,"audio"),1)));return out;
    }
    if h_equal(action,"stream_pairing"){return cu_media_profile(request);}
    if h_equal(action,"link_target"){return cu_link_target(cj_text(request,"href"));}if h_equal(action,"summary"){return cu_session_summary(cj_get(request,"saved"));}
    if h_equal(action,"navigation"){
        let state=cj_get(request,"state");let out=j_object();let keys=j_parse("[\"table_offsets\",\"page\",\"draft\",\"thread_id\",\"thread_drafts\",\"thread_offset\",\"query\",\"worker\",\"expanded\",\"settings_section\",\"preview\",\"preview_back\",\"card_offset\",\"session_offset\",\"notice_return\",\"notice\",\"sidebar_collapsed\",\"sidebar_width\",\"sidebar_mode\",\"sidebar_closed\",\"workspace\",\"workspace_side\"]");let i=0;
        while i<j_count(keys){let key=j_value(j_at(keys,i));let value=cj_get(state,key);if value{j_set(out,key,value);}i=i+1;}let prior=cu_state;cu_state=state;out=cm_navigation(out);cu_state=prior;return out;
    }
    let state=cj_get(request,"state");cu_state=cu_copy(state);if cj_int(cj_get(request,"data"),"multi_chat"){cu_int("multi_chat",1);}if !h_len(cu_s("page")){cu_set("page","chat");}cu_restore_settings();if cm_enabled(){cws_prepare();cm_prepare();request=cm_filter_request(request);action=cj_text(request,"action");}
    // A previous load can finish after another sidebar selection. Keep the
    // latest local selection visible and ignore the older session's packets.
    if cu_desktop() && !cm_enabled() && cj_get(request,"session_request") && cj_int(request,"session_request")!=cu_n("session_request"){
        let out=j_object();j_set(out,"version",j_int(1));j_set(out,"state",cu_state);j_set(out,"ops",j_array());j_set(out,"command",cu_command("none"));return out;
    }
    let old=0;let index=0;if !c_flag(request,"reset"){old=cu_prepare();index=ui_index;}
    let before=cu_state;cu_state=cu_copy(before);let command=cu_command("none");let chat_frame=cm_packet_begin(request);let data=cj_get(request,"data");
    // Ignore messages that completed after the user selected a different worker.
    if data && cj_get(data,"worker_owner") && cj_int(data,"worker_owner")!=cu_n("worker"){data=0;}
    if cu_desktop() && !cu_sidebar() && data && cj_get(data,"project_id") && !h_equal(cj_text(data,"project_id"),cu_s("project_id")){cu_set("query","");cu_int("session_offset",0);}
    cu_merge(cu_state,data);
    if h_equal(action,"clear") || h_equal(action,"restore"){
        j_set(cu_state,"voice_call",j_object());j_set(cu_state,"voice_preview",j_array());cu_set("voice_draft","");
    }else if cj_int(cj_get(before,"voice_call"),"id") && !cu_call_active() && h_len(cu_s("voice_draft")) &&
            !h_len(cu_s("draft")) && !j_count(cu_a("attachments")) && !cu_thread(){
        cu_set("draft",cu_s("voice_draft"));cu_set("voice_draft","");
    }
    if !cu_call_count(){cu_int("voice_collapsed",0);}
    if cj_int(cj_get(data,"voice_call"),"id") && !cj_int(cj_get(before,"voice_call"),"id"){cu_int("card_offset",0);}
    if !cu_n("busy") || h_equal(action,"clear"){cu_set("steer_id","");}
    if h_equal(action,"clear"){cu_set("browser_tab","");j_set(cu_state,"browser_tabs",j_object());aw_forget_shortcut();}
    // A login or link check can fail after Submit cleared the composer.
    // Restore only the original thread and never overwrite a newer draft.
    if h_equal(action,"update") && h_len(cj_text(request,"unsent")){
        let lane=cj_int(request,"unsent_thread");let text=cj_text(request,"unsent");
        if lane==cu_thread(){
            if !h_len(cu_s("draft")){cu_set("draft",text);}
        }else{
            let drafts=cu_copy(cj_get(cu_state,"thread_drafts"));
            if !h_len(cj_text(drafts,m_int(lane))){j_set(drafts,m_int(lane),j_string(text));j_set(cu_state,"thread_drafts",drafts);}
        }
    }
    if cj_int(request,"now_ms"){
        cu_int("now_ms",cj_int(request,"now_ms"));
        if !chat_frame{mini_sync();}
    }
    // Only the Android host sets this flag when loading a saved conversation.
    // An old rejection does not establish that the currently selected login failed.
    if !cu_desktop() && h_equal(action,"update") && cj_int(data,"check_saved_login") && !cu_link_active() && cu_n("authenticated") && !cu_n("opencode_active") && !cu_login_blocked() && !cu_n("busy") && !cu_n("account_busy") && !cu_account_login_running(){
        let cards=cu_a("cards");let count=j_count(cards);
        if count>cu_n("login_restored_through"){
            let last=j_at(cards,count-1);
            if h_equal(cj_text(last,"kind"),"error") && login_required(cj_text(last,"text")){
                command=cu_command("check_account");
                if cj_int(cj_get(cu_state,"account"),"can_refresh"){j_set(command,"recover",j_bool(1));}
            }
        }
    }
    if !cu_desktop() && h_equal(cu_s("page"),"notice") && login_required(cu_s("notice")) && h_equal(cj_text(cj_get(data,"account_login"),"status"),"verified"){cu_back();}
    if cu_n("login_return"){
        let login=cj_get(data,"account_login");
        let on_accounts=(cu_desktop() && h_equal(cu_s("page"),"settings") && h_equal(cu_settings_section(),"account")) || (!cu_desktop() && h_equal(cu_s("page"),"accounts"));
        if cj_int(data,"login_updated") && on_accounts && !cu_login_blocked(){
            cu_set("page","chat");cu_int("login_return",0);
        }
        if h_equal(cj_text(login,"status"),"cancelled") || (cu_desktop() && !h_equal(cu_s("page"),"settings")) || (!cu_desktop() && !h_equal(cu_s("page"),"accounts")){cu_int("login_return",0);}
    }
    cu_restore_settings();cws_update(data);
    if cu_desktop() && h_equal(cu_s("page"),"chat") && data && (cj_get(data,"workspace_file") || cj_get(data,"workspace_saved") || cj_get(data,"workspace")){j_set(command,"focus_key",j_string(cws_focus_key(cws_focused())));}
    if h_equal(action,"restore"){
        if cu_desktop() && cu_single_chat() && h_equal(cu_s("page"),"conversations"){cu_set("page","chat");}
        if h_equal(cu_s("page"),"conversations"){cu_int("sessions_loading",1);command=cu_command("load_sessions");}
        else if !cu_desktop() && h_equal(cu_s("page"),"accounts"){command=cu_command("refresh_account");}
        else if !cu_desktop() && h_equal(cu_s("page"),"apps"){command=cu_command("load_apps");}
        else if h_equal(cu_s("page"),"workers") && cu_n("worker"){command=cu_command("load_worker");j_set(command,"id",j_int(cu_n("worker")));}
    }
    if h_equal(action,"append") || cj_get(request,"append_cards"){
        let array=j_array();let prior=cu_a("cards");let i=0;while i<j_count(prior){j_push(array,j_at(prior,i));i=i+1;}let card=cj_get(request,"card");if card{j_push(array,card);}let added=cu_array(request,"append_cards");i=0;while i<j_count(added){j_push(array,j_at(added,i));i=i+1;}j_set(cu_state,"cards",array);
    }
    if h_equal(action,"clear"){cu_int("script_editing",0);cu_set("script_draft","");mini_close();cu_set("focus_request","");j_set(cu_state,"clock_alarm",j_object());cu_int("threads_page",0);cu_int("login_return",0);cu_int("login_restored_through",0);cu_int("thread_id",0);cu_int("reply_thread",0);cu_int("thread_offset",0);j_set(cu_state,"thread_drafts",j_object());j_set(cu_state,"permission_request",j_object());j_set(cu_state,"cards",j_array());j_set(cu_state,"expanded",j_object());j_set(cu_state,"table_offsets",j_object());j_set(cu_state,"worker_messages",j_array());j_set(cu_state,"worker_streams",j_object());j_set(cu_state,"live",j_object());cu_int("worker",0);cu_set("page","chat");cu_set("stream","");cu_set("draft","");cu_int("card_offset",0);}
    if data && cj_get(data,"busy") && !cu_n("busy"){cu_set("status","");cu_set("stream","");j_set(cu_state,"live",j_object());}
    if h_equal(action,"notice"){cu_set("pending_session_id","");cu_notice(cj_text(request,"text"));}
    if h_equal(action,"health_rationale"){cu_notice("Collie reads health sensor data only after this conversation has Sensors access and Android grants the required permission. Programs can return readings to the AI model and save them in this conversation. Revoke access in Collie Permissions or Android settings. No health sensors are accessed just by opening Collie.");}
    if h_equal(action,"event"){
        let event=cj_get(request,"event");let key=cj_text(event,"key");let node=ui_find(index,key);let type=cj_text(event,"type");
        if !node{return c_error("Stale or invalid UI event binding.");}let bound_action=load64(node+32);if !bound_action{bound_action="";}if !h_equal(bound_action,cj_text(event,"action")) || load64(node+88)!=cj_int(event,"action_id"){return c_error("Stale or invalid UI event binding.");}
        if h_equal(type,"link"){let p=cm_for_key(key);if !p && cm_enabled(){let ancestor=node;while ancestor && !p{if h_equal(load64(ancestor+8),"workspace-chat-body"){p=cws_panel(1);}ancestor=load64(ancestor+64);}}if p{cm_activate(cj_int(p,"id"));}command=cu_open_link(node,event);if cm_enabled(){command=cm_command(command,p);}}else{if !h_equal(type,"click") && !h_equal(type,"change") && !h_equal(type,"submit"){return c_error("Invalid UI event type.");}command=cm_event(event);}if j_get(command,"error"){return command;}
    }else if (h_equal(action,"dictation") || h_equal(action,"call_input")) && !cu_desktop(){
        command=cu_dictation(request);
    }else if h_equal(action,"chat_focus") && cm_enabled(){
        let p=cws_panel(cj_int(request,"panel"));if p && h_equal(cj_text(p,"kind"),"chat"){cm_activate(cj_int(p,"id"));command=cm_command(cu_command("chat_activate"),p);}
    }else if h_equal(action,"workspace_dock") && cu_desktop(){
        if !cu_n("workspace_close") && !cu_n("workspace_menu") && !cj_int(cj_get(cu_state,"permission_request"),"request_id"){cws_move(cj_int(request,"panel"),cj_int(request,"group"),cj_int(request,"edge"));cu_int("workspace_drag_group",0);}
    }else if h_equal(action,"workspace_ratio") && cu_desktop(){
        let split=cws_find(cws_root(),cj_int(request,"split"));let ratio=cj_int(request,"ratio");if split && cj_get(split,"first"){if ratio<150{ratio=150;}if ratio>850{ratio=850;}j_set(split,"ratio",j_int(ratio));}
    }else if h_equal(action,"shortcut") && cu_desktop(){
        let shortcut=cj_text(request,"shortcut");let name="";
        if h_equal(shortcut,"new"){name="new_session";}else if h_equal(shortcut,"search"){name="desktop_search";}else if h_equal(shortcut,"sidebar"){name="desktop_sidebar";}else if h_equal(shortcut,"attach"){name="files";}else if h_equal(shortcut,"settings"){name="menu";}else if h_equal(shortcut,"composer"){name="desktop_chat";}
        if h_equal(shortcut,"terminal"){name="terminal_toggle";}else if h_equal(shortcut,"save"){name="workspace_save_active";}else if h_equal(shortcut,"find"){name="workspace_find_active";}else if h_equal(shortcut,"undo"){name="workspace_undo";}else if h_equal(shortcut,"redo"){name="workspace_redo";}
        if !h_len(name){return c_error("Unknown desktop shortcut.");}let event=j_object();j_set(event,"action",j_string(name));j_set(event,"type",j_string("click"));command=cm_event(event);
    }else if h_equal(action,"back"){
        if cu_desktop() && cu_n("workspace_close"){cu_int("workspace_close",0);}
        else if cu_desktop() && cu_n("workspace_menu"){cu_int("workspace_menu",0);}
        else if cu_desktop() && cu_n("workspace_drawer"){cu_int("workspace_drawer",0);}
        else{command=cu_back();if cm_enabled(){command=cm_command(command,cws_panel(cm_first()));}}
    }
    else if h_equal(action,"preview"){
        j_set(cu_state,"preview_parent",cj_null());cu_set("preview_back",cu_s("page"));cu_set("page","preview");j_set(cu_state,"preview",j_need(request,"file"));
    }
    if data && cj_get(data,"workers") && h_equal(cu_s("page"),"workers") && cu_n("worker"){
        command=cu_command("load_worker");j_set(command,"id",j_int(cu_n("worker")));
    }
    cm_packet_end(chat_frame,request);
    if h_len(cj_text(before,"session_id")) && !h_equal(cj_text(before,"session_id"),cu_s("session_id")){
        if h_len(cu_s("window_anchor")){mini_close();}
        aw_forget_shortcut();
    }
    if chat_frame && cj_int(request,"now_ms"){cu_int("now_ms",cj_int(request,"now_ms"));mini_sync();}
    let out=j_object();
    if h_equal(action,"window_frame"){aw_frame(request);}
    if h_equal(action,"window_host"){aw_host(request);}
    if h_equal(action,"open_app"){
        command=mini_from_chat(request,out);
        let id=cj_text(request,"app_id");let kind=cj_text(command,"kind");
        if cj_int(out,"launch_ok") && !h_starts(id,"linux:") && !h_equal(kind,"launch_app") &&
            !h_equal(kind,"open_browser") && !h_equal(kind,"new_alarm_draft") && !aw_attached(){aw_link();}
    }
    cu_link_cleanup();
    let next=cu_prepare();let wake=cu_login_wake(mini_wake());if wake{j_set(out,"wake_ms",j_int(wake));}j_set(out,"version",j_int(1));j_set(out,"state",cu_state);j_set(out,"ops",j_parse(ui_compiled_diff(old,next,index,ui_index)));j_set(out,"command",command);return out;
}
