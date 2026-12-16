// Signaling stays on one nonblocking TLS connection per subscription. The
// certificate is pinned before any playback credential is sent. WebRTC uses
// the authenticated channel to exchange SDP, never the chat or model API.
import "config.flex";
import "../../flexscript/lib/net.flex";
global ls_lib=0;
global ls_ctx=0;
global ls_signal=-1;
global ls_time=0;
global ls_send=0;
global ls_receive=0;
global ls_pull=0;
global ls_push=0;
global ls_read_tls=0;
global ls_write_tls=0;
global ls_clear=0;
global ls_error=0;
fn ls_symbol(name){
    let f=ffi_symbol(ls_lib,name);if !f{h_die(h_cat("Missing media library symbol ",name));}return f;
}
fn ls_ptr(name,a,b,c){return ffi_call(ls_symbol(name),a,b,c,0,0,0);}
fn ls_int(name,a,b,c){return ffi_call_i32(ls_symbol(name),a,b,c,0,0,0);}
fn ls_now(){
    syscall(228,1,ls_time,0,0,0,0);
    return load64(ls_time)*1000+load64(ls_time+8)/1000000;
}
fn ls_runtime(argv,server){
    // Consume shutdown signals on the main thread. Media libraries start
    // worker threads during initialization which inherit this mask.
    let mask=h_take(8);store64(mask,16386);
    h_assert(syscall(14,0,mask,0,8,0,0)==0,"Cannot set stream shutdown mask");
    ls_signal=syscall(289,-1,mask,8,0x80800,0,0);h_assert(ls_signal>=0,"Cannot watch shutdown");
    ls_time=h_take(16);
    ls_lib=ffi_open(h_join(h_dir(h_real(load64(argv))),"media.so"));
    h_assert(ls_lib,"Install the Collie Linux streaming libraries and media.so");
    h_assert(ls_int("gst_init_check",0,0,0),"GStreamer initialization failed");
    ls_ptr("rtcInitLogger",0,0,0);
    ls_send=ls_symbol("rtcSendMessage");ls_receive=ls_symbol("rtcReceiveMessage");
    ls_pull=ls_symbol("media_pull");ls_push=ls_symbol("media_push");
    ls_read_tls=ls_symbol("SSL_read");ls_write_tls=ls_symbol("SSL_write");
    ls_clear=ls_symbol("ERR_clear_error");ls_error=ls_symbol("SSL_get_error");
    let method="TLS_client_method";if server{method="TLS_server_method";}
    ls_ctx=ls_ptr("SSL_CTX_new",ls_ptr(method,0,0,0),0,0);
    // SSL_CTRL_SET_MIN_PROTO_VERSION, TLS1_2_VERSION
    h_assert(ls_ctx && ls_int("SSL_CTX_ctrl",ls_ctx,123,0x303)==1,"Cannot initialize stream TLS");
    return 0;
}
fn ls_finish(){
    ls_ptr("SSL_CTX_free",ls_ctx,0,0);ls_ptr("rtcCleanup",0,0,0);h_close(ls_signal);return 0;
}
fn ls_pin(ctx,ssl){
    let digest=h_take(32);if !ls_int("media_fingerprint",ctx,ssl,digest){return "";}
    return h_hex(digest,32);
}
fn ls_issue(dir,config,raw){
    h_assert(ls_int("SSL_CTX_use_certificate_file",ls_ctx,h_join(dir,"cert.pem"),1)==1 &&
        ls_int("SSL_CTX_use_PrivateKey_file",ls_ctx,h_join(dir,"key.pem"),1)==1 &&
        ls_int("SSL_CTX_check_private_key",ls_ctx,0,0)==1,"Cannot load the publisher certificate and key");
    let pin=ls_pin(ls_ctx,0);h_assert(stream_secret(pin),"Invalid or expired publisher certificate");
    let key=ls_read(h_join(dir,"viewer.key"),64);h_assert(key && stream_secret(key),"Invalid publisher secret");
    // A changed source definition must not extend an existing pairing.
    let digest=h_take(32);
    h_assert(ls_int("media_hmac",key,h_cat(pin,raw),digest),"Cannot issue stream pairing");
    return ls_profile(config,pin,h_hex(digest,32));
}
// Fixed peer slot (32872 bytes): SSL, fd, phase, cursor, frame size,
// deadline, channel, pc, track, feed, subscribed, poll flags, then a
// four-byte network-order length, up to 32768 bytes of text and NUL.
fn ls_open(p,fd){
    let ssl=ls_ptr("SSL_new",ls_ctx,0,0);
    if !ssl || ls_int("SSL_set_fd",ssl,fd,0)!=1{if ssl{ls_ptr("SSL_free",ssl,0,0);}h_close(fd);return 0;}
    h_zero(p,96);store64(p,ssl);store64(p+8,fd);store64(p+16,1);store64(p+40,ls_now()+8000);
    return 1;
}
fn ls_close(p){
    if load64(p+48){ls_ptr("media_release",load64(p+48),0,0);}
    ls_ptr("SSL_free",load64(p),0,0);h_close(load64(p+8));store64(p,0);return 0;
}
fn ls_handshake(p,method){
    ffi_call(ls_clear,0,0,0,0,0,0);
    let status=ls_int(method,load64(p),0,0);
    if status==1{return 1;}
    let code=ffi_call_i32(ls_error,load64(p),status,0,0,0,0);
    if code==2 || code==3{return 0;}return -1;
}
fn ls_queue(p,body){
    let n=h_len(body);if !n || n>32768{return 0;}
    store64(p+24,0);store64(p+32,n+4);
    store8(p+96,0);store8(p+97,0);store8(p+98,n>>8);store8(p+99,n);
    if body!=p+100{h_copy(p+100,body,n);}
    return 1;
}
// Each call transfers at most one chunk so a slow or partial client cannot
// block another viewer. 1 = complete, 0 = would block, -1 = bad frame/EOF.
fn ls_transfer(p,writing){
    let f=ls_read_tls;if writing{f=ls_write_tls;}
    let offset=load64(p+24);let total=load64(p+32);
    if !total{total=4;}
    ffi_call(ls_clear,0,0,0,0,0,0);
    let got=ffi_call_i32(f,load64(p),p+96+offset,total-offset,0,0,0);
    if got<=0{
        let error=ffi_call_i32(ls_error,load64(p),got,0,0,0,0);
        if error==2 || error==3{return 0;}return -1;
    }
    offset=offset+got;store64(p+24,offset);
    if offset<total{return 0;}
    if !writing{
        if total==4{
            let n=load8(p+98)*256+load8(p+99);
            if load8(p+96) || load8(p+97) || !n || n>32768{return -1;}
            store64(p+32,4+n);return 0;
        }
        store8(p+96+total,0);if h_len(p+100)!=total-4{return -1;}
    }
    store64(p+24,0);store64(p+32,0);return 1;
}
fn ls_alive(p){
    ffi_call(ls_clear,0,0,0,0,0,0);
    let n=ffi_call_i32(ls_read_tls,load64(p),p+96,1,0,0,0);
    if n>=0{return 0;}
    let code=ffi_call_i32(ls_error,load64(p),n,0,0,0,0);
    return code==2 || code==3;
}
fn ls_peer(p,bind){
    let first=0;let last=0;if bind{first=48800;last=48863;}
    let channel=ls_ptr("media_peer",bind,first,last);if !channel{return 0;}
    store64(p+48,channel);store64(p+56,ls_int("media_pc",channel,0,0));return 1;
}
fn ls_sdp(p){
    if !ls_int("media_gathered",load64(p+48),0,0){return 0;}
    if ls_int("rtcGetLocalDescription",load64(p+56),p+100,32769)<=0 || !h_has(p+100,"a=candidate:"){return -1;}
    if !ls_queue(p,p+100){return -1;}return 1;
}
fn ls_remote(p,sdp,audio,kind){
    if !h_has(sdp,"a=candidate:"){return sh_fail("The peer has no reachable UDP addresses.");}
    if !stream_sdp(sdp,audio,h_equal(kind,"offer")){return sh_fail("The peer did not accept a single one-way track.");}
    if ls_int("rtcSetRemoteDescription",load64(p+56),sdp,kind)!=0{return sh_fail("WebRTC did not accept the media description.");}
    return 1;
}
