// Desktop only. The VM receives an exit report, never the authentication channel.
fn sudo_run(argv,reason){
    let r=db_request("agent_sudo");db_add(r,argv);db_add(r,db_text(reason));
    let ticket=db_rpc(r);if !ticket{return 0;}
    let id=db_word(ticket);syscall(10001,-4,0,0,0,0,0);
    r=db_request("agent_answer");db_add(r,db_int(id));return db_rpc(r);
}
