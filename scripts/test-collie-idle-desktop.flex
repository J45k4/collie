// Start the real headless host with an already due synthetic conversation.
// No UI input is sent until the host has claimed the saved timer.
import "lib/qa-host.flex";
import "../lib/chat-model.flex";
fn ih_entry(role,text){return qa_str(qa_str(j_object(),"role",role),"content",text);}
fn ih_start(name,reply){
    let data=qa_dir(name);let root=h_join(data,"sessions/idle");h_mkdir(h_join(root,"files"));
    j_save(h_join(data,"settings.json"),qa_str(j_object(),"current","idle"));
    let ts=h_take(16);syscall(228,0,ts,0,0,0,0);let now=load64(ts);
    let ticket=c_json("{\"route\":\"fixture\",\"scope\":{\"desktop\":true},\"thread_id\":0,\"anchor\":4}");
    qa_num(ticket,"due_at",now-1);qa_num(ticket,"expires_at",now+299);
    qa_num(ticket,"turn_started",now-1510);qa_str(ticket,"model",collie_model());
    let s=c_json("{\"phase\":\"done\",\"requests\":1,\"anchor\":4,\"usage\":{\"total_tokens\":33000},\"cards\":[{\"kind\":\"user\",\"text\":\"Test\"},{\"kind\":\"assistant\",\"text\":\"Sunday\"}]}");
    j_set(s,"idle_summary",ticket);qa_num(s,"turn_started",now-1510);
    let messages=qa_one(ih_entry("user","Which ferry?"));j_push(messages,ih_entry("assistant",h_repeat("old evidence ",300)));
    j_push(messages,ih_entry("user","When?"));j_push(messages,ih_entry("assistant","Sunday"));
    j_set(s,"messages",messages);j_set(s,"archive",messages);j_save(h_join(root,"session.json"),s);
    let seq=qa_one(qh_message("Foreground answer"));j_push(seq,reply);
    let fixture=h_join(data,"fixture.json");j_save(fixture,seq);
    qh_views=j_object();qh_open(data,h_args("--multi-chat","--fixture",fixture,0,0,0));
    while cj_int(cj_get(qh_saved(),"idle_summary"),"due_at"){qh_poll();}
    return s;
}
fn ih_reply(){
    let reply=qh_message("Take the ferry on Sunday.");
    qa_str(j_need(reply,"response"),"model",collie_model());return reply;
}
fn ih_end(){
    qh_close();qh_quiet();
    h_assert(!h_has(j_dump(qh_packets),"Take the ferry on Sunday."),"Summary was streamed to a client");
}
fn main(argc,argv){
    qa_begin(argc,argv);qa_headless();qa_profile(qa_dir("home"));
    let s=ih_start("success",ih_reply());
    while !h_has(j_dump(j_need(qh_saved(),"messages")),"Take the ferry on Sunday."){qh_poll();}
    h_assert(!qh_busy() && qa_same(j_need(s,"cards"),j_need(qh_saved(),"cards")) &&
        qa_same(j_need(s,"archive"),j_need(qh_saved(),"archive")),"Background summary changed the transcript");
    qh_submit("Where?");ih_end();
    h_assert(j_count(j_need(qh_saved(),"messages"))==5 && qa_is(qa_last(j_need(qh_saved(),"cards")),"text","Foreground answer"),"New turn ignored compact context");
    qa_pass("An idle multi-chat host summarizes and persists once without client input or a preview.");

    let events=qa_one(qa_str(qa_str(j_object(),"type","response.output_text.delta"),"delta","Take the ferry on Sunday."));
    let i=0;while i<70{j_push(events,qa_str(j_object(),"type","response.created"));i=i+1;}
    j_push(events,ih_reply());let delayed=j_object();j_set(delayed,"events",events);
    ih_start("interrupted",delayed);qh_drain(100);qh_submit("Continue with the old history");ih_end();
    h_assert(j_count(j_need(qh_saved(),"messages"))==6 && qa_is(qa_last(j_need(qh_saved(),"cards")),"text","Foreground answer"),"Foreground chat lost its context");
    qa_pass("Submitting during streamed summarization cancels it and preserves the previous context.");

    s=ih_start("failed",c_json("{\"type\":\"response.failed\",\"response\":{\"status\":\"failed\"}}"));
    qh_drain(250);ih_end();
    h_assert(qa_same(j_need(s,"messages"),j_need(qh_saved(),"messages")) && !cj_int(cj_get(qh_saved(),"idle_summary"),"due_at"),"Failed summary left a retry or damaged the chat");
    qa_pass("A failed provider request never creates a chat error, retries, or changes history.");

    s=ih_start("disable",delayed);qh_send(qa_flag(qh_command("idle_summary_setting"),"disabled",1));
    qh_wait_int("idle_summary_disabled",1);ih_end();
    h_assert(cj_int(qh_saved(),"idle_summary_disabled") && qa_same(j_need(s,"messages"),j_need(qh_saved(),"messages")),"Disabling ignored or changed the chat");
    qa_pass("Turning the setting off preempts an active summary and persists per conversation.");

    s=ih_start("permission",delayed);qh_drain(100);qh_permission("history",1);ih_end();
    h_assert(!cj_int(cj_get(qh_saved(),"idle_summary"),"claimed") && !cj_int(cj_get(qh_saved(),"idle_summary"),"due_at") &&
        qa_same(j_need(s,"messages"),j_need(qh_saved(),"messages")),"Permission change retained an outstanding summary");
    qa_pass("Changing the chat's access policy drops the old request and its timer.");
    return qa_report("idle-desktop");
}
