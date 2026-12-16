// Workspace media is read on demand. The decoder only receives an inherited,
// read-only descriptor, never a guest filename, URL or arbitrary filter.
import "system.flex";
fn sm_load(root,key){
    let audio=h_starts(key,"wav_");if audio{key=key+4;}
    if h_len(key)!=64 || !sh_valid(key,64){return sh_fail("Invalid snapshot ID");}
    let path=h_join(h_join(root,"images"),h_cat(key,".jpg"));
    if audio{path=h_join(h_join(root,"audio"),h_cat(key,".wav"));}
    return sh_read(path,524288);
}
fn sm_open(workspace,path){
    if workspace<0 || !sh_relative(path){return -1;}
    // openat2 beneath the very same workspace FD as the VM. Never traverse
    // symlinks, including procfs magic links, or block on a FIFO.
    let how=h_zero(h_take(24),24);store64(how,0xa0800);store64(how+16,14);
    let fd=syscall(437,workspace,path,how,24,0,0);if fd<0{return -1;}
    let st=h_take(144);
    if syscall(5,fd,st,0,0,0,0)<0 || (load64(st+24)&61440)!=32768 ||
        load64(st+48)<1 || load64(st+48)>67108864{h_close(fd);return -1;}
    return fd;
}
fn sm_option(args,key,value){h_add(args,key);h_add(args,value);return 1;}
fn sm_decode(fd,start,ms,count){
    if syscall(8,fd,0,0,0,0,0)<0{return sh_fail("Media must be a seekable file.");}
    let args=h_args("ffmpeg","-nostdin","-loglevel","error","-nostats","-hide_banner");
    sm_option(args,"-protocol_whitelist","fd");
    sm_option(args,"-format_whitelist","mov,matroska,webm,avi,wav,mp3,flac,ogg,aac,mpegts");
    sm_option(args,"-max_alloc","67108864");sm_option(args,"-max_pixels","16777216");
    sm_option(args,"-threads","2");sm_option(args,"-filter_threads","1");
    sm_option(args,"-fd",h_int(fd));sm_option(args,"-ss",h_cat(h_int(start),"ms"));
    sm_option(args,"-i","fd:");sm_option(args,"-t",h_cat(h_int(ms),"ms"));sm_option(args,"-map_metadata","-1");
    if count{
        sm_option(args,"-map","0:V:0");h_add(args,"-an");
        let rate=h_cat3(h_int(1000*count),"/",h_int(ms));
        let filter=h_cat3("fps=fps=",rate,":start_time=0:round=up:eof_action=pass,");
        sm_option(args,"-vf",h_cat(filter,"scale=w=min(960\\,iw):h=min(600\\,ih):force_original_aspect_ratio=decrease:force_divisible_by=2,setsar=1"));
        sm_option(args,"-frames:v",h_int(count));sm_option(args,"-vcodec","mjpeg");sm_option(args,"-threads","2");
        sm_option(args,"-q:v","3");sm_option(args,"-f","image2pipe");
    }else{
        sm_option(args,"-map","0:a:0");h_add(args,"-vn");
        sm_option(args,"-ac","1");sm_option(args,"-ar","16000");sm_option(args,"-f","s16le");
    }
    h_add(args,"pipe:1");let record=sh_process(args,"",0,fd,-1);let proc=load64(record);let started=net_now();
    while load64(proc+8)==-999 || load64(proc+40)>=0{
        sh_process_pump(record);cn_pump();sv_poll_input();
        if se || sv_cancelled() || (sg_agent>=0 && sv_task_cancelled(sg_agent)) || net_now()-started>8000{
            sh_process_close(record);return sh_fail("Media read cancelled or timed out.");
        }
        h_sleep(2);
    }
    let status=load64(proc+8);let size=h_size(load64(proc+16));let output=0;
    if !status && size>0 && size<=3145728{output=h_slice(h_out(proc),size);}
    sh_process_close(record);h_file_size=size;
    if status==127{return sh_fail("Install FFmpeg to listen to audio and inspect video.");}
    return output;
}
fn sm_little(p,value,n){
    let i=0;while i<n{store8(p+i,(value>>(8*i))&255);i=i+1;}return 0;
}
fn sm_audio(root,bytes,n,start){
    if n<400 || n>320000 || n%2{return sh_fail("No usable audio in that interval.");}
    let wav=h_take(n+44);h_copy(wav,"RIFF",4);sm_little(wav+4,n+36,4);h_copy(wav+8,"WAVEfmt ",8);
    sm_little(wav+16,16,4);sm_little(wav+20,1,2);sm_little(wav+22,1,2);sm_little(wav+24,16000,4);
    sm_little(wav+28,32000,4);sm_little(wav+32,2,2);sm_little(wav+34,16,2);
    h_copy(wav+36,"data",4);sm_little(wav+40,n,4);h_copy(wav+44,bytes,n);
    let id=h_sha_bytes(wav,n+44);
    if !sh_atomic(h_join(h_join(root,"audio"),h_cat(id,".wav")),wav,n+44){return 0;}
    let out=sh_s(j_object(),"type","audio");sh_s(out,"audio_id",id);sh_s(out,"mime","audio/wav");
    sh_n(out,"start_ms",start);sh_n(out,"duration_ms",n/32);sh_n(out,"bytes",n+44);return out;
}
fn sm_frames(root,bytes,n,start,ms,count){
    // Split only the MJPEG stream produced here by FFmpeg with metadata
    // stripped. Keep the requested sample times, including the first at 0.
    let frames=j_array();let at=0;
    while at<n && j_count(frames)<count{
        let first=at;
        if at+2>=n || load8(bytes+at)!=255 || load8(bytes+at+1)!=216{return sh_fail("Invalid decoded video frame.");}
        at=at+2;while at+1<n && !(load8(bytes+at)==255 && load8(bytes+at+1)==217){at=at+1;}
        if at+1>=n{return sh_fail("Incomplete decoded video frame.");}
        at=at+2;let size=at-first;
        if size>524288{return sh_fail("Decoded frame is too large.");}
        let id=h_sha_bytes(bytes+first,size);
        if !sh_atomic(h_join(h_join(root,"images"),h_cat(id,".jpg")),bytes+first,size){return 0;}
        let item=sh_s(j_object(),"type","image");sh_s(item,"image_id",id);sh_n(item,"bytes",size);
        sh_n(item,"at_ms",start+j_count(frames)*ms/count);j_push(frames,item);
    }
    if at!=n || !j_count(frames){return sh_fail("No video frames in that interval.");}
    return frames;
}
fn sm_view(root,workspace,request){
    if !request || j_kind(request)!=4{return sh_fail("Missing media request.");}
    let start=cj_int(request,"start_ms");let ms=cj_int(request,"duration_ms");let count=cj_int(request,"frames");
    if start<0 || start>86400000 || ms<250 || ms>10000 || count<0 || count>6{return sh_fail("Invalid media interval.");}
    let fd=sm_open(workspace,cj_text(request,"path"));
    if fd<0{return sh_fail("Choose a regular workspace media file up to 64 MiB.");}
    let out=0;
    if count{
        let video=sm_decode(fd,start,ms,count);
        if !video{h_close(fd);if se{return 0;}return sh_fail("Cannot decode that interval. Check the video format and start time.");}
        let frames=sm_frames(root,video,h_file_size,start,ms,count);if !frames{h_close(fd);return 0;}
        out=sh_s(j_object(),"type","video");j_set(out,"frames",frames);
        sh_n(out,"start_ms",start);sh_n(out,"requested_ms",ms);
    }
    let bytes=sm_decode(fd,start,ms,0);let n=h_file_size;h_close(fd);if se{return 0;}
    if !bytes || n<400{
        if out{sh_s(out,"soundtrack","No decodable audio in this interval.");return out;}
        return sh_fail("Cannot decode audio. Check the format and start time.");
    }
    let audio=sm_audio(root,bytes,n,start);if !audio || !out{return audio;}
    j_set(out,"audio",audio);return out;
}

