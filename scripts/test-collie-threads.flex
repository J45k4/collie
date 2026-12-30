// Feed every transition through a fresh native engine, including a real program.
import "lib/collie-test.flex";
fn thread_request(state,id,text){
    let r=ct_request("begin",state);j_set(r,"thread_id",j_int(id));j_set(r,"text",j_string(text));j_set(r,"attachments",j_array());return r;
}
fn thread_reply(t,text){return ct_transition("reply",t,"reply",ct_reply(text));}
fn thread_state(t){return j_need(t,"state");}
fn thread_steering(t,action,id,text){
    let request=ct_request(action,thread_state(t));let command=j_need(t,"command");let input=j_object();
    j_set(request,"agent_ticket",j_need(command,"agent_ticket"));
    j_set(input,"run_id",j_need(command,"steer_id"));j_set(input,"thread_id",j_int(id));
    j_set(input,"messages",ct_one(j_string(text)));j_set(request,"steering",input);return request;
}
fn thread_steer_checks(){
    let t=thread_reply(ct_step(thread_request(0,0,"Start")),"Answer");
    let main=j_dump(j_need(thread_state(t),"messages"));
    t=ct_step(thread_request(thread_state(t),2,"Before"));
    let old=j_need(j_need(t,"command"),"agent_ticket");
    h_assert(cj_get(ct_call(8,thread_steering(t,"steer",0,"Wrong lane")),"error"),"Cross-thread steer accepted");
    h_assert(cj_get(ct_call(8,thread_steering(t,"steer",2,"   ")),"error"),"Blank steer accepted");
    let stale=thread_steering(t,"steer",2,"Wrong run");j_set(j_need(stale,"steering"),"run_id",j_string("stale"));
    h_assert(cj_get(ct_call(8,stale),"error"),"Cross-turn steer accepted");
    let malformed=thread_steering(t,"steer",2,"Invalid lane");j_set(j_need(malformed,"steering"),"thread_id",j_string("2"));
    h_assert(cj_get(ct_call(8,malformed),"error"),"Non-numeric steering lane accepted");
    let update=thread_steering(t,"steer",2,"New goal");
    j_push(j_need(j_need(update,"steering"),"messages"),j_string("Keep the details"));
    t=ct_step(update);ct_command(t,"model");
    let command=j_need(t,"command");let fresh=j_need(command,"agent_ticket");
    h_assert(cj_int(command,"response_index")==1 && cj_int(fresh,"seq")>cj_int(old,"seq") &&
        h_equal(cj_text(fresh,"run_id"),cj_text(old,"run_id")),"Did not redirect within the same turn");
    let late=ct_request("reply",thread_state(t));j_set(late,"agent_ticket",old);
    j_set(late,"reply",ct_program("fn main(){return 1;}","stale-call"));
    h_assert(cj_get(ct_call(8,late),"error"),"Superseded reply ran a tool");
    let history=j_need(thread_state(t),"messages");
    h_assert(j_count(history)==5 && h_equal(cj_text(j_at(history,3),"content"),"New goal") &&
        h_equal(cj_text(j_at(history,4),"content"),"Keep the details"),"Lost or reordered steering");
    let reply=ct_request("reply",thread_state(t));j_set(reply,"agent_ticket",fresh);
    j_set(reply,"reply",ct_program("fn main(){progress(\"Step\");return 0;}","safe-tool"));
    t=ct_step(reply);ct_command(t,"vm");
    h_assert(cj_get(ct_call(8,thread_steering(t,"steer",2,"Repeat")),"error"),"Steering tried to reissue a tool");
    let result=thread_steering(t,"observation",2,"During step");
    j_set(result,"observation",ct_observe(t));t=ct_step(result);ct_command(t,"vm");
    h_assert(j_count(j_need(thread_state(t),"messages"))==5,"Steer split a tool and its result");
    let pending=j_need(thread_state(t),"pending_execution");
    h_assert(j_count(j_need(pending,"steering"))==1,"Pending steer missing from checkpoint");
    t=ct_transition("resume",c_json(j_dump(t)),0,0);ct_command(t,"vm");
    t=ct_transition("observation",t,"observation",ct_observe(t));ct_command(t,"model");
    history=j_need(thread_state(t),"messages");
    h_assert(j_count(history)==8 && h_equal(cj_text(j_at(history,5),"type"),"custom_tool_call") &&
        h_equal(cj_text(j_at(history,6),"type"),"custom_tool_call_output") &&
        h_equal(cj_text(j_at(history,7),"content"),"During step"),"Unpaired tool or repeated steer");
    t=thread_reply(t,"Finished");ct_command(t,"done");
    h_assert(h_equal(main,j_dump(j_need(thread_state(t),"messages"))) && !cj_get(j_need(t,"command"),"steer_id"),
        "Steering escaped the active thread");
    ct_pass("steering keeps the run and thread, replaces stale model tickets and preserves pending VM work across resume");
    return 0;
}
fn thread_steer_context(){
    let t=thread_reply(ct_step(thread_request(0,0,"Older topic")),"Older answer");
    t=ct_step(thread_request(thread_state(t),0,"Review the booking"));
    t=ct_step(thread_steering(t,"steer",0,"Check the time too"));
    let rejected=j_string("Codex login rejected; update your account login");
    let interrupted=thread_state(ct_transition("failure",t,"error",rejected));
    let errorId=j_count(j_need(interrupted,"cards"));j_set(interrupted,"login_restored_through",j_int(errorId));
    let again=ct_request("retry_reply",interrupted);j_set(again,"card_id",j_int(errorId));j_set(again,"thread_id",j_int(0));
    let retrying=ct_step(again);ct_command(retrying,"model");
    h_assert(h_equal(j_dump(j_need(thread_state(t),"messages")),j_dump(j_need(thread_state(retrying),"messages"))),
        "Login recovery lost or repeated a steer before the first tool");
    t=thread_reply(t,"From noon to six");
    let parent=thread_state(t);let id=4;
    while id<=5{
        let history=j_need(thread_state(ct_step(thread_request(parent,id,"Explain"))),"messages");
        h_assert(j_count(history)==id-1 && h_equal(cj_text(j_at(history,0),"content"),"Review the booking") &&
            h_equal(cj_text(j_at(history,1),"content"),"Check the time too"),"Thread lost the original request after steering");
        id=id+1;
    }
    t=ct_step(thread_request(parent,0,"Another request"));
    let r=ct_request("reply",thread_state(t));j_set(r,"reply",ct_program("fn main(){return 0;}","already-ran"));
    t=ct_step(r);t=ct_transition("observation",t,"observation",ct_observe(t));
    t=ct_step(thread_steering(t,"steer",0,"And this"));
    t=ct_transition("failure",t,"error",rejected);
    let state=thread_state(t);id=j_count(j_need(state,"cards"));j_set(state,"login_restored_through",j_int(id));
    let retry=ct_request("retry_reply",state);j_set(retry,"card_id",j_int(id));j_set(retry,"thread_id",j_int(0));
    h_assert(cj_get(ct_call(8,retry),"error"),"A steer made a partially executed turn retryable");
    ct_pass("steered messages keep their original turn for thread context and login recovery");
    return 0;
}
fn thread_browser_checks(){
    let image=j_object();let tab="87654321-4321-4321-4321-123456789abc";
    j_set(image,"type",j_string("image"));j_set(image,"browser_id",j_string(tab));
    j_set(image,"image_id",j_string("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"));
    j_set(image,"title",j_string("Found the booking\r\nDelivery details for the coordinator"));
    let t=ct_step(thread_request(0,0,"Check my booking"));
    let request=ct_request("reply",thread_state(t));j_set(request,"browser_result",image);
    let reply=ct_reply("Here it is");j_set(request,"reply",reply);
    j_set(ct_config,"browser_control",j_bool(0));
    h_assert(!h_has(j_dump(j_need(ct_step(request),"cards")),tab),"Attached a tab without browser access");
    j_set(ct_config,"browser_control",j_bool(1));
    j_set(request,"reply",ct_program("fn main(){return 0;}","browser-test"));
    h_assert(!h_has(j_dump(j_need(ct_step(request),"cards")),tab),"Attached a browser to an intermediate step");
    j_set(request,"reply",reply);t=ct_step(request);ct_command(t,"done");
    let state=thread_state(t);let cards=j_need(state,"cards");
    let result=j_need(j_at(cards,1),"browser_result");
    h_assert(j_count(cards)==2 && h_equal(cj_text(result,"browser_id"),tab) &&
        h_equal(cj_text(result,"title"),"Found the booking") && h_equal(cj_text(result,"image_id"),cj_text(image,"image_id")),
        "The final browser result should belong to the answer");
    h_assert(!h_has(j_dump(j_need(state,"messages")),tab) && !h_has(j_dump(j_need(state,"archive")),tab),
        "UI tab metadata leaked to model or tool context");
    j_set(ct_config,"browser_control",j_bool(0));
    ct_pass("browser handoff stays on the final answer and out of model and tool history");
    return 0;
}
fn main(argc,argv){
    ct_init(argc,argv);j_set(ct_config,"model",j_string("gpt-6.1-sol"));j_set(ct_config,"agent_id",j_int(0));
    thread_steer_checks();
    thread_steer_context();
    thread_browser_checks();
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
