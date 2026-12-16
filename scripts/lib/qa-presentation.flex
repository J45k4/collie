// Decode the independent WAYLAND_DEBUG trace. A presented feedback record
// must belong to a distinct surface commit with a real buffer attachment.
import "qa-wayland.flex";

global wp_active=0;
global wp_outputs=0;
global wp_records=0;
global wp_feedback=0;
global wp_frames=0;
global wp_callback=0;
global wp_surface=0;
global wp_manager=0;
global wp_commits=0;
global wp_attachment=0;
global wp_first=0;
global wp_sdl=0;
fn wp_after(line,token){
    let pos=h_find(line,token);if pos<0{return 0;}return line+pos+h_len(token);
}
fn wp_number(line,token){let p=wp_after(line,token);if !p{return 0;}return qy_digit(p);}
fn wp_tag(name,id,method){return h_cat3(name,h_int(id),method);}
fn wp_find(wire,report){
    if wp_sdl{wp_manager=j_n(report,"manager_proxy_id");wp_surface=j_n(report,"surface_proxy_id");}
    else{
        let token=wp_after(wire,"\"wp_presentation\", 1, new id [unknown]#");h_assert(token,"Missing presentation binding");wp_manager=qy_digit(token);
        wp_surface=wp_number(wire,wp_tag("wp_presentation#",wp_manager,".feedback(wl_surface#"));
    }
    h_assert(wp_manager && wp_surface,"Missing compositor surface");
    let clock=wp_after(wire,wp_tag("wp_presentation#",wp_manager,".clock_id("));
    h_assert(clock && qy_digit(clock)==j_n(report,"clock_id"),"Presentation clocks differ");
}
fn wp_request(proxy){
    let key=h_int(proxy);h_assert(proxy && !cj_int(wp_active,key),"Reused an active feedback proxy");
    let tag=j_count(wp_records)+1;let r=qa_num(qa_num(j_object(),"tag",tag),"proxy",proxy);
    j_set(r,"status",j_node(0,0));j_set(r,"commit",j_node(0,0));j_set(r,"buffer",j_node(0,0));
    j_push(wp_records,r);qa_num(wp_active,key,tag);
    let feedback=qa_num(qa_num(j_object(),"tag",tag),"output",0);j_push(wp_feedback,feedback);
}
fn wp_commit(){
    wp_commits=wp_commits+1;
    while wp_first<j_count(wp_records){
        let item=j_at(wp_records,wp_first);
        if !cj_int(item,"status"){
            qa_num(item,"commit",wp_commits);if wp_attachment{qa_num(item,"buffer",wp_attachment);}
        }wp_first=wp_first+1;
    }wp_attachment=0;
}
fn wp_result(line,proxy){
    let key=h_int(proxy);let tag=cj_int(wp_active,key);if !tag{return 0;}
    let row=j_at(wp_feedback,tag-1);let output=wp_number(line,".sync_output(wl_output#");
    if output{qa_num(row,"output",j_n(wp_outputs,h_int(output)));return 0;}
    let status=0;let args=wp_after(line,".presented(");let time=0;let refresh=0;let sequence=0;let flags=0;
    if args{
        let n=h_find(args,")");h_assert(n>0,"Invalid presentation arguments");
        let fields=qa_words(h_replace(h_slice(args,n),","," "));h_assert(h_count(fields)==7,"Invalid presentation timestamp");
        time=((h_number(h_at(fields,0))<<32)|h_number(h_at(fields,1)))*1000000000+h_number(h_at(fields,2));
        refresh=h_number(h_at(fields,3));sequence=(h_number(h_at(fields,4))<<32)|h_number(h_at(fields,5));flags=h_number(h_at(fields,6));status=1;
    }else if h_has(line,".discarded("){status=2;}else if h_has(line,".destroy("){status=3;}
    if !status{return 0;}
    qa_num(wp_active,key,0);qa_num(j_at(wp_records,tag-1),"status",status);qa_num(row,"status",status);
    qa_num(row,"presented_ns",time);qa_num(row,"refresh_ns",refresh);qa_num(row,"sequence",sequence);qa_num(row,"flags",flags);
}
fn wp_decode(wire,report){
    wp_find(wire,report);wp_outputs=j_object();wp_active=j_object();wp_records=j_array();wp_feedback=j_array();
    let request=wp_tag("wp_presentation#",wp_manager,h_cat3(".feedback(wl_surface#",h_int(wp_surface),", new id wp_presentation_feedback#"));
    let attach=wp_tag("wl_surface#",wp_surface,".attach(");let commit=wp_tag("wl_surface#",wp_surface,".commit()");
    let registry=0;if wp_sdl{registry=wp_tag("wl_registry#",j_n(report,"registry_proxy_id"),".bind(");}
    let bound=0;let lines=qa_lines(wire);let i=0;
    while i<h_count(lines){
        let line=h_at(lines,i);let binding=wp_number(line,".bind(");
        if binding && h_has(line,"wl_registry#"){
            let proxy=wp_number(line,"new id [unknown]#");
            if h_has(line,"\"wl_output\"") && proxy{qa_num(wp_outputs,h_int(proxy),binding);}
            if proxy==wp_manager && h_has(line,"\"wp_presentation\", 1,") && (!wp_sdl || h_has(line,registry)){bound=1;}
        }
        let call=wp_number(line,request);if call{wp_request(call);}
        let buffer=wp_after(line,attach);if buffer{wp_attachment=wp_number(buffer,"wl_buffer#");}
        if h_has(line,commit){wp_commit();}
        let feedback=wp_number(line,"wp_presentation_feedback#");if feedback && !call{wp_result(line,feedback);}
        if !wp_sdl && h_has(line,"{Default Queue}") && h_has(line,"wl_surface#"){
            let frame=wp_number(line,".frame(new id wl_callback#");
            if frame{h_assert(!wp_callback,"Multiple outstanding frame callbacks");wp_callback=frame;wp_frames=wp_frames+1;}
        }
        if wp_callback && h_has(line,wp_tag("wl_callback#",wp_callback,".done(")){wp_callback=0;}
        i=i+1;
    }
    h_assert(bound,"Manager binding did not use the reported registry");
}
fn wp_validate(report){
    let rows=j_need(report,"rows");let total=25;if wp_sdl{total=24;}
    h_assert(j_count(rows)==24 && j_n(report,"submitted")==24 && j_count(wp_records)==total && j_n(report,"frame_callbacks")==24,"Unexpected feedback or callback count");
    let i=0;let used=j_object();let present=0;let flags=j_array();let seen=j_object();
    while i<24{
        let row=j_at(rows,i);let tag=j_n(row,"tag");let key=h_int(tag);
        h_assert(tag>=1 && tag<=24 && !j_get(seen,key),"Duplicate or invalid feedback tag");qa_flag(seen,key,1);
        let expected=j_at(wp_feedback,tag-1);let status=j_n(expected,"status");h_assert(status==1 || status==2,"Feedback unresolved");
        let fields=j_value(expected);let k=0;
        while k<h_count(fields){
            let pair=h_at(fields,k);let name=load64(pair);
            h_assert(qa_same(load64(pair+8),j_need(row,name)),h_cat("Wire record differs in ",name));k=k+1;
        }
        if status==1{
            let record=j_at(wp_records,tag-1);let commit=h_int(j_n(record,"commit"));
            h_assert(j_n(record,"buffer") && !j_get(used,commit),"Missing attachment or duplicate presentation commit");
            qa_flag(used,commit,1);present=present+1;
        }
        let flag=j_n(row,"flags");let found=0;k=0;while k<j_count(flags){if j_value(j_at(flags,k))==flag{found=1;}k=k+1;}
        if !found{j_push(flags,j_int(flag));}i=i+1;
    }
    let facts=qa_num(qa_num(j_object(),"protocol_records",24),"clock_id",j_n(report,"clock_id"));
    j_set(facts,"flags",flags);qa_flag(facts,"headless",1);qa_flag(facts,"physical_scanout_verified",0);
    if wp_sdl{
        h_assert(qa_is(report,"backend","sdl2") && j_n(report,"reopens")==6 && j_n(report,"borrowed_connection_survived") && j_n(report,"real_keyboard_before_after") && j_n(report,"sdl_queue_survived"),"Observer damaged the SDL queue or connection");
        qa_str(facts,"public_abi","72 4 8 16 6");qa_flag(facts,"real_input_before_after",1);qa_flag(facts,"borrowed_connection_survived",1);qa_flag(facts,"registry_reused_for_six_reopens",1);
    }else{
        wl_native(report);
        h_assert(!j_n(report,"gl_error") && wp_frames==25 && j_n(report,"cancelled_armed")==1 && j_n(report,"cancelled_pending")==1 && j_n(report,"presented")==present,"Invalid native feedback lifecycle");
        qa_num(facts,"frame_requests",wp_frames);qa_num(facts,"frame_callbacks",24);qa_num(facts,"max_outstanding_frame_callbacks",1);qa_num(facts,"cancelled_pending",1);
    }
    let commits=qa_num(qa_num(j_object(),"surface",wp_surface),"manager",wp_manager);qa_num(commits,"commits",wp_commits);
    j_set(commits,"feedback",wp_records);qa_num(commits,"presented_buffer_commits",present);
    qa_flag(commits,"pixels_inside_buffer_verified",0);qa_flag(commits,"physical_scanout_verified",0);
    j_save(qa_bin("wire-check.json"),facts);j_save(qa_bin("commit-check.json"),commits);
}
fn wp_keyboard(app,stage,name){
    let end=net_now()+9000;
    while !h_exists(stage) || !h_equal(h_read(stage),name){
        if net_now()>=end || h_pump(app,15){wl_log("client",app);h_die(h_cat("SDL keyboard stage missing ",name));}
    }
    let args=qa_words("wtype -s 200 -k Escape -s 50");let p=h_spawn(args,"",0);
    while !h_pump(p,5){h_pump(app,0);h_assert(net_now()<end,"Input timeout");}h_check(h_wait(p),0,0);
}
fn wp_test(binary,sdl,oracle){
    wp_sdl=sdl;let path=qa_bin("report.json");let p=0;h_setenv("WAYLAND_DEBUG","1");
    if sdl{
        h_setenv("FLEX_GUI_BACKEND","sdl2");h_setenv("SDL_VIDEODRIVER","wayland");let stage=qa_path("stage");
        p=h_spawn(h_args(binary,oracle,stage,path,0,0),"",0);
        wp_keyboard(p,stage,"input-before");wp_keyboard(p,stage,"input-after");wl_finish("client",p,10000,0);
    }else{p=wl_run("client",h_args(binary,path,0,0,0,0));}
    let report=qa_load(path);wp_decode(h_err(p),report);wp_validate(report);
    if !sdl{
        let failure=qa_bin("swap-failure.json");wl_run("swap-failure",h_args(binary,"--swap-failure",failure,0,0,0));
        let row=qa_load(failure);
        h_assert(j_n(row,"egl_error")==0x3008 && j_n(row,"frame_ready_after_failure") && !j_n(row,"pending") && j_n(row,"cancelled")==1 && !j_n(row,"presents"),"Failed swap left a pending frame");
    }
    return qa_pass(h_cat("Independent presentation trace, timestamp and commit checks on ",j_s(report,"backend")));
}
