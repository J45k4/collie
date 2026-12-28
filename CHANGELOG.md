# Collie releases

## 0.0.2

### App updates

Collie now checks GitHub for a newer stable release about once a day
while open. You can keep chatting as the update downloads. The top bar
shows progress and a percentage when there’s room. Once Collie verifies
the download and chat is idle, choose **Install** or **Later**.

Open **App updates** to check manually, install a deferred download or
turn automatic downloads off. On Android, open **⋮** and scroll down.
On Linux, open **Settings → Model & context**.

If you’re running 0.0.1, install 0.0.2 manually once to get the updater.

### Android ARM64

Download `collie-0.0.2-android-arm64.apk` on a 64-bit ARM device running
Android 8 or later. Open the APK and confirm the installation in Android.
Automatic downloads start on unmetered connections.

The package is `org.flexscript.collie`, version code 3. It uses the same
public signing certificate as 0.0.1. If your installed build uses another
key, keep it and obtain an update signed with that key to preserve your data.

**Public signing certificate SHA-256**

`ef00768ce25ec4c05d1098c92ef0fa9dc213441fe8c8589ac6056e8966be640c`

### Linux x86-64

Extract the archive into a directory you own and keep the bundle together.
The updater uses `/usr/bin/curl` and `libarchive.so.13` in addition to
the [Linux runtime requirements](#linux).

```sh
tar -xzf collie-0.0.2-linux-x86_64.tar.gz
cd collie-0.0.2-linux-x86_64
./collie --version
./collie
```

Future in-app updates keep the previous bundle alongside the new one.
Reopen the desktop app after installing. If you run Collie Web, restart
its service when idle to load the new version.

### Verify the files

Download `SHA256SUMS` alongside the APK or Linux archive and run
`sha256sum --check --ignore-missing SHA256SUMS` in that directory.

## 0.0.1

### Try it

Type `/focus` in the main chat to start a timer. Choose **Detach**, move
the window by its title and drag the lower-right corner to resize it.
**Dock** returns it to the message. Collie keeps one live app open at a
time. You can also try **Open Quick Notes** or **Open Streams**.

### Highlights

- Start a fresh chat, reopen a saved conversation or reply in a thread.
- Move mini-apps, browser previews and live streams between chat and
  floating windows on Android and Linux.
- Use a dedicated Android browser profile with per-turn approval, pause,
  takeover and stop controls. Linux can run Firefox in a container.
- Pair a browser or link an Android phone to the same Linux host. The
  desktop and web interface share conversations and running tasks.
- Use a ChatGPT login or configure OpenCode Go as a fallback. Collie can
  summarize long conversations while idle.

### Android

Install `collie-0.0.1-android-arm64.apk` on a 64-bit ARM device running
Android 8 or later. Controlling the phone itself requires Android 14 or
later and explicit permissions. The package is `org.flexscript.collie`.
This release uses version code 2. Android can update a development build
in place if its signing certificate matches.

### Linux

Extract the archive into a directory you control. Keep the executable
together with its helpers and resources.

```sh
tar -xzf collie-0.0.1-linux-x86_64.tar.gz
cd collie-0.0.1-linux-x86_64
./collie --version
./collie
```

For browser access, run `./collie serve`, open
[Collie on this computer](http://127.0.0.1:8789/) and run `./collie pair`
in another terminal. Only pair browsers you trust with your chats and
permitted tasks.

The x86-64 build uses glibc 2.38 or newer, OpenSSL 3, Zstandard,
Bubblewrap and util-linux. The window uses Wayland with EGL and OpenGL,
or SDL2 with SDL2_ttf. It also uses Fontconfig, FreeType, HarfBuzz,
xkbcommon, libpng, libjpeg-turbo and WebP. Browser access requires
libmicrohttpd. Streams uses libdatachannel 0.24, libportal and GStreamer.
The optional container desktop requires rootless Podman and the Collie
desktop image.

The release includes `SHA256SUMS`. To verify both downloads, place them
next to that file and run `sha256sum --check SHA256SUMS`.
