// Trusted pairing parser shared by Linux and the stock Android UI entry point.
// Only the public catalog returned by stream_rows belongs in view state.
import "safe-json.flex";
fn stream_decimal(text,limit){
    let n=h_len(text);if !n || n>5 || (n>1 && load8(text)==48){return -1;}
    let v=0;let i=0;
    while i<n{let c=load8(text+i);if c<48 || c>57{return -1;}v=v*10+c-48;i=i+1;}
    if v>limit{return -1;}return v;
}
fn stream_address(text){
    if h_len(text)>15{return 0;}
    let start=0;let i=0;let count=0;let a=0;let b=0;
    while i<=h_len(text){
        if !load8(text+i) || load8(text+i)==46{
            let part=stream_decimal(h_slice(text+start,i-start),255);
            if part<0{return 0;}
            if !count{a=part;}if count==1{b=part;}
            count=count+1;start=i+1;
        }
        i=i+1;
    }
    return count==4 && (a==10 || a==127 || (a==100 && b>=64 && b<=127) ||
        (a==172 && b>=16 && b<=31) || (a==192 && b==168));
}
fn stream_secret(s){
    if h_len(s)!=64{return 0;}
    let i=0;while i<64{
        let c=load8(s+i);
        if !(c>=48 && c<=57) && !(c>=97 && c<=102){return 0;}
        i=i+1;
    }
    return 1;
}
fn stream_source_name(row){
    let id=cj_text(row,"id");let label=cj_text(row,"label");
    if !h_len(id) || h_len(id)>32 || !h_len(label) || h_len(label)>72 || !h_equal(label,h_trim(label)){return 0;}
    let i=0;while load8(id+i){
        let c=load8(id+i);
        if !(c>=97 && c<=122) && !(c>=65 && c<=90) && !(c>=48 && c<=57) && c!=45 && c!=95{return 0;}
        i=i+1;
    }
    i=0;while load8(label+i){if load8(label+i)<32 || load8(label+i)==127{return 0;}i=i+1;}
    return 1;
}
fn stream_profile(raw){
    if !raw || h_len(raw)>8192{return 0;}
    return stream_validate(sj_parse(raw));
}
fn stream_validate(profile){
    if !h_equal(cj_text(profile,"format"),"collie-stream-v1") || j_count(profile)!=6 ||
        !stream_address(cj_text(profile,"host")) || cj_int(profile,"port")<1024 || cj_int(profile,"port")>65535 ||
        !stream_secret(cj_text(profile,"pin")) || !stream_secret(cj_text(profile,"token")){return 0;}
    let sources=cj_get(profile,"sources");
    if !sources || j_kind(sources)!=3 || !j_count(sources) || j_count(sources)>16{return 0;}
    let seen=j_object();let i=0;
    while i<j_count(sources){
        let row=j_at(sources,i);let id=cj_text(row,"id");let tracks=cj_text(row,"tracks");
        if !stream_source_name(row) || j_count(row)!=3 || j_get(seen,id) ||
            !(h_equal(tracks,"v") || h_equal(tracks,"a") || h_equal(tracks,"va")){return 0;}
        j_set(seen,id,j_bool(1));i=i+1;
    }
    return profile;
}
fn stream_host(profile){return h_cat3(cj_text(profile,"host"),":",h_int(cj_int(profile,"port")));}
fn stream_rows(profile,out){
    let sources=cj_get(profile,"sources");let i=0;let host=stream_host(profile);
    while i<j_count(sources){
        let row=j_at(sources,i);let view=j_object();
        j_set(view,"label",j_get(row,"label"));j_set(view,"host",j_string(host));
        j_set(view,"id",j_get(row,"id"));j_set(view,"tracks",j_get(row,"tracks"));
        j_push(out,view);i=i+1;
    }
    return out;
}

// The protected store is one small array per viewer, never UI navigation.
// Re-pairing the same endpoint replaces it. At most four publishers with
// sixteen sources each, matching the maximum size of the shared gallery.
fn stream_catalog(raw,addition,forget){
    let saved=j_array();
    if h_len(raw){
        if h_len(raw)>65536{return 0;}
        saved=sj_parse(raw);if !saved || j_kind(saved)!=3 || j_count(saved)>4{return 0;}
    }
    let add=0;
    if h_len(addition){
        add=stream_profile(addition);if !add{return 0;}forget=stream_host(add);
    }
    let profiles=j_array();let rows=j_array();let i=0;
    while i<j_count(saved){
        let item=stream_validate(j_at(saved,i));if !item{return 0;}
        if !h_equal(stream_host(item),forget){j_push(profiles,item);stream_rows(item,rows);}
        i=i+1;
    }
    if add{
        if j_count(profiles)>=4{return 0;}
        j_push(profiles,add);stream_rows(add,rows);
    }
    let result=j_object();j_set(result,"profiles",profiles);j_set(result,"rows",rows);return result;
}
fn stream_endpoint(catalog,id){
    let items=cj_get(catalog,"profiles");if !items || id<1{return 0;}
    let i=0;
    while i<j_count(items){
        let profile=j_at(items,i);let n=j_count(j_get(profile,"sources"));
        if id<=n{return profile;}
        id=id-n;i=i+1;
    }
    return 0;
}
fn stream_hello(profile,id,audio){
    let track="v";if audio{track="a";}
    return h_cat3("COLLIE-STREAM-1 ",cj_text(profile,"token"),h_cat3(" ",id,h_cat(" ",track)));
}
fn stream_target(catalog,command){
    let id=cj_int(command,"id");let profile=stream_endpoint(catalog,id);
    if !profile{return 0;}
    let row=j_at(j_get(catalog,"rows"),id-1);
    let kind=cj_text(command,"kind");let audio=h_equal(kind,"media_audio");let track="v";if audio{track="a";}
    if (!audio && !h_equal(kind,"media_video")) || !h_has(cj_text(row,"tracks"),track) ||
        !h_equal(cj_text(row,"host"),cj_text(command,"host")) || !h_equal(cj_text(row,"id"),cj_text(command,"source")){return 0;}
    let out=j_object();j_set(out,"host",j_get(profile,"host"));j_set(out,"port",j_get(profile,"port"));j_set(out,"pin",j_get(profile,"pin"));
    j_set(out,"hello",j_string(stream_hello(profile,cj_text(row,"id"),audio)));j_set(out,"audio",j_bool(audio));return out;
}

// The protocol has one unidirectional track per subscription. The remote SDP
// cannot introduce another media section, a data channel or an input path.
fn stream_sdp(sdp,audio,offer){
    let media="\nm=video ";if audio{media="\nm=audio ";}
    let m=h_find(sdp,"\nm=");
    return h_len(sdp)<=32768 && h_starts(sdp,"v=0") && m>=0 && h_starts(sdp+m,media) &&
        !h_has(sdp+m+1,"\nm=") && h_has(sdp,"a=fingerprint:") && h_has(sdp,"a=candidate:") &&
        !h_has(sdp,"\na=sendrecv") && !h_has(sdp,"\na=inactive") &&
        h_has(sdp,"\na=sendonly")==offer && h_has(sdp,"\na=recvonly")!=offer;
}
