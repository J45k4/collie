import "mini-model.flex";
import "components.flex";

fn desktop_clock_latest(){
    if !cu_desktop() || !cu_single_chat() || cu_session_loading() || cu_n("clock_hidden") || cu_thread_open(){return 0;}
    let clocks=cu_a("clocks");let i=0;
    while i<j_count(clocks){let item=j_at(clocks,i);if cj_int(item,"fired"){return item;}i=i+1;}
    if !j_count(clocks){return 0;}return j_at(clocks,0);
}
fn desktop_clock_event(action,id,type,value){
    if h_equal(action,"desktop_clock_show"){return mini_launch("clock");}
    if h_equal(action,"desktop_clock_hide"){cu_int("clock_hidden",1);return cu_command("none");}
    if h_equal(action,"desktop_clock_remove"){
        let command=cu_command("remove_clock");j_set(command,"id",j_int(id));return command;
    }
    if !h_equal(cu_s("mini_open"),"clock"){return cu_command("none");}
    if h_equal(action,"desktop_clock_draft"){
        if !value || j_kind(value)!=2{return c_error("Enter an alarm time or timer length.");}
        cu_set("clock_draft",cu_clip(j_value(value),160));
        if !h_equal(type,"submit"){return cu_command("none");}
    }
    let text=h_trim(cu_s("clock_draft"));if !h_len(text){return cu_command("none");}
    let command=clock_command(text);
    if !command{command=clock_command(m_cat("/timer ",text));}
    if !command{command=clock_command(m_cat("/alarm ",text));}
    if !command || !h_equal(cj_text(command,"kind"),"set_clock"){
        cu_notice("Use a time like 07:30 or a duration like 15 minutes.");return cu_command("none");
    }
    cu_set("clock_draft","");j_set(command,"text",j_string(""));return command;
}
fn desktop_clock_label(item){
    if cj_int(item,"seconds"){
        if cj_int(item,"fired"){return "Timer finished";}
        return "Timer";
    }
    if cj_int(item,"fired"){return "Alarm due";}return "Alarm";
}
fn desktop_clock_cancel(item){if cj_int(item,"fired"){return "Dismiss";}return "Cancel";}
fn desktop_clock_time(item){
    if !cj_int(item,"seconds"){return cj_text(item,"date");}
    let left=(cj_int(item,"due")-cu_n("now_ms")+999)/1000;if left<0 || cj_int(item,"fired"){left=0;}
    let result=m_cat(mini_pad(left/60%60),m_cat(":",mini_pad(left%60)));
    if left>=3600{return m_cat(m_int(left/3600),m_cat(":",result));}return result;
}
fn desktop_clock_color(item){if cj_int(item,"fired"){return "#ffd287";}return "#c5e3ae";}
view desktop_clock_row(key,item){
    let timer=cj_int(item,"seconds");let id=cj_int(item,"id");
    row(key,gap:12){
        image(cu_key(key,"-icon"),source:cu_clock_icon(timer),width:23,height:23);
        column(cu_key(key,"-details"),gap:4,weight:1){
            text(cu_key(key,"-title"),text:desktop_clock_label(item),size:15,font:"medium",color:desktop_clock_color(item));
            text(cu_key(key,"-time"),text:desktop_clock_time(item),size:19,font:"medium",color:"#edf2ed");
        }
        button(cu_key(key,"-remove"),text:desktop_clock_cancel(item),action:"desktop_clock_remove",action_id:id,min_height:42,padding_x:13,align:"center",radius:12,size:14,color:"#edf2ed",background:"#28353c");
    }
}
view desktop_clock_card(item){
    column("clock-inline",gap:10){
        if h_len(cj_text(item,"request")) && h_equal(cj_text(item,"session"),cu_s("session_id")){
            use cu_tool_request("clock-request",cj_text(item,"request"));
            use cu_assistant("clock");
        }
        if mini_split() && h_equal(cu_s("mini_open"),"clock"){
            row("clock-linked",gap:10,action:"mini_inline",description:"Return clock to chat",padding:14,background:"#192329",radius:13,border_width:1,border_color:"#3d4d55"){
                image("clock-linked-icon",source:cu_clock_icon(cj_int(item,"seconds")),width:23,height:23);
                text("clock-linked-title",text:desktop_clock_label(item),size:16,font:"medium",weight:1,color:desktop_clock_color(item));
                text("clock-linked-side",text:"Open on the right  →",size:13,color:"#afbec2");
            }
        }else{
            column("clock-card",background:"#192329",border_color:"#3d4d55",border_width:1,radius:16,padding:15,gap:12){
                use desktop_clock_row("clock-current",item);
                column("clock-divider",height:1,background:"#37474e");
                row("clock-footer",gap:10){
                    text("clock-hint",text:"Keep Collie running for alerts.",weight:1,size:13,color:"#afbec2");
                    button("clock-show",text:"All clocks",description:"Open alarms and timers",action:"desktop_clock_show",padding_x:5,min_height:36,align:"center",size:14,color:"#c5e3ae");
                    stack("clock-hide",description:"Hide clock card",action:"desktop_clock_hide",width:36,height:36,radius:10){
                        image("clock-hide-icon",source:"resource:collie/close",width:21,height:21,position:"center");
                    }
                }
            }
        }
    }
}
view desktop_clock_screen(){
    let rows=cu_a("clocks");
    column("clocks",padding:22,gap:18){
        image("clock-lake",source:"resource:drawable/collie_lake",height:mini_card_height(),radius:13);
        text("clocks-intro",text:"Set an alarm in local time or start a countdown. Keep Collie running for alerts.",size:16,line_height:5,color:"#ccd7da");
        row("clock-add-row",gap:8){
            input("clock-input",text:"07:30 or 15 minutes",description:"Time or duration",action:"desktop_clock_draft",value:cu_s("clock_draft"),single_line:1,weight:1,min_height:46,padding:12,size:16,background:"#1f2c33",border_width:1,border_color:"#3c4c56",focus_within:1,focus_border_color:"#8eaf88",radius:13,color:"#edf2ed",hint_color:"#aab9be");
            button("clock-add",text:"Set",action:"desktop_clock_add",min_height:46,padding_x:18,align:"center",font:"medium",size:16,background:"#bdea9f",color:"#10151a",radius:13);
        }
        if !j_count(rows){text("clocks-empty",text:"No alarms or timers",size:14,color:"#afbec2",align:"center",padding_y:14);}
        each i in cu_indices(rows,0,32){
            column(cu_k("clock-row-",i),gap:14){
                use desktop_clock_row(cu_k("clock-list-",i),j_at(rows,i));
                column(cu_k("clock-rule-",i),height:1,background:"#33434b");
            }
        }
    }
}
