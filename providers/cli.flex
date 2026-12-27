// Linux provider process. All calls within one turn share this private socket.
import "codex.flex";
import "socket.flex";
import "../lib/safe-json.flex";
global co_connection=0;
global co_https_only=0;
fn co_disconnect(){co_connection=cws_close(co_connection);return 0;}
fn co_socket_receive(){
    let stream=j_object();co_stream_reset();
    while !co_problem{
        let result=cws_step(co_connection);
        if result==-2{co_disconnect();co_https_only=1;return 0;}
        if result<0{co_problem=cws_error;}
        else if result==0{cws_wait(co_connection);}
        else{
            let mark=h_mark();let event=sj_parse(cws_data(co_connection));
            co_problem=co_socket_event(stream,event);
            if !co_problem{
                let reply=co_stream_event(event);
                if reply{cws_complete(co_connection);return reply;}
            }
            // Only response.created installs persistent state in this arena.
            if !co_problem && !h_equal(cj_text(event,"type"),"response.created"){h_reset(mark);}
        }
    }
    co_stream_finish();co_disconnect();return 0;
}
fn co_exchange(auth,body){
    if !co_https_only{
        co_connection=cws_begin(co_connection,co_transport(auth),body);
        if co_connection<0{co_connection=0;co_problem=cws_error;return 0;}
        if co_connection{
            let reply=co_socket_receive();
            if !co_https_only{return reply;}
        }
        co_https_only=1;
    }
    cws_trace("HTTPS fallback");let reply=0;
    if co_open("chatgpt.com","443","/backend-api/codex/responses",auth,body,150000){reply=co_receive();}
    if http_session{tls_close(http_session);http_session=0;}
    return reply;
}

fn co_generate(config,messages,step) {
    co_problem=0;co_compact_mode=0;co_context_exceeded=0;co_stream_fd=-1;if c_flag(config,"stream") {co_stream_fd=2;}let reply=0;let replay=j_s(config,"replay");
    if h_len(replay) {
        let text=c_read(replay,4194304);if !text {return c_error("Cannot read bounded replay file.");}let replies=c_json(text);if j_kind(replies)!=3 || step>=j_count(replies) {return c_error("Replay needs enough response items.");}let entry=j_at(replies,step);let output=0;
        co_stream_reset();
        if j_kind(entry)==2 {output=j_array();let item=j_object();j_set(item,"type",j_string("message"));j_set(item,"role",j_string("assistant"));let content=j_array();let part=j_object();j_set(part,"type",j_string("output_text"));j_set(part,"text",entry);j_push(content,part);j_set(item,"content",content);j_push(output,item);}
        else if j_kind(entry)==4 {output=j_get(entry,"output");}
        if output && j_kind(output)==3 {let i=0;while i<j_count(output) {let item=j_at(output,i);if h_equal(c_string(item,"type"),"custom_tool_call") {let id=co_new_call_id();j_set(item,"call_id",j_string(id));j_set(item,"id",j_string(h_cat("ctc_",id)));}i=i+1;}reply=co_output(output);if reply && j_kind(entry)==4 {let usage=co_usage(j_get(entry,"usage"));if usage {j_set(reply,"usage",usage);}}}
        else {co_problem="Replay entries must be prose strings or Responses output objects.";}co_stream_finish();
    }else {
        let auth=co_auth(j_s(config,"auth_file"));if !auth {return c_error(co_problem);}let body=j_dump(co_request(messages,cj_int(config,"turn_started")));reply=co_exchange(auth,body);
    }
    if !reply {let error=c_error(co_problem);if co_context_exceeded {j_set(error,"context_exceeded",j_bool(1));}return error;}
    return reply;
}

fn co_compact(config,messages) {
    co_problem=0;co_compact_mode=1;co_context_exceeded=0;co_stream_fd=-1;co_message_fd=-1;
    if h_len(j_s(config,"replay")) {return c_error("Offline source replay has no compaction response.");}
    let auth=co_auth(j_s(config,"auth_file"));if !auth {return c_error(co_problem);}
    let request=co_compact_request(messages,cj_int(config,"turn_started"));
    let item=co_exchange(auth,j_dump(request));
    if !item {return c_error(co_problem);}let result=j_object();j_set(result,"item",item);if co_last_usage {j_set(result,"usage",co_last_usage);}return result;
}
