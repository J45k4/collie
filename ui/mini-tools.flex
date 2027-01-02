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
fn mini_clock_gap(){if mini_full_card(){return 9;}return 4;}
fn mini_clock_link(){if aw_timer_card(){return "Dock here";}return "Open on the right  →";}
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
    row("mini-clock-head",gap:mini_clock_gap(),padding_x:mini_clock_pad()){
        image("mini-clock-icon",source:"resource:drawable/collie_timer",width:24,height:24);
        text("mini-clock-title",text:"Focus Timer",size:cu_body_size(),font:"medium",color:"#edf2ed",weight:1,max_lines:1);
        if !mini_open() && aw_supported(){
            button("timer-detach",text:"Detach",description:"Detach Focus Timer",action:"window_timer",min_height:42,padding_x:6,size:14,color:"#c5e3ae");
        }
        if cu_desktop(){
            row("mini-expand",description:"Expand Focus Timer",action:"mini_expand",min_height:38,padding_x:7,gap:9,radius:10){
                if mini_full_card(){text("mini-expand-text",text:"Expand",size:16,color:"#edf2ed");}
                image("mini-expand-symbol",source:"resource:collie/expand",width:22,height:22);
            }
            stack("mini-hide",description:"Hide timer from chat",action:"mini_pin",width:36,height:38,radius:10){
                image("mini-hide-symbol",source:"resource:collie/close",width:21,height:21,position:"center");
            }
        }else{
            use aw_icon_button("mini-expand","expand","Expand Focus Timer","mini_expand");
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
                text("mini-linked-side",text:mini_clock_link(),size:13,color:"#afbec2");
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
fn mini_card_height(){
    if !cu_desktop(){return 138;}
    let h=(mini_panel_width()-44)/3;
    if aw_full(){return aw_limit(h,0,aw_vertical()-555);}
    return h;
}
fn mini_timer_room(){
    if !aw_attached(){return 0;}
    // Reserve the toolbar and resize handle before sizing the countdown.
    if aw_float(){return aw_height()-53-36;}
    if aw_inline(){return aw_height()-53;}
    if aw_vertical()<680{return aw_vertical()-53;}
    return 0;
}
fn mini_dial(){
    let room=mini_timer_room();
    if room{return aw_limit(room-162,74,200);}
    if cu_desktop() && mini_panel_width()>=448 && cu_n("viewport_height")>=795{return 230;}return 182;
}
fn mini_dial_text(){
    if mini_timer_room(){return mini_dial()/4;}
    if mini_dial()>182{return 50;}return 40;
}
fn mini_timer_spacing(n){if mini_timer_room(){return 8;}return n;}
view mini_timer_modes(){
    let focus=!cj_int(mini_timer(),"break_mode");
    row("timer-modes",padding:3,gap:4,radius:17,background:"#202c33",border_width:1,border_color:"#34444e"){
        button("timer-focus",action:"mini_focus",text:mini_duration_label(),min_height:42,weight:1,align:"center",size:15,font:"medium",color:mini_tone(focus),background:mini_fill(focus),radius:12);
        button("timer-break",action:"mini_break",text:"Break · 5 min",min_height:42,weight:1,align:"center",size:15,font:"medium",color:mini_tone(!focus),background:mini_fill(!focus),radius:12);
    }
}
view mini_timer_screen(){
    let room=mini_timer_room();let short=room && room<208;
    column("timer-main",gap:mini_timer_spacing(24),padding:mini_timer_spacing(22)){
        if !room{image("timer-landscape",source:"resource:drawable/collie_lake",height:mini_card_height(),radius:13);}
        if !short{use mini_timer_modes();}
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
        if short{use mini_timer_modes();}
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
    if aw_native(){return cu_s("window_title");}
    if h_equal(id,"container") && mini_panel_width()<416 && (cu_n("box_running") || cu_n("box_starting")){return "Desktop";}
    return cj_text(mini_entry(id),"title");
}
fn mini_close_hint(){if term_open(){return "Hide Terminal and keep shells running";}return "Back to chat";}
view mini_exit(icon){
    button("mini-close",text:icon,description:"Back to chat",action:"mini_close",align:"center",width:38,height:44,size:23,color:"#edf2ed");
}
// The same keyed subtree lives in the timeline, the side panel or the top
// layer. The native adapters keep focus, playback and web content alive.
fn aw_display_width(){
    if aw_attached(){return mini_panel_width();}
    if term_open(){return term_width();}
    if !cu_desktop(){return aw_space();}
    return mini_panel_width();
}
fn aw_round(){if aw_inline() || aw_float(){return 18;}return 0;}
fn aw_line(){if aw_float(){return 1;}return 0;}
fn aw_header_size(){if aw_display_width()<420{return 15;}return 17;}
fn aw_padding(regular,compact){if aw_display_width()<330{return compact;}return regular;}
fn aw_title_action(){if aw_float(){return "window_drag";}return "";}
fn aw_title(id){
    let label=mini_header_title(id);
    if aw_float(){return m_cat("⋮⋮  ",label);}
    return label;
}
fn aw_title_hint(id){
    let label=mini_header_title(id);if aw_float(){return m_cat("Move window · ",label);}return label;
}
fn aw_status(){if aw_float(){return "Floating";}return "Expanded";}
fn aw_expand_label(){if aw_float(){return "Dock";}return "In chat";}
view aw_attachment(){
    column("window-message"){
    if aw_shortcut(){
        row("browser-shortcut",padding_x:14,gap:11,min_height:54,radius:18,background:"#1c282e",action:"window_restore",description:m_cat("Show browser · ",cu_s("browser_shortcut"))){
            image("browser-shortcut-icon",source:"resource:drawable/collie_browser",width:22,height:22);
            text("browser-shortcut-title",text:cu_s("browser_shortcut"),size:15,font:"medium",max_lines:1,weight:1,color:"#f3f5f6");
            text("browser-shortcut-open",text:"Show",size:14,color:"#c5e3ae");
        }
    }else{if aw_inline(){use mini_screen();}
    else{
        row("window-receipt",gap:10,padding_x:14,padding_y:6,radius:14,background:"#19252b"){
            text("window-receipt-title",text:mini_header_title(cu_s("mini_open")),size:15,font:"medium",max_lines:1,weight:1,color:"#e4ece9");
            text("window-receipt-state",text:aw_status(),size:13,color:"#9db0b4");
            button("window-return",text:"Dock here",description:"Return app to this message",action:"window_dock",size:14,min_height:42,padding_x:6,color:"#c5e3ae");
        }
    }}
    }
}
fn aw_icon(name){
    if cu_desktop(){return m_cat("resource:collie/",name);}
    return m_cat("resource:drawable/collie_",name);
}
fn aw_fill(name){if h_equal(name,"pin"){return mini_pin_fill();}return "#00000000";}
fn aw_icon_height(name){if h_equal(name,"resize"){return 36;}return 44;}
view aw_icon_button(key,name,hint,action){
    stack(key,width:40,height:aw_icon_height(name),action:action,description:hint,background:aw_fill(name),radius:10){
        image(cu_key(key,"-symbol"),source:aw_icon(name),width:22,height:22,position:"center");
    }
}
view aw_controls(){
    row("window-actions",width:-2){
        if !aw_inline(){
            button("window-dock",text:aw_expand_label(),action:"window_dock",description:"Dock in chat",align:"center",padding_x:7,min_height:44,color:"#c5e3ae",size:14);
        }
        if !aw_float(){
            button("window-detach",text:"Detach",description:"Detach",action:"window_detach",align:"center",padding_x:8,min_height:44,radius:12,color:"#c5e3ae",size:14);
        }
        if aw_inline() || aw_float(){
            if h_equal(cu_s("window_host"),"preview"){
                button("window-expand",text:"View",action:"window_expand",description:"Expand window",padding_x:8,min_height:44,align:"center",size:14,color:"#dfebe6");
            }else{use aw_icon_button("window-expand","expand","Expand window","window_expand");}
        }
        if aw_browser(){
            button("window-hide",text:"×",description:"Hide browser",action:"window_hide",align:"center",width:44,height:44,size:24,color:"#dfebe6");
        }
    }
}
view mini_screen(){
    let id=cu_s("mini_open");let timer=h_equal(id,"pomodoro");
    column("mini-panel",height:aw_height(),width:aw_width(),action:"window_surface",radius:aw_round(),border_width:aw_line(),border_color:"#50645d",background:"#172127",hidden:cu_chat_hidden()){
        row("mini-header",padding_x:aw_padding(10,6),padding_y:4,gap:3){
            if !cu_desktop() && !aw_native() && !aw_attached(){use mini_exit("←");}
            if cu_desktop() && aw_display_width()>=448 && !aw_float(){
                if term_open(){use term_icon("mini-icon");}
                else{if h_equal(id,"android"){use cu_phone_icon("mini-icon");}
                else{if h_equal(id,"container"){use cu_box_icon("mini-icon");}
                else{if h_equal(id,"streams"){use cu_media_icon("mini-icon");}
                else{image("mini-icon",source:mini_icon_source(id),width:27,height:27);}}}}
            }
            text("mini-title",text:aw_title(id),description:aw_title_hint(id),action:aw_title_action(),min_height:44,padding_x:aw_padding(5,3),weight:1,size:aw_header_size(),font:"medium",color:"#edf2ed",max_lines:1);
            if aw_supported(){use aw_controls();}
            if term_open(){
                button("terminal-new",action:"terminal_new",text:"＋ New",description:"Start a new shell in the current project",align:"center",min_height:38,padding_x:7,color:"#c5e3ae",background:"#23372c",radius:10,size:14);
            }
            if (h_equal(id,"container") || h_equal(id,"android")) && (cu_n("box_running") || cu_n("box_starting")){
                button("box-stop",action:"box_stop",text:cu_box_stop_label(),description:cu_box_stop_hint(),align:"center",min_height:46,padding_x:7,color:"#ffbab4",background:"#32272b",radius:12,size:14);
            }
            if h_equal(id,"streams") && (cu_n("media_video") || cu_n("media_audio")){
                button("media-stop",action:"media_stop",text:"Stop",description:"Stop playback",align:"center",min_height:48,padding_x:aw_padding(15,9),color:"#ffbab4",background:"#32272b",radius:12,size:14);
            }
            if timer{use aw_icon_button("mini-pin","pin",mini_pin_text(),"mini_pin");}
            if cu_desktop(){use aw_icon_button("mini-close","close",mini_close_hint(),"mini_close");}
            else{if aw_attached() && !aw_native(){use mini_exit("×");}}
        }
        column("mini-header-rule",height:1,background:"#303d44");
        if aw_native(){stack("window-content",weight:1);}
        if term_open(){use term_screen();}
        if !aw_native() && !term_open(){
            scroll("mini-scroll",weight:1){
                column("mini-body"){
                    if timer{use mini_timer_screen();}
                    else{
                        if h_equal(id,"clock"){use desktop_clock_screen();}
                        else{
                            if h_equal(id,"container") || h_equal(id,"android"){use cu_box_screen();}
                            else{if h_equal(id,"streams"){use cu_media_screen();}
                            else{use mini_list(h_equal(id,"notes"));}}
                        }
                    }
                }
            }
        }
        if (h_equal(id,"container") || h_equal(id,"android")) && !aw_attached() && !mini_split() && cu_n("box_running"){use chat_composer();}
        if !cu_desktop() && !aw_native() && !h_equal(id,"streams") && !aw_attached(){
            column("mini-footer-rule",height:1,background:"#303d44");
            button("mini-edit",text:"Edit with Collie",action:"mini_edit",min_height:52,align:"center",size:15,color:"#c5e3ae");
        }
        if aw_float(){
            row("window-foot",padding_x:10){
                column("window-foot-space",weight:1);
                use aw_icon_button("window-resize","resize","Resize window","window_resize");
            }
        }
    }
}
