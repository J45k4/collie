// Offline fixtures. Never install into a real application or call GitHub.
import "../desktop/update-worker.flex";

fn ut_expect(value,phase){h_assert(h_equal(cj_text(value,"phase"),phase),j_dump(value));}
fn ut_entry(name){
    let out=sh_s(j_object(),"name",name);
    sh_s(out,"state","uploaded");sh_n(out,"size",400);
    sh_s(out,"browser_download_url",h_cat("https://github.com/J45k4/collie/releases/download/2.10.0/",name));
    return sh_s(out,"digest","sha256:0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef");
}
fn ut_policy(){
    h_assert(ur_number("2.10.0")>ur_number("2.9.999") && ur_number("10.0.0")>ur_number("9.19.2"),"Versions compared as strings");
    let bad=h_args("","-1.0.1","1.2","01.0.2","1.2.3.4","0.1.2-rc1");
    h_add(bad,"9999999.1.1");h_add(bad,"1..1");h_add(bad,"1.0.1/../file");
    let i=0;while i<h_count(bad){h_assert(ur_number(h_at(bad,i))<0,"Non-stable version accepted");i=i+1;}
    h_assert(!ur_delay(100,0,0) && !ur_delay(100,200,0) && ur_delay(100,90,0)==86399990 &&
        !ur_delay(86400001,1,0) && ur_delay(100,90,1)==3599990 && !ur_delay(3600001,1,1),"Update cadence");
    let release=c_json("{\"tag_name\":\"2.10.0\",\"prerelease\":false,\"draft\":false,\"assets\":[]}");
    let assets=cj_get(release,"assets");
    let apk=ut_entry("collie-2.10.0-android-arm64.apk");
    j_push(assets,ut_entry("SHA256SUMS"));j_push(assets,apk);
    ut_expect(ur_select(release,0,"2.9.1"),"invalid");
    j_push(assets,ut_entry("collie-2.10.0-linux-x86_64.tar.gz"));
    ut_expect(ur_select(release,1,"2.10.0"),"current");ut_expect(ur_select(release,0,"3.0.0"),"current");
    let selected=ur_select(release,0,"2.9.1");ut_expect(selected,"available");
    h_assert(h_equal(cj_text(selected,"url"),cj_text(j_at(assets,2),"browser_download_url")),"Wrong platform");
    let spec=sh_s(j_object(),"release",j_dump(release));let mobile=ur_mobile(spec);ut_expect(mobile,"available");
    h_assert(h_equal(cj_text(mobile,"url"),cj_text(apk,"browser_download_url")),"Wrong APK");
    sh_b(release,"draft",1);ut_expect(ur_select(release,1,"0.0.0"),"invalid");sh_b(release,"draft",0);
    sh_b(release,"prerelease",1);ut_expect(ur_select(release,1,"0.0.0"),"invalid");sh_b(release,"prerelease",0);
    sh_s(release,"tag_name","v2.10.0");ut_expect(ur_select(release,1,"0.0.0"),"invalid");
    sh_s(release,"tag_name","2.10.0");
    let fields=h_args("size","size","size","digest","digest","browser_download_url");h_add(fields,"state");
    let values=h_args(j_int(0),j_int(67108865),j_string("123"),cj_null(),j_string("sha256:deadbeef"),j_string("https://example.com/other.apk"));
    h_add(values,j_string("open"));i=0;
    while i<h_count(fields){
        let key=h_at(fields,i);let before=j_get(apk,key);j_set(apk,key,h_at(values,i));
        ut_expect(ur_select(release,1,"0.0.0"),"invalid");j_set(apk,key,before);i=i+1;
    }
    j_push(assets,apk);ut_expect(ur_select(release,1,"0.0.0"),"invalid");
    h_print(1,"PASS stable version ordering, daily checks, retry, platform, digest, size, URL and duplicate assets\n");
}
fn ut_tar(root,folder){
    let path=h_join(root,"fixture.tar.gz");
    h_ok(h_args("tar","-czf",path,"-C",root,folder));return h_read(path);
}
fn ut_fixture(root,folder){
    let path=h_join(root,folder);h_mkdir(path);
    let files=dr_programs();h_add(files,"web/index.html");h_add(files,"web/app.js");
    h_add(files,"web/client.js");h_add(files,"web/format.js");h_add(files,"web/app.css");
    h_add(files,"resources/collie/android/res/drawable-nodpi/collie_face.png");
    let i=0;while i<h_count(files){
        h_assert(sh_write_project(path,h_at(files,i),"updated",7),"Fixture creation");i=i+1;
    }
    h_assert(!syscall(88,"collie-desktop",h_join(path,"collie"),0,0,0,0) &&
        !syscall(88,"collie-desktop",h_join(path,"collie-web"),0,0,0,0),"Fixture links");
    return ut_tar(root,folder);
}
fn ut_staging(root){
    let folder="collie-99.0.0-linux-x86_64";let dir=h_join(root,"cache");h_mkdir(dir);
    let here=h_join(root,"collie-0.0.1-linux-x86_64");h_mkdir(here);
    h_save(h_join(here,"collie-desktop"),"old");h_save(h_join(here,"service-native"),"old");h_save(h_join(here,"README.md"),"old");
    h_save(h_join(here,"collie-tailnet"),"keep");h_save(h_join(here,"org.flexscript.Collie.desktop"),"keep");
    h_assert(dr_supported(here) && !dr_supported(root),"Installer target guard");
    let bytes=ut_fixture(root,folder);let size=h_file_size;let sha=h_sha_bytes(bytes,size);
    h_assert(dr_unpack(bytes,size,"99.0.0",0) && !dr_unpack(bytes,size,"98.0.0",0),"Bundle root validation");
    let asset=sh_s(ur_result("available"),"sha256",sha);sh_s(asset,"version","99.0.0");sh_n(asset,"size",size);
    sh_s(asset,"url","https://example.com/collie-99.0.0-linux-x86_64.tar.gz");
    h_assert(!dr_valid(asset),"Cached asset with the wrong source accepted");
    sh_s(asset,"url",ur_download("v99.0.0","collie-99.0.0-linux-x86_64.tar.gz"));
    let path=h_join(dir,"package.tar.gz");let prefs=h_join(dir,"state.json");
    let current=sh_b(j_object(),"current",1);sh_n(current,"last",sh_clock());sh_save_json(prefs,current);
    ut_expect(dr_job(here,dir,"auto","",""),"current");
    let disabled=dr_job(here,dir,"release_toggle","","");
    h_assert(!cj_int(disabled,"enabled") && !cj_int(dr_job(here,dir,"auto","",""),"enabled"),"Auto-download preference forgotten");
    let state=sh_b(j_object(),"disabled",1);j_set(state,"asset",asset);sh_save_json(prefs,state);
    h_save_bytes(path,bytes,size,384);
    ut_expect(dr_job(here,dir,"auto","",""),"ready");
    ut_expect(dr_job(here,dir,"release_later","99.0.0",sha),"ready");
    let saved=dr_job(here,dir,"auto","","");h_assert(cj_int(saved,"later") && !cj_int(saved,"enabled"),"Later lost on restart");
    ut_expect(dr_job(here,dir,"release_install","99.0.0","stale"),"error");
    store8(bytes,0);h_save_bytes(path,bytes,size,384);store8(bytes,31);
    ut_expect(dr_job(here,dir,"release_install","99.0.0",sha),"error");
    h_assert(!h_exists(path) && h_equal(h_read(h_join(here,"collie-desktop")),"old"),"Modified update accepted");
    h_save_bytes(path,bytes,size,384);sh_save_json(prefs,state);
    ut_expect(dr_job(here,dir,"release_install","99.0.0",sha),"installed");
    h_assert(!h_exists(path) && h_equal(h_read(h_join(here,"collie")),"updated") &&
        h_equal(h_read(h_join(here,"collie-web")),"updated") && h_equal(h_read(h_join(here,"collie-tailnet")),"keep") &&
        h_equal(h_read(h_join(here,"org.flexscript.Collie.desktop")),"keep"),"Incomplete update or missing local integration");
    let tree=h_join(root,folder);
    h_assert(!syscall(88,"../../outside",h_join(tree,"web/extra"),0,0,0,0),"Link fixture");
    let wrong=ut_tar(root,folder);h_assert(!dr_unpack(wrong,h_file_size,"99.0.0",0),"Unexpected symlink accepted");
    h_assert(!syscall(87,h_join(tree,"web/extra"),0,0,0,0,0),"Link fixture cleanup");
    h_assert(!syscall(86,h_join(tree,"engine"),h_join(tree,"web/link"),0,0,0,0),"Hard link fixture");
    wrong=ut_tar(root,folder);h_assert(!dr_unpack(wrong,h_file_size,"99.0.0",0),"Hard link accepted");
    h_assert(!syscall(87,h_join(tree,"web/link"),0,0,0,0,0),"Hard link cleanup");
    let traversal=h_join(root,"traversal.tar.gz");
    h_save(h_join(tree,"web/extra"),"extra");
    let tar=h_args("tar","-czf",traversal,"--transform=s,/web/extra$,/web/../extra,","-C",root);h_add(tar,folder);
    h_ok(tar);wrong=h_read(traversal);
    h_assert(!dr_unpack(wrong,h_file_size,"99.0.0",0),"Parent path accepted");
    h_assert(!syscall(87,h_join(tree,"engine"),0,0,0,0,0),"Incomplete fixture");
    wrong=ut_tar(root,folder);h_assert(!dr_unpack(wrong,h_file_size,"99.0.0",0),"Incomplete bundle accepted");
    h_print(1,"PASS deferred install, stale approval, post-download tampering, atomic swap, preserved integrations and archive checks\n");
}
fn main(argc,argv){
    h_environment(argc,argv);syscall(95,63,0,0,0,0,0);
    ut_policy();let root=h_temp();ut_staging(root);h_remove(root);return 0;
}
