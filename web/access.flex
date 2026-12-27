// The web process never reads the provider login. Browser grants live outside
// the agent's session folders. The CLI and listener serialize changes here.
import "../desktop/host/system.flex";
global web_data=0;
global web_lock=-1;
global web_sha=0;
global web_cmp=0;
global web_cred=0;
global web_code=0;
// A model-only grant cannot open a browser session, and no existing browser
// token or browser pairing code is ever accepted for model requests.
global web_model_cred=0;
global web_model_code=0;
global web_last_try=0;

fn web_digest(text){
    let b=h_take(32);
    h_assert(ffi_call(web_sha,text,h_len(text),b,0,0,0)==b,"Cannot hash web credential");
    return h_hex(b,32);
}
fn web_matches(a,b){
    return h_len(a)==64 && h_len(b)==64 && !ffi_call_i32(web_cmp,a,b,64,0,0,0);
}
fn web_private(dir){
    h_mkdir(dir);let st=sh_stat(dir,0);
    h_assert(st && (load64(st+24)&0xf03f)==0x4000 && (load64(st+28)&0xffffffff)==syscall(102,0,0,0,0,0,0),
        "Use a private web data directory owned by you (mode 0700).");
    return sh_real(dir);
}
fn web_access_init(dir){
    web_data=web_private(dir);
    let keys=web_private(h_join(web_data,".web"));
    h_assert(web_open_keys(keys),"Cannot open the pairing directory");
}
fn web_open_keys(keys){
    web_lock=syscall(2,h_join(keys,"lock"),0xa0042,384,0,0,0);
    if web_lock<0{return 0;}
    web_code=h_join(keys,"pair.json");web_cred=h_join(keys,"browsers.json");
    web_model_code=h_join(keys,"model-pair.json");web_model_cred=h_join(keys,"model-devices.json");
    if web_sha && web_cmp{return 1;}
    let lib=ffi_open("libcrypto.so.3");h_assert(lib,"OpenSSL 3 is required");
    web_sha=ffi_symbol(lib,"SHA256");web_cmp=ffi_symbol(lib,"CRYPTO_memcmp");
    h_assert(web_sha && web_cmp,"OpenSSL 3 digest functions unavailable");return 1;
}
fn web_lock_keys(){return syscall(73,web_lock,2,0,0,0,0)==0;}
fn web_unlock(value){syscall(73,web_lock,8,0,0,0,0);return value;}
fn web_store(path,value){
    let text=j_dump(value);return sh_atomic(path,text,h_len(text));
}
fn web_issue_code(path){
    let random=h_take(8);h_assert(syscall(318,random,8,0,0,0,0)==8,"Missing random source");
    let code=h_int(1000000000+((load64(random)&0x7fffffffffffffff)%9000000000));
    let record=sh_s(j_object(),"hash",web_digest(code));sh_n(record,"expires",sh_clock()+600000);sh_n(record,"tries",5);
    if !web_lock_keys(){return 0;}
    if !web_store(path,record){return web_unlock(0);}
    return web_unlock(code);
}
fn web_new_code(models){
    let path=web_code;if models{path=web_model_code;}
    let code=web_issue_code(path);h_assert(code,"Cannot save pairing request");
    if models{h_print(2,"Use only in Collie on Android → Accounts → Link desktop. This grants model usage until revoked.\n");}
    // Print only to the caller. Never log the code in the running server.
    h_print(1,h_cat3(h_slice(code,5)," ",code+5));h_print(1,"\n");
    h_print(2,"Use this code once within 10 minutes. A new code replaces it.\n");
    return 0;
}
fn web_revoke_files(pending,grants){
    if !web_lock_keys(){return 0;}
    let ok=web_store(pending,j_object()) && web_store(grants,j_array());
    return web_unlock(ok);
}
fn web_revoke(models){
    if models{
        h_assert(web_revoke_files(web_model_code,web_model_cred),"Unable to revoke model access");
        h_print(1,"All linked phones and pending account codes revoked.\n");return 0;
    }
    h_assert(web_revoke_files(web_code,web_cred),"Unable to revoke browser access");
    h_print(1,"All browser sessions and pending codes revoked.\n");return 0;
}
fn web_digits(text){
    if h_len(text)!=10{return 0;}
    let i=0;while i<10{let c=load8(text+i);if c<48 || c>57{return 0;}i=i+1;}return 1;
}
fn web_grant_active(row,now){
    let exp=cj_get(row,"expires");
    if !exp || j_kind(exp)!=1{return 0;}
    let v=j_value(exp);return v==0 || v>now;
}
fn web_pair(code,remember){return web_exchange_code(web_code,web_cred,code,remember);}
fn web_exchange_code(path,grants,code,remember){
    if !web_digits(code) || !web_lock_keys(){return 0;}
    let pending=sh_read_json(path,0,1024);let now=sh_clock();let left=cj_int(pending,"tries");
    if left<=0 || now>=cj_int(pending,"expires"){return web_unlock(0);}
    let valid=web_matches(web_digest(code),cj_text(pending,"hash"));
    if valid{pending=j_object();}else{sh_n(pending,"tries",left-1);}
    if !web_store(path,pending) || !valid{return web_unlock(0);}
    let entries=sh_read_json(grants,j_array(),16384);
    let active=j_array();let i=0;
    if entries && j_kind(entries)==3{
        while i<j_count(entries){
            let entry=j_at(entries,i);i=i+1;
            if web_grant_active(entry,now) && j_count(active)<15{j_push(active,entry);}
        }
    }
    let token=h_cat(sh_id(),sh_id());let record=sh_s(j_object(),"hash",web_digest(token));
    if remember{sh_n(record,"expires",0);}
    else{sh_n(record,"expires",now+43200000);}
    let next=j_array();j_push(next,record);i=0;
    while i<j_count(active){j_push(next,j_at(active,i));i=i+1;}
    if !web_store(grants,next){return web_unlock(0);}
    return web_unlock(token);
}
fn web_authorized(header,logout){
    if h_len(header)!=71 || !h_starts(header,"Bearer "){return 0;}
    return web_check_grant(web_cred,web_digest(header+7),logout);
}
fn web_check_grant(grants,hash,logout){
    if logout && !web_lock_keys(){return 0;}
    let rows=sh_read_json(grants,0,16384);let valid=0;let keep=j_array();let i=0;
    if rows && j_kind(rows)==3{
        let now=sh_clock();while i<j_count(rows){
            let row=j_at(rows,i);i=i+1;
            if web_grant_active(row,now){
                if web_matches(cj_text(row,"hash"),hash){valid=1;}else{j_push(keep,row);}
            }
        }
    }
    if logout{return web_unlock(valid && web_store(grants,keep));}
    return valid;
}
