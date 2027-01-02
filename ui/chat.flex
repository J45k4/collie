import "thinking.flex";
import "updates.flex";
import "alarm.flex";
import "mini-tools.flex";
import "script-timing.flex";
import "voice-call.flex";
fn cu_chat_hidden(){let page=cu_s("page");return h_equal(page,"threads") || h_equal(page,"settings") || h_equal(page,"accounts") || h_equal(page,"conversations") || h_equal(page,"workers") || h_equal(page,"permissions") || h_equal(page,"preview");}
fn cu_welcome(){if aw_attached() || aw_shortcut() || cu_alarm_visible(0) || mini_timer_visible() || desktop_clock_latest(){return 0;}let cards=cu_a("cards");let i=0;while i<j_count(cards){let card=j_at(cards,i);if !h_equal(cj_text(card,"kind"),"info") || !h_starts(cj_text(card,"text"),"App-private workspace ready."){return 0;}i=i+1;}return !h_len(cu_s("stream"));}
view welcome_screen(){
    column("welcome",padding:20,gap:16,align:"center"){
        image("welcome-mark",source:"resource:drawable/collie_face",width:64,height:64);
        if cu_call_active(){
            text("call-greeting",text:"Talk to Collie",size:26,font:"medium",align:"center",color:"#edf2ed");
            text("call-help",text:cu_call_help(),align:"center",size:16,line_height:5,color:"#adbdc5");
            text("call-tip",text:cu_choose(cu_call_phase("fallback"),"Tap End call to go back.","Say “hang up” to end the call."),align:"center",size:14,color:"#c5e3ae");
        }else{
            if cu_login_blocked(){
                text("welcome-title",text:"Welcome back",size:26,color:"#edf2ed",font:"medium",align:"center");
            }else{
                text("welcome-title",text:"What are we\nworking on?",size:29,color:"#edf2ed",font:"medium",align:"center");
                use cu_action("suggest-plan","Make a plan","suggest_plan",0);
                use cu_action("suggest-workspace","Explore my workspace","suggest_workspace",0);
                if !cu_n("authenticated"){use cu_action("welcome-connect","Connect an account","accounts",0);}
            }
        }
    }
}
view chat_screen(){
    stack("mobile-chat",height:-1){
        if cu_thread_open(){use thread_screen();}
        else{
            if mini_open() && !aw_attached() && !cu_call_review(){use mini_screen();}else{use mobile_main_chat();}
        }
    }
}
view cu_apps_button(compact){
    row("chat-apps",gap:9,padding_x:8,min_height:42,radius:10,action:"apps",description:"App Gallery"){
        image("chat-apps-mark",source:"resource:drawable/collie_apps",width:23,height:23);
        if !compact{text("chat-apps-label",text:"Apps",size:17,color:"#f3f5f6");}
    }
}
view mobile_main_chat(){
    let width=cu_n("viewport_width");let calls=cu_call_enabled();let threads=cu_has_threads();
    let percent=cu_release_is("downloading") && width>=360 && (!calls || !threads || width>=416);
    column("chat",height:-1,background:"#10151a",hidden:cu_chat_hidden()){
        row("chat-header",padding_x:12,padding_y:8,gap:cu_choose(calls && !cu_call_active(),3,6)){
            if cu_call_active() || !calls || width>=360 || !threads{image("chat-mark",source:"resource:drawable/collie_face",width:34,height:34);}
            text("chat-title",text:"Collie",weight:1,max_lines:1,size:21,font:"medium",color:"#edf2ed");
            if cu_call_active(){
                row("voice_end",action:"voice_end",action_id:cu_call_id(),description:"End call",min_height:48,padding_x:17,
                    gap:8,align:"center",radius:24,background:"#ffaba5"){
                    image("voice-hangup",source:"resource:drawable/collie_hangup",width:22,height:22);
                    text("voice-end-label",text:"End call",size:15,font:"medium",color:"#401617");
                }
            }else{
                if percent{use cu_release_percent("chat-download-percent");}
                if calls{
                    stack("voice_start",action:"voice_start",description:"Call Collie",width:48,height:48,radius:24){
                        image("voice-handset",source:"resource:drawable/collie_call",width:23,height:23,position:"center");
                    }
                }
                use cu_new_chat_button("chat-new",0);
                use cu_apps_button(threads || (calls && (width<364 || percent)));
                if threads{use thread_list_button();}
                button("chat-menu",text:"⋮",description:"Menu",action:"menu",align:"center",width:36,height:44,size:24,color:"#edf2ed");
            }
        }
        use cu_release_line("chat-rule","#29343a",1);
        if cu_release_prompt() && !cu_call_review(){use cu_release_card("release-banner",1);}
        if cu_call_count() && !cu_call_review(){
            column("voice-panel",background:"#182126"){
                button("voice_tasks",text:cu_call_job_heading(),action:"voice_tasks",action_id:cu_call_id(),padding_x:16,
                    description:cu_choose(cu_n("voice_collapsed"),"Show background tasks","Hide background tasks"),min_height:48,size:15,color:"#c5e3ae");
                if !cu_n("voice_collapsed"){
                    scroll("voice-job-scroll",height:cu_choose(cu_call_count()==1,64,128)){
                        column("voice-job-list"){
                            each i in cu_indices(cu_call_jobs(),0,8){
                                let job=j_at(cu_call_jobs(),i);let n=cj_int(job,"number");
                                row(cu_k("voice-job-",n),padding_x:16,gap:12,min_height:62,align:"center"){
                                    column(cu_k("voice-job-label-",n),weight:1,gap:2){
                                        text(cu_k("voice-job-state-",n),text:m_cat(cu_k("Task ",n),m_cat("  ·  ",cu_call_job_status(job))),size:12,color:"#aebcbe");
                                        text(cu_k("voice-job-title-",n),text:cu_clip(cj_text(job,"text"),100),max_lines:1,size:15,color:"#edf2ed");
                                    }
                                    button(cu_k("voice_stop-",n),text:"Stop",description:cu_k("Stop background task ",n),action:"voice_stop",
                                        action_id:cu_call_id(),align:"center",width:64,min_height:48,radius:22,size:15,color:"#ffb7af",background:"#34272a");
                                }
                            }
                        }
                    }
                }
            }
        }
        if !cu_call_review() && !cu_call_count() && (cu_n("busy") || cu_n("continuation") || cu_active()){
        row("chat-status-row",padding_x:22,padding_y:5,gap:8){text("chat-dot",text:"●",size:9,color:cu_send_color());text("chat-status",text:cu_status(),size:12,color:"#8e9d9f",weight:1);text("chat-context",text:cu_context(),size:12,color:"#8e9d9f");}
        if cu_active() && !cu_call_live(){button("chat-workers",text:m_cat(m_cat("Workers · ",m_int(cu_active())),m_cat(" active · ",m_cat(m_int(j_count(cu_a("workers")))," total  ›"))),description:"View workers",action:"workers",color:"#c5e3ae",size:13,padding_x:22,min_height:40);}
        if cu_stream_here(0) && cu_n("continuation") && !cu_n("busy"){button("chat-continue",text:"Resume saved program  ›",description:"Resume saved program",action:"resume_main",size:14,color:"#c5e3ae",min_height:44);}
        progress("chat-context-meter",progress:cu_progress(),height:2,color:"#c5e3ae",background:"#232c33");
        }
        if cu_call_review(){
            scroll("voice-review",weight:1){use permission_request_screen();}
        }else{
            scroll("chat-scroll",weight:1,follow:aw_follow(),selection_scope:1){
                use chat_transcript();
            }
        }
        if cu_call_active(){use cu_call_bar();}else{use chat_composer();}
    }
}

