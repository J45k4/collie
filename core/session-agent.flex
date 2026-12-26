// One SDK run spans the host's whole turn. VM suspension, grants, worker
// scheduling and UI cards remain in the session while a tool is outstanding.
import "agent-loop.flex";

fn cha_loop(s){return cj_get(s,"agent_loop");}
fn cha_bound(s){
    let p=ch_pending(s);let loop=cha_loop(s);
    if !p{return !h_equal(cj_text(loop,"phase"),"tool");}
    if !h_equal(cj_text(loop,"phase"),"tool"){return 0;}
    let pending=j_need(loop,"pending");let call=j_at(j_need(pending,"calls"),0);
    let vm=pt_call(cj_get(p,"call"));if !vm{return 0;}
    return h_equal(cj_text(vm,"call_id"),j_s(call,"call_id")) &&
           h_equal(cj_text(vm,"name"),j_s(call,"name")) && h_equal(cj_text(vm,"input"),j_s(call,"input"));
}
fn cha_load(s,action){
    let p=ch_pending(s);let loop=cha_loop(s);let messages=cj_array(s,"messages");
    let fresh=h_equal(action,"begin") || h_equal(action,"retry_reply") || h_equal(action,"compact");
    let resume=h_equal(action,"resume") || h_equal(action,"open_worker");
    if fresh || !loop || j_kind(loop)==0{
        // A pre-SDK session may already have handed a program to the VM.
        // Recreate its ticket without handing out the work again.
        loop=cal_start(ch_config,cj_int(s,"active_thread"),messages,0);
        if !loop{return "Invalid saved conversation history.";}
        if p{
            let error=cal_reply(loop,agent_claim(loop),cj_get(p,"reply"));
            if error{return error;}
            if !h_equal(cj_text(agent_claim(loop),"kind"),"tool"){return "Missing saved tool call.";}
            j_set(p,"reply",cj_null());
        }else if !fresh && !resume{
            if h_equal(cj_text(s,"phase"),"model"){agent_claim(loop);}
            else if h_equal(cj_text(s,"phase"),"compact"){agent_compact(loop,0);agent_claim(loop);}
        }
        j_set(s,"agent_loop",loop);j_set(s,"messages",j_need(loop,"history"));
    }else{
        if j_kind(loop)!=4{return "Invalid agent checkpoint.";}
        let options=cal_options(ch_config,cj_int(s,"active_thread"),cj_text(cj_get(loop,"options"),"run_id"),0);
        j_set(loop,"history",messages);
        if !agent_restore(options,loop){return "Invalid or mismatched agent checkpoint.";}
        if resume && !p && (h_equal(cj_text(loop,"phase"),"model") || h_equal(cj_text(loop,"phase"),"compact")){
            if agent_fail(loop,agent_claim(loop),"Interrupted request.") || agent_retry(loop){return "Cannot resume the model request.";}
        }
    }
    if !cha_bound(s){return "Saved VM work does not match the outstanding tool call.";}
    return 0;
}
fn cha_ticket(s,ticket){
    let loop=cha_loop(s);
    if !ticket{return 1;}
    let phase=cj_text(loop,"phase");
    if !h_equal(phase,"model") && !h_equal(phase,"compact") && !h_equal(phase,"tool"){return 0;}
    let claimed=agent_claim(loop);
    return h_equal(cj_text(ticket,"kind"),"pending") &&
        h_equal(cj_text(ticket,"run_id"),cj_text(claimed,"run_id")) &&
        h_equal(cj_text(ticket,"scope"),cj_text(claimed,"scope")) &&
        h_equal(cj_text(ticket,"operation"),cj_text(claimed,"operation")) &&
        h_equal(cj_text(ticket,"call_id"),cj_text(claimed,"call_id")) &&
        cj_int(ticket,"seq")==cj_int(claimed,"seq");
}
fn cha_save(s,command){
    let loop=cha_loop(s);let kind=cj_text(command,"kind");
    if h_equal(kind,"done") && !ch_pending(s){j_set(s,"agent_loop",cj_null());return 0;}
    if h_equal(kind,"model") || h_equal(kind,"vm"){j_set(command,"agent_ticket",agent_claim(loop));}
    // Keep only one copy of potentially large encrypted history. The host
    // already writes messages and the VM checkpoint in the same snapshot.
    j_set(loop,"history",cj_null());return 0;
}
fn cha_model(s,compact){
    let loop=cha_loop(s);
    if compact && h_equal(cj_text(loop,"phase"),"ready"){
        let error=agent_compact(loop,0);
        if error && cj_int(s,"manual_compact"){return c_error(error);}
    }
    let cmd=agent_claim(loop);let kind=cj_text(cmd,"kind");
    if !h_equal(kind,"model") && !h_equal(kind,"compact"){return c_error("A model request is already pending.");}
    j_set(s,"phase",j_string(kind));return 0;
}
fn cha_compacted(s,reply){
    let loop=cha_loop(s);
    if !h_equal(cj_text(loop,"phase"),"compact"){return c_error("No compaction is pending.");}
    let error=cal_compacted(loop,agent_claim(loop),cj_get(reply,"messages"));
    if error{return c_error(error);}
    j_set(s,"messages",j_need(loop,"history"));j_set(s,"usage",cj_null());j_set(s,"anchor",j_int(0));
    j_set(s,"compacted_step",j_int(cj_int(s,"step")));let phase="next";
    if cj_int(s,"manual_compact"){phase="done";}
    j_set(s,"manual_compact",j_bool(0));j_set(s,"phase",j_string(phase));
    ch_card(s,"info","Context compacted. FlexDB and workspace files are unchanged.",0);return 0;
}
