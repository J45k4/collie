// Linux effects for the trusted worker dispatcher. A frame belongs to one
// live job, survives service arena compaction, and is freed at job close.
import "controller.flex";

fn sd_release(task){
    let frame=cj_int(task,"delegate_frame");
    if frame{syscall(11,frame,2073600,0,0,0,0);sh_n(task,"delegate_frame",0);}
    return 0;
}
fn sd_owner(task,cmd){
    let parent=sv_task(0);let id=cj_int(task,"id");let turn=cj_text(cmd,"turn");
    if id<=0 || sv_task(id)!=task || !parent || sv_task_cancelled(id) || sv_task_cancelled(0) ||
        !h_len(turn) || !h_equal(cj_text(parent,"turn"),turn){return sh_fail("The delegation's original turn ended.");}
    let target=cj_text(cmd,"target");
    if h_equal(target,"text"){return 1;}
    if !box_live() || !h_equal(cj_text(sv_config(id),"delegation_target"),target){return sh_fail("The granted screen is no longer available.");}
    return 1;
}
fn sd_view(id,delay){
    let packet=sh_n(j_object(),"op",6);sh_n(packet,"a",delay);sh_n(packet,"b",box_phone);
    return box_exchange(sv_s("root"),packet,id);
}
fn sd_input(task,cmd){
    if !sd_owner(task,cmd) || h_equal(cj_text(cmd,"target"),"text"){return sh_fail("Screen delegation ended.");}
    let packet=j_need(cmd,"packet");let op=cj_int(packet,"op");let id=cj_int(task,"id");
    if box_phone!=cj_int(packet,"phone"){return sh_fail("Unexpected display type.");}
    let pixels=cj_int(task,"delegate_frame");let stale=0;
    if op!=6{
        if !pixels || !cj_int(task,"presented"){return sh_fail("Inspect a screenshot before input.");}
        sh_b(task,"presented",0);
        // The remote Android adapter performs its own final check against
        // the frame delivered by its most recent explicit view request.
        if !box_phone{
            if !sd_view(id,0){return 0;}
            let x=-1;let y=0;if op==1 || op==2{x=cj_int(packet,"a");y=cj_int(packet,"b");}
            stale=screen_stale(pixels,box_pixels(box_source,box_seen),960,540,x,y);
        }
        if !stale{
            if !sd_owner(task,cmd){return 0;}
            let result=box_exchange(sv_s("root"),packet,id);if !result{return 0;}
            stale=cj_int(result,"stale");
        }
    }
    let delay=cj_int(packet,"wait_ms");if stale{delay=0;}
    if !sd_view(id,delay) || !sd_owner(task,cmd){return 0;}
    if !pixels{
        pixels=alloc(2073600);if pixels<=0{return sh_fail("Cannot allocate the worker screenshot.");}
        sh_n(task,"delegate_frame",pixels);
    }
    ffi_call(box_copy,pixels,box_pixels(box_source,box_seen),2073600,0,0,0);
    sh_b(task,"presented",0);return sh_b(j_object(),"stale",stale);
}
fn sd_attach(task,cmd){
    if !sd_owner(task,cmd){return 0;}
    let n=cj_int(cmd,"decision")+1;
    let label="Terra · Analyzing text…";
    if !h_equal(cj_text(cmd,"target"),"text"){
        label=h_cat("Terra · Using container desktop · Step ",h_int(n));
        if box_phone{label=h_cat("Terra · Using Android · Step ",h_int(n));}
        let pixels=cj_int(task,"delegate_frame");if !pixels{return sh_fail("Missing worker screenshot.");}
        let jpeg=box_jpeg(pixels,box_phone);if !jpeg{return 0;}
        let data=sh_base64(image_blob_data(jpeg),image_blob_size(jpeg));image_blob_free(jpeg);
        let item=j_at(j_need(j_need(cmd,"body"),"input"),0);
        let part=j_at(j_need(item,"content"),1);
        sh_s(part,"image_url",h_cat("data:image/jpeg;base64,",data));sh_b(task,"presented",1);
    }
    sv_update(sh_s(j_object(),"status",label));return 1;
}
fn sd_save(task,cmd){
    if !sd_owner(task,cmd){return 0;}
    let pixels=cj_int(task,"delegate_frame");if !pixels{return sh_fail("No frame was captured.");}
    let jpeg=box_jpeg(pixels,box_phone);if !jpeg{return 0;}
    let frame=si_store(sv_s("root"),jpeg);if !frame{return 0;}
    let event=j_object();j_set(event,"frame",frame);return event;
}
