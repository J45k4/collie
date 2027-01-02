// Model-only service for native Android. Never pass a phone payload into
// scm_dispatch, a chat transition, the VM or a desktop permission handler.
// Only the transport and quota state are shared. Android interprets the
// response, owns the conversation and decides what can run on the device.
import "../../web/access.flex";
import "../../lib/live-call.flex";

// Only a native desktop action can request a code. Keep the one-time value
// out of hub_publish, navigation snapshots, conversation state and logs.
fn mr_count(){
    let path=h_join(sv_s("data"),".web/model-devices.json");let prior=se;
    let rows=sh_read_json(path,0,16384);se=prior;
    if !rows || j_kind(rows)!=3{return 0;}
    let now=sh_clock();let n=0;let i=0;
    while i<j_count(rows){if web_grant_active(j_at(rows,i),now){n=n+1;}i=i+1;}
    return n;
}
fn mr_update(data){
    sh_n(data,"phone_devices",mr_count());
    let packet=sv_request("update");j_set(packet,"data",data);return hub_send(hub_desktop,packet);
}
fn mr_manage(pair){
    let data=sh_s(j_object(),"phone_code","");sh_s(data,"phone_address","");sh_n(data,"phone_until",0);
    let origin=cj_text(scm_hub,"phone_origin");let note="Start Collie Web with a private HTTPS address to link Android.";
    if !pair || (hub_ready(hub_web) && h_starts(origin,"https://")){
        let keys=h_join(sv_s("data"),".web");let info=sh_stat(keys,0);
        note="Could not open private pairing storage.";
        if info && (load64(info+24)&0xf03f)==0x4000 && (load64(info+28)&0xffffffff)==syscall(102,0,0,0,0,0,0) && web_open_keys(keys){
            if pair{
                let code=web_issue_code(web_model_code);note="Could not create an Android pairing code.";
                if code{
                    sh_s(data,"phone_code",h_cat3(h_slice(code,5)," ",code+5));sh_s(data,"phone_address",origin);
                    sh_n(data,"phone_until",sh_clock()+600000);note="";
                }
            }else{
                note="Could not revoke access.";
                if web_revoke_files(web_model_code,web_model_cred){mr_close();note="All phone links and pending codes revoked.";}
            }
            h_close(web_lock);web_lock=-1;
        }
    }
    se=0;return mr_update(sh_s(data,"phone_note",note));
}
fn mr_kind(command){
    let k=cj_text(command,"kind");
    return !cj_get(command,"web_version") && (h_equal(k,"phone_status") || h_equal(k,"phone_model") || h_equal(k,"phone_cancel") ||
        h_equal(k,"phone_linked") || h_equal(k,"phone_unlinked"));
}
fn mr_tasks(){return cj_get(scm_hub,"phone_tasks");}
fn mr_busy(){let tasks=mr_tasks();return tasks && j_count(tasks);}
fn mr_close(){
    let tasks=mr_tasks();if !tasks{return 0;}
    let fields=j_value(tasks);let i=0;
    while i<h_count(fields){st_dispose(load64(h_at(fields,i)+8));i=i+1;}
    j_set(scm_hub,"phone_tasks",j_object());return 0;
}
fn mr_packet(ticket){return sh_s(sv_request("phone_reply"),"ticket",ticket);}
fn mr_send(ticket,entry,done){
    let p=mr_packet(ticket);j_set(p,"entry",entry);sh_b(p,"done",done);return hub_send(hub_web,p);
}
fn mr_error(ticket,reason,message){
    return mr_send(ticket,sh_s(sh_s(j_object(),"reason",reason),"error",message),1);
}
fn mr_fixture(){return cj_get(sv_get("fixture"),"phone");}
fn mr_pick(tried,codex_only){
    if sv_n("fixture_enabled"){
        let rows=sh_array(mr_fixture(),"accounts");let i=0;
        while i<j_count(rows){
            let id=cj_text(j_at(rows,i),"id");i=i+1;
            if h_len(id) && !sa_tried_has(tried,id) && sa_limit_until(id)<=sh_clock()/1000 &&
               (!codex_only || !h_equal(id,"opencode_go")){return id;}
        }
        return 0;
    }
    if !h_len(sa_active()){sa_load_initial();}
    let id=sa_available(tried,1);if id{return id;}
    if !codex_only && !sa_tried_has(tried,"opencode_go") && sa_opencode_ready(){return "opencode_go";}
    return 0;
}
fn mr_provider(id){
    if !id{return "";}
    if h_equal(id,"opencode_go"){return "opencode_go";}
    return "codex";
}
// A paired client may pin a follow-up to the same opaque registry entry.
// Never expose the account key or credentials over this channel.
fn mr_summary_route(id){
    if !id || h_equal(id,"opencode_go"){return "";}
    return h_cat("desktop:",id);
}
fn mr_label(account){
    if !account || h_equal(account,"opencode_go") || sv_n("fixture_enabled"){return "";}
    let info=sa_details(sa_auth(account));let label=cj_text(info,"email");
    if !h_len(label){label=cj_text(info,"name");}
    return label;
}
fn mr_profile(ticket){
    let account=mr_pick(0,0);let p=mr_packet(ticket);
    let status=sh_s(j_object(),"provider",mr_provider(account));sh_b(status,"available",account!=0);
    sh_s(status,"summary_route",mr_summary_route(account));
    if sv_n("fixture_enabled"){sh_n(status,"account_count",j_count(sh_array(mr_fixture(),"accounts")));}
    else{
        let count=j_count(sa_rows());if sa_opencode_auth(){count=count+1;}
        sh_n(status,"account_count",count);
        if account && !h_equal(account,"opencode_go"){
            sh_s(status,"label",mr_label(account));
        }
    }
    j_set(p,"profile",status);return hub_send(hub_web,p);
}
fn mr_allowed(body){
    if !body || j_kind(body)!=4{return 0;}
    let model=cj_text(body,"model");
    if h_equal(model,"codex-auto-review"){
        let format=cj_get(cj_get(body,"text"),"format");
        if !h_equal(cj_text(format,"name"),"permission_review") || !h_equal(cj_text(format,"type"),"json_schema") ||
            !h_equal(cj_text(body,"tool_choice"),"none") || j_count(sh_array(body,"tools")){return 0;}
    }else if !h_equal(model,collie_model()) && !h_equal(model,collie_specialist()){return 0;}
    let fields=j_value(body);let i=0;
    while i<h_count(fields){
        let key=load64(h_at(fields,i));i=i+1;
        if !h_len(key) || h_has(key,"|") ||
           !h_has("|model|instructions|input|tools|tool_choice|include|text|reasoning|service_tier|store|stream|parallel_tool_calls|",h_cat3("|",key,"|")){return 0;}
    }
    let stream=cj_get(body,"stream");let save=cj_get(body,"store");
    if !stream || j_kind(stream)!=5 || !j_value(stream) || !save || j_kind(save)!=5 || j_value(save){return 0;}
    let tools=cj_get(body,"tools");
    if tools{
        if j_kind(tools)!=3 || j_count(tools)>1{return 0;}
        if j_count(tools){
            let tool=j_at(tools,0);
            if !h_equal(cj_text(tool,"type"),"custom") || !h_equal(cj_text(tool,"name"),"flexscript"){return 0;}
        }
    }
    let input=sh_array(body,"input");if !j_count(input){return 0;}
    i=0;while i<j_count(input){
        let item=j_at(input,i);i=i+1;let kind=cj_text(item,"type");
        if !item || j_kind(item)!=4 || h_has(kind,"|"){return 0;}
        if h_len(kind) && !h_has("|message|custom_tool_call|custom_tool_call_output|reasoning|compaction|compaction_trigger|",h_cat3("|",kind,"|")){return 0;}
        let parts=sh_array(item,"content");let k=0;
        while k<j_count(parts){
            let part=j_at(parts,k);k=k+1;
            if cj_get(part,"file_id") || cj_get(part,"file_url"){return 0;}
            if cj_get(part,"image_url") && !h_starts(cj_text(part,"image_url"),"data:image/"){return 0;}
        }
    }
    return 1;
}
fn mr_start(task){
    let body=cj_get(task,"body");let tried=cj_array(task,"tried_accounts");
    let id=mr_pick(tried,cj_int(task,"delegated") || cj_int(task,"compact"));
    if !id{return 0;}
    let pinned=cj_text(task,"summary_route");
    if h_len(pinned) && !h_equal(pinned,mr_summary_route(id)){return 0;}
    j_push(tried,j_string(id));sh_s(task,"phone_account",id);
    let provider=mr_provider(id);sh_s(task,"provider",provider);let go=h_equal(provider,"opencode_go");
    sh_b(task,"https_only",go);sh_s(task,"created","");
    let stream=sh_s(j_object(),"provider",provider);j_set(task,"stream",stream);
    if go{
        let req=sv_request("format_request");j_set(req,"body",body);
        body=sv_call(8,-1,req);if !body || cj_get(body,"error"){return 0;}
    }
    if sv_n("fixture_enabled"){
        let scripts=cj_get(mr_fixture(),"sessions");let sequence=sh_array(scripts,cj_text(task,"session"));let at=j_count(tried)-1;
        if at>=j_count(sequence){return 0;}
        let step=j_at(sequence,at);if !h_equal(cj_text(step,"account"),id){return 0;}
        if go && !h_equal(cj_text(body,"model"),"glm-5.4"){return 0;}
        sh_s(task,"stage","fixture");sh_b(stream,"websocket",cj_int(step,"websocket"));
        j_set(task,"events",sh_array(step,"events"));sh_n(task,"index",0);sh_n(task,"after",net_now()+cj_int(step,"delay"));
        return 1;
    }
    return st_connect(task,body);
}
// A model grant can exchange one audio offer for one answer. The phone
// terminates DTLS and owns the control channel. Never proxy user-supplied
// headers, URLs, other media, arbitrary model settings or provider errors.
fn mr_live_result(ticket,status,sdp){
    if status==401{return mr_error(ticket,"login","Check the ChatGPT login on the desktop.");}
    if status==429{return mr_error(ticket,"quota","Live voice usage limit reached.");}
    if (status!=200 && status!=201) || !lv_sdp(sdp,0){
        return mr_error(ticket,"voice","Could not establish GPT-Live on the desktop.");
    }
    return mr_send(ticket,sh_s(sh_s(j_object(),"provider","codex"),"sdp",sdp),1);
}
fn mr_live(tasks,ticket,command){
    let offer=cj_get(command,"body");
    if cj_get(command,"summary_route") || !lv_body(offer){
        return mr_error(ticket,"unsupported","Unsupported live voice offer.");
    }
    let id=mr_pick(0,1);
    if !id{return mr_error(ticket,"unavailable","Live voice requires a ChatGPT account.");}
    if sv_n("fixture_enabled"){
        let fake=cj_get(mr_fixture(),"voice");
        return mr_live_result(ticket,cj_int(fake,"status"),cj_text(fake,"sdp"));
    }
    let auth=sa_auth(id);if !auth{return mr_error(ticket,"login","Check the ChatGPT login on the desktop.");}
    let req=sv_request("live_transport");j_set(req,"auth",auth);j_set(req,"offer",offer);
    let transport=sv_call(8,-1,req);
    if !transport || !cj_get(transport,"body"){return mr_error(ticket,"login","Cannot start GPT-Live with this account.");}
    let slot=cn_start(cj_text(transport,"url"),cj_get(transport,"headers"),j_dump(j_need(transport,"body")),24576,15000,0);
    if !slot{return mr_error(ticket,"voice","Could not connect to GPT-Live.");}
    let task=sh_s(j_object(),"phone_ticket",ticket);
    sh_n(task,"network_slot",slot);sh_s(task,"stage","voice");sh_n(task,"until",net_now()+17000);
    j_set(tasks,ticket,task);return 1;
}
fn mr_dispatch(command){
    let ticket=cj_text(command,"ticket");let kind=cj_text(command,"kind");
    if !hub_ready(hub_web){return 0;}
    if h_equal(kind,"phone_linked"){
        let data=sh_s(j_object(),"phone_code","");sh_s(data,"phone_address","");sh_n(data,"phone_until",0);
        return mr_update(sh_s(data,"phone_note","Phone linked. It can now use your desktop accounts."));
    }
    if h_equal(kind,"phone_unlinked"){return mr_update(sh_s(j_object(),"phone_note","Phone disconnected."));}
    if h_len(ticket)!=32 || !sh_valid(ticket,32){return 0;}
    if h_equal(kind,"phone_status"){return mr_profile(ticket);}
    let tasks=mr_tasks();if !tasks{tasks=j_object();j_set(scm_hub,"phone_tasks",tasks);}
    let existing=cj_get(tasks,ticket);
    if h_equal(kind,"phone_cancel"){
        if existing{st_dispose(existing);j_set(scm_hub,"phone_tasks",sh_without(tasks,ticket));}
        return 1;
    }
    let body=cj_get(command,"body");let session=cj_text(command,"session");
    if existing || j_count(tasks)>=4 || !sh_valid(session,100){
        return mr_error(ticket,"unsupported","Invalid or duplicate phone request.");
    }
    if h_equal(cj_text(body,"model"),lv_model()){return mr_live(tasks,ticket,command);}
    if !mr_allowed(body){
        return mr_error(ticket,"unsupported","Unsupported phone request. Update Collie on both devices.");
    }
    let task=sh_s(j_object(),"phone_ticket",ticket);sh_s(task,"session",session);
    sh_s(task,"summary_route",cj_text(command,"summary_route"));
    j_set(task,"body",body);j_set(task,"tried_accounts",j_array());sh_n(task,"until",net_now()+260000);
    sh_b(task,"delegated",h_equal(cj_text(body,"model"),collie_specialist()));
    let input=cj_array(body,"input");sh_b(task,"compact",h_equal(cj_text(j_at(input,j_count(input)-1),"type"),"compaction_trigger"));
    if !mr_start(task){
        st_dispose(task);return mr_error(ticket,"unavailable","No compatible desktop account is available. Check Accounts on the desktop.");
    }
    j_set(tasks,ticket,task);return 1;
}
fn mr_output(task,raw,done){
    let item=sh_s(j_object(),"provider",cj_text(task,"provider"));
    // A quota response may have changed accounts after the preflight.
    if !cj_int(task,"output"){
        sh_s(item,"label",mr_label(cj_text(task,"phone_account")));
        sh_s(item,"summary_route",mr_summary_route(cj_text(task,"phone_account")));
    }
    sh_b(item,"websocket",cj_int(cj_get(task,"stream"),"websocket"));sh_s(item,"event",raw);
    mr_send(cj_text(task,"phone_ticket"),item,done);
    sh_b(task,"output",1);
    if done{sh_b(task,"finished",1);return 2;}return 1;
}
fn mr_event(task,raw){
    let go=h_equal(cj_text(task,"provider"),"opencode_go");
    if go && h_equal(raw,"[DONE]"){return mr_output(task,raw,1);}
    let event=sj_parse(raw);if !event || j_kind(event)!=4{return 0;}
    let kind=cj_text(event,"type");let err=cj_get(event,"error");
    if (err && j_kind(err)!=0) || h_equal(kind,"error") || h_equal(kind,"response.failed") ||
       h_equal(kind,"response.incomplete") || h_equal(kind,"response.cancelled"){
        if go{se=oc_error_message(0,event,sh_clock()/1000);}else{se=co_error_message(0,event,sh_clock()/1000);}
        sg_last_limit=co_last_limit;sg_last_reset=co_last_reset;return 0;
    }
    if go{
        let choices=sh_array(event,"choices");
        if j_count(choices) && h_len(cj_text(j_at(choices,0),"finish_reason")){sh_s(cj_get(task,"stream"),"finish_reason","done");}
        return mr_output(task,raw,0);
    }
    // A provider can announce a response before rejecting quota. Hold its
    // identity until there is output, so Android never merges two attempts.
    if h_equal(kind,"response.created"){
        if cj_int(task,"output") || h_len(cj_text(task,"created")){return 0;}
        // cws_data is borrowed until the next websocket_next. Keep the
        // original event in the task arena until we commit to this account.
        sh_s(task,"created",h_slice(raw,h_len(raw)));return 1;
    }
    if !h_starts(kind,"response.") || h_equal(kind,"response.in_progress") || h_equal(kind,"response.metadata"){return 1;}
    if h_len(cj_text(task,"created")){mr_output(task,cj_text(task,"created"),0);sh_s(task,"created","");}
    return mr_output(task,raw,h_equal(kind,"response.completed"));
}
fn mr_step(task){
    let ticket=cj_text(task,"phone_ticket");let stage=cj_text(task,"stage");let ok=0;
    if net_now()>=cj_int(task,"until"){mr_error(ticket,"timeout","Desktop model request timed out.");return 0;}
    sg_last_limit=0;sg_last_reset=0;oc_last_rejected=0;se=0;
    if h_equal(stage,"voice"){
        let slot=cj_int(task,"network_slot");if !load64(slot+32){return 1;}
        let code=cn_status(slot);let sdp="";
        if !load64(slot+40) && !load64(slot+88) && load64(slot+16)<=24576{
            sdp=h_slice(load64(slot+8),load64(slot+16));
            if h_len(sdp)!=load64(slot+16){sdp="";}
        }
        mr_live_result(ticket,code,sdp);return 0;
    }
    if h_equal(stage,"fixture"){
        if net_now()<cj_int(task,"after"){return 1;}
        let events=sh_array(task,"events");let i=cj_int(task,"index");
        if i<j_count(events){
            sh_n(task,"index",i+1);let event=j_at(events,i);let raw=j_dump(event);
            if j_kind(event)==2{raw=j_value(event);}
            ok=mr_event(task,raw);
        }
    }else if h_equal(stage,"network"){ok=st_network(task);}
    else if h_equal(stage,"socket"){ok=st_socket(task);}
    if cj_int(task,"finished"){return 0;}
    if ok{return 1;}
    if sg_last_limit{
        sa_mark_limited(cj_text(task,"phone_account"),sg_last_reset);
        if !cj_int(task,"output"){
            st_dispose(task);se=0;
            if !h_len(cj_text(task,"summary_route")) && mr_start(task){return 1;}
            mr_error(ticket,"quota","Desktop accounts are at their usage limits. Check Accounts on the desktop.");return 0;
        }
    }
    if oc_last_rejected || (se && login_rejected(se)){
        mr_error(ticket,"login","Check the selected account on the desktop.");return 0;
    }
    mr_error(ticket,"provider","Desktop model request failed. Check the connection and sign-in on the desktop.");return 0;
}
fn mr_tick(){
    if !mr_busy(){return 0;}
    let fields=j_value(mr_tasks());let i=0;
    while i<h_count(fields){
        let pair=h_at(fields,i);let task=load64(pair+8);i=i+1;
        if !hub_ready(hub_web) || !mr_step(task){
            st_dispose(task);j_set(scm_hub,"phone_tasks",sh_without(mr_tasks(),load64(pair)));
        }
        se=0;
    }
    scm_publish();return 0;
}
