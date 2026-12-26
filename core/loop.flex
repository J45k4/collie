import "../adapters/linux.flex";
import "agent-loop.flex";
import "../flexscript/libs/tui/terminal.flex";

global cx_usage=0;
global cx_anchor=0;
global cx_compactions=0;
global cx_archive=0;
global cx_sent=0;

fn collie_message(messages,role,text) {
    let message=j_object();
    j_set(message,"role",j_string(role));
    j_set(message,"content",j_string(text));
    j_push(messages,message);
    return 0;
}
// Full-history serialization and worker polling are temporary. Keep the
// active history, not every wire copy produced over a long tool loop.
fn collie_bytes(messages) {
    let mark=tu_mark();let n=h_len(j_dump(messages));tu_reset(mark);return n;
}
fn collie_save_archive(config) {
    let mark=tu_mark();cw_archive_save(config,cx_archive);tu_reset(mark);return 0;
}
fn collie_context(messages) {
    if !ce_enabled {return 0;}
    let mark=tu_mark();let data=j_object();j_set(data,"bytes",j_int(h_len(j_dump(messages))));j_set(data,"messages",j_int(j_count(messages)));
    j_set(data,"usage",co_context_usage(messages,cx_usage,cx_anchor));ce_data("context",data);tu_reset(mark);return 0;
}
fn collie_checkpoint(messages,pending,replace) {
    if !ce_enabled {return 0;}
    let mark=tu_mark();let data=j_object();
    // The TUI already owns the prefix. Resending it at every step retains
    // quadratic copies of the encrypted history. Only compaction replaces it.
    if replace {j_set(data,"messages",messages);}
    else {
        let added=j_array();let i=cx_sent;
        while i<j_count(messages) {j_push(added,j_at(messages,i));i=i+1;}
        j_set(data,"append",added);
    }
    cx_sent=j_count(messages);j_set(data,"usage",co_context_usage(messages,cx_usage,cx_anchor));
    j_set(data,"pending_prompt",j_bool(pending));j_set(data,"compactions",j_int(cx_compactions));ce_data("checkpoint",data);tu_reset(mark);return 0;
}

fn collie_wait_stream(child) {
    let shown=0;
    while h_status(child)==-999 || load64(child+40)>=0 || load64(child+48)>=0 {
        h_pump(child,10);
        let buffer=load64(child+24);let size=h_size(buffer);
        if size>shown {h_write(2,h_data(buffer)+shown,size-shown);shown=size;}
        if net_now()-load64(child+80)>h_timeout {
            h_stop(child);h_die("model worker timed out");
        }
    }
    h_close(load64(child+32));store64(child+32,-1);return child;
}

fn collie_adapter(config,operation,request) {
    let args=h_args("/proc/self/exe","--adapter",operation,0,0,0);
    // The adapter applies its own network/process deadlines. This watchdog also
    // bounds an adapter failure. Requests contain paths, never credential values.
    h_timeout=195000;
    h_output_limit=4194304;
    let message_fd=-1;let inherited=h_inherit_fd;
    if h_equal(operation,"model") {
        // Preserve a duplicate of the user's stdout across the worker exec.
        // Worker stdout still carries JSON; this separate fd carries only prose.
        message_fd=syscall(72,1,0,3,0,0,0);h_assert(message_fd>=3,"cannot open user message channel");
        j_set(request,"message_fd",j_int(message_fd));h_inherit_fd=message_fd;
    }
    let before=h_child_memory;h_child_memory=1073741824;
    let streaming=c_flag(config,"stream") && h_equal(operation,"model");
    let mark=tu_mark();let child=h_spawn(args,j_dump(request),0);h_child_memory=before;h_inherit_fd=inherited;
    if message_fd>=0 {h_close(message_fd);}
    if streaming {collie_wait_stream(child);}else {h_wait(child);}
    if h_status(child)!=0 {
        if h_equal(operation,"model_info") {tu_reset(mark);return co_model_limits(j_object(),config);}
        if !streaming {h_print(2,h_err(child));}
        h_die("host adapter failed");
    }
    // The parser owns its decoded strings. Keep the raw reply alive only
    // long enough to parse it outside the worker's temporary arena.
    let text=h_out(child);let bytes=h_len(text)+1;let copy=alloc(bytes);
    h_assert(copy>0,"Cannot allocate adapter reply");h_copy(copy,text,bytes);tu_reset(mark);
    let result=j_parse(copy);syscall(11,copy,bytes,0,0,0,0);return result;
}

fn collie_trace(config,trace) {
    let file=j_s(config,"trace_file");if !h_len(file) {return 0;}
    let fd=syscall(2,file,0x80241,384,0,0,0);h_assert(fd>=0,"cannot create trace file");
    h_assert(syscall(91,fd,384,0,0,0,0)==0,"cannot protect trace file");
    let mark=tu_mark();let text=j_dump(trace);h_assert(h_write(fd,text,h_len(text))==h_len(text),"cannot write trace");h_close(fd);tu_reset(mark);
    h_print(2,h_cat3("Collie: trace saved to ",file,"\n"));return 0;
}

