import "source.flex";
import "streams/build.flex";
fn build_admin(out,source,name,shared){
    let temporary=h_cat3(h_join(out,name),".new-",h_int(syscall(39,0,0,0,0,0,0)));
    let args=h_args("cc","-O2","-Wall","-Wextra","-std=c11","-fstack-protector-strong");
    if shared{h_add(args,"-fPIC");h_add(args,"-shared");}
    h_add(args,source);h_add(args,"-o");h_add(args,temporary);
    if shared{h_add(args,"-lssl");h_add(args,"-lcrypto");}
    h_check(h_run(args),0,0);
    // Keep the installed helpers non-writable by other users even under a
    // collaborative build umask. They never have a setuid or setgid bit.
    h_assert(syscall(90,temporary,493,0,0,0,0)==0,"Cannot protect administrator adapter");
    h_assert(syscall(82,temporary,h_join(out,name),0,0,0,0)==0,"Cannot replace administrator adapter");
    return 0;
}
fn build_pairing(out){
    let script=h_read("desktop/admin/pair.sh");
    let temporary=h_join(out,h_cat("pair.new-",h_int(syscall(39,0,0,0,0,0,0))));
    h_save_bytes(temporary,script,h_file_size,493);
    h_assert(syscall(90,temporary,493,0,0,0,0)==0,"Cannot protect pairing tool");
    h_assert(syscall(82,temporary,h_join(out,"collie-pair"),0,0,0,0)==0,"Cannot replace pairing tool");
    return 0;
}
fn build_container(compiler,out){
    bf_compile(compiler,"desktop/container/device.flex",h_join(out,"container-device"),0);
    bf_compile(compiler,"desktop/container/start.flex",h_join(out,"container-start"),0);
    // Retire only the previous packaged launcher when rebuilding in place.
    let old=h_join(out,"container-start.py");
    if h_exists(old) && h_equal(h_sha(old),"b783826ae8fdd1b5a74ea86660ab038cdb21b70d0434a993619ae2fff9a16d37"){
        h_assert(syscall(87,old,0,0,0,0,0)==0,"Cannot retire previous container launcher");
    }
}
fn main(argc,argv){h_environment(argc,argv);h_assert(h_exists("desktop/main.flex"),"Run from the Collie repository root");let compiler=h_real(b_option(argc,argv,"--compiler","build/compiler"));let directory=b_option(argc,argv,"--out","build/collie-desktop");h_mkdir(directory);let out=h_real(directory);build_pairing(out);build_container(compiler,out);build_streams(compiler,out);build_admin(out,"desktop/admin/askpass.c","collie-askpass",0);build_admin(out,"desktop/admin/broker.c","admin.so",1);bf_lower(compiler,out);let exports=bf_exports;let engine=bf_engine(out);bf_exports=exports;bf_surfaces();bf_flatten(h_args("desktop/main.flex",0,0,0,0,0));let desktop=h_join(out,"desktop-generated.flex");h_save(desktop,h_cat(h_data(bf_globals),h_data(bf_functions)));let broker=bf_broker(out);let temporary=h_join(out,h_cat("broker.new-",h_int(syscall(39,0,0,0,0,0,0))));let args=h_args("cc","-shared","-fPIC","-O2","-Wall","-Wextra");h_add(args,"-Wno-unused-variable");h_add(args,broker);h_add(args,"-o");h_add(args,temporary);h_check(h_run(args),0,0);h_assert(syscall(82,temporary,h_join(out,"broker.so"),0,0,0,0)==0,"Cannot replace broker");bf_compile(compiler,engine,h_join(out,"engine"),1);bf_compile(compiler,"desktop/ui-host.flex",h_join(out,"ui-host"),0);bf_compile(compiler,"desktop/service.flex",h_join(out,"service-native"),1);bf_compile(compiler,desktop,h_join(out,"collie-desktop"),0);bf_resources(out);let link=h_join(out,h_cat("collie.new-",h_int(syscall(39,0,0,0,0,0,0))));syscall(87,link,0,0,0,0,0);h_assert(syscall(88,"collie-desktop",link,0,0,0,0)==0 && syscall(82,link,h_join(out,"collie"),0,0,0,0)==0,"Cannot replace launcher");h_print(1,h_cat("Built ",h_join(out,"collie\n")));return 0;}
