// Launch with VM tool calls only. Do not visit the Apps gallery, send an
// alarm intent or connect to a real stream.
import "lib/android-ui-test.flex";

// Stock counters persist outside the test conversation. Keep the emulator's
// original bytes on-device and restore them even when a window check fails.
fn la_counter_fixture(){
    let path="files/apps/tally/state.json";
    let saved=h_cat3("files/test/",ut_prefix,"-tally.json");
    if at_cleanup{
        if cj_int(at_extra,"tally_saved"){ut_ok(ut_args("shell","run-as","org.flexscript.collie","mv",saved,path),"");}
        else if cj_int(at_extra,"tally_new"){ut_ok(ut_args("shell","run-as","org.flexscript.collie","rm","-f",path),"");}
        return 0;
    }
    let unused=ut_args("shell","run-as","org.flexscript.collie","test","!","-e");h_add(unused,saved);ut_ok(unused,"");
    if h_status(ut_call(ut_args("shell","run-as","org.flexscript.collie","test","-f",path),""))==0{
        ut_ok(ut_args("shell","run-as","org.flexscript.collie","cp",path,saved),"");
        j_set(at_extra,"tally_saved",j_bool(1));
    }else{
        let absent=ut_args("shell","run-as","org.flexscript.collie","test","!","-e");h_add(absent,path);ut_ok(absent,"");
        j_set(at_extra,"tally_new",j_bool(1));
    }
    at_checkpoint_extra();at_write(path,"{}");return 0;
}

fn la_visible(id,label){
    // Streams prefixes the pairing button with a plus on paired devices.
    if h_equal(id,"streams"){return au_contains("text",label);}
    return au_find(label);
}
fn la_window(id,label){
    let shots=h_join(ut_out,"chat-launches");
    au_find("Message Collie");au_find("Detach");
    if h_equal(id,"tally"){au_tap("Increase Water glasses");au_find("1");}
    au_tap("Detach");au_find("Resize window");au_find("Dock in chat");
    la_visible(id,label);au_shot(shots,h_cat(id,"-floating"));
    au_tap("Expand window");au_find("In chat");la_visible(id,label);
    au_tap("Dock in chat");au_find("Message Collie");au_find("Detach");la_visible(id,label);
    if h_equal(id,"tally"){au_find("1");}
    au_shot(shots,h_cat(id,"-returned"));
}

fn la_custom(){
    // The parent restores just this run's test app, including on failure.
    h_assert(h_len(ut_prefix)<=40,"Fixture ID exceeds the mini-app limit");
    let path=h_cat("files/apps/",ut_prefix);
    let check=ut_args("shell","run-as","org.flexscript.collie","test","!","-e");h_add(check,path);ut_ok(check,"");
    j_set(at_extra,"test_app",j_string(ut_prefix));at_checkpoint_extra();
    let policy=at_basic_grants();j_set(policy,"self_ui",j_bool(1));
    let view="view app_view(){column(\"root\"){text(\"label\",text:\"Custom launch succeeded\");}} fn app_event(action,key,type,value,id){return app_none();}";
    let create=h_cat3("fn main(){return 1-app_save(\"",ut_prefix,"\",\"Launcher test\",\"Fixture\",\"+\",\"#c5e3ae\",");
    let source=h_cat3(create,j_dump(j_string(view)),");}");
    at_observation(at_result(at_conversation(h_cat(ut_prefix,"-make"),source,policy)));
    source=h_cat3("fn main(){return 1-app_open(\"",ut_prefix,"\");}");
    let result=at_result(at_conversation(h_cat(ut_prefix,"-use"),source,policy));
    let signal=j_at(j_need(at_observation(result),"signals"),0);
    h_assert(cj_int(signal,"custom") && h_equal(cj_text(signal,"app_id"),ut_prefix),"The custom launch lost its app binding");
    au_find("Custom launch succeeded");au_shot(h_join(ut_out,"chat-launches"),"custom");
    la_window("custom","Custom launch succeeded");au_tap("Close mini-app");
    at_pass("Chat compiled and opened a newly installed custom Android mini-app under its own grant");
}
fn la_open(id,label){
    let source=h_cat3("fn main(){if !app_open(\"",id,"\"){let e=db_error();db_io(0,1,e,db_len(e));return 1;}return 0;}");
    let policy=at_basic_grants();j_set(policy,"self_ui",j_bool(0));
    let name=at_conversation(h_cat3(ut_prefix,"-",id),source,policy);
    let result=at_result(name);let observation=at_observation(result);
    let launch=j_at(j_need(observation,"signals"),0);
    h_assert(h_equal(cj_text(launch,"kind"),"open_app") && h_equal(cj_text(launch,"app_id"),id),"Unexpected app request");
    la_visible(id,label);au_shot(h_join(ut_out,"chat-launches"),id);
    if h_equal(id,"tally") || h_equal(id,"streams"){la_window(id,label);}
    if !h_equal(id,"clock"){au_tap("Back to chat");au_find("Message Collie");}
    at_pass(h_cat("Android launched from chat and rendered ",id));
}
fn main(argc,argv){
    at_preserve=0;at_cleanup_hook=1;
    if at_init(argc,argv,"launcher",j_object())<0{return at_self_test();}
    if at_cleanup{
        la_counter_fixture();
        if h_equal(cj_text(at_extra,"test_app"),ut_prefix){
            ut_ok(ut_args("shell","run-as","org.flexscript.collie","rm","-rf",h_cat("files/apps/",ut_prefix)),"");
        }
        return 0;
    }
    if !at_child{return at_parent(argc,argv);}
    la_open("notes","Write a quick note…");la_counter_fixture();la_open("tally","New counter name…");
    la_open("pomodoro","Focus Timer");la_open("streams","Pair device");la_custom();la_open("clock","Set alarm");
    return at_finish(j_object());
}
