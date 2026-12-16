// Compare settled idle and blinking-caret behavior on the same compositor.
// The observer runs outside the client and samples the entire service tree.
import "lib/qa-statistics.flex";
import "lib/qa-sway.flex";
import "lib/qa-benchmark.flex";

global qi_seconds=0;
global qi_runs=0;
global qi_focus=0;
global qi_ticks=0;
global qi_fields=0;
global qi_status_buf=0;
global qi_rows=0;
global qi_meta=0;

fn qi_window(pid){
    let nodes=qs_tree();let win=qs_by_id(nodes,"pid",pid);if !win{return 0;}
    let id=0;let i=0;
    while i<j_count(nodes){
        let n=j_at(nodes,i);if qa_is(n,"type","workspace") && qs_by_id(qs_nodes(n,j_array()),"pid",pid){
            h_assert(!id,"Multiple workspaces own this window");id=j_n(n,"id");
        }i=i+1;
    }
    if !id{return 0;}let ws=qs_by_id(qs_ipc("-t","get_workspaces"),"id",id);let rect=j_need(win,"rect");
    if !ws || !j_n(ws,"visible") || j_n(rect,"width")<=0 || j_n(rect,"height")<=0{return 0;}
    let item=qa_str(j_object(),"workspace",j_s(ws,"name"));qa_flag(item,"workspace_visible",1);
    let keys=qa_words("id pid name focused rect type");i=0;
    while i<h_count(keys){let key=h_at(keys,i);j_set(item,key,j_need(win,key));i=i+1;}return item;
}
fn qi_status(item,path,memory){
    let fd=syscall(2,path,0x80000,0,0,0,0);h_assert(fd>=0,h_cat("Missing process status ",path));
    let n=syscall(0,fd,qi_status_buf,65536,0,0,0);h_close(fd);
    h_assert(n>0 && n<65536,"Short or oversized process status");store8(qi_status_buf+n,0);
    let i=4;let end=7;if memory{i=0;end=4;}
    while i<end{
        let key=h_at(qi_fields,i);let token=h_cat3("\n",key,":");let pos=h_find(qi_status_buf,token);
        if pos>=0{
            let value=qi_status_buf+pos+h_len(token);while load8(value)==9 || load8(value)==32{value=value+1;}
            qa_num(item,key,qy_digit(value));
        }i=i+1;
    }
    return item;
}
fn qi_process(pid){
    let fields=qa_words(qy_stat(pid));let row=qa_num(j_object(),"pid",pid);
    qa_num(row,"start_ticks",h_number(h_at(fields,19)));qa_num(row,"cpu_ticks",h_number(h_at(fields,11))+h_number(h_at(fields,12)));
    qi_status(row,qy_proc(pid,"smaps_rollup"),1);qi_status(row,qy_proc(pid,"status"),0);
    qa_str(row,"executable",h_real(qy_proc(pid,"exe")));let threads=j_object();
    let dir=qy_proc(pid,"task");let tasks=h_entries(dir);let i=0;
    while i<h_count(tasks){
        let id=h_at(tasks,i);let status=qi_status(j_object(),h_join(h_join(dir,id),"status"),0);
        j_set(threads,id,status);i=i+1;
    }return j_set(row,"threads",threads);
}
fn qi_snapshot(pid){
    let begin=qr_ns();let ids=h_args(pid,0,0,0,0,0);qy_children(pid,ids);
    let list=j_array();let rss=0;let pss=0;let i=0;
    while i<h_count(ids){
        let row=qi_process(h_at(ids,i));j_push(list,row);
        rss=rss+j_n(row,"Rss");pss=pss+j_n(row,"Pss");i=i+1;
    }
    let item=qa_num(qa_num(j_object(),"begin_ns",begin),"end_ns",qr_ns());j_set(item,"processes",list);
    qa_num(item,"rss_kib",rss);qa_num(item,"pss_kib",pss);return item;
}
fn qi_diff(a,b,key){return j_n(b,key)-j_n(a,key);}
fn qi_delta(row,first,last){
    let before=j_need(first,"processes");let after=j_need(last,"processes");
    h_assert(j_count(before)==j_count(after),"Process tree changed");let ticks=0;let v=0;let iv=0;let i=0;
    while i<j_count(after){
        let p=j_at(after,i);let old=qs_by_id(before,"pid",j_n(p,"pid"));
        h_assert(old && j_n(old,"start_ticks")==j_n(p,"start_ticks"),"Process exited or its PID was reused");
        ticks=ticks+qi_diff(old,p,"cpu_ticks");
        let a=j_need(old,"threads");let b=j_need(p,"threads");h_assert(j_count(a)==j_count(b),"Thread count changed");
        let j=0;while j<j_count(b){
            let pair=h_at(j_value(b),j);let tid=load64(pair);let x=j_need(a,tid);let y=load64(pair+8);
            v=v+qi_diff(x,y,"voluntary_ctxt_switches");iv=iv+qi_diff(x,y,"nonvoluntary_ctxt_switches");j=j+1;
        }i=i+1;
    }
    qa_num(row,"group_cpu_ns",ticks*1000000000/qi_ticks);qa_num(row,"group_voluntary_context_switches",v);qa_num(row,"group_involuntary_context_switches",iv);
    qa_num(row,"rss_delta_kib",qi_diff(first,last,"rss_kib"));qa_num(row,"pss_delta_kib",qi_diff(first,last,"pss_kib"));
}
fn qi_geometry(first,last){qr_equal_fields(first,last,"width height pixel_width pixel_height scale focus_key gpu_renderer");}
fn qi_counters(first,last,native,caret){
    let a=j_need(first,"metrics");let b=j_need(last,"metrics");let counters=j_array();let i=0;
    h_assert(j_count(a)==j_count(b) && j_count(a)>=8,"Measurement counters missing");
    while i<j_count(a){
        let delta=j_value(j_at(b,i))-j_value(j_at(a,i));j_push(counters,j_int(delta));
        if !caret && i<=7 && i!=5{h_assert(!delta,"Unfocused app submitted work");}i=i+1;
    }
    if !caret && native{h_assert(!qi_diff(first,last,"draw_batches"),"Unfocused app submitted draw batches");}
    if caret{
        let presents=j_value(j_at(counters,7));h_assert(presents>=1 && presents>=qi_seconds*2-3 && presents<=qi_seconds*2+3,"Caret missed blinks or redraws excessively");
    }
    if native{qr_equal_fields(first,last,"texture_count texture_storage_bytes atlas_pages atlas_storage_bytes shape_cache_bytes shape_transient_bytes");}
    return counters;
}
fn qi_probe(at,filename){
    let path=qa_bin(filename);if h_exists(path){h_assert(!syscall(87,path,0,0,0,0,0),"Cannot clear old probe");}
    qa_str(qa_input(at,"probe"),"path",path);return path;
}
fn qi_peak(samples,key){
    let peak=0;let i=0;while i<j_count(samples){let value=j_n(j_at(samples,i),key);if value>peak{peak=value;}i=i+1;}return peak;
}
fn qi_run(name,run,backend){
    let native=h_equal(backend,"wayland");let caret=h_equal(name,"caret");
    wl_fixture("Settled idle ä中👋","## Idle measurement\n\nKeep this **conversation** unchanged.\n\n| Case | Result |\n| --- | --- |\n| Unicode | ä中👋 |\n| Native | mapped |\n\n[Local link](idle.txt) and `code`.",0);
    let ready=qi_probe(1000,"mapped.json");let start=qi_probe(5000,"start.json");let finish=qi_probe(5000+qi_seconds*1000,"end.json");
    let keyboard=h_spawn(h_args("wtype","-s",h_int((qi_seconds+30)*1000),0,0,0),"",0);
    h_sleep(150);h_assert(!h_pump(keyboard,0),"Virtual keyboard did not start");
    let args=h_args(wl_collie,"--fixture",qa_fixture,"--data",qa_data,0);
    qa_pair(args,"--width","1280");qa_pair(args,"--height","800");qa_pair(args,"--run-ms",h_int((qi_seconds+9)*1000));
    wl_events(args,"events");qa_pair(args,"--dump-loop",qa_bin("loop.json"));qa_pair(args,"--dump-window",qa_bin("window.json"));qa_pair(args,"--dump-state",qa_bin("state.json"));
    if !run{qa_pair(args,"--capture",qa_bin("capture.rgba"));}
    let env=h_env;h_setenv("FLEX_GUI_BACKEND",backend);let app=h_spawn(args,"",0);h_env=env;let pid=load64(app);let until=net_now()+4000;
    let state=0;while !state && net_now()<until && !h_pump(app,20){state=qi_window(pid);}
    h_assert(state,"No mapped Collie window");let mapped=qs_ready(app,ready,-1,4000);
    h_assert(j_n(mapped,"focused") && j_n(mapped,"caret_animated"),"Initial keyboard focus missing");
    let gpu=qb_lower(j_s(mapped,"gpu_renderer"));
    h_assert(h_len(gpu) && !h_has(gpu,"llvmpipe") && !h_has(gpu,"softpipe") && !h_has(gpu,"software"),"Hardware GPU required");
    if !native{h_assert(qa_is(mapped,"renderer","opengl") && (j_n(mapped,"renderer_flags")&2),"Expected accelerated SDL OpenGL");}
    let sink=0;
    if caret{qs_ipc(h_cat3("[con_id=",h_int(j_n(state,"id")),"] focus"),0);}
    else{
        let path=qa_path("focus-ready.json");if h_exists(path){syscall(87,path,0,0,0,0,0);}
        sink=h_spawn(h_args(qi_focus,path,0,0,0,0),"",0);qs_ready(sink,path,-1,4000);
    }
    let first=qs_ready(app,start,-1,15000);let initial=qi_snapshot(pid);j_save(qa_bin("start-os.json"),initial);
    let maps=h_read(qy_proc(pid,"maps"));h_save(qa_bin("process-maps.txt"),maps);
    h_assert(h_has(maps,"libSDL2")==!native,"Unexpected SDL dependency");
    let tree=qi_window(pid);h_assert(tree && j_n(first,"focused")==caret && j_n(first,"caret_animated")==caret && j_n(tree,"focused")==caret,"Unexpected settled focus");
    let samples=qa_one(initial);until=net_now()+(qi_seconds+10)*1000;let next=net_now()+5000;let last=0;
    while net_now()<until && !last && !h_pump(app,20){
        last=qs_read(finish);if !last && net_now()>=next{j_push(samples,qi_snapshot(pid));next=next+5000;}
    }
    h_assert(last,"Missing idle endpoint");let final=qi_snapshot(pid);j_push(samples,final);
    j_save(qa_bin("end-os.json"),final);j_save(qa_bin("memory-samples.json"),samples);
    let end_tree=qi_window(pid);h_assert(end_tree && j_n(last,"focused")==caret && j_n(last,"caret_animated")==caret && j_n(end_tree,"focused")==caret,"Focus changed while idle");
    let elapsed=qi_diff(first,last,"monotonic_ns");let error=elapsed-qi_seconds*1000000000;
    h_assert(error>=-50000000 && error<=200000000,"Idle measurement duration differed");qi_geometry(first,last);
    let row=qa_str(qa_num(qa_str(j_object(),"case",name),"run",run),"backend",backend);
    qa_num(row,"elapsed_ns",elapsed);qa_num(row,"ui_process_cpu_ns",qi_diff(first,last,"process_cpu_ns"));qa_num(row,"ui_thread_cpu_ns",qi_diff(first,last,"thread_cpu_ns"));
    qa_num(row,"iterations",qi_diff(first,last,"iterations"));j_set(row,"counter_delta",qi_counters(first,last,native,caret));
    j_set(row,"first",first);j_set(row,"last",last);j_set(row,"first_os",initial);j_set(row,"last_os",final);j_set(row,"memory_samples",samples);
    qa_num(row,"observed_peak_rss_kib",qi_peak(samples,"rss_kib"));qa_num(row,"observed_peak_pss_kib",qi_peak(samples,"pss_kib"));
    j_set(row,"compositor_start",tree);j_set(row,"compositor_end",end_tree);qi_delta(row,initial,final);j_save(qa_bin("measurement.json"),row);
    qa_wait(app,12000);qy_log(app,qa_out);h_check(app,0,0);
    let window=qa_load(qa_bin("window.json"));state=qa_load(qa_bin("state.json"));
    h_assert(qa_is(window,"backend",backend) && j_n(window,"sdl_loaded")==!native,"Wrong idle backend");
    h_assert(qa_is(state,"page","chat") && qa_is(state,"draft",""),"Chat changed during idle");
    if !run{wl_capture(qa_bin("capture"),j_n(window,"pixel_width"),j_n(window,"pixel_height"));}
    if sink && !h_pump(sink,0){qs_ipc("[title=\"^Idle focus sink$\"] kill",0);qa_finish(sink);}
    qa_finish(keyboard);qa_pass(h_cat3("Settled idle ",name,h_cat(" ",backend)));
}
fn qi_metric(row,index){
    let elapsed=j_n(row,"elapsed_ns");let key="ui_process_cpu_ns";
    if index==1{key="group_cpu_ns";}if index==2{key="group_voluntary_context_switches";}
    if index==3{return qr_i(j_n(j_need(row,"first_os"),"pss_kib"));}
    if index==4{return qr_i(j_n(j_need(row,"first_os"),"rss_kib"));}
    return f64_mul(qr_ratio(j_n(row,key),elapsed),qr_i(1000000000));
}
fn qi_series(values){return qr_set(j_set(j_object(),"per_run",qr_json(values)),"median",qr_percent(qr_sort(qr_copy(values)),500));}
fn qi_summary(name){
    let sdl=j_object();let native=j_object();let diffs=j_object();
    let keys=qa_words("ui_cpu_ns_per_second group_cpu_ns_per_second group_voluntary_context_switches_per_second warm_pss_kib warm_rss_kib");
    let offset=0;if h_equal(name,"caret"){offset=2*qi_runs;}
    let i=0;while i<h_count(keys){
        let key=h_at(keys,i);let baseline=h_vec();let candidate=h_vec();let delta=h_vec();let k=0;
        while k<qi_runs{
            let a=j_at(qi_rows,offset+2*k+(k%2));let b=j_at(qi_rows,offset+2*k+1-(k%2));
            let x=qi_metric(a,i);let y=qi_metric(b,i);h_add(baseline,x);h_add(candidate,y);h_add(delta,f64_sub(y,x));k=k+1;
        }
        j_set(sdl,key,qi_series(baseline));j_set(native,key,qi_series(candidate));
        let item=qr_differences(delta,81729,"native_minus_sdl","mean",1);qa_flag(item,"uncertainty_qualified",qi_runs>=7);j_set(diffs,key,item);
        i=i+1;
    }
    let backends=j_set(j_set(j_object(),"sdl2",sdl),"wayland",native);
    return j_set(j_set(qa_str(j_object(),"case",name),"backends",backends),"paired_differences",diffs);
}
fn qi_metadata(){
    let meta=qa_num(qa_num(j_object(),"seconds",qi_seconds),"runs",qi_runs);
    qa_flag(meta,"full_idle_acceptance",0);qa_flag(meta,"physical_desktop",0);qa_flag(meta,"kernel_wakeups_measured",0);qa_flag(meta,"memory_lifetime_acceptance",0);
    qa_str(meta,"collie_sha256",h_sha(wl_collie));qa_str(meta,"focus_sha256",h_sha(qi_focus));
    let sources=qa_words("desktop/probe.flex desktop/main.flex flexscript/libs/gui/draw.flex flexscript/libs/gui/text/bitmap-size.flex flexscript/tests/ui/idle-focus.flex scripts/test-collie-idle.flex scripts/test-wayland-ime-session.flex scripts/lib/qa-statistics.flex");
    let hashes=j_object();let i=0;while i<h_count(sources){let file=h_at(sources,i);qa_str(hashes,file,h_sha(file));i=i+1;}
    j_set(meta,"source_sha256",hashes);qa_str(meta,"boundary","Settled snapshots cover process CPU, PSS, RSS and context switches across app and service threads. GPU residency is unmeasured.");
    qi_rows=j_array();qi_meta=j_set(meta,"rows",qi_rows);
}
fn qi_case(name){
    let run=0;while run<qi_runs{
        let side=0;let previous=0;
        while side<2{
            let backend="sdl2";if (side+run)%2{backend="wayland";}
            let dir=qa_bin(h_cat3(name,"-",h_cat3(h_int(run),"-",backend)));h_mkdir(dir);
            let worker=syscall(57,0,0,0,0,0,0);h_assert(worker>=0,"Cannot isolate idle sample");
            if !worker{
                syscall(157,1,9,0,0,0,0);qa_out=dir;qi_run(name,run,backend);syscall(231,0,0,0,0,0,0);
            }
            h_assert(qa_status(worker)==0,h_cat("Failed idle sample in ",dir));
            let row=qa_load(h_join(dir,"measurement.json"));let first=j_need(row,"first");if previous{qi_geometry(previous,first);}previous=first;
            j_push(qi_rows,row);let mark=h_mark();j_save(qa_bin("report.json"),qi_meta);h_reset(mark);side=side+1;
        }
        run=run+1;
    }
}
fn main(argc,argv){
    wl_start(argc,argv,0,1);wl_auto();h_setenv("SDL_VIDEODRIVER","wayland");h_setenv("SDL_VIDEO_WAYLAND_SCALE_TO_DISPLAY","0");
    qi_seconds=h_number(qa_opt("--seconds","60"));qi_runs=h_number(qa_opt("--runs","1"));qi_focus=h_real(wl_required("--focus"));
    h_assert(wl_collie && qi_seconds>=2 && qi_seconds<=600 && qi_runs>=1 && qi_runs<=7,"Use --collie, 2..600 seconds and 1..7 runs");
    qi_ticks=h_number(h_trim(h_out(h_check(h_run(h_args("getconf","CLK_TCK",0,0,0,0)),0,0))));
    qi_fields=qa_words("Rss Pss Private_Clean Private_Dirty VmHWM voluntary_ctxt_switches nonvoluntary_ctxt_switches");
    qi_status_buf=h_take(65537);qs_ipc("for_window [title=\"^Idle focus sink$\"] floating enable",0);qi_metadata();
    qi_case("unfocused");qi_case("caret");
    let summary=qa_one(qi_summary("unfocused"));j_push(summary,qi_summary("caret"));
    j_save(qa_bin("report.json"),j_set(qi_meta,"summary",summary));return qa_line("Saved idle CPU, memory and context-switch observations");
}
