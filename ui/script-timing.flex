import "model.flex";
import "../lib/script-timing.flex";

fn cu_script_mode(){let mode=cu_s("script_mode");if !timing_action(mode){return "auto";}return mode;}
fn cu_script_selected(mode){if h_equal(mode,cu_script_mode()){return "#354b3a";}return "#242d34";}
fn cu_script_text(){
    if cu_n("script_editing"){return cu_s("script_draft");}
    let ms=cu_n("script_ms");if !ms{ms=5000;}
    if ms%1000{return m_cat(m_int(ms),"ms");}return m_cat(m_int(ms/1000),"s");
}
fn cu_script_detail(){
    let mode=cu_script_mode();
    if h_equal(mode,"agent"){return "Astra reviews output at each interval. Each review uses a model request. Unclear answers pause the script.";}
    if h_equal(mode,"stop"){return "End the script and the reply at the limit. Work already done stays in place.";}
    if h_equal(mode,"pause"){return "Save the script at the limit. You can resume it or stop it in the chat.";}
    return "Astra can choose the interval and action for each script. Without a choice, Collie pauses after 30 seconds.";
}
view script_mode_button(key,label,mode,id){
    button(key,text:label,action:"script_mode",action_id:id,min_height:42,weight:1,size:13,font:"medium",align:"center",radius:9,color:"#d0e7c7",background:cu_script_selected(mode));
}
view script_timing_settings(){
    column("script-settings",padding:18,gap:12,background:"#191f25",radius:12){
        text("script-title",text:"Script timing",size:16,font:"medium",color:"#edf2ed");
        text("script-about",text:"Choose what happens when a script reaches its time limit in this chat.",size:13,color:"#a4b2b5");
        if cu_n("busy"){text("script-pending",text:"A running script picks up changes at its next checkpoint.",size:13,color:"#c5e3ae");}
        row("script-choices",gap:6){
            use script_mode_button("script-auto","Per script","auto",0);
            use script_mode_button("script-pause","Pause","pause",1);
            use script_mode_button("script-stop","Stop","stop",2);
            use script_mode_button("script-agent","Ask Astra","agent",3);
        }
        if !h_equal(cu_script_mode(),"auto"){
            row("script-interval",gap:10){
                text("script-interval-label",text:"After",size:14,color:"#edf2ed");
                input("script-time",action:"script_time",text:"5s",description:"Script time in seconds or milliseconds",value:cu_script_text(),max_bytes:12,single_line:1,ime:"done",size:15,min_height:42,padding:10,weight:1,radius:8,color:"#edf2ed",background:"#10151a");
                button("script-apply",text:"Apply",action:"script_apply",enabled:cu_n("script_editing"),size:13,min_height:42,padding_x:15,background:"#354b3a",color:"#d0e7c7",radius:9);
            }
            text("script-range",text:"Use 250ms to 300s. An active device call can finish before the timer takes effect.",size:12,color:"#a4b2b5");
        }
        text("script-help",text:cu_script_detail(),size:13,color:"#a4b2b5");
    }
}
view script_paused_controls(){
    column("script-paused",padding_x:16,padding_y:10,gap:7,background:"#192523"){
        if h_len(cu_s("script_output")){
            text("script-output",text:cu_s("script_output"),selectable:1,max_lines:3,size:12,font:"mono",color:"#c2cece");
        }
        row("script-controls",gap:8){
            button("script-resume",text:"Resume",action:"resume_main",align:"center",min_height:42,weight:1,size:14,color:"#132019",background:"#c5e3ae",radius:9);
            button("script-discard",text:"Stop",action:"discard_script",align:"center",min_height:42,weight:1,size:14,color:"#f1aaa6",background:"#342728",radius:9);
            button("script-adjust",text:"Timing",description:"Change script timing",action:"script_adjust",align:"center",min_height:42,weight:1,size:14,color:"#d2dfd8",background:"#253532",radius:9);
        }
    }
}
