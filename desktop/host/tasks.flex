import "delegation.flex";
import "admin.flex";
import "launcher.flex";
import "idle-summary.flex";
import "../../providers/socket.flex";

fn st_close_socket(task){
    let socket=cj_int(task,"codex_socket");
    if socket{cws_close(socket);sh_n(task,"codex_socket",0);}
    return 0;
}
fn st_dispose(task){st_close_socket(task);if h_equal(cj_text(task,"stage"),"opening"){sl_app_clear(task);}if h_equal(cj_text(task,"stage"),"admin"){sb_stop();}let output=cj_get(task,"output_fd");if output && j_value(output)>=0{h_close(j_value(output));sh_n(task,"output_fd",-1);}let slot=cj_int(task,"network_slot");if slot{cn_close(slot);sh_n(task,"network_slot",0);}return 0;}
fn st_live(task,display){if cj_int(task,"cancelled"){return 0;}let data=j_object();if cj_int(task,"id"){let workers=sv_get("worker_streams");if !workers{workers=j_object();}j_set(workers,h_int(cj_int(task,"id")),display);j_set(sv,"worker_streams",workers);j_set(data,"worker_streams",workers);}else{sh_s(data,"stream",cj_text(display,"text"));j_set(data,"live",display);}return sv_update(data);}
fn st_clear_live(task){let data=j_object();if cj_int(task,"id"){let workers=sv_get("worker_streams");if !workers{workers=j_object();}workers=sh_without(workers,h_int(cj_int(task,"id")));j_set(sv,"worker_streams",workers);j_set(data,"worker_streams",workers);}else{sh_s(data,"stream","");j_set(data,"live",j_object());}return sv_update(data);}
fn st_show_prompt(){let prompts=sh_array(sv,"prompts");let next=j_array();let i=0;while i<j_count(prompts){let pending=j_at(prompts,i);let task=sv_task(cj_int(pending,"agent_id"));let value=cj_get(sv_get("permissions"),cj_text(pending,"key"));if task && !cj_int(task,"cancelled") && value && j_kind(value)==2 && h_equal(j_value(value),"ask"){j_push(next,pending);}i=i+1;}j_set(sv,"prompts",next);let request=j_object();if j_count(next){request=j_at(next,0);}let data=j_object();j_set(data,"permission_request",request);return sv_update(data);}
fn st_fail(task,message,cancelled){st_dispose(task);sh_s(task,"stage","transition");sh_s(task,"action","failure");let event=j_object();sh_s(event,"error",message);sh_b(event,"cancelled",cancelled);j_set(task,"event",event);se=0;return 0;}
fn st_next(task,action,event){sh_s(task,"stage","transition");sh_s(task,"action",action);if !event{event=j_object();}j_set(task,"event",event);return 0;}
fn st_finish(task,error){let id=cj_int(task,"id");st_dispose(task);sd_release(task);if error && h_len(error){sv_notice(error);}j_set(sv,"tasks",sh_without(sv_tasks(),h_int(id)));st_clear_live(task);sv_update(sh_b(j_object(),"account_busy",j_count(sv_tasks())>0));st_show_prompt();sh_b(sv,"schedule_needed",1);if !id{let data=j_object();sh_b(data,"busy",0);sh_s(data,"stream","");j_set(data,"live",j_object());sh_s(data,"status","");let pending=cj_get(sv_get("state"),"pending_execution");sh_b(data,"continuation",pending && j_kind(pending)!=0);sv_update(sv_timing(data));sv_save();}return 0;}
fn st_steer_id(task){
    if !task || cj_int(task,"id") || cj_int(task,"cancelled"){return "";}
    if h_equal(cj_text(task,"stage"),"transition") && h_equal(cj_text(task,"action"),"failure"){return "";}
    return cj_text(cj_get(task,"command"),"steer_id");
}
fn st_steer(command){
    let task=sv_task(0);let run=st_steer_id(task);let state=cj_get(task,"state");
    let text=h_trim(cj_text(command,"text"));let thread=cj_int(command,"thread_id");
    // A paired web client must never redirect a native run with access to
    // local approval dialogs or desktop-only capabilities.
    if !h_len(run) || !h_equal(cj_text(command,"steer_id"),run) || (hub_from_web && !cj_int(task,"web")) ||
       !cj_get(command,"thread_id") || j_kind(cj_get(command,"thread_id"))!=1 ||
       thread!=cj_int(state,"active_thread") || !h_len(text) || h_len(text)>32768 ||
       j_count(sh_array(task,"updates"))>=8{
        if !hub_from_web{
            let packet=sv_request("update");sh_s(packet,"unsent",text);sh_n(packet,"unsent_thread",thread);sv_emit(packet);
        }
        return sh_fail("This update wasn’t sent. Check the current reply and try again.");
    }
    j_push(cj_array(task,"updates"),j_string(text));
    if h_equal(cj_text(state,"phase"),"model"){
        st_dispose(task);st_clear_live(task);st_next(task,"steer",0);
    }
    // Acknowledge the edit now, even when a tool is waiting for its result.
    return sv_update(sh_b(j_object(),"busy",1));
}
fn st_apply(task,state,cards){if cj_int(task,"id"){return 1;}
    let prior=cj_get(sv_get("state"),"pending_execution");let current=cj_get(state,"pending_execution");
    let completed=prior && j_kind(prior)==4 && (!current || j_kind(current)!=4);
    j_set(sv,"state",state);if j_count(cards){let stamp=sh_clock();if stamp<=sv_n("last_activity"){stamp=sv_n("last_activity")+1;}sh_n(sv,"last_activity",stamp);}if !sv_save(){return 0;}
    if completed{syscall(87,h_join(sv_s("root"),"vm-0.checkpoint"),0,0,0,0,0);}
    if j_count(cards){let packet=sv_request("append");j_set(packet,"append_cards",cards);sv_emit(packet);}let updateentry=h_equal(cj_text(state,"phase"),"done") || h_equal(cj_text(state,"phase"),"failed");let images=0;let i=0;while i<j_count(cards){let card=j_at(cards,i);if h_equal(cj_text(card,"kind"),"user"){updateentry=1;}if h_equal(cj_text(card,"kind"),"image") || cj_get(cj_get(card,"observation"),"views"){images=1;}i=i+1;}if updateentry && !sv_session_entry(){return 0;}let limits=sv_call(6,-1,sh_copy(state));if !limits{return 0;}let data=j_object();let pending=cj_get(state,"pending_execution");sh_b(data,"continuation",pending && j_kind(pending)!=0);let usage=cj_get(limits,"usage");sh_n(data,"used",cj_int(usage,"total_tokens"));sh_n(data,"total",cj_int(limits,"usable_context_window"));sh_b(data,"estimated",c_flag(usage,"estimated"));sv_update(data);if images{sv_facts();}return !se;}
