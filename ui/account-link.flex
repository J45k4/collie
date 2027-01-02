// Pairing codes exist only in the native desktop view. Phone credentials are
// handled in the protected Android dialog, outside the UI state and chat.
fn cu_phone_count(){
    if cu_n("phone_devices")==1{return "1 phone linked";}
    return m_cat(m_int(cu_n("phone_devices"))," phones linked");
}
view cu_link_phone(){
    column("link-phone",padding:16,gap:9,background:"#191f25",radius:12){
        text("link-phone-title",text:"Use these accounts on Android",size:17,font:"medium",color:"#edf2ed");
        text("link-phone-detail",text:"Linked phones can use your subscriptions for chat and GPT-Live calls. Each phone keeps its own chats, tools and permissions.",size:14,color:"#a4b2b5");
        if cu_n("phone_devices")>0{text("link-phone-count",text:cu_phone_count(),size:14,color:"#c5e3ae");}
        if h_len(cu_s("phone_code")){
            text("link-phone-how",text:"On Android, open Accounts → Link desktop. Enter this address and one-time code within 10 minutes.",size:14,color:"#edf2ed");
            text("link-phone-address",text:cu_s("phone_address"),selectable:1,size:15,color:"#c5e3ae");
            text("link-phone-code",text:cu_s("phone_code"),font:"mono",size:26,color:"#c5e3ae");
        }
        if h_len(cu_s("phone_note")){text("link-phone-note",text:cu_s("phone_note"),size:14,color:"#c4cecf");}
        if cu_n("phone_confirm"){
            text("link-phone-confirm",text:"Disconnect every linked phone and cancel pending codes? Paired browsers and calls already in progress stay connected.",size:14,color:"#edf2ed");
            row("link-phone-confirm-actions",gap:10){
                button("link-phone-cancel",text:"Cancel",action:"phone_keep",min_height:40,padding_x:12,size:14,color:"#edf2ed",background:"#242d34",radius:9);
                button("link-phone-ok",text:"Revoke all phones",action:"phone_revoke",min_height:40,padding_x:12,size:14,color:"#f1aaa6");
            }
        }else{
            row("link-phone-actions",gap:8){
                button("link-phone-pair",text:"Link Android",action:"phone_pair",min_height:42,padding_x:14,size:14,color:"#10151a",background:"#c5e3ae",radius:9);
                button("link-phone-revoke",text:"Revoke phones…",action:"phone_confirm",min_height:42,padding_x:12,size:14,color:"#c4cecf");
            }
        }
    }
}
fn cu_link_status(){
    let link=cu_link();let status=cj_text(link,"state");
    if h_equal(status,"broken"){return "Link unavailable · Pair again";}
    if !cj_int(link,"linked"){return "Link your computer to use its accounts";}
    if !cu_link_active(){return "Using phone accounts";}
    if h_equal(status,"checking"){return "Checking desktop…";}
    if h_equal(status,"revoked"){return "Desktop access revoked · Link again";}
    if h_equal(status,"error"){return "Desktop connection failed · Check link";}
    if h_equal(status,"login"){return "Check the account on your computer";}
    if h_equal(status,"empty"){return "No desktop account available";}
    if h_equal(status,"offline"){
        if cu_phone_needs_login(){return "Desktop offline · Sign in on this phone";}
        if cu_phone_login(){return "Desktop offline · Using phone accounts";}
        return "Desktop offline · Add a phone login";
    }
    if h_equal(status,"online"){
        if h_equal(cj_text(link,"provider"),"opencode_go"){return "Desktop · OpenCode Go · GLM-5.4";}
        if h_len(cj_text(link,"label")){return m_cat("Desktop · ",cj_text(link,"label"));}
        return "Desktop · ChatGPT";
    }
    return "Using desktop when connected";
}
fn cu_link_scope(){
    if cu_phone_needs_login(){return "Model requests go through your computer. To use Collie when it’s offline, renew or switch your phone login below.";}
    if !cu_phone_login(){return "Model requests go through your computer. Add a phone login below to use Collie when your computer is offline.";}
    return "Model requests go through your computer. When it’s offline, Collie uses accounts saved on this phone.";
}
fn cu_link_color(){
    let state=cj_text(cu_link(),"state");
    if h_equal(state,"online"){return "#c5e3ae";}
    if h_equal(state,"error") || h_equal(state,"login") || h_equal(state,"revoked") || h_equal(state,"empty") || h_equal(state,"broken"){return "#ffce92";}
    return "#a4b2b5";
}
view cu_link_desktop(){
    let link=cu_link();let ready=!cu_n("busy") && !cu_n("account_busy") && !cu_account_login_running();
    column("link-desktop",padding:16,gap:9,background:"#191f25",radius:12){
        text("link-desktop-title",text:"Desktop accounts",size:17,font:"medium",color:"#edf2ed");
        if cj_int(link,"linked"){
            text("link-desktop-address",text:cj_text(link,"address"),size:13,color:"#a4b2b5");
            text("link-desktop-state",text:cu_link_status(),size:14,font:"medium",color:cu_link_color());
            if h_equal(cj_text(link,"state"),"online") && cj_int(link,"account_count")>1{
                text("link-desktop-count",text:m_cat(m_int(cj_int(link,"account_count"))," accounts saved on the desktop"),size:13,color:"#a4b2b5");
            }
            if cu_link_active(){
                text("link-desktop-scope",text:cu_link_scope(),size:14,color:"#a4b2b5");
                if h_equal(cj_text(link,"state"),"revoked") || h_equal(cj_text(link,"state"),"broken"){
                    button("link-again",text:"Link again",action:"desktop_pair",enabled:ready,min_height:44,size:14,align:"center",color:"#10151a",background:"#c5e3ae",radius:9);
                }else{
                    button("link-check",text:"Check connection",action:"desktop_check",enabled:ready,min_height:44,size:14,align:"center",color:"#c5e3ae",background:"#242d34",radius:9);
                }
                button("link-local",text:"Use phone accounts",action:"desktop_disable",enabled:ready,min_height:44,size:14,color:"#edf2ed",align:"center");
            }else{
                button("link-enable",text:"Use desktop accounts",action:"desktop_enable",enabled:ready,min_height:44,size:14,align:"center",color:"#10151a",background:"#c5e3ae",radius:9);
            }
            button("link-forget",text:"Disconnect desktop",action:"desktop_forget",enabled:ready,min_height:42,size:14,color:"#f1aaa6",align:"center");
        }else{
            if h_equal(cj_text(link,"state"),"broken"){text("link-desktop-broken",text:cu_link_status(),size:14,color:"#ffce92");}
            text("link-desktop-scope",text:"Use your computer’s subscriptions for chat and GPT-Live calls. Keep a phone login for when your computer is offline.",size:14,color:"#a4b2b5");
            button("link-desktop-pair",text:"Link desktop",action:"desktop_pair",enabled:ready,min_height:44,size:14,align:"center",color:"#10151a",background:"#c5e3ae",radius:9);
        }
    }
}
fn cu_link_event(action){
    if cu_desktop(){
        if !cu_settings_visible() || !h_equal(cu_settings_section(),"account"){return 0;}
        if h_equal(action,"phone_confirm"){cu_int("phone_confirm",1);return cu_command("none");}
        if h_equal(action,"phone_keep"){cu_int("phone_confirm",0);return cu_command("none");}
        if h_equal(action,"phone_revoke") && cu_n("phone_confirm"){cu_int("phone_confirm",0);return cu_command(action);}
        if h_equal(action,"phone_pair"){return cu_command(action);}
        return 0;
    }
    if !h_equal(cu_s("page"),"accounts") || cu_n("busy") || cu_n("account_busy") || cu_account_login_running(){return 0;}
    let link=cu_link();
    if h_equal(action,"desktop_pair") && (!cj_int(link,"linked") || h_equal(cj_text(link,"state"),"revoked") || h_equal(cj_text(link,"state"),"broken")){return cu_command(action);}
    if cj_int(link,"linked"){
        if h_equal(action,"desktop_forget"){return cu_command(action);}
        if cu_link_active() && (h_equal(action,"desktop_check") || h_equal(action,"desktop_disable")){return cu_command(action);}
        if !cu_link_active() && h_equal(action,"desktop_enable"){return cu_command(action);}
    }
    return 0;
}
fn cu_link_cleanup(){
    if !cu_desktop(){return 0;}
    let away=!cu_settings_visible() || !h_equal(cu_settings_section(),"account");
    if h_len(cu_s("phone_code")) && (away || cu_n("now_ms")>=cu_n("phone_until")){
        cu_set("phone_code","");cu_set("phone_address","");cu_int("phone_until",0);
        if !away{cu_set("phone_note","Code expired. Select Link Android to get a new code.");}
    }
    if away && cu_n("phone_confirm"){cu_int("phone_confirm",0);}
    if away && h_len(cu_s("phone_note")){cu_set("phone_note","");}
    return 0;
}
