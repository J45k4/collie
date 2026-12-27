// Privilege-free end-to-end approval tests. Test builds can launch only
// the private fake executable. The production replay must reject the call.
import "lib/qa-desktop.flex";
global ad_fake=0;
global ad_prod=0;
global ad_secret=0;
global ad_review=0;
global ad_box=0;
fn ad_copy(dir,production){
    let names=qa_words("collie-desktop collie-askpass engine broker.so service-native ui-host");
    if production{h_add(names,"admin.so");}let i=0;
    while i<h_count(names){h_ok(h_args("cp","-p",qa_bin(h_at(names,i)),dir,0,0));i=i+1;}
}
fn ad_setup(){
    ad_fake=qa_dir("test");ad_prod=qa_dir("production");ad_secret="Test-only-P4ss!";ad_copy(ad_fake,0);ad_copy(ad_prod,1);
    let fake=h_join(ad_fake,"fake-sudo");let cc=qa_words("cc -O2 -Wall -Wextra -Werror");
    let args=qa_append(h_vec(),cc);h_add(args,"tests/collie/admin-sudo.c");qa_pair(args,"-o",fake);h_ok(args);
    args=qa_append(h_vec(),cc);h_add(args,"-shared");h_add(args,"-fPIC");h_add(args,h_cat3("-DCOLLIE_TEST_SUDO=\"",fake,"\""));
    h_add(args,"desktop/admin/broker.c");qa_pair(args,"-o",h_join(ad_fake,"admin.so"));h_add(args,"-lssl");h_add(args,"-lcrypto");h_ok(args);
    let checks=qa_path("admin-checks");qa_append(cc,qa_words("-std=c11 tests/collie/admin-checks.c -lssl -lcrypto"));qa_pair(cc,"-o",checks);
    h_ok(cc);h_ok(h_args(checks,0,0,0,0,0));
}
fn ad_seed(name,mode){
    qa_select("main");qa_session("main",j_set(qa_nav("Check the service"),"permissions",qa_str(j_object(),"approval_reviewer","auto_review")));
    let code=h_buffer();
    h_text(code,"fn main(){\nlet a=db_list();db_add(a,db_text(\"/usr/bin/example\"));db_add(a,db_text(\"");
    h_text(code,mode);h_text(code,"\"));db_add(a,db_text(\"one argument; $HOME\"));\n");
    let request="r=sudo_run(a,\"Check the print service\");\n";let error="if !r{db_io(0,2,db_error(),db_len(db_error()));return 1;}\n";
    h_text(code,"let ");h_text(code,request);
    if h_equal(name,"interrupted"){h_text(code,"if !r{r=sudo_run(a,\"A new request after restoring\");}if !r{return 1;}\n");}
    else{h_text(code,error);}
    h_text(code,"db_io(0,1,db_word(r),db_bytes(r));\n");
    if h_equal(name,"phone"){h_text(code,request);h_text(code,error);}
    h_text(code,"return 0;}");
    j_save(qa_fixture,j_push(qa_one(qa_done(qa_tool(h_data(code),"test"))),qa_done(qa_message("Test complete"))));
}
fn ad_scan(dir){
    let names=h_entries(dir);let i=0;
    while i<h_count(names){
        let file=h_join(dir,h_at(names,i));
        if h_isdir(file){ad_scan(file);}
        else if (load64(qa_stat(file)+24)&0xf000)==0x8000{h_assert(!qa_file_has(file,ad_secret),"Synthetic password persisted");}i=i+1;
    }
}
fn ad_phone(args){
    let tail=qa_path("tail-profile");let profile=qa_path("profile");let pair=qa_bin("collie-pair");
    h_ok(h_args(pair,tail,"100.64.1.23",0,0,0));h_assert(h_equal(h_read(h_join(tail,"listen")),"100.64.1.23 48743\n"),"Tailnet address rejected");
    let port=h_int(qa_port());let bad=qa_words("0.0.0.0 192.168.1.1 100.128.0.1 example.org");let i=0;
    while i<h_count(bad){
        h_assert(h_status(h_run(h_args(pair,profile,h_at(bad,i),port,0,0))) && !h_exists(profile),"Invalid listen address accepted");i=i+1;
    }
    h_ok(h_args(pair,profile,"127.0.0.1",port,0,0));let names=h_entries(profile);i=0;
    while i<h_count(names){qa_private(h_join(profile,h_at(names,i)));i=i+1;}
    let client=h_args("java","-cp",ad_fake,"org.flexscript.collie.AdminClientTest",h_join(profile,"phone.collie"),0);
    // Let the user's JDK manager resolve its tools under its own home.
    let profile_env=h_env;h_env=qa_argv+(qa_argc+1)*8;
    let build=h_args("javac","--release","8","-Xlint:-options","-d",ad_fake);
    h_add(build,"android/ApprovalClient.java");h_add(build,"tests/collie/AdminClientTest.java");h_ok(build);
    h_env=profile_env;qa_pair(args,"--approvals",profile);let p=h_spawn(args,"",0);
    h_env=qa_argv+(qa_argc+1)*8;let phone=h_spawn(client,"",0);h_env=profile_env;
    h_check(qa_wait(phone,15000),0,0);qa_wait(p,13000);
    let raw=h_read(h_join(profile,"client.key"));let key=h_hex(raw,h_file_size);
    h_assert(!h_has(h_out(p),key) && !h_has(h_err(p),key),"Pairing key leaked into trace");return p;
}
fn ad_interrupted(args){
    let p=h_spawn(args,"",0);let path=h_join(qa_data,"sessions/main/session.json");let end=net_now()+5000;
    while !qa_is(qa_load(path),"phase","admin"){h_assert(!h_pump(p,25) && net_now()<end,"Missing pending checkpoint");}
    h_ok(h_args("cp","-a",qa_data,qa_path("checkpoint"),0,0));
    let copy=qa_dir("relocated");h_ok(h_args("cp","-a",qa_path("checkpoint"),h_join(copy,"data"),0,0));qa_copy(qa_fixture,h_join(copy,"fixture"));
    return qa_wait(p,10000);
}
fn ad_run(name,mode,ms){
    let dir=qa_dir(name);qa_data=h_join(dir,"data");qa_fixture=h_join(dir,"fixture");let extra=qa_events;qa_events=j_array();
    if h_equal(name,"restored"){
        // The SDK binds the pending call to the original workspace path.
        // Restore the snapshot there after the first host has shut down.
        qa_data=qa_path("interrupted/data");qa_fixture=qa_path("interrupted/fixture");
        h_ok(h_args("mv",qa_data,qa_path("after-shutdown"),0,0,0));
        h_ok(h_args("mv",qa_path("checkpoint"),qa_data,0,0,0));
        qa_click(130,"chat-continue","resume_main");
    }
    else if h_equal(name,"relocated"){qa_click(130,"chat-continue","resume_main");}
    else{h_mkdir(qa_data);ad_seed(name,mode);qa_click(130,"composer-send","send");}
    let i=0;while i<j_count(extra){j_push(qa_events,j_at(extra,i));i=i+1;}
    let pkg=ad_fake;if h_equal(name,"disabled"){pkg=ad_prod;}
    let args=qa_window();store64(args+8,h_join(pkg,"collie-desktop"));
    qa_pair(args,"--app",h_absolute("desktop"));h_add(args,"--hidden");qa_pair(args,"--run-ms",h_int(ms));
    let p=0;
    if h_equal(name,"phone"){p=ad_phone(args);}
    else if h_equal(name,"interrupted"){p=ad_interrupted(args);}
    else{p=qa_wait(h_spawn(args,"",0),18000);}
    h_assert(!qa_contains(h_out(p),h_size(load64(p+16)),ad_secret) && !qa_contains(h_err(p),h_size(load64(p+24)),ad_secret),"Synthetic password leaked in trace");
    h_check(p,0,0);qa_collect(name);ad_scan(qa_data);
    h_assert(!qa_file_has(qa_path("state.json"),ad_secret) && !qa_file_has(qa_path("layout.json"),ad_secret),"Synthetic password exposed to client");
}
fn ad_tap(layout,key,at){
    let box=j_need(layout,key);qa_tap(at,j_n(box,"x")+j_n(box,"width")/2,j_n(box,"y")+j_n(box,"height")/2);
}
fn ad_approve(){ad_tap(ad_review,"admin-approve",800);}
fn ad_cards(){return j_need(qa_state,"cards");}
fn ad_result(){return j_need(qa_find(ad_cards(),"kind","result"),"observation");}
fn ad_clear(){
    h_assert(!qa_present(j_get(qa_state,"admin_request")) && !cj_int(qa_state,"busy"),"Still waiting for administrator approval");
}
fn main(argc,argv){
    qa_gui(argc,argv,980,760);h_setenv("COLLIE_TRACE_UI","1");ad_setup();
    ad_run("disabled","check",1500);ad_clear();h_assert(h_has(j_dump(ad_cards()),"Sudo requires a live desktop chat"),"Production replay allowed privileged dispatch");
    qa_pass("Production replay cannot trigger privileged operations");
    ad_run("review","check",1500);qa_shows("admin-approve");ad_review=qa_layout;
    let literal=c_json("[\"/usr/bin/example\",\"check\",\"one argument; $HOME\"]");
    h_assert(qa_same(c_json(j_s(j_need(qa_state,"admin_request"),"argv")),literal) && !qa_find(ad_cards(),"kind","result"),"Changed arguments or skipped approval");
    qa_pass("Manual approval is required even with automatic permission review");
    ad_approve();ad_run("password","check",1500);qa_shows("admin-password");ad_box=qa_layout;
    ad_approve();qa_type(1250,h_cat(ad_secret,"x"));qa_key(1300,42,0);ad_tap(ad_box,"admin-submit",1450);ad_run("submit","check",2500);ad_clear();
    h_assert(qa_is(ad_result(),"stdout","Exit 0\nAPPROVED ONCE\n"),"Fake command did not run exactly once");
    qa_pass("Native entry, backspace, askpass and VM resume keep secrets out of traces, drafts and files");
    ad_tap(ad_review,"admin-deny",800);ad_run("deny","check",2000);h_assert(h_has(j_dump(ad_cards()),"Administrator command denied.") && !cj_int(qa_state,"busy"),"Denial failed");
    ad_approve();ad_run("nopass","nopass",2000);h_assert(h_has(j_dump(ad_cards()),"PASSWORDLESS") && !cj_int(qa_state,"busy"),"Passwordless command failed");
    qa_pass("Denial, passwordless commands, literal arguments and disconnected stdin");
    ad_approve();ad_run("verbose","verbose",2200);let pattern=h_slice(qa_repeat("ABCDEFGHIJKLMNOPQRSTUVWXYZ",316),8192);
    h_assert(qa_is(ad_result(),"stdout",h_cat3("Exit 0\n",pattern,"\n[output truncated]")),"Incorrect output bound");qa_pass("Long output is capped and marked");
    ad_run("interrupted","check",1500);ad_run("relocated","check",1900);ad_clear();
    h_assert(qa_is(qa_state,"notice","Invalid or mismatched agent checkpoint."),"Relocated administrator checkpoint was accepted");
    qa_pass("A copied approval cannot resume in a different workspace");
    ad_run("restored","check",1900);
    h_assert(h_has(j_dump(ad_cards()),"Execution is uncertain") && qa_is(j_need(qa_state,"admin_request"),"reason","A new request after restoring"),"Uncertain operation was replayed");
    qa_pass("Interrupted operation is not replayed and a fresh proposal is allowed");
    ad_run("phone","check",6800);ad_clear();
    h_assert(h_has(j_dump(ad_cards()),"APPROVED ONCE") && h_has(j_dump(ad_cards()),"Administrator command denied."),"Remote approval sequence incomplete");
    qa_pass("Phone client accepts one command and denies the next");return 0;
}
