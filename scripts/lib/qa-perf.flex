// Launch the real compiled Collie benchmark with pinned CPU affinity.
// Sample the host only before and after the child, never in the frame loop.
import "qa-benchmark.flex";
import "qa-statistics.flex";

global qm_meta=0;
global qm_rows=0;
global qm_cpu=0;
global qm_runs=0;
global qm_a=0;
global qm_b=0;
global qm_control=0;
global qm_versions=0;
global qm_reuse=0;
global qm_copy=0;
fn qm_exec(args){return h_trim(h_out(h_check(h_run(args),0,0)));}
fn qm_sha(file){
    let out=h_take(65);let mark=h_mark();h_copy(out,h_sha(file),65);h_reset(mark);return out;
}
fn qm_sources(){
    let files=h_run(qa_words("git ls-files --cached --others --exclude-standard -z"));h_check(files,0,0);
    let list=h_out(files);let n=h_size(load64(files+16));let i=0;let hashes=j_object();
    while i<n{
        let file=list+i;
        if (qa_suffix(file,".flex") || qa_suffix(file,".c") || qa_suffix(file,".h") || qa_suffix(file,".md")) && h_exists(file) && !h_isdir(file){
            qa_str(hashes,file,qm_sha(file));
        }i=i+h_len(file)+1;
    }
    return hashes;
}
fn qm_fonts(){
    let patterns=qa_words("sans-serif monospace sans-serif:charset=4e2d sans-serif:charset=1f44b");let i=0;let fonts=j_array();
    while i<h_count(patterns){
        let pattern=h_at(patterns,i);let file=qm_exec(h_args("fc-match","-f","%{file}",pattern,0,0));
        let row=qa_str(qa_str(j_object(),"pattern",pattern),"file",file);j_push(fonts,qa_str(row,"sha256",qm_sha(file)));i=i+1;
    }return fonts;
}
fn qm_cpu_select(preferred){
    let bits=h_zero(h_take(8192),8192);let n=syscall(204,0,8192,bits,0,0,0);h_assert(n>0,"CPU affinity unavailable");
    let i=0;let first=-1;
    while i<n*8{
        if load8(bits+i/8)&(1<<(i%8)){if preferred==i{return i;}if first<0{first=i;}}
        i=i+1;
    }
    h_assert(first>=0,"No available CPU");return first;
}
fn qm_usage(){
    let data=h_take(144);h_assert(!syscall(98,-1,data,0,0,0,0),"Cannot sample benchmark child resource use");return data;
}
fn qm_us(data,off){return load64(data+off)*1000000+load64(data+off+8);}
fn qm_usage_diff(before,after){
    let result=j_object();
    qr_set(result,"ru_utime",qr_ratio(qm_us(after,0)-qm_us(before,0),1000000));qr_set(result,"ru_stime",qr_ratio(qm_us(after,16)-qm_us(before,16),1000000));
    qa_num(result,"ru_minflt",load64(after+64)-load64(before+64));qa_num(result,"ru_majflt",load64(after+72)-load64(before+72));
    qa_num(result,"ru_nvcsw",load64(after+128)-load64(before+128));qa_num(result,"ru_nivcsw",load64(after+136)-load64(before+136));return result;
}
fn qm_unavailable(){return qa_str(j_object(),"unavailable","unreadable");}
fn qm_read(path){
    let value=h_trim(qy_read(path));if !h_len(value){if qm_control{return cj_null();}return qm_unavailable();}return j_string(value);
}
fn qm_stat(){
    let lines=qa_lines(qy_read("/proc/stat"));let prefix=h_cat3("cpu",h_int(qm_cpu)," ");let i=0;
    while i<h_count(lines){
        let line=h_at(lines,i);if h_starts(line,prefix){
            if qm_control{return j_string(line);}
            let v=qa_words(line);let result=j_array();let k=1;while k<h_count(v){j_push(result,j_int(h_number(h_at(v,k))));k=k+1;}
            return result;
        }i=i+1;
    }return qm_unavailable();
}
fn qm_column(line,column){
    let i=0;let count=0;
    while load8(line+i){
        while load8(line+i) && load8(line+i)<=32{i=i+1;}
        if !load8(line+i){return 0;}let start=i;
        while load8(line+i)>32{i=i+1;}
        if count==column{return h_slice(line+start,i-start);}count=count+1;
    }return 0;
}
fn qm_interrupts(file){
    let lines=qa_lines(qy_read(file));if h_count(lines)<2{return qm_unavailable();}
    let header=qa_words(h_at(lines,0));let cpu=h_cat("CPU",h_int(qm_cpu));let index=0;
    while index<h_count(header) && !h_equal(h_at(header,index),cpu){index=index+1;}
    if index==h_count(header){return qm_unavailable();}
    let rows=j_object();let i=1;
    while i<h_count(lines){
        let line=h_at(lines,i);let key=qm_column(line,0);let item=qm_column(line,index+1);
        if key && item && load8(item)>=48 && load8(item)<=57{
            if qa_suffix(key,":"){key=h_slice(key,h_len(key)-1);}
            qa_num(rows,key,qy_digit(item));
        }i=i+1;
    }return rows;
}
fn qm_snapshot(){
    let root=h_cat3("/sys/devices/system/cpu/cpu",h_int(qm_cpu),"/");let row=j_object();
    let freq="current_frequency_khz";let pressure="cpu_pressure";
    if qm_control{
        freq="frequency_khz";pressure="pressure";let usage=qm_usage();
        qr_set(row,"child_user_seconds",qr_ratio(qm_us(usage,0),1000000));qr_set(row,"child_system_seconds",qr_ratio(qm_us(usage,16),1000000));
        qa_num(row,"child_voluntary_context_switches",load64(usage+128));qa_num(row,"child_involuntary_context_switches",load64(usage+136));
        qa_str(row,"scope","Run boundaries only. Per-frame interruption and frequency causes are unknown.");
    }else{
        qa_num(row,"monotonic_ns",qr_ns());j_set(row,"interrupts",qm_interrupts("/proc/interrupts"));j_set(row,"softirqs",qm_interrupts("/proc/softirqs"));
        j_set(row,"thread_siblings",qm_read(h_join(root,"topology/thread_siblings_list")));
    }
    j_set(row,"cpu_stat",qm_stat());j_set(row,freq,qm_read(h_join(root,"cpufreq/scaling_cur_freq")));j_set(row,"governor",qm_read(h_join(root,"cpufreq/scaling_governor")));
    j_set(row,pressure,qm_read("/proc/pressure/cpu"));return row;
}
fn qm_deltas(out,before,after,name){
    let a=j_need(before,name);let b=j_need(after,name);if cj_get(a,"unavailable") || cj_get(b,"unavailable"){return 0;}
    let deltas=j_object();let i=0;while i<j_count(a){
        let key=load64(h_at(j_value(a),i));if j_get(b,key){qa_num(deltas,key,j_n(b,key)-j_n(a,key));}i=i+1;
    }
    j_set(out,name,deltas);
}
fn qm_context(before,after,old,new){
    let deltas=j_object();qm_deltas(deltas,before,after,"interrupts");qm_deltas(deltas,before,after,"softirqs");
    let a=j_need(before,"cpu_stat");let b=j_need(after,"cpu_stat");
    if j_kind(a)==3 && j_kind(b)==3{
        let list=j_array();let i=0;while i<j_count(a) && i<j_count(b){j_push(list,j_int(j_value(j_at(b,i))-j_value(j_at(a,i))));i=i+1;}j_set(deltas,"cpu_stat",list);
    }
    let item=j_set(j_set(j_object(),"before",before),"after",after);j_set(item,"deltas",deltas);j_set(item,"child_usage_delta",qm_usage_diff(old,new));
    return qa_str(item,"scope","Selected CPU and child process at run boundaries. Per-frame interruption and frequency causes are unknown.");
}
fn qm_file(file){return qa_str(qa_str(j_object(),"path",file),"sha256",qm_sha(file));}
fn qm_description(){
    let meta=j_object();let scenes=j_array();let i=0;
    while i<h_count(qb_scenes){j_push(scenes,j_string(h_at(qb_scenes,i)));i=i+1;}
    j_set(meta,"scenes",scenes);qa_num(meta,"cpu",qm_cpu);qa_num(meta,"runs",qm_runs);qa_num(meta,"samples_per_run",qb_samples);
    qa_num(meta,"replay_interval_ns",qb_interval);qa_flag(meta,"acceptance_complete",0);j_set(meta,"fonts",qm_fonts());
    if qm_control{
        let binaries=qa_str(qa_str(j_object(),"before",qm_sha(qm_a)),"after",qm_sha(qm_b));
        let sources=qa_str(j_object(),"before",qm_sha(h_join(h_dir(qm_a),"benchmark-generated.flex")));
        qa_str(sources,"after",qm_sha(h_join(h_dir(qm_b),"benchmark-generated.flex")));
        qa_flag(meta,"control_experiment",1);j_set(meta,"cpu_gate_pass",cj_null());
        qa_str(meta,"release_qualification_unavailable_reason","This control compares two native variants.");
        j_set(meta,"executable_sha256",binaries);j_set(meta,"flattened_source_sha256",sources);
        qa_str(meta,"harness_sha256",qm_sha("scripts/compare-native-submission.flex"));j_set(meta,"expected_context_versions",qm_versions);
        qa_flag(meta,"actual_hardware_scanout_verified",0);qa_flag(meta,"measure_reuse_control",qm_reuse);qa_flag(meta,"direct_copy_control",qm_copy);
    }else{
        let system=qm_exec(h_args("uname","-srm",0,0,0,0));qa_str(meta,"platform",system);
        let info=qa_lines(qy_read("/proc/cpuinfo"));i=0;let model="";
        while i<h_count(info) && !h_len(model){
            let line=h_at(info,i);if h_starts(line,"model name") && h_has(line,":"){model=h_trim(line+h_find(line,":")+1);}i=i+1;
        }
        qa_str(meta,"cpu_model",model);qa_str(meta,"revision",qm_exec(qa_words("git rev-parse HEAD")));
        let diff=h_check(h_run(qa_words("git diff --no-ext-diff")),0,0);qa_str(meta,"working_tree_sha256",h_sha_bytes(h_out(diff),h_size(load64(diff+16))));
        j_set(meta,"source_sha256",qm_sources());let executables=j_set(j_object(),"sdl",qm_file(qm_a));
        if qm_b{j_set(executables,"native",qm_file(qm_b));}j_set(meta,"executables",executables);qa_str(meta,"video_driver","wayland");
        qa_flag(meta,"gpu_timing_instrumented",qb_gpu);qa_flag(meta,"gpu_present_timing_instrumented",qb_present);qa_flag(meta,"software_allowed",qb_soft);
        qa_flag(meta,"presentation_feedback_requested",qb_feedback);qa_flag(meta,"presentation_hardware_verified",0);
        qa_str(meta,"timing_boundary","Thread CPU from dispatch through submission and arena cleanup. Blocked wall time is excluded. Draw, present, cleanup and swap wall time are recorded separately.");
        let keys=qa_words("SDL_VIDEO_WAYLAND_SCALE_TO_DISPLAY SDL_VIDEO_HIGHDPI_DISABLED SDL_RENDER_DRIVER SDL_VIDEO_DRIVER SDL_VIDEODRIVER LD_LIBRARY_PATH XDG_DATA_DIRS");
        let environment=j_object();i=0;
        while i<h_count(keys){
            let key=h_at(keys,i);let value=h_getenv(key);if value{qa_str(environment,key,value);}else{j_set(environment,key,cj_null());}i=i+1;
        }
        j_set(meta,"render_environment",environment);
    }
    qm_rows=j_array();qm_meta=j_set(meta,"rows",qm_rows);
}
fn qm_setup(control){
    qm_control=control;qm_runs=h_number(qa_opt("--runs","7"));qb_samples=h_number(qa_opt("--samples","160"));
    h_assert(qm_runs>=7 && qb_samples>=20 && qb_samples<=10000 && qm_runs*qb_samples>=1000,"Collect at least 7 runs, 1000 total frames and 20..10000 samples per run");
    qm_cpu=qm_cpu_select(h_number(qa_opt("--cpu","3")));h_timeout=120000;
    h_assert(h_getenv("WAYLAND_DISPLAY") && h_getenv("XDG_RUNTIME_DIR"),"Select a private Wayland compositor");
    h_setenv("DISPLAY",0);h_setenv("SDL_VIDEODRIVER","wayland");h_setenv("FLEX_GUI_BACKEND",0);
    if !h_getenv("SDL_VIDEO_WAYLAND_SCALE_TO_DISPLAY"){h_setenv("SDL_VIDEO_WAYLAND_SCALE_TO_DISPLAY","0");}
    if control{
        qb_options("scroll selection typing");qb_interval=23000000;qb_feedback=1;
        h_assert(!qb_gpu && qb_samples>=20 && qb_has(qb_scenes,"selection"),"Native controls require selection, at least 20 frames and no query instrumentation");
        qm_a=h_real(wl_required("--before"));qm_b=h_real(wl_required("--after"));qm_versions=cj_null();
        let k=qa_arg("--context-versions");if k{
            h_assert(k+2<qa_argc,"Expected two GL versions");qm_versions=qa_one(j_string(load64(qa_argv+k*8+8)));
            j_push(qm_versions,j_string(load64(qa_argv+k*8+16)));
        }
        qm_reuse=qa_arg("--measure-reuse-control")!=0;qm_copy=qa_arg("--direct-copy-control")!=0;
        h_assert(!qm_reuse || !qm_copy,"Select one implementation control at a time");
    }else{
        qb_options("scroll selection stream navigation");qb_feedback=qa_arg("--presentation-feedback")!=0;qb_soft=qa_arg("--allow-software")!=0;
        h_assert(!qb_interval || qb_feedback,"Scheduled arrivals require a presentation clock");
        qm_a=h_real(wl_required("--baseline"));if qa_arg("--candidate"){qm_b=h_real(wl_required("--candidate"));}
    }
    qm_description();
}
fn qm_name(after){
    if qm_control{if after{return "after";}return "before";}
    if after{return "native";}return "sdl";
}
fn qm_variant(row,after){
    h_assert(j_n(row,"presentation_clock_id")==1,"Expected the monotonic presentation clock");
    if qm_reuse{h_assert(j_n(row,"layout_measure_reuse")==after && wl_sample(row,"counters",15)>0,"Layout reuse mode or measurements missing");}
    if qm_copy{h_assert(j_n(row,"direct_model_copy")==after && j_n(row,"layout_measure_reuse"),"Incorrect model copy or layout mode");}
    if j_kind(qm_versions)==3{
        let config=j_need(row,"egl_config");let expected=j_value(j_at(qm_versions,after));let version=j_s(config,"gl_version");
        h_assert((h_starts(version,h_cat(expected," ")) || h_starts(version,h_cat(expected,".")) || h_equal(version,expected)) && j_n(config,"egl_error_after")==0x3000,"GL context differs from expected version");
    }
}
fn qm_compare(before,after){
    qb_pair(before,after);
    if qm_reuse{h_assert(wl_sample(after,"counters",15)<wl_sample(before,"counters",15),"Layout reuse did not reduce measurement calls");}
    if qm_copy{h_assert(wl_sample(after,"counters",15)==wl_sample(before,"counters",15),"Model copy changed layout workload");}
    if qm_control && j_kind(qm_versions)==3{
        qr_equal_fields(j_need(before,"egl_config"),j_need(after,"egl_config"),"red_bits green_bits blue_bits alpha_bits depth_bits stencil_bits buffer_bits sample_buffers samples surface_type renderable_type render_buffer swap_behavior minimum_swap_interval maximum_swap_interval client_api");
    }
}
fn qm_save(){let mark=h_mark();j_save(qa_bin("report.json"),qm_meta);h_reset(mark);}
fn qm_one(scene,run,after){
    let name=qm_name(after);let backend="sdl2";if qm_control || after{backend="wayland";}
    let binary=qm_a;if after{binary=qm_b;}
    let prefix=qa_bin(h_cat3(scene,"-",h_cat3(h_int(run),"-",name)));let req=qb_request(scene);let path=h_cat(prefix,".request.json");
    qa_str(req,"output",h_cat(prefix,".result.json"));if !run && (!qm_control || h_equal(scene,"selection")){qa_str(req,"capture",h_cat(prefix,".rgba"));}
    j_save(path,req);let args=h_args("taskset","-c",h_int(qm_cpu),binary,path,0);
    h_setenv("FLEX_GUI_BACKEND",backend);let before=qm_snapshot();let old=qm_usage();let start=qr_ns();
    let mark=h_mark();let child=h_run(args);wl_log(qy_base(prefix),child);h_check(child,0,0);h_reset(mark);
    let elapsed=qr_ns()-start;let next=qm_usage();let host=qm_snapshot();
    let row=qa_load(j_s(req,"output"));h_assert(qa_is(row,"scene",scene) && !cj_int(row,"trace_mode"),"Wrong workload or trace build");
    qb_verify(row,scene,backend);qa_num(row,"run",run);
    if qm_control{
        qm_variant(row,after);qa_str(row,"variant",name);j_set(row,"host_before",before);j_set(row,"host_after",host);
    }else{
        qa_str(row,"backend",name);qr_set(row,"elapsed_seconds",qr_ratio(elapsed,1000000000));j_set(row,"host_run_context",qm_context(before,host,old,next));
    }
    j_push(qm_rows,row);
    let cpu=qr_sort(qr_array(j_need(row,"cpu_work_ns")));let p95=f64_to_i64_nearest(qr_percent(cpu,950));
    qa_line(h_cat3(qy_base(prefix)," CPU p95 in ns ",h_int(p95)));return row;
}
fn qm_collect(){
    let i=0;while i<h_count(qb_scenes){
        let scene=h_at(qb_scenes,i);let r=0;
        while r<qm_runs{
            let reverse=qm_b && r%2;let first=qm_one(scene,r,reverse);
            if qm_b{
                let second=qm_one(scene,r,!reverse);
                if reverse{qm_compare(second,first);}else{qm_compare(first,second);}
            }
            if qm_control{qm_save();}r=r+1;
        }i=i+1;
    }
}
fn qm_row(index,run,side){
    let offset=index*qm_runs+run;if !qm_b{return j_at(qm_rows,offset);}
    return j_at(qm_rows,offset*2+((run+side)%2));
}
fn qm_values(index,side,key){
    let count=0;let run=0;
    while run<qm_runs{
        let value=j_need(qm_row(index,run,side),key);
        if j_kind(value)==3{count=count+j_count(value);}else{count=count+1;}run=run+1;
    }
    let list=h_vec_sized(count);run=0;
    while run<qm_runs{
        let value=j_need(qm_row(index,run,side),key);
        if j_kind(value)==3{
            let i=0;while i<j_count(value){h_add_sized(list,qr_i(j_value(j_at(value,i))));i=i+1;}
        }else if h_equal(key,"process_cpu_interval_ns"){h_add_sized(list,qr_ratio(j_value(value),qb_samples));}
        else{h_add_sized(list,qr_i(j_value(value)));}
        run=run+1;
    }
    return list;
}
fn qm_p95(row,key){return qr_percent(qr_sort(qr_array(j_need(row,key))),950);}
fn qm_latency(index){
    let values=h_vec_sized(qm_runs);let run=0;
    while run<qm_runs{
        let first=qm_p95(qm_row(index,run,0),"input_update_to_presentation_ns");
        let last=qm_p95(qm_row(index,run,1),"input_update_to_presentation_ns");h_add_sized(values,f64_sub(last,first));run=run+1;
    }
    return values;
}
fn qm_speed(index,q){
    let ratios=h_vec_sized(qm_runs);let run=0;
    while run<qm_runs{
        let x=qr_percent(qr_sort(qr_array(j_need(qm_row(index,run,0),"cpu_work_ns"))),q);
        let y=qr_percent(qr_sort(qr_array(j_need(qm_row(index,run,1),"cpu_work_ns"))),q);
        h_assert(f64_gt(y,0),"No CPU sample");h_add_sized(ratios,f64_div(x,y));run=run+1;
    }
    return ratios;
}
fn qm_logs(values){
    let logs=h_vec_sized(h_count(values));let i=0;
    while i<h_count(values){h_add_sized(logs,qr_log(h_at(values,i)));i=i+1;}return logs;
}
