// The emulator's RFCOMM client needs only one SDP service record.
// Multibyte SDP fields are big-endian, unlike the HCI and L2CAP headers.
global sd_service=0;
global sd_record=0;
fn sd_word(n){let p=h_take(2);store8(p,n>>8);store8(p+1,n);return h_hex(p,2);}
fn sd_size(p){return load8(p)*256+load8(p+1);}
fn sd_seq(body){return h_cat3("35",hc_byte(h_len(body)/2),body);}
fn sd_setup(service){
    sd_service=h_hex(h_unhex(h_replace(service,"-","")),16);
    let id=sd_seq(h_cat("1c",sd_service));let protocol=sd_seq("350319010035051900030801");
    sd_record=sd_seq(h_cat3("0900000a00010001090001",id,h_cat3("090004",protocol,"0900053503191002")));
}
fn sd_reply(){
    if lc_length<5{return 0;}let op=load8(lc_payload);let body="";let payload=lc_payload+5;
    let size=sd_size(lc_payload+3);hc_require(size+5==lc_length,"Malformed SDP request");
    let found=0;
    if sd_service{
        let raw=h_hex(payload,size);found=h_has(raw,sd_service) || h_has(raw,"191002") || (op==4 && h_starts(raw,"00010001"));
    }
    if op==2{
        body="0000000000";if found{body="000100010001000100";}
    }else if op==4 || op==6{
        let data="";if found{data=sd_record;}if op==6{data=sd_seq(data);}
        body=h_cat3(sd_word(h_len(data)/2),data,"00");
    }else{return 0;}
    let head=h_cat3(hc_byte(op+1),h_hex(lc_payload+1,2),sd_word(h_len(body)/2));br_send(1,h_cat(head,body));return 1;
}