view chat_transcript(){
            column("chat-transcript",padding:15,gap:15){
                if cu_welcome(){use welcome_screen();}
                let main_cards=cu_lane_cards(0);let start=cu_lane_begin(main_cards,cu_n("card_offset"));
                if start>0{use cu_action("chat-older","Show earlier messages","older",0);}
                use cu_timeline(main_cards,start,40,cu_lane_live(0),"card-");
                if !cu_n("card_offset") && j_count(cu_a("voice_preview")){
                    // Pending lines cannot be reply targets until the
                    // coordinator has committed its tool observations.
                    each n in cu_indices(cu_a("voice_preview"),0,6){
                        let line=j_at(cu_a("voice_preview"),n);let user=h_equal(cj_text(line,"kind"),"user");
                        column(cu_k("voice-line-",n),gap:4){
                            text(cu_k("voice-line-author-",n),text:cu_choose(user,"You","Collie"),size:13,font:"medium",color:cu_choose(user,"#aebcbe","#c5e3ae"));
                            text(cu_k("voice-line-body-",n),text:cu_clip(rt_plain(cj_text(line,"text")),480),size:16,color:"#edf2ed",max_lines:6);
                        }
                    }
                }
                if cu_n("card_offset")>0{use cu_action("chat-newer","Show newer messages","newer",0);}
                if h_len(cu_chat_stream()){
                    column("chat-stream",gap:6){use cu_assistant("chat-stream");use cm_text("chat-stream-body",cu_chat_stream(),cu_body_size(),"#f3f5f6");}
                }
                if mini_timer_visible(){use mini_inline();}
                if cu_alarm_visible(0){use cu_alarm_card();}
                if !cu_n("card_offset") && cu_show_login_reminder(main_cards){use cu_login_reminder("chat-login");}
            }
}
fn cu_compose_icon(name){if cu_desktop(){return h_cat("resource:collie/",name);}return "";}
fn cu_attach_mark(){if cu_desktop(){return "";}return "＋";}
fn cu_send_mark(){if cu_desktop() && !cu_stop_only(){return "";}return cu_send_icon();}
fn cu_compose_fill(){if cu_stop_only(){return "#ffada8";}if cu_send_enabled(){return "#bef39f";}return "#a8cf99";}
view chat_composer(){
        column(cu_composer_key("composer"),padding_x:16,padding_y:12,gap:8){
            if cu_other_reply(){
                button(cu_composer_key("active-reply"),text:cu_other_reply_label(),action:"open_thread",action_id:cu_n("reply_thread"),min_height:36,size:14,color:"#c5e3ae");
            }
            if j_count(cu_a("attachments")){
                hscroll(cu_composer_key("composer-attachments")){
                    row(cu_composer_key("composer-attachment-row"),gap:8){each index in cu_indices(cu_a("attachments"),0,4){use cu_file_tile(cu_k("attachment-",index),j_at(cu_a("attachments"),index),1,index);}}
                }
            }
            row(cu_composer_key("composer-input-row"),padding_x:10,padding_y:8,gap:4,background:"#19232a",radius:16,border_width:1,border_color:"#40515c",focus_within:cu_desktop(),focus_border_width:1,focus_border_color:"#add98f",focus_background:"#131c22"){
                if cu_can_steer(){
                    button(cu_composer_key("composer-stop"),text:"■",description:"Stop response",action:"stop_response",align:"center",width:42,height:42,radius:21,background:"#39282b",color:"#ffada8",size:21);
                }else{stack(cu_composer_key("attach-base"),width:42,height:42){
                    image(cu_composer_key("attach-symbol"),source:cu_compose_icon("plus"),hidden:!cu_desktop(),width:26,height:26,position:"center");
                    button(cu_composer_key("composer-attach"),text:cu_attach_mark(),description:"Attach file",action:"attachments",enabled:!cu_n("busy"),align:"center",width:42,height:42,radius:12,color:"#f3f5f6",size:23);
                }}
                input(cu_input_key(),autocapitalize:"sentences",text:cu_input_hint(),description:cu_input_label(),value:cu_s("draft"),action:"draft",weight:1,max_lines:5,min_lines:1,ime:"send",padding:9,size:cu_body_size(),color:"#f5f7f8",hint_color:"#a3b2bd");
                if !cu_desktop() && cu_n("clock_ready") && !cu_n("busy") && !cu_n("continuation") && !h_len(cu_s("draft")) && !j_count(cu_a("attachments")){
                    row("clock_voice",action:"clock_voice",description:"Voice input",width:42,height:42,align:"center"){
                        image("voice-mic",source:"resource:drawable/collie_mic",width:21,height:21);
                    }
                }
                stack(cu_composer_key("send-circle"),width:40,height:40,background:cu_compose_fill(),radius:20){
                    image(cu_composer_key("send-symbol"),source:cu_compose_icon("arrow"),hidden:!cu_desktop() || cu_stop_only(),width:24,height:24,position:"center");
                    button(cu_composer_key("composer-send"),text:cu_send_mark(),description:cu_send_label(),action:"send",enabled:cu_send_enabled(),align:"center",width:40,height:40,color:"#10151a",radius:20,size:23);
                }
            }
        }
}