fn collie_diagnostics(observation,protocol_error) {
    if protocol_error {
        h_print(2,h_cat3("Collie: reply rejected: ",protocol_error,"\n"));return 0;
    }
    let state=j_s(observation,"state");let label="VM ";
    if h_equal(state,"rejected") {label="program ";}
    let status=h_cat3("Collie: ",label,state);
    if h_equal(state,"error") {status=h_cat3(status," (exit ",h_cat(h_int(j_n(observation,"exit_code")),")"));}
    h_print(2,h_cat(status,"\n"));
    let details=c_string(observation,"stderr");
    if details && h_len(details) {
        h_print(2,details);if load8(details+h_len(details)-1)!=10 {h_print(2,"\n");}
    }
    return 0;
}

fn collie_complete(messages,trace,status) {
    if ce_enabled {let e=ce_event("done");j_set(e,"messages",messages);j_set(e,"trace",trace);j_set(e,"status",j_int(status));j_set(e,"usage",co_context_usage(messages,cx_usage,cx_anchor));j_set(e,"compactions",j_int(cx_compactions));ce_write(1,e);}
    return status;
}

fn collie_needs_compaction(messages,info) {
    let mark=tu_mark();let usage=co_context_usage(messages,cx_usage,cx_anchor);let limit=co_count(info,"auto_compact_token_limit");let used=co_count(usage,"total_tokens");
    let full=co_count(info,"usable_context_window");tu_reset(mark);
    return co_history_near_limit(messages) || (limit>=0 && used>=limit) || (full>=0 && used>=full);
}
fn collie_compact(config,loop,trace,pending,automatic,model) {
    let issue=agent_compact(loop,model);if issue {return c_error(issue);}
    let cmd=agent_claim(loop);let messages=j_need(loop,"history");
    h_print(2,"Collie: compacting conversation\n");ce_note("status","Compacting conversation...");
    let request=j_object();j_set(request,"config",config);j_set(request,"messages",messages);let result=collie_adapter(config,"compact",request);
    let error=c_string(result,"error");if error {return result;}
    let item=co_compaction(j_get(result,"item"));if !item {return c_error("Compaction returned an invalid encrypted checkpoint.");}
    let next=co_compacted_history(messages,item);let before=co_count(co_context_usage(messages,cx_usage,cx_anchor),"total_tokens");let usage=co_context_usage(next,0,0);let after=co_count(usage,"total_tokens");
    if automatic && after>=before {return c_error("Compaction did not reduce context; original history was kept.");}
    issue=cal_compacted(loop,cmd,next);if issue {return c_error(issue);}
    next=j_need(loop,"history");
    cx_compactions=cx_compactions+1;cx_usage=usage;cx_anchor=j_count(next);
    let record=j_object();j_set(record,"event",j_string("compaction"));j_set(record,"text",j_string(""));j_set(record,"message",j_string(""));j_set(record,"source",j_string(""));j_set(record,"checkpoint",item);j_set(record,"before_tokens",j_int(before));j_set(record,"after_tokens",j_int(after));let spent=j_get(result,"usage");if spent {j_set(record,"usage",spent);}j_push(trace,record);collie_trace(config,trace);
    collie_checkpoint(next,pending,1);collie_context(next);ce_note("compacted","Conversation compacted.");h_print(2,"Collie: conversation compacted\n");
    let done=j_object();j_set(done,"messages",next);return done;
}

