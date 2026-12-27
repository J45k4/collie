// This job has no worker ID, VM, approval prompts or UI stream. Keeping it
// outside the foreground task list lets a new submission preempt it immediately.
fn st_idle_task(context){
    let task=cj_get(context,"summary_task");if cj_int(task,"idle_summary"){return task;}return 0;
}
fn st_idle_due(context,now){
    let due=cj_int(cj_get(cj_get(context,"state"),"idle_summary"),"due_at");
    return due>0 && due<=now;
}
fn st_idle_drop(context){
    let task=st_idle_task(context);if !task{return 0;}
    st_dispose(task);j_set(context,"summary_task",cj_null());
    let state=cj_get(context,"state");
    if cj_int(cj_get(state,"idle_summary"),"claimed"){j_set(state,"idle_summary",cj_null());}
    return 0;
}
fn st_idle_cancel(){return st_idle_drop(sv);}
fn st_idle_route(){
    if sv_n("fixture_enabled"){return "fixture";}
    let account=sa_active();
    if sv_n("opencode_fallback") || sa_limit_until(account)>sh_clock()/1000{return "";}
    return account;
}
fn st_idle_start(){
    let state=sv_get("state");let request=sv_request("summarize");j_set(request,"state",state);
    sh_s(request,"summary_route",st_idle_route());
    let plan=sv_call(8,0,request);
    if !plan{j_set(state,"idle_summary",cj_null());sv_save();return 0;}
    state=j_need(plan,"state");j_set(sv,"state",state);
    let command=j_need(plan,"command");
    if !sv_save() || !h_equal(cj_text(command,"kind"),"summary"){return 0;}
    let ticket=j_need(state,"idle_summary");let context=state;let thread=cj_int(ticket,"thread_id");
    if thread{context=j_need(j_need(state,"thread_contexts"),h_int(thread));}
    let base=j_object();j_set(base,"idle_summary",ticket);j_set(base,"messages",j_need(context,"messages"));
    j_set(base,"turn_started",j_need(state,"turn_started"));
    let body=sv_call(1,0,base);
    if !body || sv_cancelled() || sv_eof || j_count(scm_queue()) || sh_clock()/1000>=cj_int(ticket,"expires_at"){return 0;}
    let task=sh_b(j_object(),"idle_summary",1);sh_s(task,"provider","codex");
    sh_n(task,"send_before",cj_int(ticket,"expires_at"));
    sh_s(task,"summary_route",cj_text(ticket,"route"));sh_n(task,"timeout",net_now()+180000);
    j_set(task,"stream",j_object());j_set(sv,"summary_task",task);
    if !st_send(task,command,body){st_idle_cancel();}
    return 0;
}
fn st_idle_tick(){
    let task=st_idle_task(sv);
    if !task{
        if !sv_task(0) && !sv_cancelled() && !j_count(scm_queue()) && !c_flag(sv_get("login_view"),"running") &&
            st_idle_due(sv,sh_clock()/1000){se=0;st_idle_start();se=0;}
        return 0;
    }
    if sv_cancelled() || sv_task(0) || net_now()>=cj_int(task,"timeout") ||
       !h_equal(cj_text(task,"summary_route"),st_idle_route()){return st_idle_cancel();}
    se=0;st_receive(task,cj_text(task,"stage"));
    if se{se=0;return st_idle_cancel();}
    if !h_equal(cj_text(task,"stage"),"summarized"){return 0;}
    let request=sv_request("summarized");j_set(request,"state",sv_get("state"));
    sh_s(request,"summary_route",st_idle_route());j_set(request,"reply",j_need(task,"reply"));
    let result=sv_call(8,0,request);
    if result && !j_count(scm_queue()) && !sv_cancelled(){
        let prior=sv_get("state");j_set(sv,"state",j_need(result,"state"));
        if !sv_save(){j_set(sv,"state",prior);}
        else if cj_int(cj_get(result,"command"),"summarized"){
            let limits=sv_call(6,-1,sh_copy(sv_get("state")));
            if limits{
                let usage=cj_get(limits,"usage");let data=sh_n(j_object(),"used",cj_int(usage,"total_tokens"));
                sh_b(data,"estimated",c_flag(usage,"estimated"));sv_update(data);
            }
        }
    }
    se=0;return st_idle_cancel();
}
