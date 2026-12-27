// Only compiled into the temporary test package. The private network
// namespace keeps this origin stable across otherwise unrelated containers.
fn test_site_reply(fd){
    let b=h_zero(h_take(8193),8193);let n=0;let end=net_now()+2000;
    while n<8192 && !h_has(b,"\r\n\r\n"){
        let next=tcp_read(fd,b+n,8192-n,end);if next<=0{return 0;}n=n+next;
    }
    let headers="HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nCache-Control: no-store\r\nConnection: close\r\n";
    let body="<!doctype html><body bgcolor=red>Guest";
    if h_starts(b,"GET /signin "){
        headers=h_cat(headers,"Set-Cookie: test_login=remembered; Max-Age=3600; Path=/; HttpOnly; SameSite=Strict\r\n");
        body="<!doctype html><script>localStorage.setItem('test','yes');location.replace('/account')</script>";
    }else if h_starts(b,"GET /account ") && h_has(b,"\r\nCookie: test_login=remembered\r\n"){
        body="<!doctype html><body bgcolor=orange>Signed in<script>if(localStorage.getItem('test')==='yes')document.body.bgColor='green'</script>";
    }
    let reply=h_cat3(headers,"\r\n",body);
    return tcp_write(fd,reply,h_len(reply),end);
}
fn test_site(){
    h_assert(h_exists("/run/.containerenv") && h_getenv("COLLIE_FRAME_FD"),"Expected offline test container");
    let child=syscall(57,0,0,0,0,0,0);h_assert(child>=0,"Cannot start offline site");
    if child{return 0;}
    syscall(157,1,9,0,0,0,0);h_close_inherited();h_close(0);
    let server=tcp_listen("127.0.0.1","18624",8);h_assert(server>=0,"Cannot listen on container loopback");
    let mark=h_mark();
    while 1{
        h_reset(mark);let fd=tcp_accept(server,net_now()+1000);
        if fd>=0{test_site_reply(fd);tcp_close(fd);}
    }
}
