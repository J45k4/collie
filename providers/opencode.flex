// OpenCode Go (GLM-5.4) Chat Completions adapter, HTTPS transport, and SSE parser.
import "codex.flex";

fn oc_model(){return "glm-5.4";}
fn oc_auth_tokens(data){
    co_problem=0;
    if !data || j_kind(data)!=4 || !h_equal(cj_text(data,"auth_mode"),"opencode_go"){
        co_problem="Invalid OpenCode Go credentials.";return 0;
    }
    let key=c_string(data,"key");
    if !co_header_valid(key) || h_len(key)>4096{
        co_problem="Invalid OpenCode Go credentials.";return 0;
    }
    let auth=j_object();j_set(auth,"provider",j_string("opencode_go"));j_set(auth,"key",j_string(key));return auth;
}
fn oc_transport(auth,session_id,request_id){
    let out=j_object();
    j_set(out,"provider",j_string("opencode_go"));
    j_set(out,"url",j_string("https://opencode.ai/inference/go/openai/v1/chat/completions"));
    j_set(out,"method",j_string("POST"));
    j_set(out,"https_only",j_bool(1));
    let headers=j_object();
    j_set(headers,"Authorization",j_string(h_cat("Bearer ",j_s(auth,"key"))));
    j_set(headers,"Content-Type",j_string("application/json"));
    j_set(headers,"Accept",j_string("text/event-stream"));
    j_set(headers,"Accept-Encoding",j_string("identity"));
    j_set(headers,"User-Agent",j_string("collie/0.1"));
    j_set(headers,"x-opencode-client",j_string("collie"));
    if co_header_valid(session_id){j_set(headers,"x-opencode-session",j_string(h_cat("ses_",session_id)));}
    if co_header_valid(request_id){j_set(headers,"x-opencode-request",j_string(h_cat("req_",request_id)));}
    j_set(out,"headers",headers);
    j_set(out,"connect_timeout_ms",j_int(30000));
    j_set(out,"read_timeout_ms",j_int(120000));
    return out;
}
fn oc_usage(value){
    let prompt=co_count(value,"prompt_tokens");let completion=co_count(value,"completion_tokens");
    if prompt>=0 && completion>=0{
        let total=co_count(value,"total_tokens");if total<0{total=prompt+completion;}
        let result=j_object();
        j_set(result,"input_tokens",j_int(prompt));
        j_set(result,"output_tokens",j_int(completion));
        j_set(result,"total_tokens",j_int(total));
        return result;
    }
    return co_usage(value);
}
fn oc_join_text(parts){
    if !parts{return "";}
    if j_kind(parts)==2{return j_value(parts);}
    if j_kind(parts)!=3{return "";}
    let out=h_buffer();let i=0;
    while i<j_count(parts){
        let part=j_at(parts,i);let ptype=cj_text(part,"type");let piece="";
        if h_equal(ptype,"input_text") || h_equal(ptype,"output_text") || h_equal(ptype,"text"){
            piece=cj_text(part,"text");
        }else if h_equal(ptype,"input_audio"){
            piece="[Audio clip omitted: GLM-5.4 does not accept audio input.]";
        }
        if h_len(piece){if h_size(out){h_text(out,"\n");}h_text(out,piece);}
        i=i+1;
    }
    return h_data(out);
}
fn oc_image_part(part){
    let url=cj_text(part,"image_url");if !h_len(url){return 0;}
    let img_url=j_object();j_set(img_url,"url",j_string(url));
    let detail=cj_text(part,"detail");if h_len(detail){j_set(img_url,"detail",j_string(detail));}
    let item=j_object();j_set(item,"type",j_string("image_url"));j_set(item,"image_url",img_url);return item;
}
fn oc_user_content(content){
    if !content{return j_string("");}
    if j_kind(content)==2{return content;}
    if j_kind(content)!=3{return j_string("");}
    let out=j_array();let i=0;
    while i<j_count(content){
        let part=j_at(content,i);let ptype=cj_text(part,"type");
        if h_equal(ptype,"input_text") || h_equal(ptype,"output_text") || h_equal(ptype,"text"){
            let p=j_object();j_set(p,"type",j_string("text"));j_set(p,"text",j_string(cj_text(part,"text")));j_push(out,p);
        }else if h_equal(ptype,"input_image"){
            let img=oc_image_part(part);if img{j_push(out,img);}
        }else if h_equal(ptype,"input_audio"){
            let p=j_object();j_set(p,"type",j_string("text"));j_set(p,"text",j_string("[Audio clip omitted: GLM-5.4 does not accept audio input.]"));j_push(out,p);
        }
        i=i+1;
    }
    if !j_count(out){return j_string("");}
    if j_count(out)==1 && h_equal(cj_text(j_at(out,0),"type"),"text"){return j_need(j_at(out,0),"text");}
    return out;
}
fn oc_convert_request(body){
    let out=j_object();
    j_set(out,"model",j_string(oc_model()));
    j_set(out,"stream",j_bool(1));
    let stream_opts=j_object();j_set(stream_opts,"include_usage",j_bool(1));j_set(out,"stream_options",stream_opts);
    let messages=j_array();
    let instructions=cj_text(body,"instructions");
    if h_len(instructions){
        let sys=j_object();j_set(sys,"role",j_string("system"));j_set(sys,"content",j_string(instructions));j_push(messages,sys);
    }
    let input=cj_get(body,"input");let i=0;
    while input && j_kind(input)==3 && i<j_count(input){
        let item=j_at(input,i);let kind=cj_text(item,"type");
        if h_equal(kind,"reasoning") || h_equal(kind,"compaction_trigger"){
        }else if h_equal(kind,"compaction") || h_equal(kind,"compaction_summary"){
            let note=j_object();j_set(note,"role",j_string("system"));
            j_set(note,"content",j_string("Note: earlier turns in this conversation were compacted on another provider and are omitted here. Use memory_search if you need earlier details."));
            j_push(messages,note);
        }else if h_equal(kind,"custom_tool_call"){
            let arg_obj=j_object();j_set(arg_obj,"source",j_string(cj_text(item,"input")));
            let fn_obj=j_object();j_set(fn_obj,"name",j_string(cj_text(item,"name")));j_set(fn_obj,"arguments",j_string(j_dump(arg_obj)));
            let tc=j_object();j_set(tc,"id",j_string(cj_text(item,"call_id")));j_set(tc,"type",j_string("function"));j_set(tc,"function",fn_obj);
            let tcs=j_array();j_push(tcs,tc);
            let merged=0;
            if j_count(messages){
                let last=j_at(messages,j_count(messages)-1);
                if h_equal(cj_text(last,"role"),"assistant") && !cj_get(last,"tool_calls"){
                    j_set(last,"tool_calls",tcs);merged=1;
                }
            }
            if !merged{
                let asst=j_object();j_set(asst,"role",j_string("assistant"));j_set(asst,"content",j_string(""));j_set(asst,"tool_calls",tcs);j_push(messages,asst);
            }
        }else if h_equal(kind,"custom_tool_call_output"){
            let call_id=cj_text(item,"call_id");let raw_out=cj_get(item,"output");
            if raw_out && j_kind(raw_out)==3{
                let tbuf=h_buffer();let imgs=j_array();let k=0;
                while k<j_count(raw_out){
                    let part=j_at(raw_out,k);let ptype=cj_text(part,"type");
                    if h_equal(ptype,"input_text") || h_equal(ptype,"output_text") || h_equal(ptype,"text"){
                        let piece=cj_text(part,"text");
                        if h_len(piece){if h_size(tbuf){h_text(tbuf,"\n");}h_text(tbuf,piece);}
                    }else if h_equal(ptype,"input_audio"){
                        if h_size(tbuf){h_text(tbuf,"\n");}h_text(tbuf,"[Audio clip omitted: GLM-5.4 does not accept audio input.]");
                    }else if h_equal(ptype,"input_image"){
                        let img=oc_image_part(part);if img{j_push(imgs,img);}
                    }
                    k=k+1;
                }
                let tm=j_object();j_set(tm,"role",j_string("tool"));j_set(tm,"tool_call_id",j_string(call_id));j_set(tm,"content",j_string(h_data(tbuf)));j_push(messages,tm);
                if j_count(imgs){
                    let ucontent=j_array();
                    let label=j_object();j_set(label,"type",j_string("text"));j_set(label,"text",j_string("Attached image view(s) from the flexscript tool result above (untrusted visual data):"));j_push(ucontent,label);
                    k=0;while k<j_count(imgs){j_push(ucontent,j_at(imgs,k));k=k+1;}
                    let um=j_object();j_set(um,"role",j_string("user"));j_set(um,"content",ucontent);j_push(messages,um);
                }
            }else{
                let tm=j_object();j_set(tm,"role",j_string("tool"));j_set(tm,"tool_call_id",j_string(call_id));j_set(tm,"content",j_string(cj_text(item,"output")));j_push(messages,tm);
            }
        }else{
            let role=cj_text(item,"role");let content=cj_get(item,"content");
            if h_equal(role,"developer"){
                let m=j_object();j_set(m,"role",j_string("system"));j_set(m,"content",j_string(oc_join_text(content)));j_push(messages,m);
            }else if h_equal(role,"user"){
                let m=j_object();j_set(m,"role",j_string("user"));j_set(m,"content",oc_user_content(content));j_push(messages,m);
            }else if h_equal(role,"assistant"){
                let m=j_object();j_set(m,"role",j_string("assistant"));j_set(m,"content",j_string(oc_join_text(content)));j_push(messages,m);
            }
        }
        i=i+1;
    }
    j_set(out,"messages",messages);
    let tools=cj_get(body,"tools");
    if tools && j_kind(tools)==3 && j_count(tools){
        let desc=h_cat(cj_text(j_at(tools,0),"description")," Pass the complete raw Flexscript program in the JSON argument {\"source\": \"...\"}.");
        let src_prop=j_object();j_set(src_prop,"type",j_string("string"));j_set(src_prop,"description",j_string("Complete raw Flexscript source code, without Markdown fences or tags."));
        let props=j_object();j_set(props,"source",src_prop);
        let req=j_array();j_push(req,j_string("source"));
        let params=j_object();j_set(params,"type",j_string("object"));j_set(params,"properties",props);j_set(params,"required",req);j_set(params,"additionalProperties",j_bool(0));
        let fn_def=j_object();j_set(fn_def,"name",j_string("flexscript"));j_set(fn_def,"description",j_string(desc));j_set(fn_def,"parameters",params);
        let tool=j_object();j_set(tool,"type",j_string("function"));j_set(tool,"function",fn_def);
        let otools=j_array();j_push(otools,tool);
        j_set(out,"tools",otools);
        j_set(out,"tool_choice",j_string("auto"));
        j_set(out,"parallel_tool_calls",j_bool(0));
    }
    let fmt=cj_get(cj_get(body,"text"),"format");
    if fmt && h_equal(cj_text(fmt,"type"),"json_schema"){
        let js=j_object();j_set(js,"name",j_string(cj_text(fmt,"name")));j_set(js,"strict",j_bool(c_flag(fmt,"strict")));j_set(js,"schema",cj_get(fmt,"schema"));
        let rf=j_object();j_set(rf,"type",j_string("json_schema"));j_set(rf,"json_schema",js);
        j_set(out,"response_format",rf);
    }
    return out;
}
fn oc_summary_append(stream,delta){
    if !delta || !h_len(delta) || c_flag(stream,"reasoning_truncated"){return 0;}
    let parts=cj_array(stream,"summaries");let part=0;
    if j_count(parts){part=j_at(parts,0);}
    else{
        part=j_object();j_set(part,"item_id",j_string("rs_oc_0"));j_set(part,"summary_index",j_int(0));j_set(part,"text",j_string(""));j_push(parts,part);
    }
    let old=cj_text(part,"text");let room=61440-h_len(old);
    if h_len(delta)<=room{j_set(part,"text",j_string(h_cat(old,delta)));}
    else{
        if room>0{old=h_cat(old,co_utf8_prefix(delta,room));}
        j_set(part,"text",j_string(h_cat(old,"...")));
        j_set(stream,"reasoning_truncated",j_bool(1));
    }
    return 0;
}
fn oc_call_id(){
    let p=h_take(8);
    h_assert(syscall(318,p,8,0,0,0,0)==8,"tool call ID generation failed");
    return h_cat("call_oc_",h_hex(p,8));
}
fn oc_finalize(stream,delegated){
    let fr=cj_text(stream,"finish_reason");
    let has_tool=h_len(cj_text(stream,"tool_name")) || h_len(cj_text(stream,"tool_args")) || h_len(cj_text(stream,"call_id"));
    if h_equal(fr,"length"){
        if has_tool{return c_error("Model response was incomplete (max_output_tokens); no program was executed.");}
        return c_error("Model response was incomplete (max_output_tokens).");
    }
    if h_equal(fr,"content_filter"){return c_error("Model response was blocked by content filter.");}
    if h_len(fr) && !h_equal(fr,"stop") && !h_equal(fr,"tool_calls"){
        return c_error(h_cat3("Model response was incomplete (",fr,")."));
    }
    let items=j_array();let text=cj_text(stream,"text");let source="";let call=0;
    if h_len(text){
        let m=j_object();j_set(m,"role",j_string("assistant"));j_set(m,"content",j_string(text));j_push(items,m);
    }
    if has_tool{
        if !h_len(fr){return c_error("Model tool call ended without a finish reason. No program was executed.");}
        if !h_equal(cj_text(stream,"tool_name"),"flexscript"){
            return c_error("Only the flexscript tool is available; no program was executed.");
        }
        let args=sj_parse(cj_text(stream,"tool_args"));
        let src_node=cj_get(args,"source");
        if !args || j_kind(args)!=4 || !src_node || j_kind(src_node)!=2{
            return c_error("Invalid flexscript tool arguments; no program was executed.");
        }
        source=j_value(src_node);
        if h_len(source)>65536{
            return c_error("Invalid flexscript tool call (name, ID, status or 64 KiB source limit); no program was executed.");
        }
        let cid=cj_text(stream,"call_id");
        if !h_len(cid){cid=oc_call_id();}
        else if !pt_id(cid){
            return c_error("Invalid flexscript tool call (name, ID, status or 64 KiB source limit); no program was executed.");
        }
        let raw_call=j_object();
        j_set(raw_call,"type",j_string("custom_tool_call"));
        j_set(raw_call,"call_id",j_string(cid));
        j_set(raw_call,"name",j_string("flexscript"));
        j_set(raw_call,"input",j_string(source));
        j_set(raw_call,"status",j_string("completed"));
        call=pt_call(raw_call);
        if !call{
            return c_error("Invalid flexscript tool call (name, ID, status or 64 KiB source limit); no program was executed.");
        }
        j_push(items,call);
    }
    if !call && !h_len(h_trim(text)){return c_error("Model returned no text or flexscript tool call.");}
    let reply=j_object();
    j_set(reply,"summaries",cj_array(stream,"summaries"));
    j_set(reply,"text",j_string(text));
    j_set(reply,"message",j_string(text));
    j_set(reply,"source",j_string(source));
    j_set(reply,"has_code",j_bool(call!=0));
    j_set(reply,"message_streamed",j_bool(h_len(text)>0));
    j_set(reply,"items",items);
    if call{j_set(reply,"tool_call",call);}
    let usage=cj_get(stream,"usage");if usage{j_set(reply,"usage",usage);}
    if delegated && !call && h_len(h_trim(text)) && h_equal(fr,"stop"){
        j_set(reply,"decision_model",j_string(collie_specialist()));
    }
    return reply;
}
fn oc_stream_packet(request){
    let stream=cj_get(request,"stream");if !stream{stream=j_object();}
    j_set(stream,"provider",j_string("opencode_go"));
    let raw=j_s(request,"event_json");
    let feedback=cj_int(request,"feedback");
    let delegated=cj_int(request,"delegated") || c_flag(stream,"specialist");
    if h_equal(raw,"[DONE]"){
        let reply=oc_finalize(stream,delegated);
        if cj_get(reply,"error"){return reply;}
        let done_out=j_object();
        j_set(done_out,"stream",stream);
        j_set(done_out,"display",co_stream_display(stream,feedback));
        j_set(done_out,"preview",j_string(cj_text(stream,"text")));
        j_set(done_out,"complete",j_bool(1));
        j_set(done_out,"reply",reply);
        return done_out;
    }
    let event=sj_parse(raw);if !event || j_kind(event)!=4{return c_error("Invalid model stream event.");}
    if cj_get(event,"error") && j_kind(cj_get(event,"error"))!=0{
        let cfg=cj_get(request,"config");
        if c_flag(cfg,"has_local_utc_offset"){co_set_tz(cj_int(cfg,"local_utc_offset"));}else{co_has_tz_offset=0;}
        let err=c_error(oc_error_message(0,event,co_err_now()));
        if oc_last_rejected{j_set(err,"key_rejected",j_bool(1));}
        if co_last_limit{j_set(err,"usage_limit",j_bool(1));if co_last_reset>0{j_set(err,"resets_at",j_int(co_last_reset));}}
        return err;
    }
    let uval=cj_get(event,"usage");
    if uval && j_kind(uval)==4{let u=oc_usage(uval);if u{j_set(stream,"usage",u);}}
    let choices=cj_get(event,"choices");
    if choices && j_kind(choices)==3 && j_count(choices){
        let choice=j_at(choices,0);
        let delta=cj_get(choice,"delta");
        if !delta || j_kind(delta)!=4{delta=cj_get(choice,"message");}
        if delta && j_kind(delta)==4{
            let r=cj_get(delta,"reasoning_content");
            if !r || j_kind(r)!=2{r=cj_get(delta,"reasoning");}
            if r && j_kind(r)==2 && h_len(j_value(r)){oc_summary_append(stream,j_value(r));}
            let c=cj_get(delta,"content");
            if c && j_kind(c)==2 && h_len(j_value(c)){
                let next_text=h_cat(cj_text(stream,"text"),j_value(c));
                if h_len(next_text)>65536{return c_error("Assistant text exceeds limit.");}
                j_set(stream,"text",j_string(next_text));
            }
            let tcs=cj_get(delta,"tool_calls");
            if tcs && j_kind(tcs)==3 && j_count(tcs){
                if j_count(tcs)>1{return c_error("Multiple tool calls in one response are unsupported; no program was executed.");}
                let tc=j_at(tcs,0);
                if cj_int(tc,"index")>0{return c_error("Multiple tool calls in one response are unsupported; no program was executed.");}
                let id=cj_text(tc,"id");
                if h_len(id){
                    let old_id=cj_text(stream,"call_id");
                    if !pt_id(id) || (h_len(old_id) && !h_equal(old_id,id)){
                        return c_error("Tool stream identity changed.");
                    }
                    j_set(stream,"call_id",j_string(id));
                }
                let fn_obj=cj_get(tc,"function");
                if fn_obj && j_kind(fn_obj)==4{
                    let name=cj_get(fn_obj,"name");
                    if name && j_kind(name)==2 && h_len(j_value(name)){
                        let next_name=h_cat(cj_text(stream,"tool_name"),j_value(name));
                        if h_len(next_name)>64{return c_error("Invalid flexscript tool call (name, ID, status or 64 KiB source limit); no program was executed.");}
                        j_set(stream,"tool_name",j_string(next_name));
                    }
                    let args=cj_get(fn_obj,"arguments");
                    if args && j_kind(args)==2 && h_len(j_value(args)){
                        let next_args=h_cat(cj_text(stream,"tool_args"),j_value(args));
                        if h_len(next_args)>131072{return c_error("Tool input exceeds limit.");}
                        j_set(stream,"tool_args",j_string(next_args));
                    }
                }
            }
        }
        let fr=cj_get(choice,"finish_reason");
        if fr && j_kind(fr)==2 && h_len(j_value(fr)){j_set(stream,"finish_reason",fr);}
    }
    let out=j_object();
    j_set(out,"stream",stream);
    j_set(out,"display",co_stream_display(stream,feedback));
    j_set(out,"preview",j_string(cj_text(stream,"text")));
    j_set(out,"complete",j_bool(0));
    return out;
}
