// The hosts supply HTTPS and private storage. Both use the stock Flexscript
// implementation to decide which (if any) public release can be downloaded.
import "safe-json.flex";
import "version.flex";

fn ur_latest(){return "https://api.github.com/repos/J45k4/collie/releases/latest";}
fn ur_day(){return 86400000;}
fn ur_interval(failed){if failed{return 3600000;}return ur_day();}
fn ur_delay(now,last,failed){
    if last<=0 || now<last{return 0;}
    let remaining=ur_interval(failed)-(now-last);
    if remaining<=0{return 0;}return remaining;
}

// Canonical stable X.Y.Z only. Six digits per component keeps the ordering
// exact on both hosts and prevents integer overflow on untrusted input.
fn ur_number(version){
    let pos=0;let part=0;let result=0;
    while part<3{
        let first=pos;let value=0;
        while c_json_digit(load8(version+pos)){
            if pos-first>=6{return -1;}
            value=value*10+load8(version+pos)-48;pos=pos+1;
        }
        if first==pos || (pos-first>1 && load8(version+first)==48){return -1;}
        result=result*1000000+value;part=part+1;
        if part<3{if load8(version+pos)!=46{return -1;}pos=pos+1;}
    }
    if load8(version+pos){return -1;}return result;
}
fn ur_sha(value){
    if h_len(value)!=64{return 0;}
    let i=0;while i<64{let c=load8(value+i);if !c_json_digit(c) && (c<97 || c>102){return 0;}i=i+1;}
    return 1;
}
fn ur_false(release,key){
    let v=cj_get(release,key);return v && j_kind(v)==5 && !j_value(v);
}
fn ur_result(phase){
    let result=j_object();j_set(result,"phase",j_string(phase));return result;
}
fn ur_download(tag,name){
    return h_cat3("https://github.com/J45k4/collie/releases/download/",tag,h_cat("/",name));
}
fn ur_select(release,android,installed){
    let reject=ur_result("invalid");
    if !ur_false(release,"draft") || !ur_false(release,"prerelease"){return reject;}
    let tag=cj_text(release,"tag_name");let version=tag;
    if load8(tag)==118{version=tag+1;}
    let current=ur_number(installed);let latest=ur_number(version);
    if latest<0 || current<0{return reject;}
    if latest<=current{return ur_result("current");}
    let suffix="-linux-x86_64.tar.gz";if android{suffix="-android-arm64.apk";}
    let name=h_cat3("collie-",version,suffix);
    let url=ur_download(tag,name);
    let assets=cj_get(release,"assets");
    if !assets || j_kind(assets)!=3 || j_count(assets)>256{return reject;}
    let i=0;let asset=0;
    while i<j_count(assets){
        let item=j_at(assets,i);i=i+1;
        if h_equal(cj_text(item,"name"),name){if asset{return reject;}asset=item;}
    }
    if !asset || !h_equal(cj_text(asset,"state"),"uploaded") || !h_equal(cj_text(asset,"browser_download_url"),url){return reject;}
    let digest=cj_text(asset,"digest");let size=cj_get(asset,"size");
    if !h_starts(digest,"sha256:") || !ur_sha(digest+7) || !size || j_kind(size)!=1 || j_value(size)<1 || j_value(size)>67108864{return reject;}
    let out=ur_result("available");
    j_set(out,"version",j_string(version));j_set(out,"url",j_string(url));
    j_set(out,"sha256",j_string(digest+7));j_set(out,"size",size);return out;
}
// Only stock UI code is used for these decisions, including when a custom
// UI is active. The native hosts keep the verified file and URL out of chat.
fn ur_mobile(request){
    if cj_get(request,"release"){return ur_select(sj_parse(cj_text(request,"release")),1,collie_version());}
    let out=j_object();j_set(out,"url",j_string(ur_latest()));
    j_set(out,"delay",j_int(ur_delay(cj_int(request,"now"),cj_int(request,"last"),cj_int(request,"failed"))));
    j_set(out,"interval",j_int(ur_day()));j_set(out,"retry",j_int(ur_interval(1)));return out;
}
