import "system.flex";
import "../../lib/login.flex";
fn sa_text(value,limit){if !value || j_kind(value)!=2 || h_len(j_value(value))>limit{return "";}let source=j_value(value);let out=h_buffer();let i=0;while load8(source+i){let c=load8(source+i);if c>=32 && c!=127{h_append(out,source+i,1);}i=i+1;}return h_trim(h_data(out));}
fn sa_claims(token){let n=h_len(token);if n>65536{return j_object();}let start=h_find(token,".");if start<0{return j_object();}let end=h_find(token+start+1,".");if end<0 || h_find(token+start+end+2,".")>=0{return j_object();}let encoded=h_slice(token+start+1,end);let raw=sh_unbase64(encoded);if !raw{se=0;return j_object();}let parsed=sj_parse(raw);if !parsed || j_kind(parsed)!=4{return j_object();}return parsed;}
fn sa_details(auth){let out=j_object();if !h_equal(cj_text(auth,"auth_mode"),"chatgpt"){return out;}let tokens=cj_get(auth,"tokens");if !h_len(cj_text(tokens,"access_token")){return out;}let access=sa_claims(cj_text(tokens,"access_token"));let identity=sa_claims(cj_text(tokens,"id_token"));let profile=cj_get(access,"https://api.openai.com/profile");let name=sa_text(cj_get(profile,"name"),160);if !h_len(name){name=sa_text(cj_get(identity,"name"),160);}let email=sa_text(cj_get(profile,"email"),254);if !h_len(email){email=sa_text(cj_get(identity,"email"),254);}let account=sa_text(cj_get(tokens,"account_id"),256);if h_len(name){sh_s(out,"name",name);}if h_len(email){sh_s(out,"email",email);}if h_len(account){sh_s(out,"account_id",account);}let i=0;while i<2{let claims=access;if i{claims=identity;}let extra=cj_get(claims,"https://api.openai.com/auth");if h_equal(cj_text(extra,"chatgpt_account_id"),account){let plan=sa_text(cj_get(extra,"chatgpt_plan_type"),64);if h_len(plan){let p=h_slice(plan,h_len(plan));let at=0;let capital=1;while load8(p+at){let c=load8(p+at);if c==95{c=32;}else if capital && c>=97 && c<=122{c=c-32;}store8(p+at,c);capital=c==32;at=at+1;}sh_s(out,"plan",p);i=2;}}i=i+1;}return out;}
fn sa_key(auth){if !h_equal(cj_text(auth,"auth_mode"),"chatgpt"){return sh_fail("Choose a ChatGPT Codex login");}let tokens=cj_get(auth,"tokens");let account=cj_text(tokens,"account_id");let token=cj_text(tokens,"access_token");if !h_len(account) || h_len(account)>256 || !h_len(token) || h_len(token)>65536{return sh_fail("Login is missing a valid access token or account ID");}let both=h_cat(account,token);let i=0;while load8(both+i){let c=load8(both+i);if c<33 || c>126{return sh_fail("Login contains invalid token or account ID fields");}i=i+1;}let access=sa_claims(token);let identity=sa_claims(cj_text(tokens,"id_token"));let user=cj_text(cj_get(access,"https://api.openai.com/auth"),"chatgpt_user_id");if !h_len(user){user=cj_text(access,"sub");}if !h_len(user){user=cj_text(identity,"sub");}if !h_len(user){user=cj_text(sa_details(auth),"email");let lower=h_slice(user,h_len(user));i=0;while load8(lower+i){let c=load8(lower+i);if c>=65 && c<=90{store8(lower+i,c+32);}i=i+1;}user=lower;}if !h_len(user){user=h_sha_bytes(token,h_len(token));}let raw=h_buffer();h_append(raw,account,h_len(account)+1);h_text(raw,user);return h_sha_bytes(h_data(raw),h_size(raw));}
fn sa_registry(){return cj_get(sv,"accounts_registry");}
fn sa_rows(){return sh_array(sa_registry(),"entries");}
fn sa_active(){return cj_text(sa_registry(),"active");}
fn sa_entry(id){let rows=sa_rows();let i=0;while i<j_count(rows){let row=j_at(rows,i);if h_equal(id,cj_text(row,"id")){return row;}i=i+1;}return sh_fail("Saved account no longer exists");}
fn sa_path(id){return h_join(h_join(cj_text(sv,"data"),"accounts"),h_cat(id,".json"));}
fn sa_save(registry){if !sh_save_json(h_join(cj_text(sv,"data"),"accounts.json"),registry){return 0;}j_set(sv,"accounts_registry",registry);return 1;}
fn sa_auth(id){let row=sa_entry(id);if !row{return 0;}let auth=sh_read_json(sa_path(id),j_object(),1048576);if !auth{return 0;}let key=sa_key(auth);if !key || !h_equal(key,cj_text(row,"key")){return sh_fail("Saved login does not match this account; import it again");}return auth;}
fn sa_codex_file(){
    let home=h_getenv("CODEX_HOME");
    if !h_len(home){home=h_join(h_getenv("HOME"),".codex");}
    let path=h_join(home,"auth.json");if load8(path)!=47{return h_absolute(path);}return path;
}
// Remember only the most recent version of each file. A replacement can
// preserve the old size and mtime, so include the inode as well.
fn sa_changed(id,path){
    if !h_len(path){return 0;}
    let st=sh_stat(path,1);
    if !st || (load64(st+24)&61440)!=32768 || load64(st+48)>1048576{return 0;}
    let stamp=h_cat3(h_int(load64(st+48)),":",h_cat3(h_int(load64(st+88)),":",h_cat3(h_int(load64(st+96)),":",h_int(load64(st+8)))));
    let cache=cj_array(sv,"auth_stamps");let key=h_cat(id,path);let i=0;
    while i<j_count(cache){
        let saved=j_at(cache,i);i=i+1;
        if h_equal(cj_text(saved,"key"),key){
            if h_equal(cj_text(saved,"stamp"),stamp){return 0;}
            sh_s(saved,"stamp",stamp);return 1;
        }
    }
    let saved=j_object();sh_s(saved,"key",key);sh_s(saved,"stamp",stamp);j_push(cache,saved);
    if j_count(cache)>128{j_set(sv,"auth_stamps",j_array());}return 1;
}
fn sa_access(auth){return cj_text(cj_get(auth,"tokens"),"access_token");}
// JWT dates are freshness hints only. The saved account AND user must
// match independently before considering either source.
fn sa_candidate(row,path,current,discovered){
    let auth=sh_read_json(path,0,1048576);let key=0;if auth{key=sa_key(auth);}se=0;
    if !key || !h_equal(key,cj_text(row,"key")){return current;}
    let token=sa_access(auth);let claims=sa_claims(token);let until=cj_int(claims,"exp");let now=sh_clock()/1000;
    if until && until<=now{return current;}
    if !current{return auth;}
    let previous=sa_access(current);
    if h_equal(token,previous){if discovered{return current;}return auth;}
    let old=sa_claims(previous);let expires=cj_int(old,"exp");
    if expires && expires<=now{return auth;}
    let issued=cj_int(claims,"iat");let prior=cj_int(old,"iat");
    if issued && prior && issued!=prior{if issued>prior{return auth;}return current;}
    if until!=expires{if until>expires{return auth;}return current;}
    // An undated alternative must not displace a usable explicit login.
    if discovered{return current;}return auth;
}
fn sa_refresh(id){
    let codex="";
    if !cj_int(sv,"explicit_auth") && !cj_int(sv,"fixture_enabled"){codex=sa_codex_file();}
    let rows=sa_rows();let i=0;
    while i<j_count(rows){
        let row=j_at(rows,i);let account=cj_text(row,"id");i=i+1;
        if !id || h_equal(account,id){
            let source=cj_text(row,"source");let selected=h_equal(account,sa_active());
            let alternate=selected && h_len(codex) && !h_equal(codex,source);
            let changed=sa_changed(account,source);
            let refreshed=alternate && sa_changed(account,codex);
            if changed || refreshed{
                let stored=sa_auth(account);se=0;let best=stored;
                if changed{best=sa_candidate(row,source,best,0);}
                if refreshed{best=sa_candidate(row,codex,best,1);}
                if best && (!stored || !h_equal(j_dump(best),j_dump(stored))){
                    if sh_save_json(sa_path(account),best) && !h_equal(sa_access(best),sa_access(stored)){
                        sa_clear_limit(account);
                        if selected{
                            let state=cj_get(sv,"state");let cards=sh_array(state,"cards");let count=j_count(cards);
                            if count && h_equal(cj_text(j_at(cards,count-1),"kind"),"error") && login_rejected(cj_text(j_at(cards,count-1),"text")){sh_n(state,"login_restored_through",count);}
                        }
                    }
                    se=0;
                }
            }
        }
    }
    return 0;
}
fn sa_add(auth,source,activate){let key=sa_key(auth);if !key{return 0;}let rows=sa_rows();let found=0;let i=0;while i<j_count(rows){if h_equal(cj_text(j_at(rows,i),"key"),key){found=sh_copy(j_at(rows,i));}i=i+1;}if !found{if j_count(rows)>=32{return sh_fail("Up to 32 accounts can be saved");}found=j_object();sh_s(found,"id",sh_id());sh_s(found,"key",key);}let dir=h_join(cj_text(sv,"data"),"accounts");let st=sh_stat(dir,0);if st && (load64(st+24)&61440)!=16384{return sh_fail("Account storage must be a private directory");}h_mkdir(dir);syscall(90,dir,448,0,0,0,0);if source && !h_equal(h_dir(source),dir){sh_s(found,"source",source);}if !sh_save_json(sa_path(cj_text(found,"id")),auth){return 0;}let next=j_array();let replaced=0;i=0;while i<j_count(rows){let row=j_at(rows,i);if h_equal(cj_text(row,"id"),cj_text(found,"id")){row=found;replaced=1;}j_push(next,row);i=i+1;}if !replaced{j_push(next,found);}let active=sa_active();if activate || !h_len(active){active=cj_text(found,"id");}let registry=j_object();sh_s(registry,"active",active);j_set(registry,"entries",next);if !sa_save(registry){return 0;}sa_clear_limit(cj_text(found,"id"));return found;}
fn sa_display(){let out=j_array();if !cj_int(sv,"account_metadata"){return out;}let rows=sa_rows();let i=0;while i<j_count(rows){let id=cj_text(j_at(rows,i),"id");let auth=sa_auth(id);let available=auth!=0;let row=sa_details(auth);se=0;sh_s(row,"id",id);sh_b(row,"active",h_equal(id,sa_active()));sh_b(row,"available",available);j_push(out,row);i=i+1;}return out;}
fn sa_load_initial(){
    let path=cj_text(sv,"auth_file");
    if !sa_changed("initial",path){return 0;}
    let auth=sh_read_json(path,0,1048576);
    if auth && sa_key(auth){sa_add(auth,path,cj_int(sv,"explicit_auth"));}
    se=0;return 0;
}
fn sa_read_auth(){
    if !cj_int(sv,"account_metadata"){return 0;}
    // Codex may finish signing in after Collie opened. Pin that first
    // identity in the registry before allowing a request to use it.
    if !h_len(sa_active()){sa_load_initial();}
    if !h_len(sa_active()){return 0;}
    sa_refresh(sa_active());return sa_auth(sa_active());
}
fn sa_authenticated(){if cj_int(sv,"fixture_enabled"){return 1;}let auth=sa_read_auth();let ok=auth && h_equal(cj_text(auth,"auth_mode"),"chatgpt") && h_len(cj_text(cj_get(auth,"tokens"),"access_token"));if !ok && !j_count(sa_rows()) && sa_opencode_auth(){ok=1;}se=0;return ok;}
fn sa_account(){if !cj_int(sv,"account_metadata"){return j_object();}let auth=sa_read_auth();se=0;return sa_details(auth);}
fn sa_limit_until(id){
    let limits=cj_get(sv,"account_limits");
    if !limits || !h_len(id){return 0;}
    return cj_int(limits,id);
}
fn sa_mark_limited(id,resets_at){
    if !h_len(id){return 0;}
    let now=sh_clock()/1000;let until=resets_at;
    if until<=now{until=now+300;}
    let limits=cj_get(sv,"account_limits");
    if !limits || j_kind(limits)!=4{limits=j_object();j_set(sv,"account_limits",limits);}
    sh_n(limits,id,until);return 0;
}
fn sa_clear_limit(id){
    let limits=cj_get(sv,"account_limits");
    if limits && j_kind(limits)==4 && h_len(id){j_set(sv,"account_limits",sh_without(limits,id));}
    if h_len(id) && !h_equal(id,"opencode_go"){sh_b(sv,"opencode_fallback",0);}
    return 0;
}
fn sa_opencode_file(){
    let path=h_getenv("COLLIE_OPENCODE_AUTH");
    if !h_len(path){
        let base=h_getenv("XDG_DATA_HOME");
        if !h_len(base){base=h_join(h_getenv("HOME"),".local/share");}
        path=h_join(h_join(base,"opencode"),"auth.json");
    }
    if load8(path)!=47{return h_absolute(path);}
    return path;
}
fn sa_opencode_valid(key){
    if !key || !h_len(key) || h_len(key)>4096{return 0;}
    let i=0;while load8(key+i){let c=load8(key+i);if c<33 || c>126{return 0;}i=i+1;}
    return 1;
}
fn sa_opencode_auth(){
    if !cj_int(sv,"account_metadata"){return 0;}
    let key="";
    let explicit=h_getenv("COLLIE_OPENCODE_AUTH");
    if !(explicit && h_len(explicit)) && !cj_int(sv,"fixture_enabled"){
        key=h_getenv("OPENCODE_API_KEY");
        if !h_len(key){key=h_getenv("OPENCODE_ZEN_API_KEY");}
    }
    if !h_len(key){
        let data=sh_read_json(sa_opencode_file(),0,1048576);
        let entry=cj_get(data,"opencode-go");
        if entry && j_kind(entry)==4 && (!cj_get(entry,"type") || h_equal(cj_text(entry,"type"),"api")){
            key=cj_text(entry,"key");
        }
    }
    se=0;
    if !sa_opencode_valid(key){return 0;}
    let out=j_object();sh_s(out,"auth_mode","opencode_go");sh_s(out,"key",key);return out;
}
fn sa_opencode_ready(){return sa_opencode_auth()!=0 && sa_limit_until("opencode_go")<=sh_clock()/1000;}
// Pick in registry order starting with the selected account. A linked phone
// uses the same cooldowns without switching the desktop conversation's login.
fn sa_available(tried,include_active){
    if !cj_int(sv,"account_metadata"){return 0;}
    let current=sa_active();let rows=sa_rows();let count=j_count(rows);
    if !count || !h_len(current){return 0;}
    let pos=0;let i=0;let now=sh_clock()/1000;
    while i<count{if h_equal(cj_text(j_at(rows,i),"id"),current){pos=i;}i=i+1;}
    let step=0;if !include_active{step=1;}
    while step<count{
        let id=cj_text(j_at(rows,(pos+step)%count),"id");step=step+1;
        if !sa_tried_has(tried,id) && sa_limit_until(id)<=now{
            sa_refresh(id);let auth=sa_auth(id);se=0;let token=sa_access(auth);
            if h_len(token) && h_len(token)<=32768{
                let exp=cj_int(sa_claims(token),"exp");
                if !(exp>0 && exp<=now){return id;}
            }
        }
    }
    return 0;
}
fn sa_ready_openai(){
    let id=sa_available(0,1);if !id{return 0;}
    if h_equal(sa_active(),id){return 1;}
    return sa_use_alternate(id);
}
fn sa_tried_has(tried,id){
    if !tried || j_kind(tried)!=3{return 0;}
    let i=0;while i<j_count(tried){if h_equal(j_value(j_at(tried,i)),id){return 1;}i=i+1;}
    return 0;
}
fn sa_use_alternate(cand){
    let registry=sh_copy(sa_registry());sh_s(registry,"active",cand);
    if !sa_save(registry){se=0;return 0;}
    sh_s(sv,"auth_file",sa_path(cand));
    let settings=cj_get(sv,"settings");
    if settings && j_kind(settings)==4{j_set(sv,"settings",sh_without(settings,"auth_file"));}
    return 1;
}
fn sa_failover(tried,resets_at,mark_current){
    if !cj_int(sv,"account_metadata"){return 0;}
    let current=sa_active();if !h_len(current){return 0;}
    if mark_current{sa_mark_limited(current,resets_at);}
    if tried && j_kind(tried)==3 && !sa_tried_has(tried,current){j_push(tried,j_string(current));}
    let cand=sa_available(tried,0);if !cand{return 0;}
    return sa_use_alternate(cand);
}
fn sa_init(){
    let registry=sh_read_json(h_join(cj_text(sv,"data"),"accounts.json"),j_parse("{\"active\":\"\",\"entries\":[]}"),1048576);
    if !registry || j_kind(registry)!=4 || j_kind(cj_get(registry,"entries"))!=3 || j_count(cj_get(registry,"entries"))>32{
        return sh_fail("Invalid saved account registry");
    }
    let rows=j_get(registry,"entries");let ids=j_object();let keys=j_object();let i=0;
    while i<j_count(rows){
        let row=j_at(rows,i);let id=cj_text(row,"id");let key=cj_text(row,"key");let source=cj_text(row,"source");
        if h_len(id)!=32 || !sh_valid(id,32) || h_len(key)!=64 || !sh_valid(key,64) || j_get(ids,id) || j_get(keys,key) || (h_len(source) && load8(source)!=47){
            return sh_fail("Invalid saved account entry");
        }
        j_set(ids,id,j_bool(1));j_set(keys,key,j_bool(1));i=i+1;
    }
    let active=cj_text(registry,"active");
    if (j_count(rows) && !j_get(ids,active)) || (!j_count(rows) && h_len(active)){
        return sh_fail("The selected account is missing from the registry");
    }
    j_set(sv,"accounts_registry",registry);
    let settings=cj_get(sv,"settings");let legacy=cj_text(settings,"auth_file");
    if cj_int(sv,"explicit_auth") || (cj_int(sv,"account_metadata") && h_len(legacy) && !h_len(active)){
        sa_load_initial();
    }
    // Keep an unreadable legacy source available for a later retry. Once
    // the registry owns a login, it also owns the reference to its source.
    if cj_int(sv,"account_metadata") && h_len(legacy) && h_len(sa_active()){
        j_set(sv,"settings",sh_without(settings,"auth_file"));
    }
    if !cj_get(sv,"account_limits"){j_set(sv,"account_limits",j_object());}
    sh_b(sv,"opencode_fallback",0);
    return 1;
}
