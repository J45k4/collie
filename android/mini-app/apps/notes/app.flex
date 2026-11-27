// Quick Notes Mini-App for Collie OS
view app_view() {
    let notes = app_a("notes");
    column("root", height:-1, background:"#10151a", padding:18, gap:14) {
        row("composer", gap:8, background:"#191f25", padding:8, radius:16, border_width:1, border_color:"#2c353b") {
            input("draft", text:"Write a quick note…", value:app_s("draft"), action:"draft", weight:1, min_lines:1, max_lines:4, padding:8, size:15, color:"#edf2ed", hint_color:"#8e9d9f", autocapitalize:"sentences", ime:"send");
            button("add", text:"Add", action:"add", min_height:44, padding_x:16, background:"#c5e3ae", color:"#10151a", radius:12, align:"center");
        }
        row("toolbar", gap:8) {
            text("count", text:m_cat(m_int(j_count(notes)), " notes"), size:13, color:"#8e9d9f", weight:1);
            if j_count(notes) > 0 {
                button("summarize", text:"Summarize with Collie", action:"summarize", padding_x:12, padding_y:6, background:"#223029", color:"#c5e3ae", radius:10, size:12);
            }
        }
        scroll("list-scroll", weight:1) {
            column("list", gap:10) {
                if j_count(notes) == 0 {
                    text("empty", text:"No notes yet. Type above and tap Add.", size:14, color:"#8e9d9f", padding:16, align:"center");
                }
                each i in app_indices(notes) {
                    let note = j_at(notes, i);
                    row(app_key("note-", i), padding:14, gap:10, background:"#191f25", radius:14, border_width:1, border_color:"#252f37") {
                        text(app_key("note-text-", i), text:j_value(note), size:15, color:"#edf2ed", weight:1, selectable:1);
                        button(app_key("note-del-", i), text:"×", description:"Delete note", action:"delete", action_id:i, width:36, height:36, align:"center", background:"#242d34", color:"#f1aaa6", radius:10, size:18);
                    }
                }
            }
        }
    }
}

fn app_event(action, key, type, value, id) {
    if h_equal(action, "back") { return app_close(); }
    if h_equal(action, "draft") {
        app_set_s("draft", value);
        if !h_equal(type, "submit") { return app_none(); }
        action = "add";
    }
    if h_equal(action, "add") {
        let text = h_trim(app_s("draft"));
        if !h_len(text) { return app_none(); }
        let old = app_a("notes");
        let next = j_array();
        j_push(next, j_string(text));
        let i = 0;
        while i < j_count(old) { j_push(next, j_at(old, i)); i = i + 1; }
        app_set("notes", next);
        app_set_s("draft", "");
        return app_none();
    }
    if h_equal(action, "delete") {
        let old = app_a("notes");
        let next = j_array();
        let i = 0;
        while i < j_count(old) { if i != id { j_push(next, j_at(old, i)); } i = i + 1; }
        app_set("notes", next);
        return app_none();
    }
    if h_equal(action, "summarize") {
        let old = app_a("notes");
        let b = m_buffer();
        m_text(b, "Summarize and organize my Quick Notes:\n");
        let i = 0;
        while i < j_count(old) { m_text(b, "- "); m_text(b, j_value(j_at(old, i))); m_text(b, "\n"); i = i + 1; }
        return app_ask_collie(m_data(b));
    }
    return app_none();
}
