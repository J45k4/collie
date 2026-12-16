// Timed main scripts use the existing checkpoint and pending-tool protocol.
// A slice is private to the scheduler. Only a completed or stopped program
// produces a tool result in the parent conversation.
import "../lib/script-timing.flex";

fn ch_timing(p){
    return timing_resolve(cj_get(ch_config,"script_override"),cj_text(cj_get(p,"call"),"input"));
}
fn ch_slice_request(p,r){
    let policy=ch_timing(p);
    if !policy{return c_error("Invalid script timing. Use a first line like // collie: 5s pause (250ms to 300s, pause, stop or agent).");}
    let ms=cj_int(policy,"ms");let left=ms-cj_int(p,"script_used_ms");
    // Run longer intervals as several continuations under the host watchdog.
    // Time spent awaiting humans or model replies is outside this clock.
    if left>10000{left=10000;}if left<=0{left=1;}
    j_set(r,"script_slice_ms",j_int(left));j_set(r,"script_policy",policy);
    return 0;
}
fn ch_script_pause(s,text){
    j_set(s,"phase",j_string("script_paused"));j_set(ch_pending(s),"script_reason",j_string(text));
    ch_card(s,"progress",text,0);return 0;
}
fn ch_script_stop(s,text){
    let o=j_object();j_set(o,"state",j_string("stopped"));j_set(o,"executed",j_bool(1));
    j_set(o,"exit_code",j_int(124));j_set(o,"stderr",j_string(h_cat("\n",text)));
    ch_observe(s,o);ch_card(s,"info",text,0);j_set(s,"phase",j_string("done"));return 0;
}
fn ch_slice(s,p){
    j_set(p,"resume",j_bool(1));j_set(p,"restored",j_bool(0));
    j_set(p,"feedback",cj_null());j_set(p,"signal",cj_null());
    j_set(p,"review_grants",j_array());j_set(p,"review_chain",j_int(0));
    let policy=ch_timing(p);
    if !policy{return ch_script_pause(s,"Script paused. Check its time setting.");}
    let ms=cj_int(policy,"ms");let mode=cj_text(policy,"mode");
    if cj_int(p,"script_used_ms")<ms{j_set(s,"phase",j_string("vm"));return 0;}
    let time=timing_label(ms);
    j_set(p,"script_used_ms",j_int(0));j_set(p,"script_last",policy);
    if h_equal(mode,"stop"){return ch_script_stop(s,h_cat3("Script stopped at the ",time," limit."));}
    if h_equal(mode,"pause"){return ch_script_pause(s,h_cat3("Script paused · ",time," limit"));}
    if cj_int(p,"script_reviews")>=8{return ch_script_pause(s,"Paused after eight automatic checks. Resume to allow more.");}
    j_set(s,"phase",j_string("script_review"));return 0;
}
fn ch_script_messages(s,p){
    let messages=c_json(j_dump(cj_array(s,"messages")));let item=j_object();
    let data=j_object();j_set(data,"source",j_need(j_need(p,"call"),"input"));
    j_set(data,"stdout",j_string(cj_text(p,"stdout")));j_set(data,"stderr",j_string(cj_text(p,"stderr")));
    j_set(data,"output_truncated",j_bool(cj_int(p,"output_truncated")));
    j_set(data,"interval_ms",j_int(cj_int(cj_get(p,"script_last"),"ms")));
    j_set(data,"active_ms",j_int(cj_int(p,"script_total_ms")));
    let signals=cj_array(p,"signals");let progress=j_array();let i=0;
    while i<j_count(signals){let signal=j_at(signals,i);if h_equal(cj_text(signal,"kind"),"progress"){j_push(progress,j_need(signal,"text"));}i=i+1;}
    j_set(data,"progress",progress);
    j_set(item,"role",j_string("user"));j_set(item,"content",j_string(h_cat("Decide whether the paused script should continue. Script data follows.\n",j_dump(data))));
    j_push(messages,item);return messages;
}
// A user may override timing while the access prompt or model is pending.
fn ch_script_review_current(p){
    let current=ch_timing(p);
    return current && h_equal(cj_text(current,"mode"),"agent") && cj_int(current,"ms")==cj_int(cj_get(p,"script_last"),"ms");
}
fn ch_script_review(s,cmd){
    let p=ch_pending(s);let permissions=cj_get(ch_config,"permissions");
    if !ch_script_review_current(p){
        ch_script_pause(s,"Script paused because its time setting changed.");
        j_set(cmd,"kind",j_string("done"));return cmd;
    }
    let mode=cp_mode(permissions,"workers");
    if h_equal(mode,"ask") && h_equal(cp_reviewer(permissions),"user"){
        let signal=cp_entry("workers");j_set(signal,"text",j_string("Ask Astra to review the timed script’s output."));
        j_set(signal,"operation",j_string("script_review"));j_set(cmd,"kind",j_string("permission"));
        j_set(cmd,"signal",signal);return cmd;
    }
    if !h_equal(mode,"allow"){
        ch_script_pause(s,"Script paused. Automatic feedback needs Model tools and workers access.");
        j_set(cmd,"kind",j_string("done"));return cmd;
    }
    ch_card(s,"progress","Checking the script’s output with Astra…",0);
    j_set(cmd,"kind",j_string("feedback"));j_set(cmd,"script_review",j_bool(1));
    j_set(cmd,"messages",ch_script_messages(s,p));j_set(cmd,"response_index",j_int(cj_int(s,"requests")));return cmd;
}
fn ch_script_decide(s,reply){
    let p=ch_pending(s);let choice=h_trim(cj_text(reply,"message"));
    j_set(s,"requests",j_int(cj_int(s,"requests")+1));
    j_set(p,"script_reviews",j_int(cj_int(p,"script_reviews")+1));
    let call=cj_get(reply,"tool_call");
    if (call && j_kind(call)==4) || !h_equal(cp_mode(cj_get(ch_config,"permissions"),"workers"),"allow"){
        return ch_script_pause(s,"Script paused. No valid decision was available.");
    }
    if !ch_script_review_current(p){
        return ch_script_pause(s,"Script paused because its time setting changed.");
    }
    if h_equal(choice,"continue"){
        ch_card(s,"feedback","Astra chose to continue the script.",0);
        j_set(s,"phase",j_string("vm"));return 0;
    }
    if h_equal(choice,"stop"){return ch_script_stop(s,"Astra stopped the script after reviewing its output.");}
    if h_equal(choice,"pause"){return ch_script_pause(s,"Astra paused the script for your decision.");}
    return ch_script_pause(s,"Script paused. Astra did not return a valid decision.");
}
