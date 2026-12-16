// Clock requests originate from the native host's foreground composer or
// final speech result. Rendering a saved card never schedules anything.
import "components.flex";
fn cu_alarm(){return cj_get(cu_state,"clock_alarm");}
fn cu_alarm_visible(lane){
    return !cu_desktop() && cj_int(cu_alarm(),"id") && cj_int(cu_alarm(),"thread")==lane;
}
fn cu_alarm_command(action,id){
    let out=cu_command(action);
    if h_equal(action,"clock_voice"){j_set(out,"thread",j_int(cu_thread()));return out;}
    if h_equal(action,"clock_new"){
        cu_set("page","chat");j_set(out,"thread",j_int(cu_thread()));
    }else{
        if !cu_alarm_visible(cu_thread()) || id!=cj_int(cu_alarm(),"id"){return cu_command("none");}
        j_set(out,"id",j_int(id));
    }
    return out;
}
fn cu_clock_title(timer){if timer{return "Timer";}return "Alarm";}
fn cu_clock_icon(timer){if timer{return "resource:drawable/collie_timer";}return "resource:drawable/collie_alarm";}
fn cu_clock_dismiss(timer){if timer{return "Dismiss timer card";}return "Dismiss alarm card";}
fn cu_clock_button(timer){if timer{return "Start timer";}return "Set alarm";}
view cu_alarm_card(){
    let alarm=cu_alarm();let timer=cj_int(alarm,"timer");let id=cj_int(alarm,"id");let issue=cj_text(alarm,"issue");
    column("alarm-entry",gap:12){
        if h_len(cj_text(alarm,"request")){
            row("alarm-request-row",align:"end"){
                text("alarm-request",text:cj_text(alarm,"request"),width:-2,size:16,padding_x:15,padding_y:10,color:"#edf2ed",background:"#324c36",radius:16);
            }
        }
        use cu_assistant("alarm");
        column("alarm-card",background:"#192329",border_color:"#3d4d55",border_width:1,radius:18,padding:15,gap:12){
            row("alarm-head",gap:10){
                image("alarm-icon",source:cu_clock_icon(timer),width:23,height:23);
                text("alarm-title",text:cu_clock_title(timer),size:18,font:"medium",color:"#edf2ed",weight:1);
                button("clock_close",text:"×",description:cu_clock_dismiss(timer),action:"clock_close",action_id:id,width:40,height:40,align:"center",size:22,color:"#afbec2");
            }
            row("alarm-summary",gap:8){
                column("alarm-schedule",weight:1,gap:2){
                    text("alarm-time",text:cj_text(alarm,"time"),size:40,font:"medium",color:"#edf2ed");
                    text("alarm-day",text:cj_text(alarm,"day"),size:14,color:"#b9c9cd");
                }
                image("alarm-landscape",source:"resource:drawable/collie_lake",width:114,height:74,radius:12);
            }
            column("alarm-divider",height:1,background:"#37474e");
            text("alarm-device",text:"This phone · Clock",size:14,color:"#ccd7da");
            if h_len(issue){text("alarm-warning",text:issue,size:14,color:"#f3cb9b");}
            row("alarm-controls",gap:10){
                if cj_int(alarm,"sent"){
                    text("alarm-sent",text:"Sent to Clock",size:15,font:"medium",color:"#c5e3ae",weight:1);
                }
                if !cj_int(alarm,"sent") && !timer{
                    button("clock_edit",text:"Edit",description:"Edit alarm time",action:"clock_edit",action_id:id,min_height:46,weight:1,align:"center",size:15,radius:12,background:"#26323a",color:"#edf2ed");
                }
                if cj_int(alarm,"sent") || h_len(issue){
                    button("clock_show",text:"Open Clock",action:"clock_show",action_id:id,min_height:46,weight:1,align:"center",size:15,radius:12,background:"#26323a",color:"#c5e3ae");
                }else{
                    button("clock_set",text:cu_clock_button(timer),action:"clock_set",action_id:id,min_height:46,weight:1,align:"center",size:15,radius:12,background:"#c5e3ae",color:"#10151a");
                }
            }
        }
        if cj_int(alarm,"sent"){text("alarm-check",text:"Manage it in your Clock app.",color:"#a4b2b5",size:14);}
    }
}
