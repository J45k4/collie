// Shared assertions for presentation smoke tests, paired performance runs,
// and before/after native controls. All timestamps stay in integer nanoseconds.
import "qa-wayland.flex";

global qb_gpu=0;
global qb_present=0;
global qb_interval=0;
global qb_scenes=0;
global qb_samples=24;
global qb_feedback=1;
global qb_soft=0;
global qb_primary=0;
fn qb_has(names,value){
    let i=0;while i<h_count(names){if h_equal(value,h_at(names,i)){return 1;}i=i+1;}return 0;
}
fn qb_options(defaults){
    qb_primary=qa_words("scroll selection stream navigation");qb_scenes=qa_words(defaults);let i=qa_arg("--scenes");
    if i{
        qb_scenes=h_vec();i=i+1;
        while i<qa_argc && !h_starts(load64(qa_argv+i*8),"--"){
            let scene=load64(qa_argv+i*8);
            h_assert((qb_has(qb_primary,scene) || h_equal(scene,"typing")) && !qb_has(qb_scenes,scene),"Unknown or duplicate scene");
            h_add(qb_scenes,scene);i=i+1;
        }
    }
    h_assert(h_count(qb_scenes),"Expected at least one scene");
    qb_present=qa_arg("--gpu-present-timing")!=0;qb_gpu=qb_present || qa_arg("--gpu-timing")!=0;
    let ms=h_number(qa_opt("--replay-interval-ms","0"));h_assert(ms<=1000,"Maximum arrival interval is 1000 ms");qb_interval=ms*1000000;
}
fn qb_request(scene){
    let request=qa_num(qa_str(j_object(),"scene",scene),"samples",qb_samples);
    qa_flag(request,"presentation_feedback",qb_feedback);qa_num(request,"replay_interval_ns",qb_interval);
    qa_flag(request,"gpu_timing",qb_gpu);qa_flag(request,"gpu_present_timing",qb_present);return request;
}
fn qb_lower(name){
    let s=h_slice(name,h_len(name));let i=0;
    while load8(s+i){let ch=load8(s+i);if ch>=65 && ch<=90{store8(s+i,ch+32);}i=i+1;}return s;
}
fn qb_gpu_check(row){
    let renderer=qb_lower(j_s(row,"gpu_renderer"));h_assert(h_len(renderer),"GPU renderer missing");
    if !qb_soft{h_assert(!h_has(renderer,"llvmpipe") && !h_has(renderer,"softpipe") && !h_has(renderer,"software"),"Hardware GPU required");}
    h_assert(cj_int(row,"gpu_timing_enabled")==qb_gpu && cj_int(row,"gpu_present_timing_enabled")==qb_present,"GPU instrumentation mode differs");
    if !qb_gpu{return 0;}
    let queries=2;if qb_present{queries=4;}
    h_assert(j_n(row,"gpu_timing_instrumented") && j_n(row,"gpu_timer_bits")==64 && j_n(row,"gpu_query_result_reads")==queries*qb_samples,"Missing GPU query timestamps");
    wl_lengths(row,"gpu_timestamps gpu_timeline_elapsed_ns frame_gate_wait_ns",qb_samples);
    if qb_present{
        h_assert(j_n(row,"gpu_present_final_flush"),"Missing GPU final flush");
        wl_lengths(row,"gpu_present_timestamps gpu_present_timeline_elapsed_ns gpu_client_timeline_elapsed_ns gpu_boundary_gap_ns",qb_samples);
    }
    let i=0;while i<qb_samples{
        let draw=j_at(j_need(row,"gpu_timestamps"),i);let start=j_n(draw,"start_ns");let end=j_n(draw,"end_ns");
        let before=wl_sample(row,"gpu_timeline_elapsed_ns",i);h_assert(start>=0 && end>=start && before==end-start,"Invalid GPU draw interval");
        if qb_present{
            let present=j_at(j_need(row,"gpu_present_timestamps"),i);let from=j_n(present,"start_ns");let until=j_n(present,"end_ns");
            let after=wl_sample(row,"gpu_present_timeline_elapsed_ns",i);let gap=wl_sample(row,"gpu_boundary_gap_ns",i);
            let total=wl_sample(row,"gpu_client_timeline_elapsed_ns",i);
            h_assert(end<=from && from<=until && after==until-from && gap==from-end && total==until-start && total==before+gap+after,"Inconsistent GPU draw and present intervals");
        }i=i+1;
    }
}
fn qb_presented(row){
    h_assert(j_n(row,"presentation_feedback") && j_n(row,"presented_updates")==qb_samples && !j_n(row,"discarded_updates"),"Missing or discarded compositor presentation");
    h_assert(cj_int(row,"replay_interval_ns")==qb_interval,"Replay schedule differs");
    wl_lengths(row,"presentation_records input_update_to_presentation_ns",qb_samples);
    if qb_interval{wl_lengths(row,"scheduled_arrival_ns arrival_to_dispatch_ns dispatch_to_presentation_ns",qb_samples);}
    let i=0;let previous=0;
    while i<qb_samples{
        let r=j_at(j_need(row,"presentation_records"),i);let time=j_n(r,"presented_ns");let origin=j_n(r,"origin_ns");let submit=j_n(r,"submit_ns");
        h_assert(j_n(r,"tag")==i+1 && j_n(r,"status")==1 && j_n(r,"received_ns")>=time && time>=submit && submit>=origin,"Presentation order or timestamp mismatch");
        if qb_interval{
            let scheduled=wl_sample(row,"scheduled_arrival_ns",i);let wait=wl_sample(row,"arrival_to_dispatch_ns",i);
            let after=wl_sample(row,"dispatch_to_presentation_ns",i);let latency=wl_sample(row,"input_update_to_presentation_ns",i);
            h_assert(!i || scheduled-previous==qb_interval,"Scheduled arrivals were retimed");previous=scheduled;
            h_assert(origin==scheduled && wait>=0 && after>=0 && latency==wait+after && latency==time-origin,"Latency excludes waiting or uses a different clock");
        }
        i=i+1;
    }
}
fn qb_verify(row,scene,backend){
    h_assert(qa_is(row,"backend",backend) && qa_is(row,"video_driver","wayland") && j_n(row,"inline_preview"),"Client, driver or inline preview mismatch");
    if h_equal(backend,"wayland"){wl_native(row);}
    if h_equal(backend,"sdl2") && !qb_soft{h_assert(j_n(row,"renderer_flags")&2,"SDL renderer is not accelerated");}
    h_assert(wl_sample(row,"counters",7)==qb_samples,"Wrong number of present calls");
    qb_gpu_check(row);if qb_feedback{qb_presented(row);}
    wl_lengths(row,"cpu_before_present_ns cpu_present_ns cpu_cleanup_ns cpu_work_ns",qb_samples);
    let i=0;while i<qb_samples{
        let total=wl_sample(row,"cpu_before_present_ns",i)+wl_sample(row,"cpu_present_ns",i)+wl_sample(row,"cpu_cleanup_ns",i);
        h_assert(total==wl_sample(row,"cpu_work_ns",i),"CPU interval omitted part of a frame");i=i+1;
    }
    if h_equal(scene,"typing"){
        h_assert(j_n(row,"typing_verified_updates")==qb_samples && qa_is(row,"typing_cycle","ä中👋 -> ä中 -> ä -> empty") && qa_is(row,"typing_final_draft","") && !j_n(row,"typing_caret"),"Unicode input cycle or echo failed");
    }
    if h_equal(scene,"selection"){
        h_assert(h_len(j_s(row,"selection_text")) && !qa_has(row,"selection_text","#") && j_n(row,"selection_caret")!=j_n(row,"selection_anchor"),"Invalid rendered text selection");
    }
}
fn qb_pair(left,right){
    let keys=qa_words("width height pixel_width pixel_height gpu_renderer");if qb_feedback{h_add(keys,"presentation_clock_id");}
    let i=0;while i<h_count(keys){
        let key=h_at(keys,i);h_assert(qa_same(j_need(left,key),j_need(right,key)),h_cat("Matched runs differ in ",key));i=i+1;
    }
}
