// Test-only GDBus callbacks and file descriptor transfer. The controller
// runs a private D-Bus and passes a synthetic PipeWire node to this peer.
#include <gio/gio.h>
#include <stdio.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

#define PORTAL "/org/freedesktop/portal/desktop"
static const char xml[] =
    "<node><interface name=\"org.freedesktop.portal.ScreenCast\">"
    "<property name=\"version\" type=\"u\" access=\"read\"/>"
    "<property name=\"AvailableSourceTypes\" type=\"u\" access=\"read\"/>"
    "<property name=\"AvailableCursorModes\" type=\"u\" access=\"read\"/>"
    "<method name=\"CreateSession\"><arg type=\"a{sv}\" direction=\"in\"/><arg type=\"o\" direction=\"out\"/></method>"
    "<method name=\"SelectSources\"><arg type=\"o\" direction=\"in\"/><arg type=\"a{sv}\" direction=\"in\"/><arg type=\"o\" direction=\"out\"/></method>"
    "<method name=\"Start\"><arg type=\"o\" direction=\"in\"/><arg type=\"s\" direction=\"in\"/><arg type=\"a{sv}\" direction=\"in\"/><arg type=\"o\" direction=\"out\"/></method>"
    "<method name=\"OpenPipeWireRemote\"><arg type=\"o\" direction=\"in\"/><arg type=\"a{sv}\" direction=\"in\"/><arg type=\"h\" direction=\"out\"/></method>"
    "</interface></node>";
static const char *path, *action;
static guint32 node;
static guint opens;

static void dispatch(GDBusConnection *bus, const char *sender,
                     const char *object, const char *interface, const char *method,
                     GVariant *params, GDBusMethodInvocation *invocation, void *data) {
    if (g_str_equal(method, "OpenPipeWireRemote")) {
        struct sockaddr_un addr = {.sun_family = AF_UNIX};
        g_assert_cmpuint(g_strlcpy(addr.sun_path, path, sizeof(addr.sun_path)), <, sizeof(addr.sun_path));
        int fd = socket(AF_UNIX, SOCK_STREAM | SOCK_CLOEXEC, 0);
        g_assert_cmpint(fd, >=, 0);
        g_assert_cmpint(connect(fd, (struct sockaddr *)&addr, sizeof(addr)), ==, 0);
        g_autoptr(GUnixFDList) list = g_unix_fd_list_new();
        int index = g_unix_fd_list_append(list, fd, NULL);
        close(fd);
        g_assert_cmpint(index, >=, 0);
        g_print("Open %u\n", ++opens);
        g_dbus_method_invocation_return_value_with_unix_fd_list(invocation, g_variant_new("(h)", index), list);
        return;
    }
    g_autoptr(GVariant) opts = g_variant_get_child_value(params, g_variant_n_children(params)-1);
    const char *token = NULL;
    g_assert(g_variant_lookup(opts, "handle_token", "&s", &token));
    g_autofree char *owner = g_strdelimit(g_strdup(sender + 1), ".", '_');
    g_autofree char *request = g_strdup_printf(PORTAL "/request/%s/%s", owner, token);
    g_dbus_method_invocation_return_value(invocation, g_variant_new("(o)", request));
    if (g_str_equal(method, action)) {
        g_print("Pending %s\n", method);
        return;
    }
    guint32 response = 0;
    GVariantBuilder values;
    g_variant_builder_init(&values, G_VARIANT_TYPE_VARDICT);
    if (g_str_equal(method, "CreateSession")) {
        g_assert(g_variant_lookup(opts, "session_handle_token", "&s", &token));
        g_autofree char *session = g_strdup_printf(PORTAL "/session/%s/%s", owner, token);
        g_variant_builder_add(&values, "{sv}", "session_handle", g_variant_new_string(session));
    } else if (g_str_equal(method, "Start")) {
        if (g_str_equal(action, "deny")) response = 1;
        else {
            GVariantBuilder streams, props;
            g_variant_builder_init(&streams, G_VARIANT_TYPE("a(ua{sv})"));
            g_variant_builder_init(&props, G_VARIANT_TYPE_VARDICT);
            g_variant_builder_add(&props, "{sv}", "size", g_variant_new("(ii)", 640, 360));
            g_variant_builder_add(&streams, "(ua{sv})", node, &props);
            g_variant_builder_add(&values, "{sv}", "streams", g_variant_builder_end(&streams));
        }
    }
    g_usleep(20000);
    g_assert(g_dbus_connection_emit_signal(bus, sender, request, "org.freedesktop.portal.Request",
             "Response", g_variant_new("(ua{sv})", response, &values), NULL));
}
static GVariant *prop(GDBusConnection *bus, const char *sender, const char *path,
                      const char *interface, const char *name, GError **error, void *data) {
    return g_variant_new_uint32(g_str_equal(name, "version") ? 4 : 3);
}
int main(int argc, char **argv) {
    if (argc != 4) return 2;
    path = argv[1];
    node = g_ascii_strtoull(argv[2], NULL, 10);
    action = argv[3];
    setvbuf(stdout, NULL, _IOLBF, 0);
    GDBusInterfaceVTable table = {.method_call = dispatch, .get_property = prop};
    g_autoptr(GDBusNodeInfo) info = g_dbus_node_info_new_for_xml(xml, NULL);
    g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, NULL);
    g_assert(bus && info);
    g_assert(g_dbus_connection_register_object(bus, PORTAL, info->interfaces[0], &table, NULL, NULL, NULL));
    g_autoptr(GVariant) result = g_dbus_connection_call_sync(bus, "org.freedesktop.DBus",
        "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
        g_variant_new("(su)", "org.freedesktop.portal.Desktop", 4), G_VARIANT_TYPE("(u)"),
        G_DBUS_CALL_FLAGS_NONE, 1500, NULL, NULL);
    guint32 code = 0;
    g_assert(result);
    g_variant_get(result, "(u)", &code);
    g_assert_cmpuint(code, ==, 1);
    puts("Ready");
    g_autoptr(GMainLoop) loop = g_main_loop_new(NULL, FALSE);
    g_main_loop_run(loop);
    return 0;
}
