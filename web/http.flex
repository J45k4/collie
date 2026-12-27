import "service.flex";
import "models.flex";
import "../flexscript/libs/unicode/utf8.flex";

global wr_poll=0;
global wr_field=0;
global wr_reply=0;
global wr_reply_frame=0;
global wr_close=0;
global wr_local=0;
global wr_loop=0;
global wr_origins=0;
global wr_files=0;
global wr_wait=0;
global wr_waiting=0;
global wr_screen_wait=0;
global wr_screen_waiting=0;
global wr_check=0;

fn wr_asset(root,path,mime,name){
    let data=h_read(h_join(root,name));let size=h_file_size;
    h_assert(data && size>0,h_cat("Missing web asset: ",name));
    let a=h_take(32);store64(a,path);store64(a+8,mime);store64(a+16,data);store64(a+24,size);h_add(wr_files,a);
}
fn wr_init(home,port,origins){
    let lib=ffi_open(h_join(home,"web-http.so"));h_assert(lib,"Install libmicrohttpd and build the web application");
    wr_poll=ffi_symbol(lib,"web_next");wr_field=ffi_symbol(lib,"web_field");wr_reply=ffi_symbol(lib,"web_answer");
    wr_reply_frame=ffi_symbol(lib,"web_answer_frame");
    wr_close=ffi_symbol(lib,"web_close");let start=ffi_symbol(lib,"web_listen");
    h_assert(start && wr_poll && wr_field && wr_reply && wr_reply_frame && wr_close,"Wrong HTTP adapter version");
    wr_local=h_cat("localhost:",h_int(port));wr_loop=h_cat("127.0.0.1:",h_int(port));wr_origins=origins;
    wm_init();wr_wait=h_zero(h_take(20*24),20*24);wr_screen_wait=h_zero(h_take(12*24),12*24);wr_files=h_vec();
    let root=h_join(home,"web");
    wr_asset(root,"/","text/html; charset=utf-8","index.html");
    wr_asset(root,"/app.js","text/javascript; charset=utf-8","app.js");
    wr_asset(root,"/client.js","text/javascript; charset=utf-8","client.js");
    wr_asset(root,"/format.js","text/javascript; charset=utf-8","format.js");
    wr_asset(root,"/app.css","text/css; charset=utf-8","app.css");
    wr_asset(root,"/collie.png","image/png","collie.png");wr_asset(root,"/lake.png","image/png","lake.png");
    h_assert(ffi_call_i32(start,port,0,0,0,0,0),"Cannot listen on the loopback port. Check whether it is in use.");
}
fn wr_get(req,name){return ffi_call(wr_field,req,name,0,0,0,0);}
fn wr_send(req,status,mime,body,length){
    ffi_call(wr_reply,req,status,mime,body,length,0);return 0;
}
fn wr_send_frame(req,status,mime,body,length,frame){
    ffi_call(wr_reply_frame,req,status,mime,body,length,frame);return 0;
}
fn wr_json(req,status,object){
    let text=j_dump(object);return wr_send(req,status,"application/json; charset=utf-8",text,h_len(text));
}
fn wr_fail(req,status,message){return wr_json(req,status,sh_s(j_object(),"error",message));}
fn wr_origin_for(host){
    if h_equal(host,wr_local) || h_equal(host,wr_loop){return h_cat("http://",host);}
    let i=0;while i<h_count(wr_origins){
        let origin=h_at(wr_origins,i);if h_equal(host,origin+8){return origin;}
        i=i+1;
    }
    return 0;
}
fn wr_input(req){return wr_decode(wr_get(req,":body"));}
fn wr_decode(raw){
    let n=h_len(raw);let i=0;
    while i<n{let ch=unicode_utf8_read(raw,n,i);if ch<0{return 0;}i=i+(ch&7);}
    let input=sj_parse(raw);if !input || j_kind(input)!=4{return 0;}return input;
}
fn wr_wait_for_change(req){
    let i=0;
    while i<20{
        let slot=wr_wait+i*24;
        if !load64(slot){
            store64(slot,req);store64(slot+8,wb_rev);store64(slot+16,net_now()+15000);wr_waiting=wr_waiting+1;return 0;
        }
        i=i+1;
    }
    return wr_fail(req,429,"Too many browser tabs. Close a tab to reconnect.");
}
fn wr_wait_screen(req,wanted){
    let i=0;
    while i<12{
        let slot=wr_screen_wait+i*24;
        if !load64(slot){
            store64(slot,req);store64(slot+8,wanted);store64(slot+16,net_now()+5000);wr_screen_waiting=wr_screen_waiting+1;return 0;
        }
        i=i+1;
    }
    return wr_fail(req,429,"Too many browser streams. Close a tab to reconnect.");
}
fn wr_flush(closing){
    wm_flush(closing);
    if !wr_waiting && !wr_screen_waiting{return 0;}
    let now=net_now();let check=now>=wr_check;
    if check{wr_check=now+1200;}
    let i=0;
    while wr_waiting && i<20{
        let slot=wr_wait+i*24;let req=load64(slot);i=i+1;
        if req{
            let changed=load64(slot+8)!=wb_rev;let due=now>=load64(slot+16);
            if closing || changed || due || check{
                let mark=h_mark();let done=1;
                if closing{wr_fail(req,503,"The web service is stopping.");}
                else if !web_authorized(wr_get(req,"Authorization"),0){wr_fail(req,401,"Pair this browser to continue.");}
                else if changed && wb_seen && !wb_loading{wr_json(req,200,wb_snapshot(wr_input(req)));}
                else if due && (!wb_seen || wb_loading){wr_fail(req,503,"Opening conversation.");}
                else if due{wr_json(req,200,sh_b(j_object(),"unchanged",1));}
                else{done=0;}
                h_reset(mark);
                if done{store64(slot,0);wr_waiting=wr_waiting-1;}
            }
        }
    }
    if wr_screen_waiting{
        wb_screen_pump();
        i=0;
        while i<12{
            let slot=wr_screen_wait+i*24;let req=load64(slot);i=i+1;
            if req{
                let mark=h_mark();let done=1;
                if closing{wr_fail(req,503,"The web service is stopping.");}
                else if check && !web_authorized(wr_get(req,"Authorization"),0){wr_fail(req,401,"Pair this browser to continue.");}
                else if !wb_seen || wb_loading || !cj_int(wb_view,"box_running"){wr_send(req,204,"","",0);}
                else if wb_jpeg && wb_frame_seq>load64(slot+8){wr_send_frame(req,200,"image/jpeg",image_blob_data(wb_jpeg),image_blob_size(wb_jpeg),wb_frame_seq);}
                else if now>=load64(slot+16){wr_send(req,204,"","",0);}
                else{done=0;}
                h_reset(mark);
                if done{store64(slot,0);wr_screen_waiting=wr_screen_waiting-1;}
            }
        }
    }
    return 0;
}
fn wr_route(req){
    let path=wr_get(req,":path");let method=wr_get(req,":method");
    let origin=wr_origin_for(wr_get(req,"Host"));
    if !origin{return wr_fail(req,403,"Unknown web address.");}
    if h_equal(method,"GET") || h_equal(method,"HEAD"){
        let i=0;while i<h_count(wr_files){
            let a=h_at(wr_files,i);
            if h_equal(path,load64(a)){return wr_send(req,200,load64(a+8),load64(a+16),load64(a+24));}
            i=i+1;
        }
        return wr_fail(req,404,"Not found.");
    }
    if !h_equal(method,"POST"){return wr_fail(req,405,"Method not supported.");}
    if h_starts(path,"/api/models/"){return wm_route(req,path);}
    let site=wr_get(req,"Sec-Fetch-Site");
    if !h_equal(wr_get(req,"Origin"),origin) || (h_len(site) && !h_equal(site,"same-origin")) ||
        !h_equal(wr_get(req,"Content-Type"),"application/json") || !h_equal(wr_get(req,"X-Collie"),"1"){
        return wr_fail(req,403,"Open Collie at its configured address.");
    }
    if h_equal(path,"/api/pair"){
        if h_len(wr_get(req,":body"))>128{return wr_fail(req,400,"Invalid code.");}
        let now=net_now();
        if web_last_try && now-web_last_try<750{return wr_fail(req,429,"Wait a moment before trying again.");}
        web_last_try=now;
        let input=wr_input(req);let token=web_pair(cj_text(input,"code"),cj_int(input,"remember")==1);
        if !token{return wr_fail(req,401,"Code invalid or expired. Get a fresh code on the computer.");}
        return wr_json(req,200,sh_s(j_object(),"token",token));
    }
    let logout=h_equal(path,"/api/logout");
    if !web_authorized(wr_get(req,"Authorization"),logout){return wr_fail(req,401,"Pair this browser to continue.");}
    if logout{return wr_json(req,200,j_object());}
    let input=wr_input(req);
    if !input{return wr_fail(req,400,"Invalid request.");}
    if h_equal(path,"/api/sync"){
        if !wb_seen || wb_loading || (h_equal(cj_text(input,"run"),wb_run) && cj_int(input,"revision")==wb_rev){
            return wr_wait_for_change(req);
        }
        return wr_json(req,200,wb_snapshot(input));
    }
    if h_equal(path,"/api/screen"){
        if !wb_seen || wb_loading || !cj_int(wb_view,"box_running") ||
           !h_equal(cj_text(input,"run"),wb_run) || !h_equal(cj_text(input,"session"),cj_text(wb_view,"session_id")){
            return wr_send(req,204,"","",0);
        }
        wb_screen_pump();
        let wanted=cj_int(input,"frame");
        if wb_jpeg && wb_frame_seq>wanted{
            return wr_send_frame(req,200,"image/jpeg",image_blob_data(wb_jpeg),image_blob_size(wb_jpeg),wb_frame_seq);
        }
        return wr_wait_screen(req,wanted);
    }
    if h_equal(path,"/api/screen-input"){
        se=0;let command=wb_screen_input(input);
        if !command{return wr_fail(req,wb_input_status,se);}
        if !wb_screen_send(command){return wr_fail(req,503,"The host is busy.");}
        return wr_json(req,202,j_object());
    }
    if h_equal(path,"/api/command"){
        se=0;let command=wb_command(input);
        if !command{return wr_fail(req,409,se);}
        if !wb_write(command){return wr_fail(req,503,"The host is busy.");}
        return wr_json(req,202,sh_n(j_object(),"edit",wb_edit));
    }
    return wr_fail(req,404,"Not found.");
}
fn wr_loop_once(){
    let delay=250;if wr_screen_waiting && cj_int(wb_view,"box_running"){delay=30;}
    let outgoing=-1;if wb_txlen{outgoing=cl_socket;}
    let i=0;while i<16{
        let req=ffi_call(wr_poll,delay,cl_socket,outgoing,-1,0,0);delay=0;i=i+1;
        if req<0{return 0;}if !req{return 1;}
        let mark=h_mark();wr_route(req);h_reset(mark);
    }
    return 1;
}
