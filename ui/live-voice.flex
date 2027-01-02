// Only the built-in call adapter uses this reducer. The control channel
// never supplies a VM program, a chat role, a permission or a UI command.
import "../lib/live-call.flex";

fn lv_offer(request){
    let rows=cj_array(request,"recent");let history=j_array();let i=0;
    while i<j_count(rows) && j_count(history)<8{
        let row=j_at(rows,i);i=i+1;
        let role=cj_text(row,"kind");
        if lv_role(role) && !cj_int(row,"thread_id"){
            let text=h_trim(rt_plain(cj_text(row,"text")));
            if h_len(text){
                let entry=j_object();j_set(entry,"role",j_string(role));
                j_set(entry,"text",j_string(cu_clip(text,1000)));j_push(history,entry);
            }
        }
    }
    let offer=j_object();j_set(offer,"model",j_string(lv_model()));
    j_set(offer,"history",history);j_set(offer,"sdp",j_string(cj_text(request,"sdp")));
    if !lv_body(offer){return c_error("Cannot prepare the microphone connection.");}
    return offer;
}
fn lv_id(s){
    let i=0;if !h_len(s) || h_len(s)>128{return 0;}
    while load8(s+i){
        let c=load8(s+i);i=i+1;
        if c!=45 && c!=95 && !(c>=48 && c<=57) && !(c>=65 && c<=90) && !(c>=97 && c<=122){return 0;}
    }
    return 1;
}
// A replay can arrive after a later turn or after the microphone is back
// on. Retain only recent identifiers, never the caller's words.
fn lv_seen(s,key,id){
    let rows=cj_array(s,key);let i=0;
    while i<j_count(rows){
        if h_equal(j_value(j_at(rows,i)),id){return 1;}
        i=i+1;
    }
    return 0;
}
fn lv_first(s,key,id){
    if lv_seen(s,key,id){return 0;}
    let rows=cj_array(s,key);
    if j_count(rows)>=32{
        let next=j_array();let i=1;
        while i<j_count(rows){j_push(next,j_at(rows,i));i=i+1;}
        j_set(s,key,next);rows=next;
    }
    j_push(rows,j_string(id));return 1;
}
fn lv_reply(id,text){
    if !lv_id(id) || !h_len(text){return c_error("Missing voice task result.");}
    let reply=j_object();j_set(reply,"type",j_string("delegation.context.append"));
    j_set(reply,"delegation_item_id",j_string(id));j_set(reply,"channel",j_string("speakable"));
    j_set(reply,"content",lv_text_part(cu_clip(text,1800),0));return reply;
}
// Typed requests already ran in the regular agent with the exact editor
// contents. This Codex session has no speech delegation ID for them.
// Announce their results through the same serialized playback queue.
fn lv_typed_reply(question,answer){
    if !h_len(h_trim(question)) || h_len(question)>16384 || !h_len(h_trim(answer)){return c_error("Missing typed reply.");}
    let pair=j_object();j_set(pair,"typed_message",j_string(cu_clip(question,1200)));j_set(pair,"answer",j_string(cu_clip(answer,1800)));
    let reply=j_object();j_set(reply,"type",j_string("session.context.append"));j_set(reply,"channel",j_string("speakable"));
    j_set(reply,"content",lv_text_part(h_cat("The caller typed a message. The client already handled it. Say the answer briefly without repeating the request or starting another task. ",j_dump(pair)),0));
    return reply;
}
// A single voice reads the results. Retain the original delegation ID for
// each answer, including when a later, faster job finishes first. Only the
// host can enqueue an answer. Wire events can never supply task results.
fn lv_announce(s,out,release){
    if release{j_set(s,"announcing",j_string(""));j_set(s,"waiting",j_bool(0));}
    let lines=cj_array(s,"answers");
    if !j_count(lines) || h_len(cj_text(s,"announcing")) || cj_get(out,"send") ||
       h_len(cj_text(s,"user")) || cj_int(s,"waiting") || h_len(cj_text(s,"spoken")){return out;}
    let reply=j_at(lines,0);let rest=j_array();let i=1;
    while i<j_count(lines){j_push(rest,j_at(lines,i));i=i+1;}
    let id=cj_text(reply,"delegation_item_id");if !h_len(id){id="typed";}
    j_set(s,"answers",rest);j_set(s,"announcing",j_string(id));
    j_set(out,"send",reply);return out;
}
fn lv_report(request){
    let result=cj_get(request,"report");let status=cj_text(result,"status");
    let text=cj_text(result,"declined");
    if h_equal(status,"done"){text=h_trim(cj_text(result,"result"));}
    if h_equal(status,"cancelled"){text="Task stopped.";}
    if !h_len(text){text="The task did not finish. Check Workers for details.";}
    let out=j_object();let label=cu_k("Task ",cj_int(request,"number"));
    j_set(out,"card",j_string(h_cat3(label,"\n\n",text)));
    j_set(out,"speech",j_string(h_cat3(label,". ",rt_plain(text))));return out;
}
fn lv_clear_turn(s){
    j_set(s,"user",j_string(""));j_set(s,"request",j_string(""));j_set(s,"heard",j_string(""));return 0;
}
fn lv_abandon(s,out){
    let request=cj_text(s,"request");
    if lv_id(request){j_set(out,"send",lv_reply(request,"The request was interrupted. No task was started."));}
    return lv_clear_turn(s);
}
fn lv_flush(s,out,text){
    if !h_len(text){text=cj_text(s,"spoken");}
    if h_len(h_trim(text)) && !cj_int(s,"task_reply") && !h_len(cj_text(s,"announcing")){j_set(out,"assistant",j_string(h_trim(text)));}
    j_set(s,"spoken",j_string(""));return 0;
}
// A late turn.done for interrupted audio must not release a different
// announcement or create a second chat message for an existing result.
fn lv_interrupt(s,out){
    let playing=cj_text(s,"playing");if lv_id(playing){lv_first(s,"assistants",playing);}
    lv_flush(s,out,"");j_set(s,"playing",j_string(""));j_set(s,"waiting",j_bool(0));
    j_set(s,"announcing",j_string(""));j_set(s,"task_reply",j_bool(0));return 0;
}
fn lv_event(req){
    let s=cj_get(req,"call");if !s || j_kind(s)!=4{s=j_object();}
    let out=j_object();j_set(out,"call",s);
    if cj_int(req,"closing"){lv_flush(s,out,"");return out;}
    if cj_int(req,"discard"){lv_abandon(s,out);return out;}
    if cj_get(req,"completed") || cj_get(req,"typed"){
        let reply=0;
        if cj_get(req,"typed"){
            if !cj_int(s,"started") || cj_get(req,"completed"){return c_error("Invalid call result.");}
            reply=lv_typed_reply(cj_text(req,"typed"),cj_text(req,"text"));
        }else{reply=lv_reply(cj_text(req,"completed"),cj_text(req,"text"));}
        if cj_get(reply,"error"){return reply;}
        let lines=cj_array(s,"answers");if j_count(lines)>=16{return c_error("Too many pending announcements.");}
        j_push(lines,reply);return lv_announce(s,out,0);
    }
    if cj_int(req,"advance"){lv_interrupt(s,out);return lv_announce(s,out,1);}
    let event=sj_parse(cj_text(req,"wire"));let type=cj_text(event,"type");
    if h_equal(type,"error") || h_equal(type,"session.closed"){
        j_set(out,"ended",j_bool(1));return out;
    }
    if h_equal(type,"session.started") && !cj_int(s,"started"){
        let session=cj_get(event,"session");
        if session && j_kind(session)==4{j_set(s,"started",j_bool(1));j_set(out,"ready",j_bool(1));}
        return out;
    }
    if !cj_int(s,"started"){return out;}
    let turn=cj_get(event,"turn");let role=cj_text(turn,"role");let id=cj_text(turn,"id");
    let muted=cj_int(req,"muted");let busy=cj_int(req,"busy");
    if h_equal(type,"turn.created") && h_equal(role,"user") && lv_id(id){
        if !lv_first(s,"users",id){return out;}
        lv_interrupt(s,out);lv_abandon(s,out);
        if !muted{
            j_set(s,"user",j_string(id));j_set(s,"heard",j_string(cu_clip(cj_text(turn,"transcript"),180)));
        }
    }else if h_equal(type,"turn.created") && h_equal(role,"assistant") && lv_id(id){
        if lv_first(s,"speakers",id){
            j_set(s,"playing",j_string(id));j_set(out,"speaking",j_bool(1));
        }
    }else if h_equal(type,"input_transcript.added") && !muted && h_len(cj_text(s,"user")){
        // A short, provisional prefix is only useful for local hang-up.
        // A provider can wait for our reply before finalizing that command.
        let heard=cj_text(s,"heard");
        if h_len(heard)<180{
            let delta=cj_text(cj_get(event,"item"),"text");
            j_set(s,"heard",j_string(cu_clip(h_cat(heard,delta),180)));
        }
    }else if h_equal(type,"delegation.created"){
        let item=cj_get(event,"item");let request=cj_text(item,"id");let user=cj_text(item,"user_bidi_turn_id");
        if !h_equal(cj_text(item,"type"),"delegation") || !h_equal(cj_text(item,"target"),"client") ||
           !lv_id(request) || !lv_id(user) || !lv_first(s,"delegations",request){return out;}
        // A status retry may have a fresh delegation ID for the same
        // utterance. Do not ask the caller to repeat an accepted request.
        if lv_seen(s,"assigned",user) || (h_equal(user,cj_text(s,"user")) && h_len(cj_text(s,"request"))){
            j_set(out,"send",lv_reply(request,"This request is already being handled. Results arrive automatically. Wait for the next update without asking the caller to repeat."));return out;
        }
        if muted || busy || !h_equal(user,cj_text(s,"user")){
            j_set(out,"send",lv_reply(request,"No new task was started. Ask the caller to repeat when ready."));return out;
        }
        // The model's rephrasing in item.content is never a user message.
        // Wait for the matching finalized speech, even if a task came first.
        j_set(s,"request",j_string(request));j_set(s,"task_reply",j_bool(1));
    }else if h_equal(type,"turn.done") && lv_id(id){
        let text=h_trim(cj_text(turn,"transcript"));
        if h_equal(role,"user") && h_equal(id,cj_text(s,"user")){
            let request=cj_text(s,"request");lv_clear_turn(s);
            if !muted && h_len(text) && h_len(text)<=16384{
                j_set(out,"user",j_string(text));
                if h_len(request) && !busy{
                    lv_first(s,"assigned",id);
                    j_set(out,"task",j_string(request));j_set(out,"background",j_bool(cj_int(req,"foreground_task")));
                    return lv_announce(s,out,0);
                }
                // A normal conversation can finish before queued results.
                // Delegated turns may themselves be waiting on our reply.
                if !h_len(request){j_set(s,"waiting",j_bool(1));}
            }
            if h_len(request){j_set(out,"send",lv_reply(request,"No task was started. Please ask again."));}
            return lv_announce(s,out,0);
        }else if h_equal(role,"assistant") && lv_first(s,"assistants",id){
            if h_len(cj_text(s,"playing")) && !h_equal(cj_text(s,"playing"),id){return out;}
            j_set(s,"playing",j_string(""));
            lv_flush(s,out,text);
            j_set(s,"task_reply",j_bool(0));return lv_announce(s,out,1);
        }
    }else if h_equal(type,"output_transcript.added"){
        let spoken=cj_text(s,"spoken");let delta=cj_text(cj_get(event,"item"),"text");
        if h_len(delta){j_set(out,"speaking",j_bool(1));}
        if cj_int(s,"task_reply") || h_len(cj_text(s,"announcing")){return out;}
        if h_len(spoken)+h_len(delta)<=16384{j_set(s,"spoken",j_string(h_cat(spoken,delta)));}
    }
    return out;
}
