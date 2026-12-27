// Only the desktop UI chooses a slot. The display API never passes a path
// or profile files into the VM. The service already owns desktop.lock.
fn box_profile_name(id){
    if id==1{return "personal";}
    if id==2{return "work";}
    return 0;
}
fn box_profile_root(){
    // Even an explicitly enabled offline replay must never use live logins.
    if box_offline{return h_join(sv_s("data"),"test-browser-profiles");}
    return h_join(sv_s("data"),"browser-profiles");
}
fn box_private_folder(path,create){
    if create{
        let r=syscall(83,path,448,0,0,0,0);
        if r && r!=-17{return 0;}
    }
    let st=sh_stat(path,0);
    return st && (load64(st+24)&0xf1ff)==0x41c0 &&
        (load64(st+28)&0xffffffff)==syscall(102,0,0,0,0,0,0);
}
fn box_profile_path(id,create){
    let name=box_profile_name(id);
    if !box_linux || !box_viewer || !name{return 0;}
    let data=sh_stat(sv_s("data"),0);
    if !data || (load64(data+24)&0xf012)!=0x4000 ||
        (load64(data+28)&0xffffffff)!=syscall(102,0,0,0,0,0,0){return 0;}
    let root=box_profile_root();
    // podman -v uses ':' to delimit the source, target and options.
    if h_has(root,":") || !box_private_folder(root,create){return 0;}
    let path=h_join(root,name);
    if !box_private_folder(path,create){return 0;}
    return path;
}
// An orphaned container can briefly outlive its service. The guest holds
// this directory lock until Firefox finishes shutting down.
fn box_profile_lock(path){
    let fd=syscall(2,path,0xb0000,0,0,0,0);
    if fd>=0 && syscall(73,fd,6,0,0,0,0){h_close(fd);return -1;}
    return fd;
}
fn box_profile_facts(data){
    if box_viewer && box_linux{
        let mask=0;
        if box_profile_path(1,0){mask=mask|1;}
        if box_profile_path(2,0){mask=mask|2;}
        sh_n(data,"box_profiles",mask);
    }
    return data;
}
fn box_profile_remove(id){
    if box_proc || sv_task(0){return box_status(box_owned(),"Stop the desktop and finish the current reply first.");}
    let path=box_profile_path(id,0);
    if !path{return box_status(0,"This Firefox profile is unavailable.");}
    let fd=box_profile_lock(path);
    if fd<0{return box_status(0,"Firefox is still using this profile. Try again after it closes.");}
    // Never follow browser-created links or cross into another filesystem.
    let ok=sv_run_process(h_args("/usr/bin/rm","-rf","--one-file-system","--",path,0),"/",15000);
    h_close(fd);
    if !ok{return box_status(0,"Couldn't clear all Firefox data. Try again.");}
    return box_status(0,"");
}
