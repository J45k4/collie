// Loopback-only RTSP 1.0 camera. Each client owns a pair of ffmpeg senders.
// Relay the real RTP and RTCP packets on the interleaved TCP channels chosen
// by the client. The fixture never accesses a camera or a microphone.
import "../../scripts/lib/qa-net.flex";
global cam_pid=0;
fn cam_sdp(){
    return h_cat3("v=0\r\no=- 1 1 IN IP4 127.0.0.1\r\ns=Test camera\r\nc=IN IP4 127.0.0.1\r\nt=0 0\r\na=control:*\r\n",
        "m=video 0 RTP/AVP 96\r\na=rtpmap:96 H264/90000\r\na=fmtp:96 packetization-mode=1;profile-level-id=42c01e\r\na=control:trackID=0\r\n",
        "m=audio 0 RTP/AVP 0\r\na=rtpmap:0 PCMU/8000\r\na=control:trackID=1\r\n");
}
fn cam_source(audio,port){
    let args=h_args("ffmpeg","-nostdin","-loglevel","error","-re","-f");h_add(args,"lavfi");
    if audio{qa_append(args,h_args("-i","sine=frequency=400:sample_rate=8000","-c:a","pcm_mulaw","-payload_type","0"));}
    else{
        qa_append(args,h_args("-i","testsrc2=size=320x240:rate=15","-c:v","libx264","-threads","1"));
        qa_append(args,h_args("-profile:v","baseline","-level","3.0","-g","15"));
        qa_append(args,h_args("-preset","ultrafast","-tune","zerolatency","-x264-params","repeat-headers=1"));
        qa_pair(args,"-payload_type","96");
    }
    qa_pair(args,"-f","rtp");let p=h_int(port);
    h_add(args,h_cat3("rtp://127.0.0.1:",p,h_cat3("?rtcpport=",p,"&pkt_size=1100")));
    return h_spawn(args,"",0);
}
fn cam_field(raw,name){
    let pos=h_find(raw,name);if pos<0{return "";}
    let v=raw+pos+h_len(name);let n=h_find(v,"\r\n");if n<0{return "";}return h_trim(h_slice(v,n));
}
fn cam_control(fd,tracks,buf){
    let deadline=net_now()+3000;if !qn_read(fd,buf,1,deadline){return 0;}
    if load8(buf)==36{
        if !qn_read(fd,buf,3,deadline){return 0;}
        return qn_read(fd,buf,load8(buf+1)*256+load8(buf+2),deadline);
    }
    let n=1;while n<8192 && (n<4 || !h_bytes(buf+n-4,"\r\n\r\n",4)){
        if !qn_read(fd,buf+n,1,deadline){return 0;}n=n+1;
    }
    store8(buf+n,0);let at=h_find(buf," ");if at<1 || n>=8192{return 0;}
    let method=h_slice(buf,at);let url=buf+at+1;let stop=h_find(url," ");if stop<=0{return 0;}
    url=h_slice(url,stop);let reply="RTSP/1.0 200 OK\r\n";let body="";let extra="";
    if h_equal(method,"OPTIONS"){extra="Public: OPTIONS, DESCRIBE, SETUP, PLAY, TEARDOWN\r\n";}
    else if h_equal(method,"DESCRIBE"){
        if load8(url+stop-1)==47{store8(url+stop-1,0);}
        extra=h_cat3("Content-Type: application/sdp\r\nContent-Base: ",url,"/\r\n");body=cam_sdp();
    }else if h_equal(method,"SETUP"){
        let transport=cam_field(buf,"\r\nTransport:");let ix=h_find(transport,"interleaved=");
        if ix<0{reply="RTSP/1.0 461 Unsupported Transport\r\n";}
        else{
            let s=transport+ix+12;let a=0;let b=0;
            while c_json_digit(load8(s)){a=a*10+load8(s)-48;s=s+1;}
            if load8(s)!=45{return 0;}s=s+1;
            while c_json_digit(load8(s)){b=b*10+load8(s)-48;s=s+1;}
            if a<0 || a>255 || b<0 || b>255{return 0;}
            let track=tracks;if qa_suffix(url,"trackID=1"){track=tracks+32;}
            store64(track,a);store64(track+8,b);
            extra=h_cat3("Transport: ",transport,"\r\nSession: 1234\r\n");
        }
    }else{extra="Session: 1234\r\n";}
    let message=h_buffer();h_text(message,reply);h_text(message,h_cat3("CSeq: ",cam_field(buf,"\r\nCSeq:"),"\r\n"));
    h_text(message,extra);h_text(message,h_cat3("Content-Length: ",h_int(h_len(body)),"\r\n\r\n"));h_text(message,body);
    if !tcp_write(fd,h_data(message),h_size(message),deadline) || h_equal(method,"TEARDOWN"){return 0;}
    if h_equal(method,"PLAY"){
        let i=0;while i<2{
            let track=tracks+i*32;
            if load64(track)>=0 && !load64(track+24){
                let sink=qn_udp();store64(track+16,sink);store64(track+24,cam_source(i,qn_port(sink)));
            }
            i=i+1;
        }
    }
    return 1;
}
fn cam_client(fd){
    let tracks=h_zero(h_take(64),64);store64(tracks,-1);store64(tracks+32,-1);store64(tracks+16,-1);store64(tracks+48,-1);
    let polls=h_take(24);let data=h_take(65540);let live=1;let end=net_now()+120000;
    while live && net_now()<end{
        store64(polls,fd|(1<<32));store64(polls+8,(load64(tracks+16)&0xffffffff)|(1<<32));
        store64(polls+16,(load64(tracks+48)&0xffffffff)|(1<<32));
        let result=syscall(7,polls,3,250,0,0,0);
        if result<0 && result!=-4{live=0;}
        if result>0{
            if load64(polls)>>48{live=cam_control(fd,tracks,data);}
            let i=0;while live && i<2{
                if load64(polls+8+i*8)>>48{
                    let track=tracks+i*32;let n=syscall(0,load64(track+16),data+4,65535,0,0,0);
                    if n>=2{
                        let type=load8(data+5);let rtcp=type>=192 && type<=223;
                        store8(data,36);store8(data+1,load64(track+rtcp*8));store8(data+2,n>>8);store8(data+3,n);
                        live=tcp_write(fd,data,n+4,net_now()+2500);
                    }
                }
                i=i+1;
            }
        }
    }
    h_close(fd);qa_finish(load64(tracks+24));qa_finish(load64(tracks+56));
}
fn cam_start(){
    let listener=qn_listener();let port=qn_port(listener);cam_pid=qn_child();
    if !cam_pid{
        let status=h_take(8);
        while 1{
            let fd=tcp_accept(listener,net_now()+200);
            if fd>=0{
                if !qn_child(){h_close(listener);cam_client(fd);syscall(231,0,0,0,0,0,0);}
                h_close(fd);
            }
            while syscall(61,-1,status,1,0,0,0)>0{}
        }
    }
    h_close(listener);return h_cat3("rtsp://127.0.0.1:",h_int(port),"/camera");
}
fn cam_stop(){qn_kill(cam_pid);cam_pid=0;}
