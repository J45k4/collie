// A private CA and an independent TLS server. No login, external connections,
// real device data or configurable production endpoint are used here.
import "lib/qa-tls.flex";
import "../providers/cli.flex";
import "../providers/stream.flex";
import "../android/dependencies.flex";
import "../tests/collie/host-adapters.flex";

fn wt_frame(ssl,w,op,text){
    return websocket_frame(w,op,text,h_len(text)) && qt_write(ssl,websocket_output(w),websocket_output_size(w));
}
fn wt_recv(ssl,w){
    let buf=h_take(16384);
    while 1{
        let op=websocket_next(w);if op{return op;}
        let n=qt_int("SSL_read",ssl,buf,16384);if n<=0 || websocket_feed(w,buf,n)!=n{return -1;}
    }
    return -1;
}
fn wt_created(id){return h_cat3("{\"type\":\"response.created\",\"response\":{\"id\":\"",id,"\"}}");}
fn wt_done(id){return h_cat3("{\"type\":\"response.completed\",\"response\":{\"id\":\"",id,
    "\",\"status\":\"completed\",\"output\":[{\"type\":\"message\",\"role\":\"assistant\",\"content\":[{\"type\":\"output_text\",\"text\":\"ok\"}]}]}}");}
fn wt_session(ssl){
    let head=h_zero(h_take(16385),16385);let n=0;
    while n<16384 && !websocket_header_size(head,n){
        let got=qt_int("SSL_read",ssl,head+n,16384-n);if got<=0{return 0;}n=n+got;
    }
    if h_starts(head,"POST /blocked "){
        let body=j_dump(co_base_request("fixture"));let offset=websocket_header_size(head,n);
        if offset<=0 || !h_has(head,"Accept: text/event-stream\r\n") || h_has(head,"OpenAI-Beta:") ||
           !h_has(head,"Authorization: Bearer synthetic\r\n") || offset+h_len(body)>16384 || n>offset+h_len(body){return 0;}
        if !qt_read(ssl,head+n,offset+h_len(body)-n) || !h_equal(body,head+offset){return 0;}
        let reply=h_cat3("data: ",wt_done("post"),"\n\n");
        return qt_text(ssl,h_cat3("HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Type: text/event-stream\r\nContent-Length: ",
            h_int(h_len(reply)),h_cat("\r\n\r\n",reply)));
    }
    if !h_has(head,"Authorization: Bearer synthetic\r\n") || !h_has(head,"ChatGPT-Account-ID: account\r\n") ||
       !h_has(head,"OpenAI-Beta: responses_websockets=2026-02-06\r\n") || h_has(head,"text/event-stream"){
        return qt_text(ssl,"HTTP/1.1 401 Unauthorized\r\nConnection: close\r\nContent-Length: 0\r\n\r\n");
    }
    if h_has(head,"GET /blocked "){return qt_text(ssl,"HTTP/1.1 426 Upgrade Required\r\nConnection: close\r\nContent-Length: 0\r\n\r\n");}
    if h_has(head,"GET /busy "){return qt_text(ssl,"HTTP/1.1 429 Rate Limited\r\nConnection: close\r\nContent-Length: 0\r\n\r\n");}
    if h_has(head,"GET /busy-json "){
        let body="{\"error\":{\"type\":\"usage_limit_reached\",\"plan_type\":\"prolite\",\"resets_at\":1798326960}}";
        return qt_text(ssl,h_cat3("HTTP/1.1 429 Rate Limited\r\nConnection: close\r\nContent-Type: application/json\r\nContent-Length: ",
            h_int(h_len(body)),h_cat("\r\n\r\n",body)));
    }
    if h_has(head,"GET /invalid "){return qt_text(ssl,"HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: wrong\r\n\r\n");}
    let out=h_take(1024);let size=websocket_server_upgrade(head,n,out,1024);
    if size<=0 || !qt_write(ssl,out,size){return 0;}
    let w=websocket_new(1,1048576);let count=0;
    while count<2 && wt_recv(ssl,w)==1{
        let create=c_json(websocket_data(w));
        if !h_equal(cj_text(create,"type"),"response.create") || c_flag(create,"store") ||
           !c_flag(create,"stream") || cj_get(create,"previous_response_id"){return websocket_free(w);}
        if count && h_has(head,"GET /pair ") && !h_has(websocket_data(w),"custom_tool_call_output"){return websocket_free(w);}
        if h_has(head,"GET /drop "){return websocket_free(w);}
        if h_has(head,"GET /binary "){wt_frame(ssl,w,2,"bad");return websocket_free(w);}
        if h_has(head,"GET /cancel "){wt_frame(ssl,w,1,wt_created("waiting"));wt_recv(ssl,w);return websocket_free(w);}
        if h_has(head,"GET /swap "){wt_frame(ssl,w,1,wt_created("a"));wt_frame(ssl,w,1,wt_done("b"));return websocket_free(w);}
        count=count+1;let id=h_cat("resp_",h_int(count));
        wt_frame(ssl,w,1,"{\"type\":\"codex.rate_limits\"}");
        wt_frame(ssl,w,1,"{\"type\":\"codex.response.metadata\"}");
        wt_frame(ssl,w,1,wt_created(id));
        if !wt_frame(ssl,w,9,"probe") || wt_recv(ssl,w)!=10 || !h_equal(websocket_data(w),"probe"){return websocket_free(w);}
        wt_frame(ssl,w,1,"{\"type\":\"response.output_text.delta\",\"delta\":\"ok\"}");
        wt_frame(ssl,w,1,wt_done(id));
    }
    websocket_free(w);return 1;
}
fn wt_serve(listener,cert,key){
    let pid=qn_child();if pid{return pid;}
    let ctx=qt_context("TLS_server_method");
    h_assert(qt_int("SSL_CTX_use_certificate_file",ctx,cert,1)==1 &&
        qt_int("SSL_CTX_use_PrivateKey_file",ctx,key,1)==1,"Bad TLS fixture key pair");
    while 1{
        let mark=h_mark();let fd=tcp_accept(listener,net_now()+2000);
        if fd>=0{
            qn_timeout(fd,4);let ssl=qt_ptr("SSL_new",ctx,0,0);
            if qt_int("SSL_set_fd",ssl,fd,0)==1 && qt_int("SSL_accept",ssl,0,0)==1{wt_session(ssl);qt_ptr("SSL_shutdown",ssl,0,0);}
            qt_close(ssl);
        }
        h_reset(mark);
    }
}
fn wt_transport(origin,path,token){
    let auth=qa_str(qa_str(j_object(),"access",token),"account","account");
    let transport=co_transport(auth);qa_str(transport,"url",h_cat(origin,path));return transport;
}
fn wt_next(s){
    let deadline=net_now()+6000;let result=0;
    while !result && net_now()<deadline{result=cws_step(s);if !result{h_sleep(1);}}
    h_assert(result,"Timed out waiting for loopback WebSocket event");return result;
}
fn wt_begin(origin,path){
    let s=cws_begin(0,wt_transport(origin,path,"synthetic"),j_dump(co_base_request("fixture")));
    h_assert(s>0,"Cannot start loopback Codex WebSocket");return s;
}
// Fixture JSON has stable storage. A real WebSocket reuses its receive buffer
// between response.created and the first delta. Check what Android receives.
fn wt_phone(origin){
    let path=qa_path("phone.jsonl");let fd=syscall(2,path,0x80241,384,0,0,0);
    h_assert(fd>=0,"Cannot capture phone relay packets");
    sv=sh_b(j_object(),"fixture_enabled",1);hub_web=hub_client();store64(hub_web,fd);
    let task=sh_s(j_object(),"phone_ticket","test");sh_s(task,"provider","codex");
    sh_s(task,"stage","socket");sh_n(task,"codex_socket",wt_begin(origin,"/phone"));
    j_set(task,"stream",sh_b(j_object(),"websocket",1));
    let deadline=net_now()+6000;
    while !cj_int(task,"finished") && net_now()<deadline{
        h_assert(st_socket(task),"Socket failed during phone relay");h_sleep(1);
    }
    h_assert(cj_int(task,"finished"),"Phone relay did not complete");
    st_dispose(task);h_close(fd);hub_web=0;sv=0;
    let raw=h_read(path);let at=0;let start=0;let count=0;let stream=sh_b(j_object(),"websocket",1);
    while load8(raw+at){
        if load8(raw+at)==10{
            store8(raw+at,0);let packet=c_json(raw+start);start=at+1;
            let entry=j_need(packet,"entry");let event=cj_text(entry,"event");
            h_assert(cj_int(entry,"websocket") && h_equal(cj_text(entry,"provider"),"codex"),"Wrong phone transport");
            if !count{h_assert(h_equal(event,wt_created("resp_1")),"Desktop lost response.created before the first phone delta");}
            let request=sh_s(j_object(),"event_json",event);j_set(request,"stream",stream);
            let out=co_stream_packet(request);h_assert(!cj_get(out,"error"),"Phone rejected relayed WebSocket event");
            stream=j_need(out,"stream");count=count+1;
            h_assert(c_flag(out,"complete")==c_flag(packet,"done"),"Phone and desktop disagree about completion");
        }
        at=at+1;
    }
    h_assert(count==3 && h_equal(cj_text(stream,"response_id"),"resp_1") && h_equal(cj_text(stream,"text"),"ok"),
        "Expected exactly one creation, delta and completion on the phone");
    qa_pass("desktop relays the original WebSocket response identity and each event exactly once to Android");
}
fn wt_pair(origin){
    let transport=wt_transport(origin,"/pair","synthetic");
    let s=0;let count=0;let key=h_take(25);
    while count<2{
        let mark=h_mark();let body=co_base_request("fixture");
        if count{
            let result=c_json("{\"type\":\"custom_tool_call_output\",\"call_id\":\"call_1\"}");
            qa_str(result,"output",h_repeat("x",70000));j_set(body,"input",qa_one(result));
        }
        s=cws_begin(s,transport,j_dump(body));h_assert(s>0,"Cannot start response");count=count+1;
        if count==1{h_copy(key,s+128,25);}else{h_assert(h_equal(key,s+128),"WebSocket was not reused");}
        let stream=j_object();j_set(stream,"websocket",j_bool(1));let complete=0;
        while !complete{
            h_assert(wt_next(s)==1,"Unexpected socket failure during exchange");
            let request=j_object();j_set(request,"stream",stream);qa_str(request,"event_json",cws_data(s));
            let out=co_stream_packet(request);h_assert(!cj_get(out,"error"),"Invalid shared stream packet");
            stream=j_need(out,"stream");complete=c_flag(out,"complete");
            if complete{
                h_assert(h_equal(cj_text(stream,"response_id"),h_cat("resp_",h_int(count))) &&
                    h_equal(j_s(j_need(out,"reply"),"text"),"ok"),"Wrong request or response");
            }
        }
        cws_complete(s);
        if count==1{
            let changed=wt_transport(origin,"/pair","changed");
            h_assert(!cws_reusable(s,changed,cws_headers(changed)),"Reused a different login");
            let since=load64(s+48);store64(s+48,since-46000);
            h_assert(!cws_reusable(s,transport,cws_headers(transport)),"Reused an idle connection");store64(s+48,since);
        }
        h_reset(mark);
    }
    cws_close(s);qa_pass("two authenticated creates, metadata, ping/pong, streamed output and tool follow-up share one connection across arena resets");
}
fn wt_errors(origin){
    let s=wt_begin(origin,"/blocked");
    h_assert(wt_next(s)==-2 && h_equal(cws_body(s),j_dump(co_base_request("fixture"))),"Failed upgrade did not retain the original POST");
    let transport=wt_transport(origin,"/blocked","synthetic");
    let slot=cn_start(j_s(transport,"url"),j_need(transport,"headers"),cws_body(s),8388608,5000,0);
    cws_close(s);h_assert(slot,"Cannot open fallback");
    while !load64(slot+32){cn_pump();h_sleep(1);}
    h_assert(!cn_error(slot) && h_equal(load64(slot+8),h_cat3("data: ",wt_done("post"),"\n\n")),"Wrong HTTPS fallback");
    cn_close(slot);cn_shutdown();
    s=wt_begin(origin,"/busy");h_assert(wt_next(s)==-1 && h_has(cws_error,"limit"),"Rate limit fell back");cws_close(s);
    co_set_tz(7200);
    s=wt_begin(origin,"/busy-json");
    // Same-day resets omit the date. Check the actual timestamp and local time.
    h_assert(wt_next(s)==-1 && co_last_limit && co_last_reset==1798326960 &&
        h_has(cws_error,"You've hit your usage limit") && h_has(cws_error,"https://chatgpt.com/settings/usage") &&
        h_has(cws_error,"1:16 AM"),"429 upgrade body lost");
    cws_close(s);co_has_tz_offset=0;co_tz_offset=0;
    s=wt_begin(origin,"/invalid");h_assert(wt_next(s)==-1,"Invalid upgrade accepted");cws_close(s);
    s=wt_begin(origin,"/drop");h_assert(wt_next(s)==-1 && !cws_body(s),"Partial send allowed replay");cws_close(s);
    s=wt_begin(origin,"/binary");h_assert(wt_next(s)==-1,"Binary event accepted");cws_close(s);
    s=wt_begin(origin,"/cancel");h_assert(wt_next(s)==1,"Cannot start cancellation check");
    let start=net_now();cws_close(s);h_assert(net_now()-start<500,"Cancellation blocked on response");
    s=wt_begin(origin,"/cancel");h_assert(wt_next(s)==1,"Cannot start timeout check");store64(s+24,net_now()-1);
    h_assert(cws_step(s)==-1 && h_has(cws_error,"timed out"),"Timeout allowed replay");cws_close(s);
    co_connection=wt_begin(origin,"/swap");co_problem=0;co_compact_mode=0;
    h_assert(!co_socket_receive() && !co_connection && h_has(co_problem,"identity"),"Mismatched completion accepted");
    qa_pass("pre-send fallback, limit rejection, invalid handshake, drop, binary frame, cancellation, timeout and wrong response ID");
}
fn wt_android(cache,port,cert){
    let pins=j_need(c_json(h_read("android/dependencies.json")),"artifacts");
    let dest=qa_dir("classes");let classpath=dest;let i=0;
    while i<j_count(pins){
        let row=j_at(pins,i);let id=j_s(row,"id");
        if h_starts(id,"com.squareup.okhttp3:okhttp:") || h_starts(id,"com.squareup.okio:okio-jvm:") || h_starts(id,"org.jetbrains.kotlin:kotlin-stdlib:"){
            classpath=h_cat3(classpath,":",ad_artifact(row,cache,1));
        }
        i=i+1;
    }
    let args=h_args("javac","--release","8","-cp",classpath,0);qa_pair(args,"-d",dest);
    qa_pair(args,"android/CodexSocket.java","tests/android/CodexSocketChecks.java");h_ok(args);
    args=h_args("java","-cp",classpath,"org.flexscript.collie.CodexSocketChecks",port,cert);
    let child=qa_wait(h_spawn(args,"",0),30000);h_print(1,h_out(child));h_check(child,0,0);
    return 0;
}
// Execute only the standalone check in a debug APK. No install or app-data
// access. Only the public part of the temporary TLS certificate goes to ADB.
fn wt_device(serial,apk,port,cert){
    h_assert(apk && h_exists(apk),"Provide a debug APK with --debug-apk");
    let check=h_run(h_args("adb","-s",serial,"shell","getprop","ro.kernel.qemu"));
    h_assert(!h_status(check) && h_equal(h_trim(h_out(check)),"1"),"Select an emulator with --emulator SERIAL");
    let stem=h_cat("/data/local/tmp/collie-ws-",qa_random(12));
    let code=h_cat(stem,".apk");let ca=h_cat(stem,".pem");
    let reverse=h_ok(h_args("adb","-s",serial,"reverse","tcp:0",h_cat("tcp:",port)));
    let local=h_number(h_trim(h_out(reverse)));
    h_assert(local>0 && local<65536,"ADB did not allocate a reverse port");
    let result=h_run(h_args("adb","-s",serial,"push",apk,code));
    if !h_status(result){result=h_run(h_args("adb","-s",serial,"push",cert,ca));}
    if !h_status(result){
        let cmd=h_cat3("chmod 444 ",code," && CLASSPATH=");
        cmd=h_cat3(cmd,code," app_process /system/bin org.flexscript.collie.CodexSocketChecks ");
        let args=h_args("adb","-s",serial,"shell",h_cat3(cmd,h_int(local),h_cat(" ",ca)),0);
        result=h_spawn(args,"",0);let deadline=net_now()+30000;
        while h_status(result)==-999 && net_now()<deadline{h_pump(result,20);}
        if h_status(result)==-999{h_stop(result);}else{h_wait(result);}
    }
    let unbind=h_run(h_args("adb","-s",serial,"reverse","--remove",h_cat("tcp:",h_int(local))));
    let cleanup=h_run(h_args("adb","-s",serial,"shell",h_cat3("rm -f ",code,h_cat(" ",ca)),0));
    h_check(unbind,0,0);h_check(cleanup,0,0);
    h_print(1,h_out(result));h_check(result,0,0);
    h_assert(h_has(h_out(result),"PASS Android CodexSocket"),"Emulator did not run the socket checks");return 0;
}
fn main(argc,argv){
    qa_begin(argc,argv);let cert=qa_path("cert.pem");let key=qa_path("key.pem");
    let args=h_args("openssl","req","-x509","-newkey","rsa:2048","-nodes");
    qa_pair(args,"-keyout",key);qa_pair(args,"-out",cert);qa_pair(args,"-days","1");
    qa_pair(args,"-subj","/CN=localhost");qa_pair(args,"-addext","subjectAltName=DNS:localhost,IP:127.0.0.1");h_ok(args);
    let listener=qn_listener();let port=h_int(qn_port(listener));let pid=wt_serve(listener,cert,key);
    h_setenv("SSL_CERT_FILE",cert);let origin=h_cat("https://127.0.0.1:",port);
    wt_pair(origin);wt_phone(origin);wt_errors(origin);
    let cache=qa_opt("--android-cache",0);if cache{wt_android(cache,port,cert);}
    let emulator=qa_opt("--emulator",0);if emulator{wt_device(emulator,qa_opt("--debug-apk",0),port,cert);}
    qn_kill(pid);h_close(listener);return 0;
}
