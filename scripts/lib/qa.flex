// Common native test and example support. All child commands use argv arrays.
import "../../lib/state.flex";

global qa_argc=0;
global qa_argv=0;
global qa_out=0;
global qa_cc=0;
global qa_work=0;
global qa_checks=0;
global qa_memmem=0;

fn qa_arg(key){
    let i=1;while i<qa_argc{
        if h_equal(load64(qa_argv+i*8),key){return i;}
        i=i+1;
    }
    return 0;
}
fn qa_opt(key,fallback){
    let i=qa_arg(key);if !i{return fallback;}
    h_assert(i+1<qa_argc,h_cat("Missing value for ",key));
    return load64(qa_argv+i*8+8);
}
fn qa_line(text){h_print(1,text);h_print(1,"\n");return 0;}
fn qa_pass(text){j_push(qa_checks,j_string(text));return qa_line(h_cat("PASS ",text));}
fn qa_report(name){
    let report=j_object();let count=j_count(qa_checks);
    j_set(report,"checks",qa_checks);j_set(report,"count",j_int(count));
    j_save(h_join(qa_out,h_cat(name,"-report.json")),report);
    return qa_line(h_cat3(h_int(count)," checks passed for ",name));
}
fn qa_status(pid){
    let s=h_take(8);let r=syscall(61,pid,s,0,0,0,0);
    while r==-4{r=syscall(61,pid,s,0,0,0,0);}
    h_assert(r==pid,"Cannot wait for test child");
    if load64(s)&127{return 128+(load64(s)&127);}
    return (load64(s)>>8)&255;
}
fn qa_guard(){
    // The parent owns the temporary profile. It also removes it if a check
    // calls h_die, without cleaning paths derived from a test or a model.
    let pid=syscall(57,0,0,0,0,0,0);h_assert(pid>=0,"Cannot start isolated test");
    if !pid{syscall(157,1,9,0,0,0,0);return 0;}
    let result=qa_status(pid);
    h_remove(qa_work);syscall(231,result,0,0,0,0,0);
}
fn qa_begin(argc,argv){
    h_environment(argc,argv);qa_argc=argc;qa_argv=argv;
    qa_out=h_absolute(qa_opt("--out","build/collie-desktop"));
    qa_cc=h_absolute(qa_opt("--compiler","build/compiler"));
    qa_work=h_temp();qa_guard();qa_checks=j_array();
    return 0;
}
fn qa_headless(){
    h_setenv("COLLIE_HEADLESS","1");h_setenv("SDL_VIDEODRIVER","dummy");
    h_setenv("DISPLAY",0);h_setenv("WAYLAND_DISPLAY",0);h_setenv("FLEX_GUI_BACKEND",0);
}
fn qa_profile(dir){
    h_mkdir(dir);h_setenv("HOME",dir);h_setenv("XDG_CONFIG_HOME",h_join(dir,".config"));
    h_setenv("XDG_DATA_HOME",h_join(dir,".local/share"));h_setenv("XDG_CACHE_HOME",h_join(dir,".cache"));
    h_setenv("CODEX_HOME",0);h_setenv("OPENAI_API_KEY",0);h_setenv("COLLIE_AUTH",0);
}
fn qa_bin(name){return h_join(qa_out,name);}
fn qa_path(name){return h_join(qa_work,name);}
fn qa_dir(name){let path=qa_path(name);h_mkdir(path);return path;}
fn qa_append(args,more){let i=0;while i<h_count(more){h_add(args,h_at(more,i));i=i+1;}return args;}
fn qa_pair(args,key,value){h_add(args,key);h_add(args,value);return args;}
fn qa_load(path){return c_json(h_read(path));}
fn qa_copy(src,dest){let data=h_read(src);h_save_bytes(dest,data,h_file_size,384);return 0;}
fn qa_random(size){
    let raw=h_take(size);h_assert(syscall(318,raw,size,0,0,0,0)==size,"System randomness unavailable");return h_hex(raw,size);
}
fn qa_suffix(text,suffix){let n=h_len(text)-h_len(suffix);return n>=0 && h_equal(text+n,suffix);}
fn qa_lines(text){
    let rows=h_vec();let i=0;let start=0;
    while load8(text+i){if load8(text+i)==10{if i>start{h_add(rows,h_slice(text+start,i-start));}start=i+1;}i=i+1;}
    if i>start{h_add(rows,h_slice(text+start,i-start));}return rows;
}
fn qa_str(obj,key,text){j_set(obj,key,j_string(text));return obj;}
fn qa_num(obj,key,n){j_set(obj,key,j_int(n));return obj;}
fn qa_flag(obj,key,v){j_set(obj,key,j_bool(v));return obj;}
fn qa_is(obj,key,value){return h_equal(cj_text(obj,key),value);}
fn qa_has(obj,key,part){return h_has(cj_text(obj,key),part);}
fn qa_one(item){let a=j_array();j_push(a,item);return a;}
fn qa_last(a){h_assert(a && j_kind(a)==3 && j_count(a)>0,"Expected a nonempty array");return j_at(a,j_count(a)-1);}
fn qa_find(a,key,text){
    if !a || j_kind(a)!=3{return 0;}
    let i=0;while i<j_count(a){let item=j_at(a,i);if qa_is(item,key,text){return item;}i=i+1;}return 0;
}
fn qa_merge(dest,src){
    if !src || j_kind(src)!=4{return dest;}
    let v=j_value(src);let i=0;while i<h_count(v){
        let pair=h_at(v,i);j_set(dest,load64(pair),load64(pair+8));i=i+1;
    }
    return dest;
}
fn qa_read_n(fd,p,n){
    let at=0;while at<n{
        let r=syscall(0,fd,p+at,n-at,0,0,0);
        if r>0{at=at+r;}else if r!=-4{return at;}
    }
    return at;
}
fn qa_until(p,text,ms){
    let end=net_now()+ms;
    while !h_has(h_out(p),text) && !h_has(h_err(p),text){
        if h_pump(p,10) || net_now()>=end{return h_has(h_out(p),text) || h_has(h_err(p),text);}
    }
    return 1;
}
fn qa_wait(p,ms){
    let end=net_now()+ms;
    while h_status(p)==-999 && net_now()<end{h_pump(p,10);}
    if h_status(p)==-999{h_stop(p);h_die("Timed out waiting for child");}
    return h_wait(p);
}
fn qa_finish(p){
    if !p{return 0;}
    if h_status(p)==-999 && !h_pump(p,0){
        syscall(62,load64(p),15,0,0,0,0);let end=net_now()+3000;
        while net_now()<end && h_status(p)==-999{h_pump(p,10);}
    }
    h_stop(p);return 0;
}
// h_send closes stdin when the supplied buffer is exhausted. This variant
// supports binary and repeated writes to a long-running helper.
fn qa_write(p,data,size){
    let end=net_now()+h_timeout;let at=0;let fd=load64(p+32);
    while at<size{
        let n=syscall(1,fd,data+at,size-at,0,0,0);
        if n>0{at=at+n;}
        else if (n==-11 || n==-4) && net_now()<end{
            let poll=h_take(8);store64(poll,fd|(4<<32));syscall(7,poll,1,20,0,0,0);
        }else{h_die("Child input closed or timed out");}
    }
    return at;
}
fn qa_send(p,row){let s=h_cat(j_dump(row),"\n");return qa_write(p,s,h_len(s));}
fn qa_eof(p){h_close(load64(p+32));store64(p+32,-1);return 0;}
fn qa_port(){
    let fd=syscall(41,2,0x80001,0,0,0,0);h_assert(fd>=0,"Loopback sockets unavailable");
    let addr=h_zero(h_take(16),16);store64(addr,0x0100007f00000002);
    let len=h_take(8);store64(len,16);
    h_assert(syscall(49,fd,addr,16,0,0,0)==0 && syscall(51,fd,addr,len,0,0,0)==0,"Cannot reserve loopback port");
    let port=load8(addr+2)*256+load8(addr+3);h_close(fd);return port;
}
fn qa_tool(source,id){
    let tool=c_json("{\"type\":\"custom_tool_call\",\"name\":\"flexscript\",\"status\":\"completed\"}");
    qa_str(tool,"id",h_cat("ctc_",id));qa_str(tool,"call_id",h_cat("call_",id));return qa_str(tool,"input",source);
}
fn qa_message(text){
    let msg=c_json("{\"type\":\"message\",\"role\":\"assistant\"}");
    let content=qa_str(j_object(),"type","output_text");qa_str(content,"text",text);
    j_set(msg,"content",qa_one(content));return msg;
}
fn qa_done(item){
    let result=qa_str(j_object(),"type","response.completed");let response=qa_str(j_object(),"status","completed");
    j_set(response,"output",qa_one(item));j_set(result,"response",response);return result;
}
fn qa_result(messages){
    let results=j_array();let i=0;while i<j_count(messages){
        let m=j_at(messages,i);if qa_is(m,"type","custom_tool_call_output"){j_push(results,c_json(j_s(m,"output")));}
        i=i+1;
    }
    return results;
}

