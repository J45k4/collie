# Live streams in Collie

Open **Apps → Streams**. Pick **Watch** next to one source and **Listen** next to any audio source. For example, watch a camera connected to the studio PC and listen to a microphone connected to a second computer. Choosing a different video keeps the audio playing. **Hide** and **Mute** disconnect just that track. **Stop** disconnects both.

Ask **Open Streams** in the main chat to put the viewer below your message. **Detach** floats the same viewer inside Collie. Drag the title to move it or the bottom-right grip to resize it. **Dock** returns it to the message. Moving or expanding the viewer keeps the selected tracks playing.

From the **Apps** menu, Streams opens beside the current chat in a wide Linux window and fills the chat area on Android or in a narrow window. Choose **In chat** to move it into the conversation. Closing the panel, changing sessions or backgrounding Android stops playback. Returning to the panel never starts a device automatically.

## Ask Collie about a clip

On Linux, choose **Attach 5s** when the selected feeds are live. Collie copies the next five seconds of just those tracks. Video is sampled twice per second. Audio is mono at 16 kHz. A video-only clip has no microphone or other soundtrack. Changing sources or leaving Streams while capturing discards the unfinished clip.

The completed MP4 or M4A is a regular attachment in the current workspace. Tap the attachment to preview up to six frames, enlarge one or play the sound locally. Nothing is submitted until you send. Removing an attachment from the draft leaves its workspace copy, just like removing another file. Private preview images and WAV excerpts can remain in the conversation’s local data folder.

You can also attach an existing recording using **+ → Files**. Try “What did the speaker say when Firefox opened?” or “Look between 4 and 6 seconds. Which button did the pointer reach?” Grant read access to workspace files when appropriate. The Linux media tools take bounded intervals from regular files up to 64 MiB. They cannot open live devices or URLs.

