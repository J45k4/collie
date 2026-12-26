// Real pseudo-terminal tests for the CLI and its deterministic worker.
import "../flexscript/scripts/lib/pty.flex";
import "../scripts/lib/qa-system.flex";
global tt_self=0;
global tt_binary=0;
global tt_worker=0;
global tt_history=0;
global tt_pty=0;
global tt_vm=0;

fn tt_char(n){let s=h_zero(h_take(2),2);store8(s,n);return s;}
fn tt_keys(value){
    let text=h_replace(value,"<Esc>",tt_char(27));text=h_replace(text,"<Del>",tt_char(127));
    text=h_replace(text,"<Ctrl-U>",tt_char(21));text=h_replace(text,"<Ctrl-A>",tt_char(1));
    text=h_replace(text,"<Ctrl-C>",tt_char(3));text=h_replace(text,"<Ctrl-V>",tt_char(22));
    return h_replace(text,"<Ctrl-X>",tt_char(24));
}
// hp_open starts one executable. Re-exec with the requested argv in the
// slave session, keeping the terminal settings and PID owned by hp_finish.
fn tt_exec(encoded){
    let items=c_json(encoded);let n=j_count(items);let args=h_zero(h_take((n+1)*8),(n+1)*8);
    let i=0;while i<n{store64(args+i*8,j_value(j_at(items,i)));i=i+1;}
    h_setenv("COLLIE_PTY_COMMAND",0);let size=h_take(8);store64(size,28|(110<<16));
    h_assert(!syscall(16,0,0x5414,size,0,0,0),"Cannot set terminal size");
    syscall(59,load64(args),args,h_env,0,0,0);return 127;
}
fn tt_open(args){
    let array=j_array();let i=0;while i<h_count(args){j_push(array,j_string(h_at(args,i)));i=i+1;}
    let env=h_env;h_setenv("COLLIE_PTY_COMMAND",j_dump(array));tt_pty=hp_open(tt_self);h_env=env;
}
fn tt_run(binary,name,extra){
    tt_history=qa_path(name);let args=h_args(binary,"--compiler",qa_cc,"--history-dir",tt_history,0);
    if extra{qa_append(args,extra);}tt_open(args);
}
fn tt_wait_ms(text,ms){
    let end=net_now()+ms;
    while !h_has(h_out(tt_pty),text){
        if h_pump(tt_pty,12) || net_now()>=end{
            let s=h_out(tt_pty);if h_len(s)>2300{s=s+h_len(s)-2300;}
            h_print(2,s);h_die(h_cat("Missing from terminal: ",text));
        }
    }
}
fn tt_wait(text){tt_wait_ms(text,8000);}
fn tt_start(name,extra){tt_run(tt_worker,name,extra);tt_wait("Welcome to Collie");}
fn tt_send(text){hp_clear(tt_pty);h_trigger(tt_pty,tt_keys(text));hp_pump(tt_pty,80);}
fn tt_expect(text,match){tt_send(text);tt_wait(match);}
fn tt_reply(text,match){tt_expect(text,match);tt_wait("Done.");}
fn tt_frame(){
    let s=h_out(tt_pty);let pos=tt_keys("<Esc>[1;1H");let i=h_len(s)-h_len(pos);
    while i>=0{if load8(s+i)==27 && h_starts(s+i,pos){return s+i;}i=i-1;}return s;
}
fn tt_shows(text){h_assert(h_has(tt_frame(),tt_keys(text)),h_cat("Frame missing ",text));}
fn tt_hides(text){h_assert(!h_has(tt_frame(),tt_keys(text)),h_cat("Unexpected in frame ",text));}
fn tt_close(){hp_finish(tt_pty,tt_keys("<Ctrl-U>/quit\r"),0);tt_pty=0;}
fn tt_files(){
    let items=h_entries(tt_history);let result=h_vec();let i=0;
    while i<h_count(items){
        let s=h_at(items,i);if qa_suffix(s,".json"){h_add(result,h_join(tt_history,s));}
        i=i+1;
    }
    return result;
}
fn tt_saved(){return qa_load(h_at(tt_files(),0));}
fn tt_cache(){
    let dir=qa_dir("codex-login");let auth=h_join(dir,"auth.json");
    h_save(auth,"{\"auth_mode\":\"chatgpt\",\"tokens\":{\"access_token\":\"fixture-access\",\"account_id\":\"fixture-account\"}}");
    h_save(h_join(dir,"models_cache.json"),"{\"models\":[{\"slug\":\"gpt-6.3-astra\",\"context_window\":500000,\"max_context_window\":872000}]}");
    h_setenv("CODEX_HOME",dir);h_setenv("XDG_STATE_HOME",qa_dir("state"));return auth;
}
fn tt_defaults(){
    let env=h_env;let auth=tt_cache();let original=h_read(auth);h_setenv("COLLIE_COMPILER",qa_cc);
    let plain=h_args(tt_binary,0,0,0,0,0);tt_open(plain);
    tt_wait("Welcome to Collie");tt_wait("Collie | gpt-6.3-astra");tt_shows("Context ?/258400 tok");
    h_assert(!h_has(h_out(tt_pty),"fixture-access") && !h_has(h_out(tt_pty),"fixture-account") && h_equal(h_read(auth),original),"Credential exposed or changed");tt_close();
    tt_open(h_args(tt_binary,"--context-window","500000",0,0,0));tt_wait("Context ?/475000 tok");tt_close();
    let p=h_wait(h_spawn(h_args(tt_binary,"--model","custom-model",0,0,0),"",0));
    h_assert(h_status(p) && h_has(h_err(p),"Remove --model"),"Custom model accepted");
    h_assert(!syscall(87,auth,0,0,0,0,0),"Cannot clear synthetic cache");let i=0;
    while i<2{
        if i{h_save(auth,"{\"auth_mode\":\"apikey\",\"OPENAI_API_KEY\":\"fixture-private-key\"}");}
        p=h_wait(h_spawn(plain,"",0));h_assert(h_status(p)==1 && h_has(h_err(p),"auth.json"),"Invalid login accepted");
        h_assert(!h_has(h_out(p),tt_keys("<Esc>[?1049h")) && !h_has(h_cat(h_out(p),h_err(p)),"fixture-private-key"),"Invalid login changed terminal or revealed a secret");i=i+1;
    }
    p=h_ok(h_args(tt_binary,"--replay","tests/fixtures/greeting.json","Hello",0,0));
    h_assert(h_has(h_out(p),"Hello! No program is needed."),"Offline replay failed");h_env=env;
    qa_pass("CLI default startup, fixed model, cache privacy and login failures");
}
fn tt_script(){
    let env=h_env;tt_cache();h_setenv("COLLIE_COMPILER",0);let i=0;
    while i<2{
        let prefix=h_args(qa_cc,0,0,0,0,0);if i{h_add(prefix,"run");}h_add(prefix,"main.flex");
        tt_open(prefix);tt_wait("Welcome to Collie");tt_wait("Collie | gpt-6.3-astra");
        h_assert(h_has(h_out(tt_pty),"Building native Collie host..."),"Script did not launch native host");
        hp_pump(tt_pty,5200);h_assert(h_status(tt_pty)==-999,"Terminal hit script VM deadline");tt_close();
        qa_append(prefix,h_args("--compiler",qa_cc,"--replay","tests/fixtures/greeting.json","--","--compiler"));
        let p=h_ok(prefix);h_assert(h_equal(h_out(p),"Hello! No program is needed.\n") && !h_has(h_err(p),"unknown compiler option"),"Script arguments lost");i=i+1;
    }
    h_env=env;qa_pass("Direct invocation and run both forward arguments and outlive the script VM");
}
fn tt_chat(){
    tt_start("chat",0);tt_reply("Remember 你好x<Del><Esc>[D好<Esc>[C\r","Remembered: 你好好");tt_reply("Recall\r","Recalled: 你好好");
    tt_send("<Esc>[A");tt_shows("Recall");tt_expect("<Ctrl-U><Esc>[200~line one\n/quit<Esc>[201~","/quit");
    h_assert(h_status(tt_pty)==-999 && j_count(j_need(tt_saved(),"items"))==4,"Paste submitted a command");
    tt_expect("<Ctrl-U>/help\r","Collie help");tt_send("<Esc>");tt_expect("/clear\r","conversation retained");
    tt_reply("Recall\r","Recalled: 你好好");let messages=j_need(tt_saved(),"messages");
    h_assert(j_count(messages)==6 && qa_count_where(messages,"role","user")==3 && qa_count_where(messages,"role","assistant")==3,"Unexpected message roles");
    let files=tt_files();let i=0;while i<h_count(files){h_assert((load64(qa_stat(h_at(files,i))+24)&511)==384,"Session mode must be 0600");i=i+1;}
    tt_expect("/sessions\r","Saved conversations");tt_send("<Esc>");tt_expect("/new\r","Welcome to Collie");
    tt_expect("/resume latest\r","Resumed saved conversation");tt_reply("Recall\r","Recalled: 你好好");
    hp_resize(tt_pty,16,60);hp_pump(tt_pty,200);tt_shows("<Esc>[16;1H");
    tt_expect("/model different-model\r","Model: GPT-6.3 Astra");tt_shows("Collie | gpt-6.3-astra");
    tt_expect("/resume ../../escape\r","Invalid session ID");h_save(h_join(tt_history,"1-2-3.json"),"{invalid");
    tt_expect("/resume 1-2-3\r","invalid or unsupported");tt_expect("/new\rcontrols\r","Safe [2Jtext");
    h_assert(!h_has(h_out(tt_pty),tt_keys("Safe <Esc>[2J")),"Untrusted terminal escape");tt_close();
    tt_run(tt_worker,"chat",qa_words("--resume latest"));tt_wait("Resumed saved conversation");tt_wait("Safe [2Jtext");tt_close();
    qa_pass("Terminal Unicode editing, paste, history, resume, resize and safe display");
}
fn tt_children(){return qy_children(load64(tt_pty),h_vec());}
fn tt_size(messages){return h_cat3("Context ",h_int(h_len(j_dump(messages))),h_cat3(" B/8 MiB | ",h_int(j_count(messages))," messages"));}
fn tt_cancel(){
    tt_start("cancel",0);tt_expect("slow\r","First streamed chunk");
    tt_shows(tt_size(c_json("[{\"role\":\"user\",\"content\":\"slow\"}]")));tt_hides("last chunk");
    tt_expect("unsent draft","unsent draft");let children=tt_children();
    h_assert(h_count(children)>=2,"Expected both turn and model workers");
    tt_expect("<Esc>","Turn cancelled.");qy_stopped(children);tt_shows("unsent draft");
    tt_reply("<Ctrl-U>Remember cancelled safely\r","Remembered: cancelled safely");
    tt_expect("worker crash\r","Turn failed.");tt_wait("host adapter failed");tt_reply("Recall\r","Recalled: cancelled safely");
    tt_reply("literal tags\r","is ordinary text.");let items=j_need(tt_saved(),"items");let i=0;let literal=0;
    while i<j_count(items){let row=j_at(items,i);if qa_has(row,"content","is ordinary text."){literal=row;}i=i+1;}
    h_assert(literal && qa_has(literal,"content","<FLEXSCRIPT>") && !qa_present(j_get(literal,"source")) && !qa_present(j_get(literal,"observation")),"Literal program tags executed");
    tt_expect("unknown tool\r","Turn failed.");tt_reply("Recall\r","Recalled: cancelled safely");
    tt_expect("/code\rslow code\r","fn main(){");tt_shows("[-] Flexscript");
    let frame=tt_frame();let last=h_find(frame,"[-] Flexscript");
    while h_find(frame+last+1,"[-] Flexscript")>=0{last=last+1+h_find(frame+last+1,"[-] Flexscript");}
    h_assert(!h_has(frame+last,"return 0;") && !h_has(h_out(tt_pty),"VM continue"),"Partial source executed or displayed as complete");
    children=tt_children();tt_expect("<Esc>","Turn cancelled.");qy_stopped(children);tt_close();
    let signals=qa_words("2 15 1");i=0;
    while i<3{
        let sig=h_at(signals,i);tt_start(h_cat("signal-",sig),0);tt_expect("slow\r","First streamed chunk");
        children=tt_children();hp_finish(tt_pty,0,h_number(sig));tt_pty=0;qy_stopped(children);i=i+1;
    }
    qa_pass("Streamed replies, partial code, drafts, worker crash, cancellation and three termination signals");
}
fn tt_clip_tool(name,path){
    if h_equal(name,"wl-copy"){let data=h_read("/dev/stdin");h_save_bytes(path,data,h_file_size,384);}
    else{let data=h_read(path);h_write(1,data,h_file_size);}return 0;
}
fn tt_clipboard(){
    let dir=qa_dir("clipboard-bin");let path=qa_path("clipboard.txt");let env=h_env;
    h_assert(!syscall(88,tt_self,h_join(dir,"wl-copy"),0,0,0,0) && !syscall(88,tt_self,h_join(dir,"wl-paste"),0,0,0,0),"Cannot install test clipboard");
    h_setenv("PATH",h_cat3(dir,":",h_getenv("PATH")));h_setenv("WAYLAND_DISPLAY","isolated-collie-test");h_setenv("COLLIE_TEST_CLIPBOARD",path);
    tt_start("clipboard-history",0);tt_expect("你好 clipboard<Ctrl-A><Ctrl-C>","Copied selection.");
    h_assert(h_equal(h_read(path),"你好 clipboard"),"Unicode clipboard mismatch");
    tt_send("<Ctrl-X>");tt_hides("你好 clipboard");tt_expect("<Ctrl-V>","你好 clipboard");
    tt_reply("<Ctrl-U>Remember mouse copy\r","Remembered: mouse copy");
    let frame=tt_frame();let i=1;let row=0;
    while i<=28{if h_has(frame,tt_keys(h_cat3("<Esc>[",h_int(i),";1H<Esc>[2KRemembered: mouse copy"))){row=h_int(i);}i=i+1;}
    h_assert(row,"Missing transcript for mouse selection");
    tt_expect(h_replace("<Esc>[<0;1;#M<Esc>[<32;11;#M<Esc>[<0;11;#m","#",row),"Copied selection.");
    h_assert(h_equal(h_read(path),"Remembered"),"Transcript selection offsets wrong");
    tt_send("<Esc>[<0;1;27M<Esc>[<0;1;27m");tt_hides("<Esc>[7m");
    h_save(path,"right-click paste");tt_expect("<Esc>[<2;1;27M","right-click paste");tt_close();h_env=env;
    qa_pass("Isolated clipboard, Unicode copy, cut and paste, transcript drag and right-click paste");
}
fn tt_models(name,rows){
    let cache=qa_dir(name);h_setenv("CODEX_HOME",cache);let path=h_join(cache,"models_cache.json");h_save(path,rows);return path;
}
fn tt_test_resume(data,expected){
    j_save(h_join(tt_history,"1-2-3.json"),data);tt_expect("/resume 1-2-3\r",expected);
}
fn tt_context(){
    let env=h_env;let models=tt_models("context-cache","{\"models\":[{\"slug\":\"gpt-6.3-astra\",\"context_window\":100000},{\"slug\":\"another-model\",\"context_window\":200000}]}");
    tt_start("context-history",0);tt_wait("Context ?/95000 tok");tt_shows("Context 2 B/8 MiB | 0 messages");
    tt_expect("usage one\r","Done.");tt_shows("Context 120/95000 tok (last)");let data=tt_saved();
    tt_shows(tt_size(j_need(data,"messages")));h_assert(j_n(j_need(data,"usage"),"total_tokens")==120,"Incorrect token usage");
    let last="Context 230/95000 tok (last)";tt_expect("usage two\r","Done.");tt_shows(last);
    tt_expect("/help\r","Collie help");tt_shows(last);tt_expect("<Esc>/new\r","Context ?/95000 tok");
    tt_expect("/resume latest\r","Resumed saved conversation");tt_shows(last);tt_expect("/clear\r","conversation retained");tt_shows(last);
    let fields=j_value(tt_saved());data=j_object();let i=0;
    while i<h_count(fields){let pair=h_at(fields,i);if !h_equal(load64(pair),"usage"){j_set(data,load64(pair),load64(pair+8));}i=i+1;}
    tt_test_resume(data,"Resumed saved conversation");tt_shows("Context ?/95000 tok");
    qa_str(data,"model","another-model");tt_test_resume(data,"Resumed saved conversation");tt_shows("Collie | gpt-6.3-astra");tt_shows("Context ?/95000 tok");
    h_save(models,"{broken cache");tt_expect("/new\r","Context ?/258400 tok");tt_close();h_env=env;
    qa_pass("Latest token counts, message bytes, model cache fallback and optional session metadata");
}
fn tt_invalid(command){
    let limits=j_need(tt_saved(),"limits");let values=qa_words("0 -1 abc 1000000001 999999999999999999999999");
    let context=h_equal(command,"context");if context{h_add(values,"compact 0");h_add(values,"compact");h_add(values,"500000 extra");}else{h_add(values,"300000 extra");}
    let i=0;while i<h_count(values){
        tt_expect(h_cat3("<Esc>/",command,h_cat3(" ",h_at(values,i),"\r")),h_cat3("Use /",command," N"));
        if context{tt_shows("Context 120/475000 tok");}
        h_assert(qa_same(j_need(tt_saved(),"limits"),limits),"Invalid command changed context limits");i=i+1;
    }
}
fn tt_limits(){
    let env=h_env;tt_models("limits-cache","{\"models\":[{\"slug\":\"gpt-6.3-astra\",\"context_window\":272000,\"max_context_window\":872000}]}");
    tt_start("context-commands",0);tt_expect("/con\t\r","Context limits");
    tt_shows("Context window: 272000");tt_shows("Auto-compact tokens: 244800");
    tt_expect("<Esc>usage one\r","Done.");let before=j_need(tt_saved(),"messages");
    tt_expect("/context 500000\r","Context limits");tt_shows("Context 120/475000 tok");tt_shows("Auto-compact tokens: 450000");
    tt_expect("<Esc>/compact 300000\r","Auto-compact tokens: 300000");let data=tt_saved();
    h_assert(qa_same(j_need(data,"messages"),before) && j_n(j_need(data,"usage"),"total_tokens")==120,"Changed limits rewrote history");
    let limits=j_need(data,"limits");
    h_assert(j_n(limits,"model_context_window")==500000 && j_n(limits,"model_auto_compact_token_limit")==300000,"Context settings lost");
    tt_invalid("context");tt_expect("/context 1000000\r","Context window: 872000");tt_invalid("compact");
    tt_expect("/compact 999999\r","Auto-compact tokens: 784800");
    tt_expect("<Esc>/context default\r","Auto-compact tokens: 244800");tt_shows("Context 120/258400 tok");
    h_assert(!qa_present(j_need(tt_saved(),"limits")),"Default limit failed");
    tt_expect("<Esc>/context 500000\r","Auto-compact tokens: 450000");tt_expect("<Esc>/compact 300000\r","Auto-compact tokens: 300000");
    tt_expect("<Esc>/compact default\r","Auto-compact tokens: 450000");tt_expect("<Esc>/compact 300000\r","Auto-compact tokens: 300000");tt_close();
    tt_start("context-commands",0);tt_wait("Context ?/258400 tok");tt_expect("/resume latest\r","Resumed saved conversation");tt_shows("Context 120/475000 tok");
    tt_expect("/context\r","Auto-compact tokens: 300000");tt_expect("<Esc>slow\r","First streamed chunk");
    tt_expect("/compact default\r","before changing context limits");tt_shows("/475000 tok");tt_wait("Done.");
    data=tt_saved();qa_str(j_need(data,"limits"),"model_context_window","bad");
    tt_test_resume(data,"Cannot resume: invalid or unsupported session.");tt_shows("/475000 tok");tt_close();h_env=env;
    qa_pass("Context limits, command completion, caps, malformed values, restart, reset and busy guard");
}
fn tt_one_pair(messages){
    let call=qa_find(messages,"type","custom_tool_call");let result=qa_find(messages,"type","custom_tool_call_output");
    h_assert(qa_count_where(messages,"type","custom_tool_call")==1 && qa_count_where(messages,"type","custom_tool_call_output")==1 && qa_is(result,"call_id",j_s(call,"call_id")),"Expected one matching tool pair");
    return c_json(j_s(result,"output"));
}
fn tt_stop_work(what){
    let children=tt_children();tt_expect("<Esc>",what);qy_stopped(children);
}
fn tt_checkpoint(n){
    let data=tt_saved();let messages=j_need(data,"messages");
    h_assert(j_n(data,"compactions")==n && j_count(j_need(data,"items"))==6 && qa_count_where(messages,"type","compaction")==1,"Compaction rewrote the transcript or accumulated checkpoints");
    return messages;
}
fn tt_compact_failure(cmd){tt_expect(cmd,"Compaction failed:");tt_wait("Turn failed.");hp_pump(tt_pty,100);}
fn tt_compact_vm(mode,options){
    tt_start("compact-vm",options);tt_reply("mid compact\r","Mid-turn compaction kept the VM result: 42.");
    let data=tt_saved();let items=j_need(data,"items");let n=0;let i=0;
    while i<j_count(items){if qa_present(j_get(j_at(items,i),"observation")){n=n+1;}i=i+1;}
    h_assert(j_n(data,"compactions")==1 && n==1,"Mid-turn compaction repeated a program");tt_close();
    h_save(mode,"slow");tt_start("compact-vm-cancelled",options);tt_expect("mid compact\r","Compacting conversation...");
    tt_stop_work("Turn cancelled.");data=tt_saved();let messages=j_need(data,"messages");
    h_assert(qa_count_where(messages,"content","mid compact")==1 && !j_n(data,"compactions"),"Compaction cancellation changed pending prompt");
    tt_one_pair(messages);tt_close();qa_pass("Mid-turn compaction and cancellation preserve completed calls exactly once");
}
fn tt_compaction(){
    let env=h_env;tt_models("compact-cache","{\"models\":[{\"slug\":\"gpt-6.3-astra\",\"context_window\":100000,\"max_context_window\":200000}]}");
    let mode=qa_path("compact-mode");h_save(mode,"ok");h_setenv("COLLIE_FIXTURE_COMPACT_MODE",mode);
    let options=qa_words("--auto-compact 5000");tt_start("compact-history",0);tt_expect("/compact 5000\r","Auto-compact tokens: 5000");
    tt_reply("<Esc>Remember checkpoint memory\r","Remembered: checkpoint memory");tt_expect("grow context\r","Done.");tt_shows("Context 6100/95000 tok (last)");
    tt_reply("Recall\r","Recalled: checkpoint memory");h_assert(qa_count_where(tt_checkpoint(1),"role","assistant")==1,"Old assistant text retained");tt_shows("(est)");
    tt_expect("/compact\r","Conversation compacted.");hp_pump(tt_pty,150);let before=tt_checkpoint(2);
    h_save(mode,"slow");tt_expect("/compact\r","Compacting conversation...");tt_stop_work("Compaction stopped.");
    h_assert(qa_same(j_need(tt_saved(),"messages"),before),"Manual cancellation changed messages");
    let failures=qa_words("failure malformed");let i=0;while i<2{
        h_save(mode,h_at(failures,i));tt_compact_failure("/compact\r");
        h_assert(qa_same(j_need(tt_saved(),"messages"),before),"Failed compaction changed messages");i=i+1;
    }
    h_save(mode,"ok");tt_expect("/new\r/resume latest\r","Resumed saved conversation");tt_reply("Recall\r","Recalled: checkpoint memory");tt_close();
    failures=qa_words("failure nonreducing");i=0;
    while i<2{
        let error=h_at(failures,i);h_save(mode,error);tt_start(h_cat("auto-compact-",error),options);
        tt_expect("grow context\r","Done.");tt_compact_failure("Remember pending request\r");let data=tt_saved();let messages=j_need(data,"messages");
        h_assert(!j_n(data,"compactions") && !qa_find(messages,"type","compaction") && qa_find(messages,"content","Remember pending request"),"Automatic failure lost pending input");
        h_save(mode,"ok");tt_reply("Remember recovered request\r","Remembered: recovered request");tt_close();i=i+1;
    }
    tt_run(tt_worker,"compact-history",qa_words("--auto-compact 5000 --resume latest"));tt_wait("Resumed saved conversation");
    tt_reply("Recall\r","Recalled: checkpoint memory");tt_close();tt_start("recover-context",0);
    tt_expect("grow context\r","Done.");tt_reply("context exceeded\r","Recovered from context exhaustion.");tt_shows("1 compactions");tt_close();
    qa_pass("Automatic and manual checkpoints, failed or cancelled compaction, resume and exhaustion recovery");
    if tt_vm{tt_compact_vm(mode,options);}h_env=env;
}
fn tt_persistent(){
    tt_start("persistent",0);tt_expect("Remember prior turn\r","Done.");tt_send("persistent loop\r");
    tt_wait_ms("Waiting after 17 programs",30000);tt_expect("<Esc>","Turn cancelled.");let rows=j_need(tt_saved(),"messages");
    h_assert(j_count(rows)==38 && qa_count_where(rows,"role","user")==2 && qa_is(j_at(rows,0),"content","Remember prior turn") && qa_is(j_at(rows,2),"content","persistent loop") && qa_has(qa_last(rows),"content","Turn cancelled"),"Persistent turn lost prior history or duplicated a prompt");
    let i=3;while i<37{
        let call=j_at(rows,i);let result=j_at(rows,i+1);
        h_assert(qa_is(call,"type","custom_tool_call") && qa_is(result,"type","custom_tool_call_output") && qa_is(result,"call_id",j_s(call,"call_id")),"Persistent turn lost a pair");i=i+2;
    }
    tt_expect("/resume latest\r","Resumed saved conversation");tt_reply("Recall\r","Recalled: prior turn");tt_close();
    qa_pass("Cancellation and resume preserve 17 tool pairs and the prior conversation");
}
fn tt_code_row(){
    let frame=tt_frame();let i=1;
    while i<=28{
        let prefix=tt_keys(h_cat3("<Esc>[",h_int(i),";1H<Esc>[2K"));let at=h_find(frame,prefix);
        if at>=0{
            let start=frame+at+h_len(prefix);
            while load8(start)==27 && load8(start+1)==91 && h_find(start,"m")>=0{start=start+h_find(start,"m")+1;}
            if h_starts(start,"[+] Flexscript"){return h_int(i);}
        }
        i=i+1;
    }
    h_die("Collapsed heading missing");return 0;
}
fn tt_vm_tests(){
    tt_start("vm",0);tt_expect("host failure\r","Turn failed.");tt_wait("Fixture isolated VM could not start.");
    let result=tt_one_pair(j_need(tt_saved(),"messages"));h_assert(qa_same(j_need(result,"executed"),j_bool(0)),"Host failure reported success");
    tt_expect("/resume latest\r","Resumed saved conversation");tt_send("/new\r");tt_reply("failure\r","Recovered from the compiler error.");
    tt_shows("undefined function");tt_shows("<Esc>[33m");tt_reply("/new\rcode\r","42 is the actual VM result.");
    tt_shows("[+] Flexscript");tt_hides("fn main");tt_expect(tt_char(20),"[-] Flexscript");tt_wait("VM stdout:");tt_shows("fn main");tt_shows("42");
    tt_expect(tt_char(20),"[+] Flexscript");let row=tt_code_row();
    tt_expect(h_replace("<Esc>[<0;2;#M<Esc>[<0;2;#m","#",row),"[-] Flexscript");
    tt_expect("/code off\r","Code display: off");tt_hides("fn main");tt_expect("/code\r","Code display: on");tt_shows("fn main");
    tt_expect("/logs\r","Activity log");tt_send("<Esc>");tt_expect("/resume latest\r","Resumed saved conversation");tt_shows("VM stdout:");tt_close();
    qa_pass("VM failure, compiler diagnostics, expandable code, mouse input, activity log and restored observations");
}
fn tt_workspace(){
    let env=h_env;let mode=qa_path("workspace-mode");h_save(mode,"ok");
    h_setenv("CODEX_HOME",qa_dir("workspace-cache"));h_setenv("COLLIE_FIXTURE_COMPACT_MODE",mode);
    // Keep the worker alive after the final event. Done must guarantee
    // immediate access to the saved session and readiness for /resume.
    h_setenv("COLLIE_FIXTURE_SLOW_EXIT","1");
    tt_start("workspace-history",0);tt_reply("db seed\r","Workspace saved.");
    let files=tt_files();h_assert(h_count(files)==1,"Done appeared before the session was saved");let file=h_at(files,0);
    let name=qy_base(file);let session=h_slice(name,h_len(name)-5);let data=qa_load(file);
    h_assert(qa_is(j_need(j_at(j_need(data,"items"),1),"observation"),"stdout","stored\n"),"VM did not store workspace");
    let db=h_join(tt_history,h_cat3("workspaces/",session,".flexdb"));
    h_assert(h_starts(h_read(db),"FLEXDB") && (load64(qa_stat(db)+24)&511)==384,"Workspace format or permissions");
    tt_reply("db evolve\r","Schema evolved.");tt_expect("/compact\r","Conversation compacted.");
    h_assert(j_n(qa_load(file),"compactions")==1,"Missing compaction");tt_reply("db history\r","Archived seed request found.");
    tt_expect("/new\r","Ready.");tt_reply("db inspect\r","Workspace is empty.");tt_expect(h_cat3("/resume ",session,"\r"),"Resumed saved conversation");
    tt_reply("db recall\r","Workspace recalled.");let archive=j_need(qa_load(h_cat(db,".history.json")),"items");let i=0;let evolved=0;
    while i<j_count(archive){if qa_is(cj_get(j_at(archive,i),"observation"),"stdout","evolved\n"){evolved=1;}i=i+1;}
    h_assert(evolved && qa_is(j_at(archive,0),"content","db seed"),"Missing archived workspace result");tt_close();
    tt_run(tt_worker,"workspace-history",h_args("--resume",session,0,0,0,0));tt_wait("Resumed saved conversation");
    tt_reply("db recall\r","Workspace recalled.");tt_close();h_env=env;
    qa_pass("Workspace schema evolution, VM writes, archive compaction, new chat isolation and restart");
}
fn tt_production(){
    tt_run(tt_binary,"production",qa_words("--replay tests/fixtures/greeting.json"));tt_wait("Welcome to Collie");
    tt_reply("Hello\r","Hello! No program is needed.");tt_close();
    tt_run(tt_binary,"initial-task",qa_words("--tui Hello --replay tests/fixtures/greeting.json"));
    tt_wait("Hello! No program is needed.");tt_wait("Done.");tt_close();qa_pass("Production CLI automatic terminal and offline reply");
}
fn main(argc,argv){
    h_environment(argc,argv);let command=h_getenv("COLLIE_PTY_COMMAND");if command{return tt_exec(command);}
    let name=qy_base(load64(argv));let clip=h_getenv("COLLIE_TEST_CLIPBOARD");
    if clip && (h_equal(name,"wl-copy") || h_equal(name,"wl-paste")){return tt_clip_tool(name,clip);}
    qa_begin(argc,argv);tt_self=h_absolute(load64(argv));tt_binary=h_absolute(qa_opt("--binary","build/collie"));
    tt_vm=qa_arg("--vm");qa_profile(qa_dir("home"));h_setenv("XDG_STATE_HOME",qa_dir("state"));
    tt_worker=qa_path("fixture-collie");h_compile(qa_cc,"tests/tui-worker.flex",tt_worker);
    tt_defaults();tt_script();tt_chat();tt_cancel();tt_clipboard();tt_context();tt_limits();
    tt_compaction();if tt_vm{tt_persistent();tt_vm_tests();tt_workspace();}tt_production();return 0;
}
