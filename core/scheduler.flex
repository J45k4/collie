// Worker scheduling policy, independent of Android threads/executors.
import "session.flex";
// Trusted host entry for an additional finalized request in a live call.
// The phone supplies an opaque local key. Neither the provider's delegation
// ID nor its proposed task text enters the workspace or any guest program.
fn cs_voice_start(request){
    ch_config=j_need(request,"config");cw_config=ch_config;
    let policy=cj_get(ch_config,"permissions");let mode=cp_mode(policy,"workers");
    let text=h_trim(cj_text(request,"text"));let key=cj_text(request,"key");
    if cj_int(ch_config,"agent_id") || !cj_int(request,"authenticated") ||
       !h_len(text) || h_len(text)>16384 || !h_starts(key,"@voice/") || h_len(key)!=43{
        return c_error("Invalid voice task.");
    }
    let out=j_object();let title=ag_clip(text,96);
    if h_equal(mode,"deny"){
        j_set(out,"declined",j_string("Background tasks are disabled in Permissions."));return out;
    }
    if h_equal(mode,"ask"){
        let signal=cp_entry("workers");j_set(signal,"operation",j_string("Voice call"));
        j_set(signal,"detail",j_string(h_cat3("Run a background task for “",title,h_cat("”. ",cj_text(signal,"detail")))));
        if !h_equal(cp_reviewer(policy),"auto_review"){
            j_set(out,"permission",signal);return out;
        }
        let review=cj_get(request,"review");
        if !review{
            let args=j_array();j_push(args,j_string("worker_start"));j_push(args,j_string(title));j_push(args,j_string(text));
            j_set(signal,"arguments",args);
            let s=j_object();j_set(s,"archive",cr_speech(text));
            let p=j_object();j_set(p,"signal",signal);let call=j_object();
            j_set(call,"input",j_string("Start one independent worker for this spoken request."));j_set(p,"call",call);
            j_set(out,"body",cr_request(s,p,ch_config));j_set(out,"key",j_string(key));j_set(out,"text",j_string(text));return out;
        }
        if !h_equal(cj_text(review,"key"),key) || !h_equal(cj_text(review,"text"),text) ||
           !h_equal(cj_text(cr_assessment(cj_get(review,"reply")),"outcome"),"allow"){
            j_set(out,"declined",j_string("Automatic review did not approve this background task."));return out;
        }
    }
    if !ag_open(){return c_error(cw_problem);}
    if !flexdb_begin(cw_db){return c_error("Cannot begin voice task.");}
    let result=ag_create(title,text,key);
    if !result{
        flexdb_rollback(cw_db);
        if ag_active()>=8{j_set(out,"declined",j_string("Eight workers are already active. Try again when one finishes."));return out;}
        return c_error("Could not save the voice task.");
    }
    if !flexdb_commit(cw_db){return c_error("Cannot commit voice task.");}
    j_set(out,"id",j_int(db_word(result)));return out;
}
// Only report jobs registered by this host. Worker list previews are
// truncated and may include progress, errors and unrelated conversations.
fn cs_voice_results(watch,table){
    let out=j_array();let i=0;
    while i<j_count(watch){
        let job=j_at(watch,i);i=i+1;let id=cj_int(job,"id");
        let row=flexdb_get(table,id);let item=j_object();j_set(item,"id",j_int(id));
        let status="failed";
        if ag_voice(row) && h_equal(ag_text(row,6),cj_text(job,"key")) && ag_number(row,5)==1{
            status=ag_text(row,2);
            if h_equal(status,"done"){j_set(item,"result",j_string(ag_text(row,3)));}
        }
        j_set(item,"status",j_string(status));j_set(item,"finished",j_bool(ag_terminal(status)));j_push(out,item);
    }
    return out;
}
// An authenticated voice job can lend its place in the worker pool only
// to the visual job it is already suspended on. This prevents a deadlock
// when three coordinators have filled the pool. Ordinary workers never
// gain a nested execution slot.
fn cs_borrow_slot(request,table,scope,id){
    let parent=cj_int(scope,"owner");if parent<=0 || !dg_browser(scope){return 0;}
    let row=flexdb_get(table,parent);
    if !ag_voice(row) || !h_equal(ag_text(row,2),"running"){return 0;}
    let jobs=cj_array(request,"voice");let i=0;
    while i<j_count(jobs){
        let job=j_at(jobs,i);i=i+1;
        if cj_int(job,"id")==parent && cj_int(job,"waiting_for")==id &&
           h_equal(cj_text(job,"key"),ag_text(row,6)){return 1;}
    }
    return 0;
}
fn cs_plan(request){
    ch_config=j_need(request,"config");cw_config=ch_config;if !ag_open(){return c_error(cw_problem);}let policy=cj_get(ch_config,"permissions");if h_equal(cp_profile(policy),"workspace"){j_set(request,"allowed",j_bool(0));}if h_equal(cp_reviewer(policy),"auto_review") && h_equal(cp_mode(policy,"workers"),"ask"){j_set(request,"allowed",j_bool(1));}let active=j_need(request,"active");let capacity=3-j_count(active);let start=j_array();let cancel=j_array();let allowed=cj_int(request,"allowed") && cj_int(request,"authenticated");
    let table=ag_table("collie_workers");let rows=load64(table+24);let i=0;
    // A terminal row may still have a live host task draining input or
    // releasing its frame. Wait for the host to relinquish that display.
    let display=0;
    while i<j_count(active){
        let id=j_value(j_at(active,i));
        if ag_scoped(flexdb_get(table,id)){display=display|dg_mask(dg_load(id));}
        i=i+1;
    }
    i=0;
    while i<fd_size(rows){let row=fd_table_row(table,i);let id=flexdb_rowid(row);let status=ag_text(row,2);let running=0;let k=0;while k<j_count(active){if j_value(j_at(active,k))==id{running=1;}k=k+1;}
        if ag_voice(row) && !ag_terminal(status) && (!allowed || (h_equal(status,"running") && !running)){
            ag_host(ch_host_action("cancel",id));status="cancelled";
        }
        if ag_scoped(row) && !ag_terminal(status) && (!allowed || !dg_allowed(ch_config,dg_load(id)) ||
            (h_equal(status,"running") && !running)){
            ag_host(ch_host_action("cancel",id));status="cancelled";
        }
        if cj_int(request,"recover") && (h_equal(status,"running") || h_equal(status,"waiting")){ag_host(ch_host_action("pause",id));status="paused";}
        if running && (h_equal(status,"cancelled") || !cj_int(request,"allowed")) {if !h_equal(status,"cancelled"){ag_host(ch_host_action("pause",id));}j_push(cancel,j_int(id));}
        if h_equal(status,"queued") && !running && allowed{
            let mask=0;let borrow=0;
            if ag_scoped(row){
                let scope=dg_load(id);mask=dg_mask(scope);
                if capacity<=0{borrow=cs_borrow_slot(request,table,scope,id);}
            }
            if (capacity>0 || borrow) && !(mask&display){
                let claimed=ag_host(ch_host_action("claim",id));
                if cj_int(claimed,"changed"){
                    let entry=j_object();j_set(entry,"id",j_int(id));j_set(entry,"revision",j_int(ag_number(row,5)));
                    j_push(start,entry);capacity=capacity-1;
                    display=display|mask;
                }
            }
        }i=i+1;
    }
    let out=j_object();j_set(out,"start",start);j_set(out,"cancel",cancel);let list=ag_host(ch_host_action("list",0));j_set(out,"workers",j_need(list,"workers"));
    if cj_get(request,"voice"){j_set(out,"voice",cs_voice_results(cj_array(request,"voice"),table));}
    return out;
}
fn cs_messages(request){ch_config=j_need(request,"config");cw_config=ch_config;if !ag_open(){return c_error(cw_problem);}let id=cj_int(request,"id");let t=ag_table("collie_messages");let rows=load64(t+24);let out=j_array();let i=0;while i<fd_size(rows){let row=fd_table_row(t,i);if row && load64(row+8) && ag_number(row,0)==id{j_push(out,ag_json_value(cw_row(row)));}i=i+1;}let result=j_object();j_set(result,"messages",out);return result;}
fn cs_host(request){
    let action=cj_text(request,"action");
    if h_equal(action,"plan"){return cs_plan(request);}
    if h_equal(action,"voice_start"){return cs_voice_start(request);}
    if h_equal(action,"messages"){return cs_messages(request);}
    return ag_host(request);
}
