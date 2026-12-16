// The native host alone advertises this capability. Starting it always
// requires a button press, even if an existing chat asks for a desktop.
import "model.flex";
fn cu_box_visible(state){
    return cj_int(state,"box_available") && h_equal(cj_text(state,"mini_open"),"container") &&
        h_equal(cj_text(state,"page"),"chat") && !cj_int(state,"thread_id") && !h_len(cj_text(state,"pending_session_id"));
}
fn cu_box_reset(){
    cu_int("box_running",0);cu_int("box_manual",0);cu_int("box_sound_ready",0);cu_int("box_sound",0);cu_int("box_starting",0);cu_set("box_error","");return 0;
}
fn cu_box_event(action,type,key){
    if !cu_box_visible(cu_state) || !h_equal(type,"click"){return cu_command("none");}
    if h_equal(action,"box_start") && h_equal(key,"box-start") && !cu_n("box_running") && !cu_n("box_starting") && !cu_n("busy") && !cu_n("continuation"){
        cu_int("box_starting",1);cu_set("box_error","");return cu_command("box_start");
    }
    if h_equal(action,"box_stop") && h_equal(key,"box-stop"){
        cu_box_reset();return cu_command("box_stop");
    }
    if h_equal(action,"box_sound") && h_equal(key,"box-sound") && cu_n("box_running") && cu_n("box_sound_ready"){return cu_command(action);}
    if h_equal(action,"box_take") && h_equal(key,"box-take") && cu_n("box_running"){
        cu_int("box_manual",1);return cu_command(action);
    }
    if h_equal(action,"box_release") && h_equal(key,"box-release") && cu_n("box_manual"){
        cu_int("box_manual",0);return cu_command(action);
    }
    if h_equal(action,"box_example") && h_equal(key,"box-example") && cu_n("box_running") && !cu_n("busy") && !h_len(cu_s("draft")){
        cu_set("draft","Open Firefox in this container and go to YouTube. Stay signed out.");
        let command=cu_command("focus");j_set(command,"key",j_string("composer-draft"));return command;
    }
    return cu_command("none");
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
fn cu_box_take_label(){if cu_n("busy") && mini_panel_width()>440{return "Stop and take control";}return "Take control";}
fn cu_box_owner(){
    if mini_panel_width()<430{return "Live";}
    if cu_n("box_manual"){return "You have control";}
    return "Live · Linux";
}
view cu_box_screen(){
    column("box-content",padding:16,gap:14){
        if cu_n("box_running"){
            image("media-surface",source:"resource:collie/stream/container",description:"Live Linux container desktop",height:cu_media_height(),width:-1,background:"#080f13");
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
            if cu_n("box_manual"){
                text("box-guide",text:"Click inside the desktop to type or scroll. Choose Give to Collie when you’re done.",line_height:4,size:16,color:"#dbe4e6");
            }else{
                text("box-guide",text:"Ask Collie to do something in chat, or take control to use your mouse and keyboard.",line_height:4,size:16,color:"#dbe4e6");
            }
            if !cu_n("box_manual") && !cu_n("busy") && !h_len(cu_s("draft")){
                button("box-example",text:"Draft a YouTube request",action:"box_example",align:"center",min_height:46,padding_x:12,radius:12,background:"#23362e",size:15,color:"#c5e3ae");
            }
            text("box-reminder",text:"Closing this panel deletes the desktop. Screenshots shared in chat remain.",size:13,color:"#a5b6bd");
        }else{
            column("box-intro",padding:22,gap:16,background:"#1d2b32",radius:18){
                text("box-heading",text:"A fresh Linux desktop",font:"medium",size:22,color:"#edf2ed");
                text("box-detail",text:"Ask Collie to browse with Firefox, click, type and read the screen. Watch it work here while you chat.",line_height:5,size:17,color:"#dbe4e6");
                text("box-scope",text:"This desktop has internet access and its own files. Screen captures are sent to the model and saved in chat. Avoid entering sensitive information.",line_height:4,size:15,color:"#b6c8ce");
                if cu_n("box_starting"){
                    text("box-wait",text:"Starting desktop…",size:15,color:"#c5e3ae");
                }else{
                    if cu_n("busy") || cu_n("continuation"){
                        text("box-busy",text:"Finish or stop the current reply first.",size:15,color:"#e5d6a1");
                    }else{
                        button("box-start",text:"Start desktop",action:"box_start",align:"center",min_height:48,padding_x:16,radius:14,background:"#bdea9f",color:"#122018",font:"medium",size:16);
                    }
                }
            }
            text("box-expiry",text:"The desktop is deleted when you close this panel, switch chats or reach one hour.",size:13,color:"#a5b6bd");
        }
        if h_len(cu_s("box_error")){text("box-error",text:cu_s("box_error"),size:14,color:"#ffb0ac");}
    }
}
