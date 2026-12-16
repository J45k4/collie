// Test sockets are always private to the loopback interface.
import "qa.flex";
fn qn_port(fd){
    let sa=h_take(16);let n=h_take(8);store64(n,16);
    h_assert(!syscall(51,fd,sa,n,0,0,0) && (load64(sa)>>32)==0x0100007f,"Expected IPv4 loopback");
    return load8(sa+2)*256+load8(sa+3);
}
fn qn_udp(){
    let fd=syscall(41,2,0x80802,0,0,0,0);let addr=h_zero(h_take(16),16);store64(addr,0x0100007f00000002);
    h_assert(fd>=0 && !syscall(49,fd,addr,16,0,0,0),"Cannot bind private UDP socket");return fd;
}
fn qn_listener(){
    let fd=tcp_listen("127.0.0.1","0",16);h_assert(fd>=0,"Cannot bind private TCP socket");return fd;
}
fn qn_child(){
    let parent=syscall(39,0,0,0,0,0,0);let pid=syscall(57,0,0,0,0,0,0);
    h_assert(pid>=0,"Cannot start fixture");
    if !pid{
        syscall(157,1,9,0,0,0,0);
        if syscall(110,0,0,0,0,0,0)!=parent{syscall(231,1,0,0,0,0,0);}
    }
    return pid;
}
fn qn_kill(pid){if pid>0{syscall(62,pid,15,0,0,0,0);qa_status(pid);}return 0;}
fn qn_read(fd,buf,n,until){
    let i=0;while i<n{let got=tcp_read(fd,buf+i,n-i,until);if got<=0{return 0;}i=i+got;}
    return 1;
}
fn qn_timeout(fd,seconds){
    let time=h_zero(h_take(16),16);store64(time,seconds);
    h_assert(!syscall(54,fd,1,20,time,16,0) && !syscall(54,fd,1,21,time,16,0),"Cannot set socket timeouts");
    h_assert(!syscall(72,fd,4,0,0,0,0),"Cannot use blocking mode");return fd;
}
