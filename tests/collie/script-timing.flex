// Keep a real socket quiet while the VM crosses the script deadline.
// Each check uses an isolated service and the actual durable VM checkpoint.
import "../../scripts/lib/qa-host.flex";
import "../../scripts/lib/qa-net.flex";
global nt_port=0;
fn nt_scenario(label,limit,decision,reviews,reads,progress,offline){
    let body=h_buffer();h_text(body,h_cat3("// collie: ",limit,"\nfn main(){"));
    h_text(body,h_cat3("let connection=net_tcp_connect(\"default\",\"127.0.0.1\",",h_int(nt_port),",1000);if !connection{return 9;}"));
    h_text(body,"let saved=alloc(8);store64(saved,42);db_io(0,1,\"before\",6);");
    let i=0;while i<reads{
        h_text(body,"device_read(db_word(connection),1,350);");
        if !i && progress{h_text(body,"progress(\"First wait\");");}i=i+1;
    }
    h_text(body,"db_io(0,1,\"after\",5);return load64(saved)-42;}");
    let items=qa_one(qh_tool(h_data(body),"native"));i=0;
    while i<reviews{j_push(items,qh_message(decision));i=i+1;}
    if !offline{j_push(items,qh_message("Finished"));}
    qh_test(label,items);qh_permission("network",1);
}
fn nt_case(label,limit,decision){
    let count=0;if decision{count=1;}nt_scenario(label,limit,decision,count,1,0,0);
}
fn nt_saved(key){return cj_int(qh_saved(),key);}
fn nt_pending(key){return j_n(j_need(qh_saved(),"pending_execution"),key);}
fn nt_paused(){
    h_assert(qh_active("script_paused") && qa_is(qh_view,"script_output","before"),"Expected a paused VM and partial stdout");
}
fn nt_override(mode,ms){
    qh_send(qa_num(qa_str(qh_command("script_timing"),"mode",mode),"ms",ms));qh_wait_int("script_ms",ms);
}
fn nt_finished(){
    let result=qh_result();h_assert(qa_is(result,"stdout","beforeafter") && !j_n(result,"exit_code"),"VM resumed incorrectly");
}
fn nt_resume(){qh_round(qh_command("resume_main"));}
fn nt_restart(){
    nt_case("pause","250ms pause",0);qh_submit("Test");nt_paused();qh_quiet();
    h_assert(nt_pending("script_total_ms")>=300,"Elapsed time lost");
    let path=h_join(qh_root(),"vm-0.checkpoint");let state=h_join(qh_root(),"session.json");
    let checkpoint=h_read(path);let size=h_file_size;let paused=h_read(state);qh_close();
    qh_test("pause",j_push(qa_one(qh_message("unused")),qh_message("Finished")));
    h_assert(qh_active("script_paused") && qh_active("continuation"),"Restart lost continuation");nt_resume();
    h_assert(!qh_active("continuation") && !h_exists(path),"Consumed checkpoint remains");nt_finished();qh_quiet();qh_close();
    qa_pass("Timed pause survives restart and resumes after the completed read exactly once");
    // Restore the old checkpoint without undoing admission of the execution.
    h_save_bytes(path,checkpoint,size,384);h_save(state,paused);
    qh_test("pause",j_push(qa_one(qh_message("unused")),qh_message("Inspect first")));nt_resume();
    let result=qh_result();
    h_assert(cj_int(result,"execution_uncertain") && !cj_int(result,"executed") && qa_is(result,"stdout","before") && !qh_active("continuation") && !h_exists(path),"Interrupted continuation was replayed");
    qh_close();qa_pass("An interrupted continuation cannot replay a checkpoint that already started");
}
fn nt_stopped(){
    let result=qh_result();h_assert(!qh_active("continuation") && qa_is(result,"state","stopped") && qa_is(result,"stdout","before"),"Expected a stopped program");
}
fn nt_stop(){
    nt_case("stop","250ms stop",0);qh_submit("Test");nt_stopped();
    h_assert(nt_saved("requests")==1 && !h_exists(h_join(qh_root(),"vm-0.checkpoint")),"Stopped script left work");qh_close();
    nt_case("override","60s agent",0);nt_override("pause",250);qh_submit("Test");nt_paused();
    h_assert(qa_same(j_need(qh_saved(),"script_override"),c_json("{\"ms\":250,\"mode\":\"pause\"}")),"Override not saved");
    qh_round(qh_command("discard_script"));nt_stopped();qh_action("resume_main");qh_ui_notice("No saved program to resume.");
    h_assert(j_count(qh_notices)==1 && qa_is(qh_result(),"stdout","before") && nt_saved("requests")==1,"Discarded script still resumable");
    nt_override("auto",0);qh_close();qa_pass("Automatic stop, override, discard and reset leave no continuation");
}
fn nt_reviews(){
    let choices=qa_words("continue pause stop unexpected");let i=0;
    while i<h_count(choices){
        let choice=h_at(choices,i);nt_case(h_cat("review-",choice),"250ms agent",choice);qh_permission("workers",1);qh_submit("Check the output");
        if h_equal(choice,"continue"){nt_finished();h_assert(nt_saved("requests")==3,"Wrong number of model requests");}
        else if h_equal(choice,"stop"){nt_stopped();}
        else{nt_paused();nt_resume();nt_finished();}
        qh_quiet();qh_close();i=i+1;
    }
    nt_case("denied","250ms agent","continue");qh_permission("workers",0);qh_submit("Test");
    h_assert(qh_active("script_paused") && nt_saved("requests")==1,"Denied review called the model");qh_close();
    nt_case("ask","250ms agent","continue");qh_text("submit","text","Test");let request=qh_request("workers");
    h_assert(nt_saved("requests")==1 && qa_is(request,"operation","script_review"),"Review started before approval");
    qh_decide(request,1,0);qh_idle();nt_finished();h_assert(nt_saved("requests")==3,"Missing reviewed completion");qh_close();
    nt_case("change-before-review","250ms agent","continue");qh_text("submit","text","Test");request=qh_request("workers");
    nt_override("pause",500);qh_decide(request,1,0);qh_idle();
    h_assert(qh_active("script_paused") && nt_saved("requests")==1 && qa_has(qh_view,"script_reason","setting changed"),"Stale review approval was used");qh_close();
    nt_scenario("unavailable","250ms agent",0,0,1,0,1);qh_permission("workers",1);qh_submit("Test");nt_paused();
    h_assert(qa_has(qh_view,"script_reason","could not review"),"Missing unavailable review status");qh_close();
    qa_pass("Review asks first and pauses on invalid, denied or unavailable feedback");
}
fn nt_limits(){
    nt_scenario("bounded-review","250ms agent","continue",9,10,0,0);qh_permission("workers",1);qh_submit("Wait for a long task");
    h_assert(qh_active("script_paused") && qa_has(qh_view,"script_reason","eight automatic checks") && nt_saved("requests")==9 && nt_pending("script_reviews")==8,"Automatic review budget");
    nt_resume();nt_finished();h_assert(nt_saved("requests")==11 && j_n(qh_result(),"script_elapsed_ms")>=3400,"Lost review timing");qh_close();
    qa_pass("Eight reviews require manual resume before additional model calls");
    nt_scenario("accumulated","500ms pause",0,0,2,1,0);qh_submit("Test");
    h_assert(qh_active("script_paused") && nt_pending("script_total_ms")>=600,"Progress reset elapsed time");nt_resume();nt_finished();qh_close();
    nt_case("invalid","0s agent",0);qh_submit("Test");let result=qh_result();
    h_assert(qa_has(result,"stderr","Invalid script timing") && !cj_int(result,"executed"),"Malformed timing executed");qh_close();
    qa_pass("Progress retains elapsed time and malformed timing never runs a script");
}
fn nt_suite(){
    let fd=qn_listener();nt_port=qn_port(fd);
    // Each scenario connects once and deliberately never receives a byte.
    h_assert(!syscall(50,fd,32,0,0,0,0),"Cannot increase test listen backlog");
    nt_restart();nt_stop();nt_reviews();nt_limits();h_close(fd);
}
