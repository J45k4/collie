// Collie Mini-OS App Gallery screen. 100% Flexscript and self-modifiable.
import "pages.flex";

fn cu_apps_match(app, query) {
    if !h_len(query) { return 1; }
    let q = cu_lower(query);
    return h_has(cu_lower(cj_text(app, "title")), q)
        || h_has(cu_lower(cj_text(app, "subtitle")), q)
        || h_has(cu_lower(cj_text(app, "id")), q);
}

fn cu_filtered_apps() {
    let all = mini_catalog();
    let query = h_trim(cu_s("apps_query"));
    let out = ui_items();
    let i = 0;
    while i < j_count(all) && load64(out) < 64 {
        let app = j_at(all, i);
        if cu_apps_match(app, query) { ui_item_add(out, app); }
        i = i + 1;
    }
    return out;
}

fn cu_gallery_compact(){return cu_main_width()<444;}
fn cu_gallery_gap(){if cu_gallery_compact(){return 10;}return 15;}
fn cu_gallery_pad(){if cu_gallery_compact(){return 14;}return 20;}
fn mini_row_name(app){
    if cj_int(app,"stock"){
        let id=cj_text(app,"id");
        if h_equal(id,"pomodoro"){
            if mini_running(){return m_cat(mini_time()," left");}
            if cu_gallery_compact(){return mini_duration_label();}
            return m_cat(mini_duration_label()," · 5 min break");
        }
        if h_equal(id,"terminal"){
            let shells=j_count(cu_a("terminal_sessions"));
            if shells==1{return "1 shell open · Ctrl+J";}
            if shells>1{return m_cat(m_int(shells)," shells open · Ctrl+J");}
            if cu_gallery_compact(){return "Project shell · Ctrl+J";}
        }
        if cu_gallery_compact(){
            if h_equal(id,"container"){return "Firefox on Linux";}
            if h_equal(id,"streams"){return "Live video and audio";}
            if h_equal(id,"notes"){return "Write a note or list";}
            if h_equal(id,"tally"){return "Count tasks or reps";}
        }
        if h_equal(id,"notes"){return "Jot down ideas or make a list";}
        if h_equal(id,"tally"){return "Count tasks, reps or habits";}
    }
    if cj_int(app,"builtin"){return cj_text(app,"subtitle");}
    return "Made with Collie";
}
fn mini_tint(id){
    if h_equal(id,"notes"){return "#383127";}
    if h_equal(id,"tally") || h_equal(id,"streams"){return "#213545";}
    return "#273a2c";
}
view app_gallery_card(app){
    let id=cj_text(app,"id");let title=cj_text(app,"title");
    column(cu_key("app-card-",id)){
        row(cu_key("app-open-",id),description:m_cat("Open ",title),action:"launch_app",min_height:70,gap:cu_gallery_gap(),padding_x:8,padding_y:8,radius:12){
            if cj_int(app,"builtin") && mini_known(id){
                row(cu_key("app-icon-",id),width:44,height:44,align:"center",radius:12,background:mini_tint(id)){
                    if cu_desktop() && h_equal(id,"terminal"){use term_icon("app-glyph-terminal");}
                    else{if h_equal(id,"android"){use cu_phone_icon("app-glyph-android");}
                    else{if h_equal(id,"container"){use cu_box_icon("app-glyph-container");}
                    else{if h_equal(id,"streams"){use cu_media_icon("app-glyph-streams");}
                    else{image(cu_key("app-glyph-",id),source:mini_icon_source(id),width:26,height:26);}}}}
                }
            }else{
                text(cu_key("app-symbol-",id),text:cj_text(app,"icon"),width:40,height:40,align:"center",size:21,color:cj_text(app,"color"),background:"#29343e",radius:11);
            }
            column(cu_key("app-meta-",id),weight:1,gap:2){
                text(cu_key("app-title-",id),text:title,size:17,font:"medium",max_lines:1,color:"#f5f8f6");
                text(cu_key("app-sub-",id),text:mini_row_name(app),size:14,color:"#afbdc7",max_lines:2);
            }
            if cu_desktop(){image(cu_key("app-arrow-",id),source:"resource:collie/chevron",width:19,height:19);}
            else{text(cu_key("app-arrow-",id),text:"›",size:24,color:"#c8d3d5");}
        }
        if !cu_desktop() && !cj_int(app,"stock"){
            row(cu_key("app-tools-",id),gap:10){
                button(cu_key("app-edit-",id),text:"Edit with Collie",description:m_cat("Edit ",title),action:"edit_app",weight:1,min_height:40,padding_x:5,color:"#c5e3ae",size:13);
                if !cj_int(app,"builtin"){button(cu_key("app-delete-",id),text:"Delete",description:m_cat("Delete ",title),action:"delete_app",min_height:40,padding_x:8,color:"#f1aaa6",size:13);}
            }
        }
        column(cu_key("app-divider-",id),height:1,background:"#2c3a42");
    }
}
fn cu_match_alarm(){return cu_n("clock_ready") && (!h_len(h_trim(cu_s("apps_query"))) || cu_has("Alarm Clock",h_trim(cu_s("apps_query"))));}
fn cu_gallery_width(){let w=cu_main_width()-40;if cu_gallery_compact(){w=cu_main_width()-24;}if w>474{w=474;}if w<260{w=260;}return w;}
fn cu_gallery_height(){
    // Keep the search field in place while filtering. On short screens,
    // the list scrolls within the space left by the title and search field.
    let h=cu_n("viewport_height")-48;let full=147+72*j_count(mini_catalog());
    if h>full{h=full;}if h<200{h=200;}return h;
}
view apps_screen(){
    stack("apps-page",height:-1,background:"#82030709",action:"back"){
        if cu_desktop(){
            stack("apps-slot",width:cu_gallery_width(),height:cu_gallery_height(),position:"center"){use apps_content();}
        }else{
            column("apps-sheet",height:-1){
                column("apps-dismiss",weight:1,action:"back");
                stack("apps-sheet-body",weight:3){use apps_content();}
            }
        }
    }
}
view apps_content(){
    let items=cu_filtered_apps();
    column("apps-panel",height:-1,padding_x:cu_gallery_pad(),padding_y:17,background:"#19232a",radius:24,border_color:"#34424c",border_width:1,gap:10){
        if !cu_desktop(){row("apps-grip-row",align:"center"){column("apps-grip",width:36,height:4,background:"#647077",radius:2);}}
        row("apps-header",gap:10){
            text("apps-title",text:"Apps",size:25,font:"medium",color:"#edf2ed",weight:1);
            if cu_desktop(){
                stack("apps-back",description:"Back to conversation",action:"back",width:40,height:40,radius:10){
                    image("apps-x",source:"resource:collie/close",width:24,height:24,position:"center");
                }
            }else{button("apps-back",text:"×",description:"Back to conversation",action:"back",align:"center",width:40,height:40,size:24,color:"#edf2ed");}
        }
        row("apps-search-row",gap:4,background:"#202d35",radius:13,border_width:1,border_color:"#394a54",focus_within:cu_desktop(),focus_border_color:"#637f81",padding_x:13,min_height:46){
            if cu_desktop(){image("apps-search-icon",source:"resource:collie/search",width:21,height:21);}
            input("apps-query",text:"Find an app",description:"Search apps",value:cu_s("apps_query"),action:"apps_query",weight:1,single_line:1,padding:9,size:16,color:"#f3f5f6",hint_color:"#aab9c5");
            if h_len(cu_s("apps_query")){button("apps-clear-search",text:"×",description:"Clear app search",action:"clear_apps_search",align:"center",width:38,height:40,color:"#edf2ed",size:18);}
        }
        scroll("apps-scroll",weight:1){
            column("apps-list",gap:1){
                if cu_match_alarm(){
                    row("clock_new",description:"New alarm",action:"clock_new",gap:12,min_height:64,padding_x:4,padding_y:7){
                        row("apps-alarm-mark",width:40,height:40,align:"center",radius:11,background:"#273a2c"){
                            image("apps-alarm-icon",source:"resource:drawable/collie_alarm",width:23,height:23);
                        }
                        column("apps-alarm-meta",weight:1,gap:2){
                            text("apps-alarm-title",text:"Alarm",size:16,font:"medium",color:"#edf2ed");
                            text("apps-alarm-description",text:"This phone · Clock",size:13,color:"#afbec2");
                        }
                        text("apps-alarm-arrow",text:"›",size:24,color:"#c8d3d5");
                    }
                    column("apps-alarm-divider",height:1,background:"#303d44");
                }
                each app in items{use app_gallery_card(app);}
                if !load64(items) && !cu_match_alarm(){text("apps-empty-title",text:"No matching apps",padding_y:26,size:15,color:"#afbec2",align:"center");}
            }
        }
        if !cu_desktop(){button("apps-new",text:"＋   Build with Collie",description:"Build new app with Collie",action:"new_app",min_height:48,align:"center",background:"#c5e3ae",color:"#10151a",radius:13,size:15);}
    }
}
