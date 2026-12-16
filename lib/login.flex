// These provider errors also occur in saved transcripts from older builds.
// Only exact authentication failures should offer an account action.
import "state.flex";
fn login_rejected(text){
    return h_equal(text,"Codex login rejected; update your account login") ||
           h_equal(text,"ChatGPT login rejected. Let Codex refresh auth.json or run codex login.");
}
fn login_required(text){
    return login_rejected(text) || h_equal(text,"Sign in with ChatGPT before sending a message") ||
           h_equal(text,"Import ChatGPT auth.json from Menu first.");
}
// Only retry the last unanswered user message. Never replay a tool or a
// partially completed turn, even if an earlier failure had the same text.
fn login_retryable(state,id){
    let cards=cj_get(state,"cards");
    if id<2 || id!=cj_int(state,"login_restored_through") || id!=j_count(cards){return 0;}
    let error=j_at(cards,id-1);let user=j_at(cards,id-2);
    return h_equal(cj_text(error,"kind"),"error") && login_rejected(cj_text(error,"text")) &&
           h_equal(cj_text(user,"kind"),"user") && cj_int(error,"thread_id")==cj_int(user,"thread_id");
}
