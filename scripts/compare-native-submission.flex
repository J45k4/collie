// Compare frozen and candidate native binaries using identical arrivals.
// This control checks native variants only. It cannot qualify an SDL migration.
import "lib/qa-perf.flex";

fn nc_selection(){
    let index=0;while !h_equal(h_at(qb_scenes,index),"selection"){index=index+1;}
    let row=qm_row(index,0,0);let size=j_n(row,"pixel_width")*j_n(row,"pixel_height")*4;
    let a=qa_bin("selection-0-before.rgba");let b=qa_bin("selection-0-after.rgba");
    h_assert(size>0 && qa_size(a)==size && qa_size(b)==size,"Invalid selection capture dimensions");
    let left=h_sha(a);let right=h_sha(b);let eq=qa_num(j_object(),"bytes",size);
    qa_str(eq,"before_sha256",left);qa_str(eq,"after_sha256",right);qa_flag(eq,"byte_identical",h_equal(left,right));
    j_save(qa_bin("selection-equivalence.json"),eq);h_assert(h_equal(left,right),"Selection pixels changed");
    return eq;
}
fn nc_side(index,side){
    let latency=qr_sort(qm_values(index,side,"input_update_to_presentation_ns"));let cpu=qr_sort(qm_values(index,side,"cpu_work_ns"));
    let item=j_object();qr_set(item,"latency_median_ns",qr_percent(latency,500));qr_set(item,"latency_p95_ns",qr_percent(latency,950));
    qr_set(item,"cpu_median_ns",qr_percent(cpu,500));qr_set(item,"cpu_p95_ns",qr_percent(cpu,950));return item;
}
fn nc_ratios(index,q){
    let ratios=qm_speed(index,q);let out=j_set(j_object(),"per_run",qr_json(ratios));let logs=qm_logs(ratios);qr_seed(81731);
    let estimates=qr_bootstrap(h_args(logs,0,0,0,0,0),0);
    // Interpolate the exponentiated values, just like the sampled speedups.
    let i=0;while i<10000{store64(estimates+8+i*8,f64_exp(h_at(estimates,i)));i=i+1;}
    qr_set(out,"geomean",f64_exp(qr_mean(logs)));qr_bounds(out,estimates,0,0);return out;
}
fn nc_summary(index){
    let result=qa_str(j_object(),"scene",h_at(qb_scenes,index));let variants=j_object();
    j_set(variants,"before",nc_side(index,0));j_set(variants,"after",nc_side(index,1));j_set(result,"variants",variants);
    j_set(result,"paired_after_minus_before_p95_ns",qr_differences(qm_latency(index),81731,"per_run","mean",0));
    let speed=j_set(j_object(),"median",nc_ratios(index,500));j_set(speed,"p95",nc_ratios(index,950));
    return j_set(result,"paired_cpu_speedups",speed);
}
fn main(argc,argv){
    if argc==2 && h_equal(load64(argv+8),"--self-test"){qa_begin(argc,argv);return qr_self();}
    wl_start(argc,argv,0,1);qm_setup(1);qm_collect();j_set(qm_meta,"selection_equivalence",nc_selection());
    let summary=j_array();let i=0;
    while i<h_count(qb_scenes){j_push(summary,nc_summary(i));i=i+1;}
    j_set(qm_meta,"summary",summary);qa_flag(qm_meta,"experiment_complete",1);qm_save();
    return qa_pass("Native A/B run complete, including selection pixel equivalence");
}
