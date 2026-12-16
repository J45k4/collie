// Check sanitized identity metadata and the real desktop account registry.
import "lib/qa-desktop.flex";
import "lib/qa-login.flex";
import "lib/qa-host.flex";
import "../desktop/host/accounts.flex";
global ac_login=0;
global ac_import=0;
global ac_first=0;
global ac_second=0;
fn ac_metadata(){
    let original=ql_alex();let expected=c_json("{\"name\":\"Alex Example\",\"email\":\"alex@example.test\",\"account_id\":\"account-a\",\"plan\":\"Plus\"}");
    h_assert(qa_same(sa_details(original),expected),"Account display metadata mismatch");
    let fallback=j_copy(original);qa_str(j_need(fallback,"tokens"),"access_token","opaque");
    h_assert(qa_is(sa_details(fallback),"email","old@example.test"),"Missing identity fallback");
    let mismatch=j_copy(original);qa_str(j_need(mismatch,"tokens"),"account_id","another-workspace");
    h_assert(!j_get(sa_details(mismatch),"plan"),"Wrong workspace plan");
    let invalid=c_json("[null,[],{},{\"auth_mode\":\"apikey\"},{\"auth_mode\":\"chatgpt\",\"tokens\":[]}]");let i=0;
    while i<j_count(invalid){h_assert(!qa_present(sa_details(j_at(invalid,i))),"Invalid metadata exposed");i=i+1;}
    let bad=h_args("bad","a.%%%.z",h_cat3("a.",qa_repeat("x",70000),".z"),ql_token(j_array()),ql_token(j_set(j_object(),"https://api.openai.com/profile",j_array())),0);i=0;
    while i<h_count(bad){
        let auth=ql_alex();let tokens=j_need(auth,"tokens");qa_str(tokens,"access_token",h_at(bad,i));qa_str(tokens,"id_token","bad");
        let view=sa_details(auth);h_assert(!j_get(view,"name") && !j_get(view,"email"),"Malformed token produced metadata");i=i+1;
    }
    let bounded=sa_details(ql_profile("Alex\nExample",qa_repeat("x",300),"account-a","plus"));
    h_assert(qa_is(bounded,"name","AlexExample") && qa_is(bounded,"email","old@example.test"),"Unbounded account metadata");
    qa_pass("Malformed claims stay harmless, display metadata is bounded and plans match the account");
}
fn ac_storage(){
    sv=qa_str(j_object(),"data",qa_dir("registry"));qa_flag(sv,"account_metadata",1);j_set(sv,"state",j_object());h_assert(sa_init(),"Account registry failed");
    let shared=qa_path("shared-auth.json");j_save(shared,ql_alex());let a=j_s(sa_add(ql_alex(),shared,1),"id");
    let other=ql_blair();j_save(shared,other);let b=j_s(sa_add(other,shared,1),"id");
    qa_str(other,"last_refresh","B refreshed");j_save(shared,other);sa_refresh(0);
    h_assert(qa_same(sa_auth(a),ql_alex()) && qa_same(sa_auth(b),other),"Shared login path crossed identities");
    h_assert(!syscall(87,shared,0,0,0,0,0) && qa_same(sa_read_auth(),other),"Missing source lost saved login");
    j_save(sa_path(a),other);h_assert(!sa_auth(a) && h_equal(sa_active(),b),"Saved login accepted mismatched identity");se=0;
    let invalid=ql_alex();qa_str(j_need(invalid,"tokens"),"access_token","bad\nheader");
    h_assert(!sa_add(invalid,0,1) && h_equal(sa_active(),b) && j_count(sa_rows())==2,"Invalid credential was saved");se=0;
    qa_pass("Saved logins remain distinct even when their shared source changes or disappears");
}
fn ac_path(id){return h_join(qh_data,h_cat3("accounts/",id,".json"));}
fn ac_registry(){return qa_load(h_join(qh_data,"accounts.json"));}
fn ac_email(email){return qa_is(qh_field("account"),"email",email);}
fn ac_select(id,email){
    qh_text("select_account","id",id);while !ac_email(email){qh_poll();}
    h_assert(qa_is(ac_registry(),"active",id),"Wrong active login");
}
fn ac_transport(name,auth){
    let request=j_set(qa_str(j_object(),"action",name),"auth",auth);let headers=j_need(qa_engine(8,qh_root(),request),"headers");
    h_assert(qa_is(headers,"ChatGPT-Account-ID","account-b") && qa_is(headers,"Authorization",h_cat("Bearer ",sa_access(auth))),"Wrong selected identity on provider transport");
}
fn ac_flow(){
    ac_login=qa_path("account-login.json");ac_import=qa_path("imported.json");j_save(ac_login,ql_alex());j_save(ac_import,ql_blair());
    qh_start("accounts",qh_lag("Working",250),h_args("--auth",ac_login,0,0,0,0));
    h_assert(qa_same(qh_field("account"),sa_details(ql_alex())),"Wrong initial login");
    let reg=ac_registry();ac_first=j_s(reg,"active");let expected=h_buffer();h_append(expected,"account-a",10);h_text(expected,"alex@example.test");
    h_assert(qa_is(j_at(j_need(reg,"entries"),0),"key",h_sha_bytes(h_data(expected),h_size(expected))),"Incompatible account key");
    let refreshed=qa_str(ql_alex(),"last_refresh","synthetic refresh");j_save(ac_login,refreshed);qh_action("refresh_account");
    while !qa_same(qa_load(ac_path(ac_first)),refreshed){qh_poll();}
    j_save(ac_login,ql_blair());qh_action("refresh_account");qh_response();h_assert(ac_email("alex@example.test"),"Refresh switched identity");
    h_save(ac_login,"[]");qh_action("refresh_account");qh_response();h_assert(ac_email("alex@example.test"),"Malformed login replaced saved account");
    qh_text("import_auth","path",ac_import);qh_wait_len("accounts",2);
    ac_second=j_s(qa_find(qh_field("accounts"),"email","blair@example.test"),"id");
    qh_text("import_auth","path",ac_import);qh_response();
    h_assert(ac_email("alex@example.test") && j_count(qh_field("accounts"))==2 && qa_same(qa_load(ac_import),ql_blair()),"Duplicate import switched identity or changed source");
    qh_text("submit","text","Hold this account");qh_wait_text("stream","Working");qh_text("select_account","id",ac_second);qh_ui_notice("Stop active replies and workers");
    h_assert(ac_email("alex@example.test"),"Active reply let user switch identities");qh_action("cancel");qh_idle();
    ac_select(ac_second,"blair@example.test");let current=qa_load(ac_path(ac_second));
    ac_transport("authenticate",current);ac_transport("imagegen_transport",current);
    h_save(ac_import,"{bad json");qh_action("refresh_account");qh_response();h_assert(ac_email("blair@example.test"),"Invalid imported source changed identity");
    h_assert((load64(qa_stat(h_join(qh_data,"accounts"))+24)&511)==448,"Account folder permissions");
    h_assert((load64(qa_stat(ac_path(ac_first))+24)&511)==384 && (load64(qa_stat(ac_path(ac_second))+24)&511)==384,"Account file permissions");
    h_assert(!h_has(j_dump(qh_packets),"access_token") && !h_has(j_dump(qh_packets),"synthetic-private-refresh"),"Private login in client protocol");qh_close();
    qa_pass("Duplicate imports, explicit selection, active reply lock and provider headers use private account copies");
    qh_test("accounts",j_array());h_assert(!qh_active("account") && !qh_active("accounts") && qa_is(ac_registry(),"active",ac_second),"Fixture exposed or changed account");qh_close();
    qh_test("accounts",0);h_assert(ac_email("blair@example.test"),"Lost selected identity on restart");ac_select(ac_first,"alex@example.test");
    let path=ac_path(ac_first);let saved=h_read(path);h_assert(!syscall(87,path,0,0,0,0,0),"Cannot simulate missing test login");
    qh_action("refresh_account");qh_wait_int("authenticated",0);h_assert(qa_is(ac_registry(),"active",ac_first),"Missing login triggered silent fallback");
    h_save_bytes(path,saved,h_len(saved),384);qh_action("refresh_account");qh_wait_int("authenticated",1);
    qh_navigation(c_json("{\"page\":\"settings\",\"settings_section\":\"account\",\"draft\":\"Saved draft\"}"));
    while !qa_is(cj_get(qh_saved(),"navigation"),"draft","Saved draft"){qh_poll();}
    let history=j_dump(qh_saved());h_assert(!h_has(history,"alex@example.test") && !h_has(history,"synthetic-private-refresh"),"Saved login information entered history");
    qh_close();qa_pass("Selection is durable, hidden in fixtures and never falls back to another login");
}
fn ac_capture(){
    qa_data=qh_data;qa_pair(qa_extra,"--auth",ac_path(ac_first));qa_replay("desktop-account-identity",45);
    h_assert(qa_is(j_need(qa_state,"account"),"email","alex@example.test") && j_count(j_need(qa_state,"accounts"))==2,"Account list missing");
    qa_draft("Saved draft");qa_shows(h_cat3("settings-saved-",ac_first,"-email"));qa_shows(h_cat3("settings-saved-",ac_second,"-email"));
    qa_press(120,h_cat("settings-account-use-",ac_second));qa_replay("desktop-account-switched",45);qa_draft("Saved draft");
    h_assert(qa_is(j_need(qa_state,"account"),"email","blair@example.test") && qa_is(ac_registry(),"active",ac_second),"Click did not switch account");
    qa_pass("Account settings show both logins and a mouse click selects the other without losing the draft");
}
fn ac_discovery(){
    let dir=qa_dir("legacy");let data=h_join(dir,"data");h_mkdir(data);let old=h_join(dir,"auth.json");j_save(old,ql_alex());
    j_save(h_join(data,"settings.json"),qa_str(j_object(),"auth_file",old));qh_test("legacy",0);
    h_assert(ac_email("alex@example.test") && qa_same(qa_load(old),ql_alex()) && !j_get(qa_load(h_join(data,"settings.json")),"auth_file"),"Legacy auth migration failed");
    qh_close();qa_pass("Existing imported login migrates without overwriting its original file");
    let folder=h_join(h_getenv("HOME"),".codex");h_mkdir(folder);let file=h_join(folder,"auth.json");
    qh_start("late-login",0,h_args("--multi-chat",0,0,0,0,0));h_assert(!qh_active("authenticated") && !qh_active("accounts"),"Unexpected host credentials");
    j_save(file,ql_alex());qh_action("refresh_account");qh_wait_len("accounts",1);let id=j_s(j_at(qh_field("accounts"),0),"id");let copy=ac_path(id);
    h_assert(qh_active("authenticated") && qa_same(qa_load(copy),ql_alex()),"Failed to discover late login");
    let changed=qa_path("changed.json");j_save(changed,ql_blair());h_assert(!syscall(82,changed,file,0,0,0,0),"Cannot update synthetic credentials");
    qh_action("refresh_account");qh_response();
    h_assert(qa_same(qa_load(copy),ql_alex()) && qa_is(j_at(qh_field("accounts"),0),"id",id),"Late login changed identity");
    let updated=qa_str(ql_alex(),"last_refresh","new");j_save(file,updated);qh_action("refresh_account");while !qa_same(qa_load(copy),updated){qh_poll();}
    h_assert(!h_has(j_dump(qh_packets),"synthetic-private-refresh"),"Refresh token leaked");qh_close();
    qa_pass("Late CLI sign-in registers once and follows only that identity");
}
fn main(argc,argv){
    qa_gui(argc,argv,1280,860);if !qa_capture{qa_capture=qa_out;}ac_metadata();ac_storage();ac_flow();ac_capture();ac_discovery();qa_report("account");return 0;
}
