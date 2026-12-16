// Cards are append-only, including across model context compaction. A thread
// points at the original one-based card position. Zero is the main chat.
import "state.flex";
fn thread_message(card){
    let kind=cj_text(card,"kind");
    return h_equal(kind,"user") || h_equal(kind,"assistant");
}
fn thread_parent(cards,id){
    if id<1 || id>j_count(cards){return 0;}
    let card=j_at(cards,id-1);
    if cj_int(card,"thread_id") || !thread_message(card){return 0;}
    return card;
}
