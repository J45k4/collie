import "../../flexscript/scripts/lib/host.flex";

// Keep stdout available for readiness and the control protocol. Do not pipe
// background processes through an undrained buffer, even for long sessions.
fn boot_child(args){
    let exe=h_executable(h_at(args,0));let pid=syscall(57,0,0,0,0,0,0);
    h_assert(pid>=0,"Cannot start desktop process");
    if !pid{
        syscall(157,1,9,0,0,0,0);h_restore_sigpipe();h_close_inherited();
        let null=syscall(2,"/dev/null",0,0,0,0,0);
        if null>=0{syscall(33,null,0,0,0,0,0);if null>2{h_close(null);}}
        syscall(33,2,1,0,0,0,0);
        syscall(59,exe,args+8,h_env,0,0,0);syscall(60,127,0,0,0,0,0);
    }
    return pid;
}
fn boot_alive(pid){return syscall(61,pid,0,1,0,0,0)==0;}