fn qa_b64(p,n){
    h_assert(n>=0 && n<=33554432,"Invalid base64 length");let size=((n+2)/3)*4;
    let out=h_take(size+1);let lib=ffi_open("libcrypto.so.3");h_assert(lib,"OpenSSL 3 required");
    let encode=ffi_symbol(lib,"EVP_EncodeBlock");
    h_assert(encode && ffi_call_i32(encode,out,p,n,0,0,0)==size,"Base64 encoding failed");return out;
}
fn qa_base64url(text){
    let out=h_replace(h_replace(qa_b64(text,h_len(text)),"+","-"),"/","_");return h_replace(out,"=","");
}
fn qa_stat(path){
    let stat=h_take(144);h_assert(syscall(4,path,stat,0,0,0,0)==0,h_cat("Missing file ",path));return stat;
}
fn qa_size(path){return load64(qa_stat(path)+48);}
fn qa_private(path){h_assert(!(load64(qa_stat(path)+24)&63),h_cat("Expected private permissions on ",path));}
fn qa_engine(op,root,request){
    if !j_get(request,"config"){
        let config=qa_str(j_object(),"workspace_file",h_join(root,"agent.flexdb"));
        j_set(request,"config",qa_str(config,"files_directory",h_join(root,"files")));
    }
    let args=h_args(qa_bin("engine"),h_int(op),root,qa_bin("broker.so"),0,0);
    let p=h_check(h_wait(h_spawn(args,j_dump(request),0)),0,0);return c_json(h_out(p));
}

