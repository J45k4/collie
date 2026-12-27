// The CLI host never reads ChatGPT credentials. Keep just its provider
// subprocess across tool calls, with one bounded JSON line in each direction.
// The separate inherited display fd still carries live assistant text.
import "../flexscript/libs/tui/terminal.flex";
import "../lib/state.flex";

global cx_provider=0;
global cx_input=-1;
global cx_display=-1;
fn cx_read_request(){
    let output=h_buffer();let chunk=h_take(16384);
    while 1{
        let n=syscall(0,0,chunk,16384,0,0,0);
        if !n && !h_size(output){return 0;}
        if n!=-4{
            h_assert(n>0 && h_size(output)+n<=16777216,"Invalid or oversized provider request");
            h_append(output,chunk,n);
            if load8(chunk+n-1)==10{return c_json(h_data(output));}
        }
    }
    return 0;
}
fn cx_open(){
    let inherited=h_inherit_fd;let memory=h_child_memory;
    cx_display=syscall(72,1,0,3,0,0,0);h_assert(cx_display>=3,"cannot open user message channel");
    h_inherit_fd=cx_display;h_child_memory=1073741824;
    cx_provider=h_spawn(h_args("/proc/self/exe","--adapter","provider",0,0,0),0,0);
    h_child_memory=memory;h_inherit_fd=inherited;h_close(cx_display);
    // h_pump closes its writer at the end of each input. Retain the original
    // and give it a close-on-exec duplicate for each exchange.
    cx_input=load64(cx_provider+32);store64(cx_provider+32,-1);return 0;
}
fn cx_close(){
    if !cx_provider{return 0;}
    h_close(cx_input);cx_input=-1;
    store64(cx_provider+16,h_buffer());store64(cx_provider+24,h_buffer());
    store64(cx_provider+80,net_now());store64(cx_provider+56,0);
    let timeout=h_timeout;h_timeout=3000;h_wait(cx_provider);h_timeout=timeout;
    cx_provider=0;return 0;
}
// Poll before pumping, so we never sleep after a complete frame. h_pump's
// scratch space is allocated only on actual I/O or a watchdog tick.
fn cx_wait_reply(child,streaming){
    let output=load64(child+16);let errors=load64(child+24);let shown=0;let poll=h_take(24);
    while 1{
        store64(poll,(load64(child+32)&0xffffffff)|(4<<32));
        store64(poll+8,(load64(child+40)&0xffffffff)|(1<<32));
        store64(poll+16,(load64(child+48)&0xffffffff)|(1<<32));
        syscall(7,poll,3,500,0,0,0);h_pump(child,0);
        if streaming && h_size(errors)>shown{
            h_write(2,h_data(errors)+shown,h_size(errors)-shown);shown=h_size(errors);
        }
        if h_size(output) && load8(h_data(output)+h_size(output)-1)==10{return 1;}
        if h_status(child)!=-999 || load64(child+40)<0 || net_now()-load64(child+80)>285000{
            h_stop(child);h_die("host adapter failed (Codex provider stopped before its reply)");
        }
    }
    return 0;
}
// Decode outside the temporary worker arena. The parser owns its strings.
fn cx_parse(mark,text){
    let bytes=h_len(text)+1;let copy=alloc(bytes);h_assert(copy>0,"Cannot allocate adapter reply");
    h_copy(copy,text,bytes);tu_reset(mark);let reply=j_parse(copy);
    syscall(11,copy,bytes,0,0,0,0);return reply;
}
fn cx_exchange(config,operation,request){
    if !cx_provider{cx_open();}
    j_set(request,"operation",j_string(operation));j_set(request,"message_fd",j_int(cx_display));
    let mark=tu_mark();let data=h_cat(j_dump(request),"\n");let child=cx_provider;
    let input=syscall(72,cx_input,1030,3,0,0,0);h_assert(input>=0,"cannot open provider input");
    store64(child+16,h_buffer());store64(child+24,h_buffer());store64(child+32,input);
    store64(child+56,data);store64(child+64,h_len(data));store64(child+72,0);store64(child+80,net_now());
    cx_wait_reply(child,c_flag(config,"stream") && h_equal(operation,"model"));
    let text=h_out(child);store64(child+16,0);store64(child+24,0);store64(child+56,0);
    return cx_parse(mark,text);
}
