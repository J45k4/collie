// Explicit Settings consent, independent UI probe and real SDK widget control.
import "lib/android-delegation-test.flex";
fn ac_has_service(services,package){
    // Both the main and Preview apps have a CollieAccessibilityService.
    let list=h_cat3(":",h_trim(services),":");let prefix=h_cat3(":",package,"/");
    return h_has(list,h_cat(prefix,".CollieAccessibilityService:")) ||
           h_has(list,h_cat3(prefix,package,".CollieAccessibilityService:"));
}
fn ac_enabled(){
    return ac_has_service(h_out(ut_ok(ut_args("shell","settings","get","secure","enabled_accessibility_services",0),"")),"org.flexscript.collie");
}
fn ac_label(a,b){let end=net_now()+20000;while net_now()<end{let xml=at_xml();let node=at_node(xml,"text",a,0);if !node{node=at_node(xml,"content-desc",a,0);}if !node&&b{node=at_node(xml,"text",b,0);if !node{node=at_node(xml,"content-desc",b,0);}}if node{return ut_tap(node);}h_sleep(50);}h_die(h_cat("Missing owned accessibility action: ",a));return 0;}
fn ac_page(){
    // Settings can restore the service detail page directly. Its toolbar
    // title has the same text as the list item and no touchable width.
    let end=net_now()+20000;let opened=0;
    while net_now()<end{
        let xml=at_xml();
        if at_node(xml,"text","Use Collie — Phone control",0){return 0;}
        let item=at_node(xml,"text","Collie — Phone control",0);
        if item && h_equal(ut_attr(item,"package"),"com.android.settings"){
            if at_node(xml,"resource-id","android:id/switch_widget",0){return 0;}
            if h_equal(ut_attr(item,"resource-id"),"android:id/title"){ut_tap(item);return 0;}
        }
        if !opened && (at_node(xml,"text","Downloaded apps",0) || at_node(xml,"text","Installed apps",0)){
            ac_label("Downloaded apps","Installed apps");opened=1;
        }
        h_sleep(150);
    }
    h_die("Missing Collie — Phone control in Accessibility Settings.");return 0;
}
fn ac_toggle(){
    // The Settings page slides into view. During the animation the probe
    // can report a real switch with its center still outside the display.
    let end=net_now()+10000;let previous="";
    while net_now()<end{
        let xml=at_xml();let node=at_node(xml,"resource-id","android:id/switch_widget",0);
        if !node{node=at_node(xml,"text","Use Collie — Phone control",0);}
        if !node{node=at_node(xml,"text","Use service",0);}
        if node && h_has(xml,"Collie — Phone control") && h_equal(ut_attr(node,"package"),"com.android.settings"){
            let bounds=ut_attr(node,"bounds");
            if bounds && h_equal(previous,bounds){return ut_tap(node);}
            previous=bounds;
        }else{previous="";}
        h_sleep(150);
    }
    h_die("The Collie — Phone control switch did not settle.");return 0;
}
fn ac_wait(enabled){let end=net_now()+10000;while net_now()<end{if ac_enabled()==enabled{return 0;}h_sleep(50);}h_die("Actual accessibility service state transition deadline");return 0;}
fn ac_back(case_name){let i=0;while i<7{if case_name&&ut_read(h_cat3("files/test/",case_name,".result.json")){return 0;}if h_has(at_xml(),"package=\"org.flexscript.collie\""){return 0;}ut_ok(ut_args("shell","input","keyevent","4",0,0),"");h_sleep(200);i=i+1;}h_die("Could not return from owned accessibility Settings");return 0;}
fn ac_disable(){
    ut_ok(ut_args("shell","am","start","-a","android.settings.ACCESSIBILITY_SETTINGS",0),"");ac_page();ac_toggle();
    let end=net_now()+10000;
    while net_now()<end && ac_enabled(){
        let xml=at_xml();let node=at_node(xml,"text","Stop",0);
        if !node{node=at_node(xml,"text","Turn off",0);}
        if node && h_has(xml,"Collie — Phone control") && h_equal(ut_attr(node,"package"),"com.android.settings"){
            ut_tap(node);ac_wait(0);return ac_back(0);
        }
        h_sleep(100);
    }
    h_assert(!ac_enabled(),"Collie — Phone control was not disabled");return ac_back(0);
}
fn ac_probe(){return h_join(ut_out,"ui-probe/probe.apk");}
// Android writes an empty list after its last service is disabled,
// even when Settings initially returned null for the absent list.
fn ac_services(text){if h_equal(h_trim(text),"null"){return "";}return h_trim(text);}
fn ac_cleanup(){if ac_enabled(){ac_disable();}h_assert(!ac_enabled(),"Owned service was left enabled");let settings=h_out(ut_ok(ut_args("shell","settings","get","secure","enabled_accessibility_services",0),""));h_assert(h_equal(ac_services(settings),ac_services(cj_text(at_extra,"services"))),"Unrelated accessibility service settings changed");h_assert(h_equal(h_out(ut_ok(ut_args("shell","settings","get","secure","accessibility_enabled",0),"")),cj_text(at_extra,"enabled")),"Original accessibility enablement did not restore");at_verify_package(ac_probe(),"org.flexscript.collie.uiprobe");if !cj_int(at_extra,"probe_installed"){ut_ok(ut_args("uninstall","org.flexscript.collie.uiprobe",0,0,0,0),"");}return 0;}
fn main(argc,argv){
    at_probe_xml=1;at_cleanup_hook=1;if at_init(argc,argv,"accessibility",c_json("{\"delegation\":false,\"review-timeout\":false}"))<0{return at_self_test();}if at_cleanup{return ac_cleanup();}if !at_child{h_assert(h_exists(ac_probe()),"Build the separate native UI probe first");h_assert(!ac_enabled(),"Preserve existing Collie service enablement; no accessibility test submitted");at_extra=j_object();let installed=h_trim(h_out(ut_call(ut_args("shell","pm","path","org.flexscript.collie.uiprobe",0,0),"")));j_set(at_extra,"probe_installed",j_bool(h_len(installed)>0));if h_len(installed){at_verify_package(ac_probe(),"org.flexscript.collie.uiprobe");}j_set(at_extra,"services",j_string(h_out(ut_ok(ut_args("shell","settings","get","secure","enabled_accessibility_services",0),""))));j_set(at_extra,"enabled",j_string(h_out(ut_ok(ut_args("shell","settings","get","secure","accessibility_enabled",0),""))));ut_ok(ut_args("shell","am","start","-n","org.flexscript.collie/.MainActivity","--activity-clear-top"),"");return at_parent(argc,argv);}
    if !cj_int(at_extra,"probe_installed"){ut_ok(ut_args("install","-r",ac_probe(),0,0,0),"");}let probe_sha=at_verify_package(ac_probe(),"org.flexscript.collie.uiprobe");ut_ok(ut_args("shell","am","force-stop","org.flexscript.collie",0,0),"");ut_ok(ut_args("shell","am","start","-n","org.flexscript.collie/.MainActivity","--activity-clear-task"),"");
    if cj_int(at_options,"delegation"){
        at_preserve=0;
        if ac_has_service(cj_text(at_extra,"services"),"org.flexscript.collie.preview"){
            let wrong=da_start("preview",0);
            let hint=da_prompt("Open Accessibility");
            h_assert(h_has(hint,"Collie Preview is enabled") && !at_node(hint,"text","Start on Home",0),
                "The Preview service was not distinguished from the main app.");
            ut_tap(at_node(hint,"text","Cancel",0));let denied=da_denied(wrong);
            h_assert(h_has(cj_text(denied,"stdout"),"Collie — Phone control"),"Wrong-service result must name the correct switch");
            at_pass("The enabled Preview service is identified and cannot grant phone control to the main app");
        }
        let first=da_start("setup",0);
        let setup=da_prompt("Open Accessibility");
        h_assert(h_has(setup,"Collie — Phone control") && h_has(setup,"Start on Home") && !at_node(setup,"text","Start on Home",0),
            "Setup must explain the next step without offering control before service connection");
        ut_tap(at_node(setup,"text","Open Accessibility",0));
        ac_page();ac_toggle();h_sleep(300);at_click("text","Allow",0);ac_wait(1);ac_back(0);
        da_review(first,1);da_consent(0);da_denied(first);
        at_pass("Returning from Android Settings still requires Start on Home. Back and Review preserve the request.");
        da_checks();
        // The last test stopped from Home. Return to the test app so
        // backing out of Accessibility Settings has a known destination.
        ut_ok(ut_args("shell","am","start","-W","-n","org.flexscript.collie/.MainActivity"),"");
        ac_disable();
        let report=j_object();j_set(report,"ui_probe_sha256",j_string(probe_sha));return at_finish(report);
    }
    at_vm(h_cat(ut_prefix,"-deny"),"fn main(){if accessibility_info(){return 1;}if !worker_equal(db_word(db_at(device_error(),0)),\"permission_denied\"){return 2;}return 0;}",c_json("{\"accessibility\":false}"));at_pass("Collie Accessibility denial prevents SDK access without opening system settings");let sid=h_cat(ut_prefix,"-ask");let name=at_conversation(sid,"fn main(){let i=accessibility_info();if !i||db_word(device_field(i,\"enabled\")){return 1;}return 0;}",c_json("{\"accessibility\":\"ask\"}"));at_pending(sid,"accessibility","permission",name);at_click("text","Allow requested access",0);at_observation(at_result(name));at_pass("first-use Collie approval resumes actual disabled-service metadata without enabling Android access");
    let initial=c_json("{\"accessibility\":true,\"db_read\":true,\"db_write\":true}");sid=h_cat(ut_prefix,"-os-deny");name=at_conversation(sid,"fn main(){if accessibility_open(-1,db_list(),25){return 1;}if !worker_equal(db_word(db_at(device_error(),0)),\"permission_denied\"){return 2;}return 0;}",initial);at_pending(sid,"accessibility","platform_permission",name);ut_ok(ut_args("shell","input","keyevent","4",0,0),"");at_observation(at_result(name));h_assert(!at_bool(cj_get(cj_get(ut_read(h_cat3("files/workspaces/",sid,"/session.json")),"permissions"),"accessibility")),"Accessibility denial was not saved");at_pass("leaving real Android settings without enabling the service resumes the interrupted call as remembered denial");
    name=at_conversation(ut_prefix,"fn main(){let packages=db_list();db_add(packages,db_text(\"org.flexscript.collie\"));let s=accessibility_open(-1,packages,25);if !s{return 1;}state_set(\"accessibility\",s);return 0;}",initial);at_pending(ut_prefix,"accessibility","platform_permission",name);ac_page();ac_toggle();h_sleep(300);h_save(h_join(ut_out,"accessibility-consent.xml"),at_xml());at_click("text","Allow",0);ac_wait(1);ac_back(name);at_observation(at_result(name));at_pass("the actual Android service toggle and full-control confirmation enable access and resume the original VM call");let end=net_now()+10000;let connected=0;while net_now()<end&&!connected{let o=at_vm(ut_prefix,"fn main(){let i=device_info(db_word(state_get(\"accessibility\")));if !i{return 1;}if worker_equal(db_word(device_field(i,\"state\")),\"connected\"){db_io(0,1,\"ready\",5);}return 0;}",0);connected=h_equal(cj_text(o,"stdout"),"ready");if !connected{h_sleep(50);}}h_assert(connected,"Actual service onServiceConnected did not attach");at_pass("actual Android onServiceConnected attaches the VM session without synthetic service binding");at_sdk(ut_prefix,c_json("{\"hardware_accessibility_tests\":true}"));ac_disable();at_vm(ut_prefix,"fn main(){let i=accessibility_info();if db_word(device_field(i,\"enabled\"))||db_word(device_field(i,\"connected\")){return 1;}if device_info(db_word(state_get(\"accessibility\"))){return 2;}return 0;}",0);at_pass("actual Android service disable disconnects SDK sessions and invalidates owned VM handles");let report=j_object();j_set(report,"ui_probe_sha256",j_string(probe_sha));j_set(report,"physical_devices_verified",j_bool(0));return at_finish(report);
}
