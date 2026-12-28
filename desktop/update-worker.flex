// Runs in a short-lived child of the local window. The chat engine, remote
// clients and background web service have no updater command or installer.
import "update-archive.flex";
fn dr_owned(path,mask){
    let st=sh_stat(path,0);
    return st && (load64(st+24)&(61440|mask))==16384 && (load64(st+28)&0xffffffff)==syscall(102,0,0,0,0,0,0);
}
fn dr_supported(here){
    let home=h_getenv("HOME");
    if !home || load8(home)!=47 || !dr_owned(here,18) || !h_exists(h_join(here,"service-native")){return 0;}
    if h_equal(here,h_join(home,".local/opt/collie")){return 1;}
    // An extracted bundle keeps its original directory name across upgrades.
    let name=sh_leaf(here);let suffix="-linux-x86_64";let n=h_len(name)-h_len(suffix);
    return n>7 && h_starts(name,"collie-") && h_equal(name+n,suffix) && ur_number(h_slice(name+7,n-7))>=0 &&
        h_exists(h_join(here,"README.md")) && !h_exists(h_join(here,"desktop-generated.flex"));
}
fn dr_directory(here){
    let root=h_getenv("XDG_STATE_HOME");
    if !h_len(root) || load8(root)!=47{root=h_join(h_getenv("HOME"),".local/state");}
    let path=h_join(h_join(root,"collie/updates"),h_sha_bytes(here,h_len(here)));
    h_mkdir(path);if !dr_owned(path,63){return 0;}return path;
}
fn dr_error(text){return sh_s(ur_result("error"),"detail",text);}
fn dr_send(value){h_print(1,h_cat(j_dump(value),"\n"));return 0;}
fn dr_fetch(dir,url,limit,asset){
    // No shell, user curlrc, saved credentials, chat headers or model proxy.
    let path=h_join(dir,"download.part");syscall(87,path,0,0,0,0,0);
    let args=h_args("/usr/bin/curl","-q","--silent","--fail","--proto","=https");
    if asset{h_add(args,"--location");h_add(args,"--proto-redir");h_add(args,"=https");h_add(args,"--max-redirs");h_add(args,"3");}
    h_add(args,"--user-agent");h_add(args,h_cat("Collie/",collie_version()));
    h_add(args,"--connect-timeout");h_add(args,"10");h_add(args,"--max-time");h_add(args,"120");
    h_add(args,"--max-filesize");h_add(args,h_int(limit));h_add(args,"--write-out");h_add(args,"%{http_code}");
    h_add(args,"--output");h_add(args,path);h_add(args,"--");h_add(args,url);
    let proc=h_spawn(args,"",0);let bytes=0;
    if asset{
        // curl writes to a private file. Sample actual bytes, independently
        // of curl's terminal meter and the headers from any redirect.
        let last=0;
        dr_send(sh_n(sh_n(ur_result("downloading"),"size",limit),"received",0));
        while h_status(proc)==-999 && net_now()-load64(proc+80)<h_timeout{
            h_pump(proc,200);
            let st=sh_stat(path,0);
            if st && (load64(st+24)&61440)==32768{
                let n=load64(st+48);
                if n>last && n<=limit{
                    dr_send(sh_n(sh_n(ur_result("downloading"),"size",limit),"received",n));
                    last=n;
                }
            }
        }
    }
    h_wait(proc);
    if !h_status(proc) && h_equal(h_out(proc),"200"){bytes=sh_read_project(dir,"download.part",limit);}
    syscall(87,path,0,0,0,0,0);return bytes;
}
fn dr_valid(asset){
    let version=cj_text(asset,"version");let size=cj_get(asset,"size");
    if !h_equal(cj_text(asset,"phase"),"available") || ur_number(version)<=ur_number(collie_version()) ||
        !ur_sha(cj_text(asset,"sha256")) || !size || j_kind(size)!=1 || j_value(size)<1 || j_value(size)>67108864{return 0;}
    let name=h_cat3("collie-",version,"-linux-x86_64.tar.gz");let url=cj_text(asset,"url");
    return h_equal(url,ur_download(version,name)) || h_equal(url,ur_download(h_cat("v",version),name));
}
fn dr_digest(asset,bytes,n){
    return bytes && dr_valid(asset) && n==cj_int(asset,"size") && h_equal(h_sha_bytes(bytes,n),cj_text(asset,"sha256"));
}
fn dr_forget(dir,state){
    j_set(state,"asset",cj_null());sh_s(state,"later","");syscall(87,h_join(dir,"package.tar.gz"),0,0,0,0,0);
}
fn dr_ready(state,asset){
    let result=ur_result("ready");sh_s(result,"version",cj_text(asset,"version"));
    sh_s(result,"sha256",cj_text(asset,"sha256"));
    return sh_b(result,"later",h_equal(cj_text(state,"later"),cj_text(asset,"sha256")));
}
fn dr_check(dir,state,prior){
    let body=dr_fetch(dir,ur_latest(),524288,0);
    if !body || h_len(body)!=h_file_size{return dr_error("Couldn’t reach GitHub. Check your connection and try again.");}
    let latest=ur_select(sj_parse(body),0,collie_version());let phase=cj_text(latest,"phase");
    if h_equal(phase,"current"){dr_forget(dir,state);return latest;}
    if !h_equal(phase,"available"){return dr_error("GitHub has no verifiable Linux release for this build.");}
    if prior && h_equal(cj_text(prior,"sha256"),cj_text(latest,"sha256")) && h_equal(cj_text(prior,"version"),cj_text(latest,"version")){return dr_ready(state,prior);}
    let size=cj_int(latest,"size");let bytes=dr_fetch(dir,cj_text(latest,"url"),size,1);
    if !dr_digest(latest,bytes,h_file_size) || !dr_unpack(bytes,size,cj_text(latest,"version"),0){
        return dr_error("The Linux download didn’t pass verification. Check your connection and libarchive installation.");
    }
    if !sh_atomic(h_join(dir,"package.tar.gz"),bytes,size){return dr_error("Couldn’t save the update. Check your free space.");}
    j_set(state,"asset",latest);sh_s(state,"later","");return dr_ready(state,latest);
}
fn dr_action(here,dir,state,action,version,digest){
    let asset=cj_get(state,"asset");let cached=0;let problem=0;
    if dr_valid(asset){cached=sh_read_project(dir,"package.tar.gz",cj_int(asset,"size"));}
    if !dr_digest(asset,cached,h_file_size) || !dr_unpack(cached,cj_int(asset,"size"),cj_text(asset,"version"),0){
        if asset && j_kind(asset)==4{problem=ur_number(cj_text(asset,"version"))>ur_number(collie_version());}
        if problem{sh_n(state,"last",0);sh_b(state,"current",0);}
        dr_forget(dir,state);asset=0;
    }
    if h_equal(action,"release_install") || h_equal(action,"release_later"){
        if !asset || !h_equal(version,cj_text(asset,"version")) || !h_equal(digest,cj_text(asset,"sha256")){
            return dr_error("This download changed. Check for updates again.");
        }
        if h_equal(action,"release_later"){sh_s(state,"later",digest);return dr_ready(state,asset);}
        if !dr_swap(here,asset,cached){return dr_error("The update couldn’t be installed. Your current installation is unchanged.");}
        dr_forget(dir,state);sh_n(state,"last",0);return ur_result("installed");
    }
    if h_equal(action,"release_toggle"){sh_b(state,"disabled",!cj_int(state,"disabled"));}
    let manual=h_equal(action,"release_check");let now=sh_clock();
    if manual || (!cj_int(state,"disabled") && !ur_delay(now,cj_int(state,"last"),cj_int(state,"failed"))){
        let result=dr_check(dir,state,asset);let failed=h_equal(cj_text(result,"phase"),"error");
        sh_b(state,"current",h_equal(cj_text(result,"phase"),"current"));
        sh_n(state,"last",now);sh_b(state,"failed",failed);
        if !failed || !asset{return result;}
        if manual{let ready=dr_ready(state,asset);return sh_s(ready,"detail","Couldn’t refresh GitHub. The previously verified update is still available.");}
    }
    if asset{return dr_ready(state,asset);}
    if problem || cj_int(state,"failed"){return dr_error("Couldn’t verify an update. Check again when you’re online.");}
    if cj_int(state,"current") && !cj_int(state,"disabled"){return ur_result("current");}
    return ur_result("idle");
}
fn dr_job(here,dir,action,version,digest){
    let fd=syscall(2,dir,0xb0000,0,0,0,0);
    if fd<0 || syscall(73,fd,6,0,0,0,0)<0{h_close(fd);return dr_error("Another Collie window is checking for updates.");}
    let path=h_join(dir,"state.json");let state=sh_read_json(path,j_object(),8192);
    if !state || j_kind(state)!=4{state=j_object();}
    let result=dr_action(here,dir,state,action,version,digest);
    if !sh_save_json(path,state) && !h_equal(cj_text(result,"phase"),"installed"){result=dr_error("Couldn’t save update settings.");}
    sh_b(result,"enabled",!cj_int(state,"disabled"));
    sh_n(result,"delay",ur_delay(sh_clock(),cj_int(state,"last"),cj_int(state,"failed")));
    h_close(fd);return result;
}
fn dr_worker(argc,argv){
    h_environment(argc,argv);h_timeout=130000;syscall(95,63,0,0,0,0,0);
    let exe=h_real("/proc/self/exe");let here=h_dir(exe);
    let parent=sh_real(h_cat3("/proc/",h_int(syscall(110,0,0,0,0,0,0)),"/exe"));
    if argc!=5 || !h_equal(parent,h_join(here,"collie-desktop")){return 2;}
    if !dr_supported(here){
        return dr_send(sh_s(ur_result("unsupported"),"detail","This is a development or managed build. Update it from its original source."));
    }
    let dir=dr_directory(here);if !dir{return 1;}
    return dr_send(dr_job(here,dir,load64(argv+16),load64(argv+24),load64(argv+32)));
}
