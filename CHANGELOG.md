# Collie releases

## 0.0.7

### Talk and type in the same Android call

Tap the handset in the chat header to **Call Collie**. You can speak,
interrupt a spoken reply or type with the microphone on or muted. Tap
the send arrow or use the keyboard’s Send key. Your regular chat draft
and attachments stay separate.

With GPT-Live, you can give Collie another task while the first one
runs. Follow each task in chat and stop it individually. Collie can
read the results aloud as they arrive. Keep chat in the foreground
and tap **End call** when you’re done.

Use an eligible ChatGPT account on your phone or update both devices
to use a linked desktop account. Live calls use your subscription.
Android speech recognition and text-to-speech are also available.
See [calling and microphone controls](https://github.com/J45k4/collie/blob/0.0.7/android/README.md#call-collie).

### Browse in parallel on Android and Linux

Try “Check train times in one browser and bus times in another.”
Collie can work in up to three browsers at once. Switch previews in
chat, take over one browser or stop it while the others keep working.

- **Android** keeps the original Collie logins in Browser 1. Browsers
  2 and 3 have separate saved logins on devices that support WebView
  profiles. You approve each browser separately for the current turn.
- **Linux** opens separate Firefox guests. You can also share Personal
  and Work independently. The paired web interface keeps one guest.

### Install or update

On public builds from 0.0.2 onwards, open **App updates → Check now**.
Installing closes the app, so finish any work you want to keep first.

- **Android ARM64** · Open the [Android APK](https://github.com/J45k4/collie/releases/download/0.0.7/collie-0.0.7-android-arm64.apk)
  on Android 8 or later. This is `org.flexscript.collie`, version code 8.
  To keep data on a privately signed installation, use an update signed
  with its original key.
- **Linux x86-64** · Extract the [Linux archive](https://github.com/J45k4/collie/releases/download/0.0.7/collie-0.0.7-linux-x86_64.tar.gz)
  into a directory you own, keep the files together and run `./collie`.
  Restart the shared desktop service when idle if you use Collie Web.
  See the [Linux runtime requirements](https://github.com/J45k4/collie/blob/0.0.7/CHANGELOG.md#linux).

Save [SHA256SUMS](https://github.com/J45k4/collie/releases/download/0.0.7/SHA256SUMS)
beside your download and run `sha256sum --check --ignore-missing SHA256SUMS`.

**Public Android signing certificate SHA-256**

`ef00768ce25ec4c05d1098c92ef0fa9dc213441fe8c8589ac6056e8966be640c`

## 0.0.6

### Choose when to update on Android

Starting with 0.0.6, you can tap **Install** while Collie is replying,
a worker is running, or a browser or mini-app is open. Drafts and imported
attachments stay with the chat. You can also update with a paused task or
sign-in in progress.

Android still asks you to confirm. Installing closes Collie and can
interrupt tasks or close unsaved tabs. Choose **Later** to keep working.

### Getting past the old warning

If your current public version asks you to finish tasks or remove
attachments, open the [Android APK](https://github.com/J45k4/collie/releases/download/0.0.6/collie-0.0.6-android-arm64.apk)
directly and choose **Update**. **Keep the existing app installed.**
The old version handles this upgrade. The new behavior applies to updates
you start from 0.0.6 onwards.

### Downloads

- **Android ARM64** · `collie-0.0.6-android-arm64.apk` supports Android 8
  or later. The package is `org.flexscript.collie`, version code 7.
  Private builds need an APK signed with their original key.
- **Linux x86-64** · Extract `collie-0.0.6-linux-x86_64.tar.gz` into a
  directory you own and run `./collie` inside it. The Linux updater still
  waits for idle. See the [Linux runtime requirements](https://github.com/J45k4/collie/blob/0.0.6/CHANGELOG.md#linux).

To verify a download, save `SHA256SUMS` beside it and run
`sha256sum --check --ignore-missing SHA256SUMS`.

**Public Android signing certificate SHA-256**

`ef00768ce25ec4c05d1098c92ef0fa9dc213441fe8c8589ac6056e8966be640c`

## 0.0.5

### Hide the Android browser and keep your place

Tap **×** in the browser header to leave a single shortcut in chat.
Tap **Show** to reopen the same page without reloading it. This works
with the inline, floating and expanded browser.

Collie can keep working while the preview is hidden. The shortcut shows
**Browser live** or **Browser paused**. Use the Android notification to
pause, resume, view or stop the session.

When Collie finishes, the shortcut becomes a thumbnail above the reply.
Tap it to take over the tab. **×** returns to the thumbnail and keeps
your page open. **Done** closes the tab and leaves the saved screenshot.

### Install or update

On public builds of 0.0.2 through 0.0.4, choose **App updates → Check now**
or wait for the automatic download. Install manually if you have 0.0.1.

- **Android ARM64** · Open `collie-0.0.5-android-arm64.apk` on Android 8
  or later. This is `org.flexscript.collie`, version code 6. Private builds
  need an APK signed with their original key to preserve app data.
- **Linux x86-64** · Extract `collie-0.0.5-linux-x86_64.tar.gz` into a
  directory you own, keep the bundle together and run `./collie` inside it.
  See the [Linux runtime requirements](https://github.com/J45k4/collie/blob/0.0.5/CHANGELOG.md#linux).
  Restart Collie Web when idle to load the update.

To verify a download, save `SHA256SUMS` beside it and run
`sha256sum --check --ignore-missing SHA256SUMS`.

**Public Android signing certificate SHA-256**

`ef00768ce25ec4c05d1098c92ef0fa9dc213441fe8c8589ac6056e8966be640c`

## 0.0.4

### Pick up where Collie left off on Android

When Collie finishes browsing, the final page appears in a card above
the answer. Tap **Collie’s browser** to continue in the same tab without
reloading. If you detached or expanded the browser, it stays in place
and control returns to you.

Collie keeps one live tab in the current chat. Closing it, switching chats,
starting another approved browser session or restarting the app leaves a
**Saved view**. Tap it to see the screenshot from that reply.

### Steer a reply while Collie works

On Android, Linux and the web, type a follow-up in the active chat or
thread and press the up arrow. Collie replaces an unfinished model reply.
If a tool is already running, Collie finishes that step before applying
your message. The square **Stop** button cancels the task.

Threads opened from a follow-up or its answer keep the original request.
A paired web browser can steer replies started on the web.

### Install or update

On public builds of 0.0.2 or 0.0.3, open **App updates → Check now** or
wait for the automatic download. Install manually if you have 0.0.1.

- **Android ARM64** · Open `collie-0.0.4-android-arm64.apk` on Android 8
  or later. This is `org.flexscript.collie`, version code 5. Private builds
  require an APK signed with the same private key to preserve app data.
- **Linux x86-64** · Extract `collie-0.0.4-linux-x86_64.tar.gz` into a
  directory you own, keep the bundle together and run `./collie` inside
  it. See the [Linux runtime requirements](https://github.com/J45k4/collie/blob/0.0.4/CHANGELOG.md#linux).
  Restart Collie Web when idle to load the update.

To verify a download, save `SHA256SUMS` beside it and run
`sha256sum --check --ignore-missing SHA256SUMS`.

**Public Android signing certificate SHA-256**

`ef00768ce25ec4c05d1098c92ef0fa9dc213441fe8c8589ac6056e8966be640c`

## 0.0.3

### Collie Voice on Android

Unlock your phone and tap **Collie Voice**, the green microphone with a
paw. Wait for Android’s speech prompt, then say **“Set a timer for five
minutes.”** Collie sends one spoken request in a fresh chat. Press Back
to cancel before speaking. Your previous draft stays in its conversation.
If you need to sign in, the spoken message stays in the composer.

You can also try **“Hey Google, open Collie.”** Voice starts when Android
identifies Google, Gemini or Google Assistant as the app opening Collie.
This also applies to a typed request in the assistant. Google may show
search results for a sideloaded app, or Android may omit the launch source.
In either case, tap **Collie Voice** directly.

The regular **Collie** icon opens chat quietly. Use the chat microphone
for editable dictation. Voice launch requires an Android speech recognizer
and an idle built-in chat. Collie keeps no background listener. Your
system speech provider may process audio online.

### Install or update

In 0.0.2, open **App updates → Check now** or wait for the automatic
download. If you have 0.0.1, install this release manually.

**Android ARM64** · Open `collie-0.0.3-android-arm64.apk` on Android 8
or later. This is `org.flexscript.collie`, version code 4. It uses the
same public signing certificate as 0.0.2. If you use a privately signed
build, keep it installed and use an update signed with the same key.

**Public signing certificate SHA-256**

`ef00768ce25ec4c05d1098c92ef0fa9dc213441fe8c8589ac6056e8966be640c`

**Linux x86-64** · Extract the archive into a directory you own. Keep
the bundle together and check the [Linux runtime requirements](https://github.com/J45k4/collie/blob/0.0.3/CHANGELOG.md#linux).

```sh
tar -xzf collie-0.0.3-linux-x86_64.tar.gz
cd collie-0.0.3-linux-x86_64
./collie --version
./collie
```

After an in-app update, reopen Collie. If you run Collie Web, restart
its service when idle to load the new version.

To verify a download, save `SHA256SUMS` in the same directory and run
`sha256sum --check --ignore-missing SHA256SUMS`.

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
