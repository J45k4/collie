// A single simulated connection, with bounded ACL fragmentation and
// controller credits. Packet data belongs to the receiver until its next read.
import "hci.flex";
global lc_handle=-1;
global lc_mps=0;
global lc_slots=0;
global lc_buf=0;
global lc_size=0;
global lc_total=0;
global lc_tx=0;
global lc_payload=0;
global lc_length=0;
global lc_peer=0;
fn lc_start(le){
    let info=hc_cmd(0x1005,"");lc_mps=hc_u16(info);lc_slots=hc_u16(info+3);
    if le{
        info=hc_cmd(0x2002,"");if hc_u16(info){lc_mps=hc_u16(info);lc_slots=load8(info+2);}
    }
    hc_require(lc_mps>=27 && lc_mps<=4096 && lc_slots,"Invalid ACL controller limits");
    lc_buf=h_take(65540);lc_tx=h_take(65552);lc_payload=lc_buf+4;
}
fn lc_send(cid,p,n){
    hc_require(lc_handle>=0 && n>=0 && n<=65535,"Invalid test L2CAP frame");
    hc_put16(lc_tx+5,n);hc_put16(lc_tx+7,cid);h_copy(lc_tx+9,p,n);
    let at=0;let flags=0x2000;let end=net_now()+5000;
    while at<n+4{
        while hc_outstanding>=lc_slots{
            hc_require(net_now()<end && hc_finish,"Missing controller credits");hc_receive(100);
        }
        let count=n+4-at;if count>lc_mps{count=lc_mps;}
        let frame=lc_tx+at;store8(frame,2);hc_put16(frame+1,lc_handle|flags);hc_put16(frame+3,count);
        hc_write(frame,count+5);hc_outstanding=hc_outstanding+1;at=at+count;flags=0x1000;
    }
}
fn lc_hex(cid,text){let mark=h_mark();lc_send(cid,h_unhex(text),h_len(text)/2);h_reset(mark);}
fn lc_up(handle,peer){
    lc_handle=handle;lc_peer=h_hex(peer,6);lc_size=0;lc_total=0;hc_outstanding=0;
}
fn lc_disconnect(){if lc_handle>=0{hc_issue(0x0406,h_cat(hc_word(lc_handle),"13"));}}
fn lc_receive(data,n){
    if n<4 || (hc_u16(data)&4095)!=lc_handle || hc_u16(data+2)!=n-4{return 0;}
    let more=(hc_u16(data)&0x3000)==0x1000;
    if !more{
        if n<8{return 0;}lc_total=hc_u16(data+4)+4;lc_size=0;
    }
    if !lc_total || lc_size+n-4>lc_total{lc_total=0;return 0;}
    h_copy(lc_buf+lc_size,data+4,n-4);lc_size=lc_size+n-4;
    if lc_size<lc_total{return 0;}
    lc_total=0;lc_length=lc_size-4;return hc_u16(lc_buf+2);
}
// Return the fixed channel ID, -1 for connected, -2 for disconnected.
fn lc_le(ms){
    let event=hc_event(ms);let data=hc_data;
    if event==62 && hc_len>=11{
        let sub=load8(data);
        if (sub==1 || sub==10) && hc_len>=12{
            hc_require(!load8(data+1),"LE connection failed");lc_up(hc_u16(data+2),data+6);return -1;
        }
        if sub==6 && hc_len>=11{hc_cmd(0x2020,h_cat(h_hex(data+1,10),"00000000"));}
    }
    if event==5 && hc_len>=4 && lc_handle==hc_u16(data+1){lc_handle=-1;return -2;}
    if event==256{
        let cid=lc_receive(data,hc_len);
        if cid==5 && lc_length>=4{
            let id=hc_byte(load8(lc_payload+1));
            if load8(lc_payload)==18{lc_hex(5,h_cat3("13",id,"02000000"));}
            else{lc_hex(5,h_cat3("01",id,"02000000"));}
        }
        if cid==6 && lc_length && load8(lc_payload)==1{lc_hex(6,"0505");}
        return cid;
    }
    return 0;
}
fn lc_pattern(){let p=h_take(512);let i=0;while i<512{store8(p+i,i);i=i+1;}return h_hex(p,512);}
