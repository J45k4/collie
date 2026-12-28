// Stateless UI reducer and session summaries. The isolated updater runs only
// under an explicit flag from the local desktop, never through UI JSON.
import "../ui/app.flex";
import "update-worker.flex";
extend "../flexscript/libs/ui/syntax.flex";
fn main(argc,argv){
    if argc>1 && h_equal(load64(argv+8),"--release-worker"){return dr_worker(argc,argv);}
    let text=alloc(8388609);let n=0;let more=1;while more && n<8388608{let k=syscall(0,0,text+n,8388608-n,0,0,0);if k>0{n=n+k;}else if k!=-4{more=0;}}store8(text+n,0);h_print(1,j_dump(cu_ui_host(c_json(text))));return 0;}
