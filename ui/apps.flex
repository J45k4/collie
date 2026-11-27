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
    let all = cu_a("apps");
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

fn cu_app_color(app) {
    let c = cj_text(app, "color");
    if h_len(c) { return c; }
    return "#c5e3ae";
}

fn cu_app_icon(app) {
    let icon = cj_text(app, "icon");
    if h_len(icon) { return icon; }
    return "◆";
}

fn cu_app_badge(app) {
    if cj_int(app, "builtin") { return "Built-in · Flexscript"; }
    return "Custom · Created with Collie";
}

view app_gallery_card(app) {
    let id = cj_text(app, "id");
    column(m_cat("app-card-", id), padding:16, gap:12, background:"#191f25", radius:18, border_width:1, border_color:"#253038") {
        row(m_cat("app-head-", id), gap:12) {
            text(m_cat("app-icon-", id), text:cu_app_icon(app), width:46, height:46, align:"center", size:22, color:cu_app_color(app), background:"#212b32", radius:14);
            column(m_cat("app-meta-", id), weight:1, gap:3) {
                text(m_cat("app-title-", id), text:cj_text(app, "title"), size:17, font:"medium", color:"#edf2ed");
                text(m_cat("app-sub-", id), text:cj_text(app, "subtitle"), size:13, color:"#8e9d9f", max_lines:2);
                text(m_cat("app-tag-", id), text:cu_app_badge(app), size:11, color:cu_app_color(app));
            }
        }
        row(m_cat("app-actions-", id), gap:8) {
            button(m_cat("app-open-", id), text:"Open", description:m_cat("Open ", cj_text(app, "title")), action:"launch_app", weight:1, min_height:42, align:"center", background:"#c5e3ae", color:"#10151a", radius:12, size:14);
            button(m_cat("app-edit-", id), text:"Edit with Collie", description:m_cat("Edit ", cj_text(app, "title")), action:"edit_app", weight:1, min_height:42, align:"center", background:"#242d34", color:"#edf2ed", radius:12, size:13);
            if !cj_int(app, "builtin") {
                button(m_cat("app-delete-", id), text:"×", description:m_cat("Delete ", cj_text(app, "title")), action:"delete_app", width:42, min_height:42, align:"center", background:"#2a2224", color:"#f1aaa6", radius:12, size:18);
            }
        }
    }
}

view apps_screen() {
    let items = cu_filtered_apps();
    column("apps-page", height:-1, background:"#10151a") {
        row("apps-header", padding_x:12, padding_y:12, gap:8, background:"#141a20") {
            button("apps-back", text:"←", description:"Back to conversation", action:"back", align:"center", width:44, height:44, size:22, color:"#c5e3ae");
            column("apps-heading", weight:1, gap:2) {
                text("apps-title", text:"App Gallery", size:21, font:"medium", color:"#edf2ed");
                text("apps-count", text:m_cat(m_int(load64(items)), " mini-apps ready"), size:12, color:"#8e9d9f");
            }
            button("apps-new", text:"+ Build", description:"Build new app with Collie", action:"new_app", padding_x:14, min_height:40, align:"center", background:"#c5e3ae", color:"#10151a", radius:12, size:13);
        }
        row("apps-search-row", padding_x:16, padding_y:10, gap:8) {
            input("apps-query", text:"Search apps…", description:"Search apps", value:cu_s("apps_query"), action:"apps_query", weight:1, single_line:1, padding:10, size:15, color:"#edf2ed", hint_color:"#8e9d9f", background:"#191f25", radius:14, border_width:1, border_color:"#2c353b");
            if h_len(cu_s("apps_query")) {
                button("apps-clear-search", text:"×", description:"Clear app search", action:"clear_apps_search", align:"center", width:42, height:42, background:"#242d34", color:"#edf2ed", radius:12, size:18);
            }
        }
        scroll("apps-scroll", weight:1) {
            column("apps-list", padding:16, gap:12) {
                if load64(items) == 0 {
                    column("apps-empty", padding:24, gap:10, align:"center") {
                        text("apps-empty-title", text:"No matching apps", size:17, font:"medium", color:"#edf2ed", align:"center");
                        text("apps-empty-sub", text:"Ask Collie to build any Flexscript mini-app and it will appear right here.", size:13, color:"#8e9d9f", align:"center");
                    }
                }
                each app in items {
                    use app_gallery_card(app);
                }
            }
        }
    }
}
