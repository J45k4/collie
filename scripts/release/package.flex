// Use the updater's version rules, executable inventory and archive validator.
import "../../desktop/update-archive.flex";

fn rel_version(tag){
    if load8(tag)==118{return tag+1;}
    return tag;
}
fn rel_allowed(tag,latest,code){
    let version=collie_version();let current=ur_number(version);
    let prior=ur_number(rel_version(latest));
    if current<0 || prior<0 || code<1{return 0;}
    // An explicit rehearsal can test the already published version.
    if h_equal(tag,"rehearse"){
        if current==prior{return code==collie_android_version_code();}
    }else if !h_equal(rel_version(tag),version){return 0;}
    return current>prior && collie_android_version_code()>code;
}
fn rel_pack(out){
    let ver=collie_version();let folder=h_cat3("collie-",ver,"-linux-x86_64");
    let desktop=h_join(out,"desktop");let dest=h_join(out,folder);
    let archive=h_join(h_join(out,"candidate"),h_cat(folder,".tar.gz"));
    h_assert(!h_exists(dest),"Release staging directory already exists");
    h_mkdir(dest);
    let files=dr_programs();
    h_add(files,"collie");h_add(files,"collie-web");h_add(files,"web");
    h_add(files,"resources");h_add(files,"licenses");
    let copy=h_args("cp","-a","--",0,0,0);let i=0;
    while i<h_count(files){h_add(copy,h_join(desktop,h_at(files,i)));i=i+1;}
    h_add(copy,dest);h_ok(copy);
    h_save(h_join(dest,"README.md"),h_read("CHANGELOG.md"));
    let stamp=h_trim(h_out(h_ok(h_args("git","show","-s","--format=%ct","HEAD",0))));
    let tar=h_args("tar","--sort=name","--format=gnu","--owner=0","--group=0","--numeric-owner");
    h_add(tar,"--mode=u+rwX,go+rX,go-w");h_add(tar,h_cat("--mtime=@",stamp));
    h_add(tar,"-czf");h_add(tar,archive);h_add(tar,"-C");h_add(tar,out);h_add(tar,folder);
    h_ok(tar);
    let data=h_read(archive);let size=h_file_size;
    h_assert(size<=67108864 && dr_unpack(data,size,ver,0),"Linux archive rejected by the Collie updater");
    return 0;
}
fn main(argc,argv){
    h_environment(argc,argv);h_timeout=60000;
    if argc==2{return rel_pack(h_real(load64(argv+8)));}
    h_assert(argc==4,"Usage: package OUT | package TAG_OR_rehearse PREVIOUS_TAG PREVIOUS_CODE");
    let tag=load64(argv+8);let previous=load64(argv+16);let code=load64(argv+24);
    let n=h_number(code);
    h_assert(h_equal(h_int(n),code) && rel_allowed(tag,previous,n),
        "Expected the source version tag and an increase in both version and Android code");
    h_print(1,h_cat3(collie_version()," ",h_int(collie_android_version_code())));
    h_print(1,"\n");return 0;
}
