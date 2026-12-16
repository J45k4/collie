// Real loopback publisher, shared by playback, device and draft tests.
import "qa-desktop.flex";
fn qs_init(dir,port){
    h_ok(h_args(qa_bin("collie-stream"),"init",dir,"127.0.0.1",h_int(port),0));
    return h_join(dir,"viewer.colliestream");
}
fn qs_serve(dir){
    let p=h_spawn(h_args(qa_bin("collie-stream"),"serve",dir,0,0,0),"",0);
    h_assert(qa_until(p,"Serving 127.0.0.1:",8000) && h_status(p)==-999,"Publisher did not start");
    return p;
}
fn qs_stop(p){
    h_assert(!h_pump(p,0),"Publisher exited early");syscall(62,load64(p),15,0,0,0,0);
    h_check(qa_wait(p,8000),0,0);return 0;
}
fn qs_select(at,kind,id){
    let index=h_int(id);qa_click_id(at,h_cat3("media-",kind,h_cat("-",index)),h_cat("media_",kind),id);
}
fn qs_open(){qa_click(80,"chat-apps","apps");qa_click(260,"app-open-streams","launch_app");}

fn qs_probe(pairing,source,track){
    return h_spawn(h_args(qa_bin("collie-stream"),"probe",pairing,source,track,0),"",0);
}
fn qs_check(p,track){
    h_check(qa_wait(p,28000),0,0);
    h_assert(h_has(h_out(p),h_cat3("Decoded 15 ",track," buffers")),"Probe failed to decode media");
}
fn qs_frame_fd(){
    let fd=syscall(319,"Collie test frames",1,0,0,0,0);let size=64+2*960*540*4;
    h_assert(fd>=0 && !syscall(77,fd,size,0,0,0,0),"Cannot allocate viewer test frames");return fd;
}
fn qs_view(fd,pairing,video){
    let args=h_args(qa_bin("collie-stream"),"view",h_int(fd),video,"video",0);
    h_inherit_fd=fd;let proc=h_spawn(args,h_read(pairing),0);h_inherit_fd=-1;
    while load64(proc+32)>=0{h_assert(!h_pump(proc,10),"Playback worker stopped");}
    return proc;
}
fn qs_rss(p){
    let stat=h_read(h_cat3("/proc/",h_int(load64(p)),"/statm"));let s=stat+h_find(stat," ")+1;let n=h_find(s," ");
    return h_number(h_slice(s,n))*4;
}
fn qs_soak(seconds){
    let dir=qa_path("load");let profile=qs_init(dir,qa_port());let file=h_join(dir,"sources.json");
    let config=qa_load(file);let demo=j_at(j_need(config,"sources"),0);
    qa_num(demo,"width",1920);qa_num(demo,"height",1080);qa_num(demo,"fps",60);qa_num(demo,"bitrate",3500);
    j_save(file,config);let pub=qs_serve(dir);
    let fd=qs_frame_fd();let size=64+2*960*540*4;let shared=syscall(9,0,size,3,1,fd,0);
    h_assert(shared>0,"Cannot map viewer frames");
    let start=net_now();let last=start;let viewer=qs_view(fd,profile,"demo");
    let seq=0;let joins=0;let extra=0;let check=0;let warm=0;let buckets=h_zero(h_take(8001*8),8001*8);
    let span=seconds*1000;let interval=span/22;if interval>30000{interval=30000;}
    let delay=span/4;if delay>23000{delay=23000;}
    while net_now()-start<span{
        let now=net_now();let frame=load64(shared);
        h_assert(now-last<8000,"Video stalled");
        if frame!=seq{
            h_assert(frame==seq+1,"Playback sequence gap");
            if seq{let bucket=buckets+(now-last)*8;store64(bucket,load64(bucket)+1);}
            else{qa_line(h_cat3("First frame in ",h_int(now-start)," ms"));}
            seq=frame;last=now;store64(shared+8,frame);
        }
        if now>=check{
            h_assert(!h_pump(viewer,0) && !h_pump(pub,0),"Lost primary connection");
            if !warm && now-start>=delay{
                warm=1;qa_line(h_cat3("Warm publisher/viewer KiB ",h_int(qs_rss(pub)),h_cat(" / ",h_int(qs_rss(viewer)))));
            }
            if extra && h_pump(extra,0){qs_check(extra,"video");joins=joins+1;extra=0;}
            if !extra && joins<20 && now-start>=8000+joins*interval && now-start<span-3000{extra=qs_probe(profile,"demo","video");}
            check=now+400;
        }
        syscall(7,0,0,2,0,0,0);
    }
    let log=h_cat(h_err(pub),h_out(pub));let at=h_find(log,"Started video demo");
    h_assert(joins && seq>=21 && at>=0 && !h_has(log+at+1,"Started video demo"),"Missing joins or redundant encoder");
    let gap=0;let total=0;while gap<=8000 && total*100<(seq-1)*95{total=total+load64(buckets+gap*8);gap=gap+1;}
    let result=qa_num(j_object(),"frames",seq);qa_num(result,"fps_x10",seq*10/seconds);qa_num(result,"joins",joins);
    qa_num(result,"gap_p95_ms",gap-1);qa_num(result,"publisher_kib",qs_rss(pub));qa_num(result,"viewer_kib",qs_rss(viewer));
    qa_line(j_dump(result));qa_finish(extra);qa_finish(viewer);syscall(11,shared,size,0,0,0,0);h_close(fd);qs_stop(pub);
}
