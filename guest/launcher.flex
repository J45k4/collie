// Only show an app from the foreground conversation. The host resolves the
// identifier and resumes this program without exposing the app's contents.
fn app_open(id){
    let request=db_request("agent_open_app");db_add(request,db_text(id));
    let ticket=db_rpc(request);if !ticket{return 0;}
    let number=db_word(ticket);syscall(10001,-4,0,0,0,0,0);
    request=db_request("agent_answer");db_add(request,db_int(number));
    if !db_rpc(request){return 0;}return 1;
}