view cu_thread_close(icon){
    button("thread-close",text:icon,description:"Back to main chat",action:"close_thread",align:"center",width:40,height:44,size:24,color:"#edf2ed");
}
view thread_screen(){
    let parent=cu_parent();let id=cu_thread();let replies=cu_lane_cards(id);let start=cu_lane_begin(replies,cu_n("thread_offset"));
    column("thread",height:-1,background:"#172127",hidden:cu_chat_hidden()){
        row("thread-header",padding_x:20,padding_y:9,gap:13){
            if cu_desktop(){image("thread-icon",source:"resource:collie/threads",width:27,height:27);}
            else{use cu_thread_close("←");}
            text("thread-title",text:"Thread",weight:1,size:22,font:"medium",color:"#edf2ed");
            if !cu_thread_split() && cu_release_is("downloading"){use cu_release_percent("thread-download-percent");}
            if cu_desktop(){stack("thread-close",description:"Back to main chat",action:"close_thread",width:40,height:44,radius:10){image("thread-close-icon",source:"resource:collie/close",width:25,height:25,position:"center");}}
        }
        use cu_release_line("thread-header-line","#2c383f",!cu_thread_split());
        if cu_stream_here(id) && cu_n("continuation") && !cu_n("busy"){
            if cu_desktop() && cu_n("script_paused"){use script_paused_controls();}
            else{button("thread-continue",text:"Resume saved program  ›",action:"resume_main",size:14,color:"#c5e3ae",min_height:44);}
        }
        scroll("thread-scroll",weight:1,follow:1,selection_scope:1){
            column("thread-content",padding:22,gap:20){
                row("thread-parent",gap:16){
                    column("thread-accent",width:5,height:-1,background:"#bdea9f",radius:3);
                    column("thread-quote-body",weight:1,gap:6,padding_y:3){
                    text("thread-author",text:cu_parent_author(),size:16,font:"medium",color:"#a4b2b5");
                    if h_len(cj_text(parent,"text")){use cm_text("thread-quote",cj_text(parent,"text"),cu_body_size(),"#f1f5f5");}
                    each i in cu_indices(cu_array(parent,"attachments"),0,4){use cu_file_tile(cu_k("thread-file-",i),j_at(cu_array(parent,"attachments"),i),0,i);}
                }}
                if !j_count(replies){text("thread-empty",text:"Replies stay in this thread.",size:14,color:"#a4b2b5",align:"center");}
                else{
                    row("thread-rule",gap:12){
                        column("thread-rule-left",weight:1,height:1,background:"#34434a");
                        text("thread-count",text:cu_thread_label(cu_thread_count(replies)),color:"#acbbc5",size:15);
                        column("thread-line",weight:1,height:1,background:"#34434a");
                    }
                }
                if start>0{use cu_action("thread-older","Show earlier replies","thread_older",0);}
                use cu_timeline(replies,start,40,cu_lane_live(id),cu_key(cu_k("thread-",id),"-card-"));
                if cu_n("thread_offset")>0{use cu_action("thread-newer","Show newer replies","thread_newer",0);}
                if cu_alarm_visible(id){use cu_alarm_card();}
                if cu_stream_here(id) && h_len(cu_s("stream")){use cm_text("thread-stream",cu_s("stream"),cu_body_size(),"#f3f5f6");}
                if !cu_n("thread_offset") && cu_show_login_reminder(replies){use cu_login_reminder("thread-login");}
            }
        }
        use chat_composer();
    }
}
fn cu_threads_icon(){if cu_desktop(){return "resource:collie/threads";}return "resource:drawable/collie_thread";}
view thread_list_button(){
    row("chat-threads",description:"Browse threads in this chat",action:"threads",gap:9,min_height:42,padding_x:8,radius:10){
        image("chat-threads-mark",source:cu_threads_icon(),width:24,height:24);
        if cu_desktop() && cu_chat_width()>=740{text("chat-threads-label",text:"Threads",size:17,color:"#f3f5f6");}
    }
}
view thread_list_screen(){
    let rows=cu_thread_index();let start=cu_n("threads_page")*30;
    column("thread-list",height:-1,background:"#10151a"){
        use cu_header("threads","Threads","Back to chat");
        scroll("threads-scroll",weight:1){
            column("threads-rows",padding:16,gap:12){
                if !j_count(rows){text("threads-empty",text:"Use the speech bubble on a message to start a thread.",padding:18,size:16,line_height:5,color:"#adbdc5",align:"center");}
                each i in cu_indices(rows,start,30){
                    let reply=j_at(rows,i);let id=cj_int(reply,"thread_id");let root=thread_parent(cu_a("cards"),id);
                    column(cu_k("thread-item-",id),action:"open_thread",action_id:id,padding:16,gap:8,radius:14,background:"#1a242a"){
                        text(cu_k("thread-subject-",id),text:cu_thread_preview(root),max_lines:2,size:16,color:"#edf2ed",font:"medium");
                        text(cu_k("thread-latest-",id),text:cu_thread_preview(reply),max_lines:2,size:14,color:"#a4b2b5");
                        text(cu_k("thread-count-",id),text:cu_thread_label(cj_int(reply,"reply_count")),size:13,color:"#c5e3ae");
                    }
                }
                if start>0{use cu_action("threads-previous","Newer threads","threads_page",cu_n("threads_page")-1);}
                if start+30<j_count(rows){use cu_action("threads-next","Older threads","threads_page",cu_n("threads_page")+1);}
            }
        }
    }
}
