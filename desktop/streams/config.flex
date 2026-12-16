import "../host/system.flex";
import "../../lib/stream-profile.flex";

// Avoid following symlinks, opening FIFOs or parsing text after an embedded NUL.
fn ls_read(path,max){
    let fd=syscall(2,path,0xa0800,0,0,0,0);if fd<0{return 0;}
    let st=h_take(144);let out=0;
    if syscall(5,fd,st,0,0,0,0)==0 && (load64(st+24)&61440)==32768{
        let n=load64(st+48);
        if n>0 && n<=max{
            let bytes=h_take(n+1);store8(bytes+n,0);
            if sh_read_exact(fd,bytes,n)==n && h_len(bytes)==n{out=bytes;}
        }
    }
    h_close(fd);return out;
}
fn ls_dir(path){
    let st=sh_stat(path,0);
    return st && (load64(st+24)&61503)==16384 && (load64(st+28)&0xffffffff)==syscall(102,0,0,0,0,0,0);
}
fn ls_private(path,value){h_assert(sh_atomic(path,value,h_len(value)),"Cannot save stream settings");return 0;}
fn ls_rotate(dir){
    h_assert(ls_dir(dir),"Use a private stream folder owned by you (mode 0700)");
    ls_private(h_join(dir,"viewer.key"),h_cat(sh_id(),sh_id()));return 0;
}
fn ls_init(dir,host,port){
    h_assert(stream_address(host) && stream_decimal(port,65535)>=1024,"Use a LAN, Tailscale or loopback IPv4 address and a port from 1024 to 65535");
    h_assert(syscall(83,dir,448,0,0,0,0)==0,"Choose a new folder for the publisher");
    // Keep keys and possible RTSP credentials private if the user creates
    // the publisher inside a checkout.
    ls_private(h_join(dir,".gitignore"),"*\n");
    let args=h_args("openssl","req","-x509","-newkey","ec","-pkeyopt");
    h_add(args,"ec_paramgen_curve:prime256v1");h_add(args,"-nodes");h_add(args,"-days");h_add(args,"365");
    h_add(args,"-subj");h_add(args,"/CN=Collie Stream");h_add(args,"-keyout");h_add(args,h_join(dir,"key.pem"));
    h_add(args,"-out");h_add(args,h_join(dir,"cert.pem"));h_check(h_run(args),0,0);
    ls_rotate(dir);
    let config=h_cat3("{\n  \"host\": \"",host,"\",\n  \"port\": ");
    ls_private(h_join(dir,"sources.json"),h_cat3(config,port,",\n  \"sources\": [\n    {\"id\":\"demo\", \"label\":\"Test pattern\", \"video\":\"test\", \"audio\":\"test\"}\n  ]\n}\n"));
    h_print(1,h_cat3("Edit ",h_join(dir,"sources.json")," then run collie-stream serve with that folder.\n"));return 0;
}
fn ls_field(row,key,fallback,low,high){
    let field=cj_get(row,key);if !field{return fallback;}
    let value=cj_int(row,key);if j_kind(field)!=1 || value<low || value>high{return 0;}
    return value;
}
fn ls_rtsp(kind){return h_equal(kind,"rtsp") || h_equal(kind,"rtsp-h264");}
fn ls_source(row){
    if !stream_source_name(row){return 0;}
    let fields=j_value(row);let i=0;
    while i<h_count(fields){
        let item=h_at(fields,i);let key=load64(item);
        let text=h_has("|id|label|video|audio|device|url|monitor|",h_cat3("|",key,"|"));
        if h_has(key,"|") || (text && (j_kind(load64(item+8))!=2 || !h_len(cj_text(row,key)))) ||
            (!text && !h_has("|width|height|fps|bitrate|",h_cat3("|",key,"|"))){return 0;}
        i=i+1;
    }
    let v=cj_text(row,"video");let a=cj_text(row,"audio");
    if !h_len(v) && !h_len(a){return 0;}
    if h_len(v) && !h_equal(v,"desktop") && !h_equal(v,"webcam") && !ls_rtsp(v) && !h_equal(v,"test"){return 0;}
    if h_len(a) && !h_equal(a,"system") && !h_equal(a,"microphone") && !h_equal(a,"rtsp") && !h_equal(a,"test"){return 0;}
    let device=cj_text(row,"device");
    if h_equal(v,"webcam"){
        if !h_starts(device,"/dev/video") || stream_decimal(device+10,65535)<0{return 0;}
    }else if h_len(device){return 0;}
    let monitor=cj_text(row,"monitor");
    if h_len(monitor) && (!h_equal(a,"system") || !sh_valid(monitor,192) || h_len(monitor)<=8 || !h_equal(monitor+h_len(monitor)-8,".monitor")){return 0;}
    let url=cj_text(row,"url");
    if ls_rtsp(v) || h_equal(a,"rtsp"){
        if !(h_starts(url,"rtsp://") || h_starts(url,"rtsps://")) || h_len(url)>2048{return 0;}
        let authority=url+7;if h_starts(url,"rtsps://"){authority=url+8;}
        if !load8(authority) || load8(authority)==47{return 0;}
        i=0;while load8(url+i){if load8(url+i)<=32 || load8(url+i)==127{return 0;}i=i+1;}
    }else if h_len(url){return 0;}
    // Passthrough cannot apply video transforms or change the camera rate.
    if !h_len(v) || h_equal(v,"rtsp-h264"){
        return !cj_get(row,"width") && !cj_get(row,"height") && !cj_get(row,"fps") && !cj_get(row,"bitrate");
    }
    let width=ls_field(row,"width",1280,160,1920);let height=ls_field(row,"height",720,90,1080);
    let fps=ls_field(row,"fps",24,1,60);let rate=ls_field(row,"bitrate",1800,100,12000);
    if !width || width%2 || !height || height%2 || !fps || !rate{return 0;}
    sh_n(row,"width",width);sh_n(row,"height",height);sh_n(row,"fps",fps);sh_n(row,"bitrate",rate);return 1;
}
fn ls_config(raw){
    if !raw{return 0;}
    let config=sj_parse(raw);
    if !stream_address(cj_text(config,"host")) || j_count(config)!=3 || !ls_field(config,"port",0,1024,65535){return 0;}
    let sources=cj_get(config,"sources");
    if !sources || j_kind(sources)!=3 || !j_count(sources) || j_count(sources)>16{return 0;}
    let i=0;let seen=j_object();
    while i<j_count(sources){
        let row=j_at(sources,i);let id=cj_text(row,"id");
        if !ls_source(row) || j_get(seen,id){return 0;}
        j_set(seen,id,j_bool(1));i=i+1;
    }
    return config;
}
// Export only reviewed metadata. No URI, local device or encoder options.
fn ls_profile(config,pin,token){
    let profile=j_object();sh_s(profile,"format","collie-stream-v1");sh_s(profile,"pin",pin);sh_s(profile,"token",token);
    j_set(profile,"host",j_get(config,"host"));j_set(profile,"port",j_get(config,"port"));
    let sources=j_get(config,"sources");let view=j_array();let i=0;
    while i<j_count(sources){
        let row=j_at(sources,i);let item=j_object();let tracks="";
        if h_len(cj_text(row,"video")){tracks="v";}if h_len(cj_text(row,"audio")){tracks=h_cat(tracks,"a");}
        sh_s(item,"tracks",tracks);j_set(item,"id",j_get(row,"id"));j_set(item,"label",j_get(row,"label"));
        j_push(view,item);i=i+1;
    }
    j_set(profile,"sources",view);return profile;
}
