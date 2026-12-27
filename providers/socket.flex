// Linux Codex transport. One exchange at a time, polled by either the native
// desktop scheduler or the isolated CLI provider. Never put secrets in tasks.
import "transport.flex";
import "../flexscript/libs/http.flex";
import "../lib/websocket/handshake.flex";

global cws_error=0;
global cws_chunk_eof=0;
// Diagnostics contain neither HTTP fields nor model input or event content.
fn cws_trace(stage){
    if h_equal(h_getenv("COLLIE_TRACE_TRANSPORT"),"1"){h_print(2,h_cat3("Codex transport: ",stage,"\n"));}
    return 0;
}
// Owned memory survives desktop state compaction and CLI per-event arena resets.
// 0 TLS request, 8 codec, 16 phase, 24 deadline, 32 offset, 40 total bytes,
// 48 idle since, 56 pending POST body, 64 its size, 72 upgrade size,
// 80 read timeout, 88 absolute deadline. 128 key, 256 upgrade, 16640 input,
// 33024 connection identity. Phases 1..3 are pre-send, 4 sends, 5 reads,
// 6 returns a pong, 0 is idle. No fallback is possible after phase 3.
fn cws_fail(message){cws_error=message;return -1;}
fn cws_body(s){return load64(s+56);}
fn cws_data(s){return websocket_data(load64(s+8));}
fn cws_forget_body(s){
    if cws_body(s){syscall(11,cws_body(s),load64(s+64)+1,0,0,0,0);store64(s+56,0);}
    return 0;
}
fn cws_close(s){
    if s<=0{return 0;}
    let r=load64(s);let w=load64(s+8);
    if !load64(s+16) && r && w && load64(r+16) && websocket_frame(w,8,0,0){
        hc_ssl(r,1,websocket_output(w),websocket_output_size(w));
    }
    http_client_free(r);websocket_free(w);cws_forget_body(s);
    syscall(11,s,41472,0,0,0,0);return 0;
}
fn cws_headers(transport){
    let out=h_buffer();let fields=j_value(j_need(transport,"websocket_headers"));let i=0;
    while i<h_count(fields){
        let pair=h_at(fields,i);h_text(out,load64(pair));h_text(out,": ");
        h_text(out,j_value(load64(pair+8)));h_text(out,"\r\n");i=i+1;
    }
    return h_data(out);
}
fn cws_connect(transport,headers){
    let opts=http_client_options();if !opts{return 0;}
    store64(opts,j_n(transport,"connect_timeout_ms"));store64(opts+8,0);store64(opts+24,1);
    let ca=h_getenv("SSL_CERT_FILE");if !ca{ca=h_getenv("CURL_CA_BUNDLE");}if ca{store64(opts+32,ca);}
    // Use the pinned SDK's asynchronous resolver and verified TLS stages.
    // Stop at state 4 (ready to write), before its HTTP request is sent.
    let r=http_client_start("GET",j_s(transport,"url"),"",0,0,opts);
    http_client_options_free(opts);if !r{return 0;}
    let s=alloc(41472);if s<=0{http_client_free(r);return 0;}
    store64(s,r);store64(s+16,1);store64(s+24,load64(r+32));store64(s+80,j_n(transport,"read_timeout_ms"));
    if !websocket_client_key(s+128){return cws_close(s);}
    let n=websocket_client_request(load64(r+112),load64(r+120),s+128,headers,s+256,16384);
    if n<=0{return cws_close(s);}
    store64(s+72,n);h_copy(s+33024,headers,h_len(headers)+1);
    let w=websocket_new(0,8388608);if !w{return cws_close(s);}store64(s+8,w);
    return s;
}
fn cws_create(s,body){
    let payload=h_cat("{\"type\":\"response.create\",",body+1);
    if !websocket_frame(load64(s+8),1,payload,h_len(payload)){return cws_fail("Cannot frame Codex request.");}
    if load64(s+16){cws_trace("WebSocket opened");}else{cws_trace("WebSocket reused");}
    cws_forget_body(s);store64(s+16,4);store64(s+32,0);store64(s+40,0);
    store64(s+24,net_now()+30000);store64(s+88,net_now()+240000);return 0;
}
fn cws_reusable(s,transport,headers){
    if !s || load64(s+16) || net_now()-load64(s+48)>=45000 || !h_equal(headers,s+33024){return 0;}
    // An unsolicited frame or EOF between independent requests retires the socket.
    let r=load64(s);let w=load64(s+8);
    return h_equal(http_client_url(r),j_s(transport,"url")) && !load64(w+24) && !hc_ready(r,load64(r+8),1);
}
// Takes ownership of previous. 0 permits HTTPS, -1 is a terminal error.
fn cws_begin(previous,transport,body){
    cws_error=0;let n=h_len(body);
    if n<3 || load8(body)!=123 || n+25>8388608{
        cws_close(previous);return cws_fail("Invalid model request or request exceeds 8 MiB.");
    }
    let headers=cws_headers(transport);
    if cws_reusable(previous,transport,headers){
        if cws_create(previous,body)<0{cws_close(previous);return -1;}
        return previous;
    }
    cws_close(previous);let s=cws_connect(transport,headers);if !s{return 0;}
    let copy=alloc(n+1);if copy<=0{return cws_close(s);}
    h_copy(copy,body,n+1);store64(s+56,copy);store64(s+64,n);return s;
}
fn cws_complete(s){store64(s+16,0);store64(s+48,net_now());return 0;}
// Only the isolated CLI worker waits. Drain already buffered frames and
// continue large writes without sleeping between TLS records.
fn cws_wait(s){
    if load64(s+16)==1{return h_sleep(1);}
    let r=load64(s);let events=load64(r+376);
    if events{
        let p=s+112;store64(p,(load64(r+8)&0xffffffff)|(events<<32));
        syscall(7,p,1,250,0,0,0);
    }
    return 0;
}
fn cws_error_body(data,end,at,chunked){
    cws_chunk_eof=0;
    if !chunked{return h_slice(data+end,at-end);}
    let out=h_buffer();let p=end;let more=1;
    while p<at && more{
        let size=0;let digits=0;let bad=0;
        while p<at && !bad && load8(data+p)!=13 && load8(data+p)!=10 && load8(data+p)!=59{
            let c=load8(data+p);let v=-1;
            if c>=48 && c<=57{v=c-48;}
            else if c>=65 && c<=70{v=c-55;}
            else if c>=97 && c<=102{v=c-87;}
            if v<0 || size>16384{bad=1;}else{size=size*16+v;digits=digits+1;p=p+1;}
        }
        if bad || !digits{more=0;}
        else{
            while p<at && load8(data+p)!=10{p=p+1;}
            if p>=at{more=0;}
            else{
                p=p+1;
                if !size{cws_chunk_eof=1;more=0;}
                else{
                    let take=at-p;if take>size{take=size;}
                    h_append(out,data+p,take);p=p+take;
                    if take<size{more=0;}
                    else{
                        if p<at && load8(data+p)==13{p=p+1;}
                        if p<at && load8(data+p)==10{p=p+1;}
                    }
                }
            }
        }
    }
    return h_data(out);
}
fn cws_429(data,end,at,eof){
    let head=h_slice(data,end);let p=0;let has_len=0;let length=-1;let chunked=0;
    while p<end && load8(head+p)!=10{p=p+1;}
    if p<end{p=p+1;}
    while p<end{
        let start=p;while p<end && load8(head+p)!=10{p=p+1;}
        let stop=p;if stop>start && load8(head+stop-1)==13{stop=stop-1;}
        if stop>start{
            let colon=start;while colon<stop && load8(head+colon)!=58{colon=colon+1;}
            if colon>start && colon<stop{
                let name=h_slice(head+start,colon-start);
                let vs=colon+1;while vs<stop && (load8(head+vs)==32 || load8(head+vs)==9){vs=vs+1;}
                let ve=stop;while ve>vs && (load8(head+ve-1)==32 || load8(head+ve-1)==9){ve=ve-1;}
                let val=h_slice(head+vs,ve-vs);
                if hc_equal(name,"content-length"){has_len=1;length=hc_decimal(val);}
                else if hc_equal(name,"transfer-encoding") && hc_equal(val,"chunked"){chunked=1;}
            }
        }
        p=p+1;
    }
    let body_len=at-end;
    if !eof && at<16384{
        if has_len && length==0{return cws_fail(co_http_error(429,""));}
        if has_len && length>0 && end+length<=16384 && body_len<length{return 0;}
        if !has_len && chunked{
            let body=cws_error_body(data,end,at,1);
            if !cws_chunk_eof{
                let parsed=0;if h_len(body){parsed=sj_parse(body);}
                if !parsed || j_kind(parsed)!=4{return 0;}
            }
            return cws_fail(co_http_error(429,body));
        }
        if !has_len && !chunked{
            if body_len==0{return 0;}
            let parsed=sj_parse(h_slice(data+end,body_len));
            if !parsed || j_kind(parsed)!=4{return 0;}
        }
    }
    let body="";
    if chunked{body=cws_error_body(data,end,at,1);}
    else{
        let take=body_len;if has_len && length>=0 && take>length{take=length;}
        if take>0{body=h_slice(data+end,take);}
    }
    return cws_fail(co_http_error(429,body));
}
fn cws_upgrade(s){
    let r=load64(s);let at=load64(s+32);let data=s+16640;
    if at>=16384{
        let end=websocket_header_size(data,at);
        if end>0{
            let head=h_slice(data,end);
            if h_starts(head,"HTTP/1.1 429 ") || h_starts(head,"HTTP/1.0 429 "){return cws_429(data,end,at,1);}
        }
        return cws_fail("Invalid Codex WebSocket upgrade headers.");
    }
    let n=hc_ssl(r,2,data+at,16384-at);
    if n==-2{return 0;}
    if n<=0{
        let end=websocket_header_size(data,at);
        if end>0{
            let head=h_slice(data,end);
            if h_starts(head,"HTTP/1.1 429 ") || h_starts(head,"HTTP/1.0 429 "){return cws_429(data,end,at,1);}
        }
        return -2;
    }
    at=at+n;store64(s+32,at);
    let end=websocket_header_size(data,at);if !end{return 0;}
    if end<0{return cws_fail("Invalid Codex WebSocket upgrade headers.");}
    let head=h_slice(data,end);
    if h_starts(head,"HTTP/1.1 401 ") || h_starts(head,"HTTP/1.0 401 "){return cws_fail(co_http_status(401));}
    if h_starts(head,"HTTP/1.1 429 ") || h_starts(head,"HTTP/1.0 429 "){return cws_429(data,end,at,0);}
    if !h_starts(head,"HTTP/1.1 101"){return -2;}
    if websocket_client_verify(data,at,s+128)!=end || end!=at{
        return cws_fail("Invalid Codex WebSocket upgrade.");
    }
    return cws_create(s,cws_body(s));
}
fn cws_send(s,phase){
    let r=load64(s);let w=load64(s+8);let p=websocket_output(w);let size=websocket_output_size(w);
    if phase==2{p=s+256;size=load64(s+72);}
    let at=load64(s+32);let n=size-at;if n>16384{n=16384;}
    let sent=hc_ssl(r,1,p+at,n);
    if sent==-2{return 0;}
    if sent<=0{if phase==2{return -2;}return cws_fail("Cannot send Codex WebSocket request.");}
    at=at+sent;store64(s+32,at);
    if at==size{
        store64(s+32,0);
        if phase==2{store64(s+16,3);}
        else{store64(s+16,5);if phase==4{store64(s+24,net_now()+load64(s+80));}}
    }
    return 0;
}
fn cws_read(s){
    let r=load64(s);let w=load64(s+8);let op=websocket_next(w);
    if !op{
        let capacity=websocket_input_capacity(w);if capacity>16384{capacity=16384;}
        let n=hc_ssl(r,2,s+16640,capacity);
        if n==-2{return 0;}if n<=0{return cws_fail("Codex WebSocket disconnected before the response completed.");}
        if websocket_feed(w,s+16640,n)!=n{return cws_fail("Invalid Codex WebSocket frame.");}
        op=websocket_next(w);if !op{return 0;}
    }
    if op==9{
        if !websocket_frame(w,10,websocket_data(w),websocket_size(w)){return cws_fail("Cannot answer WebSocket ping.");}
        store64(s+16,6);store64(s+32,0);return 0;
    }
    if op==10{return 0;}
    if op==8{return cws_fail("Codex WebSocket closed before the response completed.");}
    if op!=1 || !websocket_size(w) || h_len(websocket_data(w))!=websocket_size(w){return cws_fail("Invalid Codex WebSocket event.");}
    let total=load64(s+40)+websocket_size(w);if total>8388608{return cws_fail("Codex WebSocket stream exceeds 8 MiB.");}
    store64(s+40,total);store64(s+24,net_now()+load64(s+80));return 1;
}
// Phases 1 to 4 cover connecting, upgrading and writing response.create.
fn cws_pending_create(s){return s && load64(s+16)>0 && load64(s+16)<=4;}
// One nonblocking quantum. 1 = complete text event, 0 = pending,
// -1 = terminal error, -2 = refused upgrade before sending response.create.
fn cws_step(s){
    let r=load64(s);let phase=load64(s+16);let now=net_now();
    if now>=load64(s+24) || (phase>=4 && now>=load64(s+88)){
        if phase<=3{return -2;}return cws_fail("Codex WebSocket response timed out.");
    }
    if phase==1{
        if http_client_step(r)<0{return -2;}
        if load64(r)==4{
            if !load64(r+16){return cws_fail("Codex requires verified TLS.");}
            store64(s+16,2);
        }
        return 0;
    }
    if !hc_ready(r,load64(r+8),load64(r+376)){return 0;}
    if phase==3{return cws_upgrade(s);}
    if phase==5{return cws_read(s);}
    return cws_send(s,phase);
}
