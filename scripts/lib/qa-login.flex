// An isolated stdio peer and synthetic account tokens. No user login required.
import "qa.flex";
fn ql_start(path){
    let peer=qa_path("codex");h_compile(qa_cc,"tests/collie/login-server.flex",peer);
    h_setenv("COLLIE_CODEX",peer);h_setenv("COLLIE_LOGIN_MODE","complete");h_setenv("COLLIE_LOGIN_AUTH_FILE",path);
}
fn ql_auth(account,version,issued,expires){
    let claims=qa_str(j_object(),"sub",account);
    if issued{qa_num(claims,"iat",issued);qa_num(claims,"exp",expires);}
    let tokens=qa_str(j_object(),"account_id",account);
    qa_str(tokens,"access_token",h_cat3("synthetic.",qa_base64url(j_dump(claims)),h_cat(".",version)));
    qa_str(tokens,"refresh_token","private-test-token");return j_set(qa_str(j_object(),"auth_mode","chatgpt"),"tokens",tokens);
}
fn ql_plain(account,version){return ql_auth(account,version,0,0);}
fn ql_clean(packet){
    let raw=j_dump(packet);
    h_assert(!h_has(raw,"private-test-token") && !h_has(raw,"synthetic.") && !h_has(raw,"synthetic-private-refresh"),"Authentication token in client state");
}

fn ql_token(payload){return h_cat3("eyJhbGciOiJub25lIn0.",qa_base64url(j_dump(payload)),".synthetic");}
fn ql_profile(name,email,account,plan){
    let profile=qa_str(qa_str(j_object(),"name",name),"email",email);
    qa_str(profile,"picture","https://unused.example/avatar");
    let claims=qa_str(qa_str(j_object(),"chatgpt_account_id",account),"chatgpt_plan_type",plan);
    let access=j_set(j_object(),"https://api.openai.com/profile",profile);
    j_set(access,"https://api.openai.com/auth",claims);qa_str(access,"unrelated","private");
    let tokens=qa_str(j_object(),"account_id",account);qa_str(tokens,"access_token",ql_token(access));
    qa_str(tokens,"id_token",ql_token(c_json("{\"name\":\"Older name\",\"email\":\"old@example.test\"}")));
    qa_str(tokens,"refresh_token","synthetic-private-refresh");
    return j_set(qa_str(j_object(),"auth_mode","chatgpt"),"tokens",tokens);
}
fn ql_alex(){return ql_profile("Alex Example","alex@example.test","account-a","plus");}
fn ql_blair(){return ql_profile("Blair Example","blair@example.test","account-b","business");}
