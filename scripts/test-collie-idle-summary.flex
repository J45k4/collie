// Fresh production engines, synthetic transcripts, no account or network.
import "lib/collie-test.flex";
import "../lib/chat-model.flex";
fn it_now(){let ts=h_take(16);syscall(228,0,ts,0,0,0,0);return load64(ts);}
fn it_begin(s,thread,text){
    let r=ct_request("begin",s);j_set(r,"thread_id",j_int(thread));j_set(r,"text",j_string(text));
    return j_need(ct_step(r),"state");
}
fn it_finish(s,text,tokens,route){
    let r=ct_request("reply",s);j_set(r,"fixture",j_bool(0));let reply=ct_reply(text);
    if route{j_set(r,"summary_route",j_string(route));}
    if tokens{let usage=j_object();j_set(usage,"total_tokens",j_int(tokens));j_set(reply,"usage",usage);}
    j_set(r,"reply",reply);return j_need(ct_command(ct_step(r),"done"),"state");
}
fn it_due(s,delta){
    let state=c_json(j_dump(s));let ticket=j_need(state,"idle_summary");let due=it_now()+delta;
    j_set(ticket,"due_at",j_int(due));j_set(ticket,"expires_at",j_int(due+300));return state;
}
fn it_plan(s,route,kind){
    let r=ct_request("summarize",s);j_set(r,"summary_route",j_string(route));
    let t=ct_command(ct_step(r),kind);h_assert(!j_count(j_need(t,"cards")),"Summary added a transcript card");
    return j_need(t,"state");
}
fn it_parse(output,model){
    let e=ct_completed(output);j_set(j_need(e,"response"),"model",j_string(model));
    let r=ct_request("stream",0);j_set(r,"event_json",j_string(j_dump(e)));j_set(r,"stream",j_object());
    return j_need(ct_call(8,r),"reply");
}
fn it_reply(text){return it_parse(ct_one(ct_message(text)),collie_model());}
fn it_apply(state,reply,success){
    let r=ct_request("summarized",state);j_set(r,"summary_route",j_string("first"));j_set(r,"reply",reply);
    let t=ct_command(ct_step(r),"done");let s=j_need(t,"state");
    h_assert(!j_count(j_need(t,"cards")) && cj_int(j_need(t,"command"),"summarized")==success,"Unexpected summary disposition");
    let keys=h_args("archive","cards","last_result","turn_started","requests","phase");let i=0;
    while i<h_count(keys){
        let key=h_at(keys,i);i=i+1;
        h_assert(h_equal(j_dump(j_need(state,key)),j_dump(j_need(s,key))),h_cat("Changed ",key));
    }
    if !success{h_assert(h_equal(j_dump(j_need(state,"messages")),j_dump(j_need(s,"messages"))),"Rejected summary destroyed the old context");}
    return s;
}
fn it_body(s,summary){
    let r=j_object();j_set(r,"config",ct_config);j_set(r,"messages",j_need(s,"messages"));
    j_set(r,"turn_started",j_need(s,"turn_started"));
    if summary{j_set(r,"idle_summary",j_need(s,"idle_summary"));}
    let body=ct_call(1,r);h_assert(!cj_get(body,"error"),cj_text(body,"error"));return body;
}
fn main(argc,argv){
    ct_init(argc,argv);j_set(ct_config,"desktop",j_bool(ct_desktop));j_set(ct_config,"local_phone",j_bool(!ct_desktop));
    j_set(ct_config,"permissions",j_object());j_set(ct_config,"delegation_turn",j_string("first-turn"));
    j_set(ct_config,"launch_apps",c_json("{\"notes\":\"Notes\"}"));
    let initial=it_begin(0,0,"Plan the ferry ride");
    let short=it_finish(initial,"We chose Suomenlinna.",31999,"first");
    h_assert(!cj_get(short,"idle_summary"),"Short chat scheduled");
    h_assert(!cj_get(it_finish(initial,"No usage",0,"first"),"idle_summary"),"Missing usage scheduled a short chat");
    let estimated=it_finish(initial,h_repeat("a",64000),0,"first");
    estimated=it_finish(it_begin(estimated,0,"More"),h_repeat("b",64000),0,"first");
    h_assert(cj_int(cj_get(estimated,"idle_summary"),"due_at")>it_now(),"Long chat with no provider usage lost its timer");
    h_assert(!cj_get(it_finish(initial,"No route",32000,0),"idle_summary"),"Unknown route scheduled");
    let slow=c_json(j_dump(initial));j_set(slow,"model_started_at",j_int(it_now()-1640));
    let late=it_finish(slow,"Slow reply",33000,"first");
    h_assert(cj_int(j_need(late,"idle_summary"),"due_at")<it_now(),"Slow response reset prompt lifetime");
    j_set(slow,"model_started_at",j_int(it_now()-1801));
    h_assert(!cj_get(it_finish(slow,"Cold reply",33000,"first"),"idle_summary"),"Cold response triggered another request");
    j_set(ct_config,"provider",j_string("opencode_go"));
    h_assert(!cj_get(it_finish(initial,"Go",64000,"first"),"idle_summary"),"Go scheduled a Codex request");
    j_set(ct_config,"provider",j_string("codex"));
    let next=it_begin(short,0,"What time?");
    let s=it_finish(next,h_repeat("Old timetable. ",150),15000,"first");
    let prompt=it_begin(s,0,"And Sunday?");
    s=it_finish(prompt,"Meet at 10.",32000,"first");
    let ticket=j_need(s,"idle_summary");let remaining=cj_int(ticket,"due_at")-it_now();
    h_assert(remaining>1490 && remaining<=1500 && cj_int(ticket,"expires_at")==cj_int(ticket,"due_at")+300,"Wrong idle window");
    let early=it_plan(s,"first","done");
    h_assert(cj_int(j_need(early,"idle_summary"),"due_at")==cj_int(ticket,"due_at"),"Early poll lost timer");
    let due=it_due(s,-1);
    it_plan(it_due(s,-300),"first","done");it_plan(due,"second","done");
    let paused=it_due(s,-1);j_set(paused,"pending_execution",j_object());it_plan(paused,"first","done");
    let disabled=it_due(s,-1);j_set(disabled,"idle_summary_disabled",j_bool(1));it_plan(disabled,"first","done");
    let newer=it_begin(due,0,"Wait");it_plan(newer,"first","done");
    let manual=ct_step(ct_request("compact",due));ct_command(manual,"model");
    h_assert(!cj_int(cj_get(j_need(manual,"state"),"idle_summary"),"due_at"),"Manual compaction left a timer");
    ct_pass("Only a long completed ChatGPT turn arms a 25–30 minute window. Account changes, pauses, manual compaction and new turns suppress it.");

    let claimed=it_plan(due,"first","summary");
    it_plan(claimed,"first","done");
    let original=it_body(prompt,0);
    j_set(ct_config,"delegation_turn",j_string(""));j_set(ct_config,"launch_apps",j_object());
    let body=it_body(claimed,1);let input=j_need(body,"input");
    let history=j_need(original,"input");let i=0;
    h_assert(h_equal(cj_text(body,"model"),collie_model()) && h_equal(cj_text(body,"tool_choice"),"none") &&
        h_equal(cj_text(body,"instructions"),cj_text(original,"instructions")) &&
        h_equal(j_dump(j_need(body,"tools")),j_dump(j_need(original,"tools"))),"Lost original prompt or enabled tools");
    while i<j_count(history)-1{
        h_assert(h_equal(j_dump(j_at(history,i)),j_dump(j_at(input,i))),"Conversation prefix changed");i=i+1;
    }
    h_assert(j_count(input)==j_count(history)+2 &&
        h_has(j_dump(j_at(input,j_count(history)-1)),"Meet at 10.") &&
        h_has(cj_text(j_at(input,j_count(input)-1),"content"),"Summarize this conversation"),"Missing completed answer or same-context prompt");
    ct_pass("The request reuses the same model, tools prefix and all completed messages. It disables tool choice and appends one private instruction.");

    let good=it_reply("The ferry is booked for Sunday at ten.");
    let saved=it_apply(claimed,good,1);let messages=j_need(saved,"messages");
    h_assert(j_count(messages)==3 && !cj_int(saved,"anchor") && j_kind(j_need(saved,"usage"))==0 &&
        h_equal(cj_text(j_at(messages,0),"content"),"And Sunday?") && h_equal(cj_text(j_at(messages,1),"content"),"Meet at 10.") &&
        h_equal(cj_text(j_at(messages,2),"role"),"assistant") && h_has(cj_text(j_at(messages,2),"content"),"ferry is booked"),"Incomplete context replacement");
    it_plan(saved,"first","done");it_apply(saved,good,0);
    let future=it_begin(saved,0,"Where?");
    let next_body=it_body(future,0);let sent=j_dump(j_need(next_body,"input"));
    h_assert(h_equal(cj_text(next_body,"tool_choice"),"auto") && h_has(sent,"ferry is booked") && h_has(sent,"Where?") &&
        !h_has(sent,"Old timetable") && !h_has(sent,"Summarize this conversation"),"Next model request replayed the old context or the summary prompt");
    h_assert(j_count(j_need(future,"messages"))==4 && j_count(j_need(future,"archive"))==7 &&
        !h_has(j_dump(j_need(future,"archive")),"ferry is booked"),"Next message lost history or treated the summary as a user message");
    ct_pass("A successful summary is used once. The latest exchange is verbatim, old usage is cleared, and complete chat history survives.");

    let later=it_finish(future,h_repeat("Changes at the dock. ",100),13000,"first");
    later=it_finish(it_begin(later,0,"Which dock?"),"Dock 3",32700,"first");
    let twice=it_apply(it_plan(it_due(later,-1),"first","summary"),it_reply("The ferry leaves dock three on Sunday at ten."),1);
    let working=j_dump(j_need(twice,"messages"));
    h_assert(j_count(j_need(twice,"messages"))==3 && h_has(working,"leaves dock three") && !h_has(working,"ferry is booked") &&
        j_count(j_need(twice,"archive"))==10 && h_has(j_dump(j_need(twice,"archive")),"Old timetable"),"Repeated summary accumulated notes or erased history");
    ct_pass("A later long exchange replaces the earlier note and retains the original searchable transcript.");

    it_apply(it_begin(claimed,0,"New task"),good,0);
    it_apply(claimed,it_reply("OK"),0);
    it_apply(claimed,it_reply(h_repeat("x",16385)),0);
    it_apply(claimed,it_reply(h_repeat("x",3000)),0);
    it_apply(claimed,it_parse(ct_one(ct_message("Different model")),collie_specialist()),0);
    let tool=ct_program("fn main(){return 1;}","forbidden");it_apply(claimed,it_parse(j_need(tool,"items"),collie_model()),0);
    let refused=ct_message("No");j_set(refused,"content",c_json("[{\"type\":\"refusal\",\"refusal\":\"No\"}]"));
    it_apply(claimed,it_parse(ct_one(refused),collie_model()),0);
    let incomplete=ct_message("partial");j_set(incomplete,"status",j_string("incomplete"));it_apply(claimed,it_parse(ct_one(incomplete),collie_model()),0);
    let progress=ct_message("I will summarize that next.");j_set(progress,"phase",j_string("commentary"));
    it_apply(claimed,it_parse(ct_one(progress),collie_model()),0);
    let joined=ct_one(ct_message("First"));j_push(joined,ct_message("second"));it_apply(claimed,it_parse(joined,collie_model()),0);
    ct_pass("Replay, races, calls, refusals, incomplete, untrusted, oversized and non-shrinking outputs never change the working context.");

    let branch=it_finish(it_begin(s,2,"Thread only"),h_repeat("Thread evidence. ",120),21000,"first");
    branch=it_finish(it_begin(branch,2,"Thread detail?"),"Yes",40000,"first");
    let b=it_plan(it_due(branch,-1),"first","summary");
    h_assert(cj_int(j_need(b,"idle_summary"),"thread_id")==2 && !cj_int(b,"active_thread"),"Lost thread identity");
    let done=it_apply(b,good,1);let child=j_need(j_need(done,"thread_contexts"),"2");
    h_assert(h_equal(j_dump(j_need(done,"messages")),j_dump(j_need(s,"messages"))) &&
        h_has(j_dump(j_need(child,"messages")),"ferry is booked") && h_has(j_dump(j_need(child,"archive")),"Thread evidence"),"Thread context leaked");
    ct_pass("A completed thread uses only its own context and leaves its parent untouched.");
    return ct_done(j_object(),"idle-summary-report.json");
}
