import "http.flex";
fn wr_help(){
    h_print(1,"Collie Web\n  collie serve [--port 8789] [--origin https://hostname:port] [--auth /path/to/auth.json]\n  collie pair [--accounts]\n  collie revoke [--accounts]\nUse --accounts for model access from native Android instead of browser access.\nAll commands accept --data /path/to/private-data. The server always listens on 127.0.0.1.\nRepeat --origin for each HTTPS address served by your reverse proxy.\n");
    return 0;
}
fn wr_port(text){
    if h_len(text)>5 || !h_len(text) || load8(text)==48{return 0;}
    let i=0;while load8(text+i){let c=load8(text+i);if c<48 || c>57{return 0;}i=i+1;}
    let port=h_number(text);if port>65535{return 0;}return port;
}
fn wr_valid_origin(origin){
    if !h_starts(origin,"https://") || h_len(origin)<9 || h_len(origin)>270{return 0;}
    let i=8;let label=0;
    while load8(origin+i) && load8(origin+i)!=58{
        let c=load8(origin+i);
        if c==46{
            if !label || load8(origin+i-1)==45{return 0;}
            label=0;
        }else{
            if !((c>=48 && c<=57) || (c>=97 && c<=122) || (c==45 && label)){return 0;}
            label=label+1;if label>63{return 0;}
        }
        i=i+1;
    }
    if !label || load8(origin+i-1)==45 || i-8>253{return 0;}
    if !load8(origin+i){return origin;}
    let port=wr_port(origin+i+1);if !port{return 0;}
    if port==443{return h_slice(origin,i);}
    return origin;
}
fn wr_main(argc,argv){
    h_environment(argc,argv);syscall(95,63,0,0,0,0,0);
    let action="serve";let home=h_dir(h_real("/proc/self/exe"));let data=cl_home();let auth=0;let fixture=0;let port=8789;let origins=h_vec();let models=0;
    let i=1;if i<argc && !h_starts(load64(argv+8),"--"){action=load64(argv+8);i=i+1;}
    while i<argc{
        let arg=load64(argv+i*8);i=i+1;
        if h_equal(arg,"--help"){return wr_help();}
        if h_equal(arg,"--accounts"){
            h_assert(h_equal(action,"pair") || h_equal(action,"revoke"),"Use pair --accounts or revoke --accounts");
            models=1;
        }else{
        h_assert(i<argc,"Missing option value");let value=load64(argv+i*8);i=i+1;
        if h_equal(arg,"--data"){data=h_absolute(value);}
        else if h_equal(arg,"--auth"){auth=value;}
        else if h_equal(arg,"--fixture"){fixture=value;}
        else if h_equal(arg,"--port"){port=wr_port(value);}
        else if h_equal(arg,"--origin"){
            let origin=wr_valid_origin(value);
            h_assert(origin,"Use an exact HTTPS origin with a lowercase hostname and no path");
            h_add(origins,origin);
        }
        else{h_die("Unknown option. See collie --help.");}
        }
    }
    h_assert(!fixture || (!h_count(origins) && !auth),"Test fixtures are local only");
    h_assert(port>=1024,"Invalid port");
    web_access_init(data);
    if h_equal(action,"pair"){return web_new_code(models);}
    if h_equal(action,"revoke"){return web_revoke(models);}
    h_assert(h_equal(action,"serve"),"Use collie serve, pair or revoke.");
    let uname=h_zero(h_take(390),390);syscall(63,uname,0,0,0,0,0);wb_machine=uname+65;
    wr_init(home,port,origins);
    wb_start(home,fixture,auth);
    let running=1;let failed=0;let ready=0;
    while running{
        if !wb_tick(){failed=1;running=0;}
        else{
            if !ready && wb_seen{ready=1;h_print(2,h_cat3("Collie Web listening on http://",wr_loop,"\n"));}
            wr_flush(0);running=wr_loop_once();
        }
    }
    wr_flush(1);ffi_call(wr_close,0,0,0,0,0,0);wb_shutdown();
    if failed{h_print(2,"Collie host exited or did not respond. Check the package and private data directory.\n");}
    return failed;
}
