// Public tools and emulator peers are native executables. Shared modules
// live in subdirectories and are compiled only through their entry points.
import "../flexscript/scripts/lib/build.flex";

fn bt_build(compiler,out,dir){
    let files=h_entries(dir);let i=0;let count=0;
    while i<h_count(files){
        let file=h_at(files,i);let n=h_len(file)-5;
        if n>0 && h_equal(file+n,".flex") && !h_equal(file,"build-tools.flex"){
            h_compile(compiler,h_join(dir,file),h_join(out,h_slice(file,n)));count=count+1;
        }
        i=i+1;
    }
    return count;
}
fn main(argc,argv){
    h_environment(argc,argv);
    let compiler=h_real(b_option(argc,argv,"--compiler","build/compiler"));
    let out=b_option(argc,argv,"--out","build/tools");h_mkdir(out);
    let count=bt_build(compiler,out,"scripts")+bt_build(compiler,out,"scripts/fixtures");
    h_compile(compiler,"tests/tui.flex",h_join(out,"test-tui"));
    h_compile(compiler,"examples/linux-desktop/run.flex",h_join(out,"collie-linux-demo"));
    h_print(1,h_cat(h_int(count+2)," Collie tools built\n"));return 0;
}
