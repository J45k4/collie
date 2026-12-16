// Shared navigation/forms on real Android widgets. No credentials or network.
import "lib/android-ui-test.flex";
fn un_night(){let text=h_trim(h_out(ut_ok(ut_args("shell","cmd","uimode","night",0,0),"")));h_assert(h_starts(text,"Night mode: "),"Unknown actual night mode");let value=text+h_len("Night mode: ");h_assert(h_equal(value,"auto")||h_equal(value,"yes")||h_equal(value,"no"),"Cannot restore unknown night mode");return value;}
fn un_set_night(value){ut_ok(ut_args("shell","cmd","uimode","night",value,0),"");h_assert(h_equal(un_night(),value),"Android night mode did not restore");return 0;}
fn un_cleanup(){return un_set_night(cj_text(at_extra,"night"));}
fn un_seed(suffix){let sid=h_cat(ut_prefix,h_cat("-",suffix));let title=h_cat3(ut_prefix," ",suffix);let second=j_at(ut_responses("fn main(){return 0;}"),1);let text=j_at(cj_get(j_at(cj_get(cj_get(second,"response"),"output"),0),"content"),0);j_set(text,"text",j_string(h_cat3("**",title,"** reply")));let events=j_array();j_push(events,second);let payload=j_object();j_set(payload,"prompt",j_string(title));j_set(payload,"responses",events);at_case(sid,payload);h_sleep(700);return sid;}
fn un_history(){
    au_tap("Menu");au_tap("Chat history");au_find("Search conversations");
    h_assert(!au_node(at_xml(),"New conversation"),"Chat history still offers new chats");
    return 0;
}
fn main(argc,argv){
    at_preserve=0;at_cleanup_hook=1;
    if at_init(argc,argv,"ui-navigation",j_object())<0{return at_self_test();}
    if at_cleanup{return un_cleanup();}
    if !at_child{at_extra=j_object();j_set(at_extra,"night",j_string(un_night()));return at_parent(argc,argv);}
    let directory=h_join(ut_out,"ui-navigation");let alpha=un_seed("Alpha");un_seed("Beta");
    au_find("Message Collie");let home=at_xml();
    h_assert(!au_node(home,"Chat history") && !au_node(home,"New conversation"),"Chat header still contains conversation controls");
    au_tap("Message Collie");ut_ok(ut_args("shell","input","text","keep%smy%sdraft",0,0),"");h_sleep(400);
    let draft=au_value("Message Collie");
    h_assert(h_equal(draft,"keep my draft")||h_equal(draft,"Keep my draft"),"Composer did not retain typed draft");
    un_history();au_shot(directory,"history");
    au_edit("Search conversations",h_cat(ut_prefix," Alpha"));au_find(h_cat(ut_prefix," Alpha"));
    h_assert(!au_node(at_xml(),h_cat(ut_prefix," Beta")),"History search leaked a nonmatching session");
    au_shot(directory,"history-search");au_tap("Back to conversation");
    h_assert(h_equal(au_value("Message Collie"),draft),"Navigation lost the draft");
    at_pass("Chat history is in the menu and search preserves the main draft");
    un_history();au_tap(h_cat(ut_prefix," Alpha"));au_find(h_cat(ut_prefix," Alpha reply"));
    h_assert(h_equal(au_pref("session"),alpha),"Opening a saved conversation did not load the selected session");
    at_pass("Opening a history entry updates the single main chat");
    au_tap("Menu");au_tap("Chat connection");au_find("Wi-Fi");au_find("Cellular");
    au_shot(directory,"chat-connection");au_tap("Done");au_find("Message Collie");
    at_pass("Android offers chat network settings without a model editor");
    let thread=au_latest(at_xml(),"Open message thread");h_assert(thread,"Missing message thread action");
    ut_tap(thread);au_find("Back to main chat");
    h_assert(!au_node(at_xml(),"Message Collie"),"A phone thread still shows the main composer");
    au_edit("Reply in thread","thread draft");au_shot(directory,"thread");au_tap("Back to main chat");
    au_find("Message Collie");ut_tap(au_latest(at_xml(),"Open message thread"));
    h_assert(h_equal(au_value("Reply in thread"),"thread draft"),"Thread draft was lost");au_tap("Back to main chat");
    at_pass("Phone threads open full screen and preserve their own draft");
    au_tap("Menu");au_tap("Permissions");au_find("Back to conversation");au_shot(directory,"permissions");
    au_tap("Back to conversation");au_find("Message Collie");
    un_history();au_edit("Search conversations",h_cat(ut_prefix," Beta"));let night="yes";
    if h_equal(cj_text(at_extra,"night"),"yes"){night="no";}
    un_set_night(night);h_sleep(1000);
    h_assert(h_equal(au_value("Search conversations"),h_cat(ut_prefix," Beta")),"Activity recreation lost search state");
    au_find(h_cat(ut_prefix," Beta"));un_set_night(cj_text(at_extra,"night"));h_sleep(700);
    at_pass("Activity recreation retains the explicit history search");return at_finish(j_object());
}