fn collie_loop(config) {
    let messages=j_get(config,"messages");if !messages {messages=j_array();}
    h_assert(co_history_valid(messages),"invalid conversation history");cx_sent=j_count(messages);
    // Requests must not serialize a duplicate of the old window inside config.
    j_set(config,"messages",j_array());cx_usage=co_usage(j_get(config,"usage"));cx_anchor=co_usage_anchor(messages);if cx_usage {cx_anchor=j_count(messages);}
    cx_compactions=co_count(config,"compactions");if cx_compactions<0 {cx_compactions=0;}
    let info=j_get(config,"model_info");if !info {let request=j_object();j_set(request,"config",config);info=collie_adapter(config,"model_info",request);}
    j_set(config,"turn_started",j_int(co_now()));
    let trace=j_array();
    if !c_flag(config,"compact_only") {collie_message(messages,"user",j_s(config,"prompt"));}
    let loop=cal_start(config,0,messages,j_n(config,"max_steps"));
    h_assert(loop,"invalid agent history or reply limit");messages=j_need(loop,"history");
    if c_flag(config,"compact_only") {
        if j_count(messages) {let result=collie_compact(config,loop,trace,0,0,0);let error=c_string(result,"error");if error {ce_note("error",h_cat("Compaction failed: ",error));return collie_complete(messages,trace,1);}messages=j_need(result,"messages");}
        return collie_complete(messages,trace,0);
    }
    cw_prepare(config);cx_archive=cw_archive_load(config);
    if !ce_enabled {h_print(2,h_cat3("Collie: workspace ",j_s(config,"workspace_file"),"\n"));}
    collie_message(cx_archive,"user",j_s(config,"prompt"));collie_save_archive(config);
    while 1 {
        let step=j_n(loop,"round");let budget=j_n(loop,"budget");
        collie_context(messages);
        if (!budget || step<budget) && j_n(loop,"compacted_round")!=step && collie_needs_compaction(messages,info) {
            let result=collie_compact(config,loop,trace,1,1,0);let error=c_string(result,"error");if error {h_print(2,h_cat3("Collie: compaction failed: ",error,"\n"));ce_note("error",h_cat("Compaction failed: ",error));return collie_complete(messages,trace,1);}messages=j_need(result,"messages");
        }
        let cmd=agent_claim(loop);
        if h_equal(j_s(cmd,"kind"),"limit") {
            h_print(2,"Collie: reply limit reached without completion\n");
            ce_note("error","Reply limit reached without completion.");return collie_complete(messages,trace,2);
        }
        h_assert(h_equal(j_s(cmd,"kind"),"model"),"invalid model transition");
        if collie_bytes(messages)>8388608 || j_count(messages)>4095 {
            h_print(2,"Collie: conversation byte limit reached\n");
            ce_note("error","Conversation byte limit reached.");return collie_complete(messages,trace,2);
        }
        let request=j_object();
        j_set(request,"config",config);
        j_set(request,"messages",messages);
        j_set(request,"step",j_int(step));
        h_print(2,h_cat3("Collie: generating reply ",h_int(step+1),"\n"));
        ce_note("reply_start",h_cat("Generating reply ",h_int(step+1)));
        let reply=collie_adapter(config,"model",request);
        let error=j_get(reply,"error");
        if error && c_flag(reply,"context_exceeded") && j_n(loop,"compacted_round")!=step {
            let result=collie_compact(config,loop,trace,1,1,cmd);let compact_error=c_string(result,"error");
            if !compact_error {messages=j_need(result,"messages");cmd=agent_claim(loop);j_set(request,"messages",messages);reply=collie_adapter(config,"model",request);error=j_get(reply,"error");}
            else {reply=c_error(h_cat("Compaction failed: ",compact_error));error=j_get(reply,"error");}
        }
        if !error {
            let problem=cal_reply(loop,cmd,reply);if problem {error=j_string(problem);}
        }
        if error {
            h_print(2,h_cat3("Collie: ",j_value(error),"\n"));
            ce_note("error",j_value(error));return collie_complete(messages,trace,1);
        }
        let text=j_s(reply,"text");let source=j_s(reply,"source");let message=j_s(reply,"message");
        let tools=h_equal(j_s(loop,"phase"),"tools");
        let reported=co_usage(j_get(reply,"usage"));
        if reported {
            cx_usage=reported;cx_anchor=j_count(messages);
            if tools {cx_anchor=cx_anchor+j_count(j_need(reply,"items"));}
        }
        if !tools {collie_context(messages);}
        if !ce_enabled && !c_flag(reply,"message_streamed") {h_print(1,message);}
        ce_data("reply",reply);
        // Keep terminal progress on its own line without changing piped prose.
        if h_len(message) && load8(message+h_len(message)-1)!=10 {h_print(2,"\n");}
        let record=j_object();
        j_set(record,"text",j_string(text));j_set(record,"message",j_string(message));j_set(record,"source",j_string(source));
        j_set(record,"role",j_string("assistant"));j_set(record,"content",j_string(message));j_push(cx_archive,record);collie_save_archive(config);
        let usage=j_get(reply,"usage");if usage {j_set(record,"usage",usage);}
        j_push(trace,record);
        if !tools {
            collie_trace(config,trace);
            if h_equal(j_s(loop,"phase"),"done") {
                h_print(2,"Collie: done\n");return collie_complete(messages,trace,0);
            }
            // Commentary advances the round and leaves the turn open.
            collie_checkpoint(messages,1,0);
        }else {
            let work=agent_claim(loop);
            h_assert(h_equal(j_s(work,"kind"),"tool"),"invalid tool transition");
            j_set(record,"tool_call",j_need(reply,"tool_call"));
            h_print(2,h_cat3("Collie: running program ",h_int(step+1),"\n"));
            ce_note("status",h_cat("Running program ",h_int(step+1)));
            let execution=j_object();j_set(execution,"config",config);j_set(execution,"source",j_need(work,"input"));
            j_set(execution,"history",cx_archive);
            let observation=collie_adapter(config,"run",execution);let host_error=c_string(observation,"error");
            if host_error {
                observation=j_object();j_set(observation,"state",j_string("error"));j_set(observation,"executed",j_bool(0));j_set(observation,"phase",j_string("host"));j_set(observation,"exit_code",j_int(-1));j_set(observation,"stdout",j_string(""));j_set(observation,"stderr",j_string(host_error));
            }
            let problem=agent_result(loop,work,j_dump(observation));
            if problem {ce_note("error",problem);return collie_complete(messages,trace,1);}
            j_set(record,"observation",observation);collie_trace(config,trace);
            collie_save_archive(config);
            collie_diagnostics(observation,0);
            ce_data("observation",observation);
            collie_checkpoint(messages,1,0);
            collie_context(messages);
            if host_error {ce_note("error",host_error);return collie_complete(messages,trace,1);}
        }
    }
    return 1;
}
