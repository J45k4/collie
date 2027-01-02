// Real VM checkpoints and conversation transitions, without a display or
// credentials. Both platform builds must agree on every authority check.
import "lib/collie-test.flex";

fn lt_observe(t){return ct_transition("observation",t,"observation",ct_observe(t));}
fn lt_script(id){
    return h_cat3("fn main(){db_io(0,1,\"once\",4);if !app_open(",h_replace(j_dump(j_string(id)),"\\u000a","\\n"),
        "){let e=db_error();db_io(0,1,e,db_len(e));return 0;}db_io(0,1,\"opened\",6);return 0;}");
}
fn lt_launch(id,key){
    let t=ct_command(lt_observe(ct_begin(lt_script(id),key)),"open_app");
    let signal=j_need(j_need(t,"command"),"signal");
    h_assert(h_equal(cj_text(signal,"app_id"),id) && h_equal(cj_text(signal,"turn"),"chat-turn"),"App identity changed");
    return t;
}
fn lt_result(t,error){
    let done=ct_command(ct_transition("app_result",t,"error",j_string(error)),"vm");
    let o=ct_continued(ct_observe(done));let expected="opened";if h_len(error){expected=error;}
    h_assert(h_equal(cj_text(o,"stdout"),expected),j_dump(o));
    let result=ct_transition("observation",done,"observation",o);
    let messages=j_need(j_need(result,"state"),"messages");let output=c_json(j_s(j_at(messages,j_count(messages)-1),"output"));
    h_assert(h_equal(cj_text(output,"stdout"),h_cat("once",expected)),j_dump(output));
}
fn lt_refuse(t,reason){
    let o=ct_continued(ct_observe(ct_command(t,"vm")));h_assert(h_has(cj_text(o,"stdout"),reason),j_dump(o));
}
fn lt_access(id,key,grant){
    let policy=j_need(ct_config,"permissions");j_set(policy,key,j_string("ask"));
    let t=ct_begin(lt_script(id),h_cat("ask-",key));
    let o=ct_observe(t);let signal=j_need(o,"signal");
    h_assert(h_equal(cj_text(o,"state"),"permission") && h_equal(cj_text(signal,"key"),key) &&
        h_has(cj_text(signal,"detail"),grant) && h_equal(cj_text(signal,"operation"),"agent_open_app"),j_dump(o));
    t=ct_command(ct_transition("observation",t,"observation",o),"permission");
    j_set(policy,key,j_bool(1));t=ct_command(ct_transition("next",t,0,0),"vm");
    o=ct_observe(t);h_assert(h_equal(cj_text(o,"state"),"open_app"),j_dump(o));
    j_set(policy,key,j_bool(0));lt_refuse(ct_transition("observation",t,"observation",o),"Permission denied");
    h_assert(h_has(ct_vm(lt_script(id)),"Permission denied"),"Denied app launched");
    j_set(policy,key,j_bool(1));lt_result(lt_launch(id,h_cat("allow-",key)),"");
}
fn lt_browsers(){
    let original=ct_config;ct_config=c_json(j_dump(original));j_set(ct_config,"permissions",ct_grants(j_bool(1)));
    let apps=j_need(ct_config,"launch_apps");
    j_set(apps,"browser:2",j_string("Collie Browser 2"));j_set(apps,"browser:3",j_string("Collie Browser 3"));
    j_set(ct_config,"parallel_browsers",j_bool(1));
    if ct_desktop{
        j_set(apps,"browser:2",j_string("Shared Work Firefox · Browser 2"));
        j_set(apps,"browser:3",j_string("New Firefox guest · Browser 3"));
        j_set(ct_config,"browser_sessions",c_json("{\"2\":{\"saved\":true,\"display\":\"work\",\"turn\":\"chat-turn\",\"owner\":0}}"));
    }
    let req=c_json("{\"messages\":[{\"role\":\"user\",\"content\":\"Use two browsers\"}]}");j_set(req,"config",ct_config);
    let prompt=cj_text(ct_call(1,req),"instructions");
    h_assert(h_has(prompt,"browser_start(1,") && h_has(prompt,"browser_start(2,") &&
        !h_has(prompt,"BROWSING FROM CHAT.") && !h_has(prompt,"BROWSING ON ANDROID:"),"Competing single and parallel browser instructions");
    j_set(apps,"browser:4",j_string("Invalid browser"));
    h_assert(h_has(ct_vm(lt_script("browser:4")),"available app"),"Unsupported browser slot launched");
    if ct_desktop{
        lt_access("browser:2","internet","Shared Work Firefox · Browser 2. Collie can see this window and use the saved logins you shared");
        lt_access("browser:3","internet","Guest Firefox · Browser 3");
    }else{
        lt_access("browser:2","internet","Collie Browser 2 on this phone");
        lt_access("browser:3","workers","Collie Browser 3");
        j_set(ct_config,"agent_id",j_int(2));j_set(ct_config,"voice_browser",j_int(3));
        prompt=cj_text(ct_call(1,req),"instructions");
        h_assert(h_has(prompt,"browser_open(3)") && !h_has(prompt,"browser_open(2)"),"Wrong voice worker assignment");
        h_assert(h_has(ct_vm(lt_script("browser:2")),"available app"),"Voice worker opened a sibling browser");
    }
    ct_config=original;ct_pass("Numbered browser prompts, profile identification and per-browser launch permissions");
}
fn lt_review(){
    let policy=j_need(ct_config,"permissions");let key="self_ui";let id="custom";
    if ct_desktop{key="desktop_apps";id="linux:Blender";}
    j_set(policy,"approval_reviewer",j_string("auto_review"));j_set(policy,key,j_string("ask"));
    let program=h_replace("fn main(){if !app_open(\"APP\"){return 1;}if app_open(\"APP\"){return 2;}let e=db_error();db_io(0,1,e,db_len(e));return 0;}","APP",id);
    let t=ct_begin(program,"one-at-a-time");let i=0;
    while i<2{
        t=ct_command(lt_observe(t),"autoreview");
        let c=j_need(t,"command");let r=ct_request("reviewed",j_need(t,"state"));
        let evidence=c_json(cj_text(j_at(j_need(j_need(c,"body"),"input"),0),"content"));
        h_assert(h_has(j_dump(j_need(evidence,"request")),id),"The exact app was missing from review");
        j_set(r,"request_id",j_need(c,"request_id"));j_set(r,"call_id",j_need(c,"call_id"));j_set(r,"attempt",j_need(c,"attempt"));
        let decision="{\"risk_level\":\"low\",\"user_authorization\":\"high\",\"outcome\":\"allow\",\"rationale\":\"One requested launch.\"}";
        if i{decision="{\"risk_level\":\"high\",\"user_authorization\":\"low\",\"outcome\":\"deny\",\"rationale\":\"No additional launch requested.\"}";}
        j_set(r,"reply",ct_reply(decision));t=ct_command(ct_step(r),"vm");
        if !i{
            t=ct_command(lt_observe(t),"open_app");
            h_assert(h_equal(cj_text(j_need(j_need(t,"command"),"signal"),"app_id"),id),"Review launched another app");
            t=ct_command(ct_transition("app_result",t,"error",j_string("")),"vm");
        }
        i=i+1;
    }
    let o=ct_continued(ct_observe(t));h_assert(h_has(cj_text(o,"stdout"),"Auto-review denied"),j_dump(o));
    ct_pass("Review names the app and each identical launch needs its own decision");
}
fn main(argc,argv){
    ct_init(argc,argv);let apps=c_json("{\"notes\":\"Quick Notes\",\"tally\":\"Tally Counters\",\"pomodoro\":\"Focus Timer\"}");
    j_set(ct_config,"launch_apps",apps);j_set(ct_config,"delegation_turn",j_string("chat-turn"));
    j_set(ct_config,"permissions",ct_grants(j_bool(0)));
    if ct_desktop{
        j_set(ct_config,"desktop",j_bool(1));j_set(ct_config,"box_available",j_bool(1));j_set(ct_config,"linux_apps",j_bool(1));
        j_set(apps,"browser",j_string("Firefox"));j_set(apps,"container",j_string("Container desktop"));
    }
    let req=c_json("{\"messages\":[{\"role\":\"user\",\"content\":\"Open Notes\"}]}");j_set(req,"config",ct_config);
    let prompt=cj_text(ct_call(1,req),"instructions");
    h_assert(h_has(prompt,"app_open(id)") && h_has(prompt,"Quick Notes") &&
        h_has(prompt,"linux:Blender")==ct_desktop && h_has(prompt,"app_open(\"browser\")")==ct_desktop,"Wrong launcher instructions");
    lt_result(lt_launch("notes","show"),"");lt_result(lt_launch("pomodoro","fail"),"App closed");
    ct_pass("Menu instructions, successful and failed launches resume without replay or data grants");
    let bad=h_args("not-installed","linux:/tmp/app.desktop","linux:","linux:bad\nname","linux:../thing","linux:bad\\path");
    let i=0;while i<h_count(bad){h_assert(h_has(ct_vm(lt_script(h_at(bad,i))),"available app"),"Bad app ID accepted");i=i+1;}
    j_set(ct_config,"agent_id",j_int(7));h_assert(h_has(ct_vm(lt_script("notes")),"available app"),"Worker opened a panel");
    j_set(ct_config,"agent_id",j_int(0));
    let pending=lt_launch("tally","interrupted");
    lt_refuse(ct_transition("resume",pending,0,0),"no longer active");
    let t=ct_begin(lt_script("notes"),"stale");let o=ct_observe(t);
    j_set(ct_config,"delegation_turn",j_string("later"));lt_refuse(ct_transition("observation",t,"observation",o),"no longer active");
    j_set(ct_config,"delegation_turn",j_string("chat-turn"));
    ct_pass("Unknown IDs, worker calls, restored effects and changed turns cannot launch apps");
    if ct_desktop{
        j_set(ct_config,"box_manual",j_bool(1));
        h_assert(h_has(ct_vm(lt_script("browser")),"available app"),"Chat launch bypassed manual control");
        j_set(ct_config,"box_manual",j_bool(0));j_set(ct_config,"phone_live",j_bool(1));
        h_assert(h_has(ct_vm(lt_script("browser")),"available app"),"Chat launch replaced an Android share");
        j_set(ct_config,"phone_live",j_bool(0));
        j_set(ct_config,"box_live",j_bool(1));
        t=ct_begin(lt_script("browser"),"reuse");o=ct_observe(t);j_set(ct_config,"box_live",j_bool(0));
        lt_refuse(ct_transition("observation",t,"observation",o),"Permission denied");
        lt_access("browser","internet","Firefox");
        lt_browsers();
        lt_access("linux:Blender","desktop_apps","Blender");
        ct_pass("Guest browser and Linux launches check their separate grants before and after the checkpoint");
    }else{
        j_set(apps,"browser",j_string("Collie Browser"));
        h_assert(h_has(ct_vm(lt_script("browser")),"available app"),"Menu data alone enabled browser access");
        j_set(ct_config,"local_browser",j_bool(1));
        prompt=cj_text(ct_call(1,req),"instructions");
        h_assert(h_has(prompt,"app_open(\"browser\")") && h_has(prompt,"delegate(\"visual\",\"browser\"") &&
            !h_has(prompt,"Firefox"),"Missing Android browser instructions");
        let access=j_need(ct_config,"permissions");
        j_set(access,"internet",j_bool(1));
        h_assert(h_has(ct_vm(lt_script("browser")),"denied: workers"),"Browser launched with workers disabled");
        j_set(access,"workers",j_bool(1));
        lt_access("browser","internet","Collie Browser");
        lt_access("browser","workers","Collie Browser");
        lt_browsers();
        j_set(ct_config,"local_browser",j_bool(0));
        ct_pass("Android Browser launches require availability and the Internet permission");
        j_set(apps,"custom",j_string("Custom PRIVATE_APP_LABEL"));j_set(ct_config,"launch_custom",c_json("{\"custom\":true}"));
        prompt=cj_text(ct_call(1,req),"instructions");
        h_assert(!h_has(prompt,"PRIVATE_APP_LABEL") && !h_has(prompt,"desktop_apps"),"Hidden Android labels or Linux grants were advertised");
        lt_access("custom","self_ui","Custom");
        h_assert(h_has(cj_text(ct_call(1,req),"instructions"),"PRIVATE_APP_LABEL"),"Allowed Android app missing from the prompt");
        t=ct_begin(lt_script("notes"),"replaced");o=ct_observe(t);
        j_set(j_need(ct_config,"launch_custom"),"notes",j_bool(1));lt_refuse(ct_transition("observation",t,"observation",o),"no longer active");
        ct_pass("Custom Android apps retain their own grant and cannot replace a pending built-in launch");
    }
    lt_review();return ct_done(j_object(),"launcher-report.json");
}
