// Real native networking and broker, exercised against private loopback peers.
import "lib/qa-tls.flex";
fn np_echo(fd,udp){
    let pid=qn_child();if pid{return pid;}
    let data=h_take(32768);let sa=h_take(16);let size=h_take(8);
    if udp{qn_timeout(fd,5);}
    while 1{
        let mark=h_mark();
        if udp{
            store64(size,16);let n=syscall(45,fd,data,32768,0,sa,size);
            if n>0{syscall(44,fd,data,n,0,sa,load64(size));}
        }else{
            let conn=tcp_accept(fd,net_now()+2000);
            if conn>=0{
                let got=tcp_read(conn,data,32768,net_now()+1000);
                if got>0{tcp_write(conn,data,got,net_now()+1000);}
                h_close(conn);
            }
        }
        h_reset(mark);
    }
}
fn np_reply(ssl){
    let request=h_zero(h_take(16385),16385);let n=0;
    while n<16384 && h_find(request,"\r\n\r\n")<0{
        let got=qt_int("SSL_read",ssl,request+n,16384-n);if got<=0{return 0;}n=n+got;
    }
    let end=h_find(request,"\r\n\r\n");if end<0{return 0;}
    let pos=h_find(request,"Content-Length: ");
    if pos>=0{
        let at=request+pos+16;let more=h_number(h_slice(at,h_find(at,"\r\n")))+end+4-n;
        if more>16384 || (more>0 && !qt_read(ssl,h_take(more),more)){return 0;}
    }
    if h_has(request," /redirect "){return qt_text(ssl,"HTTP/1.1 302 Found\r\nLocation: /ok\r\nContent-Length: 0\r\n\r\n");}
    if h_has(request," /reject "){
        return qt_text(ssl,"HTTP/1.1 401 Bearer synthetic\r\nContent-Length: 16\r\n\r\nBearer synthetic");
    }
    if h_has(request," /stream "){
        qt_text(ssl,"HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nTransfer-Encoding: chunked\r\n\r\nd\r\ndata: first\n\n\r\n");
        h_sleep(50);qt_text(ssl,"e\r\ndata: second\n\n\r\n");h_sleep(50);return qt_text(ssl,"0\r\n\r\n");
    }
    if h_has(request," /large "){
        qt_text(ssl,"HTTP/1.1 200 OK\r\nContent-Length: 100000\r\n\r\n");let chunk=h_take(10000);let i=0;
        while i<10000{store8(chunk+i,120);i=i+1;}
        i=0;while i<10 && qt_write(ssl,chunk,10000){i=i+1;}
        return 1;
    }
    return qt_text(ssl,"HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\nnative TLS");
}
fn np_https(listener,cert,key){
    let pid=qn_child();if pid{return pid;}
    let ctx=qt_context("TLS_server_method");
    h_assert(qt_int("SSL_CTX_use_certificate_file",ctx,cert,1)==1 && qt_int("SSL_CTX_use_PrivateKey_file",ctx,key,1)==1,"Bad TLS fixture key pair");
    while 1{
        let mark=h_mark();let fd=tcp_accept(listener,net_now()+1000);
        if fd>=0{
            qn_timeout(fd,3);let ssl=qt_ptr("SSL_new",ctx,0,0);
            if qt_int("SSL_set_fd",ssl,fd,0)==1 && qt_int("SSL_accept",ssl,0,0)==1{np_reply(ssl);qt_ptr("SSL_shutdown",ssl,0,0);}
            qt_close(ssl);
        }
        h_reset(mark);
    }
}
fn main(argc,argv){
    qa_begin(argc,argv);qa_headless();qa_profile(qa_dir("home"));
    let binary=qa_path("test-native-host");
    h_ok(h_args(qa_cc,"--native-pipeline","direct","tests/collie/native-host.flex","-o",binary));
    let cert=qa_path("cert.pem");let key=qa_path("key.pem");
    let args=h_args("openssl","req","-x509","-newkey","rsa:2048","-nodes");
    qa_pair(args,"-keyout",key);qa_pair(args,"-out",cert);qa_pair(args,"-days","1");
    qa_pair(args,"-subj","/CN=localhost");qa_pair(args,"-addext","subjectAltName=DNS:localhost,IP:127.0.0.1");h_ok(args);
    let tcp=qn_listener();let udp=qn_udp();let https=qn_listener();
    let config=qa_str(j_object(),"root",qa_path("data"));qa_str(config,"engine",qa_bin("engine"));
    qa_num(config,"tcp",qn_port(tcp));qa_num(config,"udp",qn_port(udp));
    qa_str(config,"url",h_cat("https://localhost:",h_int(qn_port(https))));
    let path=qa_path("config.json");j_save(path,config);h_setenv("SSL_CERT_FILE",cert);
    let a=np_echo(tcp,0);let b=np_echo(udp,1);let c=np_https(https,cert,key);
    let p=qa_wait(h_spawn(h_args(binary,path,0,0,0,0),"",0),30000);
    qn_kill(a);qn_kill(b);qn_kill(c);h_close(tcp);h_close(udp);h_close(https);
    h_print(1,h_out(p));h_check(p,0,0);return 0;
}
