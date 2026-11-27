// Live Focus Timer (Pomodoro) Mini-App for Collie OS
fn pomo_default_sec() { if app_n("break_mode") { return 300; } return 1500; }
fn pomo_remaining() {
    let rem = app_n("remaining");
    if rem <= 0 && !app_n("initialized") { return pomo_default_sec(); }
    return rem;
}
fn pomo_progress() {
    let total = pomo_default_sec();
    let rem = pomo_remaining();
    if total <= 0 { return 0; }
    let done = total - rem;
    if done < 0 { done = 0; }
    return (done * 1000) / total;
}
fn pomo_mode_label() { if app_n("break_mode") { return "SHORT BREAK"; } return "FOCUS SESSION"; }
fn pomo_btn_label() { if app_n("running") { return "Pause"; } return "Start"; }
fn pomo_btn_bg() { if app_n("running") { return "#2d3942"; } return "#c5e3ae"; }
fn pomo_btn_fg() { if app_n("running") { return "#edf2ed"; } return "#10151a"; }

view app_view() {
    column("root", height:-1, background:"#10151a", padding:24, gap:20, align:"center") {
        row("modes", gap:10) {
            button("mode-focus", text:"Focus · 25m", action:"set_focus", weight:1, min_height:44, radius:12, align:"center", background:"#1f2c24", color:"#c5e3ae");
            button("mode-break", text:"Break · 5m", action:"set_break", weight:1, min_height:44, radius:12, align:"center", background:"#191f25", color:"#8e9d9f");
        }
        column("clock-card", padding:28, gap:14, background:"#191f25", radius:24, border_width:1, border_color:"#2c353b", align:"center") {
            text("mode-eyebrow", text:pomo_mode_label(), size:12, color:"#8e9d9f", align:"center");
            text("clock-readout", text:app_fmt_mmss(pomo_remaining()), size:54, font:"monospace", color:"#edf2ed", align:"center");
            progress("clock-bar", progress:pomo_progress(), height:6, color:"#c5e3ae", background:"#263139");
            text("sessions-done", text:m_cat("Completed focus sessions: ", m_int(app_n("sessions"))), size:13, color:"#c5e3ae", align:"center");
        }
        row("controls", gap:12) {
            button("toggle", text:pomo_btn_label(), action:"toggle", weight:1, min_height:54, radius:14, size:17, align:"center", background:pomo_btn_bg(), color:pomo_btn_fg());
            button("reset", text:"Reset", action:"reset", weight:1, min_height:54, radius:14, size:17, align:"center", background:"#242d34", color:"#edf2ed");
        }
    }
}

fn app_event(action, key, type, value, id) {
    if h_equal(action, "back") { return app_close(); }
    if !app_n("initialized") {
        app_set_n("initialized", 1);
        app_set_n("remaining", 1500);
    }
    if h_equal(action, "toggle") {
        let next = !app_n("running");
        app_set_n("running", next);
        if next { app_set_tick(1000); } else { app_set_tick(0); }
        return app_none();
    }
    if h_equal(action, "reset") {
        app_set_n("running", 0);
        app_set_tick(0);
        app_set_n("remaining", pomo_default_sec());
        return app_none();
    }
    if h_equal(action, "set_focus") {
        app_set_n("break_mode", 0);
        app_set_n("running", 0);
        app_set_tick(0);
        app_set_n("remaining", 1500);
        return app_none();
    }
    if h_equal(action, "set_break") {
        app_set_n("break_mode", 1);
        app_set_n("running", 0);
        app_set_tick(0);
        app_set_n("remaining", 300);
        return app_none();
    }
    if h_equal(action, "tick") && app_n("running") {
        let rem = app_n("remaining") - 1;
        if rem <= 0 {
            app_set_n("remaining", 0);
            app_set_n("running", 0);
            app_set_tick(0);
            if !app_n("break_mode") { app_set_n("sessions", app_n("sessions") + 1); }
        } else {
            app_set_n("remaining", rem);
        }
        return app_none();
    }
    return app_none();
}
