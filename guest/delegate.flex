// Start several independent jobs before waiting. A display has one owner.
fn delegate_start(role,target,goal,success,limit){
    let r=db_request("worker_delegate");
    db_add(r,db_text(role));db_add(r,db_text(target));db_add(r,db_text(goal));
    db_add(r,db_text(success));db_add(r,db_int(limit));
    return db_word(db_rpc(r));
}
fn delegate_wait(id){
    if id<=0{db_last_error="Unknown delegated task.";db_last_error_details=0;return 0;}
    let r=db_request("worker_collect");db_add(r,db_int(id));
    let report=db_rpc(r);
    // Only a live, scoped ID can suspend this program. Unknown, general
    // and already finished workers resolve without a checkpoint.
    if report && db_kind(report)==1{
        syscall(10001,id,0,0,0,0,0);
        report=db_rpc(r);
    }
    if report{db_io(0,1,db_word(report),db_bytes(report));db_io(0,1,"\n",1);}
    return report;
}
fn delegate(role,target,goal){
    let id=delegate_start(role,target,goal,"Verify the requested outcome. Report uncertainty or blockers.",32);
    if !id{return 0;}
    return delegate_wait(id);
}
