// The native host advertises this capability. Only explicit controls can
// connect Android, select private storage, or hand back a manual session.
import "model.flex";
fn cu_box_visible(state){
    let app=cj_text(state,"mini_open");
    let selected=(cj_int(state,"box_available") && h_equal(app,"container")) ||
        (h_len(cj_text(state,"phone_serial")) && h_equal(app,"android"));
    return selected &&
        h_equal(cj_text(state,"page"),"chat") && !cj_int(state,"thread_id") && !h_len(cj_text(state,"pending_session_id"));
}
fn cu_box_reset(){
    cu_int("box_slot",0);cu_int("box_generation",0);j_set(cu_state,"box_slots",j_array());
    cu_int("phone_device",0);cu_int("box_profile",0);cu_int("box_forget",0);
    cu_int("box_running",0);cu_int("box_manual",0);cu_int("box_sound_ready",0);cu_int("box_sound",0);cu_int("box_starting",0);cu_set("box_error","");return 0;
}
fn cu_box_selection(){if cu_n("box_selected")==2{return 2;}return 1;}
fn cu_box_label(id){if id==2{return "Work";}return "Personal";}
fn cu_box_ready(){return !cu_n("box_running") && !cu_n("box_starting") && !cu_n("busy") && !cu_n("continuation");}
fn cu_box_multi(){return j_count(cu_a("box_slots"))>1;}
fn cu_box_free(){
    if cu_box_phone() || !cu_n("box_running") || cu_n("busy") || cu_n("continuation") || cu_n("box_starting"){return 0;}
    let slots=cu_a("box_slots");let n=1;
    if !j_count(slots){return 0;}
    while n<=3{
        let i=0;while i<j_count(slots) && cj_int(j_at(slots,i),"slot")!=n{i=i+1;}
        if i==j_count(slots){return n;}n=n+1;
    }
    return 0;
}
fn cu_box_used(profile){
    let slots=cu_a("box_slots");let i=0;
    while i<j_count(slots){if cj_int(j_at(slots,i),"profile")==profile{return 1;}i=i+1;}return 0;
}
fn cu_box_switch(key){
    let slots=cu_a("box_slots");let i=0;
    while i<j_count(slots){
        let item=j_at(slots,i);let n=cj_int(item,"slot");i=i+1;
        if h_equal(key,cu_k("box-tab-",n)) && cu_n("box_slot")!=n{
            let command=cu_command("box_select");j_set(command,"slot",j_int(n));j_set(command,"generation",j_need(item,"generation"));
            return command;
        }
    }
    return cu_command("none");
}
fn cu_box_add(key){
    let n=cu_box_free();let profile=0;
    if !n{return cu_command("none");}
    while profile<=2{
        if h_equal(key,cu_k("box-add-",profile)) && (!profile || !cu_box_used(profile)){
            let command=cu_command("box_start");j_set(command,"slot",j_int(n));j_set(command,"profile",j_int(profile));
            cu_int("box_starting",1);cu_set("box_error","");return command;
        }
        profile=profile+1;
    }
    return cu_command("none");
}
fn cu_box_event(action,type,key){
    if !cu_box_visible(cu_state) || !h_equal(type,"click"){return cu_command("none");}
    if h_equal(action,"box_switch") && cu_box_multi(){return cu_box_switch(key);}
    if h_equal(action,"box_add"){return cu_box_add(key);}
    let profile=cu_box_selection();
    if !cu_box_phone() && cu_box_ready(){
        if h_equal(action,"box_select") && (h_equal(key,"box-personal") || h_equal(key,"box-work")){
            cu_int("box_selected",1+h_equal(key,"box-work"));cu_int("box_forget",0);
            cu_set("box_error","");return cu_command("none");
        }
        if h_equal(action,"box_keep") && h_equal(key,"box-keep"){cu_int("box_forget",0);return cu_command("none");}
        if cu_n("box_profiles")&profile{
            if h_equal(action,"box_forget") && h_equal(key,"box-forget"){cu_int("box_forget",profile);return cu_command("none");}
            if h_equal(action,"box_remove") && h_equal(key,"box-remove") && cu_n("box_forget")==profile{
                cu_int("box_forget",0);cu_set("box_error","");
                let remove=cu_command("box_remove");j_set(remove,"profile",j_int(profile));return remove;
            }
        }
    }
    let device=cu_box_phone() && h_equal(key,"box-start-device");
    let saved=!cu_box_phone() && h_equal(key,"box-open");
    if h_equal(action,"box_start") && (saved || device || h_equal(key,"box-start")) && cu_box_ready() && !cu_n("box_forget"){
        cu_int("box_starting",1);cu_set("box_error","");
        let start=cu_command("box_start");if device{j_set(start,"device",j_bool(1));}
        if saved{j_set(start,"profile",j_int(profile));}
        return start;
    }
    if h_equal(action,"box_nav") && cu_box_phone() && cu_n("phone_device") && cu_n("box_running") && cu_n("box_manual"){
        let nav=0;
        if h_equal(key,"phone-home"){nav=1;}if h_equal(key,"phone-back"){nav=2;}
        if h_equal(key,"phone-recents"){nav=3;}if h_equal(key,"phone-alerts"){nav=4;}
        if h_equal(key,"phone-quick"){nav=5;}
        if nav{
            let cmd=cu_command("box_input");j_set(cmd,"op",j_int(7));j_set(cmd,"a",j_int(nav));return cmd;
        }
    }
    if h_equal(action,"box_stop") && h_equal(key,"box-stop"){
        if cu_box_multi(){return cu_command("box_close");}
        cu_box_reset();return cu_command("box_stop");
    }
    if h_equal(action,"box_sound") && h_equal(key,"box-sound") && cu_n("box_running") && cu_n("box_sound_ready"){return cu_command(action);}
    if h_equal(action,"box_take") && h_equal(key,"box-take") && cu_n("box_running"){
        cu_int("box_manual",1);return cu_command(action);
    }
    if h_equal(action,"box_release") && h_equal(key,"box-release") && cu_n("box_manual"){
        if cu_n("box_profile") && (cu_n("busy") || cu_n("continuation")){
            cu_set("box_error","Finish or stop the current reply before sharing Firefox.");return cu_command("none");
        }
        cu_int("box_manual",0);return cu_command(action);
    }
    if !cu_box_phone() && !cu_n("box_profile") && h_equal(action,"box_example") && h_equal(key,"box-example") && cu_n("box_running") && !cu_n("busy") && !h_len(cu_s("draft")){
        cu_set("draft","Open Firefox in this container and go to YouTube. Stay signed out.");
        let command=cu_command("focus");j_set(command,"key",j_string("composer-draft"));return command;
    }
    return cu_command("none");
}
fn cu_box_phone(){return h_equal(cu_s("mini_open"),"android");}
fn cu_box_stop_label(){if cu_box_multi(){return "Stop tab";}return "Stop";}
fn cu_box_stop_hint(){
    if cu_box_multi(){return cu_k("Stop only browser ",cu_n("box_slot"));}
    if cu_box_phone(){return "Disconnect from Android";}
    if cu_n("box_profile"){return "Stop the desktop and keep this Firefox profile";}
    return "Stop and delete the guest desktop";
}
fn cu_phone_height(){
    let h=cu_n("viewport_height")-218;if aw_inline() || aw_float(){h=aw_height()-176;}else if !mini_split() && !aw_full(){h=h-90;}
    if cu_n("phone_device") && cu_n("box_manual"){h=h-48;}
    let max=(mini_panel_width()-32)*16/9;if max>960{max=960;}
    if h>max{h=max;}if h<200{h=200;}return h;
}
view cu_phone_icon(name){
    column(name,width:18,height:26,radius:5,border_width:2,border_color:"#b7dfa8",padding:4){
        column(cu_key(name,"-blank"),weight:1);
        column(cu_key(name,"-home"),height:2,radius:1,background:"#b7dfa8");
    }
}
view cu_box_icon(name){
    column(name,width:24,gap:2,align:"center"){
        column(cu_key(name,"-display"),height:16,width:24,radius:3,border_width:2,border_color:"#b7dfa8");
        row(cu_key(name,"-base"),align:"center"){
            column(cu_key(name,"-stand"),height:2,width:11,radius:1,background:"#b7dfa8");
        }
    }
}
fn cu_box_sound_label(){if cu_n("box_sound"){return "Mute";}return "Sound";}
fn cu_box_take_label(){if !cu_box_multi() && cu_n("busy") && mini_panel_width()>440{return "Stop and take control";}return "Take control";}
fn cu_box_owner(){
    if mini_panel_width()<430{
        if cu_n("box_manual"){return "Manual";}
        if cu_box_phone() && cu_n("phone_device"){return "Device";}
        return "Live";
    }
    if cu_n("box_manual"){return "You have control";}
    if cu_box_phone() && cu_n("phone_device"){return "Live · Device";}
    if cu_box_phone(){return "Live · Android";}
    return "Live · Linux";
}
fn cu_phone_description(){if cu_n("phone_device"){return "Full Android screen";}return "Live shared Android app";}
view cu_phone_button(key,title){
    button(key,text:title,action:"box_nav",weight:1,min_height:44,align:"center",radius:12,size:14,color:"#e5efeb",background:"#24323a");
}
view cu_phone_navigation(){
    row("phone-navigation",gap:6){
        use cu_phone_button("phone-back","Back");
        use cu_phone_button("phone-home","Home");
        use cu_phone_button("phone-recents","Recents");
        if mini_panel_width()>=480{
            use cu_phone_button("phone-alerts","Alerts");
            button("phone-quick",text:"Quick settings",action:"box_nav",width:118,min_height:44,align:"center",radius:12,size:14,color:"#e5efeb",background:"#24323a");
        }
    }
}
fn cu_box_tab_name(row){
    let n=cj_int(row,"slot");let profile=cj_int(row,"profile");
    if profile{return m_cat(m_cat(m_int(n)," · "),cu_box_label(profile));}
    return m_cat("Browser ",m_int(n));
}
fn cu_box_tab_description(row){
    let label=cu_box_tab_name(row);
    if cj_int(row,"manual"){return m_cat(label,", you have control");}
    return m_cat(label,", shared with Collie");
}
fn cu_box_guide(){
    let manual=cu_n("box_manual");
    if cu_box_phone(){
        if cu_n("phone_device"){
            if manual{return "Click, drag, scroll or type. Chat control is paused.";}
            return "Your whole screen is shared. Ask Collie to open an app or take control to use it yourself.";
        }
        if manual{return "Click a control or type into a focused field. New screenshots and actions from chat are paused.";}
        return "Ask Collie to use this app in chat. You can stop sharing on either device.";
    }
    if cu_n("box_profile"){
        if manual{return "Click inside Firefox to sign in. Collie can’t see or control this screen until you hand it over.";}
        return "Ask Collie to use this profile in chat. Take control before entering a password or verification code.";
    }
    if manual{return "Click inside the desktop to type or scroll. Choose Give to Collie when you’re done.";}
    return "Ask Collie to do something in chat, or take control to use your mouse and keyboard.";
}
fn cu_box_reminder(){
    if cu_n("box_profile"){
        if cu_n("box_manual"){return "Giving control lets Collie use signed-in sites. Close sensitive pages first. Screenshots can be sent to the model and saved in chat.";}
        return "Stopping ends access. Firefox keeps this profile’s history and saved sign-ins.";
    }
    return "Closing this panel stops all browsers and clears guest data. Screenshots shared in chat remain.";
}
view cu_box_screen(){
    column("box-content",padding:16,gap:14){
        if cu_n("box_running"){
            if cu_box_phone(){
                image("media-surface",source:"resource:collie/stream/android",description:cu_phone_description(),height:cu_phone_height(),width:-1,background:"#10171b");
            }else{
                if cu_box_multi(){
                    row("box-tabs",gap:4,padding:4,radius:14,background:"#101b22"){
                        each tab in cu_items(cu_a("box_slots")){
                            let slot=cj_int(tab,"slot");
                            use cu_box_choice(cu_k("box-tab-",slot),cu_box_tab_name(tab),"box_switch",cu_box_tab_description(tab),slot==cu_n("box_slot"));
                        }
                    }
                }
                image("media-surface",source:"resource:collie/stream/container",description:"Live Linux container desktop",height:cu_media_height(),width:-1,background:"#080f13");
            }
            row("box-status",gap:8){
                column("box-dot",width:8,height:8,background:"#b7dfa8",radius:4);
                text("box-live",text:cu_box_owner(),size:15,color:"#c5e3ae",font:"medium");
                column("box-space",weight:1);
                if cu_n("box_sound_ready"){
                    button("box-sound",text:cu_box_sound_label(),action:"box_sound",description:"Toggle container audio playback",min_height:44,align:"center",padding_x:10,size:14,color:cu_media_ink(cu_n("box_sound")),background:cu_media_bg(cu_n("box_sound")),radius:12);
                }
                if cu_n("box_manual"){
                    button("box-release",text:"Give to Collie",action:"box_release",min_height:44,align:"center",padding_x:13,size:15,font:"medium",color:"#122018",background:"#bdea9f",radius:12);
                }else{
                    row("box-take",action:"box_take",description:cu_box_take_label(),min_height:44,align:"center",gap:8,padding_x:14,background:"#bdea9f",radius:12){
                        if mini_panel_width()>=410{image("box-pointer",source:"resource:collie/pointer",width:21,height:21);}
                        text("box-take-label",text:cu_box_take_label(),size:15,font:"medium",color:"#122018");
                    }
                }
            }
            if cu_box_phone() && cu_n("phone_device") && cu_n("box_manual"){use cu_phone_navigation();}
            if cu_n("box_profile"){
                text("box-identity",text:m_cat(cu_box_label(cu_n("box_profile"))," · Sign-ins saved on this computer"),size:15,font:"medium",color:"#c5e3ae");
            }
            text("box-guide",text:cu_box_guide(),line_height:4,size:15,color:"#dbe4e6");
            if !cu_box_phone(){
                if !cu_n("box_profile") && !cu_n("box_manual") && !cu_n("busy") && !h_len(cu_s("draft")) && !cu_box_multi(){
                    button("box-example",text:"Draft a YouTube request",action:"box_example",align:"center",min_height:46,padding_x:12,radius:12,background:"#23362e",size:15,color:"#c5e3ae");
                }
                text("box-reminder",text:cu_box_reminder(),line_height:4,size:14,color:"#b6c8ce");
                if cu_box_free(){
                    text("box-new-title",text:"Open another browser",font:"medium",size:14,color:"#dbe4e6");
                    row("box-add",gap:6){
                        use cu_box_choice("box-add-0","Guest","box_add","Open another browser · Guest",-1);
                        if !cu_box_used(1){use cu_box_choice("box-add-1","Personal","box_add","Open another browser · Personal",-1);}
                        if !cu_box_used(2){use cu_box_choice("box-add-2","Work","box_add","Open another browser · Work",-1);}
                    }
                    text("box-privacy",text:"Guest opens with Collie in control. Saved profiles open privately until you share them.",line_height:4,size:13,color:"#a5b6bd");
                }
            }
        }else{
            if cu_box_phone(){
                use cu_phone_intro();
                text("box-expiry",text:"Sharing ends when you close the panel, leave the chat, lock Android or reach 15 minutes.",size:14,color:"#a5b6bd");
            }else{
                use cu_linux_intro();
                text("box-expiry",text:"The desktop closes when you leave this panel, switch chats or reach one hour. Screenshots sent to the model may stay in chat.",line_height:4,size:13,color:"#a5b6bd");
            }
        }
        if h_len(cu_s("box_error")){text("box-error",text:cu_s("box_error"),size:14,color:"#ffb0ac");}
    }
}
view cu_phone_intro(){
    column("phone-intro",padding:20,gap:16,background:"#1d2b32",radius:18){
        text("phone-name",text:cu_s("phone_serial"),font:"medium",size:15,color:"#bdea9f");
        text("phone-title",text:"Connect to Android",font:"medium",size:22,color:"#edf2ed");
        text("phone-instructions",text:"On Android, open Collie’s ⋮ menu. Choose Share an app for one window or Share device to switch apps and control the full screen.",line_height:5,size:16,color:"#dbe4e6");
        text("phone-privacy",text:"Confirm on Android, then choose the matching option here. Screenshots requested by Collie go to the model and stay in chat.",line_height:4,size:15,color:"#b6c8ce");
        if cu_n("box_starting"){text("box-wait",text:"Connecting…",size:15,color:"#c5e3ae");}
        else{
            if cu_n("busy") || cu_n("continuation"){text("box-busy",text:"Finish or stop the current reply first.",size:15,color:"#e5d6a1");}
            else{
                button("box-start",text:"Connect app",action:"box_start",align:"center",min_height:48,padding_x:16,radius:14,background:"#bdea9f",color:"#122018",font:"medium",size:16);
                button("box-start-device",text:"Connect device",action:"box_start",align:"center",min_height:48,padding_x:16,radius:14,background:"#2a4045",color:"#def1e4",font:"medium",size:16);
            }
        }
    }
}
fn cu_box_tab_fill(on){if on<0{return "#25353c";}if on{return "#32493c";}return "#101b22";}
fn cu_box_tab_text(on){if on{return "#c5eeb6";}return "#b6c8ce";}
view cu_box_choice(key,label,action,hint,on){
    button(key,text:label,action:action,description:hint,align:"center",weight:1,min_height:42,radius:12,font:"medium",size:14,background:cu_box_tab_fill(on),color:cu_box_tab_text(on));
}
view cu_box_profiles(){
    let id=cu_box_selection();let name=cu_box_label(id);
    column("box-intro",padding:20,gap:14,background:"#1d2b32",radius:18){
        text("box-heading",text:"Firefox profiles",font:"medium",size:22,color:"#edf2ed");
        text("box-detail",text:"Sign in yourself, then give Collie control when you’re ready. Each profile keeps its own logins and history on this computer.",line_height:4,size:15,color:"#dbe4e6");
        if cu_n("box_starting"){
            text("box-wait",text:"Starting desktop…",size:15,color:"#c5e3ae");
        }else{
            if cu_n("busy") || cu_n("continuation"){
                text("box-busy",text:"Finish or stop the current reply first.",size:15,color:"#e5d6a1");
            }else{
                row("box-profiles",gap:6,background:"#101b22",padding:4,radius:14){
                    use cu_box_choice("box-personal",cu_box_label(1),"box_select",m_cat(cu_box_label(1)," Firefox profile"),id==1);
                    use cu_box_choice("box-work",cu_box_label(2),"box_select",m_cat(cu_box_label(2)," Firefox profile"),id==2);
                }
                if cu_n("box_forget")==id{
                    text("box-confirm",text:m_cat(m_cat("Clear ",name)," on this computer? This removes its cookies, history and site data. Chat screenshots stay."),line_height:4,size:15,color:"#ffcfbf");
                    row("box-choices",gap:8){
                        button("box-keep",text:"Cancel",action:"box_keep",align:"center",weight:1,min_height:46,size:15,color:"#dbe4e6");
                        button("box-remove",text:"Clear data",action:"box_remove",align:"center",weight:1,min_height:46,radius:12,background:"#512d30",size:15,color:"#ffcfbf");
                    }
                }else{
                    button("box-open",text:m_cat("Open ",name),action:"box_start",align:"center",min_height:48,padding_x:12,radius:14,background:"#bdea9f",color:"#122018",font:"medium",size:16);
                    if cu_n("box_profiles")&id{
                        button("box-forget",text:m_cat(m_cat("Clear ",name)," data…"),action:"box_forget",align:"center",min_height:40,size:14,color:"#c2cfd3");
                    }
                }
            }
        }
    }
}
view cu_linux_intro(){
    column("box-desktops",gap:12){
        if cu_n("box_starting") && cu_n("busy"){
            column("box-guest-opening",padding:20,gap:12,background:"#1d2b32",radius:18){
                text("box-heading",text:"Opening guest Firefox…",font:"medium",size:22,color:"#edf2ed");
                text("box-wait",text:"Collie will control this window. Your saved profiles stay private. Stopping clears this guest session.",line_height:4,size:15,color:"#dbe4e6");
            }
        }else{use cu_box_profiles();}
        if cu_box_ready() && !cu_n("box_forget"){
            column("box-guest",padding:12,gap:10){
                text("box-scope",text:"Guest starts with Collie in control. Firefox data disappears when you stop.",line_height:4,size:15,color:"#b6c8ce");
                button("box-start",text:"Start guest desktop",action:"box_start",align:"center",min_height:48,padding_x:12,radius:14,background:"#263a42",color:"#def1e4",font:"medium",size:16);
            }
        }
    }
}
