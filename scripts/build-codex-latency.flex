// Optional experiment. The pinned Collie SDK does not yet include WebSockets.
// Materialize only the upstream module in a private compiler search path,
// using the same TLS and UTF-8 modules as the rest of the Collie build.
import "../flexscript/scripts/lib/build.flex";

fn latency_module(dir,file){
    let rev="c6346d2ffeb88fc510d09417466eb626a4feb9d6";
    let name=h_cat3(rev,":libs/",file);
    let read=h_run(h_args("git","-C","flexscript","cat-file","blob",name));
    if h_status(read){return 0;}
    h_save(h_join(dir,file),h_out(read));return 1;
}
fn main(argc,argv){
    h_environment(argc,argv);
    let compiler=h_real(b_option(argc,argv,"--compiler","build/compiler"));
    let out=b_option(argc,argv,"--out","build/codex-latency");h_mkdir(out);
    let dir=h_real("flexscript/libs");let temp=0;
    if !h_exists(h_join(dir,"websocket.flex")){
        temp=h_temp();dir=h_join(temp,"libs");h_mkdir(h_join(dir,"websocket"));
        if !latency_module(dir,"websocket.flex") || !latency_module(dir,"websocket/protocol.flex") ||
            !latency_module(dir,"websocket/handshake.flex") || !latency_module(dir,"websocket/stream.flex"){
            h_remove(temp);h_die("Missing Flexscript WebSocket module. See docs/codex-latency.md.");
        }
        h_ok(h_args("ln","-s",h_real("flexscript/lib"),h_join(temp,"lib"),0,0));
        h_ok(h_args("ln","-s",h_real("flexscript/libs/unicode"),h_join(dir,"unicode"),0,0));
    }
    h_setenv("FLEXSCRIPT_LIB",dir);
    let binary=h_join(out,"codex-latency");
    let build=h_run(h_args(compiler,"scripts/experiments/codex-latency.flex","-o",binary,0,0));
    if temp{h_remove(temp);}
    h_check(build,0,0);h_print(1,h_cat3("Built ",binary,"\n"));return 0;
}
