// Opt in with the accessibility suite's --delegation option. Only the
// separate test probe reads the consent UI. The model replies are offline.
import "collie-android-test.flex";
import "../../flexscript/libs/image.flex";

fn da_reply(text,delay){
    let e=at_answer_event(text,delay);
    j_set(j_need(e,"response"),"model",j_string("gpt-6.1-terra"));return e;
}
fn da_start(suffix,delay){
    let session=h_cat3(ut_prefix,"-",suffix);
    let src="fn main(){if !delegate(\"visual\",\"this_phone\",\"Swipe up from Home to show the apps.\"){let e=db_error();db_io(0,1,e,db_len(e));return 1;}return 0;}";
    if h_equal(suffix,"direct"){
        src="fn main(){if phone_view(0) || phone_view(0){return 0;}let e=db_error();db_io(0,1,e,db_len(e));return 1;}";
    }
    if h_equal(suffix,"sequential"){
        src="fn main(){if !delegate(\"visual\",\"this_phone\",\"Swipe up from Home to show the apps.\"){return 1;}if phone_view(0) || !worker_equal(db_error(),\"Inspect the previous view before requesting a phone action in a new program.\"){return 2;}return !delegate(\"visual\",\"this_phone\",\"Inspect the app drawer.\");}";
    }
    let calls=j_array();j_push(calls,at_tool_event(src,"handoff",0));j_push(calls,at_answer_event("Test complete.",0));
    let decisions=j_array();j_push(decisions,da_reply("[\"swipe\",234,743,232,224,850]",delay));
    j_push(decisions,da_reply("[\"done\",\"Swipe completed.\"]",0));
    let workers=j_object();j_set(workers,"1",decisions);
    if h_equal(suffix,"sequential"){
        let next=j_array();j_push(next,da_reply("[\"done\",\"Second goal inspected.\"]",0));j_set(workers,"2",next);
    }
    let payload=c_json("{\"prompt\":\"Open the app drawer.\",\"initial_permissions\":{\"workers\":true,\"screen_capture\":true,\"accessibility\":true}}");
    j_set(payload,"responses",calls);j_set(payload,"worker_responses",workers);
    return at_start(session,payload);
}
fn da_prompt(label){
    // The test driver uses the native consent UI. The controller receives
    // no hierarchy, app name or test probe data.
    let until=net_now()+18000;
    while net_now()<until{
        let xml=at_xml();
        let button=at_node(xml,"text",label,0);
        if button && h_equal(ut_attr(button,"package"),"org.flexscript.collie"){return xml;}
    }
    h_die(h_cat("Missing Collie phone control prompt: ",label));return 0;
}
fn da_consent(approve){
    let xml=da_prompt("Start on Home");
    h_assert(h_has(xml,"Let Collie use this phone?") && !h_has(xml,"Back to Collie"),"Unclear phone approval");
    let label="Cancel";if approve{label="Start on Home";}
    let button=at_node(xml,"text",label,0);
    h_assert(button && h_equal(ut_attr(button,"package"),"org.flexscript.collie"),"Unknown phone control prompt");
    return ut_tap(button);
}
fn da_back(name){
    da_prompt("Start on Home");
    ut_ok(ut_args("shell","input","keyevent","4",0,0),"");
    let xml=da_prompt("Phone control needs approval");
    h_assert(!ut_read(h_cat3("files/test/",name,".result.json")) && !h_has(xml,"Start on Home"),
        "Back must leave the same request pending in chat without granting access");
    return xml;
}
fn da_review(name,open){
    let xml=da_back(name);
    let label="Cancel";if open{label="Review";}
    let button=at_node(xml,"text",label,0);
    h_assert(button && h_equal(ut_attr(button,"package"),"org.flexscript.collie"),"Missing phone request action");
    return ut_tap(button);
}
fn da_observation(result){
    let outputs=at_outputs(result);h_assert(j_count(outputs)==1,"Unexpected number of coordinator calls");return j_at(outputs,0);
}
fn da_stop(){
    // The overlay is not in the active app's view tree. Find the green
    // pill in the emulator screenshot and require its top-center position.
    let ctx=image_context();h_assert(ctx,"Missing test image codecs");
    let end=net_now()+7500;
    while net_now()<end{
        let p=ut_ok(ut_args("exec-out","screencap","-p",0,0,0),"");
        let image=image_decode(ctx,h_out(p),h_size(load64(p+16)));h_assert(image,"Missing emulator screen");
        let w=image_width(image);let h=image_height(image);let x=w/2;let first=0;let last=0;
        let y=0;while y<h/9{
            let col=x-w/14;let count=0;
            while col<x+w/14{
                let at=image_pixels(image)+4*(y*w+col);
                if load8(at)==199 && load8(at+1)==234 && load8(at+2)==171{count=count+1;}
                col=col+1;
            }
            if count>w/12{if !first{first=y;}last=y;}
            y=y+1;
        }
        image_free(image);
        if first && last-first>=h/35 && last-first<h/10{
            image_context_free(ctx);
            ut_ok(ut_args("shell","input","tap",h_int(x),h_int((first+last)/2),0),"");
            return 0;
        }
        h_sleep(200);
    }
    image_context_free(ctx);h_die("The floating Stop control was not visible.");
}
fn da_denied(name){
    let result=at_result(name);let output=da_observation(result);
    h_assert(cj_int(output,"exit_code") && !cj_get(output,"views") && !j_count(j_need(result,"workers")),"A declined job obtained screen access");
    h_assert(h_has(cj_text(output,"stdout"),"Start on Home") && !h_has(j_dump(output),"Phone control has ended"),
        h_cat("Missing guidance after unapproved request: ",j_dump(output)));
    return output;
}
fn da_checks(){
    let name=da_start("decline",0);da_consent(0);da_denied(name);
    at_pass("Cancel at the phone prompt creates no screen worker or saved image and explains how to retry");
    name=da_start("direct",0);da_consent(0);da_denied(name);
    at_pass("A direct phone view also explains missing approval and cannot ask again in this turn");
    name=da_start("back",0);da_review(name,0);da_denied(name);
    at_pass("Back followed by Cancel in chat never grants control");
    if cj_int(at_options,"review-timeout"){
        name=da_start("expire",0);da_back(name);
        let start=net_now();h_sleep(110000);
        h_assert(!ut_read(h_cat3("files/test/",name,".result.json")),"Review expired early");
        da_denied(name);
        h_assert(net_now()-start<135000 && !h_has(at_xml(),"Phone control needs approval"),"Expired request still visible");
        at_pass("An unanswered review expires after two minutes without granting control");
    }
    name=da_start("swipe",0);da_review(name,1);da_consent(1);let result=at_result(name);let output=da_observation(result);
    let report=c_json(cj_text(output,"stdout"));let views=j_need(output,"views");let image=j_at(views,0);
    h_assert(!cj_int(output,"exit_code") && h_equal(cj_text(report,"status"),"done") && cj_int(report,"decisions")==2 &&
        j_count(views)==1 && cj_int(image,"width")==540 && cj_int(image,"height")==960,"Missing final phone screenshot");
    at_pass("Real on-device swipe returns a single final screenshot to the waiting program");
    name=da_start("sequential",0);da_consent(1);result=at_result(name);output=da_observation(result);
    h_assert(!cj_int(output,"exit_code") && j_count(j_need(output,"views"))==2 &&
        h_has(cj_text(output,"stdout"),"Swipe completed.") && h_has(cj_text(output,"stdout"),"Second goal inspected."),
        h_cat("Sequential phone handoff failed: ",j_dump(output)));
    at_pass("Two sequential visual jobs return two views without authorizing direct input in between");
    name=da_start("stop",12000);da_consent(1);
    h_sleep(1700);da_stop();
    result=at_result(name);output=da_observation(result);let rows=j_need(result,"workers");
    h_assert(j_count(rows)==1 && h_equal(j_value(j_at(j_at(j_at(rows,0),1),2)),"cancelled") &&
        !cj_get(output,"views") && !h_has(j_dump(output),"Swipe completed."),"A late decision survived Stop");
    at_pass("Floating Stop revokes the worker while its first decision is pending");
    return 0;
}
