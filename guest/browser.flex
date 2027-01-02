// The host resolves these numbers inside the current chat. They convey no
// authority by themselves. Start each job before waiting for its result.
fn browser_open(slot){
    if slot==1{return app_open("browser");}
    if slot==2{return app_open("browser:2");}
    if slot==3{return app_open("browser:3");}
    db_last_error="Choose browser 1, 2 or 3.";db_last_error_details=0;return 0;
}
fn browser_start(slot,goal,success,limit){
    if slot==1{return delegate_start("visual","browser:1",goal,success,limit);}
    if slot==2{return delegate_start("visual","browser:2",goal,success,limit);}
    if slot==3{return delegate_start("visual","browser:3",goal,success,limit);}
    db_last_error="Choose browser 1, 2 or 3.";db_last_error_details=0;return 0;
}