fn st_new(id,action,state,event){let task=j_object();sh_n(task,"id",id);if !id{sh_s(task,"turn",sh_id());sh_b(task,"web",hub_from_web);}sh_s(task,"stage","transition");sh_s(task,"action",action);j_set(task,"state",state);if !event{event=j_object();}j_set(task,"event",event);sh_b(task,"cancelled",0);j_set(sv_tasks(),h_int(id),task);return task;}
fn st_start(action,event){st_idle_cancel();if sv_task(0){return sh_fail("A conversation task is already running");}if h_equal(cj_text(sv_get("state"),"phase"),"script_paused") && !h_equal(action,"resume") && !h_equal(action,"discard_script"){return sh_fail("Resume or stop the paused script first.");}
    let reply=h_equal(action,"begin") || h_equal(action,"retry_reply");if reply && !sa_authenticated(){return sh_fail("Sign in with ChatGPT before sending a message");}st_new(0,action,sv_get("state"),event);let data=j_object();let thread=cj_int(sv_get("state"),"active_thread");if reply{thread=cj_int(event,"thread_id");}sh_n(data,"reply_thread",thread);sh_b(data,"busy",1);sh_b(data,"account_busy",1);sv_update(data);return 1;}
fn st_schedule(recover){if sv_n("closing"){return 0;}let request=sv_request("plan");let active=j_array();let fields=j_value(sv_tasks());let i=0;while i<h_count(fields){let task=load64(h_at(fields,i)+8);if cj_int(task,"id"){j_push(active,j_int(cj_int(task,"id")));}i=i+1;}j_set(request,"active",active);sh_b(request,"recover",recover);let grant=cj_get(sv_get("permissions"),"workers");sh_b(request,"allowed",grant && j_kind(grant)==5 && j_value(grant));sh_b(request,"authenticated",sa_authenticated());let plan=sv_call(9,-1,request);if !plan{return 0;}let cancel=sh_array(plan,"cancel");i=0;while i<j_count(cancel){let task=sv_task(j_value(j_at(cancel,i)));if task{sh_b(task,"cancelled",1);}i=i+1;}let start=sh_array(plan,"start");i=0;while i<j_count(start){let entry=j_at(start,i);let event=j_object();j_set(event,"revision",j_get(entry,"revision"));st_new(cj_int(entry,"id"),"open_worker",j_object(),event);i=i+1;}if j_count(start){sv_update(sh_b(j_object(),"account_busy",1));}let workers=sh_array(plan,"workers");let encoded=j_dump(workers);if !h_equal(encoded,sv_s("last_workers")){sh_s(sv,"last_workers",encoded);let data=j_object();j_set(data,"workers",workers);sh_s(data,"workers_error","");sv_update(data);}sh_n(sv,"schedule_at",net_now()+500);sh_b(sv,"schedule_needed",0);return 1;}
fn st_model(task,command,feedback){return st_model_run(task,command,feedback,0);}
fn st_model_run(task,command,feedback,retry){let delegate=h_equal(cj_text(command,"kind"),"delegate_model");sh_b(task,"delegated",delegate);
    if !retry{
        j_set(task,"tried_accounts",j_array());
        let prov="codex";
        if cj_int(sv,"account_metadata") && (!sv_n("fixture_enabled") || sv_n("explicit_auth")){
            let now=sh_clock()/1000;let compact_cmd=c_flag(command,"compact");
            if sv_n("opencode_fallback"){
                if sa_ready_openai(){
                    sh_b(sv,"opencode_fallback",0);
                    sv_update(sv_account_facts());
                    sv_notice("Switched back to your saved OpenAI account.");
                }else if !compact_cmd && sa_opencode_ready(){
                    prov="opencode_go";
                }else{
                    sh_b(sv,"opencode_fallback",0);
                }
            }else if !j_count(sa_rows()){
                if !compact_cmd && sa_opencode_ready(){prov="opencode_go";}
            }else if sa_limit_until(sa_active())>now{
                if sa_failover(cj_array(task,"tried_accounts"),0,0){
                    sv_update(sv_account_facts());
                    sv_notice("Switched to the next saved OpenAI account after hitting a usage limit.");
                }else if !compact_cmd && sa_opencode_ready(){
                    sh_b(sv,"opencode_fallback",1);
                    sv_notice("All saved OpenAI logins hit usage limits; switched automatically to OpenCode Go (GLM-5.4).");
                    prov="opencode_go";
                }
            }
        }
        sh_s(task,"provider",prov);
        sh_b(task,"https_only",h_equal(prov,"opencode_go"));
    }
    let review=h_equal(cj_text(command,"kind"),"autoreview");j_set(task,"review_binding",command);sh_b(task,"autoreview",review);if review{feedback=1;}let request=j_object();let state=cj_get(task,"state");sh_n(request,"turn_started",cj_int(state,"turn_started"));let messages=sh_array(state,"messages");let op=cj_int(command,"engine_op");if feedback{messages=sh_array(command,"messages");op=1;sh_b(request,"feedback",1);sh_b(request,"script_review",cj_int(command,"script_review"));}j_set(request,"messages",messages);let body=0;if review || delegate{body=cj_get(command,"body");messages=j_array();}else{body=sv_call(op,cj_int(task,"id"),request);}if !body{return 0;}
    if (review || delegate) && h_equal(cj_text(task,"provider"),"opencode_go"){
        let freq=sv_request("format_request");j_set(freq,"body",body);body=sv_call(8,cj_int(task,"id"),freq);if !body{return 0;}
    }
    // Only the compaction response needs a second reference to the old window.
    if c_flag(command,"compact"){j_set(task,"response_messages",messages);}
    else{j_set(task,"response_messages",cj_null());}
    sh_b(task,"compact",c_flag(command,"compact"));sh_b(task,"feedback",feedback);let stream=j_object();sh_s(stream,"provider",cj_text(task,"provider"));sh_b(stream,"specialist",delegate);j_set(task,"stream",stream);if !cj_int(task,"id"){sv_update(sh_s(j_object(),"status",""));}
    return st_send(task,command,body);
}
fn st_send(task,command,body){
    if sv_n("fixture_enabled"){let fixture=sv_get("fixture");let scoped=cj_get(cj_get(fixture,"chats"),sh_leaf(sv_s("root")));if scoped{fixture=scoped;}let sequence=fixture;if j_kind(fixture)==4{if cj_int(task,"id"){sequence=cj_get(cj_get(fixture,"workers"),h_int(cj_int(task,"id")));}else{sequence=cj_get(fixture,"main");}}let index=cj_int(command,"response_index")+cj_int(task,"fixture_offset");if !sequence || j_kind(sequence)!=3 || index>=j_count(sequence){return sh_fail("Fixture response sequence is exhausted");}let entry=j_at(sequence,index);let events=cj_get(entry,"events");if !events{events=j_array();j_push(events,entry);}j_set(task,"response_events",events);sh_n(task,"response_at",0);sh_n(task,"next_at",net_now());sh_s(task,"stage","fixture");return 1;}
    return st_connect(task,body);
}
fn st_connect(task,body){
    let transport=st_transport(task);if !transport{return 0;}
    let data=j_dump(body);
    if !cj_int(task,"https_only") && !c_flag(transport,"https_only"){
        let socket=cws_begin(cj_int(task,"codex_socket"),transport,data);
        sh_n(task,"codex_socket",0);
        if socket<0{return sh_fail(cws_error);}
        if socket{
            sh_n(task,"codex_socket",socket);sh_b(j_get(task,"stream"),"websocket",1);
            sh_s(task,"stage","socket");return 1;
        }
    }
    return st_https(task,transport,data);
}
fn st_transport(task){
    let auth=0;
    if h_equal(cj_text(task,"provider"),"opencode_go"){
        auth=sa_opencode_auth();if !auth{return sh_fail("OpenCode Go credentials are unavailable");}
    }else if cj_get(task,"phone_ticket"){
        auth=sa_auth(cj_text(task,"phone_account"));if !auth{return 0;}
    }else{
        auth=sa_read_auth();if !auth{return 0;}
        if cj_int(task,"idle_summary") && !h_equal(cj_text(task,"summary_route"),sa_active()){return 0;}
        sh_s(task,"summary_route",sa_active());
    }
    let session=sh_leaf(sv_s("root"));
    if cj_get(task,"phone_ticket"){session=h_cat("phone-",cj_text(task,"session"));}
    let request=sv_request("authenticate");j_set(request,"auth",auth);sh_s(request,"session_id",session);sh_s(request,"request_id",sh_id());return sv_call(8,-1,request);
}
fn st_https(task,transport,data){
    cws_trace("HTTPS fallback");
    let slot=cn_start(cj_text(transport,"url"),cj_get(transport,"headers"),data,8388608,240000,0);
    if !slot{return 0;}
    cn_send_before(slot,cj_int(task,"send_before"));
    sh_b(task,"https_only",1);let stream=j_object();sh_s(stream,"provider",cj_text(task,"provider"));sh_b(stream,"specialist",cj_int(task,"delegated"));j_set(task,"stream",stream);sh_n(task,"network_slot",slot);
    sh_s(task,"stage","network");sh_s(task,"event_data","");return 1;
}
fn st_http_error(slot,provider){
    let error=http_client_error(load64(slot));if error{return error;}
    let status=cn_status(slot);
    if h_equal(provider,"opencode_go"){
        if status<200 || status>=300{
            let size=load64(slot+16);if size>65536{size=65536;}
            let body="";if size>0{body=h_slice(load64(slot+8),size);}
            co_set_tz(sc_utc_offset());
            return oc_http_error(status,body);
        }
        return 0;
    }
    if status==401{return "Codex login rejected; update your account login";}
    if status<200 || status>=300{
        let size=load64(slot+16);if size>65536{size=65536;}
        let body="";if size>0{body=h_slice(load64(slot+8),size);}
        co_set_tz(sc_utc_offset());
        return co_http_error(status,body);
    }
    return 0;
}
fn st_socket(task){
    let socket=cj_int(task,"codex_socket");let count=0;
    let deadline=cj_int(task,"send_before");
    if deadline && cws_pending_create(socket) && sh_clock()/1000>=deadline{return sh_fail("Request window ended.");}
    co_set_tz(sc_utc_offset());
    while count<32{
        co_last_limit=0;co_last_reset=0;
        let result=cws_step(socket);
        if result==-2{
            // The upgrade failed before response.create. Re-read the current
            // login and let cn_start copy the saved POST before releasing it.
            let transport=st_transport(task);let ok=0;
            if transport{ok=st_https(task,transport,cws_body(socket));}
            st_close_socket(task);return ok;
        }
        if result<0{if co_last_limit{sg_last_limit=1;sg_last_reset=co_last_reset;}return sh_fail(cws_error);}
        if !result{return 1;}
        let reply=st_feed(task,cws_data(socket));
        if reply!=1{return reply;}
        count=count+1;
    }
    return 1;
}
fn st_feed(task,raw){
    if cj_get(task,"phone_ticket"){return mr_event(task,raw);}
    let request=sv_request("stream");j_set(request,"stream",cj_get(task,"stream"));sh_s(request,"event_json",raw);sh_s(request,"provider",cj_text(task,"provider"));sh_b(request,"delegated",cj_int(task,"delegated"));sh_b(request,"compact",c_flag(task,"compact"));sh_b(request,"feedback",c_flag(task,"feedback"));if c_flag(task,"compact"){j_set(request,"messages",sh_array(task,"response_messages"));}let packet=sv_call(8,cj_int(task,"id"),request);if !packet{return 0;}j_set(task,"stream",j_get(packet,"stream"));if !cj_int(task,"idle_summary") && !cj_int(task,"autoreview") && !cj_int(task,"delegated"){st_live(task,j_get(packet,"display"));}if c_flag(packet,"complete"){
        if cj_int(task,"idle_summary"){
            st_dispose(task);j_set(task,"reply",j_need(packet,"reply"));sh_s(task,"stage","summarized");return 2;
        }
        if h_equal(cj_text(task,"provider"),"opencode_go"){sa_clear_limit("opencode_go");}else{sa_clear_limit(sa_active());}let event=j_object();j_set(event,"reply",j_get(packet,"reply"));let action="reply";if cj_int(task,"delegated"){action="delegate_reply";}if c_flag(task,"compact"){action="compacted";}if c_flag(task,"feedback"){action="feedback";}if cj_int(task,"autoreview"){action="reviewed";let binding=cj_get(task,"review_binding");j_set(event,"request_id",j_need(binding,"request_id"));j_set(event,"call_id",j_need(binding,"call_id"));j_set(event,"attempt",j_need(binding,"attempt"));}
        if h_equal(cj_text(task,"stage"),"socket"){cws_complete(cj_int(task,"codex_socket"));}
        else{st_dispose(task);}
        if h_equal(action,"reply") && !cj_int(task,"id") && h_equal(cj_text(task,"provider"),"codex"){sh_s(event,"summary_route",cj_text(task,"summary_route"));}
        st_clear_live(task);st_next(task,action,event);return 2;}return 1;}