Playback and clip sharing are independent. The signed-in Collie connection accepts direct audio and images in tool results. The desktop supplies timestamped samples and sound from the requested interval. Astra can ask for more samples around a specific moment. A brief change between samples may be missed. The public Responses API also documents [client-side video reads](https://developers.openai.com/api/docs/guides/tools-video-understanding). The signed-in Codex connection used here rejected that tool, so this path uses [audio input](https://developers.openai.com/api/docs/guides/audio-understanding) and image input.

Use Linux with `openat2` and an FFmpeg build supporting the `fd` protocol, libx264 and AAC. Local audio preview uses `paplay`. Android still supports independent live playback. Clip creation and workspace audio/video inspection are Linux features.

See the [disposable desktop demo](../examples/linux-desktop/README.md) for a reproducible task with a spoken request, live visual checks, Flexscript mouse and keyboard events and an independent video review. Regular stream pairings give a viewer no input control.

## Try it on one computer

Build the Linux desktop from the Collie repository root. Streaming needs the libdatachannel C API with media support, libportal, GStreamer with app and video development files, OpenSSL and pkg-config. The desktop build skips the feature if the optional headers are absent.

```sh
./build.sh desktop
bin="$PWD/build/collie-desktop"
"$bin/collie-stream" init "$HOME/collie-feeds" 127.0.0.1 47811
"$bin/collie-stream" check "$HOME/collie-feeds"
"$bin/collie-stream" serve "$HOME/collie-feeds"
```

Leave the publisher running. In another terminal, launch the desktop and open **Apps → Streams → Pair device**. Choose `~/collie-feeds/viewer.colliestream`. Linux uses Zenity for this picker. To try the pairing for one window without saving it, launch the app with the following command.

```sh
build/collie-desktop/collie --stream-profile "$HOME/collie-feeds/viewer.colliestream"
```

Repeat `--stream-profile FILE` for additional publishers. When you use this option, Collie keeps all pairings for that window in memory and leaves the saved catalog alone.

Choose **Watch** for a moving test pattern. **Listen** plays a quiet test tone. Starting the default publisher accesses no real cameras, microphones or screens.

## Connect a phone or another computer

1. Stop the publisher with Ctrl+C. In `sources.json` set `host` to an IPv4 address assigned to the publishing computer that the viewer can reach. Use its LAN address or Tailscale address. Loopback only works on that same computer.
2. Run `check`, then `serve`. For desktop sharing, use the local screen chooser on the publishing computer to select one window or monitor. The publisher keeps this portal session until it exits. No remote keyboard or pointer control is requested.
3. Transfer just the generated `viewer.colliestream` file privately to the viewer. Anyone holding it can play **every configured track on this publisher** while reachable. Keep it out of chat, source control and shared folders. Leave the key, certificate and camera configuration on the publisher.
4. In stock Collie for Android or Linux, tap **Apps → Streams → Pair device** and select the file. Remove the transfer copy once paired. Playback requires no ChatGPT sign-in or Android camera or microphone permission.
5. Repeat with other publishers. The viewer remembers up to four endpoints, each with up to 16 named sources. Reimporting the same address and port replaces its catalog. **Forget** removes that device from this viewer.

Signaling uses the configured TCP port. Media needs direct UDP connectivity to the publisher on ports **48800–48863**. Use a private network that permits both. A TCP-only SSH forward cannot carry these WebRTC media packets. There is no public relay, STUN server or automatic discovery. The publisher accepts loopback, RFC 1918 and shared-address-space IPv4 addresses.

## Configure real sources

Edit the publisher's private `sources.json`. This example uses placeholders for your own host, devices and camera. Include only feeds you intend to share.

```json
{
  "host": "100.70.1.2",
  "port": 47811,
  "sources": [
    {"id": "desk", "label": "Office screen", "video": "desktop", "audio": "system"},
    {"id": "studio", "label": "Studio webcam", "video": "webcam", "device": "/dev/video0"},
    {"id": "door", "label": "Front door", "video": "rtsp", "url": "rtsps://camera.lan/stream"},
    {"id": "sound", "label": "Workroom microphone", "audio": "microphone"}
  ]
}
```

- Omit either track to disable it. Video accepts `desktop`, `webcam`, `rtsp`, `rtsp-h264` or `test`. Audio accepts `system`, `microphone`, `rtsp` or `test`. Set both tracks to `rtsp` to include a camera's own audio.
- Supply a V4L2 path such as `/dev/video2` for a webcam. Desktop uses the ScreenCast portal and PipeWire. System sound uses the default PulseAudio monitor or a named `monitor` ending in `.monitor`. The microphone uses the default PulseAudio input. PipeWire's PulseAudio service works for both. Avoid listening to a monitor through the same speakers it captures.
- The generic camera path accepts RTSP over TCP, decodes the chosen stream and encodes VP8 or Opus for WebRTC. If a camera supports TLS, use `rtsps://`. The first hop from a plain `rtsp://` camera to the publisher is unencrypted. Camera addresses and credentials stay in the local configuration.
- For compatible baseline or constrained-baseline H.264 cameras, use `"video": "rtsp-h264"` to repacketize the camera's compressed video. Match the camera's output to the receiving decoder, use frequent keyframes and omit size, rate and bitrate options. If the viewer cannot decode it, use `rtsp` instead.
- VP8 defaults to 1280 × 720, at most 24 frames per second and 1800 kbit/s. Optional per-source fields are `width` (even, 160–1920), `height` (even, 90–1080), `fps` (1–60) and `bitrate` (100–12000 kbit/s). Audio uses 48 kHz stereo Opus.
- Source IDs are unique, up to 32 ASCII letters, digits, underscores or hyphens. Labels can be up to 72 UTF-8 bytes. The publisher supports 16 simultaneous track connections. A video and audio pair uses two connections. Each active source track shares one pipeline across viewers.

Start a second publisher with a separate private folder and TCP port to share a smaller set of sources with someone else. Pairings are independent of administrator approvals and cannot run commands. Media is live only. Collie sends no frames, sound, pairing keys or camera URLs to chat history or the model. The two track connections have independent timing and do not provide synchronized recording.

## Stop, revoke and diagnose

Each pipeline starts on demand after authentication and connection and stops when the last subscriber leaves. A lost network can take time to detect. Stop the publisher with Ctrl+C to disconnect everyone. After editing the configuration restart the publisher and re-pair. Any change to the configuration file invalidates previous viewer credentials for that configuration. For permanent revocation even if you later restore an old configuration, stop the publisher, rotate its secret and pair again.

```sh
build/collie-desktop/collie-stream rotate "$HOME/collie-feeds"
```

The self-signed certificate lasts one year. To replace it, initialize a new private folder, copy your reviewed `sources.json` there and pair the new publisher. Pairing files contain a certificate fingerprint and a playback credential. Android protects stored pairings with Android Keystore and excludes them from backups. Linux saves them in the desktop data directory as a user-only file.

To check the network and decoder without displaying or playing the output, run a probe on a Linux viewer. It exits after decoding 15 buffers. Replace `demo` with the source ID.

```sh
build/collie-desktop/collie-stream probe "$HOME/collie-feeds/viewer.colliestream" demo video
build/collie-desktop/collie-stream probe "$HOME/collie-feeds/viewer.colliestream" demo audio
```

Run `gst-inspect-1.0` to check the plugins you need. The basic paths use GStreamer base and good plugins including VP8, Opus, RTP, V4L2 and PulseAudio. The desktop needs `pipewiresrc` and a working portal backend. Camera playback may also need the bad plugins for `h264parse` and the libav plugin for `avdec_h264`.

The loopback integration suite uses a synthetic RTSP camera, FFmpeg with libx264 and a headless desktop. It also checks failed authentication, shared capture, revocation and UI state. Run it from the repository root after building.

```sh
./build.sh tools
build/tools/test-collie-streams --out build/collie-desktop
build/tools/test-collie-media --out build/collie-desktop
```

Add `--soak-seconds 900` for a 15-minute loopback load test. It sends a generated 1080p60 VP8 feed to the Linux playback worker, attaches up to 20 extra viewers in succession and reports received frames, frame gaps and resident memory. The worker scales video to the desktop panel's 960 × 540 buffer. The measurement ends at that buffer and excludes display rendering, physical camera latency and remote network conditions.

To exercise the screen chooser, reconnects, virtual microphone, monitor audio and playback output, run `build/tools/test-collie-stream-devices`. This optional test launches a private D-Bus and PipeWire session with synthetic devices. It requires a C compiler, pkg-config, GLib and GIO development headers, dbus-daemon, PipeWire with its PulseAudio service, WirePlumber's policy profile, pactl and gst-launch-1.0.
