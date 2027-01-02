// Production VM, registry, permission gates, scheduler and controller. Each
// engine call runs in a fresh process, including the checkpoint continuation.
import "lib/collie-test.flex";
import "../core/specialists.flex";

fn dt_agent(id){j_set(ct_config,"agent_id",j_int(id));return 0;}
fn dt_schedule(active){
    let r=ct_request("plan",0);j_set(r,"active",active);j_set(r,"allowed",j_bool(1));j_set(r,"authenticated",j_bool(1));
    let out=ct_call(9,r);h_assert(!cj_get(out,"error"),j_dump(out));return out;
}
fn dt_open(id){
    dt_agent(id);let r=ct_request("open_worker",0);j_set(r,"revision",j_int(1));return ct_step(r);
}
fn dt_action(t,text){
    let e=ct_completed(ct_one(ct_message(text)));j_set(j_need(e,"response"),"model",j_string("gpt-6.1-terra"));
    let reply=ct_call(2,ct_with_event(e));return ct_transition("delegate_reply",t,"reply",reply);
}
fn ct_with_event(event){let r=j_object();j_set(r,"event",event);return r;}
fn dt_claim(source,key){
    dt_agent(0);ct_continued(ct_execute(source,key,0));
    let plan=dt_schedule(j_array());let jobs=j_need(plan,"start");h_assert(j_count(jobs)==1,j_dump(plan));
    return cj_int(j_at(jobs,0),"id");
}
fn dt_review(t){
    let c=j_need(ct_command(t,"autoreview"),"command");let r=ct_request("reviewed",j_need(t,"state"));
    j_set(r,"request_id",j_need(c,"request_id"));j_set(r,"call_id",j_need(c,"call_id"));j_set(r,"attempt",j_need(c,"attempt"));
    j_set(r,"reply",ct_reply("{\"risk_level\":\"low\",\"user_authorization\":\"high\",\"outcome\":\"allow\",\"rationale\":\"Analyze supplied test text only.\"}"));
    return ct_command(ct_step(r),"vm");
}
fn dt_permissions(){
    dt_agent(0);let grants=ct_grants(j_bool(1));j_set(ct_config,"permissions",grants);
    if !ct_desktop{
        j_set(ct_config,"delegation_target",j_string("this_phone"));j_set(ct_config,"local_phone",j_bool(1));
        let src="fn main(){if delegate_start(\"visual\",\"this_phone\",\"read time\",\"visible\",4){return 1;}let e=db_error();db_io(0,1,e,db_len(e));return 0;}";
        let keys=h_args("screen_capture","accessibility",0,0,0,0);let i=0;
        j_set(grants,"accessibility",j_bool(1));j_set(grants,"screen_capture",j_bool(1));
        while i<2{
            let key=h_at(keys,i);j_set(grants,key,j_bool(0));
            let o=ct_continued(ct_execute(src,key,0));
            h_assert(h_has(cj_text(o,"stdout"),h_cat("denied: ",key)) && !cj_get(o,"views"),j_dump(o));
            j_set(grants,key,j_bool(1));i=i+1;
        }
        j_set(ct_config,"local_phone",j_bool(0));j_set(ct_config,"delegation_target",j_string("desktop"));
        ct_pass("on-device workers need both capture and accessibility before the user prompt");
    }
    j_set(grants,"approval_reviewer",j_string("auto_review"));j_set(grants,"workers",j_string("ask"));
    let src="fn main(){if !delegate_start(\"analysis\",\"text\",\"check red\",\"spelling\",1){return 1;}return !delegate_start(\"analysis\",\"text\",\"check blue\",\"spelling\",1);}";
    let t=ct_begin(src,"review");let o=ct_observe(t);let sig=j_need(o,"signal");
    h_assert(h_has(j_dump(j_need(sig,"arguments")),"check red"),"Worker scope absent from review");
    t=dt_review(ct_transition("observation",t,"observation",o));
    o=ct_observe(t);sig=j_need(o,"signal");
    h_assert(h_has(j_dump(j_need(sig,"arguments")),"check blue"),"Second worker reused approval");
    t=dt_review(ct_transition("observation",t,"observation",o));ct_continued(ct_observe(t));
    let plan=dt_schedule(j_array());let start=j_need(plan,"start");h_assert(j_count(start)==2,j_dump(plan));
    let a=cj_int(j_at(start,0),"id");let b=cj_int(j_at(start,1),"id");
    let w=ct_command(dt_open(a),"delegate_model");ct_command(dt_action(w,"Correct."),"done");
    w=ct_command(dt_open(b),"delegate_model");j_set(grants,"workers",j_bool(0));
    ct_command(dt_action(w,"Must not escape."),"done");dt_agent(0);
    j_set(grants,"workers",j_bool(1));
    let check=h_cat3("fn main(){let w=worker_get(",h_int(b),");return !worker_equal(worker_status(w),\"cancelled\");}");
    ct_continued(ct_execute(check,"revoked",0));
    ct_pass("review grants bind the exact worker goal and revocation suppresses in-flight results");
}
fn dt_recovery(frame){
    let src="fn main(){return !delegate_start(\"visual\",\"desktop\",\"check tab\",\"title visible\",8);}";
    let id=dt_claim(src,"wrong-model");let w=ct_transition("delegate_seen",dt_open(id),0,0);
    let event=ct_completed(ct_one(ct_message("[\"click\",3,4,0]")));j_set(j_need(event,"response"),"model",j_string("gpt-6.3-astra"));
    ct_command(ct_transition("delegate_reply",w,"reply",ct_call(2,ct_with_event(event))),"done");
    id=dt_claim(src,"stale-loop");w=ct_transition("delegate_seen",dt_open(id),0,0);
    let i=0;while i<3{
        w=ct_command(dt_action(w,"[\"click\",23,41,300]"),"delegate_input");
        w=ct_transition("delegate_seen",w,"stale",j_bool(1));i=i+1;
    }
    ct_command(w,"delegate_save");h_assert(h_equal(cj_text(j_need(w,"state"),"outcome"),"blocked"),"Stale gesture loop");
    ct_command(ct_transition("delegate_saved",w,"frame",frame),"done");
    id=dt_claim(src,"need-input");w=ct_transition("delegate_seen",dt_open(id),0,0);
    w=ct_command(dt_action(w,"[\"ask\",\"Which result?\"]"),"delegate_save");
    ct_command(ct_transition("delegate_saved",w,"frame",frame),"done");dt_agent(0);
    let collect=h_cat3("fn main(){return !delegate_wait(",h_int(id),");}");
    let o=ct_continued(ct_execute(collect,"handoff",0));
    h_assert(h_has(cj_text(o,"stdout"),"Which result?") && j_count(j_need(o,"views"))==1,"Lost question or evidence");
    id=dt_claim(src,"crashed");let plan=dt_schedule(j_array());
    h_assert(!j_count(j_need(plan,"start")) && h_has(j_dump(j_need(plan,"workers")),"cancelled"),"Replayed input after worker crash");
    ct_command(dt_open(id),"done");dt_agent(0);
    ct_continued(ct_execute(src,"left-over",0));j_set(ct_config,"delegation_turn",j_string("newer-turn"));
    plan=dt_schedule(j_array());h_assert(!j_count(j_need(plan,"start")),"Queued delegation survived its turn");
    ct_pass("model mismatch, repeated stale frames, questions, queued expiry and missing runners fail closed");
}
fn dt_terra_event(output){
    let e=ct_completed(output);j_set(j_need(e,"response"),"model",j_string("gpt-6.1-terra"));return e;
}
fn dt_gate_reject(event,key){
    let reply=ct_call(2,ct_with_event(event));
    h_assert(!cj_get(reply,"error") && !cj_get(reply,"decision_model"),j_dump(reply));
    let src="fn main(){return !delegate_start(\"visual\",\"desktop\",\"check tab\",\"title visible\",4);}";
    let id=dt_claim(src,key);let w=ct_transition("delegate_seen",dt_open(id),0,0);
    ct_command(ct_transition("delegate_reply",w,"reply",reply),"done");dt_agent(0);
    let check=h_cat3("fn main(){let w=worker_get(",h_int(id),");if !worker_equal(worker_status(w),\"failed\"){return 1;}let r=worker_result(w);db_io(0,1,db_word(r),db_bytes(r));return 0;}");
    let o=ct_continued(ct_execute(check,h_cat(key,"-check"),0));
    h_assert(h_has(cj_text(o,"stdout"),"\"status\":\"blocked\"") && h_has(cj_text(o,"stdout"),"No input was sent"),j_dump(o));
    return 0;
}
fn dt_response_gate(){
    let click="[\"click\",10,20,0]";
    // Refused message carrying action syntax must not stamp decision_model or act.
    let refused=c_json("{\"type\":\"message\",\"role\":\"assistant\",\"status\":\"completed\",\"content\":[]}");
    let rpart=j_object();j_set(rpart,"type",j_string("refusal"));j_set(rpart,"refusal",j_string(click));
    j_push(j_need(refused,"content"),rpart);
    dt_gate_reject(dt_terra_event(ct_one(refused)),"gate-refusal");
    // Incomplete message or incomplete response must not stamp decision_model or act.
    let incomplete=ct_message(click);j_set(incomplete,"status",j_string("incomplete"));
    dt_gate_reject(dt_terra_event(ct_one(incomplete)),"gate-incomplete");
    let resp_inc=dt_terra_event(ct_one(ct_message(click)));j_set(j_need(resp_inc,"response"),"status",j_string("incomplete"));
    let err=ct_call(2,ct_with_event(resp_inc));h_assert(cj_get(err,"error") && !cj_get(err,"decision_model"),j_dump(err));
    // Joined output_text fragments in one message must not stamp decision_model or act.
    let joined=ct_message("[\"click\",");j_set(joined,"status",j_string("completed"));
    let tail=j_object();j_set(tail,"type",j_string("output_text"));j_set(tail,"text",j_string("10,20,0]"));
    j_push(j_need(joined,"content"),tail);
    dt_gate_reject(dt_terra_event(ct_one(joined)),"gate-fragments");
    // Multiple assistant messages must not stamp decision_model or act.
    let multi=j_array();
    let m1=ct_message("[\"click\",");j_set(m1,"status",j_string("completed"));
    let m2=ct_message("10,20,0]");j_set(m2,"status",j_string("completed"));
    j_push(multi,m1);j_push(multi,m2);
    dt_gate_reject(dt_terra_event(multi),"gate-multi");
    // A tool call alongside a message must not stamp decision_model or act.
    let mixed=j_array();
    let m=ct_message(click);j_set(m,"status",j_string("completed"));
    let tc=c_json("{\"type\":\"custom_tool_call\",\"call_id\":\"call_terra_gate\",\"name\":\"flexscript\",\"input\":\"fn main(){return 0;}\",\"status\":\"completed\"}");
    j_push(mixed,m);j_push(mixed,tc);
    dt_gate_reject(dt_terra_event(mixed),"gate-tool");
    // Positive control: reasoning plus one completed output_text message stamps decision_model.
    let valid=j_array();
    j_push(valid,c_json("{\"type\":\"reasoning\",\"id\":\"rs_gate\",\"encrypted_content\":\"opaque\",\"summary\":[]}"));
    let ok_msg=ct_message(click);j_set(ok_msg,"status",j_string("completed"));j_push(valid,ok_msg);
    let ok_reply=ct_call(2,ct_with_event(dt_terra_event(valid)));
    h_assert(!cj_get(ok_reply,"error") && h_equal(cj_text(ok_reply,"decision_model"),"gpt-6.1-terra"),j_dump(ok_reply));
    ct_pass("response gate rejects refused, incomplete, joined-fragment, multi-message and tool outputs");
}
fn dt_lifecycle(frame){
    let src="fn main(){return !delegate_start(\"visual\",\"desktop\",\"check tab\",\"title visible\",5);}";
    // Repeated identical visual actions stop with ask instead of sending a third input.
    let id=dt_claim(src,"repeat-loop");let w=ct_transition("delegate_seen",dt_open(id),0,0);
    w=ct_transition("delegate_seen",ct_command(dt_action(w,"[\"click\",50,60,100]"),"delegate_input"),0,0);
    w=ct_transition("delegate_seen",ct_command(dt_action(w,"[\"click\",50,60,100]"),"delegate_input"),0,0);
    w=ct_command(dt_action(w,"[\"click\",50,60,100]"),"delegate_save");
    h_assert(h_equal(cj_text(j_need(w,"state"),"outcome"),"ask"),j_dump(w));
    ct_command(ct_transition("delegate_saved",w,"frame",frame),"done");dt_agent(0);
    // Invalid final screenshot fails closed without retaining or disclosing an image.
    id=dt_claim(src,"bad-frame");w=ct_transition("delegate_seen",dt_open(id),0,0);
    w=ct_command(dt_action(w,"[\"done\",\"looks finished\"]"),"delegate_save");
    let bad_frame=c_json("{\"type\":\"image\",\"width\":540,\"height\":960}");j_set(bad_frame,"image_id",j_string(h_repeat("c",64)));
    ct_command(ct_transition("delegate_saved",w,"frame",bad_frame),"done");dt_agent(0);
    let collect_bad=h_cat3("fn main(){return !delegate_wait(",h_int(id),");}");
    let o=ct_continued(ct_execute(collect_bad,"bad-frame-collect",0));
    h_assert(!cj_get(o,"views") && h_has(cj_text(o,"stdout"),"\"status\":\"blocked\"") && h_has(cj_text(o,"stdout"),"final screenshot is unavailable"),j_dump(o));
    // Host lifecycle cannot finish, pause-and-resume, or reopen a delegated worker.
    id=dt_claim(src,"host-lifecycle");dt_agent(0);
    let r=ct_request("finish",0);j_set(r,"id",j_int(id));j_set(r,"status",j_string("done"));
    j_set(r,"revision",j_int(1));j_set(r,"result",j_string("forged"));j_set(r,"error",j_string(""));
    let res=ct_call(9,r);h_assert(!cj_int(res,"changed"),j_dump(res));
    r=ct_request("pause",0);j_set(r,"id",j_int(id));res=ct_call(9,r);h_assert(cj_int(res,"changed"),j_dump(res));
    r=ct_request("resume",0);j_set(r,"id",j_int(id));res=ct_call(9,r);h_assert(!cj_int(res,"changed"),j_dump(res));
    ct_continued(ct_execute(h_cat3("fn main(){return !worker_equal(worker_status(worker_get(",h_int(id),")),\"cancelled\");}"),"host-cancelled",0));
    ct_command(dt_open(id),"done");dt_agent(0);
    // Cross-turn collection cannot disclose a retained screenshot while worker_get still reads the old report.
    id=dt_claim(src,"cross-turn-worker");w=ct_transition("delegate_seen",dt_open(id),0,0);
    w=ct_command(dt_action(w,"[\"done\",\"saved earlier report\"]"),"delegate_save");
    let retained=c_json("{\"type\":\"image\",\"width\":960,\"height\":540}");j_set(retained,"image_id",j_string(h_repeat("b",64)));
    ct_command(ct_transition("delegate_saved",w,"frame",retained),"done");dt_agent(0);
    j_set(ct_config,"delegation_turn",j_string("cross-turn-next"));
    let cross=h_cat3("fn main(){if delegate_wait(",h_int(id),"){return 1;}let e=db_error();db_io(0,1,e,db_len(e));db_io(0,1,\"\\n\",1);let w=worker_get(");
    cross=h_cat3(cross,h_int(id),");if !w || !worker_equal(worker_status(w),\"done\"){return 2;}let r=worker_result(w);db_io(0,1,db_word(r),db_bytes(r));return 0;}");
    o=ct_continued(ct_execute(cross,"cross-turn-collect",0));
    h_assert(!cj_get(o,"views") && !h_has(j_dump(o),h_repeat("b",64)) &&
        h_has(cj_text(o,"stdout"),"earlier turn") && h_has(cj_text(o,"stdout"),"saved earlier report"),j_dump(o));
    let cross1="fn main(){let c=db_request(\"worker_collect\");db_add(c,db_int(1));if db_rpc(c){return 1;}let e=db_error();db_io(0,1,e,db_len(e));db_io(0,1,\"\\n\",1);let w=worker_get(1);if !w || !worker_equal(worker_status(w),\"done\"){return 2;}let r=worker_result(w);db_io(0,1,db_word(r),db_bytes(r));return 0;}";
    o=ct_continued(ct_execute(cross1,"cross-turn-w1",0));
    h_assert(!cj_get(o,"views") && !h_has(j_dump(o),h_repeat("a",64)) &&
        h_has(cj_text(o,"stdout"),"earlier turn") && h_has(cj_text(o,"stdout"),"clouds visible"),j_dump(o));
    ct_pass("worker lifecycle enforces repeat guard, screenshot validation, non-resumability and cross-turn isolation");
}
fn dt_handoff(frame){
    let src="fn main(){return !delegate_start(\"visual\",\"desktop\",\"check tab\",\"title visible\",5);}";
    let first=dt_claim(src,"drain-owner");ct_command(dt_open(first),"delegate_input");dt_agent(0);
    let swap=h_cat3("fn main(){if !worker_cancel(",h_int(first),"){return 1;}if !delegate_start(\"visual\",\"desktop\",\"read new tab\",\"visible\",4){return 2;}return !delegate_start(\"analysis\",\"text\",\"check text\",\"short report\",1);}");
    ct_continued(ct_execute(swap,"drain-queue",0));
    let active=ct_one(j_int(first));let plan=dt_schedule(active);
    let jobs=j_need(plan,"start");let cancel=j_need(plan,"cancel");
    h_assert(j_count(cancel)==1 && j_value(j_at(cancel,0))==first && j_count(jobs)==1,j_dump(plan));
    let text=cj_int(j_at(jobs,0),"id");
    ct_command(dt_action(ct_command(dt_open(text),"delegate_model"),"Ready."),"done");dt_agent(0);
    plan=dt_schedule(active);h_assert(!j_count(j_need(plan,"start")),"Second display claim raced an active runner");
    plan=dt_schedule(j_array());jobs=j_need(plan,"start");h_assert(j_count(jobs)==1,j_dump(plan));
    let id=cj_int(j_at(jobs,0),"id");
    let w=ct_transition("delegate_seen",ct_command(dt_open(id),"delegate_input"),0,0);
    w=ct_command(dt_action(w,"[\"done\",\"new tab\"]"),"delegate_save");
    ct_command(ct_transition("delegate_saved",w,"frame",frame),"done");dt_agent(0);
    ct_pass("cancelling a display owner defers replacement until release while text still runs");

    // Age the completed record in this fixture instead of sleeping five minutes.
    cw_config=ct_config;h_assert(ag_open() && flexdb_begin(cw_db),"Cannot edit test clock");
    let row=dg_row(id);let scope=dg_load(id);j_set(scope,"start_ms",j_int(net_now()-301000));
    let values=ag_values(row);ag_replace(values,1,flexdb_text(cw_db,j_dump(scope)));
    h_assert(!dg_allowed(ct_config,scope) && flexdb_update(dg_table(),flexdb_rowid(row),values) && flexdb_commit(cw_db),"Cannot age completed fixture");
    cw_close();
    let collect=h_cat3("fn main(){return !delegate_wait(",h_int(id),");}");
    let result=ct_continued(ct_execute(collect,"drain-collect",0));
    h_assert(j_count(j_need(result,"views"))==1 && h_has(cj_text(result,"stdout"),"new tab"),j_dump(result));
    j_set(ct_config,"delegation_target",j_string("android"));
    result=ct_continued(ct_execute(collect,"drain-disconnected",0));
    h_assert(!cj_get(result,"views"),"Evidence survived loss of the display grant");
    j_set(ct_config,"delegation_target",j_string("desktop"));
    ct_pass("completion evidence outlives the execution timer only with a current screen grant");
}
fn dt_parallel(){
    let previous=ct_config;ct_config=c_json(j_dump(previous));dt_agent(0);
    j_set(ct_config,"permissions",ct_grants(j_bool(1)));
    j_set(ct_config,"desktop",j_bool(ct_desktop));j_set(ct_config,"local_browser",j_bool(!ct_desktop));
    j_set(ct_config,"browser_control",j_bool(1));j_set(ct_config,"parallel_browsers",j_bool(1));
    j_set(ct_config,"delegation_turn",j_string("many-tabs"));
    let sessions=j_object();j_set(ct_config,"browser_sessions",sessions);
    let i=1;
    while i<=3{
        let screen=j_object();j_set(screen,"turn",j_string("many-tabs"));j_set(screen,"saved",j_bool(i==2));
        j_set(screen,"display",j_string(h_cat("display-",h_int(i))));j_set(sessions,h_int(i),screen);i=i+1;
    }
    let source="fn main(){if browser_open(4) || browser_start(0,\"x\",\"y\",1) || delegate_start(\"visual\",\"browser\",\"guess tab\",\"no\",1) || delegate_start(\"visual\",\"desktop\",\"guess tab\",\"no\",1){return 1;}let i=1;while i<=3{if !browser_start(i,\"check page\",\"report title\",5){return i+1;}i=i+1;}return browser_start(1,\"race\",\"fail\",1);}";
    ct_continued(ct_execute(source,"three-browsers",0));
    let plan=dt_schedule(j_array());let jobs=j_need(plan,"start");h_assert(j_count(jobs)==3,j_dump(plan));
    let running=j_array();let progress=j_array();i=0;
    while i<3{
        let id=cj_int(j_at(jobs,i),"id");j_push(running,j_int(id));
        let w=ct_command(dt_open(id),"delegate_input");let input=j_need(w,"command");
        h_assert(cj_int(input,"browser_slot")==i+1 && h_equal(cj_text(input,"display"),h_cat("display-",h_int(i+1))),j_dump(input));
        w=ct_command(ct_transition("delegate_seen",w,0,0),"delegate_model");
        let model=j_need(w,"command");h_assert(cj_int(model,"browser_slot")==i+1 && h_equal(cj_text(model,"display"),cj_text(input,"display")),j_dump(model));
        if ct_desktop{h_assert(h_has(cj_text(j_need(model,"body"),"instructions"),"saved Firefox profile")==(i==1),"Wrong browser profile policy");}
        j_push(progress,w);i=i+1;
    }
    ct_pass("three browsers claimed together with distinct input, screen and profile bindings");
    // Close/reopen just the middle slot while all three models are responding.
    dt_agent(0);j_set(j_need(sessions,"2"),"display",j_string("replacement"));
    plan=dt_schedule(running);let cancelled=j_need(plan,"cancel");
    h_assert(j_count(cancelled)==1 && j_value(j_at(cancelled,0))==j_value(j_at(running,1)),j_dump(plan));
    i=0;
    while i<3{
        dt_agent(j_value(j_at(running,i)));
        let action="[\"tap\",12,19,10]";if ct_desktop{action="[\"click\",12,19,10]";}
        let w=dt_action(j_at(progress,i),action);
        if i==1{ct_command(w,"done");}
        else{
            let cmd=j_need(ct_command(w,"delegate_input"),"command");
            h_assert(cj_int(cmd,"browser_slot")==i+1 && h_equal(cj_text(cmd,"display"),h_cat("display-",h_int(i+1))),"A click moved between sessions");
            w=ct_command(ct_transition("delegate_seen",w,0,0),"delegate_model");
            w=ct_command(dt_action(w,"[\"done\",\"page title\"]"),"delegate_save");
            h_assert(cj_int(j_need(w,"command"),"browser_slot")==i+1,"Wrong evidence destination");
            let frame=c_json("{\"type\":\"image\",\"width\":960,\"height\":540}");
            if !ct_desktop{j_set(frame,"width",j_int(540));j_set(frame,"height",j_int(960));}
            j_set(frame,"image_id",j_string(h_repeat(h_int(i+1),64)));
            ct_command(ct_transition("delegate_saved",w,"frame",frame),"done");
        }
        i=i+1;
    }
    dt_agent(0);
    let collect=h_cat3("fn main(){if !delegate_wait(",h_int(j_value(j_at(running,2))),"){return 1;}return !delegate_wait(");
    let r=ct_continued(ct_execute(h_cat3(collect,h_int(j_value(j_at(running,0))),");}"),"both-results",0));
    let views=cj_array(r,"views");
    h_assert(j_count(views)==2 && h_equal(cj_text(j_at(views,0),"image_id"),h_repeat("3",64)) &&
        h_equal(cj_text(j_at(views,1),"image_id"),h_repeat("1",64)),j_dump(r));
    j_set(j_need(sessions,"2"),"owner",j_int(99));j_set(j_need(sessions,"3"),"turn",j_string("another-turn"));
    ct_continued(ct_execute("fn main(){return browser_start(2,\"unowned\",\"test\",2) || browser_start(3,\"stale\",\"test\",2);}","browser-authority",0));
    ct_pass("replacing one browser rejects its pending click while siblings finish and return the right frames");
    ct_config=previous;return 0;
}
// Simulate a full call queue. Only the exact voice coordinator that
// suspended on a browser task can lend it a place in the worker pool.
fn dt_call_browser(){
    let previous=ct_config;let root=ct_root;
    ct_root=h_join(root,"voice");h_mkdir(h_join(ct_root,"files"));
    ct_config=j_object();j_set(ct_config,"workspace_file",j_string(h_join(ct_root,"agent.flexdb")));
    j_set(ct_config,"permissions",ct_grants(j_bool(1)));dt_agent(0);
    let n=1;
    while n<=3{
        let r=ct_request("voice_start",0);j_set(r,"authenticated",j_bool(1));
        j_set(r,"key",j_string(h_cat("@voice/",h_repeat(h_int(n),36))));j_set(r,"text",j_string(h_cat("Request ",h_int(n))));
        let out=ct_call(9,r);h_assert(cj_int(out,"id")==n,j_dump(out));n=n+1;
    }
    let plan=dt_schedule(j_array());h_assert(j_count(j_need(plan,"start"))==3,j_dump(plan));
    dt_agent(1);j_set(ct_config,"voice_browser",j_int(2));j_set(ct_config,"delegation_turn",j_string("voice-1"));
    j_set(ct_config,"local_browser",j_bool(1));j_set(ct_config,"browser_control",j_bool(1));
    let sessions=c_json("{\"2\":{\"turn\":\"voice-1\",\"owner\":1,\"display\":\"south\",\"saved\":true},\"3\":{\"turn\":\"voice-2\",\"owner\":2,\"display\":\"east\",\"saved\":true}}");
    j_set(ct_config,"browser_sessions",sessions);
    let forbidden="fn main(){return worker_start(\"bad\",\"task\") || delegate_start(\"analysis\",\"text\",\"no\",\"no\",1) || browser_start(3,\"bad\",\"wrong display\",1) || worker_cancel(2);}";
    ct_continued(ct_execute(forbidden,"unauthorized",0));
    let source="fn main(){let id=browser_start(2,\"check title\",\"report title\",5);if !id{return 1;}return !delegate_wait(id);}";
    let waiting=ct_execute(source,"south",0);h_assert(cj_int(waiting,"waiting_for")==4,j_dump(waiting));
    dt_agent(0);let r=ct_request("plan",0);j_set(r,"active",c_json("[1,2,3]"));
    j_set(r,"allowed",j_bool(1));j_set(r,"authenticated",j_bool(1));
    let watch=c_json("{\"id\":1,\"waiting_for\":4,\"key\":\"other\"}");j_set(r,"voice",ct_one(watch));
    h_assert(!j_count(j_need(ct_call(9,r),"start")),"Lent capacity to an unauthenticated call");
    j_set(watch,"key",j_string(h_cat("@voice/",h_repeat("1",36))));j_set(watch,"waiting_for",j_int(3));
    h_assert(!j_count(j_need(ct_call(9,r),"start")),"Lent capacity to an unrelated wait");
    j_set(watch,"waiting_for",j_int(4));plan=ct_call(9,r);
    let jobs=j_need(plan,"start");h_assert(j_count(jobs)==1 && cj_int(j_at(jobs,0),"id")==4,j_dump(plan));
    let w=ct_command(dt_open(4),"delegate_input");let input=j_need(w,"command");
    h_assert(cj_int(input,"owner")==1 && cj_int(input,"browser_slot")==2 && h_equal(cj_text(input,"display"),"south"),j_dump(input));
    w=ct_command(ct_transition("delegate_seen",w,0,0),"delegate_model");
    w=ct_command(dt_action(w,"[\"done\",\"title checked\"]"),"delegate_save");
    let frame=c_json("{\"type\":\"image\",\"width\":540,\"height\":960}");
    j_set(frame,"image_id",j_string(h_repeat("4",64)));ct_command(ct_transition("delegate_saved",w,"frame",frame),"done");
    dt_agent(2);j_set(ct_config,"voice_browser",j_int(3));j_set(ct_config,"delegation_turn",j_string("voice-2"));
    let other=ct_continued(ct_execute("fn main(){return delegate_wait(4)!=0;}","foreign",0));
    h_assert(!cj_get(other,"views") && !h_has(j_dump(other),"title checked"),"Siblings saw another call worker's result");
    dt_agent(1);j_set(ct_config,"voice_browser",j_int(2));j_set(ct_config,"delegation_turn",j_string("voice-1"));
    let out=ct_continued(ct_execute(source,"south",4));
    h_assert(j_count(cj_array(out,"views"))==1 && h_has(cj_text(out,"stdout"),"title checked"),j_dump(out));
    ct_pass("only the suspended voice parent can lend its place and collect its own browser frame");
    ct_continued(ct_execute("fn main(){return !browser_start(2,\"next\",\"check\",5);}","next",0));
    dt_agent(0);let stop=ct_request("cancel",0);j_set(stop,"id",j_int(1));
    h_assert(cj_int(ct_call(9,stop),"changed"),"Cannot stop the voice coordinator");
    plan=dt_schedule(c_json("[2,3]"));
    h_assert(!j_count(j_need(plan,"start")),"Cancelled parent left a runnable browser task");
    ct_command(dt_open(5),"done");
    ct_pass("cancelling a voice request revokes its browser even before native cleanup");
    ct_config=previous;ct_root=root;return 0;
}
fn dt_many(){
    // Simulate frequent use in one chat. Ordinary jobs retain their slots,
    // finished delegated jobs never restart, and old reports stay readable.
    let src="fn main(){let i=0;while i<8{let id=delegate_start(\"analysis\",\"text\",\"test\",\"done\",1);if !id || !worker_cancel(id){return 1;}i=i+1;}return 0;}";
    let i=0;while i<8{ct_continued(ct_execute(src,h_cat("batch-",h_int(i)),0));i=i+1;}
    ct_continued(ct_execute("fn main(){if worker_cancel(1) || !worker_equal(worker_status(worker_get(1)),\"done\"){return 1;}if !worker_start(\"normal\",\"task\"){return 2;}if db_count(worker_list())!=9{return 3;}if db_get(\"collie_delegates\",1){return 4;}return 0;}","ordinary",0));
    ct_pass("more than 64 one-shot tasks preserve durable worker slots, bounded lists and immutable results");
    let wrong="fn main(){if delegate_wait(0) || !worker_equal(db_error(),\"Unknown delegated task.\"){return 3;}let general=worker_start(\"reader\",\"wait\");if !general || delegate_wait(general) || !worker_equal(db_error(),\"Unknown delegated task.\"){return 1;}if delegate_wait(999999) || !worker_equal(db_error(),\"Unknown delegated task.\"){return 2;}return 0;}";
    ct_continued(ct_execute(wrong,"wait-wrong-type",0));
    ct_pass("unknown and general IDs return errors without pausing or terminating the VM");
}
fn dt_bad(text,scope){h_assert(!dg_decision(scope,"find clouds",text),h_cat("Accepted invalid action ",text));return 0;}
fn dt_browser(){
    if ct_desktop{return 0;}
    dt_agent(0);
    let grants=ct_grants(j_bool(1));j_set(ct_config,"permissions",grants);
    j_set(grants,"screen_capture",j_bool(0));j_set(grants,"accessibility",j_bool(0));
    j_set(ct_config,"delegation_turn",j_string("browser-turn"));
    j_set(ct_config,"delegation_target",j_string("browser"));j_set(ct_config,"local_browser",j_bool(1));
    let source="fn main(){if delegate_start(\"visual\",\"browser\",\"find clouds\",\"title visible\",9){return 0;}let e=db_error();db_io(0,1,e,db_len(e));return 0;}";
    h_assert(h_has(ct_vm(source),"not shared"),"A visible browser implied profile access");
    j_set(ct_config,"browser_control",j_bool(1));
    j_set(grants,"internet",j_bool(0));h_assert(h_has(ct_vm(source),"denied: internet"),"Browser bypassed Internet permission");
    j_set(grants,"internet",j_bool(1));
    let id=dt_claim(source,"browser-approved");
    let w=ct_command(dt_open(id),"delegate_input");
    let packet=j_need(j_need(w,"command"),"packet");
    h_assert(h_equal(j_dump(j_need(packet,"browser_action")),"[\"wait\",0]") && !cj_get(packet,"operation"),j_dump(packet));
    w=ct_command(ct_transition("delegate_seen",w,0,0),"delegate_model");
    let body=j_need(j_need(w,"command"),"body");
    h_assert(h_has(cj_text(body,"instructions"),"Collie Browser") && h_has(j_dump(body),"input_image"),"Incorrect browser context");
    w=ct_command(dt_action(w,"[\"key\",\"ctrl+l\",100]"),"delegate_input");
    packet=j_need(j_need(w,"command"),"packet");
    h_assert(!cj_get(packet,"args") && !cj_get(packet,"op") && h_has(j_dump(j_need(packet,"browser_action")),"ctrl+l"),"Browser gesture escaped");
    w=ct_command(ct_transition("delegate_seen",w,0,0),"delegate_model");
    j_set(ct_config,"browser_control",j_bool(0));
    ct_command(dt_action(w,"[\"type\",\"clouds\",100]"),"done");
    dt_agent(0);
    ct_pass("Only a live turn grant and Internet permission allow the browser. No Accessibility or phone capture needed");
}
fn dt_validation(){
    let desktop=c_json("{\"role\":\"visual\",\"target\":\"desktop\"}");
    let android=c_json("{\"role\":\"visual\",\"target\":\"android\"}");
    dt_bad("[\"click\",960,55,0]",desktop);dt_bad("[\"click\",1,true,500]",desktop);
    let browser=c_json("{\"role\":\"visual\",\"target\":\"browser\"}");
    dt_bad("[\"type\",\"unrequested\",30]",browser);dt_bad("[\"key\",\"home\",0]",browser);
    dt_bad("[\"key\",\"ctrl+v\",0]",browser);dt_bad("[\"tap\",540,0,0]",browser);
    dt_bad("[\"swipe\",40,90,20,960,100]",browser);dt_bad("[\"click\",2,3,400]",browser);
    h_assert(dg_decision(browser,"find clouds","[\"type\",\"clouds\",10]") &&
        dg_decision(browser,"find clouds","[\"tap\",539,959,0]"),"Browser text or valid point rejected");
    dt_bad("[\"tap\",1,960,250]",android);dt_bad("[\"tap\",1.5,52,10]",android);
    dt_bad("[\"tap\",1,52,2001]",android);dt_bad("[\"tap\",1,52,-1]",android);
    dt_bad("[\"tap\",20,200,0]",desktop);dt_bad("[\"click\",1,2,3]",android);
    dt_bad("[\"swipe\",40,90,40,90,100]",android);dt_bad("[\"swipe\",539,959,540,0,511]",android);
    dt_bad("[\"type\",\"clouds\",0]",android);dt_bad("[\"type\",\"unknown\",0]",desktop);
    dt_bad("[\"key\",\"ctrl+shift+t\",0]",desktop);dt_bad("[\"type\",\"a\\nb\",10]",desktop);
    dt_bad("[\"done\",\"\"]",android);dt_bad("[\"done\",\"yes\"] [\"tap\",1,1,1]",android);
    dt_bad("fn main(){phone_open_app(\"Clock\");}",android);
    dt_bad("[\"scroll\",0,10]",desktop);dt_bad("[\"click\",3,4,0,10]",desktop);
    dt_bad("[[\"click\",27,517,2000],[\"click\",28,518,2000]]",desktop);
    dt_bad("[[[\"click\",27,517,2000]]]",desktop);
    h_assert(dg_decision(desktop,"test","[[\"click\",27,517,2000]]"),"Lost a single wrapped decision");
    h_assert(dg_decision(desktop,"find clouds","[\"type\",\"clouds\",10]"),"Goal text rejected");
    let a=dg_decision(android,"x","[\"swipe\",539,959,0,0,15]");let p=dg_packet(android,a);
    h_assert(cj_int(p,"op")==8 && cj_int(p,"a")==539*1024+959 && cj_int(p,"b")==0,"Swipe conversion failed");
    j_set(android,"target",j_string("this_phone"));p=dg_packet(android,a);
    h_assert(h_equal(cj_text(p,"operation"),"phone_swipe") && h_equal(j_dump(j_need(p,"args")),"[539,959,0,0,15]"),"Local swipe conversion failed");
    ct_pass("strict per-target pixel actions, text, wait and bounds checks");
}
fn main(argc,argv){
    ct_init(argc,argv);dt_validation();dt_agent(0);
    j_set(ct_config,"delegation_turn",j_string("unique-turn"));
    j_set(ct_config,"delegation_target",j_string("desktop"));j_set(ct_config,"box_live",j_bool(1));
    let grants=ct_grants(j_bool(1));j_set(ct_config,"permissions",grants);
    let source="fn main(){let a=delegate_start(\"visual\",\"desktop\",\"find clouds\",\"title visible\",5);if !a{return 1;}let b=delegate_start(\"analysis\",\"text\",\"check words\",\"spelling\",1);if !b{return 2;}if !delegate_wait(a){return 3;}if !delegate_wait(b){return 4;}return 0;}";
    let t=ct_begin(source,"parent");let o=ct_observe(t);h_assert(cj_int(o,"waiting_for")==1,j_dump(o));
    t=ct_command(ct_transition("observation",t,"observation",o),"wait");
    h_assert(h_has(j_dump(j_need(t,"cards")),"Terra · Container desktop"),"Delegation missing from the main chat");
    t=ct_command(ct_transition("next",t,0,0),"wait");h_assert(!j_count(j_need(t,"cards")),"Duplicate progress on wait");
    let plan=dt_schedule(j_array());h_assert(j_count(j_need(plan,"start"))==2,j_dump(plan));
    let prompt=ct_request("body",0);j_set(prompt,"messages",j_array());let body=ct_call(1,prompt);
    h_assert(h_equal(cj_text(body,"model"),"gpt-6.3-astra") && h_has(cj_text(body,"instructions"),"delegate(\"visual\",\"desktop\""),"Coordinator dispatch missing");
    let parallel=dt_open(2);let cmd=j_need(ct_command(parallel,"delegate_model"),"command");
    body=j_need(cmd,"body");let raw=j_dump(body);
    h_assert(!h_has(raw,"input_image") && !h_has(raw,"clouds") && !h_has(raw,"controlled fixture") && h_has(raw,"check words"),"Worker context escaped");
    ct_command(dt_action(parallel,"Words look good."),"done");
    ct_pass("concurrent visual and text-only workers have isolated contexts");
    let w=dt_open(1);cmd=j_need(ct_command(w,"delegate_input"),"command");
    h_assert(cj_int(j_need(cmd,"packet"),"op")==6,"Expected observation first");
    j_set(ct_config,"box_saved",j_bool(1));
    w=ct_transition("delegate_seen",w,0,0);body=j_need(j_need(ct_command(w,"delegate_model"),"command"),"body");
    let instructions=cj_text(body,"instructions");
    h_assert(h_has(instructions,"saved Firefox profile") && h_has(instructions,"user takeover") && h_has(instructions,"login, CAPTCHA, credentials") && !h_has(instructions,"guest browser"),"Incorrect saved Firefox scope");
    j_set(ct_config,"box_saved",j_bool(0));
    h_assert(h_equal(cj_text(body,"model"),"gpt-6.1-terra") && h_equal(cj_text(body,"service_tier"),"priority") &&
        h_equal(cj_text(cj_get(body,"reasoning"),"effort"),"medium") && !j_count(j_need(body,"tools")) && !cj_int(body,"store") &&
        h_has(j_dump(body),"input_image") && !h_has(j_dump(body),"unique-turn"),"Wrong model, tools or screen context");
    w=dt_action(w,"[\"click\",412,210,350]");let p=j_need(j_need(ct_command(w,"delegate_input"),"command"),"packet");
    h_assert(cj_int(p,"op")==2 && cj_int(p,"a")==412 && cj_int(p,"b")==210 && cj_int(p,"wait_ms")==350,"Wrong click");
    w=ct_transition("delegate_seen",w,"stale",j_bool(1));ct_command(w,"delegate_model");
    instructions=cj_text(j_need(j_need(w,"command"),"body"),"instructions");
    h_assert(h_has(instructions,"guest browser signed out") && !h_has(instructions,"saved Firefox profile"),"Profile access outlived its grant");
    h_assert(h_has(j_dump(j_need(w,"command")),"Input") || h_has(j_dump(j_need(w,"command")),"rejected"),"Missing stale warning");
    w=dt_action(w,"[\"click\",275,90,100]");w=ct_transition("delegate_seen",w,0,0);
    w=ct_command(dt_action(w,"[\"done\",\"clouds visible\"]"),"delegate_save");
    let frame=c_json("{\"type\":\"image\",\"width\":960,\"height\":540}");j_set(frame,"image_id",j_string(h_repeat("a",64)));
    ct_command(ct_transition("delegate_saved",w,"frame",frame),"done");dt_agent(0);
    t=ct_command(ct_transition("next",t,0,0),"vm");o=ct_continued(ct_observe(t));
    h_assert(h_has(cj_text(o,"stdout"),"clouds visible") && h_has(cj_text(o,"stdout"),"Words look good.") && j_count(j_need(o,"views"))==1,j_dump(o));
    t=ct_command(ct_transition("observation",t,"observation",o),"model");
    let pending=j_dump(j_need(j_need(t,"state"),"messages"));
    h_assert(h_has(pending,"Words look good.") && h_has(pending,"clouds visible") && h_has(pending,h_repeat("a",64)) && !h_has(pending,"unique-turn"),"Incomplete coordinator evidence");
    ct_pass("stale click skipped, fresh action and final screenshot returned to Astra");
    let bad="fn main(){if delegate_start(\"visual\",\"android\",\"test\",\"done\",5) || delegate_start(\"visual\",\"desktop\",\"test\",\"done\",65) || worker_send(1,\"restart\"){return 1;}return 0;}";
    ct_continued(ct_execute(bad,"wrong-target",0));
    dt_agent(2);ct_continued(ct_execute("fn main(){return delegate_start(\"analysis\",\"text\",\"bad\",\"done\",1);}","recursive",0));dt_agent(0);
    j_set(grants,"workers",j_bool(0));
    ct_continued(ct_execute("fn main(){return delegate_start(\"visual\",\"desktop\",\"test\",\"done\",2);}","denied",0));
    j_set(grants,"workers",j_bool(1));
    ct_pass("wrong device, excessive budget, nested job, revoked permission and retasking denied");
    let start="fn main(){return !delegate_start(\"visual\",\"desktop\",\"test\",\"done\",2);}";
    ct_continued(ct_execute(start,"cancel",0));plan=dt_schedule(j_array());h_assert(j_count(j_need(plan,"start"))==1,j_dump(plan));
    let direct="";if ct_desktop{direct="if desktop_click(1,1){return 2;}";}
    ct_continued(ct_execute(h_cat3("fn main(){if delegate_start(\"visual\",\"desktop\",\"test\",\"done\",2){return 1;}",direct,"return 0;}"),"busy",0));
    w=ct_transition("delegate_seen",dt_open(3),0,0);dt_agent(0);
    j_set(ct_config,"delegation_turn",j_string("other-turn"));plan=dt_schedule(ct_one(j_int(3)));
    h_assert(j_count(j_need(plan,"cancel"))==1,j_dump(plan));dt_agent(3);
    ct_command(dt_action(w,"[\"click\",10,15,0]"),"done");
    ct_pass("single owner, turn expiry and cancellation reject in-flight actions");
    dt_agent(0);ct_continued(ct_execute(start,"blocked",0));dt_schedule(j_array());
    w=ct_transition("delegate_seen",dt_open(4),0,0);
    let tool=ct_program("fn main(){return 0;}","malicious");j_set(tool,"decision_model",j_string("gpt-6.1-terra"));
    ct_command(ct_transition("delegate_reply",w,"reply",tool),"done");dt_agent(0);
    ct_continued(ct_execute(start,"budget",0));dt_schedule(j_array());w=ct_transition("delegate_seen",dt_open(5),0,0);
    w=ct_transition("delegate_seen",dt_action(w,"[\"wait\",400]"),0,0);
    w=ct_command(dt_action(w,"[\"click\",12,13,0]"),"delegate_save");h_assert(h_equal(cj_text(j_need(w,"state"),"outcome"),"blocked"),"Budget ignored");
    ct_command(ct_transition("delegate_saved",w,"frame",frame),"done");
    ct_pass("specialists have no VM, no nested tool calls and a hard decision budget");
    dt_permissions();dt_recovery(frame);dt_response_gate();dt_lifecycle(frame);dt_handoff(frame);dt_browser();dt_parallel();dt_call_browser();dt_many();
    return ct_done(j_object(),"delegation-report.json");
}