fn qa_words(words){
    let result=h_vec();let i=0;let start=0;
    while i<=h_len(words){
        if load8(words+i)<=32{if i>start{h_add(result,h_slice(words+start,i-start));}start=i+1;}
        i=i+1;
    }
    return result;
}
fn qa_cc_fixture(name,src,packages){
    let binary=qa_path(name);let args=h_args("cc","-Wall","-O2",src,"-o",binary);
    if packages{
        let pkg=h_args("pkg-config","--cflags","--libs",0,0,0);qa_append(pkg,qa_words(packages));
        qa_append(args,qa_words(h_out(h_ok(pkg))));
    }
    h_ok(args);return binary;
}
fn qa_await(path,ms){
    let end=net_now()+ms;while !h_exists(path) && net_now()<end{h_sleep(20);}
    h_assert(h_exists(path),h_cat("Timeout waiting for ",path));
}

fn qa_same(a,b){
    if a==b{return 1;}
    if !a || !b || j_kind(a)!=j_kind(b){return 0;}
    let kind=j_kind(a);let left=j_value(a);let right=j_value(b);
    if kind==2 || kind==6{return h_equal(left,right);}
    if kind!=3 && kind!=4{return left==right;}
    if h_count(left)!=h_count(right){return 0;}
    let i=0;while i<h_count(left){
        let item=h_at(left,i);
        if kind==3{if !qa_same(item,h_at(right,i)){return 0;}}
        else if !qa_same(load64(item+8),j_get(b,load64(item))){return 0;}
        i=i+1;
    }
    return 1;
}
fn qa_prefix(a,expected,extra){
    if j_count(a)!=j_count(expected)+extra{return 0;}
    let i=0;while i<j_count(expected){if !qa_same(j_at(a,i),j_at(expected,i)){return 0;}i=i+1;}
    return 1;
}
fn qa_now(){return syscall(201,0,0,0,0,0,0);}
fn qa_turn(item){return j_set(j_object(),"events",qa_one(qa_done(item)));}
fn qa_main(items){return j_set(j_object(),"main",items);}

fn qa_contains(data,size,needle){
    if !qa_memmem{qa_memmem=ffi_symbol(ffi_open("libc.so.6"),"memmem");h_assert(qa_memmem,"memmem unavailable");}
    return ffi_call(qa_memmem,data,size,needle,h_len(needle),0,0)!=0;
}
fn qa_file_has(path,needle){
    let mark=h_mark();let data=h_read(path);let has=qa_contains(data,h_file_size,needle);h_reset(mark);return has;
}
fn qa_done_usage(item){
    let done=qa_done(item);j_set(j_need(done,"response"),"usage",c_json("{\"input_tokens\":20,\"output_tokens\":10,\"total_tokens\":30}"));
    return done;
}

fn qa_present(value){
    if !value || !j_kind(value){return 0;}
    let kind=j_kind(value);
    if kind==3 || kind==4{return h_count(j_value(value))>0;}
    if kind==2{return h_len(j_value(value))>0;}
    return j_value(value)!=0;
}
fn qa_count_where(rows,key,value){
    let n=0;let i=0;
    while i<j_count(rows){if qa_is(j_at(rows,i),key,value){n=n+1;}i=i+1;}
    return n;
}
