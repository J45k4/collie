// Resolve a visible, installed desktop entry using GIO. This runs as a
// short-lived copy of the service with no inherited application channels.
// The query is compared as data and never reaches a command or a URI.
import "system.flex";

fn sl_linux_match(gio,query){
    if !h_len(query) || h_len(query)>160 || !ffi_call_i32(ffi_symbol(gio,"g_utf8_validate"),query,-1,0,0,0,0){
        return sh_fail("Use a valid menu name or desktop ID.");
    }
    let fold=ffi_symbol(gio,"g_utf8_casefold");
    let name=ffi_symbol(gio,"g_app_info_get_name");let display=ffi_symbol(gio,"g_app_info_get_display_name");
    let getid=ffi_symbol(gio,"g_app_info_get_id");let show=ffi_symbol(gio,"g_app_info_should_show");
    let rows=ffi_call(ffi_symbol(gio,"g_app_info_get_all"),0,0,0,0,0,0);
    let target=ffi_call(fold,h_trim(query),-1,0,0,0,0);
    let winner=0;let best=0;let ties=j_array();let nearby=j_array();
    while rows{
        let app=load64(rows);rows=load64(rows+8);
        let id=ffi_call(getid,app,0,0,0,0,0);
        if id && h_len(id)<=160 && ffi_call_i32(show,app,0,0,0,0,0){
            let score=0;let folded=ffi_call(fold,id,-1,0,0,0,0);
            let title=ffi_call(name,app,0,0,0,0,0);let label=ffi_call(display,app,0,0,0,0,0);
            let normal=ffi_call(fold,title,-1,0,0,0,0);let shown=ffi_call(fold,label,-1,0,0,0,0);
            if h_equal(target,folded){score=3;}
            else if h_equal(target,normal) || h_equal(target,shown){score=2;}
            else if h_equal(h_cat(target,".desktop"),folded){score=1;}
            // Partial matches are hints only. Never activate a best guess.
            else if !winner && h_len(target)>=3 && j_count(nearby)<5 && h_len(title)<=160 &&
                (h_has(normal,target) || h_has(shown,target)){
                j_push(nearby,j_string(title));
            }
            if score>best{best=score;winner=app;ties=j_array();}
            if score && score==best && j_count(ties)<5{j_push(ties,j_string(id));}
        }
    }
    if !winner && j_count(nearby){return sh_fail(h_cat("No exact match. Possible Linux app names (untrusted labels): ",j_dump(nearby)));}
    if !winner{return sh_fail("No visible Linux app matched that name. Ask for its exact menu name or desktop ID.");}
    if j_count(ties)>1{return sh_fail(h_cat("More than one Linux app matches. Ask which one to use from ",j_dump(ties)));}
    return winner;
}
fn sl_linux_launch(query,workspace){
    let gio=ffi_open("libgio-2.0.so.0");if !gio{return sh_fail("GIO is unavailable on this desktop.");}
    let app=sl_linux_match(gio,query);if !app{return 0;}
    let file=ffi_call(ffi_symbol(gio,"g_desktop_app_info_get_filename"),app,0,0,0,0,0);
    let path=0;if file{path=sh_real(file);}
    let st=0;if path{st=sh_stat(path,0);}
    if !st || (load64(st+24)&0xf012)!=0x8000 || !h_len(workspace) || h_equal(workspace,"/") ||
        h_starts(path,h_cat(workspace,"/")){return sh_fail("Cannot launch an untrusted or workspace desktop entry.");}
    let uid=load64(st+28)&0xffffffff;
    if uid && uid!=syscall(102,0,0,0,0,0,0){return sh_fail("Desktop entry belongs to a different user.");}
    // Let GIO handle the launcher's own Exec fields or D-Bus activation.
    // No files, arguments or launch context are supplied by the program.
    if !ffi_call_i32(ffi_symbol(gio,"g_app_info_launch"),app,0,0,0,0,0){return sh_fail("Linux could not start that application.");}
    return 1;
}
fn sl_linux_helper(query,workspace){
    // Keep application output out of the service protocol and conversation.
    let reply=syscall(72,1,1030,3,0,0,0);let nullfd=syscall(2,"/dev/null",0x80002,0,0,0,0);
    if reply<0 || nullfd<0{return 1;}
    let i=0;while i<3{if syscall(33,nullfd,i,0,0,0,0)<0{return 1;}i=i+1;}h_close(nullfd);
    let out=j_object();
    if sl_linux_launch(query,workspace){sh_b(out,"ok",1);}else{sh_s(out,"error",se);}
    h_print(reply,j_dump(out));h_close(reply);return 0;
}
fn sl_linux_start(query){
    let args=h_args("/proc/self/exe","--launch-menu-app",query,sv_files(),0,0);
    let raw=sv_run_process(args,"/",8000);let result=0;
    if raw{result=sj_parse(raw);}se=0;
    if cj_int(result,"ok"){return 0;}
    if h_len(cj_text(result,"error")){return cj_text(result,"error");}
    return "Could not confirm the launch. Check the desktop before retrying.";
}
