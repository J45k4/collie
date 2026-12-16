// Convert libportal's asynchronous, main-context-only API to one local chooser.
// No remote-desktop/input permissions and no restore token.
#include <gst/gst.h>
#include <libportal/portal.h>
#include <glib-unix.h>

typedef struct {
    XdpSession *session;
    gboolean done;
} Selection;

// A portal can leave its response pending even after Request.Close. The
// worker must be able to leave the chooser on SIGTERM without invalidating
// the callback's data if that response arrives later.
static void selection_clear(gpointer data) {
    Selection *s = data;
    g_clear_object(&s->session);
}
static void selection_release(Selection *s) {
    g_rc_box_release_full(s, selection_clear);
}
static void created(GObject *source, GAsyncResult *result, gpointer data) {
    Selection *s = data;
    s->session = xdp_portal_create_screencast_session_finish(XDP_PORTAL(source), result, NULL);
    s->done = TRUE;
    selection_release(s);
}
static void started(GObject *source, GAsyncResult *result, gpointer data) {
    Selection *s = data;
    if (!xdp_session_start_finish(XDP_SESSION(source), result, NULL)) g_clear_object(&s->session);
    s->done = TRUE;
    selection_release(s);
}
static gboolean cancel_choice(gint fd, GIOCondition condition, gpointer data) {
    (void)condition;
    // Leave the signal pending for the publisher. A source at default priority
    // must not spin while the portal is handling the cancellation.
    (void)fd;
    g_cancellable_cancel(data);
    return G_SOURCE_REMOVE;
}
XdpSession *media_choose_screen(int signal_fd) {
    g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, NULL);
    if (!bus) return NULL;
    g_autoptr(XdpPortal) portal = xdp_portal_new();
    if (!portal) return NULL;
    Selection *s = g_rc_box_new0(Selection);
    g_autoptr(GCancellable) stop = g_cancellable_new();
    guint source = g_unix_fd_add(signal_fd, G_IO_IN, cancel_choice, stop);
    xdp_portal_create_screencast_session(portal, XDP_OUTPUT_MONITOR | XDP_OUTPUT_WINDOW,
        XDP_SCREENCAST_FLAG_NONE, XDP_CURSOR_MODE_EMBEDDED, XDP_PERSIST_MODE_NONE,
        NULL, stop, created, g_rc_box_acquire(s));
    while (!s->done && !g_cancellable_is_cancelled(stop)) g_main_context_iteration(NULL, TRUE);
    if (s->session && !g_cancellable_is_cancelled(stop)) {
        s->done = FALSE;
        xdp_session_start(s->session, NULL, stop, started, g_rc_box_acquire(s));
        while (!s->done && !g_cancellable_is_cancelled(stop)) g_main_context_iteration(NULL, TRUE);
    }
    XdpSession *session = NULL;
    if (!g_cancellable_is_cancelled(stop)) {
        g_source_remove(source);
        session = g_steal_pointer(&s->session);
    }
    selection_release(s);
    return session;
}
int media_screen_fd(XdpSession *session, GstElement *src) {
    if (xdp_session_get_session_state(session) != XDP_SESSION_ACTIVE) return -1;
    // The session stores this variant across viewer reconnects.
    GVariant *streams = xdp_session_get_streams(session);
    if (!streams || g_variant_n_children(streams) != 1) return -1;
    g_autoptr(GVariant) stream = g_variant_get_child_value(streams, 0);
    guint32 id;
    g_variant_get_child(stream, 0, "u", &id);
    int fd = xdp_session_open_pipewire_remote(session);
    if (fd >= 0) {
        g_autofree char *path = g_strdup_printf("%u", id);
        g_object_set(src, "path", path, "fd", fd, NULL);
    }
    return fd;
}
