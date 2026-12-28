import "host/system.flex";
import "../lib/updates.flex";
global dr_exe=0;global dr_native=0;
// Window-local authority. Only the small JSON status crosses a frame arena.
// The worker rechecks the exact version and digest that backed the button.
global dr_status=0;global dr_process=0;global dr_pos=0;global dr_next=0;
global dr_refresh=0;global dr_installing=0;
fn dr_store(status){
    let text=j_dump(status);if h_len(text)>2047{return 0;}
    h_copy(dr_status,text,h_len(text)+1);dr_refresh=1;return 1;
}
fn dr_init(here){
    dr_exe=h_join(here,"ui-host");dr_status=alloc(2048);
    dr_store(sh_b(ur_result("checking"),"enabled",1));dr_next=gui_ticks()+1200;return 0;
}
fn dr_begin(mode){
    let old=sj_parse(dr_status);let version=cj_text(old,"version");let digest=cj_text(old,"sha256");
    let args=h_args(dr_exe,"--release-worker",mode,version,digest,0);
    dr_next=0;dr_pos=0;dr_process=sh_process(args,"","/",-1,-1);
    dr_installing=h_equal(mode,"release_install");
    let phase="checking";if dr_installing{phase="installing";}
    dr_store(sh_b(ur_result(phase),"enabled",cj_int(old,"enabled")));return 0;
}
fn dr_event(request,command){
    if !dr_native || !dr_status || dr_process || !h_equal(cj_text(request,"action"),"event"){return 0;}
    let event=cj_get(request,"event");let mode=cj_text(command,"kind");
    if !h_equal(cj_text(event,"type"),"click") || !h_equal(cj_text(event,"action"),mode){return 0;}
    let status=sj_parse(dr_status);
    if h_equal(cj_text(status,"phase"),"installed") || h_equal(cj_text(status,"phase"),"unsupported"){return 0;}
    if h_equal(mode,"release_check") || h_equal(mode,"release_toggle"){return dr_begin(mode);}
    if (h_equal(mode,"release_install") || h_equal(mode,"release_later")) && h_equal(cj_text(status,"phase"),"ready") &&
        h_equal(cj_text(command,"version"),cj_text(status,"version")){return dr_begin(mode);}
    return 0;
}
fn dr_poll(){
    let done=sh_process_pump(dr_process);let proc=load64(dr_process);
    let expired=net_now()-load64(proc+80)>260000;
    // h_out on an empty buffer would allocate in this frame, then leave
    // the long-lived process pointing at freed memory on the next poll.
    let end=h_size(load64(proc+16));let input=0;if end{input=h_out(proc);}let last=0;
    let more=1;
    while more && dr_pos<end{
        let at=dr_pos;while at<end && load8(input+at)!=10{at=at+1;}
        if at>=end{more=0;}else{
            last=sj_parse(h_slice(input+dr_pos,at-dr_pos));
            if h_equal(cj_text(last,"phase"),"downloading"){
                sh_b(last,"enabled",cj_int(sj_parse(dr_status),"enabled"));dr_store(last);dr_pos=at+1;
            }else{
                // Read the final line only after waitpid confirms success.
                more=0;
            }
        }
    }
    if done || expired{
        if expired || h_status(proc) || !last || h_equal(cj_text(last,"phase"),"downloading"){
            last=sh_s(ur_result("error"),"detail","The update check stopped. Try again later.");
        }
        if h_equal(cj_text(last,"phase"),"error") && !cj_get(last,"enabled"){
            sh_b(last,"enabled",cj_int(sj_parse(dr_status),"enabled"));
        }
        dr_store(last);
        sh_process_close(dr_process);dr_process=0;
        let status=sj_parse(dr_status);
        if !h_equal(cj_text(status,"phase"),"installed") && cj_int(status,"enabled"){
            let ms=cj_int(status,"delay");if ms<1000 || ms>ur_day(){ms=3600000;}
            dr_next=gui_ticks()+ms;
        }
    }
    return 0;
}
fn dr_tick(){
    if !dr_status || !cd_ready{return 0;}
    if dr_process{dr_poll();}else if dr_next && gui_ticks()>=dr_next{dr_begin("auto");}
    if dr_refresh{
        dr_refresh=0;let status=sj_parse(dr_status);let data=j_object();let request=j_object();
        j_set(data,"app_update",sh_without(sh_without(status,"sha256"),"delay"));j_set(request,"data",data);
        sh_s(request,"action","update");
        if dr_installing && !dr_process{
            dr_installing=0;sh_s(request,"action","notice");let text=cj_text(status,"detail");
            if h_equal(cj_text(status,"phase"),"installed"){text="Update installed. Reopen Collie when convenient. If you use Collie Web, restart its service when idle.";}
            sh_s(request,"text",text);
        }
        cd_update(request);
    }
    return 0;
}
fn dr_wait(wait){
    let next=wait;
    if dr_process && next>150{next=150;}
    if dr_refresh && cd_ready{return 0;}
    if dr_next && cd_ready{let delta=dr_next-gui_ticks();if delta<=0{return 0;}if delta<next{next=delta;}}
    return next;
}
