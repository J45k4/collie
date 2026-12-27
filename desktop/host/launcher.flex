// The GUI acknowledges the exact request after mounting the panel. Nothing
// from a guest program is dispatched as a desktop service command.
import "linux-apps.flex";

fn sl_app_done(task,error){
    let event=j_object();sh_s(event,"error",error);return st_next(task,"app_result",event);
}
fn sl_app_active(task){
    if hub_shared && cj_int(task,"web"){
        return box_linux && task && sv_task(0)==task && !cj_int(task,"cancelled") && !sv_cancelled() &&
            (!scm_hub || h_equal(scm_active(),scm_id()));
    }
    if hub_shared && (!hub_ready(hub_desktop) || !j_count(sv_get("launch_apps"))){return 0;}
    return task && sv_task(0)==task && !cj_int(task,"cancelled") && !sv_cancelled() &&
        (!scm_hub || h_equal(scm_active(),scm_id())) && sv_get("launch_apps");
}
fn sl_app_start(task,signal){
    let id=cj_text(signal,"app_id");let linux=h_starts(id,"linux:");
    if hub_shared && cj_int(task,"web"){
        if !h_equal(id,"browser") || !sl_app_active(task) || !h_equal(cj_text(task,"turn"),cj_text(signal,"turn")){
            return sl_app_done(task,"This app is unavailable in the current chat.");
        }
        if !box_linux || (box_proc && (box_phone || box_profile || !box_live())){
            return sl_app_done(task,"A display is already in use or under manual control. Do not retry.");
        }
        if !box_proc && cj_int(task,"started_browser"){return sl_app_done(task,"The browser ended. Wait for a new request.");}
        if !box_proc{
            sh_b(task,"started_browser",1);sh_s(task,"opening_app","browser");sh_s(task,"stage","opening");
            box_start(0,0,0,1);
        }
        if box_phone || box_profile || !box_live(){return sl_app_done(task,"Firefox did not start or control was withdrawn.");}
        return sl_app_done(task,"");
    }
    if !sl_app_active(task) || !h_equal(cj_text(task,"turn"),cj_text(signal,"turn")) ||
        (linux && !sv_n("linux_apps")) || (!linux && !cj_get(sv_get("launch_apps"),id)){
        return sl_app_done(task,"This app is unavailable in the current chat.");
    }
    if h_equal(id,"browser"){
        if !box_linux || (box_proc && (box_phone || !box_live())){
            return sl_app_done(task,"A display is already in use or under manual control. Do not retry.");
        }
        if !box_proc && cj_int(task,"started_browser"){return sl_app_done(task,"The browser ended. Wait for a new request.");}
        sh_b(task,"reuse_browser",box_proc!=0);
    }
    let packet=sv_request("open_app");
    if h_equal(id,"notes") || h_equal(id,"tally"){
        let data=sv_mini_data(id);if !data{se=0;return sl_app_done(task,"Cannot load the saved app.");}
        j_set(packet,"mini_data",data);
    }
    let ticket=sh_id();sh_s(packet,"ticket",ticket);sh_s(packet,"app_id",id);
    sh_s(task,"app_ticket",ticket);sh_s(task,"opening_app",id);
    sh_n(task,"next_at",net_now()+8000);sh_s(task,"stage","opening");return sv_emit(packet);
}
fn sl_app_clear(task){
    if h_equal(cj_text(task,"opening_app"),"browser") && !box_proc{box_status(0,"");}
    return 0;
}
fn sl_app_wait(task){
    if !sl_app_active(task) || net_now()>=cj_int(task,"next_at"){
        sl_app_clear(task);return sl_app_done(task,"App launch expired or the active chat changed.");
    }
    return 0;
}
fn sl_app_ready(command){
    let task=sv_task(0);
    if !task || !h_equal(cj_text(task,"stage"),"opening") || !h_equal(cj_text(command,"chat_session"),scm_id()) ||
        !h_equal(cj_text(command,"ticket"),cj_text(task,"app_ticket")){return 0;}
    if !sl_app_active(task) || net_now()>=cj_int(task,"next_at"){return sl_app_wait(task);}
    if !cj_int(command,"ok"){return sl_app_done(task,"Cannot open that app here. Keep the main chat visible and finish any active share first.");}
    let id=cj_text(task,"opening_app");
    if h_equal(id,"browser"){
        if !box_proc{
            if cj_int(task,"reuse_browser"){sl_app_clear(task);return sl_app_done(task,"The shared desktop ended.");}
            sh_b(task,"started_browser",1);
            box_start(0,0,0,1);
        }
        if box_phone || !box_live(){return sl_app_done(task,"Firefox did not start or control was withdrawn. Check the desktop panel.");}
    }
    if h_starts(id,"linux:"){
        if !sv_n("linux_apps"){return sl_app_done(task,"Linux application launching is unavailable.");}
        let error=sl_linux_start(id+6);
        if error{return sl_app_done(task,error);}
    }
    return sl_app_done(task,"");
}
