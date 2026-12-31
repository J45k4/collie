import "model.flex";
import "../lib/updates.flex";

// The native host supplies display facts only. No path, URL or archive
// contents are accepted from an event, saved chat or agent command.
fn cu_release(){let item=cj_get(cu_state,"app_update");if item && j_kind(item)==4{return item;}return 0;}
fn cu_release_is(phase){return h_equal(cj_text(cu_release(),"phase"),phase);}
// Both native progress widgets use 0..1000. Receiving all bytes still
// leaves the update in "downloading" until the host verifies the package.
fn cu_release_amount(){
    let update=cu_release();let size=cj_int(update,"size");let received=cj_int(update,"received");
    if size<1 || size>67108864 || received<1{return 0;}
    if received>=size{return 1000;}return received*1000/size;
}
view cu_release_percent(key){
    text(key,text:m_cat("↓ ",m_cat(m_int(cu_release_amount()/10),"%")),size:13,font:"medium",max_lines:1,color:"#c5e3ae");
}
view cu_release_line(key,bg,active){
    column(key,min_height:1,background:bg){
        if active && cu_release_is("downloading"){
            let value=cu_release_amount();
            progress(m_cat(key,"-download"),progress:value,height:3,color:"#c5e3ae",background:bg,description:m_cat("Collie update download ",m_cat(m_int(value/10),"%")));
        }
    }
}
fn cu_choose(condition,yes,no){if condition{return yes;}return no;}
fn cu_release_working(){return cu_release_is("checking") || cu_release_is("downloading") || cu_release_is("installing");}
fn cu_release_can_install(){
    // The Android host uses the default mobile layout and can omit platform.
    if !cu_desktop(){return 1;}
    return !cu_n("busy") && !cu_n("account_busy") && !cu_active() && !cu_n("continuation") && !cj_int(cj_get(cu_state,"account_login"),"running");
}
fn cu_release_ready(){return cu_release_is("ready") && ur_number(cj_text(cu_release(),"version"))>ur_number(collie_version());}
fn cu_release_prompt(){return cu_release_ready() && !cj_int(cu_release(),"later") && cu_release_can_install() && h_equal(cu_s("page"),"chat");}
fn cu_release_message(ready){
    if h_len(cj_text(cu_release(),"detail")){return cj_text(cu_release(),"detail");}
    if cu_release_is("private"){return "GitHub updates use a different signing key. To keep your data, install an APK signed with this build’s key.";}
    if cu_release_is("checking"){return "Checking GitHub for updates…";}
    if cu_release_is("current"){return "You’re up to date.";}
    if cu_release_is("downloading"){return "Downloading and verifying the update…";}
    if cu_release_is("installing"){return "Preparing to install…";}
    if cu_release_is("installed"){return "Update installed. Reopen Collie and restart Collie Web when convenient.";}
    if cu_release_is("error"){return "Couldn’t verify the update. Try again later.";}
    if cu_release_ready(){
        if !cu_release_can_install(){return "Update downloaded. Finish active tasks before installing.";}
        return ready;
    }
    if !cj_int(cu_release(),"enabled"){return "Check now to download the latest stable release from GitHub.";}
    if cu_desktop(){return "Checks GitHub daily while open. You choose when to install.";}
    return "Checks GitHub daily on unmetered networks. You choose when to install.";
}
fn cu_release_editable(){return !cu_release_is("private") && !cu_release_is("installed") && !cu_release_is("unsupported");}
view cu_release_card(key,banner){
    let wide=banner && cu_desktop() && cu_chat_width()>=520;
    let version=cj_text(cu_release(),"version");
    let ready=m_cat(m_cat("Collie ",version)," is ready to install");
    let heading=cu_choose(banner,ready,m_cat("App updates · Collie ",collie_version()));
    column(key,padding_x:16,padding_y:10,gap:8,background:cu_choose(banner,"#1e3028","#191f25"),radius:12){
        if !wide{text(m_cat(key,"-title"),text:heading,size:15,font:"medium",color:"#edf2ed");}
        if !banner{
            text("release-summary",text:cu_release_message(ready),size:14,color:cu_choose(cu_release_is("error"),"#ffce92","#b6c1c3"));
            if cu_release_editable(){
                let toggle=cu_choose(cj_int(cu_release(),"enabled"),"Auto-download · On","Auto-download · Off");
                button("release-auto",text:toggle,action:"release_toggle",enabled:!cu_release_working(),min_height:46,padding_x:12,size:14,color:"#c5e3ae",background:"#242d34",radius:10);
            }
        }
        if cu_release_ready() && !cu_desktop(){
            text(m_cat(key,"-restart"),text:"Installing closes Collie and may interrupt tasks.",size:13,color:"#b6c1c3");
        }
        if cu_release_editable(){
            row(m_cat(key,"-actions"),gap:8){
                if wide{text("release-wide-title",text:ready,weight:1,size:15,font:"medium",color:"#edf2ed");}
                if banner{
                    button("release-later",text:"Later",action:"release_later",min_height:48,weight:!wide,padding_x:18,align:"center",size:14,color:"#edf2ed");
                }else{
                    button("release-check",text:"Check now",description:"Check GitHub and download updates",action:"release_check",enabled:!cu_release_working(),min_height:46,weight:1,align:"center",size:14,color:"#c5e3ae");
                }
                if cu_release_ready(){
                    button(m_cat("release-install-",version),text:cu_choose(cu_desktop(),"Install","Install…"),description:m_cat("Install Collie ",version),action:"release_install",enabled:cu_release_can_install(),min_height:48,weight:!wide,padding_x:18,size:14,align:"center",color:"#10151a",background:"#c5e3ae",radius:12);
                }
            }
        }
    }
}
fn cu_release_event(action,type,key){
    let none=cu_command("none");
    if !h_equal(type,"click") || !cu_release() || cu_release_working() || !cu_release_editable(){return none;}
    let settings=(!cu_desktop() && h_equal(cu_s("page"),"menu")) || (cu_desktop() && cu_settings_visible() && h_equal(cu_settings_section(),"model"));
    if settings && (h_equal(action,"release_toggle") || h_equal(action,"release_check")){return cu_command(action);}
    if !cu_release_ready() || (!settings && !cu_release_prompt()){return none;}
    let version=cj_text(cu_release(),"version");
    let install=h_equal(action,"release_install") && h_equal(key,m_cat("release-install-",version));
    if (install && cu_release_can_install()) || (h_equal(action,"release_later") && !settings){
        let command=cu_command(action);j_set(command,"version",j_string(version));return command;
    }
    return none;
}
