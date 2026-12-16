import "streams.flex";
import "container.flex";
import "desktop-clock.flex";

fn mini_mode(){
    if cj_int(mini_timer(),"break_mode"){return "Break · 5 min";}
    return m_cat("Focus · ",m_cat(m_int(mini_duration(mini_timer())/60)," min"));
}
fn mini_toggle_label(){
    if mini_running(){return "Ⅱ   Pause";}
    if mini_left() && mini_left()<mini_duration(mini_timer()){return "Resume";}
    return "Start";
}
fn mini_toggle_description(){if mini_running(){return "Pause";}return mini_toggle_label();}
fn mini_fill(selected){if selected{return "#b6e39f";}return "#202c33";}
fn mini_tone(selected){if selected{return "#132316";}return "#bfced7";}
fn mini_full_card(){return cu_desktop() && cu_content_width()>=484;}
fn mini_clock_pad(){if mini_full_card(){return 20;}return 10;}
fn mini_clock_art_height(){
    if !cu_desktop(){return 130;}
    // The lake is a 3:1 image. Subtract the transcript gutters and card stroke.
    let n=(cu_content_width()-2*cu_gutter()-2)/3;if n<64{n=64;}return n;
}
fn mini_toggle_icon(){if mini_running(){return "resource:collie/pause";}return "resource:collie/play";}
view mini_timer_toggle(key,weight){
    row(key,description:mini_toggle_description(),action:"mini_toggle",weight:weight,min_height:48,padding_x:22,align:"center",gap:9,radius:24,background:"#bdea9f"){
        image(cu_key(key,"-symbol"),source:mini_toggle_icon(),width:20,height:20);
        text(cu_key(key,"-label"),text:mini_toggle_description(),color:"#122018",size:17,font:"medium");
    }
}
view mini_clock_header(){
    row("mini-clock-head",gap:9,padding_x:mini_clock_pad()){
        image("mini-clock-icon",source:"resource:drawable/collie_timer",width:24,height:24);
        text("mini-clock-title",text:"Focus Timer",size:cu_body_size(),font:"medium",color:"#edf2ed",weight:1,max_lines:1);
        if cu_desktop(){
            row("mini-expand",description:"Expand Focus Timer",action:"mini_expand",min_height:38,padding_x:7,gap:9,radius:10){
                if mini_full_card(){text("mini-expand-text",text:"Expand",size:16,color:"#edf2ed");}
                image("mini-expand-symbol",source:"resource:collie/expand",width:22,height:22);
            }
            stack("mini-hide",description:"Hide timer from chat",action:"mini_pin",width:36,height:38,radius:10){
                image("mini-hide-symbol",source:"resource:collie/close",width:21,height:21,position:"center");
            }
        }else{
            button("mini-expand",text:"Expand  ↗",description:"Expand Focus Timer",action:"mini_expand",min_height:42,padding_x:6,size:14,color:"#edf2ed",align:"center");
            button("mini-hide",text:"×",description:"Hide timer from chat",action:"mini_pin",width:36,min_height:42,align:"center",size:20,color:"#afbec2");
        }
    }
}
fn mini_timer_summary(){
    if !mini_left(){
        if cj_int(mini_timer(),"break_mode"){return "Break finished.";}
        return "Focus session finished. Time for a break.";
    }
    if mini_running(){return "Your focus timer is running.";}
    return "Focus Timer";
}
view mini_inline(){
    column("mini-inline",gap:10){
        if h_len(cu_s("focus_request")){
            use cu_tool_request("mini-request",cu_s("focus_request"));
            use cu_assistant("mini-bot");
        }
        if mini_open() && h_equal(cu_s("mini_open"),"pomodoro"){
            row("mini-linked",gap:10,action:"mini_inline",description:"Return timer to chat",padding:14,background:"#192329",radius:13,border_width:1,border_color:"#3d4d55"){
                image("mini-linked-icon",source:"resource:drawable/collie_timer",width:20,height:20);
                text("mini-linked-name",text:"Focus Timer",size:15,font:"medium",color:"#edf2ed",weight:1);
                text("mini-linked-side",text:"Open on the right  →",size:13,color:"#afbec2");
            }
        }else{
            column("mini-clock",background:"#192329",border_color:"#3d4d55",border_width:1,radius:16,padding_x:1,padding_y:9,gap:9){
                use mini_clock_header();
                image("mini-landscape",source:"resource:drawable/collie_lake",height:mini_clock_art_height());
                column("mini-clock-footer",padding_x:mini_clock_pad(),padding_y:5,gap:12){
                    row("mini-clock-controls",gap:12){
                        column("mini-clock-value",weight:1,gap:1){
                            text("mini-readout",text:mini_time(),size:mini_readout_size(),font:"medium",color:"#edf2ed");
                            text("mini-clock-mode",text:mini_mode(),size:14,color:"#b6c4ca");
                        }
                        if mini_full_card(){
                            use mini_timer_toggle("mini-toggle",0);
                        }else{
                            button("mini-toggle",text:mini_toggle_label(),description:mini_toggle_description(),action:"mini_toggle",min_height:44,padding_x:14,align:"center",size:15,font:"medium",radius:20,color:"#10151a",background:"#bdea9f");
                        }
                        if cu_desktop() && cu_content_width()>370{
                            stack("mini-reset",action:"mini_reset",description:"Reset timer",width:50,height:48,radius:16,border_color:"#475b65",border_width:1){
                                image("mini-reset-icon",source:"resource:collie/restart",width:23,height:23,position:"center");
                            }
                        }
                    }
                    progress("mini-elapsed",progress:mini_progress(),height:5,color:"#bdea9f",background:"#37474f");
                    if !mini_left(){text("mini-finished",text:mini_timer_summary(),size:14,color:"#c5e3ae");}
                }
            }
        }
    }
}
fn mini_readout_size(){if mini_full_card(){return 36;}return 30;}
fn mini_duration_label(){
    let n=cj_int(mini_timer(),"minutes");if n<1 || n>99{n=25;}
    return m_cat("Focus · ",m_cat(m_int(n)," min"));
}
fn mini_session_label(){
    let n=cj_int(mini_timer(),"sessions");if n<0{n=0;}if n==1{return "1 focus session completed";}
    return m_cat(m_int(n)," focus sessions completed");
}
fn mini_card_height(){if cu_desktop(){return (mini_panel_width()-44)/3;}return 138;}
fn mini_dial(){if cu_desktop() && mini_panel_width()>=448 && cu_n("viewport_height")>=795{return 230;}return 182;}
fn mini_dial_text(){if mini_dial()>182{return 50;}return 40;}
view mini_timer_screen(){
    let focus=!cj_int(mini_timer(),"break_mode");
    column("timer-main",gap:24,padding:22){
        image("timer-landscape",source:"resource:drawable/collie_lake",height:mini_card_height(),radius:13);
        row("timer-modes",padding:3,gap:4,radius:17,background:"#202c33",border_width:1,border_color:"#34444e"){
            button("timer-focus",action:"mini_focus",text:mini_duration_label(),min_height:42,weight:1,align:"center",size:15,font:"medium",color:mini_tone(focus),background:mini_fill(focus),radius:12);
            button("timer-break",action:"mini_break",text:"Break · 5 min",min_height:42,weight:1,align:"center",size:15,font:"medium",color:mini_tone(!focus),background:mini_fill(!focus),radius:12);
        }
        row("timer-dial-row",align:"center"){
            stack("timer-dial",width:mini_dial(),height:mini_dial()){
                image("timer-ring",source:cu_k("resource:collie/ring/",mini_progress()),width:mini_dial(),height:mini_dial());
                text("timer-readout",text:mini_time(),size:mini_dial_text(),font:"medium",align:"center",color:"#edf2ed",position:"center");
            }
        }
        row("timer-controls",gap:12){
            if cu_desktop(){
                use mini_timer_toggle("timer-toggle",1);
                row("timer-reset",action:"mini_reset",description:"Reset timer",weight:1,min_height:48,align:"center",gap:9,radius:24,border_color:"#40515a",border_width:1){
                    image("timer-reset-icon",source:"resource:collie/restart",width:21,height:21);
                    text("timer-reset-label",text:"Reset",color:"#edf2ed",size:17);
                }
            }else{
                button("timer-toggle",text:mini_toggle_label(),description:mini_toggle_description(),action:"mini_toggle",weight:1,min_height:49,align:"center",size:16,font:"medium",radius:14,color:"#10151a",background:"#c5e3ae");
                button("timer-reset",text:"Reset",action:"mini_reset",description:"Reset timer",weight:1,min_height:49,size:16,align:"center",radius:14,border_color:"#40515a",border_width:1,color:"#edf2ed");
            }
        }
        text("timer-sessions",text:mini_session_label(),size:16,color:"#afbec2",align:"center");
    }
}
fn mini_list_hint(notes){if notes{return "Write a quick note…";}return "New counter name…";}
fn mini_list_empty(notes){if notes{return "Your notes will appear here.";}return "Add a counter to get started.";}
view mini_list_item(item,index,notes){
    column(cu_k("mini-item-",index),gap:7,padding_y:5){
        row(cu_k("mini-item-line-",index),gap:10){
            if notes{
                column(cu_k("note-dot-",index),height:8,width:8,radius:4,background:"#ffd287");
                text(cu_k("note-text-",index),text:mini_note_text(item),weight:1,size:17,font:"medium",selectable:1,line_height:4,color:"#edf2ed");
            }else{
                text(cu_k("counter-name-",index),text:cj_text(item,"name"),weight:1,size:16,font:"medium",color:"#edf2ed");
                text(cu_k("counter-total-",index),text:h_int(cj_int(item,"count")),size:26,color:"#9fd4e8");
            }
            button(cu_k("mini-remove-",index),text:"×",description:"Remove item",action:"mini_remove",action_id:index,width:38,min_height:42,align:"center",size:18,color:"#acb9be");
        }
        if !notes{
            row(cu_k("counter-controls-",index),gap:10){
                button(cu_k("counter-minus-",index),text:"−1",description:m_cat("Decrease ",cj_text(item,"name")),action:"mini_minus",action_id:index,min_height:43,weight:1,align:"center",radius:12,background:"#26323a",color:"#edf2ed",size:16);
                button(cu_k("counter-plus-",index),text:"+1",description:m_cat("Increase ",cj_text(item,"name")),action:"mini_plus",action_id:index,min_height:43,weight:1,align:"center",radius:12,background:"#c5e3ae",color:"#10151a",size:16);
                button(cu_k("counter-reset-",index),text:"Reset",action:"mini_zero",action_id:index,min_height:43,weight:1,align:"center",radius:12,border_width:1,border_color:"#40515a",color:"#afbec2",size:14);
            }
        }
        column(cu_k("mini-item-rule-",index),height:1,background:"#30404a");
    }
}
view mini_list(notes){
    let data=cj_get(cu_state,"mini_data");let items=mini_values(data,notes);
    column("mini-list",gap:12,padding:16){
        row("mini-add-row",gap:8){
            input("mini-input",action:"mini_draft",value:cj_text(data,"draft"),text:mini_list_hint(notes),description:mini_list_hint(notes),autocapitalize:"sentences",ime:"send",weight:1,min_height:46,max_lines:3,padding:12,background:"#1f2c33",border_width:1,border_color:"#3c4c56",focus_within:cu_desktop(),focus_border_color:"#8eaf88",color:"#edf2ed",hint_color:"#a3b2b9",radius:13,size:16);
            button("mini-add",action:"mini_add",text:"Add",min_height:46,padding_x:18,align:"center",font:"medium",size:16,background:"#bdea9f",color:"#10151a",radius:13);
        }
        if !j_count(items){text("mini-list-empty",text:mini_list_empty(notes),padding_y:16,align:"center",size:14,color:"#afbec2");}
        each i in cu_indices(items,0,200){use mini_list_item(j_at(items,i),i,notes);}
        if notes && j_count(items){
            button("mini-summarize",text:"Summarize with Collie",description:"Draft a summary request in chat",action:"mini_summarize",min_height:46,align:"center",radius:13,border_width:1,border_color:"#9dc38d",color:"#c5e3ae",size:15);
        }
    }
}
fn mini_pin_text(){if cj_int(mini_timer(),"pinned"){return "Unpin";}return "Pin to chat";}
fn mini_pin_fill(){if cj_int(mini_timer(),"pinned"){return "#34533a";}return "#172127";}
fn mini_header_title(id){
    if h_equal(id,"container") && mini_panel_width()<416 && (cu_n("box_running") || cu_n("box_starting")){return "Desktop";}
    return cj_text(mini_entry(id),"title");
}
fn mini_close_hint(){if term_open(){return "Hide Terminal and keep shells running";}return "Back to chat";}
view mini_exit(icon){
    button("mini-close",text:icon,description:"Back to chat",action:"mini_close",align:"center",width:38,height:44,size:23,color:"#edf2ed");
}
view mini_screen(){
    let id=cu_s("mini_open");let timer=h_equal(id,"pomodoro");
    column("mini-panel",height:-1,background:"#172127",hidden:cu_chat_hidden()){
        row("mini-header",padding_x:18,padding_y:9,gap:12){
            if !cu_desktop(){use mini_exit("←");}
            else{
                if term_open(){use term_icon("mini-icon");}
                else{if h_equal(id,"container"){use cu_box_icon("mini-icon");}
                else{if h_equal(id,"streams"){use cu_media_icon("mini-icon");}
                else{image("mini-icon",source:mini_icon_source(id),width:27,height:27);}}}
            }
            text("mini-title",text:mini_header_title(id),weight:1,size:cu_title_size()-2,font:"medium",color:"#edf2ed",max_lines:1);
            if term_open(){
                button("terminal-new",action:"terminal_new",text:"＋ New",description:"Start a new shell in the current project",align:"center",min_height:38,padding_x:12,color:"#c5e3ae",background:"#23372c",radius:10,size:14);
            }
            if h_equal(id,"container") && (cu_n("box_running") || cu_n("box_starting")){
                button("box-stop",action:"box_stop",text:"Stop",description:"Stop and delete the container desktop",align:"center",min_height:46,padding_x:14,color:"#ffbab4",background:"#32272b",radius:12,size:14);
            }
            if h_equal(id,"streams") && (cu_n("media_video") || cu_n("media_audio")){
                button("media-stop",action:"media_stop",text:"Stop",description:"Stop playback",align:"center",min_height:48,padding_x:15,color:"#ffbab4",background:"#32272b",radius:12,size:14);
            }
            if timer{
                if cu_desktop(){
                    stack("mini-pin",action:"mini_pin",description:mini_pin_text(),width:40,height:42,background:mini_pin_fill(),radius:11){
                        image("mini-pin-symbol",source:"resource:collie/pin",width:24,height:24,position:"center");
                    }
                }else{button("mini-pin",text:mini_pin_text(),action:"mini_pin",min_height:42,padding_x:7,align:"center",size:13,color:"#c5e3ae");}
            }
            if cu_desktop(){
                stack("mini-close",description:mini_close_hint(),action:"mini_close",width:40,height:44,radius:10){
                    image("mini-close-mark",source:"resource:collie/close",width:25,height:25,position:"center");
                }
            }
        }
        column("mini-header-rule",height:1,background:"#303d44");
        if term_open(){use term_screen();}
        else{
            scroll("mini-scroll",weight:1){
                column("mini-body"){
                    if timer{use mini_timer_screen();}
                    else{
                        if h_equal(id,"clock"){use desktop_clock_screen();}
                        else{
                            if h_equal(id,"container"){use cu_box_screen();}
                            else{if h_equal(id,"streams"){use cu_media_screen();}
                            else{use mini_list(h_equal(id,"notes"));}}
                        }
                    }
                }
            }
        }
        if h_equal(id,"container") && !mini_split() && cu_n("box_running"){use chat_composer();}
        if !cu_desktop() && !h_equal(id,"streams"){
            column("mini-footer-rule",height:1,background:"#303d44");
            button("mini-edit",text:"Edit with Collie",action:"mini_edit",min_height:52,align:"center",size:15,color:"#c5e3ae");
        }
    }
}
