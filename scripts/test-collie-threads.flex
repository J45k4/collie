// Feed every transition through a fresh native engine, including a real program.
import "lib/collie-test.flex";
fn thread_request(state,id,text){
    let r=ct_request("begin",state);j_set(r,"thread_id",j_int(id));j_set(r,"text",j_string(text));j_set(r,"attachments",j_array());return r;
}
fn thread_reply(t,text){return ct_transition("reply",t,"reply",ct_reply(text));}
fn thread_state(t){return j_need(t,"state");}
fn main(argc,argv){
    ct_init(argc,argv);j_set(ct_config,"model",j_string("gpt-6.1-sol"));j_set(ct_config,"agent_id",j_int(0));
    let t=ct_step(thread_request(0,0,"First question"));
    t=thread_reply(t,"First answer");t=ct_step(thread_request(thread_state(t),0,"Later question"));t=thread_reply(t,"Later answer");
    let main_messages=j_dump(j_need(thread_state(t),"messages"));let main_archive=j_dump(j_need(thread_state(t),"archive"));
    t=ct_step(thread_request(thread_state(t),2,"Follow up"));
    let history=j_need(thread_state(t),"messages");
    h_assert(j_count(history)==3 && h_equal(cj_text(j_at(history,0),"content"),"First question") && h_equal(cj_text(j_at(history,1),"content"),"First answer") && h_equal(cj_text(j_at(history,2),"content"),"Follow up"),"Wrong parent context");
    t=ct_transition("reply",t,"reply",ct_program("fn main(){if !progress(\"In progress\"){return 1;}return 0;}","thread-tool"));ct_command(t,"vm");
    h_assert(cj_get(ct_call(8,thread_request(thread_state(t),0,"Too early")),"error"),"Pending program switched to main");
    let interrupted=ct_transition("resume",c_json(j_dump(t)),0,0);ct_command(interrupted,"model");
    let failure=j_at(j_need(interrupted,"cards"),0);
    h_assert(cj_int(failure,"thread_id")==2 && cj_int(j_need(failure,"observation"),"execution_uncertain"),"Uncheckpointed interruption left its thread");
    let progress=ct_observe(t);h_assert(h_equal(cj_text(progress,"state"),"progress"),"No checkpoint");
    t=ct_transition("observation",t,"observation",progress);
    t=ct_transition("resume",c_json(j_dump(t)),0,0);ct_command(t,"vm");
    h_assert(cj_int(thread_state(t),"active_thread")==2,"Resume lost the active thread");
    let observation=ct_observe(t);ct_continued(observation);
    t=ct_transition("observation",t,"observation",observation);ct_command(t,"model");
    t=thread_reply(t,"Done");ct_command(t,"done");
    let state=thread_state(t);let cards=j_need(state,"cards");let i=4;
    h_assert(j_count(cards)==9,"Missing thread activity");
    while i<9{h_assert(cj_int(j_at(cards,i),"thread_id")==2,"Tool or message escaped to main chat");i=i+1;}
    h_assert(h_equal(main_messages,j_dump(j_need(state,"messages"))) && h_equal(main_archive,j_dump(j_need(state,"archive"))),"Thread modified the main model history");
    ct_pass("thread follows its parent turn through restart and keeps VM results, messages and tool context separate");
    h_assert(cj_get(ct_call(8,thread_request(state,5,"Nested")),"error"),"Nested thread accepted");
    h_assert(cj_get(ct_call(8,thread_request(state,10,"Missing")),"error"),"Missing parent accepted");
    t=ct_step(thread_request(state,1,"Clarify my question"));history=j_need(thread_state(t),"messages");
    h_assert(j_count(history)==2 && h_equal(cj_text(j_at(history,0),"content"),"First question"),"User thread leaked another answer");
    t=ct_transition("failure",t,"error",j_string("Interrupted"));
    h_assert(!cj_int(thread_state(t),"active_thread") && h_equal(main_messages,j_dump(j_need(thread_state(t),"messages"))),"Failed thread lost main history");
    t=ct_step(thread_request(thread_state(t),2,"Continue"));
    history=j_need(thread_state(t),"messages");
    h_assert(j_count(history)==7 && h_equal(cj_text(j_at(history,5),"content"),"Done"),"Reopened thread lost prior tool context");
    t=thread_reply(t,"Continued");t=ct_step(thread_request(thread_state(t),0,"Back in main"));
    h_assert(j_count(j_need(thread_state(t),"messages"))==5 && !cj_int(j_at(j_need(t,"cards"),0),"thread_id"),"Main submit targeted a previous thread");
    ct_pass("reopen, failure recovery, independent user threads and stale parent validation");
    t=thread_reply(t,"Back in main too");
    let attached=thread_request(thread_state(t),2,"Include my attachment");
    j_set(attached,"attachments",c_json("[{\"path\":\"notes.txt\",\"file_bytes\":8}]"));
    t=ct_step(attached);
    let before=j_dump(j_need(thread_state(t),"messages"));
    let rejected="Codex login rejected; update your account login";
    t=ct_transition("failure",t,"error",j_string(rejected));state=thread_state(t);
    let id=j_count(j_need(state,"cards"));let retry=ct_request("retry_reply",state);
    j_set(retry,"card_id",j_int(id));j_set(retry,"thread_id",j_int(2));
    h_assert(cj_get(ct_call(8,retry),"error"),"Could retry an expired login without a refresh");
    j_set(state,"login_restored_through",j_int(id));
    j_set(retry,"thread_id",j_int(0));
    h_assert(cj_get(ct_call(8,retry),"error"),"Retry crossed from thread into main");
    j_set(retry,"thread_id",j_int(2));t=ct_step(retry);ct_command(t,"model");
    h_assert(h_has(before,"notes.txt") && h_equal(before,j_dump(j_need(thread_state(t),"messages"))) && !j_count(j_need(t,"cards")),"Retry lost the attachment or duplicated the user message");
    t=thread_reply(t,"Restored");h_assert(cj_int(j_at(j_need(t,"cards"),0),"thread_id")==2,"Retry replied in the wrong thread");
    j_set(retry,"state",thread_state(t));
    h_assert(cj_get(ct_call(8,retry),"error"),"Stale retry replayed a completed reply");
    t=ct_step(thread_request(thread_state(t),0,"Run a tool"));
    t=ct_transition("reply",t,"reply",ct_program("fn main(){return 0;}","before-login"));
    t=ct_transition("observation",t,"observation",ct_observe(t));
    t=ct_transition("failure",t,"error",j_string(rejected));state=thread_state(t);
    id=j_count(j_need(state,"cards"));j_set(state,"login_restored_through",j_int(id));
    j_set(retry,"state",state);j_set(retry,"thread_id",j_int(0));j_set(retry,"card_id",j_int(id));
    h_assert(cj_get(ct_call(8,retry),"error"),"Retry accepted a partial tool turn");
    ct_pass("login retry preserves thread context and rejects stale, mismatched and partial turns");
    return ct_done(j_object(),"threads-report.json");
}
