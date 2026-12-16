// RFCOMM test multiplexer. The two directions have independent credit windows.
import "classic.flex";
global rf_client=0;
global rf_dlci=2;
global rf_mtu=600;
global rf_flow=0;
global rf_granted=0;
global rf_credits=0;
global rf_open=0;
global rf_sent=0;
global rf_tx=0;
global rf_count=0;

fn rf_fcs(p,n){
    let value=255;let i=0;
    while i<n{
        value=value^load8(p+i);let j=0;
        while j<8{let odd=value&1;value=value>>1;if odd{value=value^224;}j=j+1;}
        i=i+1;
    }
    return 255-value;
}
fn rf_frame(channel,ctrl,body,n,credits){
    hc_require(n>=0 && n<=1024,"Unexpected RFCOMM frame size");let mark=h_mark();
    let data=h_take(n+6);let response=ctrl==0x73 || ctrl==0x1f;let cr=rf_client;
    if response{cr=!cr;}store8(data,(channel<<2)|(cr<<1)|1);store8(data+1,ctrl);
    let at=3;if n<128{store8(data+2,(n<<1)|1);}else{store8(data+2,n<<1);store8(data+3,n>>7);at=4;}
    let check=rf_fcs(data,at);if (ctrl&239)==239{check=rf_fcs(data,2);}
    if credits{store8(data+at,credits);at=at+1;rf_granted=rf_granted+credits;}
    if n{h_copy(data+at,body,n);}store8(data+at+n,check);
    lc_send(br_remote(3),data,at+n+1);h_reset(mark);
}
fn rf_control(hex){rf_frame(0,0xef,h_unhex(hex),h_len(hex)/2,0);}
fn rf_flush(){
    while rf_open && rf_sent<rf_count && (!rf_flow || rf_credits){
        let size=rf_count-rf_sent;if size>rf_mtu{size=rf_mtu;}
        rf_frame(rf_dlci,0xef,rf_tx+rf_sent,size,0);if rf_flow{rf_credits=rf_credits-1;}
        rf_sent=rf_sent+size;
    }
}
fn rf_shutdown(){if rf_open{rf_open=0;rf_closed();}}
fn rf_up(){
    if rf_open{return 0;}rf_open=1;
    rf_control(h_cat3("e305",hc_byte((rf_dlci<<2)|3),"8d"));rf_connected();return 1;
}
fn br_on_open(psm){
    if psm==3 && rf_client{rf_frame(0,63,0,0,0);}return 0;
}
fn br_on_close(psm){if psm==3{rf_shutdown();}return 0;}
fn rf_mcc(body,n){
    if n<2{return 0;}
    let code=load8(body);let request=code&2;let type=code>>2;let value=body+2;
    if type==32 && n==10{
        rf_dlci=load8(value);let offered=hc_u16(value+4);
        hc_require(rf_dlci>=2 && offered>=23,"Invalid channel parameters");
        if offered<rf_mtu{rf_mtu=offered;}rf_flow=(load8(value+1)&224)==224;
        if rf_flow{rf_credits=load8(value+7);}
        if request{
            let reply=h_take(10);h_copy(reply,body,10);store8(reply,0x81);hc_put16(reply+6,rf_mtu);
            if rf_flow{store8(reply+3,0xe0);store8(reply+9,7);rf_granted=7;}
            rf_frame(0,0xef,reply,10,0);
        }else if rf_client{rf_frame(rf_dlci,63,0,0,0);}
    }else if request{
        let reply=h_take(n);h_copy(reply,body,n);store8(reply,code&253);rf_frame(0,0xef,reply,n,0);
    }
    return 0;
}
fn rf_packet(p,n){
    if n<4{return 0;}let channel=load8(p)>>2;let ctrl=load8(p+1);let size=load8(p+2)>>1;let at=3;
    if !(load8(p+2)&1){size=size+(load8(p+3)<<7);at=4;}
    let ui=(ctrl&239)==239;let check=at;if ui{check=2;}
    hc_require(load8(p+n-1)==rf_fcs(p,check),"RFCOMM frame checksum failed");
    if br_trace{qa_line(h_cat3("RFCOMM ",hc_byte(ctrl),h_cat(" channel ",h_int(channel))));}
    if ui && channel && (ctrl&16) && rf_flow{rf_credits=rf_credits+load8(p+at);at=at+1;}
    hc_require(at+size+1==n,"Incorrect RFCOMM frame length");
    if ctrl==63{
        rf_frame(channel,0x73,0,0,0);if channel{rf_dlci=channel;rf_up();}
    }else if ctrl==0x73 && rf_client{
        if channel{rf_up();}
        else{rf_granted=7;rf_control(h_cat3("8311",hc_byte(rf_dlci),"f0070058020007"));}
    }else if ctrl==0x53{
        rf_frame(channel,0x73,0,0,0);rf_shutdown();
    }else if ctrl==0x1f{hc_fail("RFCOMM channel refused");}
    else if ui{
        if !channel{rf_mcc(p+at,size);}
        else if channel==rf_dlci && size{
            if rf_flow{
                rf_granted=rf_granted-1;
                if rf_granted<=3{rf_frame(channel,0xff,0,0,7);}
            }
            rf_receive(p+at,size);
        }
    }
    rf_flush();return 0;
}
fn rf_check(){
    h_assert(rf_fcs(h_unhex("033f01"),3)==0x1c && rf_fcs(h_unhex("03ef"),2)==0x70,"RFCOMM frame checksum");return hc_check();
}
