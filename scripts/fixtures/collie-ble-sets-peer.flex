// Extended and periodic advertising oracle. Match complete AD structures,
// including fragmented 450+ byte payloads, before reporting an observation.
import "bluetooth/hci.flex";
global es_wire=0;
global es_fragments=0;
global es_sync=0;
fn es_bytes(seed,size){
    let raw=h_take(size);let i=0;while i<size{store8(raw+i,seed+i*73);i=i+1;}return h_hex(raw,size);
}
fn es_add(table,name,seed,size){qa_str(table,name,es_bytes(seed,size));}
fn es_counts(table){
    let o=j_object();let pairs=j_value(table);let i=0;
    while i<h_count(pairs){qa_num(o,load64(h_at(pairs,i)),0);i=i+1;}return o;
}
fn es_ad(value){return hc_ad(33,h_cat(es_wire,value));}
fn es_seed(){
    let state=c_json("{\"ready\":false,\"ad_metadata\":{},\"fragment_reports\":0,\"periodic_sync_state\":\"none\",\"errors\":[]}");
    let id=hc_uuid();qa_str(state,"service",id);es_wire=hc_wire(id);
    let ads=j_object();let periodic=j_object();let normal=j_object();let oversized=j_object();
    es_add(ads,"initial",0,96);
    es_add(ads,"updated",129,150);
    es_add(ads,"large",17,100);
    es_add(ads,"scan_response",61,80);
    es_add(ads,"scan_response_update",71,90);
    es_add(ads,"event_limit",155,80);
    es_add(ads,"startup_timeout",19,80);
    es_add(ads,"startup_close",23,80);
    es_add(ads,"operation_before",31,80);
    es_add(ads,"operation_after",37,80);
    es_add(ads,"after_timeout",43,80);
    es_add(ads,"live_revoke",47,80);
    es_add(ads,"radio_shutdown",53,80);
    es_add(ads,"process_death",59,80);
    es_add(ads,"conversation",67,80);
    es_add(ads,"queued_close",79,80);
    es_add(ads,"after_restart",83,80);
    es_add(ads,"runtime_revoke",89,80);
    es_add(ads,"blocked_reopen",97,80);
    es_add(ads,"background_before",101,80);
    es_add(ads,"background_update",107,80);
    es_add(ads,"background_start",109,80);
    es_add(ads,"queued_expired",113,80);
    es_add(periodic,"initial",215,110);es_add(periodic,"updated",42,125);es_add(periodic,"background_start",109,80);
    let i=0;while i<3{let key=h_int(61440+i);es_add(normal,key,7+i,110);es_add(oversized,key,7+i,210);i=i+1;}
    j_set(state,"ads",ads);j_set(state,"periodic",periodic);j_set(state,"manufacturers",normal);j_set(state,"oversized_manufacturers",oversized);
    j_set(state,"ad_seen",es_counts(ads));j_set(state,"periodic_seen",es_counts(periodic));
    qa_str(state,"peer_packet",es_ad(es_bytes(87,96)));es_fragments=h_zero(h_take(64*1696),64*1696);return state;
}
fn es_match(data,n,periodic){
    let at=0;let payload=0;let size=0;let manufacturers=0;
    while at<n{
        let len=load8(data+at);if !len || at+len+1>n{return 0;}
        let kind=load8(data+at+1);let value=data+at+2;
        if kind==33 && !payload && len>=17{
            if !h_bytes(value,h_unhex(es_wire),16){return 0;}
            payload=value+16;size=len-17;
        }else if kind==255 && len==113 && !periodic{
            let company=hc_u16(value);if company<61440 || company>=61443{return 0;}
            let bit=1<<(company-61440);if manufacturers&bit{return 0;}
            if !h_equal(h_hex(value+2,110),j_s(j_need(hc_state,"manufacturers"),h_int(company))){return 0;}
            manufacturers=manufacturers|bit;
        }else if kind!=1 || periodic{return 0;}
        at=at+1+len;
    }
    if !payload{return 0;}
    let table="ads";if periodic{table="periodic";}
    let fields=j_value(j_need(hc_state,table));let text=h_hex(payload,size);let i=0;
    while i<h_count(fields){
        let key=load64(h_at(fields,i));
        if h_equal(text,j_value(load64(h_at(fields,i)+8))){
            if h_equal(key,"large"){if manufacturers!=7{return 0;}}
            else if manufacturers{return 0;}
            return key;
        }
        i=i+1;
    }
    return 0;
}
fn es_seen(row,data,n){
    let mark=h_mark();let key=es_match(data,n,!row);h_reset(mark);if !key{return 0;}
    let field="periodic_seen";
    if row{
        field="ad_seen";let flags=hc_u16(row);
        let info=qa_str(j_object(),"address",hc_address(row+3));qa_num(info,"sid",load8(row+11));
        qa_flag(info,"legacy",(flags&16)!=0);qa_flag(info,"scan_response",(flags&8)!=0);
        qa_num(info,"primary_phy",load8(row+9));qa_num(info,"secondary_phy",load8(row+10));qa_num(info,"bytes",n);
        j_set(j_need(hc_state,"ad_metadata"),key,info);
        if !es_sync && !(flags&16) && (h_equal(key,"initial") || h_equal(key,"background_start")){
            es_sync=1;qa_str(hc_state,"periodic_sync_state","PENDING");
            let args=h_cat3("00",hc_byte(load8(row+11)),h_cat(h_hex(row+2,7),"0000f40100"));
            if hc_issue(0x2044,args){j_push(j_need(hc_state,"errors"),j_string("Could not start periodic synchronization"));}
        }
    }
    let counts=j_need(hc_state,field);qa_num(counts,key,j_n(counts,key)+1);hc_save();return 1;
}
fn es_report(row){
    let flags=hc_u16(row);let status=(flags>>5)&3;let key=((load64(row+2)&0x00ffffffffffffff)|(load8(row+11)<<56));
    let now=net_now();let i=0;let oldest=es_fragments;let slot=0;
    while i<64{
        let entry=es_fragments+i*1696;
        if load64(entry)<load64(oldest){oldest=entry;}
        if load64(entry)>now-1000 && load64(entry+8)==key && load64(entry+16)==(flags&31){slot=entry;}
        i=i+1;
    }
    let size=0;if slot{size=load64(slot+24);}else{slot=oldest;}
    store64(slot,0);let n=load8(row+23);if status>=2 || size+n>1650{return 0;}
    h_copy(slot+32+size,row+24,n);size=size+n;
    if status==1{
        store64(slot,now);store64(slot+8,key);store64(slot+16,flags&31);store64(slot+24,size);hc_add("fragment_reports");return 0;
    }
    return es_seen(row,slot+32,size);
}
fn es_meta(data,n){
    if n<2{return 0;}let kind=load8(data);
    if kind==13{
        let count=load8(data+1);let pos=2;
        while count && pos+24<=n{
            let next=pos+24+load8(data+pos+23);if next>n{return 0;}
            es_report(data+pos);count=count-1;pos=next;
        }
    }
    if kind==14{
        let state="ESTABLISHED";if load8(data+1){state="ERROR";}qa_str(hc_state,"periodic_sync_state",state);hc_save();
    }
    if kind==15 && n>=8 && !load8(data+6) && n==8+load8(data+7){es_seen(0,data+8,n-8);}
    if kind==16{qa_str(hc_state,"periodic_sync_state","LOST");hc_save();}
    return 0;
}
fn es_start(){
    hc_cmd(0x2041,"0000010130003000");hc_cmd(0x2042,"010000000000");
    hc_cmd(0x2036,"000000a00000a00000070000000000000000007f0100010900");
    let ad=j_s(hc_state,"peer_packet");hc_cmd(0x2037,h_cat3("000301",hc_byte(h_len(ad)/2),ad));
    hc_cmd(0x203e,"00500050000000");let periodic=es_ad(es_bytes(103,80));
    hc_cmd(0x203f,h_cat3("0003",hc_byte(h_len(periodic)/2),periodic));hc_cmd(0x2040,"0100");hc_cmd(0x2039,"010100000000");
}
fn es_test(state){
    hc_state=state;let data=es_ad(j_s(j_need(state,"ads"),"large"));let i=2;
    h_assert(!es_match(h_unhex(data),h_len(data)/2,0),"Partial manufacturer set accepted");
    while i>=0{data=h_cat(data,hc_ad(255,h_cat(hc_word(61440+i),es_bytes(7+i,110))));i=i-1;}
    let p=h_unhex(data);let n=h_len(data)/2;
    h_assert(n>450 && h_equal(es_match(p,n,0),"large") && !es_match(p,n-1,0),"Extended AD verification");
    store8(p+n-1,0);h_assert(!es_match(p,n,0),"Corrupt manufacturer bytes accepted");return hc_check();
}
fn main(argc,argv){
    let run=hc_args(argc,argv);let state=es_seed();if !run{return es_test(state);}
    hc_connect(state,900000);es_start();hc_ready();
    while net_now()<hc_finish{if hc_event(250)==62{es_meta(hc_data,hc_len);}}
    return hc_close();
}
