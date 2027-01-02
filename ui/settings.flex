import "account-link.flex";
// Desktop settings use ordinary page navigation, not a modal menu.
import "pages.flex";
// Reuse a single template for the plain labels across settings panels.
view cu_setting_text(key,body,points,ink){text(key,text:body,size:points,color:ink);}
fn cu_settings_section(){let section=cu_s("settings_section");if h_equal(section,"access") || h_equal(section,"account"){return section;}return "model";}
fn cu_settings_rail(){return cu_main_width()>=900;}
fn cu_settings_content_width(){let width=cu_main_width()-40;if cu_settings_rail(){width=width-184;}return width;}
fn cu_settings_visible(){return h_equal(cu_s("page"),"settings");}
fn cu_settings_nav_bg(section){if h_equal(cu_settings_section(),section){return "#28382d";}return "#151c21";}
fn cu_settings_nav_weight(){if cu_settings_rail(){return 0;}return 1;}
fn cu_settings_model_label(){if cu_settings_rail(){return "Model & context";}return "Model";}
fn cu_settings_access_label(){return "Permissions";}
fn cu_settings_login_label(){
    if !j_count(cu_a("accounts")) && cu_phone_needs_login(){return "Sign in again";}
    return "Add OpenAI account…";
}
fn cu_account_login_message(){
    let login=cj_get(cu_state,"account_login");let status=cj_text(login,"status");
    if h_equal(status,"rejected") && cu_phone_needs_login(){return "";}
    if h_equal(status,"verified") && cu_login_expired(cj_get(cu_state,"account")){return "";}
    return cj_text(login,"message");
}
fn cu_account_login_running(){return cj_int(cj_get(cu_state,"account_login"),"running");}
fn cu_account_login_color(){let status=cj_text(cj_get(cu_state,"account_login"),"status");if h_equal(status,"error") || h_equal(status,"rejected"){return "#f1aaa6";}return "#c5e3ae";}
fn cu_open_login_label(login){if !cu_desktop() && h_equal(cj_text(login,"method"),"browser"){return "Open in browser";}return "Open sign-in page";}
view cu_account_login(){
    let login=cj_get(cu_state,"account_login");
    column("settings-signin",padding:18,gap:12,background:"#191f25",radius:12){
        if h_equal(cj_text(login,"status"),"checking"){
            text("settings-signin-title",text:cu_check_title(login),size:17,font:"medium",color:"#edf2ed");
        }else{text("settings-signin-title",text:"Sign in with ChatGPT",size:17,font:"medium",color:"#edf2ed");}
        use cu_setting_text("settings-signin-message",cj_text(login,"message"),14,"#a4b2b5");
        if h_len(cj_text(login,"code")){
            use cu_setting_text("settings-signin-code-label","Enter this one-time code on the sign-in page:",13,"#a4b2b5");
            text("settings-signin-code",text:cj_text(login,"code"),selectable:1,font:"mono",size:25,color:"#c5e3ae");
            button("settings-signin-copy-code",text:"Copy code",action:"copy_account_code",min_height:38,padding_x:12,size:13,color:"#10151a",background:"#c5e3ae",radius:9);
        }
        if h_len(cj_text(login,"url")){
            button("settings-signin-open",text:cu_open_login_label(login),action:"open_account_login",min_height:42,padding_x:12,size:14,color:"#10151a",background:"#c5e3ae",radius:9);
            button("settings-signin-copy",text:"Copy sign-in link",action:"copy_account_login",min_height:36,padding_x:12,size:13,color:"#a4b2b5");
        }
        if h_equal(cj_text(login,"status"),"checking"){
            button("settings-signin-cancel",text:"Cancel check",action:"cancel_account_login",min_height:38,padding_x:12,size:13,color:"#edf2ed",background:"#242d34",radius:9);
        }else{
            if !h_equal(cj_text(login,"status"),"finishing"){
                if h_equal(cj_text(login,"method"),"browser"){button("settings-signin-device",text:"Use device code instead",action:"start_account_login",action_id:1,min_height:38,padding_x:12,size:13,color:"#c5e3ae");}
                else{button("settings-signin-browser",text:"Use browser sign-in instead",action:"start_account_login",action_id:0,min_height:38,padding_x:12,size:13,color:"#c5e3ae");}
            }
            button("settings-signin-cancel",text:"Cancel sign-in",action:"cancel_account_login",min_height:38,padding_x:12,size:13,color:"#edf2ed",background:"#242d34",radius:9);
        }
    }
}
fn cu_saved_account_name(entry){let name=cj_text(entry,"name");if !h_len(name){name=cj_text(entry,"email");}if !h_len(name){name=cj_text(entry,"account_id");}if !h_len(name){name="Saved account";}return name;}
fn cu_saved_account_border(entry){
    if cu_needs_signin(entry,cj_int(entry,"active")){return "#755637";}
    if cj_int(entry,"active"){return "#54734b";}return "#2c353b";
}
fn cu_saved_login_title(entry){if cu_login_expired(entry){return "Login expired";}return "Sign-in required";}
fn cu_selected_color(blocked){if blocked{return "#b6c1c3";}return "#c5e3ae";}
view cu_saved_account(entry){
    let key=cu_key("settings-saved-",cj_text(entry,"id"));
    let active=cj_int(entry,"active");
    let blocked=cu_needs_signin(entry,active);
    column(key,padding:16,gap:10,background:"#191f25",radius:12,border_width:1,border_color:cu_saved_account_border(entry)){
        row(cu_key(key,"-heading"),gap:12){
            text(cu_key(key,"-name"),text:cu_saved_account_name(entry),size:16,font:"medium",color:"#edf2ed",weight:1,selectable:1);
            if active{use cu_setting_text(cu_key(key,"-selected"),"Selected",13,cu_selected_color(blocked));}
            else{if !blocked{button(cu_key("settings-account-use-",cj_text(entry,"id")),text:"Use account",description:cu_key("Use ",cu_saved_account_name(entry)),action:"select_account",enabled:!cu_n("busy") && !cu_n("account_busy") && !cu_account_login_running() && cj_int(entry,"available"),min_height:36,padding_x:12,size:13,color:"#edf2ed",background:"#28382d",radius:8);}}
        }
        if h_len(cj_text(entry,"email")){text(cu_key(key,"-email"),text:cj_text(entry,"email"),selectable:1,size:14,color:"#a4b2b5");}
        if h_len(cj_text(entry,"plan")){use cu_setting_text(cu_key(key,"-plan"),m_cat("Plan · ",cj_text(entry,"plan")),13,"#a4b2b5");}
        if blocked{
            text(cu_key(key,"-expired"),text:cu_saved_login_title(entry),size:15,font:"medium",color:"#ffce92");
            use cu_setting_text(cu_key(key,"-reason"),cu_login_reason(entry),14,"#c4cecf");
            if !cu_account_login_running(){
                button(cu_key(key,"-signin"),text:"Sign in again",action:"start_account_login",enabled:!cu_n("busy") && !cu_n("account_busy"),min_height:44,padding_x:12,size:15,align:"center",color:"#10151a",background:"#c5e3ae",radius:10);
                if active{button(cu_key(key,"-device"),text:"Use device code instead",action:"start_account_login",action_id:1,enabled:!cu_n("busy") && !cu_n("account_busy"),min_height:44,size:14,color:"#c5e3ae",align:"center");}
            }
        }else{if cu_login_expired(entry) && (!active || !cj_int(cj_get(cu_state,"account_login"),"can_refresh")){
            use cu_setting_text(cu_key(key,"-renew"),"Collie will try to renew this login automatically on your next message.",14,"#a4b2b5");
        }}
        if active && !blocked && !cu_account_login_running(){
            if !cu_desktop() && cu_n("authenticated") && cj_int(entry,"available"){
                if cj_int(cj_get(cu_state,"account_login"),"can_refresh"){
                    button(cu_key(key,"-refresh"),text:"Refresh login",action:"refresh_login",enabled:!cu_n("busy") && !cu_n("account_busy"),min_height:40,padding_x:12,size:14,color:"#c5e3ae",background:"#242d34",radius:9);
                }else{button(cu_key(key,"-check"),text:"Check sign-in",action:"check_account",enabled:!cu_n("busy") && !cu_n("account_busy"),min_height:40,padding_x:12,size:14,color:"#c5e3ae",background:"#242d34",radius:9);}
            }
            button(cu_key(key,"-signin"),text:"Sign in again",action:"start_account_login",enabled:!cu_n("busy") && !cu_n("account_busy"),min_height:40,padding_x:12,size:14,color:"#c5e3ae",background:"#242d34",radius:9);
        }
        if !cu_desktop() && !cu_account_login_running(){
            button(cu_key("settings-account-remove-",cj_text(entry,"id")),text:"Remove account",description:cu_key("Remove ",cu_saved_account_name(entry)),action:"remove_account",enabled:!cu_n("busy") && !cu_n("account_busy"),min_height:36,padding_x:12,size:13,color:"#f1aaa6",background:"#242d34",radius:8);
        }
        if !cj_int(entry,"available"){use cu_setting_text(cu_key(key,"-missing"),"Login unavailable. Sign in again or import a new login file.",13,"#f1aaa6");}
    }
}
fn cu_accounts_detail_text(){
    if cu_desktop(){return "Sign in securely through Codex using your browser or a one-time device code. Existing accounts stay selected until you choose Use account.";}
    return "Sign in with ChatGPT in your browser or with a one-time device code.";
}
fn cu_go_status(){
    if cu_n("opencode_rejected"){return "Key rejected · Replace it to reconnect";}
    if cu_n("opencode_active"){
        if cu_desktop_route(){return "Saved on this phone · GLM-5.4";}
        return "In use · GLM-5.4";
    }
    if cu_n("opencode_enabled"){return "Ready for fallback · GLM-5.4";}
    return "Optional fallback · GLM-5.4";
}
fn cu_go_color(){if cu_n("opencode_rejected"){return "#ffce92";}if cu_n("opencode_enabled"){return "#c5e3ae";}return "#a4b2b5";}
fn cu_go_button(){if cu_n("opencode_enabled"){return "Replace key";}return "Add API key";}
view cu_go_account(){
    let ready=!cu_n("busy") && !cu_n("account_busy") && !cu_account_login_running();
    column("settings-go",padding:16,gap:9,background:"#191f25",radius:12){
        text("settings-go-title",text:"OpenCode Go",size:17,font:"medium",color:"#edf2ed");
        use cu_setting_text("settings-go-status",cu_go_status(),14,cu_go_color());
        use cu_setting_text("settings-go-detail","Use Go when all ChatGPT accounts reach their limits or none are saved. Collie returns to ChatGPT when quota resets.",14,"#a4b2b5");
        row("settings-go-actions",gap:8){
            button("settings-go-key",text:cu_go_button(),action:"opencode_key",enabled:ready,weight:1,min_height:44,size:14,color:"#c5e3ae",background:"#242d34",radius:9,align:"center");
            if cu_n("opencode_enabled"){
                button("settings-go-remove",text:"Remove",action:"opencode_remove",enabled:ready,weight:1,min_height:44,size:14,color:"#f1aaa6",align:"center");
            }
        }
    }
}
view cu_accounts_content(){
    column("settings-accounts-content",gap:18){
        if cu_desktop(){use cu_link_phone();}
        else{
            use cu_link_desktop();
            text("settings-local-title",text:"On this phone",size:18,font:"medium",color:"#edf2ed");
        }
        if cu_desktop(){text("settings-account-title",text:"OpenAI accounts",size:24,font:"medium",color:"#edf2ed");}
        if cu_desktop(){use cu_setting_text("settings-account-scope","The selected account is used for messages, image generation and workers. Adding a login keeps your current selection.",14,"#a4b2b5");}
        else{use cu_setting_text("settings-account-scope","Collie tries your selected ChatGPT account first. At a usage limit, it tries the next available login.",14,"#a4b2b5");}
        if cu_account_login_running(){use cu_account_login();}
        else{if h_len(cu_account_login_message()){use cu_setting_text("settings-account-login-result",cu_account_login_message(),14,cu_account_login_color());}}
        if j_count(cu_a("accounts")){
            each entry in cu_items(cu_a("accounts")){use cu_saved_account(entry);}
        }else{if !cu_n("opencode_active"){
        column("settings-account-card",padding:18,gap:12,background:"#191f25",radius:12){
            text("settings-account-provider",text:"ChatGPT",size:16,font:"medium",color:"#edf2ed");
            if cu_phone_login(){
                if h_len(cj_text(cj_get(cu_state,"account"),"name")){text("settings-account-name",text:cj_text(cj_get(cu_state,"account"),"name"),selectable:1,size:18,font:"medium",color:"#edf2ed");}
                if h_len(cj_text(cj_get(cu_state,"account"),"email")){text("settings-account-email",text:cj_text(cj_get(cu_state,"account"),"email"),selectable:1,size:14,color:"#edf2ed");}
                if h_len(cj_text(cj_get(cu_state,"account"),"plan")){use cu_setting_text("settings-account-plan",m_cat("Plan · ",cj_text(cj_get(cu_state,"account"),"plan")),13,"#a4b2b5");}
                if !h_len(cj_text(cj_get(cu_state,"account"),"email")) && !h_len(cj_text(cj_get(cu_state,"account"),"name")) && h_len(cj_text(cj_get(cu_state,"account"),"account_id")){text("settings-account-id",text:m_cat("Account · ",cj_text(cj_get(cu_state,"account"),"account_id")),selectable:1,size:13,color:"#a4b2b5");}
            }
            if cu_phone_needs_login(){
                text("settings-account-status",text:cu_saved_login_title(cj_get(cu_state,"account")),size:15,font:"medium",color:"#ffce92");
                use cu_setting_text("settings-account-reason",cu_login_reason(cj_get(cu_state,"account")),14,"#c4cecf");
            }else{
                if cu_phone_login(){use cu_setting_text("settings-account-status","Connected with your Codex login",14,"#c5e3ae");}
                else{use cu_setting_text("settings-account-status","Connect ChatGPT to send messages and generate images.",14,"#a4b2b5");}
            }
        }
        }}
        if !cu_account_login_running(){
            button("settings-account-login",text:cu_settings_login_label(),action:"start_account_login",action_id:0,enabled:!cu_n("busy") && !cu_n("account_busy"),min_height:44,padding_x:12,size:14,color:"#10151a",background:"#c5e3ae",radius:9);
            button("settings-account-device",text:"Sign in with device code",action:"start_account_login",action_id:1,enabled:!cu_n("busy") && !cu_n("account_busy"),min_height:40,padding_x:12,size:14,color:"#c5e3ae",background:"#191f25",radius:9);
            button("settings-account-import",text:"Import an existing login file…",action:"import_auth",enabled:!cu_n("busy") && !cu_n("account_busy"),min_height:36,padding_x:12,size:12,color:"#a4b2b5");
        }
        use cu_setting_text("settings-account-detail",cu_accounts_detail_text(),13,"#a4b2b5");
        if !cu_desktop(){use cu_go_account();}
        if cu_n("account_busy"){use cu_setting_text("settings-account-busy","Stop active replies and workers before adding or switching accounts.",13,"#c5e3ae");}
    }
}
view mobile_accounts_screen(){
    column("accounts",height:-1,background:"#10151a"){
        use cu_header("accounts","Accounts","Back to conversation");
        scroll("accounts-scroll",weight:1){
            column("accounts-body",padding:20){
                use cu_accounts_content();
            }
        }
    }
}
view desktop_settings_nav_item(key,section,label,id){
    button(key,text:label,action:"settings_section",action_id:id,weight:cu_settings_nav_weight(),min_height:44,padding_x:10,max_lines:1,size:13,color:"#edf2ed",background:cu_settings_nav_bg(section),radius:9);
}
view desktop_settings_content(){
    column("settings-content",gap:18){
        if h_equal(cu_settings_section(),"model"){
            text("settings-model-title",text:"Model & context",size:24,font:"medium",color:"#edf2ed");
            column("settings-model-card",padding:18,gap:12,background:"#191f25",radius:12){
                text("settings-model-label",text:"Response model",size:14,font:"medium",color:"#edf2ed");
                use cu_setting_text("settings-model-current",collie_model_label(),16,"#c5e3ae");
            }
            use script_timing_settings();
            if cu_release(){use cu_release_card("release-settings",0);}
            column("settings-context-card",padding:18,gap:12,background:"#191f25",radius:12){
                text("settings-context-title",text:"Conversation context",size:14,font:"medium",color:"#edf2ed");
                use cu_setting_text("settings-context-usage",cu_context(),14,"#a4b2b5");
                use cu_idle_summary_setting();
                use cu_setting_text("settings-context-detail","Summarize earlier messages to make room for new replies. Saved history and workspace files are kept.",13,"#a4b2b5");
                button("settings-context-compact",text:"Compact this conversation",action:"compact",enabled:!cu_n("busy") && !cu_n("continuation"),min_height:42,padding_x:12,size:14,color:"#edf2ed",background:"#242d34",radius:9);
                if cu_single_chat(){button("settings-history",text:"Chat history",description:"Search saved chats · Ctrl+K",action:"conversations",enabled:!cu_n("busy"),min_height:42,padding_x:12,size:14,color:"#c5e3ae");}
            }
        }
        if h_equal(cu_settings_section(),"access"){
            text("settings-access-title",text:"Permissions",size:24,font:"medium",color:"#edf2ed");
            use cu_setting_text("settings-access-detail","Permissions for this conversation and its workers. Choose Ask, Allow or Deny for each capability.",14,"#a4b2b5");
            use cu_setting_text("settings-access-summary",cu_summary(),13,"#c5e3ae");
            use permission_settings();
            each entry in cu_rows(){use permission_row(entry);}
            use cu_setting_text("settings-access-note","Changes are saved automatically for this conversation. Denying access blocks future calls; it does not erase information already in the chat.",12,"#a4b2b5");
        }
        if h_equal(cu_settings_section(),"account"){
            use cu_accounts_content();
        }
    }
}
view desktop_settings_screen(){
    column("settings",height:-1,background:"#10151a"){
        row("settings-header",padding_x:20,padding_y:12,gap:12){
            button("settings-back",text:"‹",description:"Back to conversation",action:"back",width:38,height:42,align:"center",size:28,color:"#c5e3ae");
            text("settings-title",text:"Settings",size:24,font:"medium",color:"#edf2ed",weight:1);
            if cu_release_is("downloading"){use cu_release_percent("settings-download-percent");}
        }
        if cu_release_is("downloading"){use cu_release_line("settings-rule","#2c3a42",1);}
        if cu_settings_rail(){
            row("settings-body",weight:1,padding:20,gap:24){
                column("settings-navigation",width:160,height:-1,gap:6){
                    use desktop_settings_nav_item("settings-nav-model","model",cu_settings_model_label(),0);
                    use desktop_settings_nav_item("settings-nav-access","access",cu_settings_access_label(),1);
                    use desktop_settings_nav_item("settings-nav-account","account","Account",2);
                }
                scroll("settings-scroll",weight:1,height:-1){use desktop_settings_content();}
            }
        }else{
            row("settings-navigation",padding_x:20,gap:4){
                use desktop_settings_nav_item("settings-nav-model","model",cu_settings_model_label(),0);
                use desktop_settings_nav_item("settings-nav-access","access",cu_settings_access_label(),1);
                use desktop_settings_nav_item("settings-nav-account","account","Account",2);
            }
            scroll("settings-scroll",weight:1){column("settings-body",padding:20){use desktop_settings_content();}}
        }
    }
}
