// Desktop presentation shares chat cards, composer, pages and event policy.
import "chat.flex";
import "sidebar.flex";
import "settings.flex";
view desktop_project_row(entry){
    let id=cj_text(entry,"id");let key=cu_key("project-",id);
    column(key,padding:12,gap:5,background:cu_project_bg(id),radius:10,action:"select_project",description:cj_text(entry,"path")){
        text(cu_key(key,"-name"),text:cj_text(entry,"name"),font:"medium",size:15,color:"#edf2ed");
        text(cu_key(key,"-path"),text:cj_text(entry,"path"),size:12,color:"#a4b2b5");
    }
}
view desktop_projects_screen(){
    column("projects-overlay",height:-1,background:cu_overlay_bg()){
        column("projects-spacer",weight:1,action:"back");
        column("projects-panel",padding:22,gap:14,background:"#191f25",radius:20){
            text("projects-title",text:"Projects",size:24,font:"medium",color:"#edf2ed");
            text("projects-detail",text:"Choose a folder to work in. Each project keeps its own files and history.",size:14,color:"#a4b2b5");
            button("project-personal",text:"Personal",action:"select_project",padding:12,min_height:44,size:15,color:"#edf2ed",background:cu_project_bg(""),radius:10);
            scroll("projects-scroll",height:cu_project_list_height()){
                column("projects-list",gap:8){each index in cu_indices(cu_a("projects"),0,128){use desktop_project_row(j_at(cu_a("projects"),index));}}
            }
            button("projects-add",text:"Choose folder…",action:"choose_project_folder",padding:12,min_height:44,size:15,color:"#10151a",background:"#c5e3ae",radius:10);
            button("projects-cancel",text:"Cancel",action:"back",min_height:38,size:14,color:"#c5e3ae");
        }
        column("projects-bottom",weight:1);
    }
}
fn desktop_welcome_small(){return cu_content_width()<470;}
fn desktop_welcome_type(){if desktop_welcome_small(){return 14;}return 16;}
fn desktop_welcome_files(){if cu_content_width()<375{return "Explore files";}return "Explore workspace";}
fn desktop_welcome_hint(){if desktop_welcome_small(){return "Ask a question or bring a file.";}return "Ask a question, bring a file, or start a project.";}
view desktop_welcome(){
    column("desktop-welcome",padding_y:28,gap:18){
        column("desktop-welcome-space",height:36);
        row("desktop-welcome-brand-row"){
            column("desktop-welcome-brand-left",weight:1);
            image("desktop-welcome-mark",source:"resource:drawable/collie_face",width:64,height:64);
            column("desktop-welcome-brand-right",weight:1);
        }
        column("welcome-heading"){
            if desktop_welcome_small(){
                text("welcome-title",text:"What are we",size:28,font:"medium",align:"center",color:"#edf2ed");
                text("welcome-title-end",text:"working on?",size:28,font:"medium",align:"center",color:"#edf2ed");
            }else{
                text("welcome-title",text:"What are we working on?",size:30,font:"medium",align:"center",color:"#edf2ed");
            }
        }
        text("welcome-subtitle",text:desktop_welcome_hint(),size:desktop_welcome_type(),align:"center",color:"#a4b2b5");
        row("desktop-welcome-actions-row"){
            column("desktop-welcome-actions-left",weight:1);
            column("desktop-welcome-actions",width:cu_welcome_width(),gap:10){
                row("desktop-welcome-actions-buttons",gap:10){
                    button("suggest-plan",text:"Make a plan",action:"suggest_plan",weight:1,min_height:46,padding_x:8,size:desktop_welcome_type(),color:"#edf2ed",background:"#202c33",radius:14,align:"center");
                    button("suggest-workspace",text:desktop_welcome_files(),action:"suggest_workspace",weight:1,min_height:46,padding_x:8,size:desktop_welcome_type(),color:"#edf2ed",background:"#202c33",radius:14,align:"center");
                }
                if !cu_n("authenticated"){button("welcome-connect",text:"Connect ChatGPT",action:"start_account_login",min_height:46,padding_x:14,size:desktop_welcome_type(),font:"medium",color:"#10151a",background:"#c5e3ae",radius:14,align:"center");}
            }
            column("desktop-welcome-actions-right",weight:1);
        }
    }
}
fn cu_desktop_transcript_align(){if cu_welcome(){return "center";}return "start";}
view desktop_chat_transcript(){
    column("chat-transcript",width:cu_content_width(),height:-1,align:cu_desktop_transcript_align(),padding_x:cu_gutter(),padding_y:18,gap:18){
        if cu_welcome(){use desktop_welcome();}
        let main_cards=cu_lane_cards(0);let start=cu_lane_begin(main_cards,cu_n("card_offset"));
        if start>0{use cu_action("chat-older","Show earlier messages","older",0);}
        use cu_timeline(main_cards,start,40,cu_lane_live(0),"card-");
        if cu_n("card_offset")>0{use cu_action("chat-newer","Show newer messages","newer",0);}
        if cu_stream_here(0) && h_len(cu_s("stream")){
            column("chat-stream",gap:6){use cu_assistant("chat-stream");use cm_text("chat-stream-body",cu_s("stream"),cu_body_size(),"#f3f5f6");}
        }
        if mini_timer_visible(){use mini_inline();}
        let clock=desktop_clock_latest();if clock{use desktop_clock_card(clock);}
    }
}
view desktop_session_loading(){
    column("desktop-session-loading",width:cu_content_width(),padding:24){
        text("desktop-session-loading-label",text:"Loading conversation…",size:14,color:"#a4b2b5");
    }
}
view desktop_chat_screen(){
    row("chat-lanes",height:-1){
        if (!cu_thread_open() || cu_thread_split()) && (!mini_in_chat() || aw_attached() || mini_split()){
            stack("main-lane",weight:1,height:-1){use desktop_main_chat();}
        }
        if mini_in_chat() && !aw_attached(){
            if mini_split(){column("mini-divider",width:1,height:-1,background:"#324149");}
            stack("mini-lane",width:mini_panel_width(),height:-1){use mini_screen();}
        }
        if cu_thread_open(){
            if cu_thread_split(){column("thread-divider",width:1,height:-1,background:"#324149");}
            stack("thread-lane",width:cu_thread_width(),height:-1){use thread_screen();}
        }
    }
}
fn cu_main_title(){
    if !cu_single_chat() && !cu_chat_only(){return cu_chat_title();}
    if cu_chat_width()>=484 && h_len(cu_s("project_id")){return m_cat("Collie  /  ",cu_project_name());}
    return "Collie";
}
fn cu_header_gap(){if cu_chat_width()<390{return 5;}return 10;}
fn cu_menu_mark(){if cu_sidebar(){return "resource:collie/collapse";}return "resource:collie/menu";}
view desktop_main_chat(){
    column("chat",height:-1,background:"#10151a",hidden:cu_chat_hidden()){
        row("chat-header",padding_x:cu_gutter(),padding_y:10,gap:cu_header_gap()){
            if !cu_single_chat() || !cws_show_docks(){stack("desktop-toggle",description:"Toggle sidebar · Ctrl+B",action:"desktop_sidebar",width:38,height:42,radius:10){image("desktop-toggle-mark",source:cu_menu_mark(),width:25,height:25,position:"center");}}
            if !cws_show_docks(){image("chat-mark",source:"resource:drawable/collie_face",width:cu_picture_size(),height:cu_picture_size());}
            text("chat-title",text:cu_main_title(),max_lines:1,size:cu_title_size(),font:"medium",color:"#f8faf8",weight:1);
            if cu_release_is("downloading") && cu_single_chat() && cu_chat_width()>=560{use cu_release_percent("chat-download-percent");}
            if !cu_single_chat() && !cm_enabled() && !cu_sidebar(){button("chat-project",text:cu_project_name(),action:"projects",enabled:!cu_n("busy"),min_height:34,padding_x:8,size:12,color:"#c5e3ae");}
            if !cu_single_chat() && !cm_enabled() && !cu_sidebar(){button("chat-conversations",text:"Chats",description:"Conversations · Ctrl+K",action:"conversations",min_height:34,size:12,color:"#c5e3ae");button("chat-new",text:"＋",description:"New conversation · Ctrl+N",action:"new_session",enabled:!cu_n("busy"),width:34,height:34,align:"center",size:22,color:"#c5e3ae");}
            if cu_single_chat(){
                use cu_new_chat_button("chat-new",cu_chat_width()>=580);
                use cu_apps_button(cu_chat_width()<480);
            }
            if (cu_has_threads() || (cu_single_chat() && !cu_welcome())) && !(cu_sidebar() && h_equal(cws_side(),"threads")){use thread_list_button();}
            if !cu_sidebar() && !cu_n("workspace_drawer"){use desktop_settings_icon("chat-menu");}
        }
        use cu_release_line("chat-rule","#2c3a42",1);
        if cu_release_prompt(){use cu_release_card("release-banner",1);}
        if !cu_single_chat() || cu_n("busy") || cu_active() || cu_n("continuation"){
        row("chat-status-row",padding_x:26,padding_y:5,gap:8){text("chat-dot",text:"●",size:8,color:cu_send_color());text("chat-status",text:cu_status(),size:12,color:"#a4b2b5",weight:1);
            if cu_n("busy") && h_starts(cu_s("status"),"Running Flexscript · "){
                button("script-adjust-running",text:"Timing",description:"Override script timing",action:"script_adjust",min_height:32,padding_x:10,size:13,color:"#c5e3ae",background:"#253532",radius:8);
            }
            if !cu_sidebar(){button("chat-workers",text:m_cat("Workers · ",m_int(cu_active())),action:"workers",size:12,min_height:24,color:"#a4b2b5");}text("chat-context",text:cu_context(),size:12,color:"#a4b2b5");}
        if cu_stream_here(0) && cu_n("continuation") && !cu_n("busy"){
            if cu_n("script_paused"){use script_paused_controls();}
            else{button("chat-continue",text:"Resume saved program  ›",description:"Resume saved program",action:"resume_main",size:14,color:"#c5e3ae",min_height:36,padding_x:26);}
        }
        progress("chat-context-meter",progress:cu_progress(),height:1,color:"#5e8065",background:"#1d272e");
        }
        scroll("chat-scroll",weight:1,follow:aw_follow(),selection_scope:1){
            row("desktop-transcript-lane"){
                column("desktop-transcript-left",weight:1);
                if cu_session_loading(){use desktop_session_loading();}else{use desktop_chat_transcript();}
                column("desktop-transcript-right",weight:1);
            }
        }
        if cu_thread_open(){
            button("main-return",text:"Back to main chat",action:"close_thread",min_height:78,size:17,color:"#c6efae",align:"center");
        }else{if !cu_session_loading(){row("desktop-composer-lane",padding_y:8){
            column("desktop-composer-left",weight:1);
            column("desktop-composer",width:cu_content_width(),gap:2){
                use chat_composer();
                if !cu_single_chat(){text("desktop-composer-help",text:"Enter to send · Shift+Enter for a new line · Ctrl+O to attach",size:12,color:"#9aabb0",align:"center",padding_y:5);}
            }
            column("desktop-composer-right",weight:1);
        }}}
    }
}
