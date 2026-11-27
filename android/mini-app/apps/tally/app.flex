// Tally Counters Mini-App for Collie OS
fn tally_items() {
    let items = app_get("items");
    if !items || j_kind(items) != 3 {
        items = c_json("[{\"name\":\"Water glasses\",\"count\":0},{\"name\":\"Tasks done\",\"count\":0}]");
        app_set("items", items);
    }
    return items;
}

view app_view() {
    let items = tally_items();
    column("root", height:-1, background:"#10151a", padding:18, gap:14) {
        row("new-row", gap:8, background:"#191f25", padding:8, radius:16, border_width:1, border_color:"#2c353b") {
            input("new-name", text:"New counter name…", value:app_s("draft"), action:"draft", weight:1, single_line:1, padding:8, size:15, color:"#edf2ed", hint_color:"#8e9d9f", autocapitalize:"sentences", ime:"send");
            button("add", text:"Add", action:"add", min_height:44, padding_x:16, background:"#c5e3ae", color:"#10151a", radius:12, align:"center");
        }
        scroll("tally-scroll", weight:1) {
            column("tally-list", gap:12) {
                each i in app_indices(items) {
                    let row_item = j_at(items, i);
                    column(app_key("card-", i), padding:16, gap:10, background:"#191f25", radius:16, border_width:1, border_color:"#252f37") {
                        row(app_key("head-", i), gap:8) {
                            text(app_key("name-", i), text:cj_text(row_item, "name"), size:17, font:"medium", color:"#edf2ed", weight:1);
                            text(app_key("val-", i), text:m_int(cj_int(row_item, "count")), size:28, font:"monospace", color:"#c5e3ae");
                        }
                        row(app_key("btns-", i), gap:8) {
                            button(app_key("dec-", i), text:"−1", action:"dec", action_id:i, weight:1, min_height:42, radius:10, align:"center", background:"#242d34", color:"#edf2ed");
                            button(app_key("inc-", i), text:"+1", action:"inc", action_id:i, weight:1, min_height:42, radius:10, align:"center", background:"#c5e3ae", color:"#10151a");
                            button(app_key("rst-", i), text:"0", description:"Reset counter", action:"reset", action_id:i, width:46, min_height:42, radius:10, align:"center", background:"#242d34", color:"#8e9d9f");
                            button(app_key("del-", i), text:"×", description:"Delete counter", action:"delete", action_id:i, width:46, min_height:42, radius:10, align:"center", background:"#242d34", color:"#f1aaa6");
                        }
                    }
                }
            }
        }
    }
}

fn app_event(action, key, type, value, id) {
    if h_equal(action, "back") { return app_close(); }
    let items = tally_items();
    if h_equal(action, "draft") {
        app_set_s("draft", value);
        if !h_equal(type, "submit") { return app_none(); }
        action = "add";
    }
    if h_equal(action, "add") {
        let name = h_trim(app_s("draft"));
        if !h_len(name) { return app_none(); }
        let entry = j_object();
        j_set(entry, "name", j_string(name));
        j_set(entry, "count", j_int(0));
        j_push(items, entry);
        app_set("items", items);
        app_set_s("draft", "");
        return app_none();
    }
    if (h_equal(action, "inc") || h_equal(action, "dec") || h_equal(action, "reset")) && id >= 0 && id < j_count(items) {
        let entry = j_at(items, id);
        let c = cj_int(entry, "count");
        if h_equal(action, "inc") { c = c + 1; }
        else if h_equal(action, "dec") { c = c - 1; }
        else { c = 0; }
        j_set(entry, "count", j_int(c));
        app_set("items", items);
        return app_none();
    }
    if h_equal(action, "delete") && id >= 0 && id < j_count(items) {
        let next = j_array();
        let i = 0;
        while i < j_count(items) { if i != id { j_push(next, j_at(items, i)); } i = i + 1; }
        app_set("items", next);
        return app_none();
    }
    return app_none();
}
