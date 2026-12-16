// Compare end-to-end Collie workloads. GPU query runs are diagnostic. Only
// a full four-workload comparison can evaluate the provisional CPU gate.
import "lib/qa-perf.flex";

global bm_logs=0;
global bm_pooled=0;
global bm_low=0;
global bm_improved=0;
fn bm_unique(values){
    let output=j_array();let prev=-1;qr_sort(values);let i=0;
    while i<h_count(values){
        let n=f64_to_i64_trunc(h_at(values,i));if n!=prev{j_push(output,j_int(n));prev=n;}i=i+1;
    }return output;
}
fn bm_presentation(row,index,side){
    let intervals=h_vec_sized(qm_runs*(qb_samples-1));let flags=h_vec_sized(qm_runs*qb_samples);let refresh=h_vec_sized(qm_runs*qb_samples);
    let r=0;while r<qm_runs{
        let frames=j_need(qm_row(index,r,side),"presentation_records");let i=0;let previous=0;
        while i<j_count(frames){
            let frame=j_at(frames,i);let time=j_n(frame,"presented_ns");
            if i{h_add_sized(intervals,qr_i(time-previous));}previous=time;
            h_add_sized(flags,qr_i(j_n(frame,"flags")));h_add_sized(refresh,qr_i(j_n(frame,"refresh_ns")));i=i+1;
        }r=r+1;
    }
    j_set(row,"presentation_intervals_ns",qr_summary(intervals));j_set(row,"presentation_flags",bm_unique(flags));
    j_set(row,"refresh_predictions_ns",bm_unique(refresh));qa_str(row,"cadence_basis","Compositor timestamps. Zero refresh or sequence means the refresh cadence is unknown.");
}
fn bm_stats(index,side){
    let result=j_object();let keys=qa_words("cpu_work_ns cpu_before_present_ns cpu_present_ns cpu_cleanup_ns wall_work_ns present_return_ns first_frame_ns");
    if qb_gpu{
        h_add(keys,"gpu_timeline_elapsed_ns");h_add(keys,"frame_gate_wait_ns");
        if qb_present{qa_append(keys,qa_words("gpu_present_timeline_elapsed_ns gpu_client_timeline_elapsed_ns gpu_boundary_gap_ns"));}
        j_set(result,"gpu_timing_boundary",j_need(qm_row(index,0,side),"gpu_timing_boundary"));
    }
    if qb_feedback{
        h_add(keys,"input_update_to_presentation_ns");bm_presentation(result,index,side);
        if qb_interval{h_add(keys,"arrival_to_dispatch_ns");h_add(keys,"dispatch_to_presentation_ns");}
    }
    let i=0;while i<h_count(keys){
        let key=h_at(keys,i);j_set(result,key,qr_summary(qm_values(index,side,key)));i=i+1;
    }
    j_set(result,"process_cpu_per_update_ns",qr_summary(qm_values(index,side,"process_cpu_interval_ns")));return result;
}
fn bm_metric(which){if which{return "p95_ns";}return "median_ns";}
fn bm_quantile(which){if which{return 950;}return 500;}
fn bm_speeds(index,row){
    let scene=h_at(qb_scenes,index);let primary=qb_has(qb_primary,scene);let pooled=j_object();let paired=j_array();
    let left=qr_sort(qm_values(index,0,"cpu_work_ns"));let right=qr_sort(qm_values(index,1,"cpu_work_ns"));
    let improved=1;let i=0;
    while i<2{
        let key=bm_metric(i);let q=bm_quantile(i);let ratio=f64_div(qr_percent(left,q),qr_percent(right,q));
        qr_set(pooled,key,ratio);let ratios=qm_speed(index,q);
        let run=0;while run<qm_runs{
            if !i{j_push(paired,j_object());}qr_set(j_at(paired,run),key,h_at(ratios,run));run=run+1;
        }
        if primary{
            h_add(h_at(bm_logs,i),qm_logs(ratios));h_add(h_at(bm_pooled,i),qr_log(ratio));
            if f64_le(ratio,qr_i(1)){improved=0;}if f64_lt(ratio,qr_ratio(100,105)){bm_low=1;}
        }
        i=i+1;
    }
    if primary && improved{h_add(bm_improved,scene);}
    j_set(row,"cpu_speedup",pooled);j_set(row,"paired_cpu_speedups",paired);
    if qb_feedback{
        left=qr_sort(qm_values(index,0,"input_update_to_presentation_ns"));right=qr_sort(qm_values(index,1,"input_update_to_presentation_ns"));
        qr_set(row,"presentation_p95_speedup",f64_div(qr_percent(left,950),qr_percent(right,950)));
        let diffs=qr_differences(qm_latency(index),20261027,"native_minus_sdl_by_run","mean_ns",0);
        let boundary="Replay dispatch through compositor feedback. Physical input and scanout are unmeasured.";
        if qb_interval{boundary="Fixed scheduled replay arrival including dispatch waiting";}
        qa_str(diffs,"boundary",boundary);j_set(row,"paired_presentation_p95_difference_ns",diffs);
    }
}
fn bm_gate(){
    let improved=j_array();let i=0;while i<h_count(bm_improved){j_push(improved,j_string(h_at(bm_improved,i)));i=i+1;}
    j_set(qm_meta,"individually_improved_workloads",improved);let complete=h_count(h_at(bm_logs,0))==4;
    let point=complete && !bm_low && h_count(bm_improved)>=3 && qb_has(bm_improved,"scroll") && qb_has(bm_improved,"selection");
    let confident=1;let means=cj_null();let intervals=j_object();let threshold=qr_ratio(5,4);
    if complete{
        means=j_object();qr_seed(20261026);i=0;
        while i<2{
            let key=bm_metric(i);let pooled=h_at(bm_pooled,i);let ratio=f64_exp(qr_mean(pooled));
            qr_set(means,key,ratio);if f64_lt(ratio,threshold){point=0;}
            let groups=h_at(bm_logs,i);let by_scene=h_vec();let k=0;
            while k<h_count(groups){h_add(by_scene,qr_mean(h_at(groups,k)));k=k+1;}
            let info=qr_set(j_object(),"paired_geomean",f64_exp(qr_mean(by_scene)));let estimates=qr_bootstrap(groups,1);
            k=0;while k<10000{store64(estimates+8+k*8,f64_exp(h_at(estimates,k)));k=k+1;}
            let low=qr_bounds(info,estimates,0,0);if f64_lt(low,threshold){confident=0;}
            j_set(intervals,key,info);i=i+1;
        }
    }
    j_set(qm_meta,"cpu_speedup_geomean",means);qa_flag(qm_meta,"cpu_point_gate_pass",point);j_set(qm_meta,"paired_run_uncertainty",intervals);
    if complete && !qb_gpu{qa_flag(qm_meta,"cpu_gate_pass",point && confident);}
    else{
        let reason="The CPU aggregate requires all four primary workloads. Typing is a separate measurement.";
        if qb_gpu{reason="GPU queries drain deferred batches. CPU and latency results are diagnostic only.";}
        j_set(qm_meta,"cpu_gate_pass",cj_null());qa_str(qm_meta,"cpu_gate_unavailable_reason",reason);
    }
}
fn bm_summarize(){
    bm_logs=h_args(h_vec(),h_vec(),0,0,0,0);bm_pooled=h_args(h_vec(),h_vec(),0,0,0,0);bm_improved=h_vec();let summary=j_array();let i=0;
    while i<h_count(qb_scenes){
        let row=qa_str(j_object(),"scene",h_at(qb_scenes,i));let backends=j_set(j_object(),"sdl",bm_stats(i,0));
        if qm_b{j_set(backends,"native",bm_stats(i,1));bm_speeds(i,row);}
        j_set(row,"backends",backends);j_push(summary,row);i=i+1;
    }
    j_set(qm_meta,"summary",summary);if qm_b{bm_gate();}
}
fn main(argc,argv){
    qa_begin(argc,argv);if qa_arg("--self-test"){return qr_self();}
    qa_out=h_absolute(qa_opt("--out","build/migration/performance"));h_mkdir(qa_out);
    if qa_arg("--session"){qy_session(wl_required("--session"),1);}
    qm_setup(0);qm_collect();bm_summarize();qm_save();return qa_line(h_cat("Saved ",qa_bin("report.json")));
}
