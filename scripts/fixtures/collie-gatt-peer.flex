// Standalone ATT server for Android client conformance on an owned NetSim.
import "bluetooth/acl.flex";
global gs_attrs=0;
global gs_value=0;
global gs_mtu=23;
global gs_slow=0;
global gs_pending=0;
fn gs_field(type,value){
    let h=h_count(gs_attrs);h_add(gs_attrs,type);h_add(gs_attrs,value);return h/2+1;
}
fn gs_char(key,properties,value){
    let uuid=hc_wire(j_s(hc_state,key));let handle=h_count(gs_attrs)/2+2;
    gs_field("0328",h_cat3(hc_byte(properties),hc_word(handle),uuid));gs_field(uuid,value);
}
fn gs_attr(handle){return h_at(gs_attrs,(handle-1)*2);}
fn gs_read(handle){return h_at(gs_attrs,handle*2-1);}
fn gs_change(handle,text){store64(gs_attrs+handle*16,text);}
fn gs_table(){
    gs_attrs=h_vec();gs_value=lc_pattern();
    gs_field("0028","0018");gs_field("0328","020300002a");gs_field("002a","436f6c6c6965");
    gs_field("0028",hc_wire(j_s(hc_state,"service")));
    gs_char("characteristic",62,gs_value);gs_field("0229","0000");gs_field(hc_wire(j_s(hc_state,"descriptor")),"00ff815a");
    gs_char("characteristic",2,"6475706c6963617465");gs_char("denied_characteristic",2,"");gs_char("slow_characteristic",2,"");
}
fn gs_error(code,handle,reason){lc_hex(4,h_cat3("01",hc_byte(code),h_cat(hc_word(handle),hc_byte(reason))));}
fn gs_discover(op,p,n){
    if n<5 || (op!=4 && n!=7 && n!=21){return gs_error(op,0,4);}
    let start=hc_u16(p+1);let end=hc_u16(p+3);let limit=h_count(gs_attrs)/2;
    if !start || start>end{return gs_error(op,start,1);}
    let type=h_hex(p+5,n-5);let h=start;
    while h<=end && h<=limit{
        if op==4{
            let tag="01";if h_len(gs_attr(h))==32{tag="02";}
            return lc_hex(4,h_cat3("05",tag,h_cat(hc_word(h),gs_attr(h))));
        }
        if h_equal(gs_attr(h),type){
            let row=hc_word(h);
            if op==16{
                let last=h;while last<limit && !h_equal(gs_attr(last+1),type){last=last+1;}row=h_cat(row,hc_word(last));
            }
            row=h_cat(row,gs_read(h));if h_len(row)>506{row=h_slice(row,506);}
            if h_len(row)/2>gs_mtu-2{row=h_slice(row,(gs_mtu-2)*2);}
            return lc_hex(4,h_cat3(hc_byte(op+1),hc_byte(h_len(row)/2),row));
        }
        h=h+1;
    }
    return gs_error(op,start,10);
}
fn gs_fetch(op,h,offset){
    if h==12{hc_add("denied");hc_save();return gs_error(op,h,8);}
    if h==14{
        gs_slow=net_now()+6000;qa_flag(hc_state,"slow_started",1);hc_save();return 0;
    }
    let text=gs_read(h);if offset>h_len(text)/2{return gs_error(op,h,7);}
    text=text+offset*2;if h_len(text)>2*(gs_mtu-1){text=h_slice(text,2*(gs_mtu-1));}
    return lc_hex(4,h_cat(hc_byte(op+1),text));
}
fn gs_write(op,h,p,n){
    if h==6{
        hc_require(n==512 && h_equal(h_hex(p,n),gs_value),"GATT write differs from the independent 512-byte pattern");
        hc_add("writes");
    }else if h==7 && n==2{
        gs_change(h,h_hex(p,n));qa_flag(hc_state,"notify",(load8(p)&1)!=0);qa_flag(hc_state,"indicate",(load8(p)&2)!=0);
    }else if h==8{gs_change(h,h_hex(p,n));}
    else{if op==18{gs_error(op,h,3);}return 0;}
    if op==18{lc_hex(4,"13");}
    if h==6{
        if cj_int(hc_state,"notify"){lc_hex(4,h_cat("1b0600",gs_value));hc_add("notifications");}
        if cj_int(hc_state,"indicate"){gs_pending=1;lc_hex(4,h_cat("1d0600",gs_value));}
    }
    hc_save();return 0;
}
fn gs_att(p,n){
    if !n{return 0;}let op=load8(p);
    if op==30 && gs_pending{gs_pending=0;hc_add("indications");hc_save();return 0;}
    if n<3{return gs_error(op,0,4);}let h=hc_u16(p+1);
    if op==2{
        gs_mtu=h;if gs_mtu<23{gs_mtu=23;}if gs_mtu>517{gs_mtu=517;}return lc_hex(4,"030502");
    }
    if op==4 || op==8 || op==16{return gs_discover(op,p,n);}
    if op==6{return gs_error(op,h,10);}
    if !h || h>h_count(gs_attrs)/2{return gs_error(op,h,1);}
    if op==10{return gs_fetch(op,h,0);}
    if op==12 && n==5{return gs_fetch(op,h,hc_u16(p+3));}
    if op==18 || op==82{return gs_write(op,h,p+3,n-3);}
    return gs_error(op,h,6);
}
fn main(argc,argv){
    let run=hc_args(argc,argv);
    hc_state=c_json("{\"ready\":false,\"connected\":false,\"closed\":false,\"writes\":0,\"notifications\":0,\"indications\":0,\"notify\":false,\"indicate\":false,\"denied\":0,\"slow_started\":false,\"slow_returned\":false,\"error\":null}");
    let keys=qa_words("service characteristic descriptor denied_characteristic slow_characteristic");let i=0;
    while i<h_count(keys){qa_str(hc_state,h_at(keys,i),hc_uuid());i=i+1;}gs_table();
    if !run{
        h_assert(h_equal(gs_attr(6),gs_attr(10)) && h_len(gs_read(6))==1024 && h_equal(gs_attr(7),"0229"),"GATT attribute table");
        gs_change(8,"00ff");h_assert(h_equal(gs_read(8),"00ff") && h_equal(gs_read(7),"0000"),"Descriptor isolation");return hc_check();
    }
    hc_connect(hc_state,600000);lc_start(1);hc_advertise(h_cat("020106",hc_ad(7,hc_wire(j_s(hc_state,"service")))),1);hc_ready();
    while net_now()<hc_finish{
        let cid=lc_le(150);
        if cid==-1{qa_flag(hc_state,"connected",1);hc_save();}
        if cid==-2{qa_flag(hc_state,"closed",1);hc_save();}
        if cid==4{gs_att(lc_payload,lc_length);}
        if gs_slow && net_now()>=gs_slow{
            gs_slow=0;if lc_handle>=0{lc_hex(4,"0b6c61746520726573706f6e7365");}qa_flag(hc_state,"slow_returned",1);hc_save();
        }
    }
    return hc_close();
}