// Copy a user-selected clip into the project with a fixed memory footprint.
// The picker does not decode media or add any bytes to a model request.
fn sm_kind(name){
    let i=h_len(name);while i && load8(name+i-1)!=46{i=i-1;}
    if !i || !load8(name+i) || h_len(name+i)>5{return 0;}
    let ext=h_slice(name+i,h_len(name+i));i=0;
    while load8(ext+i){
        let c=load8(ext+i);if c>=65 && c<=90{c=c+32;store8(ext+i,c);}
        if !(c>=97 && c<=122) && !(c>=48 && c<=57){return 0;}i=i+1;
    }
    let key=h_cat3("|",ext,"|");
    if h_has("|mp4|mov|m4v|mkv|webm|avi|m2ts|",key){return "video";}
    if h_has("|wav|m4a|mp3|flac|ogg|oga|opus|aac|",key){return "audio";}
    return 0;
}
fn sm_attach(project,path,relative){
    let fd=syscall(2,path,0x80900,0,0,0,0);if fd<0{return sh_fail("Cannot open media attachment.");}
    let st=h_take(144);
    if syscall(5,fd,st,0,0,0,0)<0 || (load64(st+24)&61440)!=32768 ||
        load64(st+48)<1 || load64(st+48)>67108864{h_close(fd);return sh_fail("Choose a media file up to 64 MiB.");}
    let dir=sh_parent(project,relative,1);if dir<0{h_close(fd);return 0;}
    let leaf=sh_leaf(relative);let dest=syscall(257,dir,leaf,0xa00c1,384,0,0);
    if dest<0{h_close(dir);h_close(fd);return sh_fail("Cannot save media attachment.");}
    let left=load64(st+48);let block=h_take(65536);
    while left>0{
        let n=left;if n>65536{n=65536;}
        if sh_read_exact(fd,block,n)!=n || h_write(dest,block,n)!=n{left=-1;}else{left=left-n;}
    }
    h_close(fd);let ok=!left && syscall(74,dest,0,0,0,0,0)==0;h_close(dest);
    if !ok{syscall(263,dir,leaf,0,0,0,0);}h_close(dir);
    if !ok{return sh_fail("Cannot copy media attachment.");}
    return load64(st+48);
}
