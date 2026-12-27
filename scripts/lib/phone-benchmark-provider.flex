// Isolated benchmark client. Normal chats continue to use collie_model().
// Reuse Collie's login, provider settings and desktop HTTPS stack. No tools,
// conversation history, unvalidated replies or credentials in the event log.
import "../../providers/codex.flex";
import "../../desktop/host/network.flex";

global bench_transport=0;
global bench_start=0;

fn bench_login(){
    let auth=co_auth(co_auth_path());h_assert(auth,co_problem);
    bench_transport=co_transport(auth);bench_start=co_now();
    return 1;
}
fn bench_request(terra,instructions,goal,frames){
    let name=collie_model();if terra{name="gpt-6.1-terra";}
    let body=co_base_request(name);sh_s(body,"instructions",instructions);
    let parts=j_array();j_push(parts,sh_s(sh_s(j_object(),"type","input_text"),"text",goal));
    let i=0;while i<j_count(frames){
        let part=sh_s(j_object(),"type","input_image");
        sh_s(part,"detail","high");j_set(part,"image_url",j_at(frames,i));j_push(parts,part);i=i+1;
    }
    let item=sh_s(j_object(),"role","user");j_set(item,"content",parts);
    let input=j_array();j_push(input,item);j_set(body,"input",input);
    if terra{
        sh_s(j_need(body,"reasoning"),"effort","medium");sh_s(body,"service_tier","priority");
    }else{co_persistent(body,bench_start,co_now());}
    return body;
}
fn bench_attach(frames,buf,size){
    j_push(frames,j_string(h_cat("data:image/jpeg;base64,",sh_base64(buf,size))));return frames;
}
// Accept exactly one final assistant text. Never execute a tool call or a
// partial stream, even if a partial response happens to look like valid JSON.
fn bench_message(response){
    let parts=sh_array(response,"output");let found=0;let i=0;
    while i<j_count(parts){
        let item=j_at(parts,i);i=i+1;let kind=cj_text(item,"type");
        if !h_equal(kind,"reasoning"){
            if found || !h_equal(kind,"message") || !h_equal(cj_text(item,"role"),"assistant"){return 0;}
            let content=sh_array(item,"content");if j_count(content)!=1{return 0;}
            let part=j_at(content,0);if !h_equal(cj_text(part,"type"),"output_text"){return 0;}
            found=cj_text(part,"text");
        }
    }
    if !found || h_len(found)>256{return 0;}
    return sj_parse(found);
}
// Track one in-flight response. Both transports use the same event validation
// and clock. Keep request IDs in memory only, even when a check fails.
fn bench_feed(state,event,elapsed,log){
    let kind=cj_text(event,"type");let response=cj_get(event,"response");
    if !h_len(kind) || h_equal(kind,"error") || h_equal(kind,"response.failed") ||
        h_equal(kind,"response.incomplete") || h_equal(kind,"response.cancelled"){return 0;}
    if h_equal(kind,"response.created"){
        let id=cj_text(response,"id");if !h_len(id) || cj_get(state,"id"){return 0;}
        sh_s(state,"id",id);sh_n(log,"created_ms",elapsed);
    }
    if h_equal(kind,"response.output_text.delta") && h_len(cj_text(event,"delta")){
        if !cj_get(state,"id") || cj_get(state,"reply"){return 0;}
        if !cj_get(log,"first_text_ms"){sh_n(log,"first_text_ms",elapsed);}
    }
    if h_equal(kind,"response.completed"){
        if !cj_get(state,"id") || cj_get(state,"reply") ||
            !h_equal(cj_text(response,"id"),j_s(state,"id")) ||
            !h_equal(cj_text(response,"status"),"completed"){return 0;}
        j_set(state,"reply",response);sh_n(log,"completed_ms",elapsed);
    }
    return 1;
}
// HTTP chunks need not end on SSE line boundaries.
fn bench_lines(state,bytes,n,elapsed,log,final){
    let at=cj_int(state,"at");let start=cj_int(state,"start");
    while at<n || (final && start<n){
        if at==n || load8(bytes+at)==10{
            if at-start>=5 && h_bytes(bytes+start,"data:",5){
                let data=h_trim(h_slice(bytes+start+5,at-start-5));
                if !h_equal(data,"[DONE]") && !bench_feed(state,sj_parse(data),elapsed,log){return 0;}
            }
            start=at+1;
        }
        at=at+1;
    }
    sh_n(state,"at",at);sh_n(state,"start",start);return 1;
}
fn bench_answer(state,body,log,start){
    let reply=cj_get(state,"reply");
    if !reply{ce_write(1,log);h_die("Missing completed provider response");}
    let name=cj_text(reply,"model");let tier=cj_text(reply,"service_tier");
    if sh_valid(name,64){sh_s(log,"served",name);}
    if sh_valid(tier,32){sh_s(log,"tier",tier);}
    let usage=cj_get(reply,"usage");
    sh_n(log,"tokens",cj_int(usage,"output_tokens"));sh_n(log,"input_tokens",cj_int(usage,"input_tokens"));
    sh_n(log,"cached_tokens",cj_int(cj_get(usage,"input_tokens_details"),"cached_tokens"));
    if !h_equal(name,j_s(body,"model")){ce_write(1,log);h_die("Provider served a different model");}
    let answer=bench_message(reply);sh_n(log,"ms",net_now()-start);return answer;
}
fn bench_http(body,log){
    let payload=j_dump(body);let state=j_object();
    sh_s(log,"transport","https");sh_s(log,"model",j_s(body,"model"));sh_n(log,"bytes",h_len(payload));
    let start=net_now();
    let slot=cn_start(j_s(bench_transport,"url"),j_need(bench_transport,"headers"),payload,2097152,25000,0);
    h_assert(slot,"Could not start Collie HTTPS");
    while !load64(slot+32){
        cn_pump();
        if cn_status(slot)==200 && (load64(slot+16)>cj_int(state,"at") || load64(slot+32)){
            if !bench_lines(state,load64(slot+8),load64(slot+16),net_now()-start,log,load64(slot+32)){
                cn_close(slot);ce_write(1,log);h_die("Invalid or failed HTTPS stream");
            }
        }
        if !load64(slot+32){bench_keepalive();h_sleep(2);}
    }
    let error=cn_error(slot);
    if error || load64(slot+40){
        sh_n(log,"status",cn_status(slot));ce_write(1,log);
        if error{h_die(error);}h_die("Incomplete HTTPS response");
    }
    cn_close(slot);return bench_answer(state,body,log,start);
}
