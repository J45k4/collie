// Real account login lifecycle with an isolated, native Codex protocol peer.
import "lib/qa-desktop.flex";
import "lib/qa-host.flex";
import "lib/qa-login.flex";
global li_source=0;
global li_other=0;
fn li_start(method){qh_text("start_account_login","method",method);}
fn li_device(){li_start("device");}
fn li_browser(){li_start("browser");}
fn li_homes(){return h_join(qh_data,"account-logins");}
fn li_home(){
    let homes=h_entries(li_homes());h_assert(h_count(homes)==1,"Expected one private login home");return h_join(li_homes(),h_at(homes,0));
}
fn li_pid(home){
    let path=h_join(home,"peer.pid");qa_await(path,2000);return h_number(h_read(path));
}
fn li_gone(pid){
    let path=h_cat("/proc/",h_int(pid));let end=net_now()+2000;while h_exists(path) && net_now()<end{h_sleep(10);}
    h_assert(!h_exists(path),"Login process still running");
}
fn li_empty(){h_assert(!h_exists(li_homes()) || !h_count(h_entries(li_homes())),"Attempt left credentials behind");}
fn li_safe(){
    let trace=j_dump(qh_packets);h_assert(!h_has(trace,"synthetic-private-refresh") && !h_has(trace,"synthetic-inherited-key") && !h_has(trace,"access_token") && !h_has(trace,"private synthetic error"),"Private login details in client stream");
}
fn li_open(name,mode,auth){
    h_setenv("COLLIE_LOGIN_MODE",mode);let options=0;if auth{options=h_args("--auth",li_source,0,0,0,0);}
    qh_start(name,j_array(),options);
}
fn li_complete(mode,method,with_account){
    li_open(h_cat3(mode,"-",method),mode,with_account);let id="";
    if with_account{id=j_s(j_at(qh_field("accounts"),0),"id");}
    li_start(method);qh_login_state("completed");qh_wait_len("accounts",1+with_account);
    let account=qh_field("account");let home=li_home();
    h_assert(qa_same(qa_load(h_join(home,"environment.json")),c_json("{\"isolated\":true,\"api_key_present\":false}")),"Login inherited API credentials");
    li_gone(li_pid(home));li_safe();
    if with_account{
        h_assert(qa_is(account,"email","alex@example.test") && qa_is(qa_load(h_join(qh_data,"accounts.json")),"active",id) && qa_same(qa_load(li_source),ql_alex()),"Adding an account switched or overwrote the current login");
    }else{
        h_assert(qa_is(account,"email","blair@example.test") && qa_is(qh_field("account_login"),"message","Signed in. This account is now selected."),"First sign-in did not select account");
    }
    qh_close();
}
fn li_cancel(mode){
    li_open(mode,mode,1);let id=j_s(j_at(qh_field("accounts"),0),"id");li_device();qh_login_state("waiting");
    let login=qh_field("account_login");let pid=li_pid(li_home());
    h_assert(qa_is(login,"code","TEST-CODE") && qa_is(login,"url","https://auth.openai.com/codex/device"),"Missing verification code");
    qh_text("select_account","id",id);qh_ui_notice("Finish or cancel");qh_action("cancel_account_login");qh_login_state("cancelled");
    li_gone(pid);li_empty();li_safe();h_assert(j_count(qh_field("accounts"))==1 && qa_is(j_at(qh_field("accounts"),0),"id",id),"Late completion imported an account");qh_close();
}
fn li_switch(){
    li_open("switch","wait",0);li_browser();qh_login_state("waiting");let home=li_home();let pid=li_pid(home);
    h_assert(h_starts(j_s(qh_field("account_login"),"url"),"https://"),"Missing browser link");
    li_device();while !qa_is(qh_field("account_login"),"code","TEST-CODE"){qh_poll();}
    h_assert(!h_exists(home) && qa_is(qh_field("account_login"),"method","device"),"Previous login not removed");li_gone(pid);
    pid=li_pid(li_home());qh_close();li_gone(pid);li_empty();
    li_open("hang","hang",0);li_browser();qh_login_state("starting");pid=li_pid(li_home());qh_action("cancel_account_login");qh_login_state("cancelled");li_gone(pid);li_empty();qh_close();
    qa_pass("Changing method, closing the app and cancelling a stalled sign-in reap the peer");
}
fn li_errors(){
    let modes=qa_words("failure no-auth invalid-url start-error exit");let i=0;
    while i<h_count(modes){
        let mode=h_at(modes,i);li_open(mode,mode,0);li_device();qh_login_state("error");li_empty();li_safe();
        h_assert(!qh_active("accounts"),"Failed login imported credentials");qh_close();i=i+1;
    }
    h_setenv("COLLIE_LOGIN_MODE","wait");qh_test("busy",qh_lag("Working",250));qh_text("submit","text","Hold this reply");
    qh_wait_text("stream","Working");li_device();qh_ui_notice("Stop active");li_empty();qh_action("cancel");qh_idle();qh_close();
    qa_pass("Failed, invalid or disconnected logins and active replies cannot import credentials");
}
fn li_busy_port(){
    let fd=syscall(41,2,0x80001,0,0,0,0);let addr=h_zero(h_take(16),16);store64(addr,0x0100007f00000002);store8(addr+2,1455>>8);store8(addr+3,1455&255);
    h_assert(fd>=0 && !syscall(49,fd,addr,16,0,0,0),"Free loopback port 1455 required for browser sign-in test");
    li_open("port","wait",0);li_browser();qh_ui_notice("use device code");li_empty();qh_close();h_close(fd);
    qa_pass("An occupied browser callback port offers device code sign-in");
}
fn li_capture(){
    h_setenv("COLLIE_LOGIN_MODE","wait");qa_pair(qa_extra,"--auth",li_source);
    qa_click(100,"chat-menu","menu");qa_click_id(160,"settings-nav-account","settings_section",2);
    qa_click_id(220,"settings-account-device","start_account_login",1);qa_replay("desktop-account-device-login",65);
    qa_shows("settings-signin-code settings-signin-open settings-signin-cancel");
    h_assert(qa_is(j_need(qa_state,"account_login"),"code","TEST-CODE") && j_count(j_need(qa_state,"accounts"))==1,"Missing device login");
    qh_data=qa_data;li_empty();qa_pass("Device-code view shows the link and Cancel, then cleans up on close");
}
fn main(argc,argv){
    qa_gui(argc,argv,1280,860);if !qa_capture{qa_capture=qa_out;}
    li_source=qa_path("first.json");li_other=qa_path("second.json");j_save(li_source,ql_alex());j_save(li_other,ql_blair());ql_start(li_other);
    h_setenv("OPENAI_API_KEY","synthetic-inherited-key");li_busy_port();
    li_complete("complete","device",0);li_complete("complete","browser",1);li_complete("early","device",0);
    qa_pass("Browser, device and early completion isolate credentials and preserve current selection");
    li_cancel("wait");li_cancel("late");qa_pass("Device cancellation rejects late completion and concurrent selection");
    li_switch();li_errors();li_capture();qa_report("login");return 0;
}
