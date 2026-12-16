// Test-only H4 transport for Android Emulator's loopback NetSim controller.
// No BlueZ adapter, packet socket, real radio, account or system service.
import "../../lib/qa-net.flex";
global hc_fd=-1;
global hc_poll=0;
global hc_finish=0;
global hc_state=0;
global hc_file=0;
global hc_temp=0;
global hc_addr=0;
global hc_queue=0;
global hc_head=0;
global hc_tail=0;
global hc_reply=0;
global hc_len=0;
global hc_data=0;
global hc_status=0;
global hc_outstanding=0;
global hc_now=0;

fn hc_u16(p){return load8(p)+load8(p+1)*256;}
fn hc_put16(p,v){store8(p,v);store8(p+1,v>>8);}
fn hc_hex(v,n){let buf=h_take(8);store64(buf,v);return h_hex(buf,n);}
fn hc_byte(v){return hc_hex(v,1);}
fn hc_word(v){return hc_hex(v,2);}
fn hc_invert(p,n){
    let dst=h_take(n);let i=0;while i<n{store8(dst+i,load8(p+n-i-1));i=i+1;}return dst;
}
fn hc_uuid(){
    let id=qa_random(16);let p=h_unhex(id);store8(p+6,(load8(p+6)&15)|64);store8(p+8,(load8(p+8)&63)|128);
    let s=h_hex(p,16);let buf=h_buffer();let i=0;
    while i<32{if i==8 || i==12 || i==16 || i==20{h_text(buf,"-");}h_append(buf,s+i,1);i=i+1;}
    return h_data(buf);
}
fn hc_wire(id){
    let s=h_replace(id,"-","");h_assert(h_len(s)==32,"A 128-bit service identifier is required");
    return h_hex(hc_invert(h_unhex(s),16),16);
}
fn hc_address(p){
    let s=h_hex(hc_invert(p,6),6);let b=h_buffer();let i=0;
    while i<12{if i && !(i%2){h_text(b,":");}if load8(s+i)>=97{store8(s+i,load8(s+i)-32);}h_append(b,s+i,1);i=i+1;}
    return h_data(b);
}
fn hc_ini(text,key){
    let rows=qa_lines(text);let i=0;let start=h_cat(key,"=");
    while i<h_count(rows){let row=h_trim(h_at(rows,i));if h_starts(row,start){return h_number(row+h_len(start));}i=i+1;}return 0;
}
fn hc_port(){
    let transport=qa_opt("--transport",0);let port=qa_opt("--netsim-port",0);let direct=qa_opt("--hci-port",0);
    if transport{
        let prefix="android-netsim:127.0.0.1:";if h_starts(transport,"android-netsim:localhost:"){prefix="android-netsim:localhost:";}
        let end=h_find(transport,",name=collie-test-");
        h_assert(h_starts(transport,prefix) && end>h_len(prefix) && !port,"Expected an owned, loopback NetSim transport");
        port=h_slice(transport+h_len(prefix),end-h_len(prefix));
    }
    if direct{h_assert(!port,"Choose either a direct HCI port or a NetSim gRPC port");return h_number(direct);}
    let dir=h_getenv("TMPDIR");if !h_len(dir){dir="/tmp";}
    let file=h_getenv("COLLIE_NETSIM_INI");if !h_len(file){file=h_join(dir,"netsim.ini");}
    let ini=qa_opt("--netsim-file",file);
    if !h_exists(ini) && h_getenv("XDG_RUNTIME_DIR") && !qa_arg("--netsim-file") && !h_getenv("COLLIE_NETSIM_INI"){ini=h_join(h_getenv("XDG_RUNTIME_DIR"),"netsim.ini");}
    h_assert(port && h_exists(ini),"Use --hci-port from the local netsim.ini, or --netsim-port and --netsim-file");
    let text=h_read(ini);
    h_assert(hc_ini(text,"grpc.port")==h_number(port),"NetSim instance does not match the requested port");
    return hc_ini(text,"hci.port");
}
fn hc_args(argc,argv){
    h_environment(argc,argv);qa_argc=argc;qa_argv=argv;hc_file=qa_opt("--out",0);
    if qa_arg("--self-test"){return 0;}
    h_assert(h_len(hc_file) && !h_exists(hc_file),"Choose a fresh --out file for the virtual peer");
    h_mkdir(h_dir(hc_file));hc_temp=h_cat3(hc_file,".",qa_random(6));return 1;
}
fn hc_save(){
    let mark=h_mark();j_save(hc_temp,hc_state);
    h_assert(!syscall(82,hc_temp,hc_file,0,0,0,0),"Cannot publish peer state");h_reset(mark);
}
fn hc_fail(message){
    if hc_file && hc_state{qa_flag(hc_state,"ready",0);qa_str(hc_state,"error",message);hc_save();}
    h_die(message);return 0;
}
fn hc_require(ok,message){if !ok{hc_fail(message);}return 1;}
fn hc_add(key){return qa_num(hc_state,key,cj_int(hc_state,key)+1);}
fn hc_ready(){qa_flag(hc_state,"ready",1);hc_save();}
fn hc_close(){
    if hc_fd>=0{h_close(hc_fd);hc_fd=-1;}
    qa_flag(hc_state,"ready",0);hc_save();return 0;
}
fn hc_wait(ms){
    let ready=syscall(7,hc_poll,2,ms,0,0,0);if ready==-4{return 0;}
    hc_require(ready>=0,"NetSim poll failed");
    if load8(hc_poll+14){hc_finish=0;return 0;}
    return ready;
}
fn hc_read(p,n){
    let i=0;while i<n{
        let r=syscall(0,hc_fd,p+i,n-i,0,0,0);if r==-4{r=0;}else{hc_require(r>0,"NetSim closed the virtual controller");}i=i+r;
    }
}
fn hc_write(data,n){hc_require(h_write(hc_fd,data,n)==n,"Cannot write virtual controller packet");}
// Keep asynchronous events that arrive between a command and its response.
// The ring owns all packet storage. 256 denotes ACL data, otherwise the type
// is the controller's event code. hc_data excludes the event header.
fn hc_receive(ms){
    if !hc_wait(ms){return 0;}
    hc_require(hc_tail-hc_head<128,"NetSim event queue overflow");
    let buf=hc_queue+(hc_tail%128)*4120;let frame=buf+16;hc_read(frame,3);let kind=load8(frame);let size=0;
    if kind==4{kind=load8(frame+1);size=load8(frame+2);hc_read(frame+3,size);}
    else if kind==2{
        kind=256;frame=frame+1;hc_read(frame+2,2);size=hc_u16(frame+2)+4;
        hc_require(size<=4100,"Oversized ACL frame");hc_read(frame+4,size-4);
    }else{hc_fail("Unexpected virtual controller packet type");}
    if kind==19 && size>=1{
        let at=1;while at+4<=size{hc_outstanding=hc_outstanding-hc_u16(frame+3+at+2);at=at+4;}
        if hc_outstanding<0{hc_outstanding=0;}return 0;
    }
    if kind==14 || kind==15{
        hc_require(size>=4,"Short HCI command response");let data=frame+3;let opcode=hc_u16(data+1);
        hc_status=load8(data+3);
        if kind==15{opcode=hc_u16(data+2);hc_status=load8(data);}
        h_copy(hc_reply,data+4,size-4);return opcode;
    }
    store64(buf,kind);store64(buf+8,size);hc_tail=hc_tail+1;return 0;
}
fn hc_event(ms){
    if hc_head==hc_tail{hc_receive(ms);}
    hc_now=net_now();if hc_head==hc_tail{return 0;}
    let buf=hc_queue+(hc_head%128)*4120;hc_head=hc_head+1;let kind=load64(buf);hc_len=load64(buf+8);
    hc_data=buf+19;if kind==256{hc_data=buf+17;}return kind;
}
fn hc_issue(opcode,args){
    let n=h_len(args)/2;hc_require(n<=255,"Too many HCI parameters");
    let mark=h_mark();let data=h_take(n+4);store8(data,1);hc_put16(data+1,opcode);store8(data+3,n);
    h_copy(data+4,h_unhex(args),n);hc_write(data,n+4);h_reset(mark);let until=net_now()+3000;
    while hc_finish && net_now()<until{
        let got=hc_receive(150);if got{hc_require(got==opcode,"Unexpected HCI command response");return hc_status;}
    }
    return hc_fail("Controller command timeout");
}
fn hc_cmd(opcode,args){
    if hc_issue(opcode,args){hc_fail(h_cat3("HCI command ",hc_word(opcode),h_cat(" failed with status ",hc_byte(hc_status))));}
    return hc_reply;
}
fn hc_connect(state,ms){
    hc_state=state;hc_save();let port=hc_port();hc_require(port>1023 && port<=65535,"Invalid NetSim port");
    hc_fd=tcp_connect("127.0.0.1",h_int(port),2000);hc_require(hc_fd>=0,"No virtual HCI controller");qn_timeout(hc_fd,3);
    let mask=h_take(8);store64(mask,16386);hc_require(!syscall(14,0,mask,0,8,0,0),"Cannot watch stop signals");
    let signal=syscall(289,-1,mask,8,0x80800,0,0);hc_require(signal>=0,"Cannot prepare controller shutdown");
    hc_poll=h_take(16);store64(hc_poll,hc_fd|(1<<32));store64(hc_poll+8,signal|(1<<32));
    hc_queue=h_take(128*4120);hc_reply=h_zero(h_take(256),256);hc_finish=net_now()+ms;
    hc_cmd(0x0c03,"");hc_cmd(0x0c01,"ffffffffffff1f3f");hc_cmd(0x2001,"ffffffffffffffff");
    hc_addr=hc_address(hc_cmd(0x1009,""));qa_str(hc_state,"address",hc_addr);
}
fn hc_ad(type,hex){
    let n=h_len(hex)/2;h_assert(n<=254,"Advertisement data too long");return h_cat3(hc_byte(n+1),hc_byte(type),hex);
}
fn hc_advertise(hex,connectable){
    let type="02";if connectable{type="00";}
    hc_cmd(0x2006,h_cat3("a000a000",type,"00000000000000000700"));
    let n=h_len(hex)/2;h_assert(n<=31,"Legacy advertisement too long");
    hc_cmd(0x2008,h_cat3(hc_byte(n),hex,h_hex(h_zero(h_take(32),32),31-n)));hc_cmd(0x200a,"01");
}
fn hc_scan(){hc_cmd(0x200b,"00300030000000");hc_cmd(0x200c,"0100");}
fn hc_check(){
    let id="11223344-5566-7788-99aa-bbccddeeff00";
    h_assert(h_equal(hc_wire(id),"00ffeeddccbbaa998877665544332211") && h_equal(hc_address(h_unhex("0102030405ab")),"AB:05:04:03:02:01"),"Bluetooth wire byte order");
    h_assert(hc_ini("grpc.port=5000\nhci.port=6402\n","hci.port")==6402 && h_equal(hc_ad(33,"00ffff00"),"052100ffff00"),"AD framing or simulator selection");
    return qa_line("PASS Loopback controller fields, address, UUID and AD byte order");
}
