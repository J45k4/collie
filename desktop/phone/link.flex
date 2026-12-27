// Select exactly one authorized device on the local Android debugging server.
// The only device service used is Collie's single-session local socket.
// No forward rule, shell command or device discovery is needed.
import "../../flexscript/scripts/lib/host.flex";
import "target.flex";
fn phone_read(fd,out,n,until){
    let pos=0;while pos<n{
        let got=tcp_read(fd,out+pos,n-pos,until);
        if got<=0 || net_now()>until{return 0;}pos=pos+got;
    }
    return 1;
}
fn phone_service(fd,service,until){
    let n=h_len(service);let size=h_take(2);store8(size,n>>8);store8(size+1,n);
    let status=h_take(4);
    return tcp_write(fd,h_cat(h_hex(size,2),service),n+4,until) &&
        phone_read(fd,status,4,until) && h_bytes(status,"OKAY",4);
}
fn phone_connect(serial,port,device){
    if !phone_target(serial,port){return -1;}
    let fd=tcp_connect("127.0.0.1",port,1500);if fd<0{return -1;}
    let until=net_now()+2500;
    // Neither endpoint falls back to the other. The phone and the desktop
    // user must independently choose the same scope.
    let endpoint="localabstract:org.flexscript.collie.share.v1";
    if device{endpoint="localabstract:org.flexscript.collie.device.v1";}
    if phone_service(fd,h_cat("host:transport:",serial),until) &&
        phone_service(fd,endpoint,until){return fd;}
    tcp_close(fd);return -1;
}
fn phone_u32(p){return (load8(p)<<24)|(load8(p+1)<<16)|(load8(p+2)<<8)|load8(p+3);}
// The command is one 544-byte local control record. Android replies with a
// CAP1 header, status, JPEG size and optional 540x960 JPEG.
fn phone_exchange(fd,packet,frame){
    let until=net_now()+3600;
    if !tcp_write(fd,packet,544,until){return -1;}
    return phone_reply(fd,load64(packet+8),frame,until);
}
fn phone_reply(fd,op,frame,until){
    let head=h_take(12);
    if !phone_read(fd,head,12,until) || !h_bytes(head,"CAP1",4){return -1;}
    let ok=phone_u32(head+4);let n=phone_u32(head+8);
    if ok>1 || n>524288{return -1;}
    if op!=6{if n{return -1;}return ok;}
    if !ok || n<4 || !phone_read(fd,frame,n,until) || load8(frame)!=255 || load8(frame+1)!=216 ||
        load8(frame+n-2)!=255 || load8(frame+n-1)!=217{return -1;}
    return n;
}
