// Only the Android host advertises this capability. Calls are live facts,
// never navigation state or a command that can be replayed on restore.
fn cu_call(){return cj_get(cu_state,"voice_call");}
fn cu_call_id(){return cj_int(cu_call(),"id");}
fn cu_call_phase(name){return h_equal(cj_text(cu_call(),"phase"),name);}
fn cu_call_muted(){return cj_int(cu_call(),"muted");}
fn cu_call_enabled(){return !cu_desktop() && cu_n("voice_ready");}
fn cu_call_active(){return cu_call_enabled() && cu_call_id()>0;}
fn cu_call_live(){return cu_call_active() && cj_int(cu_call(),"live");}
fn cu_call_jobs(){return cu_array(cu_call(),"jobs");}
fn cu_call_count(){if cu_call_live(){return j_count(cu_call_jobs());}return 0;}
fn cu_call_review(){
    return cu_call_active() && h_equal(cu_s("page"),"chat") && !cu_thread_open() &&
        cj_int(cj_get(cu_state,"permission_request"),"request_id");
}
fn cu_call_help(){
    if cu_call_live(){return "Speak or type while Collie works. GPT-Live uses your ChatGPT account. Only text is saved in this chat.";}
    if cu_call_phase("fallback"){return "The microphone is off. You can continue with Android speech or end the call.";}
    return "Speak or type a message. Collie reads replies aloud.";
}
fn cu_chat_stream(){
    if cu_call_live() && !cu_n("busy"){return cj_text(cu_call(),"caption");}
    if cu_stream_here(0){return cu_s("stream");}
    return "";
}
// Use a separate editor for the active call. Starting a call must never
// submit the main composer or attach a pending file to a spoken request.
fn cu_call_can_type(){return cu_call_active() && !cu_call_review() && !cu_call_phase("fallback");}
fn cu_call_send_ready(){
    return cu_call_can_type() && cj_int(cu_call(),"ready") && !cu_n("continuation") &&
        (cu_call_live() || (!cu_n("busy") && !cu_call_phase("thinking"))) &&
        h_len(h_trim(cu_s("voice_draft"))) && h_len(h_trim(cu_s("voice_draft")))<=16384;
}
fn cu_call_text(event){
    let none=cu_command("none");
    if !cu_call_can_type() || cj_int(event,"action_id")!=cu_call_id() || !h_equal(cu_s("page"),"chat") || cu_thread(){return none;}
    let kind=cj_text(event,"type");let key=cj_text(event,"key");
    if h_equal(cj_text(event,"action"),"voice_draft"){
        let value=cj_get(event,"value");
        if !h_equal(key,"voice-draft") || !value || j_kind(value)!=2 || (!h_equal(kind,"change") && !h_equal(kind,"submit")){return none;}
        cu_set("voice_draft",j_value(value));if !h_equal(kind,"submit"){return none;}
    }else if !h_equal(kind,"click") || !h_equal(key,"voice-send"){return none;}
    if !cu_call_send_ready(){return none;}
    let text=h_trim(cu_s("voice_draft"));
    let send=cu_command("voice_send");j_set(send,"text",j_string(text));
    cu_int("card_offset",0);return send;
}
fn cu_call_event(action,key,type,id){
    let none=cu_command("none");
    if !cu_call_enabled() || !h_equal(cu_s("page"),"chat") || cu_thread() ||
        !h_equal(type,"click") || id!=cu_call_id(){return none;}
    if h_equal(action,"voice_stop") && cu_call_count() && !cu_n("voice_collapsed"){
        let rows=cu_call_jobs();let i=0;
        while i<j_count(rows){
            let n=cj_int(j_at(rows,i),"number");i=i+1;
            if n>0 && h_equal(key,cu_k("voice_stop-",n)){
                let command=cu_command(action);j_set(command,"number",j_int(n));return command;
            }
        }
        return none;
    }
    if !h_equal(key,action){return none;}
    if h_equal(action,"voice_tasks") && cu_call_count(){cu_int("voice_collapsed",!cu_n("voice_collapsed"));return none;}
    if h_equal(action,"voice_start"){
        if id{return none;}
        if cu_n("busy") || cu_n("continuation"){cu_notice("Finish the current reply before starting a call.");return none;}
        return cu_command(action);
    }
    if !id{return none;}
    if cu_call_phase("fallback"){
        if h_equal(action,"voice_end") || h_equal(action,"voice_android"){return cu_command(action);}
        return none;
    }
    if h_equal(action,"voice_end") || (h_equal(action,"voice_skip") && cu_call_phase("speaking")) ||
        (h_equal(action,"voice_mute") && !cu_call_muted()) || (h_equal(action,"voice_unmute") && cu_call_muted()){
        return cu_command(action);
    }
    return none;
}
fn cu_call_job_status(row){
    let state=cj_text(row,"status");
    if h_equal(state,"running"){return "Running";}
    if h_equal(state,"queued"){return "Queued";}
    return "Starting";
}
fn cu_call_job_heading(){
    let count=cu_call_count();let label="1 background task";
    if count!=1{label=m_cat(m_int(count)," background tasks");}
    return m_cat(label,cu_choose(cu_n("voice_collapsed"),"   ›","   ⌄"));
}
fn cu_call_status(){
    if cu_call_phase("fallback"){return "GPT-Live unavailable";}
    if cu_call_live() && cu_call_muted(){return "Mic muted";}
    if cu_call_phase("speaking"){return "Speaking";}
    if cu_call_phase("thinking"){return "Thinking";}
    if cu_call_phase("processing"){return "Transcribing";}
    if cu_call_muted(){return "Mic muted";}
    if cu_call_phase("listening"){return "Listening";}
    if cu_call_phase("retry"){return "Reconnecting";}
    return "Connecting";
}
fn cu_call_hint(){
    if h_len(h_trim(cu_s("voice_draft")))>16384{return "Shorten your message to 16 KiB."; }
    if cu_call_phase("fallback"){return cj_text(cu_call(),"reason");}
    if cu_call_live(){
        if cu_call_muted(){return "Tap Unmute to talk";}
        if cu_call_phase("connecting"){return "GPT-Live · Mic off";}
        if cu_call_phase("thinking"){return "GPT-Live · Still listening";}
        return "GPT-Live · Talk anytime";
    }
    if cu_call_phase("speaking") || cu_call_phase("thinking"){
        if cu_call_muted(){return "Mic muted";}
        return "Mic paused";
    }
    if cu_call_muted(){return "Tap Unmute to talk";}
    if cu_call_phase("listening"){return "Speak to send";}
    if cu_call_phase("processing"){return "Finishing your message";}
    return "Getting ready to listen";
}
view cu_call_bar(){
    column("voice-dock",padding_x:12,padding_y:8,gap:4){
        row("voice-controls",padding_x:6,padding_y:2,gap:6){
            if cu_n("viewport_width")>=360{
                image("voice-wave",source:"resource:drawable/collie_wave",width:28,height:28);
            }
            column("voice-caption",weight:1,gap:2){
                text("voice-status",text:cu_call_status(),size:17,font:"medium",color:"#edf2ed");
                text("voice-hint",text:cu_call_hint(),size:13,color:"#aebcbe");
            }
            if cu_call_phase("speaking"){
                button("voice_skip",action:"voice_skip",action_id:cu_call_id(),description:"Skip spoken reply",
                    text:"Skip",align:"center",min_height:48,width:48,size:15,color:"#c5e3ae");
            }
            if cu_call_phase("thinking") && cu_can_stop() && !cu_call_review(){
                button("voice-stop",action:"stop_response",description:"Stop response",text:"Stop",
                    align:"center",min_height:48,width:48,size:15,color:"#ffaba5");
            }
            if cu_call_phase("fallback"){
                button("voice_android",action:"voice_android",action_id:cu_call_id(),description:"Use Android speech",
                    text:"Use Android",align:"center",padding_x:12,min_height:48,radius:24,size:15,color:"#172419",background:"#c5e3ae");
            }
            if cu_call_muted(){
                button("voice_unmute",action:"voice_unmute",action_id:cu_call_id(),description:"Unmute microphone",
                    text:"Unmute",align:"center",padding_x:14,min_height:48,radius:24,size:15,color:"#172419",background:"#c5e3ae");
            }
            if !cu_call_muted() && !cu_call_phase("fallback"){
                row("voice_mute",action:"voice_mute",action_id:cu_call_id(),description:"Mute microphone",
                    align:"center",gap:6,padding_x:14,min_height:48,radius:24,background:"#304045"){
                    image("call-mic",source:"resource:drawable/collie_mic",width:18,height:18);
                    text("call-mute-label",text:"Mute",size:15,color:"#edf2ed");
                }
            }
        }
        if cu_call_can_type(){
            row("voice-compose",padding_x:6,padding_y:4,gap:6,radius:24,background:"#1b282c"){
                input("voice-draft",autocapitalize:"sentences",text:"Type a message…",description:"Message during call",value:cu_s("voice_draft"),action:"voice_draft",action_id:cu_call_id(),weight:1,min_lines:1,max_lines:3,ime:"send_key",padding:10,size:cu_body_size(),color:"#f5f7f8",hint_color:"#a3b2bd");
                button("voice-send",action:"voice_send",action_id:cu_call_id(),description:"Send during call",text:"↑",enabled:cu_call_send_ready(),align:"center",width:48,height:48,radius:24,background:cu_choose(cu_call_send_ready(),"#bdea9f","#304045"),color:cu_choose(cu_call_send_ready(),"#122018","#aebcbe"),size:23);
            }
        }
    }
}
