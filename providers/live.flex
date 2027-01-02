import "../lib/live-call.flex";
import "codex.flex";

fn lv_uuid(){
    let raw=h_take(16);if syscall(318,raw,16,0,0,0,0)!=16{return 0;}
    store8(raw+6,(load8(raw+6)&15)|64);store8(raw+8,(load8(raw+8)&63)|128);
    let s=h_hex(raw,16);let b=h_buffer();let i=0;
    while i<32{
        if i==8 || i==12 || i==16 || i==20{h_text(b,"-");}
        h_append(b,s+i,1);i=i+1;
    }
    return h_data(b);
}
// Only ChatGPT logins can create a Codex voice session. Never send a Go
// credential, platform key or a caller-provided URL, session or instruction.
fn lv_transport(raw,input){
    if !raw{return c_error("Sign in with ChatGPT to use live voice.");}
    let auth=co_auth_tokens(raw);if !auth{return c_error(co_problem);}
    let body=lv_body(input);if !body{return c_error("Invalid live voice offer.");}
    let session=lv_uuid();let thread=lv_uuid();let request=lv_uuid();
    if !session || !thread || !request{return c_error("Cannot initialize live voice.");}
    let out=co_http_transport(auth);let h=j_need(out,"headers");
    j_set(out,"url",j_string("https://chatgpt.com/backend-api/codex/realtime/calls?intent=quicksilver&architecture=avas"));
    j_set(h,"Accept",j_string("application/sdp"));j_set(h,"OpenAI-Alpha",j_string("quicksilver=v2"));
    j_set(h,"session-id",j_string(session));j_set(h,"thread-id",j_string(thread));
    j_set(h,"x-session-id",j_string(request));j_set(out,"body",body);return out;
}
