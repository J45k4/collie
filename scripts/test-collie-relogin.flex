// Click a saved login failure, complete the simulated sign-in, and retry once.
import "lib/qa-desktop.flex";
import "lib/qa-login.flex";
global rl_saved=0;
global rl_cards=0;
global rl_messages=0;
global rl_registry=0;
global rl_active=0;
global rl_private=0;
global rl_source=0;
global rl_codex=0;
global rl_stale=0;
fn rl_user(text){
    j_push(rl_cards,qa_str(qa_str(j_object(),"kind","user"),"text",text));
    j_push(rl_cards,c_json("{\"kind\":\"error\",\"text\":\"Codex login rejected; update your account login\"}"));
    j_push(rl_messages,qa_str(qa_str(j_object(),"role","user"),"content",text));
}
fn rl_seed(){
    let saved=c_json("{\"navigation\":{\"page\":\"chat\",\"draft\":\"My unsent draft\"}}");
    j_set(saved,"cards",rl_cards);j_set(saved,"messages",rl_messages);rl_saved=h_join(qa_session("main",saved),"session.json");
}
fn rl_run(name,auth){
    qa_extra=h_vec();if auth{qa_pair(qa_extra,"--auth",auth);}
    qa_replay(name,68);ql_clean(qa_state);
    h_assert(qa_is(qa_state,"page","chat") && qa_is(qa_state,"draft","My unsent draft"),h_cat("Lost chat or draft in ",name));
}
fn rl_unchanged(){
    h_assert(qa_same(j_need(qa_state,"cards"),rl_cards) && qa_same(j_need(qa_load(rl_saved),"messages"),rl_messages),"Reconnection changed chat history");
}
fn rl_probe(name,content,expected,explicit){
    h_save(rl_codex,content);rl_run(name,explicit);
    h_assert(qa_same(qa_load(rl_private),expected) && (load64(qa_stat(rl_private)+24)&511)==384,h_cat("Wrong private login in ",name));
    h_assert(h_equal(h_read(rl_codex),content) && qa_same(qa_load(rl_source),rl_stale),"Changed an external auth file");
    h_assert(qa_is(qa_load(rl_registry),"active",rl_active),"Changed account");rl_unchanged();
    if expected==rl_stale && !explicit{h_assert(qa_visible("card-3-login-signin"),"Missing sign-in action");}
    if expected!=rl_stale{h_assert(qa_visible("card-3-retry"),"Missing retry after login");}
}
fn main(argc,argv){
    qa_gui(argc,argv,1050,800);qa_select("main");
    let dir=h_join(h_getenv("HOME"),".codex");h_mkdir(dir);rl_codex=h_join(dir,"auth.json");
    rl_registry=h_join(qa_data,"accounts.json");rl_cards=j_array();rl_messages=j_array();
    rl_user("What should I pack for the weekend?");rl_user("Will it rain on Sunday?");rl_seed();
    let expired=qa_path("expired.json");let fresh=qa_path("fresh.json");
    j_save(expired,ql_plain("selected","expired"));j_save(fresh,ql_plain("selected","fresh"));ql_start(fresh);
    rl_run("reconnect",expired);h_assert(!qa_visible("card-1-login-signin") && qa_visible("card-3-login-signin"),"Expected one sign-in action");
    rl_active=j_s(qa_load(rl_registry),"active");rl_private=h_join(h_join(qa_data,"accounts"),h_cat(rl_active,".json"));
    qa_press(220,"card-3-login-signin");rl_run("connected",expired);
    h_assert(qa_visible("card-3-restored") && c_flag(qa_box("composer-draft"),"focused"),"Composer lost focus");
    let registry=qa_load(rl_registry);let entries=j_need(registry,"entries");
    h_assert(j_count(entries)==1 && qa_is(registry,"active",rl_active) && qa_same(qa_load(rl_private),qa_load(fresh)) && qa_same(qa_load(expired),ql_plain("selected","expired")),"Renewal changed accounts or source");
    rl_run("restart",0);h_assert(!qa_visible("card-3-login-signin") && qa_visible("card-3-restored"),"Login did not persist");rl_unchanged();
    qa_pass("One click renews the same account, retains the chat and draft, and survives restart");
    j_save(qa_fixture,qa_main(qa_one(qa_turn(qa_message("Reconnected")))));
    qa_press(220,"card-3-retry");rl_run("retried",0);let saved=qa_load(rl_saved);let cards=j_need(saved,"cards");
    h_assert(qa_prefix(cards,rl_cards,1) && qa_is(qa_last(cards),"text","Reconnected") && !qa_visible("card-3-retry") && qa_prefix(j_need(saved,"messages"),rl_messages,1),"Retry changed history");
    qa_pass("Explicit retry uses the original message once and preserves the unsent draft");
    let now=qa_now();rl_source=j_s(j_at(entries,0),"source");rl_stale=ql_auth("selected","old",now-7200,now-3600);
    j_save(rl_source,rl_stale);j_save(rl_private,rl_stale);rl_seed();qa_fixture=0;
    let valid=ql_auth("selected","cli",now-100,now+3600);let other=ql_auth("else","cli",now-10,now+5000);
    qa_str(j_need(other,"tokens"),"account_id","selected");rl_probe("malformed","{",rl_stale,0);
    rl_probe("different-user",j_dump(other),rl_stale,0);rl_probe("different-account",j_dump(ql_plain("else","other")),rl_stale,0);
    rl_probe("codex",j_dump(valid),valid,0);rl_probe("codex-restart",j_dump(valid),valid,0);rl_probe("stale-cli",j_dump(rl_stale),valid,0);
    qa_pass("Only a matching, fresher CLI login restores the account and offers retry");
    let newer=ql_auth("selected","newer",now-5,now+7200);let override=qa_dir("custom-codex");
    j_save(h_join(override,"auth.json"),newer);h_setenv("CODEX_HOME",override);rl_probe("custom-codex",j_dump(valid),newer,0);
    h_setenv("CODEX_HOME",0);rl_probe("keep-newer",j_dump(valid),newer,0);rl_probe("explicit",j_dump(newer),rl_stale,rl_source);
    qa_pass("CODEX_HOME and --auth retain precedence and old credentials cannot replace a newer login");return 0;
}
