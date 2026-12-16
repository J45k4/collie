// ABI shims for callbacks on foreign threads, typed GObject properties, buffer
// ownership and OpenSSL's X509 API. No source configuration or session policy.
#include <gst/app/gstappsink.h>
#include <gst/app/gstappsrc.h>
#include <gst/video/video-event.h>
#include <openssl/hmac.h>
#include <openssl/ssl.h>
#include <rtc/rtc.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

typedef struct {
    int pc;
    atomic_int state, gathered, track, pli;
} Channel;

static void state(int pc, rtcState value, void *p) {
    (void)pc;
    atomic_store(&((Channel *)p)->state, value);
}
static void gathering(int pc, rtcGatheringState value, void *p) {
    (void)pc;
    atomic_store(&((Channel *)p)->gathered, value == RTC_GATHERING_COMPLETE);
}
static void picture_loss(int tr, void *p) {
    (void)tr;
    if (p) atomic_store(&((Channel *)p)->pli, 1);
}
int media_watch_pli(Channel *c, int tr) {
    rtcSetUserPointer(tr, c);
    return rtcChainPliHandler(tr, picture_loss);
}
int media_take_pli(Channel *c) { return atomic_exchange(&c->pli, 0); }
static void incoming(int pc, int tr, void *p) {
    (void)pc;
    atomic_store(&((Channel *)p)->track, tr);
}
Channel *media_peer(const char *bind, unsigned first, unsigned last) {
    rtcConfiguration cfg = {.bindAddress = bind, .disableAutoNegotiation = true,
        .forceMediaTransport = true, .portRangeBegin = first, .portRangeEnd = last};
    Channel *c = calloc(1, sizeof(*c));
    if (!c) return NULL;
    c->pc = rtcCreatePeerConnection(&cfg);
    atomic_init(&c->track, -1);
    atomic_init(&c->pli, 0);
    atomic_init(&c->gathered, 0);
    atomic_init(&c->state, RTC_NEW);
    if (c->pc < 0) { free(c); return NULL; }
    rtcSetUserPointer(c->pc, c);
    if (rtcSetStateChangeCallback(c->pc, state) ||
        rtcSetGatheringStateChangeCallback(c->pc, gathering) ||
        rtcSetTrackCallback(c->pc, incoming)) {
        rtcDeletePeerConnection(c->pc);
        free(c);
        return NULL;
    }
    return c;
}
int media_pc(Channel *c) { return c->pc; }
int media_gathered(Channel *c) { return atomic_load(&c->gathered); }
int media_state(Channel *c) { return atomic_load(&c->state); }
int media_track(Channel *c) { return atomic_load(&c->track); }
int media_send_track(Channel *c, int codec, int pt, unsigned ssrc, const char *name, const char *profile) {
    rtcTrackInit track = {.direction = RTC_DIRECTION_SENDONLY, .codec = codec,
        .payloadType = pt, .ssrc = ssrc, .mid = "0", .name = "collie",
        .msid = "collie", .trackId = name, .profile = profile};
    int tr = rtcAddTrackEx(c->pc, &track);
    atomic_store(&c->track, tr);
    return tr;
}
void media_release(Channel *c) {
    // Delete calls drain the corresponding callbacks before returning.
    rtcClosePeerConnection(c->pc);
    int tr = atomic_load(&c->track);
    if (tr >= 0) rtcDeleteTrack(tr);
    rtcDeletePeerConnection(c->pc);
    free(c);
}

GstElement *media_parse(const char *spec) {
    GError *error = NULL;
    GstElement *pipeline = gst_parse_launch(spec, &error);
    if (error) {
        g_error_free(error);
        if (pipeline) gst_object_unref(pipeline);
        return NULL;
    }
    return pipeline;
}
void media_property(GstElement *input, const char *key, const char *value) {
    g_object_set(input, key, value, NULL);
}
static gboolean select_track(GstElement *source, guint index, GstCaps *caps, gpointer kind) {
    (void)source;
    (void)index;
    if (!caps || !gst_caps_get_size(caps)) return FALSE;
    const GstStructure *s = gst_caps_get_structure(caps, 0);
    return g_strcmp0(gst_structure_get_string(s, "media"), kind) == 0;
}
void media_rtsp_track(GstElement *source, const char *kind) {
    // The string supplied by the worker is a static Flexscript literal.
    g_signal_connect(source, "select-stream", G_CALLBACK(select_track), (gpointer)kind);
}
int media_keyframe(GstElement *sink) {
    GstPad *pad = gst_element_get_static_pad(sink, "sink");
    if (!pad) return 0;
    int sent = gst_pad_push_event(pad,
        gst_video_event_new_upstream_force_key_unit(GST_CLOCK_TIME_NONE, TRUE, 0));
    gst_object_unref(pad);
    return sent;
}
int media_poll(GstBus *bus) {
    GstMessage *msg;
    while ((msg = gst_bus_pop(bus))) {
        int ok = !(GST_MESSAGE_TYPE(msg) & (GST_MESSAGE_ERROR | GST_MESSAGE_EOS));
        gst_message_unref(msg);
        if (!ok) return 0;
    }
    return 1;
}
int media_pull(GstAppSink *sink, void *out, unsigned capacity) {
    GstSample *sample = gst_app_sink_try_pull_sample(sink, 0);
    if (!sample) return 0;
    GstBuffer *buf = gst_sample_get_buffer(sample);
    size_t n = buf ? gst_buffer_get_size(buf) : 0;
    int result = n && n <= capacity && (!out || gst_buffer_extract(buf, 0, out, n) == n) ? (int)n : -1;
    gst_sample_unref(sample);
    return result;
}
int media_push(GstAppSrc *input, const void *packet, unsigned n) {
    GstBuffer *buf = gst_buffer_new_allocate(NULL, n, NULL);
    if (!buf) return 0;
    gst_buffer_fill(buf, 0, packet, n);
    return gst_app_src_push_buffer(input, buf) == GST_FLOW_OK;
}

int media_fingerprint(SSL_CTX *ctx, SSL *connection, unsigned char *out) {
    X509 *cert = ctx ? SSL_CTX_get0_certificate(ctx) : SSL_get0_peer_certificate(connection);
    unsigned n = 0;
    if (!cert) return 0;
    time_t now = time(NULL);
    int start = ASN1_TIME_cmp_time_t(X509_get0_notBefore(cert), now);
    return (start == -1 || start == 0) && ASN1_TIME_cmp_time_t(X509_get0_notAfter(cert), now) == 1 &&
        X509_digest(cert, EVP_sha256(), out, &n) && n == 32;
}
int media_hmac(const char *key, const char *text, unsigned char *out) {
    unsigned n = 0;
    return HMAC(EVP_sha256(), key, (int)strlen(key), (const unsigned char *)text,
                strlen(text), out, &n) && n == 32;
}
