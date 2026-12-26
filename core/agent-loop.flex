// Collie verifies provider streams before handing normalized text and raw
// Flexscript items to the SDK. Keep that representation on disk.
import "../providers/codex.flex";
import "../build/agent/host-loop.flex";

fn cal_options(config,thread,run,budget){
    let scope=j_array();j_push(scope,j_string(cj_text(config,"workspace_file")));
    j_push(scope,j_int(cj_int(config,"agent_id")));j_push(scope,j_int(thread));
    let opts=agent_options(run,j_dump(scope),"responses",collie_model());
    j_set(opts,"max_rounds",j_int(budget));
    let tools=j_array();j_push(tools,pt_tool());j_set(opts,"tools",tools);
    return opts;
}
fn cal_start(config,thread,messages,budget){
    if !co_history_valid(messages){return 0;}
    let options=cal_options(config,thread,co_new_call_id(),budget);
    return agent_start(options,messages);
}
fn cal_reply(loop,cmd,reply){
    let items=cj_get(reply,"items");let call=cj_get(reply,"tool_call");
    if !items || j_kind(items)!=3 || j_count(items)>128{return "Invalid model output items.";}
    if call && !pt_call(call){return "Invalid Flexscript tool descriptor.";}
    let i=0;let tool=0;let bytes=0;
    while i<j_count(items){
        let item=j_at(items,i);let type=cj_text(item,"type");
        if h_equal(type,"custom_tool_call"){
            tool=pt_call(item);
            if !tool || !h_equal(cj_text(tool,"call_id"),cj_text(call,"call_id")) ||
               !h_equal(cj_text(tool,"input"),cj_text(call,"input")){return "Invalid or inconsistent Flexscript tool call.";}
        }else if h_equal(type,"reasoning"){
            if !pt_reasoning(item){return "Invalid reasoning item.";}
        }else{
            if cj_get(item,"type") || !h_equal(cj_text(item,"role"),"assistant") || !c_string(item,"content"){
                return "Unexpected assistant item.";
            }
            bytes=bytes+h_len(cj_text(item,"content"));
            if bytes>65536{return "Assistant text exceeds limit.";}
        }
        i=i+1;
    }
    if call && !tool{return "Missing Flexscript tool item.";}
    let raw=j_object();j_set(raw,"status",j_string("completed"));j_set(raw,"output",items);
    let usage=cj_get(reply,"usage");if usage{j_set(raw,"usage",usage);}
    return agent_reply(loop,cmd,raw);
}
fn cal_compacted(loop,cmd,messages){
    if !co_history_valid(messages) || !j_count(messages) ||
       !co_compaction(j_at(messages,j_count(messages)-1)){return "Invalid compaction checkpoint.";}
    return agent_compact_result(loop,cmd,messages);
}
