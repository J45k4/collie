// Optional experiment. See docs/codex-latency.md for the SDK overlay.
// Replay and live have independent requests. Only the synthetic chat probe
// chains responses. One request in flight, no retries or silent fallback.
import "../lib/phone-benchmark-task.flex";
import "websocket";

global latency_socket=0;
global latency_count=0;
global latency_use_ws=0;

fn latency_tls(){
    let ca=h_getenv("SSL_CERT_FILE");if !ca{ca=h_getenv("CURL_CA_BUNDLE");}
    let tls=websocket_tls_options(ca,0,0);h_assert(tls,"TLS options unavailable");return tls;
}
fn latency_connect(){
    h_assert(!latency_socket,"Already connected");
    let headers=sh_without(j_need(bench_transport,"headers"),"Content-Type");
    headers=sh_without(headers,"Accept");
    sh_s(headers,"OpenAI-Beta","responses_websockets=2026-02-06");
    let fields=cn_headers(headers);h_assert(fields,"Bad WebSocket headers");
    let tls=latency_tls();let start=net_now();
    latency_socket=websocket_connect("chatgpt.com","443","/backend-api/codex/responses",fields,10000,2097152,tls);
    let elapsed=net_now()-start;websocket_tls_options_free(tls);
    h_assert(latency_socket,"Verified Codex WebSocket connection failed");
    ce_write(1,sh_n(sh_s(ce_event("connected"),"transport","websocket"),"setup_ms",elapsed));return 1;
}
fn latency_close(){
    if !latency_socket{return 0;}
    let status=h_take(2);store8(status,3);store8(status+1,232);
    if websocket_stream_send(latency_socket,8,status,2,1000){websocket_stream_receive(latency_socket,1000);}
    websocket_free(latency_socket);latency_socket=0;return 0;
}
fn latency_stop(log,reason){
    sh_s(log,"failure",reason);ce_write(1,log);
    websocket_free(latency_socket);latency_socket=0;h_die("WebSocket trial stopped without retrying the request");return 0;
}
fn latency_request(body,previous){
    let stored=cj_get(body,"store");let stream=cj_get(body,"stream");
    h_assert(!cj_get(body,"type") && !cj_get(body,"previous_response_id") &&
        stored && j_kind(stored)==5 && !j_value(stored) && stream && j_kind(stream)==5 && j_value(stream),
        "Expected an independent, unstored streaming request");
    let request=sh_merge(sh_s(j_object(),"type","response.create"),body);
    if previous{sh_s(request,"previous_response_id",previous);}
    return request;
}
// Compare with a single HTTP/1.1 TLS connection. Use only in saved
// screenshot replay, never to drive a device. No reconnect on error.
// Use the same verified TLS handshake and trust roots as the WSS adapter.
fn latency_http_connect(){
    h_assert(!http_session,"HTTPS session already open");
    let tls=latency_tls();let start=net_now();
    http_session=ws_tls_connect("chatgpt.com","443",10000,tls);
    let elapsed=net_now()-start;websocket_tls_options_free(tls);
    h_assert(http_session,"Verified HTTPS connection failed");
    http_buffer=h_take(8192);co_line=h_take(8193);http_start=0;http_end=0;
    ce_write(1,sh_n(sh_s(ce_event("connected"),"transport","keepalive"),"setup_ms",elapsed));
    return 1;
}
fn latency_http(body,log){
    let payload=j_dump(body);let size=h_len(payload);let state=j_object();
    sh_s(log,"transport","keepalive");sh_s(log,"model",j_s(body,"model"));sh_n(log,"bytes",size);
    let fields=cn_headers(j_need(bench_transport,"headers"));h_assert(fields,"Bad HTTPS headers");
    let out=h_buffer();
    h_text(out,"POST /backend-api/codex/responses HTTP/1.1\r\nHost: chatgpt.com\r\n");
    h_text(out,fields);h_text(out,"Accept-Encoding: identity\r\nConnection: keep-alive\r\n");
    h_text(out,h_cat3("Content-Length: ",h_int(size),"\r\n\r\n"));h_text(out,payload);
    let start=net_now();
    // Flexscript TLS uses an absolute deadline for blocking reads and writes.
    store64(http_session+24,start+25000);
    h_assert(http_write(http_session,h_data(out),h_size(out)),"HTTPS keep-alive write failed");
    latency_http_read(state,log,start);
    return bench_answer(state,body,log,start);
}
fn latency_http_read(state,log,start){
    let bytes=h_take(2097153);let n=0;
    h_assert(co_headers() && co_remaining>=0,"Expected a length-delimited or chunked SSE response");
    while !co_body_eof && !co_problem{
        let byte=co_body_byte();
        if byte>=0{
            h_assert(byte && n<2097152,"Invalid or oversized SSE body");
            store8(bytes+n,byte);n=n+1;
            if byte==10{
                h_assert(bench_lines(state,bytes,n,net_now()-start,log,0),"Invalid SSE event");
            }
        }
    }
    // co_body_byte stops at the zero chunk. Consume the final empty trailer
    // section before reusing the socket. Reject trailers or unread bytes.
    h_assert(!co_problem && (!co_chunked || http_line(co_line,8192)==0) &&
        http_start==http_end && net_now()<=start+25000,"Incomplete or unexpected HTTPS framing");
    h_assert(bench_lines(state,bytes,n,net_now()-start,log,1),"Invalid final SSE event");
    return 1;
}
fn bench_call(body,log){
    if !latency_use_ws && http_session{return latency_http(body,log);}
    if !latency_use_ws{return bench_http(body,log);}
    return latency_ws(body,log,j_object(),0);
}
fn latency_ws(body,log,state,previous){
    if !latency_socket{latency_connect();}
    let payload=j_dump(latency_request(body,previous));let size=h_len(payload);
    latency_count=latency_count+1;sh_n(log,"ws_request",latency_count);
    sh_s(log,"transport","websocket");sh_s(log,"model",j_s(body,"model"));sh_n(log,"bytes",size);
    let start=net_now();let deadline=start+25000;
    if !websocket_stream_send(latency_socket,1,payload,size,5000){return latency_stop(log,"send");}
    let bytes=0;let count=0;
    while !cj_get(state,"reply"){
        bench_keepalive();let remaining=deadline-net_now();
        if remaining<=0{return latency_stop(log,"deadline");}
        let op=websocket_stream_receive(latency_socket,remaining);let now=net_now();
        if op==8{sh_n(log,"close_code",websocket_close_code(latency_socket));return latency_stop(log,"closed");}
        if op!=1 && op!=9 && op!=10{return latency_stop(log,"unexpected_frame_or_disconnect");}
        let n=websocket_size(latency_socket);bytes=bytes+n;count=count+1;
        if bytes>2097152 || count>1024 || now>deadline{return latency_stop(log,"response_limit");}
        if op==1{
            let data=websocket_data(latency_socket);
            if h_len(data)!=n{return latency_stop(log,"invalid_frame");}
            let event=sj_parse(data);
            if !bench_feed(state,event,now-start,log){
                let code=cj_text(cj_get(event,"error"),"code");
                if sh_valid(code,72){sh_s(log,"error_code",code);}
                return latency_stop(log,"invalid_or_failed_event");
            }
        }
    }
    return bench_answer(state,body,log,start);
}
// Check the normal Collie Astra request shape separately from the independent
// decision benchmark. No app data, tool execution, or second copy of the tag.
fn latency_chat(text){
    let messages=j_array();j_push(messages,sh_s(sh_s(j_object(),"role","user"),"content",text));
    return co_request(messages,bench_start);
}
fn latency_continue(){
    bench_login();latency_connect();
    let tag=h_slice(sh_id(),12);
    let request=latency_chat(h_cat3("Remember this temporary test tag for my next message: ",tag,
        ". Reply with exactly {\"ready\":true} and no other text. Do not use any tools."));
    let first=ce_event("chat");let state=j_object();
    let answer=latency_ws(request,first,state,0);
    let flag=cj_get(answer,"ready");
    let ok=flag && j_kind(flag)==5 && j_value(flag) && j_count(answer)==1;
    sh_b(first,"correct",ok);ce_write(1,first);
    if !ok{latency_close();return 1;}
    let next=latency_chat("What was my temporary test tag? Return only a JSON object with the string key tag and its exact value. Do not use any tools.");
    h_assert(!h_has(j_dump(next),tag),"Test tag leaked into follow-up request");
    let follow=ce_event("continuation");
    let result=latency_ws(next,follow,j_object(),j_s(state,"id"));
    ok=h_equal(cj_text(result,"tag"),tag) && j_count(result)==1;
    sh_b(follow,"correct",ok);ce_write(1,follow);
    latency_close();return !ok;
}
fn latency_replay(dir,rounds,reuse){
    let frames=j_array();let expected=bench_fixture(dir,frames);
    bench_login();latency_connect();if reuse{latency_http_connect();}
    let mark=h_mark();let misses=0;let t=0;
    while t<rounds*12{
        h_reset(mark);
        let stage=(t/2)%6+1;let round=t/12+1;
        latency_use_ws=(t+t/2+t/12)%2;
        let current=j_array();j_push(current,j_at(frames,stage-1));
        let event=sh_n(ce_event("paired"),"round",round);sh_n(event,"order",t%2+1);
        let answer=bench_decide(1,stage,current,event,0);
        let ok=bench_action(answer)==stage;
        if stage==5{ok=ok && cj_int(answer,"rank")==1;}
        if stage==6{ok=ok && cj_int(answer,"rank")==expected;}
        if !ok{misses=misses+1;}sh_b(event,"correct",ok);
        ce_write(1,event);t=t+1;
    }
    h_reset(mark);latency_close();if reuse{tls_close(http_session);http_session=0;}
    return misses!=0;
}
// Feed the last chunk and trailer through the same HTTP reader as the
// live server. The first chunk cuts across an SSE field name.
fn latency_http_check(){
    let data="data: {\"type\":\"response.created\",\"response\":{\"id\":\"a\"}}\n\ndata: {\"type\":\"response.completed\",\"response\":{\"id\":\"a\",\"status\":\"completed\"}}\n\n";
    let size=h_take(1);store8(size,h_len(data)-2);
    let framed=h_cat3("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n2\r\nda\r\n",h_hex(size,1),"\r\n");
    http_buffer=h_cat3(framed,data+2,"\r\n0\r\n\r\n");http_start=0;http_end=h_len(http_buffer);
    co_line=h_take(8193);
    let state=j_object();
    latency_http_read(state,j_object(),net_now());
    h_assert(cj_get(state,"reply") && http_start==http_end,"Unconsumed HTTPS bytes");
    http_buffer=0;http_start=0;http_end=0;return 1;
}
// No login or network needed. Exercise real client masking and split reads,
// then make sure only the matching terminal response can supply an action.
fn latency_frame(from,to,text){
    h_assert(websocket_frame(from,1,text,h_len(text)),"Cannot frame test event");
    let bytes=websocket_output(from);let size=websocket_output_size(from);
    h_assert(websocket_feed(to,bytes,1)==1 && !websocket_next(to),"Accepted partial frame");
    h_assert(websocket_feed(to,bytes+1,size-1)==size-1 && websocket_next(to)==1 &&
        websocket_size(to)==h_len(text) && h_equal(websocket_data(to),text),"Frame did not round-trip");
    return sj_parse(websocket_data(to));
}
fn latency_check(){
    let body=bench_request(1,bench_prompt(),bench_history(1),j_array());
    let original=j_dump(body);
    let client=websocket_new(0,8192);let server=websocket_new(1,8192);
    h_assert(client && server,"WebSocket codec unavailable");
    let req=latency_frame(client,server,j_dump(latency_request(body,0)));
    h_assert(h_equal(j_s(req,"type"),"response.create") && !cj_get(req,"previous_response_id") &&
        h_equal(j_dump(sh_without(req,"type")),original),"Changed the independent request");
    let next=latency_request(body,"parent");
    h_assert(h_equal(j_s(next,"previous_response_id"),"parent") && h_equal(j_dump(body),original),"Mutated request");
    let created=latency_frame(server,client,"{\"type\":\"response.created\",\"response\":{\"id\":\"a\"}}");
    let delta=latency_frame(server,client,"{\"type\":\"response.output_text.delta\",\"delta\":\"x\"}");
    let done=latency_frame(server,client,"{\"type\":\"response.completed\",\"response\":{\"id\":\"a\",\"status\":\"completed\"}}");
    let log=j_object();let state=j_object();
    h_assert(!bench_feed(state,done,1,log) && !bench_feed(state,delta,2,log),"Unsolicited output");
    h_assert(bench_feed(state,created,3,log) && !bench_feed(state,created,4,log),"Duplicate creation");
    h_assert(bench_feed(state,delta,5,log) && bench_feed(state,delta,6,log) &&
        cj_int(log,"first_text_ms")==5 && !cj_get(state,"reply"),"Partial reply or wrong first text time");
    h_assert(!bench_feed(state,sj_parse("{\"type\":\"response.completed\",\"response\":{\"id\":\"b\",\"status\":\"completed\"}}"),7,log),"Crossed responses");
    h_assert(!bench_feed(state,sh_s(j_object(),"type","response.incomplete"),8,log) &&
        !bench_feed(state,sh_s(j_object(),"type","error"),9,log) &&
        !bench_feed(state,sh_s(j_object(),"type","response.failed"),10,log),"Failed request accepted");
    h_assert(bench_feed(state,done,11,log) && !bench_feed(state,done,12,log) &&
        !bench_feed(state,delta,13,log) && cj_int(log,"completed_ms")==11,"Wrong completion");
    h_assert(!bench_message(cj_get(state,"reply")) && !h_has(j_dump(log),"\"id\""),"Empty output or logged response ID");
    websocket_free(client);websocket_free(server);latency_http_check();
    h_print(1,"Codex latency checks passed\n");return 0;
}
fn main(argc,argv){
    h_environment(argc,argv);
    if argc==2 && h_equal(load64(argv+8),"check"){return latency_check();}
    if argc==2 && h_equal(load64(argv+8),"continuation"){return latency_continue();}
    if argc==4 && (h_equal(load64(argv+8),"replay") || h_equal(load64(argv+8),"reuse")){
        let rounds=h_number(load64(argv+24));h_assert(rounds>=1 && rounds<=6,"Use 1..6 rounds");
        return latency_replay(load64(argv+16),rounds,h_equal(load64(argv+8),"reuse"));
    }
    if (argc==6 || argc==7) && h_equal(load64(argv+8),"live"){
        let timing="fixed";if argc==7{timing=load64(argv+48);}
        let name=load64(argv+32);latency_use_ws=h_equal(name,"websocket");
        h_assert(latency_use_ws || h_equal(name,"https"),"Choose https or websocket");
        let status=bench_live(load64(argv+16),load64(argv+24),"terra",load64(argv+40),timing);
        latency_close();return status;
    }
    h_die("Usage: codex-latency check | continuation | replay|reuse FRAMES ROUNDS | live SERIAL PORT https|websocket OUT [fixed|model|adaptive]");return 2;
}
