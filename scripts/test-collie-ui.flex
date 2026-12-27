// Every shared screen/reducer, production ARM64 parity and independent widgets.
import "lib/ui-widget-test.flex";
import "../flexscript/scripts/lib/json-check.flex";
import "lib/collie-ui-desktop-test.flex";
import "lib/collie-ui-android-parity-test.flex";
import "lib/collie-autoreview-ui-test.flex";
import "lib/collie-ui-mini-test.flex";
global cu_state=0;global cu_binary=0;global cu_out=0;global cu_qemu=0;global cu_temp=0;global cu_packets=0;global cu_checks=0;
fn cu_pass(text){j_push(cu_checks,j_string(text));h_print(1,h_cat3("PASS ",text,"\n"));return 0;}
fn cu_run(args,request){let p=h_wait(h_spawn(args,j_dump(request),0));h_check(p,0,0);return c_json(h_out(p));}
fn cu_call(request){let result=cu_run(h_args(cu_binary,0,0,0,0,0),request);if cu_out{let android=cu_run(h_args(cu_qemu,h_join(cu_out,"ui-native-test"),"11",cu_temp,0,0),request);h_assert(jc_equal(android,result),"Linux/production Android UI state and patches differ");}return result;}
fn cu_step(action,data,extra){let request=j_object();j_set(request,"state",cu_state);j_set(request,"action",j_string(action));if data{j_set(request,"data",data);}if extra{let pairs=j_value(extra);let i=0;while i<h_count(pairs){let pair=h_at(pairs,i);j_set(request,load64(pair),load64(pair+8));i=i+1;}}let result=cu_call(request);h_assert(!cj_get(result,"error"),j_dump(result));cu_state=cj_get(result,"state");uw_apply(result);let packet=j_object();j_set(packet,"version",cj_get(result,"version"));j_set(packet,"ops",cj_get(result,"ops"));j_set(packet,"page",cj_get(cu_state,"page"));j_set(packet,"action",j_string(action));j_push(cu_packets,packet);return cj_get(result,"command");}
fn cu_update(data){return cu_step("update",data,0);}
fn cu_event(key,value,type){let node=uw_node(key);h_assert(cj_get(node,"action")&&cj_get(node,"action_id"),"Widget event has no actual rendered binding");let event=j_object();j_set(event,"key",j_string(key));j_set(event,"action",cj_get(node,"action"));j_set(event,"action_id",cj_get(node,"action_id"));if !value{value=j_node(0,0);}j_set(event,"value",value);j_set(event,"type",j_string(type));let extra=j_object();j_set(extra,"event",event);return cu_step("event",0,extra);}
fn cu_click(key){return cu_event(key,0,"click");}
fn cu_change(key,value){return cu_event(key,j_string(value),"change");}
fn cu_command(command,expected){h_assert(jc_equal(command,c_json(expected)),j_dump(command));return 0;}
fn cu_field(name,value){let data=j_object();j_set(data,name,value);return cu_update(data);}
fn cu_relogin(){
    cu_field("attachments",j_array());
    cud_clear("{\"platform\":\"linux\",\"viewport_width\":1280,\"viewport_height\":800,\"busy\":false,\"account_busy\":false,\"account_login\":{},\"attachments\":[],\"continuation\":false}");
    let error="Codex login rejected; update your account login";
    cud_data("{\"cards\":[{\"kind\":\"user\",\"text\":\"Question\"},{\"kind\":\"user\",\"text\":\"Follow up\",\"thread_id\":1},{\"kind\":\"error\",\"thread_id\":1,\"text\":\"Codex login rejected; update your account login\"}],\"draft\":\"Main draft\"}");
    cu_click("card-0-thread");cu_change("thread-draft","Keep this");
    h_assert(uw_has("card-2-login-signin"),"No sign-in on saved thread error");
    let notice=j_object();j_set(notice,"text",j_string(error));cu_step("notice",0,notice);
    h_assert(h_equal(uw_text("notice-login-signin"),"Sign in again"),"Login notice only offers dismissal");
    cu_command(cu_click("notice-login-signin"),"{\"kind\":\"start_account_login\",\"method\":\"browser\"}");
    h_assert(h_equal(cj_text(cu_state,"page"),"settings") && uw_has("settings-account-title"),"Missing sign-in status");
    cud_data("{\"account_login\":{\"status\":\"waiting\",\"running\":true,\"method\":\"browser\"}}");
    cu_command(cu_click("settings-signin-device"),"{\"kind\":\"start_account_login\",\"method\":\"device\"}");
    cud_data("{\"account_login\":{\"status\":\"completed\"},\"login_updated\":false}");
    h_assert(uw_has("settings-account-title"),"A different account was treated as a successful refresh");
    cu_click("settings-back");cu_command(cu_click("card-2-login-signin"),"{\"kind\":\"start_account_login\",\"method\":\"browser\"}");
    cud_data("{\"account_login\":{\"status\":\"completed\"},\"login_updated\":true,\"login_restored_through\":3}");
    h_assert(h_equal(cj_text(cu_state,"page"),"chat") && uw_has("thread-draft") && h_equal(cj_text(cu_state,"draft"),"Keep this") && !uw_has("card-2-login-signin"),"Refresh did not return to the original thread and draft");
    cu_command(cu_click("card-2-retry"),"{\"kind\":\"retry_reply\",\"thread_id\":1,\"card_id\":3}");
    h_assert(h_equal(cj_text(cu_state,"draft"),"Keep this"),"Retry cleared the unsent draft");
    cu_click("thread-close");h_assert(h_equal(cj_text(cu_state,"draft"),"Main draft"),"Lost main draft during sign-in");
    cud_cards("error","Network unavailable");h_assert(!uw_has("card-0-login-signin") && uw_has("card-0-body"),"Non-auth error offered sign-in");
    cud_clear("{\"platform\":\"android\",\"busy\":false,\"account_busy\":false,\"account_login\":{},\"authenticated\":false}");
    cu_command(cu_click("welcome-connect"),"{\"kind\":\"refresh_account\",\"keyboard\":\"hide\"}");
    h_assert(h_equal(cj_text(cu_state,"page"),"accounts") && uw_has("accounts-title"),"Mobile welcome did not open OpenAI accounts");
    cu_click("accounts-back");
    cud_data("{\"draft\":\"Phone draft\",\"cards\":[{\"kind\":\"user\",\"text\":\"What next?\"},{\"kind\":\"error\",\"text\":\"ChatGPT login rejected. Let Codex refresh auth.json or run codex login.\"}]}");
    h_assert(h_equal(uw_text("card-1-login-title"),"Sign-in required"),"No sign-in request without an account");
    cu_command(cud_data("{\"authenticated\":true,\"check_saved_login\":true}"),"{\"kind\":\"check_account\"}");
    h_assert(uw_has("card-1-login-check") && !uw_has("card-1-retry"),"A saved account was treated as a verified login");
    cu_command(cud_data("{\"account\":{\"can_refresh\":true},\"check_saved_login\":true}"),"{\"kind\":\"check_account\",\"recover\":true}");
    cu_command(cu_click("card-1-login-check"),"{\"kind\":\"check_account\"}");
    cu_command(cud_data("{\"account_login\":{\"status\":\"checking\",\"running\":true,\"method\":\"check\"}}"),"{\"kind\":\"none\"}");
    h_assert(uw_has("card-1-login-cancel") && !uw_has("card-1-login-signin"),"Check started a new browser login");
    cu_command(cud_data("{\"check_saved_login\":true,\"account_login\":{\"status\":\"checking\",\"running\":true,\"method\":\"check\",\"refreshing\":true,\"message\":\"Renewing your login without resending your message.\"}}"),"{\"kind\":\"none\"}");
    h_assert(h_equal(uw_text("card-1-login-title"),"Renewing login…") && h_has(uw_text("card-1-login-detail"),"without resending") && !uw_has("card-1-retry") && uw_has("card-1-login-cancel") && h_equal(cj_text(cu_state,"draft"),"Phone draft"),"Automatic renewal hid cancellation or changed the draft");
    cud_data("{\"account_login\":{\"status\":\"error\",\"method\":\"check\",\"can_refresh\":true,\"message\":\"Couldn’t renew your login. Check your connection and try again.\"}}");
    h_assert(uw_has("card-1-login-refresh") && !uw_has("card-1-retry") && !uw_has("card-1-login-check"),"Temporary renewal failure should allow renewal without resending");
    cu_command(cu_click("card-1-login-refresh"),"{\"kind\":\"refresh_login\"}");
    cud_data("{\"account\":{},\"account_login\":{\"status\":\"error\",\"method\":\"check\",\"message\":\"No connection\"}}");
    h_assert(h_equal(uw_text("card-1-login-detail"),"No connection") && uw_has("card-1-login-check"),"Network failure forced another sign-in");
    cud_data("{\"account_login\":{\"status\":\"rejected\",\"method\":\"check\",\"message\":\"Rejected\"}}");
    h_assert(uw_has("card-1-login-device") && !uw_has("card-1-retry"),"Rejected login enabled a retry");
    h_assert(!uw_has("card-1-login-refresh"),"A copied login was offered automatic refresh");
    cud_data("{\"account_login\":{\"status\":\"rejected\",\"method\":\"check\",\"can_refresh\":true,\"message\":\"Rejected\"}}");
    cu_command(cu_click("card-1-login-refresh"),"{\"kind\":\"refresh_login\"}");
    cu_command(cud_data("{\"account_login\":{\"status\":\"verified\",\"method\":\"check\"},\"login_restored_through\":2}"),"{\"kind\":\"none\"}");
    h_assert(uw_has("card-1-retry") && !uw_has("card-1-login-signin"),"Verified login still asks for sign-in");
    cu_command(cud_data("{\"check_saved_login\":true,\"account_login\":{}}"),"{\"kind\":\"none\"}");
    h_assert(uw_has("card-1-retry"),"Saved recovery did not survive reloading");
    cud_data("{\"login_restored_through\":0,\"authenticated\":false}");
    cu_command(cu_click("card-1-login-signin"),"{\"kind\":\"start_account_login\",\"method\":\"browser\"}");
    h_assert(h_equal(cj_text(cu_state,"page"),"accounts") && uw_has("accounts-title"),"Mobile relogin did not open OpenAI accounts");
    cud_data("{\"account_login\":{\"status\":\"waiting\",\"running\":true,\"method\":\"browser\",\"url\":\"https://auth.openai.com/oauth/authorize\"}}");
    cu_command(cu_click("settings-signin-open"),"{\"kind\":\"open_account_login\"}");
    cu_command(cu_click("settings-signin-copy"),"{\"kind\":\"copy\",\"text\":\"https://auth.openai.com/oauth/authorize\"}");
    cud_data("{\"account_login\":{\"status\":\"returned\",\"running\":true,\"method\":\"browser\",\"url\":\"https://auth.openai.com/oauth/authorize\"}}");
    h_assert(h_equal(uw_text("settings-signin-open"),"Open in browser"),"No full browser fallback");
    cu_click("accounts-back");
    h_assert(h_equal(uw_text("card-1-login-title"),"Sign-in unfinished"),"Browser return still shows a stale error");
    cu_command(cu_click("card-1-login-signin"),"{\"kind\":\"none\"}");
    cu_click("accounts-back");
    cu_command(cu_click("card-1-login-device"),"{\"kind\":\"start_account_login\",\"method\":\"device\"}");
    cu_command(cu_click("settings-signin-device"),"{\"kind\":\"start_account_login\",\"method\":\"device\"}");
    cud_data("{\"account_login\":{\"status\":\"waiting\",\"running\":true,\"method\":\"device\",\"url\":\"https://auth.openai.com/codex/device\",\"code\":\"TEST-CODE\",\"message\":\"Enter code\"}}");
    h_assert(h_equal(uw_text("settings-signin-code"),"TEST-CODE"),"Missing mobile device code");
    cu_command(cu_click("settings-signin-copy-code"),"{\"kind\":\"copy\",\"text\":\"TEST-CODE\"}");
    cu_command(cu_click("settings-signin-cancel"),"{\"kind\":\"cancel_account_login\"}");
    cud_data("{\"account_login\":{},\"accounts\":[{\"id\":\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"name\":\"Alex Example\",\"email\":\"alex@example.test\",\"active\":true,\"available\":true},{\"id\":\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"name\":\"Blair Example\",\"email\":\"blair@example.test\",\"active\":false,\"available\":true}]}");
    cu_command(cu_click("settings-account-import"),"{\"kind\":\"import_auth\"}");
    h_assert(h_equal(cj_text(cu_state,"page"),"accounts"),"Mobile import_auth left accounts page");
    cu_command(cu_click("settings-account-use-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"),"{\"kind\":\"select_account\",\"id\":\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"}");
    cu_command(cu_click("settings-account-remove-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"),"{\"kind\":\"remove_account\",\"id\":\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\"}");
    let mnav=cud_nav();
    h_assert(h_equal(cj_text(mnav,"page"),"accounts") && !cj_get(mnav,"account") && !cj_get(mnav,"accounts") && !cj_get(mnav,"account_login"),"Account state leaked into mobile navigation snapshot");
    cud_data("{\"account_login\":{\"status\":\"completed\"},\"login_updated\":true,\"login_restored_through\":2,\"authenticated\":true}");
    h_assert(h_equal(cj_text(cu_state,"page"),"chat") && h_equal(cj_text(cu_state,"draft"),"Phone draft"),"Mobile login did not return to chat");
    cu_command(cu_click("card-1-retry"),"{\"kind\":\"retry_reply\",\"thread_id\":0,\"card_id\":2}");
    h_assert(h_equal(cj_text(cu_state,"draft"),"Phone draft"),"Phone login retry cleared the draft");
    cu_pass("login recovery handles saved failures, account selection, thread drafts and mobile OAuth/import and retry");
    cu_login_expiry();
    cu_go_account_test();cu_idle_summary_test();
    cu_link_test();
}
fn cu_link_test(){
    cud_clear("{\"platform\":\"linux\",\"viewport_width\":1280,\"viewport_height\":800,\"busy\":false,\"account_busy\":false,\"account_login\":{}}");
    cu_click("desktop-settings");cu_click("settings-nav-account");
    cu_command(cu_click("link-phone-pair"),"{\"kind\":\"phone_pair\"}");
    cu_step("update",c_json("{\"phone_code\":\"12345 67890\",\"phone_address\":\"https://computer.test\",\"phone_until\":9000}"),c_json("{\"now_ms\":4000}"));
    h_assert(h_equal(uw_text("link-phone-code"),"12345 67890"),"Desktop pairing code hidden");
    cu_step("update",j_object(),c_json("{\"now_ms\":9001}"));
    h_assert(!uw_has("link-phone-code") && !h_len(cj_text(cu_state,"phone_code")),"Expired code retained");
    cu_command(cu_click("link-phone-revoke"),"{\"kind\":\"none\"}");
    cu_command(cu_click("link-phone-ok"),"{\"kind\":\"phone_revoke\"}");
    cud_data("{\"phone_code\":\"12345 67890\",\"phone_until\":99000}");
    cu_click("settings-back");h_assert(!h_len(cj_text(cu_state,"phone_code")),"Hidden code retained");
    cud_clear("{\"platform\":\"android\",\"authenticated\":false,\"phone_login\":false,\"desktop_link\":{},\"busy\":false,\"account_busy\":false,\"account_login\":{},\"accounts\":[],\"account\":{}}");
    cud_data("{\"draft\":\"Keep this draft\"}");cu_click("chat-menu");cu_click("menu-login-button");
    cu_command(cu_click("link-desktop-pair"),"{\"kind\":\"desktop_pair\"}");
    cud_data("{\"authenticated\":true,\"desktop_link\":{\"linked\":true,\"enabled\":true,\"state\":\"online\",\"provider\":\"opencode_go\",\"address\":\"https://computer.test\"}}");
    h_assert(h_has(uw_text("link-desktop-state"),"GLM-5.4") && !h_has(uw_text("settings-account-status"),"Connected"),"Incorrect linked account identity");
    cu_command(cu_click("link-check"),"{\"kind\":\"desktop_check\"}");
    cu_command(cu_click("link-local"),"{\"kind\":\"desktop_disable\"}");
    cu_click("accounts-back");cu_click("chat-menu");
    h_assert(h_has(uw_text("menu-login"),"Desktop") && !uw_has("menu-compact"),"Desktop Go mode lost");
    cu_click("menu-login-button");
    cud_data("{\"desktop_link\":{\"linked\":true,\"enabled\":false}}");
    cu_command(cu_click("link-enable"),"{\"kind\":\"desktop_enable\"}");
    cud_data("{\"phone_login\":true,\"desktop_link\":{\"linked\":true,\"enabled\":true,\"state\":\"offline\"}}");
    h_assert(h_has(uw_text("link-desktop-state"),"Using phone accounts"),"Offline route missing");
    cu_command(cu_click("link-forget"),"{\"kind\":\"desktop_forget\"}");
    cud_data("{\"desktop_link\":{\"linked\":true,\"enabled\":true,\"state\":\"revoked\"}}");
    cu_command(cu_click("link-again"),"{\"kind\":\"desktop_pair\"}");
    cud_data("{\"account_busy\":true}");
    h_assert(!cj_int(cj_get(uw_node("link-forget"),"props"),"enabled") && h_equal(cj_text(cu_state,"draft"),"Keep this draft"),"Active request or draft lost");
    // A linked desktop may be available even when the last phone turn
    // failed authentication. Linking must not authorize replaying that turn.
    cud_clear("{\"platform\":\"android\",\"authenticated\":true,\"phone_login\":true,\"account_busy\":false,\"opencode_active\":false,\"account\":{\"expires_at\":1,\"imported\":true},\"account_login\":{},\"desktop_link\":{}}");
    cud_data("{\"cards\":[{\"kind\":\"user\",\"text\":\"Old message\"},{\"kind\":\"error\",\"text\":\"Codex login rejected; update your account login\"}]}");
    cu_step("update",0,c_json("{\"now_ms\":2000000}"));
    h_assert(uw_has("card-1-login-signin"),"Phone-only recovery missing");
    cu_command(cud_data("{\"desktop_link\":{\"linked\":true,\"enabled\":true,\"state\":\"saved\"}}"),"{\"kind\":\"none\"}");
    h_assert(uw_has("card-1-interrupted") && !uw_has("card-1-login-signin") && !uw_has("card-1-retry"),"Reopened desktop link asks for phone sign-in or retry");
    cu_command(cud_data("{\"desktop_link\":{\"linked\":true,\"enabled\":true,\"state\":\"online\",\"provider\":\"codex\"}}"),"{\"kind\":\"none\"}");
    h_assert(uw_has("card-1-interrupted") && !uw_has("card-1-login-check") && !uw_has("card-1-retry"),"Desktop connection enabled a local login action or replay");
    cu_click("chat-menu");cu_click("menu-login-button");
    h_assert(h_has(uw_text("link-desktop-scope"),"renew or switch"),"Expired offline login presented as usable");
    cud_data("{\"desktop_link\":{\"linked\":true,\"enabled\":true,\"state\":\"offline\"}}");
    h_assert(h_has(uw_text("link-desktop-state"),"Sign in on this phone"),"Missing offline recovery status");
    cu_click("accounts-back");
    h_assert(uw_has("card-1-login-signin") && !uw_has("card-1-retry"),"Offline phone recovery not restored");
    cud_clear("{\"platform\":\"android\",\"desktop_link\":{},\"account_busy\":false,\"phone_login\":false,\"authenticated\":false}");
    cu_step("update",j_object(),c_json("{\"unsent\":\"Unsent message\",\"unsent_thread\":0}"));
    cu_step("update",j_object(),c_json("{\"unsent\":\"Older draft\",\"unsent_thread\":0}"));
    cu_step("update",j_object(),c_json("{\"unsent\":\"Unsent reply\",\"unsent_thread\":5}"));
    h_assert(h_equal(cj_text(cu_state,"draft"),"Unsent message") && h_equal(cj_text(cj_get(cu_state,"thread_drafts"),"5"),"Unsent reply"),"Offline preflight lost a draft or overwrote a newer one");
    cu_pass("Native account linking, expiry, revocation, provider status and offline selection");
}
fn cu_go_account_test(){
    cud_clear("{\"platform\":\"android\",\"authenticated\":false,\"account_busy\":false,\"busy\":false,\"account_login\":{},\"accounts\":[],\"account\":{}}");
    cud_data("{\"draft\":\"Keep my draft\"}");
    cu_click("chat-menu");cu_click("menu-login-button");
    h_assert(uw_has("settings-go-key") && !uw_has("settings-go-remove") && h_equal(uw_text("accounts-title"),"Accounts"),"Missing native Go key control");
    cu_command(cu_click("settings-go-key"),"{\"kind\":\"opencode_key\"}");
    cud_data("{\"opencode_enabled\":true,\"opencode_active\":true,\"authenticated\":true}");
    h_assert(h_has(uw_text("settings-go-status"),"GLM-5.4") && !uw_has("settings-account-status"),"Go-only account incorrectly reported a Codex login");
    cu_command(cu_click("settings-go-remove"),"{\"kind\":\"opencode_remove\"}");
    cud_data("{\"opencode_rejected\":true}");
    h_assert(h_has(uw_text("settings-go-status"),"rejected") && h_equal(uw_text("settings-go-key"),"Replace key"),"No key recovery action");
    cud_data("{\"opencode_rejected\":false,\"account_busy\":true}");
    h_assert(!cj_int(cj_get(uw_node("settings-go-key"),"props"),"enabled") && !cj_int(cj_get(uw_node("settings-go-remove"),"props"),"enabled"),"Editing Go key while a worker is running");
    cud_data("{\"account_busy\":false}");
    cu_click("accounts-back");cu_click("chat-menu");
    h_assert(h_has(uw_text("menu-login"),"GLM-5.4") && !uw_has("menu-compact"),"Go mode exposes Codex-only actions");
    cu_click("menu-connection");
    h_assert(h_has(uw_text("connection-provider"),"GLM-5.4") && h_has(uw_text("connection-context"),"Context"),"Missing active provider or context details");
    cu_click("connection-done");
    h_assert(h_equal(cj_text(cu_state,"draft"),"Keep my draft"),"Account changes lost the draft");
    cud_clear("{\"platform\":\"android\",\"opencode_enabled\":false,\"opencode_active\":false,\"authenticated\":false}");
    cu_pass("Android OpenCode Go setup, key replacement, removal, worker guard and active model badge");
}
fn cu_idle_summary_test(){
    cud_clear("{\"platform\":\"android\",\"authenticated\":true,\"account_login\":{},\"busy\":false,\"continuation\":false,\"idle_summary_disabled\":false}");
    cu_click("chat-menu");cu_click("menu-connection");
    h_assert(h_has(uw_text("idle-summary-toggle"),"On") && h_has(uw_text("idle-summary-detail"),"25 minutes"),"Missing phone summary policy");
    cu_command(cu_click("idle-summary-toggle"),"{\"kind\":\"idle_summary_setting\",\"disabled\":true}");
    cud_data("{\"idle_summary_disabled\":true}");
    h_assert(h_has(uw_text("idle-summary-toggle"),"Off"),"Phone summary control did not refresh");
    cu_click("connection-done");
    cud_clear("{\"platform\":\"linux\",\"viewport_width\":1250,\"viewport_height\":800,\"busy\":false,\"settings_section\":\"model\",\"idle_summary_disabled\":true}");
    cu_click("desktop-settings");cu_click("settings-nav-model");
    h_assert(h_has(uw_text("idle-summary-toggle"),"Off") && uw_has("settings-context-compact"),"Desktop lost summary controls");
    cu_command(cu_click("idle-summary-toggle"),"{\"kind\":\"idle_summary_setting\",\"disabled\":false}");
    cud_clear("{\"platform\":\"android\",\"idle_summary_disabled\":false}");
    cu_pass("Desktop and phone settings expose idle timing, opt-out and manual compaction independently");
}
fn cu_login_expiry(){
    cud_clear("{\"platform\":\"android\",\"authenticated\":true,\"account_login\":{},\"account_busy\":false,\"busy\":false,\"continuation\":false,\"attachments\":[],\"account\":{},\"accounts\":[]}");
    let data=c_json("{\"account\":{\"id\":\"legacy\",\"expires_at\":2000,\"imported\":true},\"accounts\":[{\"id\":\"legacy\",\"name\":\"Alex\",\"active\":true,\"available\":true,\"expires_at\":2000,\"imported\":true},{\"id\":\"other\",\"name\":\"Blair\",\"available\":true,\"expires_at\":1000,\"can_refresh\":true}],\"draft\":\"Keep my draft\"}");
    cu_step("update",data,c_json("{\"now_ms\":1998500}"));
    let tick=c_json("{\"action\":\"update\",\"now_ms\":1998500}");j_set(tick,"state",cu_state);
    h_assert(!uw_has("chat-login-title") && cj_int(cu_call(tick),"wake_ms")==1500,"Login expiry should schedule a single update at the deadline");
    cu_command(cu_step("update",0,c_json("{\"now_ms\":2000000}")),"{\"kind\":\"none\"}");
    h_assert(h_equal(uw_text("chat-login-title"),"Login expired") && h_has(uw_text("chat-login-detail"),"automatically") && uw_has("chat-login-device") && !uw_has("chat-login-check"),"Saved login did not warn before a failed message");
    cu_click("chat-menu");
    h_assert(h_has(uw_text("menu-login"),"Login expired"),"Menu still implies that an expired account is connected");
    cu_click("menu-login-button");
    h_assert(uw_has("settings-saved-legacy-selected") && h_equal(uw_text("settings-saved-legacy-expired"),"Login expired") && h_has(uw_text("settings-saved-legacy-reason"),"imported") && !uw_has("settings-saved-legacy-check"),"Selected imported account has no expiry explanation");
    h_assert(uw_has("settings-saved-other-renew") && !uw_has("settings-saved-other-expired") && uw_has("settings-account-use-other"),"Renewable account was incorrectly blocked");
    cu_command(cu_click("settings-saved-legacy-device"),"{\"kind\":\"start_account_login\",\"method\":\"device\"}");
    cud_data("{\"account_login\":{\"status\":\"error\",\"method\":\"device\",\"message\":\"Couldn’t reach OpenAI to finish signing in.\"}}");
    h_assert(h_has(uw_text("settings-account-login-result"),"reach OpenAI"),"Device-code error missing from accounts");
    cu_click("accounts-back");
    h_assert(h_equal(uw_text("chat-login-title"),"Sign-in failed") && h_has(uw_text("chat-login-detail"),"reach OpenAI"),"Imported expiry hid device login failure");
    cud_data("{\"account_login\":{\"status\":\"error\",\"method\":\"browser\",\"message\":\"OpenAI couldn’t complete sign-in (HTTP 400). Start a new sign-in.\"}}");
    h_assert(h_has(uw_text("chat-login-detail"),"HTTP 400") && uw_has("chat-login-device") && !uw_has("chat-login-check"),"Imported expiry hid browser failure or lost recovery controls");
    cud_data("{\"account_login\":{}}");
    cu_command(cud_data("{\"check_saved_login\":true,\"cards\":[{\"kind\":\"user\",\"text\":\"Question\"},{\"kind\":\"error\",\"text\":\"Codex login rejected; update your account login\"}]}"),"{\"kind\":\"none\"}");
    h_assert(uw_has("card-1-login-signin") && !uw_has("chat-login-title") && !uw_has("card-1-login-check"),"Expired credential was checked or duplicate recovery actions appeared");
    cu_field("login_restored_through",j_int(2));
    h_assert(!uw_has("card-1-retry") && uw_has("card-1-login-device"),"Expired account still offers Retry message");
    cu_command(cu_click("card-1-login-signin"),"{\"kind\":\"start_account_login\",\"method\":\"browser\"}");
    cud_data("{\"account\":{\"id\":\"other\",\"expires_at\":1000,\"can_refresh\":true},\"accounts\":[{\"id\":\"legacy\",\"name\":\"Alex\",\"available\":true,\"expires_at\":2000,\"imported\":true},{\"id\":\"other\",\"name\":\"Blair\",\"active\":true,\"available\":true,\"expires_at\":1000,\"can_refresh\":true}],\"account_login\":{\"status\":\"completed\"},\"login_updated\":true}");
    h_assert(uw_has("card-1-retry") && !uw_has("chat-login-title") && h_equal(cj_text(cu_state,"draft"),"Keep my draft"),"Switching to a renewable account did not clear the warning and preserve the draft");
    cu_click("chat-menu");cu_click("menu-login-button");
    h_assert(uw_has("settings-saved-legacy-signin") && !uw_has("settings-account-use-legacy") && !uw_has("settings-saved-other-expired"),"Inactive expired login should be repaired before selection");
    cu_click("accounts-back");
    cud_data("{\"account_login\":{\"status\":\"rejected\",\"method\":\"check\"}}");
    h_assert(uw_has("card-1-login-signin") && !uw_has("card-1-login-refresh") && !uw_has("card-1-retry"),"Failed automatic renewal did not require a new login");
    cud_data("{\"account_login\":{},\"cards\":[{\"kind\":\"user\",\"text\":\"Question\"}],\"account\":{\"expires_at\":1800,\"imported\":true}}");
    cu_click("card-0-thread");
    h_assert(uw_has("thread-login-signin") && !uw_has("chat-login-signin"),"Phone thread did not show a single login reminder");
    cu_click("thread-close");
    cud_data("{\"account_login\":{\"status\":\"verified\",\"message\":\"Account ready.\"},\"accounts\":[]}");
    cu_click("chat-menu");cu_click("menu-login-button");
    h_assert(!uw_has("settings-account-login-result") && h_equal(uw_text("settings-account-status"),"Login expired") && h_equal(uw_text("settings-account-login"),"Sign in again"),"Earlier verification hid an expired standalone account");
    cu_click("accounts-back");
    cud_data("{\"account\":{},\"accounts\":[],\"account_login\":{},\"login_updated\":false,\"cards\":[]}");
    h_assert(!uw_has("chat-login-title"),"Unknown expiry was treated as expired");
    cu_pass("Android flags expired logins before send, distinguishes refreshable accounts and avoids duplicate recovery actions");
}
fn cu_mobile_threads(){
    cu_step("clear",c_json("{\"platform\":\"android\",\"busy\":false,\"attachments\":[],\"continuation\":false}"),0);
    cu_update(c_json("{\"cards\":[{\"kind\":\"user\",\"text\":\"Question\"},{\"kind\":\"assistant\",\"text\":\"First answer\"}],\"draft\":\"Main draft\"}"));
    cu_click("card-1-thread");
    h_assert(uw_has("thread") && uw_has("thread-draft") && !uw_has("chat-scroll") && !uw_has("composer-draft"),"Phone thread must replace the main transcript");
    cu_change("thread-draft","What next?");
    cu_command(cu_click("thread-composer-send"),"{\"kind\":\"submit\",\"text\":\"What next?\",\"thread_id\":2}");
    cu_step("append",c_json("{\"busy\":true,\"stream\":\"Writing\"}"),c_json("{\"card\":{\"kind\":\"user\",\"thread_id\":2,\"text\":\"What next?\"}}"));
    h_assert(uw_has("thread-stream") && !uw_has("card-2-thread"),"Live reply leaked or became a nested thread");
    cu_step("back",0,0);
    h_assert(!uw_has("thread") && !uw_has("chat-stream") && h_equal(cj_text(cu_state,"draft"),"Main draft"),"Phone Back lost the main draft or exposed a thread stream");
    h_assert(uw_has("active-reply") && h_equal(uw_text("composer-send"),"↑"),"Background reply exposed a stop control in the wrong chat");
    cu_click("active-reply");
    h_assert(uw_has("thread-stream") && h_equal(uw_text("thread-composer-send"),"■"),"Could not return to a running thread");
    cu_step("back",0,0);
    cu_step("append",c_json("{\"busy\":false}"),c_json("{\"card\":{\"kind\":\"assistant\",\"thread_id\":2,\"text\":\"Next step\"}}"));
    h_assert(h_equal(uw_text("card-1-thread"),"2 replies") && !uw_has("card-3"),"Thread replies appeared in the main transcript");
    cu_click("chat-threads");h_assert(h_equal(uw_text("thread-count-2"),"2 replies"),"Thread list reply count differs");cu_click("thread-item-2");
    h_assert(uw_has("card-3") && uw_has("thread-quote"),"Thread list lost the parent or reply");
    cu_change("thread-draft","Unsent");cu_click("thread-close");cu_click("card-0-thread");
    h_assert(!h_len(cj_text(cu_state,"draft")) && !uw_has("card-3"),"Draft or reply leaked into another thread");
    cu_click("thread-close");cu_click("card-1-thread");
    h_assert(h_equal(cj_text(cu_state,"draft"),"Unsent"),"Reopened phone thread lost its draft");
    cu_click("thread-close");
    cu_update(c_json("{\"continuation\":true,\"reply_thread\":2}"));
    h_assert(uw_has("active-reply") && !uw_has("chat-continue"),"Saved thread program appeared in main chat");
    cu_click("active-reply");cu_command(cu_click("thread-continue"),"{\"kind\":\"resume_main\"}");
    cu_click("thread-close");cu_step("clear",c_json("{\"continuation\":false}"),0);
    cu_pass("phone threads isolate drafts, live replies and history and reopen from their parent or thread list");
    let cards=j_array();let i=0;
    while i<45{
        j_push(cards,c_json("{\"kind\":\"user\",\"text\":\"Main message\"}"));
        j_push(cards,c_json("{\"kind\":\"assistant\",\"thread_id\":1,\"text\":\"Thread reply\"}"));
        i=i+1;
    }
    cu_field("cards",cards);
    h_assert(uw_has("card-88-thread") && !uw_has("card-0") && !uw_has("card-89"),"Main page included a thread reply");
    cu_click("chat-threads");cu_click("thread-item-1");
    h_assert(uw_has("card-89") && !uw_has("card-88") && !uw_has("card-1"),"Thread page included a main message");
    cu_click("thread-older");h_assert(uw_has("card-1") && !uw_has("card-89"),"Missing older replies");
    cu_click("thread-close");cu_click("chat-older");
    h_assert(h_equal(uw_text("card-0-thread"),"45 replies"),"Paged reply count lost its parent");
    cu_click("card-0-thread");cu_click("thread-close");
    h_assert(uw_has("card-0") && uw_has("chat-newer"),"Opening a thread reset the main page");
    cu_step("clear",0,0);
    cu_pass("thread list and separate history pages find older parents and interleaved replies");
}
fn cu_new_chat_checks(){
    let expected="{\"kind\":\"new_session\",\"keyboard\":\"hide\"}";
    h_assert(!uw_has("chat-conversations") && uw_has("chat-new"),"Expected one new chat action in the header");
    cu_command(cu_click("chat-new"),expected);
    cu_click("chat-menu");cu_command(cu_click("menu-new"),expected);
    cu_click("chat-menu");cu_click("menu-conversations");cu_command(cu_click("conversations-new"),expected);
    let request=c_json("{\"action\":\"summary\",\"saved\":{\"messages\":[],\"navigation\":{\"draft\":\"private text\"}}}");
    let row=cu_call(request);
    h_assert(h_equal(cj_text(row,"title"),"Draft") && !h_has(j_dump(row),"private text"),"History exposed an unsent message");
    j_set(request,"saved",c_json("{\"messages\":[],\"has_draft\":true}"));
    h_assert(jc_equal(row,cu_call(request)),"Android and desktop draft labels differ");
    cu_pass("Header, menu and history start a new chat and unsent text stays private");
}
fn main(argc,argv){
    h_environment(argc,argv);h_timeout=30000;let compiler=0;let i=1;while i<argc{let key=load64(argv+i*8);i=i+1;h_assert(i<argc,"UI test option needs a path");let value=load64(argv+i*8);if h_equal(key,"--compiler"){compiler=h_real(value);}else if h_equal(key,"--out"){cu_out=h_real(value);}else{h_die(h_cat("Unknown Collie UI option: ",key));}i=i+1;}h_assert(compiler,"Provide --compiler");cu_qemu=h_executable("qemu-aarch64-static");if syscall(21,cu_qemu,1,0,0,0,0)!=0{cu_qemu=h_executable("qemu-aarch64");}if cu_out{h_assert(syscall(21,cu_qemu,1,0,0,0,0)==0,"ARM64 QEMU is required with --out");}cu_temp=h_temp();cu_binary=h_join(cu_temp,"ui");h_compile(compiler,"tests/ui.flex",cu_binary);cu_state=j_object();cu_packets=j_array();cu_checks=j_array();uw_init();let fixtures=c_json(h_read("tests/tooling/collie-ui-fixtures.json"));let source="fn main(){return 42;}";
    cu_step("update",c_json("{\"model\":\"gpt-6.1-sol\",\"authenticated\":false}"),c_json("{\"reset\":true}"));h_assert(h_equal(uw_text("welcome-title"),"What are we\nworking on?")&&uw_has("welcome-connect"),"Welcome screen differs");cu_click("suggest-plan");h_assert(h_starts(cj_text(cu_state,"draft"),"Help me"),"Suggestion did not populate draft");cu_change("composer-draft","  calculate 6 * 7  ");cu_command(cu_click("composer-send"),"{\"kind\":\"submit\",\"text\":\"calculate 6 * 7\"}");h_assert(h_equal(cj_text(cu_state,"draft"),""),"Submit retained draft");cu_update(c_json("{\"busy\":true}"));h_assert(h_equal(cj_text(cu_click("composer-send"),"kind"),"cancel"),"Busy submit did not cancel");cu_click("chat-menu");h_assert(h_equal(cj_text(cu_state,"page"),"notice"),"Busy navigation policy bypassed");cu_click("notice-close");cu_update(c_json("{\"busy\":false}"));cu_pass("chat welcome, suggestions, drafts, submit, cancellation and busy navigation policy live in Flexscript");
    let data=c_json("{\"authenticated\":true,\"continuation\":true,\"used\":2200,\"total\":10000}");j_set(data,"cards",cj_get(fixtures,"cards"));cu_update(data);h_assert(h_equal(uw_text("chat-context"),"Context 2.2k / 10k"),"Context counter mismatch");h_assert(uw_has("chat-continue")&&!uw_has("card-1-source-body")&&!uw_has("card-2-result-stdout")&&!uw_has("card-1-source-toggle")&&h_equal(uw_text("card-thinking-0-title"),"Activity"),"Tool groups did not start collapsed");cu_click("card-thinking-0-toggle");cu_click("card-1-source-toggle");h_assert(h_equal(uw_text("card-1-source-body"),source)&&h_equal(uw_text("card-1-source-numbers"),"1")&&h_equal(uw_text("card-1-source-lines"),"1 line")&&h_equal(uw_text("card-1-source-toggle"),"Hide program"),"Source formatting/folding differs");cu_command(cu_click("card-1-source-copy"),"{\"kind\":\"copy\",\"text\":\"fn main(){return 42;}\"}");cu_click("card-2-result-toggle");h_assert(h_equal(uw_text("card-2-result-stderr"),"real VM error")&&h_equal(uw_text("card-2-result-stdout"),"42"),"Real VM result was not displayed");let runs=c_json(cj_text(cj_get(uw_node("card-3-body"),"props"),"runs"));let bold=0;let link=0;i=0;while i<j_count(runs){let run=j_at(runs,i);if cj_int(run,"style")&1{bold=1;}if h_equal(cj_text(run,"href"),"https://example.com/"){link=1;}i=i+1;}h_assert(bold&&link,"Rich-text style/link information lost");cu_update(c_json("{\"stream\":\"Streaming **reply**\"}"));h_assert(h_equal(uw_text("chat-stream-body"),"Streaming **reply**")&&h_equal(cj_text(cu_click("chat-continue"),"kind"),"resume_main"),"Stream/resume state differs");cu_pass("shared message, stream, context, source/result folding, real error display, clipboard and rich text views");
    cu_new_chat_checks();
    cu_click("chat-menu");cu_command(cu_click("menu-admin"),"{\"kind\":\"desktop_approvals\"}");
    h_assert(h_equal(cj_text(cu_state,"page"),"chat"),"Desktop approval must leave the menu and open the private phone screen");
    cu_click("chat-menu");h_assert(uw_has("menu-scroll"),"Short phone screens need a scrollable menu");
    cu_command(cu_click("menu-share"),"{\"kind\":\"share_app\"}");
    h_assert(h_equal(cj_text(cu_state,"page"),"chat"),"App sharing must return to chat and open the private picker");
    cu_click("chat-menu");cu_command(cu_click("menu-share-device"),"{\"kind\":\"share_device\"}");
    h_assert(h_equal(cj_text(cu_state,"page"),"chat"),"Device sharing must open its own private confirmation");
    cu_click("chat-menu");cu_click("menu-permissions");h_assert(h_equal(cj_text(cu_state,"page"),"permissions")&&cj_int(uw_node("chat"),"hidden"),"Permissions did not hide chat");cu_command(cu_click("deny-internet"),"{\"kind\":\"permission\",\"key\":\"internet\",\"allowed\":false}");h_assert(!cj_int(cj_get(cu_state,"policy"),"internet")&&h_equal(uw_text("permissions-summary"),"0 allowed · 31 ask · 1 denied"),"Permission summary differs");let policy=c_json(j_dump(cj_get(cu_state,"policy")));j_set(policy,"internet",j_bool(1));cu_field("policy",policy);h_assert(h_equal(cj_text(cj_get(uw_node("allow-internet"),"props"),"background"),"#354b3a"),"Host permission acknowledgement not reconciled");cu_command(cu_click("ask-internet"),"{\"kind\":\"permission\",\"key\":\"internet\",\"allowed\":\"ask\"}");let keys=h_args("internet","files_read","files_write","db_read","db_write","history");h_add(keys,"workers");h_add(keys,"vpn");h_add(keys,"cellular");h_add(keys,"input");i=0;while i<h_count(keys){let key=h_at(keys,i);let choices=h_args("allow","deny","ask",0,0,0);let n=0;while n<3{let allowed=j_bool(n==0);if n==2{allowed=j_string("ask");}let expected=j_object();j_set(expected,"kind",j_string("permission"));j_set(expected,"key",j_string(key));j_set(expected,"allowed",allowed);h_assert(jc_equal(cu_click(h_cat3(h_at(choices,n),"-",key)),expected)&&h_equal(cj_text(cu_state,"page"),"permissions")&&jc_equal(cj_get(cj_get(cu_state,"policy"),key),allowed),"Permission choice was not saved to its own capability");n=n+1;}i=i+1;}cu_click("permissions-back");h_assert(h_equal(cj_text(cu_state,"page"),"chat"),"Permissions Back failed");
    data=c_json("{\"busy\":true}");j_set(data,"permission_request",cj_get(fixtures,"permission_request"));cu_update(data);h_assert(h_equal(uw_text("permission-request-title"),"Read workspace files")&&h_equal(cj_text(cu_click("composer-send"),"kind"),"none"),"Background control bypassed approval");cu_command(cu_click("permission-request-allow"),"{\"kind\":\"permission_decision\",\"request_id\":41,\"allowed\":true,\"stop\":false}");cu_command(cu_step("back",0,0),"{\"kind\":\"permission_decision\",\"request_id\":41,\"allowed\":false,\"stop\":false}");cu_command(cu_click("permission-request-stop"),"{\"kind\":\"permission_decision\",\"request_id\":41,\"allowed\":false,\"stop\":true}");let request=c_json("{\"action\":\"event\",\"event\":{\"key\":\"permission-request-allow\",\"action\":\"permission_decision\",\"action_id\":40,\"type\":\"click\"}}");j_set(request,"state",cu_state);h_assert(cj_get(cu_call(request),"error"),"Stale access request was accepted");request=c_json("{\"action\":\"clear\"}");j_set(request,"state",cu_state);h_assert(j_count(cj_get(cj_get(cu_call(request),"state"),"permission_request"))==0,"Clear retained approval");cu_update(c_json("{\"permission_request\":{},\"busy\":false}"));cu_pass("lazy access prompts expose allow, deny and stop; background controls and stale requests cannot grant access");
    cu_click("chat-menu");h_assert(!uw_has("menu-model") && h_equal(cj_text(cu_state,"model"),"gpt-6.3-astra"),"Old model choice was restored");cu_click("menu-connection");h_assert(!uw_has("model-input") && !uw_has("model-save"),"Model editor still present");cu_command(cu_click("model-network-wifi"),"{\"kind\":\"save_model_network\",\"network\":\"wifi\"}");h_assert(h_equal(cj_text(cu_state,"model_network"),"wifi"),"Model network did not persist");cu_click("connection-done");h_assert(h_equal(cj_text(cu_state,"page"),"chat"),"Network choice did not return to chat");cu_pass("permissions and chat connections persist independently of the fixed model");cu_click("chat-menu");cu_click("menu-conversations");h_assert(h_equal(cj_text(cu_state,"page"),"conversations"),"Conversation page not selected");let empty_nav=c_json("{\"sessions_loading\":false,\"draft\":\"Unsent\",\"sessions\":[{\"id\":\"main\",\"current\":true,\"empty\":true,\"title\":\"New conversation\"}]}");cu_update(empty_nav);h_assert(h_equal(uw_text("session-main-title"),"Main chat"),"Active chat looks like a new chat action");cu_command(cu_click("session-main"),"{\"kind\":\"hide_keyboard\"}");h_assert(h_equal(cj_text(cu_state,"draft"),"Unsent"),"Returning from history discarded the live draft");cu_click("chat-menu");cu_click("menu-conversations");let sessions=j_array();i=0;while i<61{let row=j_object();j_set(row,"id",j_string(h_cat("chat-",h_int(i))));j_set(row,"title",j_string(h_cat("Project ",h_int(i))));j_set(row,"preview",j_string("message"));j_set(row,"updated",j_int(123000+i));j_set(row,"current",j_bool(i==0));j_push(sessions,row);i=i+1;}data=c_json("{\"sessions_loading\":false}");j_set(data,"sessions",sessions);cu_update(data);h_assert(uw_has("session-chat-49")&&!uw_has("session-chat-50"),"Conversation page bound not applied");cu_click("conversations-next");h_assert(uw_has("session-chat-50")&&!uw_has("session-chat-0"),"Conversation paging did not move retained widgets");cu_change("conversations-query","PROJECT 17");h_assert(h_equal(uw_text("conversations-count"),"1 of 61 conversations"),"Case-insensitive conversation search differs");cu_command(cu_click("session-chat-17"),"{\"kind\":\"open_session\",\"id\":\"chat-17\",\"keyboard\":\"hide\"}");cu_pass("conversation list, search, empty/loading states, paging and open-session routing are shared UI code");
    let jobs=c_json("[[3,[\"Terra · This phone\",\"Read the clock\",\"done\",\"raw specialist JSON\",\"\",1,\"@delegate/one/1\",0]]]");
    cu_field("workers",jobs);cu_click("chat-menu");cu_click("menu-workers");
    h_assert(h_has(uw_text("worker-title-3"),"Terra · This phone") && h_has(uw_text("worker-preview-3"),"Read the clock") &&
        !h_has(uw_text("worker-preview-3"),"raw specialist JSON"),"Delegation preview should show its goal");
    cu_click("worker-3");h_assert(!uw_has("worker-resume") && !uw_has("worker-stop"),"Finished specialist can still be controlled");
    cu_click("workers-back");cu_click("workers-back");
    cu_pass("delegations show their goal and finished tasks cannot be resumed");
    cu_field("workers",cj_get(fixtures,"workers"));cu_click("chat-workers");h_assert(uw_has("worker-1")&&uw_has("worker-2"),"Worker list missing");cu_command(cu_click("worker-1"),"{\"kind\":\"load_worker\",\"id\":1}");data=c_json("{\"worker_owner\":1}");j_set(data,"worker_messages",cj_get(fixtures,"worker_messages"));cu_update(data);h_assert(!uw_has("worker-message-2-source-body"),"Worker source started expanded");cu_click("worker-1thinking-0-toggle");cu_update(c_json("{\"worker_streams\":{\"1\":{\"summaries\":[{\"text\":\"Worker checking the source.\"}],\"text\":\"Worker reply stream\"}}}"));h_assert(h_equal(uw_text("worker-1thinking-0-preview"),"Worker checking the source.")&&h_equal(uw_text("worker-stream-reply"),"Worker reply stream"),"Worker stream missing");cu_update(c_json("{\"worker_streams\":{\"2\":{\"summaries\":[{\"text\":\"Another worker summary.\"}]}}}"));h_assert(!uw_has("worker-stream-reply")&&!h_equal(uw_text("worker-1thinking-0-preview"),"Another worker summary."),"Another worker's stream leaked");cu_update(c_json("{\"worker_streams\":{}}"));cu_click("worker-message-2-source-toggle");h_assert(h_equal(uw_text("worker-message-2-source-body"),source),"Worker source changed");cu_command(cu_click("worker-stop"),"{\"kind\":\"worker_action\",\"action\":\"cancel\",\"id\":1}");cu_click("workers-back");cu_click("worker-2");cu_command(cu_click("worker-resume"),"{\"kind\":\"worker_action\",\"action\":\"resume\",\"id\":2}");data=c_json("{\"worker_owner\":1}");j_set(data,"worker_messages",cj_get(fixtures,"worker_messages"));cu_update(data);h_assert(j_count(cj_get(cu_state,"worker_messages"))==0,"Stale worker result accepted");request=c_json("{\"action\":\"navigation\"}");j_set(request,"state",cu_state);let nav=cu_call(request);h_assert(cj_int(nav,"worker")==2&&h_equal(cj_text(nav,"page"),"workers")&&!cj_get(nav,"cards")&&!cj_get(nav,"policy"),"Navigation snapshot contains model data or lost worker");request=c_json("{\"action\":\"restore\",\"reset\":true}");j_set(request,"data",nav);cu_command(cj_get(cu_call(request),"command"),"{\"kind\":\"load_worker\",\"id\":2}");let restored=cu_call(c_json("{\"action\":\"restore\",\"reset\":true,\"data\":{\"page\":\"conversations\",\"query\":\"project\"}}"));cu_command(cj_get(restored,"command"),"{\"kind\":\"load_sessions\"}");h_assert(cj_int(cj_get(restored,"state"),"sessions_loading")==1,"Restored sessions did not enter loading state");cu_click("workers-back");cu_click("workers-back");cu_pass("worker list/details, journal folding, resume/cancel effects, stale-result filtering and navigation snapshots");
    let attachments=j_array();j_push(attachments,cj_get(fixtures,"file"));cu_field("attachments",attachments);cu_click("attachment-0");h_assert(h_equal(cj_text(cu_state,"page"),"preview")&&h_equal(cj_text(cj_get(uw_node("preview-image"),"props"),"zoom"),"1"),"Attachment image preview lost zoom");cu_click("preview-close");cu_command(cu_click("attachment-0-remove"),"{\"kind\":\"remove_attachment\",\"index\":0}");cu_click("composer-attach");h_assert(h_equal(cj_text(cu_state,"page"),"attachments")&&h_equal(cj_text(cu_click("attachment-gallery"),"kind"),"gallery"),"Gallery routing failed");cu_click("composer-attach");h_assert(h_equal(cj_text(cu_click("attachment-camera"),"kind"),"camera"),"Camera routing failed");cu_click("composer-attach");h_assert(h_equal(cj_text(cu_click("attachment-files"),"kind"),"files"),"Files routing failed");cu_click("chat-menu");h_assert(h_equal(cj_text(cu_click("menu-login-button"),"kind"),"refresh_account") && h_equal(cj_text(cu_state,"page"),"accounts"),"Login routing failed");cu_click("accounts-back");cu_pass("attachment tiles, image viewer, gallery/camera/files menu and authentication routing are shared views");request=c_json("{\"action\":\"event\",\"event\":{\"key\":\"composer-send\",\"action\":\"permission\",\"action_id\":0,\"type\":\"click\"}}");j_set(request,"state",cu_state);h_assert(cj_get(cu_call(request),"error"),"Forged rendered event binding accepted");cu_pass("events must match actual rendered action/key bindings before any host effect is emitted");
    cu_step("clear",0,0);let thoughts=cj_get(fixtures,"thoughts");data=c_json("{\"busy\":true}");j_set(data,"cards",thoughts);cu_update(data);h_assert(h_equal(uw_text("card-thinking-0-title"),"Thinking"),"Live activity lost its progress label");h_assert(h_equal(uw_text("card-thinking-0-preview"),"Found the relevant preference.")&&!uw_has("card-3-source-toggle")&&h_equal(uw_text("card-2-body"),"I will check.")&&h_equal(uw_text("card-6-body"),"You mentioned Moonlander."),"Thinking grouping swallowed ordinary replies");cu_click("card-thinking-0-toggle");h_assert(h_equal(uw_text("card-1-body"),"**Searching earlier conversations**")&&uw_has("card-3-source-toggle"),"Saved thinking group did not expand");cu_update(c_json("{\"live\":{\"summaries\":[{\"text\":\"Checking the final details.\"}],\"source\":\"fn main(){return\",\"text\":\"An ordinary reply\"},\"stream\":\"An ordinary reply\"}"));h_assert(h_equal(uw_text("card-thinking-0-preview"),"Checking the final details.")&&h_equal(uw_text("card-thinking-0-live-summary-0"),"Checking the final details.")&&h_equal(uw_text("chat-stream-body"),"An ordinary reply"),"Live summary/reply channels were conflated");cu_click("card-thinking-0-toggle");h_assert(!uw_has("card-1-body")&&!uw_has("card-thinking-0-live-source-toggle"),"Collapsed group retained tool details");cu_update(c_json("{\"busy\":false}"));h_assert(!uw_has("chat-stream-body")&&h_equal(uw_text("card-thinking-0-preview"),"Found the relevant preference."),"Completed stream did not clear");let next=c_json(j_dump(thoughts));j_push(next,c_json("{\"kind\":\"user\",\"text\":\"Next question\"}"));let code=j_object();j_set(code,"kind",j_string("source"));j_set(code,"text",j_string(source));j_push(next,code);cu_field("cards",next);h_assert(uw_has("card-thinking-7-toggle")&&!uw_has("card-8-source-toggle"),"Next turn did not start collapsed");cu_click("card-thinking-7-toggle");h_assert(uw_has("card-8-source-toggle")&&!uw_has("card-1-body"),"Thinking expansion leaked across turns");cu_pass("thinking groups span tool cycles, stream the latest API summary, keep replies separate and start each turn collapsed");cu_desktop();cu_autoreview_ui();cu_workspace_ui();cu_android_parity();cu_relogin();cu_mobile_threads();cu_mini_test();cu_media_test();let history=j_array();i=0;while i<180{let item=j_object();j_set(item,"kind",j_string("assistant"));j_set(item,"text",j_string(h_cat("Historical message ",h_int(i))));j_push(history,item);i=i+1;}data=c_json("{\"attachments\":[],\"card_offset\":0}");j_set(data,"cards",history);cu_update(data);h_assert(uw_has("card-179")&&!uw_has("card-0"),"Initial history window not bounded");i=0;while i<4{cu_click("chat-older");i=i+1;}h_assert(uw_has("card-0")&&!uw_has("card-179"),"Oldest history unreachable");i=0;while i<4{cu_click("chat-newer");i=i+1;}h_assert(uw_has("card-179")&&j_count(uw_nodes)<600,"History paging exhausted widget bound");cu_pass("bounded shared history paging reaches every message without exhausting native widget limits");
    j_save("build/collie-ui-packets.json",cu_packets);let report=j_object();j_set(report,"checks",cu_checks);j_set(report,"count",j_int(j_count(cu_checks)));j_set(report,"android_parity",j_bool(cu_out!=0));j_save("build/collie-ui-report.json",report);h_remove(cu_temp);h_print(1,h_cat(h_int(j_count(cu_checks))," complete Collie UI groups passed\n"));return 0;
}
