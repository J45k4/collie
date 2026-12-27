# A disposable desktop for Collie

For interactive use, ask **Go to YouTube** in the main chat of the
[Linux app](../../desktop/README.md#container-desktop). Collie can start
guest Firefox and navigate for you. You can take over with your mouse
and keyboard and turn on sound. To start the desktop yourself, choose
**Apps → Container desktop → Start guest desktop**.

The separate recording example below
runs a fresh Firefox profile inside rootless Podman and shows the actual window
in **Apps → Streams**. It visits the public site over the network.

## Run it

On the Linux host, install rootless Podman with pasta,
FFmpeg with libx264 and AAC, and the [streaming dependencies](../../docs/streams.md).
Recording also needs Sway, swaymsg and grim. Run from the repository root.

```sh
./build.sh desktop
./build.sh tools
build/tools/collie-linux-demo --build --record
```

This first command sequence needs no model account. It builds the local
`localhost/collie-youtube-demo:2` image and runs the fixed task. Omit
`--record` for a headless check and a final screenshot only. For an offline
check of input, video and the recording path, run
`build/tools/collie-linux-demo --smoke --record` after building the image.
To exercise real Astra perception, first sign in with Codex, then run

```sh
build/tools/collie-linux-demo --astra
```

This opt-in mode uses the signed-in ChatGPT account and consumes usage. It
creates disposable, read-only Collie observer chats with only the corresponding
synthetic or recorded sample in each workspace. The account credentials,
desktop control key and stream pairing are outside those workspaces.

1. An offline container synthesizes a spoken instruction. Collie calls
   `listen_audio`. The app starts only if Astra transcribes the supported task.
2. The real Collie VM executes [youtube.flex](youtube.flex). The chat turn and
   the final explanatory message come from a scripted fixture. The VM reads
   screen pixels, checks the launcher, moves the mouse, clicks, types the
   address, presses Enter and verifies the new page. It uses no browser API,
   DOM, clipboard paste or preloaded URL.
3. When a consent dialog appears, the guest scrolls to the buttons and pauses.
   In live mode Astra sees a short sample of the actual Collie window using
   `view_video`. The observer must identify the three labels in order. Only
   the left **Reject all** action is supported. Flexscript checks the dialog
   again after the decision. An unclear layout, unexpected labels or a timeout
   stops the task. Without `--astra`, only the local pixel checks run.
4. Collie samples the resulting recording for a fresh Astra review. The
   soundtrack replays the original synthetic instruction. The example does
   not use the computer's microphone or record system audio.

Results are in `build/streams/linux-demo/`. Open `collie.png` or `collie.mp4`.
A successful live run also writes `astra.json` with the actual observations
and frame times. The desktop container and temporary chats are removed on exit.
The local image remains available for the next run.

## Boundaries

The example uses a fixed 960 × 540 X display, Firefox ESR, an English profile
and a known launch icon. It exercises one task. A changed browser layout,
consent flow or network challenge can stop it. It never signs in, enables
history, accepts optional cookies or plays a video.

[The device](input.flex) is compiled from Flexscript and runs only inside
the example container. It uses XTest for absolute mouse motion, left clicks,
scrolling and key presses, and GDK for screen samples. Each observation is a
240 × 135 RGB332 image plus cursor coordinates, small enough for a single VM
blob. [The compiled launcher](../../desktop/container/start.flex) starts the virtual desktop and publishes its
X display as H.264. The stock Collie publisher forwards that through WebRTC.

Podman binds the input and RTSP ports to host loopback only. Each run has
independent random credentials. The read-only mount contains just the example
device, fixture and per-run keys and decision flags. The only added container
capability is the namespaced `SYS_CHROOT` needed by Firefox's child sandbox.
The display, home, browser cookies, and control socket are separate from the
host. Keep this fixture local. A normal stream pairing grants no mouse or
keyboard access.

For offline media tests, build the local image once and run
`build/tools/test-collie-media --pulse-container`. This creates a private
null audio sink, exercises the preview and verifies independent video and
audio captures without using speakers, a real camera or a model account.