// st_feed runs an engine step that also pumps the network. A final chunk can
// arrive during that step, after this pass took its snapshot of the buffer.
fn st_network(task){let slot=cj_int(task,"network_slot");let bytes=load64(slot+8);let at=load64(slot+56);let end=load64(slot+16);let start=at;let complete=0;let consumed=0;while at<end && !complete && consumed<32{if load8(bytes+at)==10{let n=at-start;if n>1048576{return sh_fail("Model stream line exceeds 1 MiB");}if n && load8(bytes+start+n-1)==13{n=n-1;}let line=h_slice(bytes+start,n);if h_starts(line,"data:"){let value=line+5;while load8(value)==32{value=value+1;}let old=cj_text(task,"event_data");let joined=value;if h_len(old){joined=h_cat3(old,"\n",value);}sh_s(task,"event_data",joined);}else if !n && h_len(cj_text(task,"event_data")){let raw=cj_text(task,"event_data");sh_s(task,"event_data","");let reply=st_feed(task,raw);if !reply{return 0;}if reply==2{complete=1;}consumed=consumed+1;}start=at+1;if !complete{store64(slot+56,start);}}at=at+1;}if !complete && end-start>1048576{return sh_fail("Model stream line exceeds 1 MiB");}if !complete && load64(slot+32) && at>=load64(slot+16){let prov=cj_text(task,"provider");if h_equal(prov,"opencode_go") && h_len(cj_text(task,"event_data")){let raw=cj_text(task,"event_data");sh_s(task,"event_data","");let reply=st_feed(task,raw);if !reply{return 0;}if reply==2{return 1;}}co_last_limit=0;co_last_reset=0;let error=st_http_error(slot,prov);if error{if co_last_limit{sg_last_limit=1;sg_last_reset=co_last_reset;}return sh_fail(error);}if h_equal(prov,"opencode_go") && h_len(cj_text(cj_get(task,"stream"),"finish_reason")){let fin=st_feed(task,"[DONE]");if !fin{return 0;}if fin==2{return 1;}}return sh_fail("Model stream ended before a completed response");}return 1;}
fn st_failover(task,stage,resets_at){
    if !(h_equal(stage,"socket") || h_equal(stage,"network") || h_equal(stage,"fixture")){return 0;}
    if cj_int(task,"cancelled"){return 0;}
    let stream=cj_get(task,"stream");
    if h_len(cj_text(stream,"text")) || h_len(cj_text(stream,"source")){return 0;}
    let tried=cj_array(task,"tried_accounts");let cur=cj_text(task,"provider");let next="";
    if h_equal(cur,"opencode_go"){
        sa_mark_limited("opencode_go",resets_at);
        if !sa_tried_has(tried,"opencode_go"){j_push(tried,j_string("opencode_go"));}
        if sa_failover(tried,0,0){
            sh_b(sv,"opencode_fallback",0);sv_update(sv_account_facts());
            sv_notice("OpenCode Go hit a usage limit; switched back to a saved OpenAI account.");
            next="codex";
        }else{return 0;}
    }else{
        if sa_failover(tried,resets_at,1){
            sh_b(sv,"opencode_fallback",0);sv_update(sv_account_facts());
            sv_notice("Switched to the next saved OpenAI account after hitting a usage limit.");
            next="codex";
        }else if !c_flag(task,"compact") && !sa_tried_has(tried,"opencode_go") && sa_opencode_ready(){
            j_push(tried,j_string("opencode_go"));
            sh_b(sv,"opencode_fallback",1);
            sv_notice("All saved OpenAI logins hit usage limits; switched automatically to OpenCode Go (GLM-5.4).");
            next="opencode_go";
        }else{return 0;}
    }
    st_dispose(task);sh_s(task,"provider",next);sh_b(task,"https_only",h_equal(next,"opencode_go"));
    sh_n(task,"fixture_offset",cj_int(task,"fixture_offset")+1);se=0;
    let command=cj_get(task,"command");
    if h_equal(cj_text(command,"kind"),"delegate_model"){
        j_set(command,"body",sh_copy(cj_get(task,"delegate_template")));
        if sd_attach(task,command){st_model_run(task,command,0,1);}
        j_set(command,"body",cj_null());
    }else{st_model_run(task,command,cj_int(task,"feedback"),1);}
    return !se;
}
fn st_receive(task,stage){
    if h_equal(stage,"fixture"){if net_now()<cj_int(task,"next_at"){return 0;}let events=sh_array(task,"response_events");let at=cj_int(task,"response_at");if at>=j_count(events){se="Fixture must contain a completed response";}else{sh_n(task,"response_at",at+1);sh_n(task,"next_at",net_now()+25);let ev=j_at(events,at);let raw=j_dump(ev);if j_kind(ev)==2 && h_equal(j_value(ev),"[DONE]"){raw="[DONE]";}st_feed(task,raw);}}
    else if h_equal(stage,"socket"){st_socket(task);}
    else if h_equal(stage,"network"){st_network(task);}
    return 0;
}
fn st_step(task){let id=cj_int(task,"id");let action=cj_text(task,"action");if cj_int(task,"cancelled") && !h_equal(action,"failure"){st_fail(task,"Cancelled.",1);}let stage=cj_text(task,"stage");sg_last_limit=0;sg_last_reset=0;
    if h_equal(stage,"fixture") || h_equal(stage,"socket") || h_equal(stage,"network"){st_receive(task,stage);}
    else if h_equal(stage,"admin"){sb_result(task);}
    else if h_equal(stage,"opening"){sl_app_wait(task);}
    else if h_equal(stage,"image"){sim_poll(task);}
    else if h_equal(stage,"browser_wait"){
        if net_now()>=cj_int(task,"next_at"){
            let event=sd_capture(task,j_need(task,"command"),0,0);
            if event{st_next(task,"delegate_seen",event);}
        }
    }
    else if h_equal(stage,"wait"){if net_now()>=cj_int(task,"next_at"){st_next(task,"next",0);}}
    else if h_equal(stage,"permission"){let signal=cj_get(task,"permission");let mode=cj_get(sv_get("permissions"),cj_text(signal,"key"));if h_equal(cj_text(sv_get("permissions"),"approval_reviewer"),"auto_review") || !mode || j_kind(mode)!=2 || !h_equal(j_value(mode),"ask"){st_next(task,"next",0);st_show_prompt();}}
    else if h_equal(stage,"transition"){
        let request=sv_request(cj_text(task,"action"));j_set(request,"state",cj_get(task,"state"));sh_b(request,"fixture",sv_n("fixture_enabled"));sh_merge(request,cj_get(task,"event"));
        let ticket=cj_get(cj_get(task,"command"),"agent_ticket");if ticket{j_set(request,"agent_ticket",ticket);}
        let updates=cj_get(task,"updates");
        let pending=cj_get(cj_get(task,"state"),"pending_execution");
        if updates && j_count(updates) && !cj_int(task,"cancelled") &&
            (!h_equal(cj_text(task,"action"),"failure") || (pending && j_kind(pending)==4)){
            let input=sh_s(j_object(),"run_id",cj_text(cj_get(task,"command"),"steer_id"));
            sh_n(input,"thread_id",cj_int(cj_get(task,"state"),"active_thread"));
            j_set(input,"messages",updates);j_set(request,"steering",input);
        }
        sg_ignores_cancel=h_equal(cj_text(task,"action"),"failure");let transition=sv_call(8,id,request);sg_ignores_cancel=0;
        if transition && !id{
            if cj_get(request,"steering"){j_set(task,"updates",j_array());}
            let run=cj_text(cj_get(transition,"command"),"steer_id");
            if !h_equal(run,st_steer_id(task)){sv_update(sh_s(j_object(),"steer_id",run));}
        }
        if transition{let state=j_get(transition,"state");j_set(task,"state",state);if !st_apply(task,state,sh_array(transition,"cards")){st_finish(task,se);se=0;return 0;}let command=j_get(transition,"command");j_set(task,"command",command);let kind=cj_text(command,"kind");if h_equal(kind,"done"){st_finish(task,cj_text(command,"error"));return 0;}if h_equal(cj_text(task,"action"),"failure") && cj_int(task,"cancelled"){st_finish(task,0);return 0;}
            if h_equal(kind,"delegate_model"){
                j_set(task,"delegate_template",sh_copy(cj_get(command,"body")));
                if sd_attach(task,command){st_model(task,command,0);}
                // The encoded transport owns its copy. Keep pixels out of
                // the scheduler's JSON snapshot during arena compaction.
                j_set(command,"body",cj_null());
            }
            else if h_equal(kind,"delegate_input"){
                let event=sd_input(task,command);if event{st_next(task,"delegate_seen",event);}
            }
            else if h_equal(kind,"delegate_save"){
                let event=sd_save(task,command);if event{st_next(task,"delegate_saved",event);}
            }
            else if h_equal(kind,"model"){st_model(task,command,0);}
            else if h_equal(kind,"feedback"){st_model(task,command,1);}
            else if h_equal(kind,"autoreview"){sv_update(sh_s(j_object(),"status","Reviewing access…"));st_model(task,command,1);}
            else if h_equal(kind,"admin"){sb_start(task,command);}
            else if h_equal(kind,"open_app"){sl_app_start(task,cj_get(command,"signal"));}
            else if h_equal(kind,"imagegen"){sv_update(sh_s(j_object(),"status","Generating image…"));sim_start(task,command);}
            else if h_equal(kind,"vm"){let vm=sh_copy(cj_get(command,"request"));let policy=cj_get(vm,"script_policy");
                let label="Running Flexscript…";
                if policy{
                    let action=cj_text(policy,"mode");if h_equal(action,"agent"){action="ask Astra";}
                    label=h_cat3("Running Flexscript · ",action,h_cat(" after ",timing_label(cj_int(policy,"ms"))));
                }
                sv_update(sh_s(j_object(),"status",label));j_set(vm,"history",sh_array(state,"archive"));let observation=sv_call(3,id,vm);if observation{let event=j_object();j_set(event,"observation",observation);st_next(task,"observation",event);sh_b(sv,"schedule_needed",1);}}
            else if h_equal(kind,"permission"){let signal=sh_copy(cj_get(command,"signal"));sh_n(sv,"prompt_sequence",sv_n("prompt_sequence")+1);sh_n(signal,"request_id",sv_n("prompt_sequence"));sh_n(signal,"agent_id",id);j_push(cj_array(sv,"prompts"),signal);j_set(task,"permission",signal);sh_s(task,"stage","permission");st_show_prompt();}
            else if h_equal(kind,"platform_permission"){se="This operation requires Android platform consent and has no Linux adapter";}
            else if h_equal(kind,"wait"){sh_s(task,"stage","wait");sh_n(task,"next_at",net_now()+cj_int(command,"milliseconds"));sh_b(sv,"schedule_needed",1);}
            else{se="Unknown shared engine effect";}
        }
    }
    if se && sg_last_limit && !cj_int(task,"cancelled"){
        let saved_err=se;se=0;
        if st_failover(task,stage,sg_last_reset){return 0;}
        if !se{se=saved_err;}
    }
    if se{let message=se;se=0;if h_equal(cj_text(task,"action"),"failure"){st_finish(task,message);}else{st_fail(task,message,cj_int(task,"cancelled"));}}return 0;
}
