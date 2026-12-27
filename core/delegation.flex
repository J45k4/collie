// A delegation has a regular worker ID, queue slot, journal and terminal
// result. Its authority expires with the parent turn. No capability handle,
// model name, program, arbitrary endpoint or session ID comes from the guest.
import "agents.flex";
import "permissions.flex";
import "../lib/safe-json.flex";
import "../lib/chat-model.flex";

fn dg_table(){return ag_table("collie_delegates");}
fn dg_fields(){return h_args("worker","scope","evidence",0,0,0);}
fn dg_row(id){
    let table=dg_table();
    if !table || !ag_schema_valid(table,dg_fields(),"222"){return 0;}
    return ag_find(table,0,h_int(id),-1);
}
fn dg_load(id){
    let row=dg_row(id);if !row{return 0;}
    return sj_parse(ag_text(row,1));
}
fn dg_visual(scope){return h_equal(cj_text(scope,"role"),"visual");}
fn dg_local(scope){return h_equal(cj_text(scope,"target"),"this_phone");}
fn dg_browser(scope){return h_equal(cj_text(scope,"target"),"browser");}
fn dg_desktop(scope){return h_equal(cj_text(scope,"target"),"desktop");}
fn dg_supported(role,target){
    if h_equal(role,"visual"){return h_equal(target,"this_phone") || h_equal(target,"browser") || h_equal(target,"android") || h_equal(target,"desktop");}
    return h_equal(role,"analysis") && h_equal(target,"text");
}
fn dg_available(config,scope){
    if !dg_supported(cj_text(scope,"role"),cj_text(scope,"target")){return 0;}
    if !h_len(cj_text(scope,"turn")) || !h_equal(cj_text(config,"delegation_turn"),cj_text(scope,"turn")){return 0;}
    // A launch entry, phone-control permission or saved cookie never grants
    // access to this display. Only the native, per-turn handoff can do that.
    if dg_browser(scope) && (!cj_int(config,"browser_control") || cj_int(config,"desktop")){return 0;}
    return !dg_visual(scope) || h_equal(cj_text(config,"delegation_target"),cj_text(scope,"target"));
}
fn dg_granted(config,scope){
    if !dg_available(config,scope){return 0;}
    let policy=cj_get(config,"permissions");
    if !cp_deferred_allowed(policy,"workers",scope){return 0;}
    if dg_browser(scope) && !cp_deferred_allowed(policy,"internet",scope){return 0;}
    if dg_local(scope) && (!cp_deferred_allowed(policy,"accessibility",scope) || !cp_deferred_allowed(policy,"screen_capture",scope)){return 0;}
    return 1;
}
fn dg_allowed(config,scope){
    if !dg_granted(config,scope){return 0;}
    let now=net_now();let start=cj_int(scope,"start_ms");
    return start>=0 && now>=start && now-start<300000;
}
// One input owner per active display. A normal worker never gains input
// rights, and the coordinator cannot mix direct input with a running job.
fn dg_busy(){
    if !cw_db || !dg_table(){return 0;}
    let table=ag_table("collie_workers");if !table{return 0;}
    let rows=load64(table+24);let i=0;
    while i<fd_size(rows){
        let row=fd_table_row(table,i);
        if ag_scoped(row) && !ag_terminal(ag_text(row,2)) && dg_visual(dg_load(flexdb_rowid(row))){return 1;}
        i=i+1;
    }
    return 0;
}
fn dg_text(value,limit){
    return db_kind(value)==2 && db_bytes(value)>0 && db_bytes(value)<=limit && db_bytes(value)==h_len(db_word(value)) && h_len(h_trim(db_word(value)))>0;
}
fn dg_prepare(request,reviewed){
    if ag_owner{return cw_fail("Only the main chat can delegate a task.");}
    if db_count(request)!=6 || !dg_text(db_at(request,1),24) || !dg_text(db_at(request,2),32) ||
        !dg_text(db_at(request,3),8192) || !dg_text(db_at(request,4),1024) || db_kind(db_at(request,5))!=1{
        return cw_fail("Use a role, target, goal (1..8192 bytes), success condition (1..1024 bytes) and decision limit.");
    }
    let role=db_word(db_at(request,1));let target=db_word(db_at(request,2));let limit=db_word(db_at(request,5));
    if !dg_supported(role,target){return cw_fail("Use visual with browser, this_phone, android or desktop, or analysis with text.");}
    if limit<1 || limit>64{return cw_fail("Choose a decision limit of 1 to 64.");}
    if h_equal(role,"analysis"){limit=1;}
    let scope=j_object();j_set(scope,"role",j_string(role));j_set(scope,"target",j_string(target));
    j_set(scope,"turn",j_string(cj_text(cw_config,"delegation_turn")));
    j_set(scope,"limit",j_int(limit));j_set(scope,"success",j_string(db_word(db_at(request,4))));
    j_set(scope,"reviewed_permissions",reviewed);
    if !dg_available(cw_config,scope){
        if dg_browser(scope){return cw_fail("Collie Browser is not shared with this turn. Respect denial or takeover. Do not use phone control as a fallback.");}
        let reason=cj_text(cw_config,"phone_control_error");
        if dg_local(scope) && cj_int(cw_config,"local_phone") && h_len(reason){return cw_fail(reason);}
        return cw_fail("This target is not connected to the active chat turn. Do not select another device.");
    }
    if !ag_open(){return 0;}
    if load64(cw_db+48)==1{return cw_fail("Commit or roll back the transaction before delegating.");}
    if dg_visual(scope) && dg_busy(){return cw_fail("A visual worker already controls this display.");}
    return scope;
}
fn dg_submit(request,scope){
    j_set(scope,"start_ms",j_int(net_now()));
    if !dg_allowed(cw_config,scope){return cw_fail("Delegation permission or screen access has ended.");}
    ag_sequence=ag_sequence+1;
    let key=h_cat3("@delegate/",ag_key,h_cat("/",h_int(ag_sequence)));
    let goal=db_word(db_at(request,3));let title="Terra · Text analysis";
    if dg_visual(scope){
        title="Terra · Android device";
        if dg_local(scope){title="Terra · This phone";}
        if dg_browser(scope){title="Terra · Collie Browser";}
        if dg_desktop(scope){title="Terra · Container desktop";}
    }
    if !flexdb_begin(cw_db){return cw_fail("Cannot begin delegation.");}
    if !ag_schema("collie_delegates",dg_fields(),"222"){flexdb_rollback(cw_db);return cw_fail("Cannot initialize delegation storage.");}
    let ticket=ag_create(title,goal,key);
    if !ticket{flexdb_rollback(cw_db);return 0;}
    let id=db_word(ticket);let old=dg_load(id);
    if old{
        j_set(scope,"start_ms",j_int(cj_int(old,"start_ms")));
        if !h_equal(j_dump(scope),j_dump(old)){flexdb_rollback(cw_db);return cw_fail("This delegation belongs to another request or turn.");}
    }else{
        let values=flexdb_values(cw_db);
        flexdb_add(cw_db,values,flexdb_text(cw_db,h_int(id)));
        flexdb_add(cw_db,values,flexdb_text(cw_db,j_dump(scope)));
        flexdb_add(cw_db,values,flexdb_text(cw_db,""));
        if !flexdb_insert(dg_table(),values){flexdb_rollback(cw_db);return cw_fail("Cannot bind delegation to this turn.");}
    }
    if !flexdb_commit(cw_db){return cw_fail("Cannot save delegated task.");}
    return ticket;
}
// A waiting VM only needs the ID that it already holds. Check the original
// grant and turn before yielding. The final read is a separately gated RPC.
fn dg_pending(request){
    if ag_owner || db_count(request)!=2 || db_kind(db_at(request,1))!=1 || !cw_db || load64(cw_db+48)==1{return 0;}
    let id=db_word(db_at(request,1));let workers=ag_table("collie_workers");if id<=0 || !workers{return 0;}
    let worker=flexdb_get(workers,id);
    if !ag_scoped(worker) || ag_terminal(ag_text(worker,2)) || !dg_allowed(cw_config,dg_load(id)){return 0;}
    return id;
}
fn dg_collect(request){
    if ag_owner || db_count(request)!=2 || db_kind(db_at(request,1))!=1{return cw_fail("Use a delegated worker ID in the main chat.");}
    if !ag_open(){return 0;}
    let id=db_word(db_at(request,1));let worker=flexdb_get(ag_table("collie_workers"),id);
    if !ag_scoped(worker){return cw_fail("Unknown delegated task.");}
    let status=ag_text(worker,2);
    if !ag_terminal(status){return cw_fail("This worker is still running.");}
    let result=ag_text(worker,3);
    if !h_len(result){return cw_fail(h_cat3("Delegation ",status,h_cat(". ",ag_text(worker,4))));}
    let data=dg_row(id);
    if !data{return cw_fail("Missing delegation record.");}
    let scope=sj_parse(ag_text(data,1));
    if !scope || !h_len(cj_text(scope,"turn")) || !h_equal(cj_text(scope,"turn"),cj_text(cw_config,"delegation_turn")){
        return cw_fail("Delegation belongs to an earlier turn. Use worker_get for its saved report.");
    }
    let out=j_object();j_set(out,"result",j_string(result));
    if h_len(ag_text(data,2)) && !h_equal(status,"cancelled"){
        // The deadline limits new work. A result already committed in time
        // stays available to its authorized parent while it waits on siblings.
        if dg_granted(cw_config,scope){j_set(out,"frame",sj_parse(ag_text(data,2)));}
    }
    return out;
}
