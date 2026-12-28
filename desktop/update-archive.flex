// Read the verified bytes through libarchive. Never ask an extractor to
// interpret paths, symlinks, ownership or permission bits on our behalf.
import "host/system.flex";
import "../lib/updates.flex";
global dr_archive=0;
fn dr_lib(name,a,b,c){return ffi_call(ffi_symbol(dr_archive,name),a,b,c,0,0,0);}
fn dr_programs(){
    let files=h_args("collie-desktop","engine","service-native","broker.so","local.so","ui-host");
    h_add(files,"collie-askpass");h_add(files,"collie-pair");h_add(files,"admin.so");
    h_add(files,"phone-device");h_add(files,"container-device");h_add(files,"container-start");
    h_add(files,"media.so");h_add(files,"collie-stream");h_add(files,"web-http.so");return files;
}
fn dr_program(files,name){
    let i=0;while i<h_count(files){if h_equal(name,h_at(files,i)){return 1;}i=i+1;}return 0;
}
fn dr_resource(name){
    return h_equal(name,"README.md") || h_starts(name,"web/") || h_starts(name,"licenses/") || h_starts(name,"resources/collie/");
}
fn dr_entry(reader,dir,name,executable,size,buffer){
    let fd=-1;
    if dir{
        let parent=sh_parent(dir,name,1);if parent<0{return 0;}
        let mode=384;if executable{mode=448;}
        fd=syscall(257,parent,sh_leaf(name),0xa00c1,mode,0,0);h_close(parent);
        if fd<0{return 0;}
    }
    let left=size;let ok=1;
    while ok && left>0{
        let n=dr_lib("archive_read_data",reader,buffer,65536);
        if n<1 || n>left || (dir && h_write(fd,buffer,n)!=n){ok=0;}else{left=left-n;}
    }
    if dir{if syscall(74,fd,0,0,0,0,0)<0{ok=0;}h_close(fd);}
    return ok;
}
fn dr_contents(reader,version,dir){
    let prefix=h_cat3("collie-",version,"-linux-x86_64/");
    let files=dr_programs();let seen=j_object();let entry=h_take(8);let buffer=h_take(65536);
    let count=0;let total=0;let result=0;
    while !result{
        result=dr_lib("archive_read_next_header",reader,entry,0);
        if !result{
            count=count+1;if count>512{return 0;}
            let item=load64(entry);let path=dr_lib("archive_entry_pathname",item,0,0);
            if !path || !h_starts(path,prefix) || dr_lib("archive_entry_hardlink",item,0,0){return 0;}
            let raw=path+h_len(prefix);let name=h_slice(raw,h_len(raw));
            let kind=dr_lib("archive_entry_filetype",item,0,0)&61440;
            if kind==16384{
                // Directories are created only as parents of accepted files.
                let n=h_len(name);if n && load8(name+n-1)==47{n=n-1;}
                if n && !sh_relative(h_slice(name,n)){return 0;}
            }else{
                if !sh_relative(name) || j_get(seen,name){return 0;}
                j_set(seen,name,j_bool(1));
                if kind==40960{
                    let target=dr_lib("archive_entry_symlink",item,0,0);
                    if (!h_equal(name,"collie") && !h_equal(name,"collie-web")) || !target || !h_equal(target,"collie-desktop"){return 0;}
                }else{
                    let program=dr_program(files,name);let size=dr_lib("archive_entry_size",item,0,0);
                    if kind!=32768 || (!program && !dr_resource(name)) || size<=0 || size>67108864{return 0;}
                    total=total+size;
                    if total>268435456 || !dr_entry(reader,dir,name,program,size,buffer){return 0;}
                }
            }
        }
    }
    if result!=1{return 0;}
    h_add(files,"collie");h_add(files,"collie-web");h_add(files,"web/index.html");h_add(files,"web/app.js");
    h_add(files,"web/client.js");h_add(files,"web/format.js");h_add(files,"web/app.css");
    h_add(files,"resources/collie/android/res/drawable-nodpi/collie_face.png");
    let i=0;while i<h_count(files){if !j_get(seen,h_at(files,i)){return 0;}i=i+1;}
    return !dir || (!syscall(88,"collie-desktop",h_join(dir,"collie"),0,0,0,0) &&
        !syscall(88,"collie-desktop",h_join(dir,"collie-web"),0,0,0,0));
}
fn dr_unpack(bytes,n,version,dir){
    if !dr_archive{dr_archive=ffi_open("libarchive.so.13");}
    if !dr_archive{return 0;}
    let reader=dr_lib("archive_read_new",0,0,0);if !reader{return 0;}
    let ok=!dr_lib("archive_read_support_filter_gzip",reader,0,0) &&
        !dr_lib("archive_read_support_format_tar",reader,0,0) &&
        !dr_lib("archive_read_open_memory",reader,bytes,n) && dr_contents(reader,version,dir);
    dr_lib("archive_read_free",reader,0,0);return ok;
}
fn dr_keep(here,dir,name){
    let path=h_join(here,name);let st=sh_stat(path,0);
    if !st{return 1;}
    // Existing local integration files stay outside the release's control.
    return (load64(st+24)&61440)==32768 && !syscall(86,path,h_join(dir,name),0,0,0,0);
}
fn dr_swap(here,asset,bytes){
    let backup=h_join(h_dir(here),h_cat3(".collie-previous-",collie_version(),h_cat("-",sh_id())));
    if syscall(83,backup,448,0,0,0,0)<0{return 0;}
    let ok=dr_unpack(bytes,cj_int(asset,"size"),cj_text(asset,"version"),backup) &&
        dr_keep(here,backup,"collie-tailnet") && dr_keep(here,backup,"org.flexscript.Collie.desktop");
    // Linux RENAME_EXCHANGE keeps the old installation intact. Running
    // windows and the user service can finish their work without a restart.
    if ok && !syscall(316,-100,backup,-100,here,2,0){return 1;}
    h_remove(backup);return 0;
}
