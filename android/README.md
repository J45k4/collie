# Collie on Android

A native Android chat app embedding Collie's existing Flexscript compiler,
checked interpreter, native Responses tool protocol and FlexDB. Flexscript owns
the shared chat and app layouts. Java supplies the generic widget renderer,
Android lifecycle, document/photo/camera APIs and WebSocket and HTTPS transport. A
freestanding C host translates the trusted runtime's Linux ABI, bounds native
allocations and captures observations. The APK needs no terminal, shell,
external compiler executable, Python runtime, Gradle dependency or NDK sysroot.

Run `./configure` from the repository root to verify the Flexscript SDK.
The repository-level `./build.sh android` builds this target.
Legacy compiler paths in the detailed examples can be replaced with `build/compiler`.

[Link a desktop](#use-desktop-accounts-on-android) to use its model accounts from
the native app. You can keep independent phone logins for travel or downtime.

## Browse on this phone

Open **Apps → Browser** to visit sites or sign in yourself. This is a separate
Android WebView profile for Collie. It keeps persistent cookies and local site
storage on the phone across chats and restarts. It shares neither Chrome's data
nor a desktop profile. Sites decide how long logins last, and some sign-in
providers block embedded browsers. **Done** closes the tab. **Clear data**
removes the selected profile's cookies, cached pages and site storage. It leaves Collie accounts and
previously saved chat messages and images alone.

For two independent tasks, try “Check today's weather in Browser 1
and find a train in Browser 2.” On devices with [WebView profile
support](https://developer.android.com/reference/androidx/webkit/WebViewCompat),
Collie can run three browsers at once. Browser 1 keeps your existing
Collie logins. Browsers 2 and 3 each have separate persistent
[site data](https://developer.android.com/reference/androidx/webkit/Profile).
Use the numbered tabs to sign in manually or switch previews. On an
older WebView, only Browser 1 is available.

Try asking “In Collie Browser, open https://example.org and read the heading.”
Chat can start Browser itself. It needs Internet access, Model tools and workers,
and an available ChatGPT account for Terra, locally or through your linked
desktop. **Allow this turn** grants access to the saved profile for one
chat turn, up to five minutes. Each grant opens a fresh tab. Opening Browser
yourself grants no agent access. Android notifications must be enabled so you
can control the session while using other apps. Each browser needs its
own approval and has its own notification.

- After approval, the live preview appears below your request. **View**
  expands it. Choose **In chat** to return to the message. **Detach** keeps
  the preview over chat while you scroll.
- Tap **×** (Hide browser) to leave only a shortcut in chat. Tap the shortcut
  to reopen the same tab. Collie can keep browsing while the preview is
  hidden. The shortcut shows **Browser live** or **Browser paused**, and the
  notification still offers **Pause** and **Stop**.
- **Pause** suspends agent actions. Locking the phone pauses them too.
  Unlock and choose **Resume** to continue. A request already sent can finish.
- **Take over** ends access to the selected browser and keeps the page
  open for your input. **Stop** closes that tab. Other approved browsers
  can finish independently. Removing Collie from Recents or
  Android ending the process also ends access. No grant survives a restart.
- When Collie finishes, its access ends and a card with the final screenshot
  appears above the answer. Tap **Collie’s browser** to use the same tab.
  An expanded or detached browser stays in place under your control.
  **×** returns to the card and keeps your page open. **Done** closes the tab.
  Collie keeps one result tab per profile in the current chat. Closing
  it, switching chats, reusing that profile or restarting the app leaves a **Saved view**
  that opens only the screenshot.

The worker receives screenshots of this tab, including any visible account
information. Its final view can be saved in the conversation. Handle login,
verification and sensitive actions yourself. The agent has no interface for
reading cookies, inspecting the DOM or running JavaScript. Browser interactions
use a private display without Accessibility or screen capture permissions.
The browser uses HTTPS and blocks external app launches, site permissions,
downloads, file pickers and pop-ups. A debug-only loopback exception supports
the emulator fixture. Chat links still open in your system browser.

For an offline check, install the debug APK on a disposable Android 16 AVD
named `CollieBrowserCheck`. Run
`ANDROID_SERIAL=emulator-5588 node tests/web/android-browser.mjs` with that
emulator's serial. The test drives Android's actual permission dialogs,
switches to Home, locks and wakes the emulator, and clears the test profile.
It uses fixture model responses and a loopback site that independently
checks the submitted text, button click, scroll, cookie and local storage.
Add `--parallel` to check simultaneous taps, profile isolation, reopening
the three results, persistence, selective clearing and takeover.

## Live streams

In the stock UI, open **Apps → Streams → Pair device** and import the
[Linux publisher's viewer file](../docs/streams.md). Choose video and
audio independently. The native WebRTC receiver displays frames in a
texture and plays audio without requesting capture permissions. Leaving
Streams or backgrounding Collie shuts down both tracks.

## Call Collie

Tap the handset beside **New chat** in the main chat header, allow
microphone access and wait for **Listening**. With an eligible ChatGPT
account, Collie starts a GPT-Live call using your Codex subscription.
You can interrupt a spoken answer by talking. When you ask for a task,
GPT-Live hands the finished request to Collie's usual chat agent. Its
permissions and on-screen approvals still apply. The result appears in
chat and GPT-Live can speak it to you.

You can type with the microphone on or muted. Tap **Type a message…**
and press the send arrow or the keyboard's Send key. Sending a message
keeps your microphone setting. Collie sends your text to the
chat agent and can read the reply aloud. Typing never attaches a file
from the regular composer. If you hang up with an unsent message, it
moves to the empty composer. If you already have a draft or attachment,
it stays in place and the call draft is available on the next call in
this chat. Switching chats or restarting discards that separate call draft.

You can keep talking or typing while a task runs. For example, say “Check my
reading list.” While Collie works, type “Also count the files in this
workspace.” The second request can finish first. Tap **Background tasks**
to collapse or expand the list. Collie labels each background result with
its task number in chat. Spoken results wait their turn if you're talking
or another answer is playing.

The foreground request keeps the usual chat tools, including phone and
browser control. Additional independent requests use **Model tools and
workers**. Each worker starts with the words from its own request and
shares the chat's workspace and permissions. Include the details it needs
in that request. Answer permission prompts on screen. Workers can run up
to three model requests concurrently, with up to eight active or queued
jobs shared across the conversation. Whole-phone control stays with
the foreground request. A background request can ask to use its own
available browser, 2 or 3. Approve each handoff in chat. Enable browser
notifications before starting the call. Hanging up revokes a background
request's browser access.

Sign in on the phone or link an updated Collie desktop in **Accounts**.
Both devices need a build with live calling to use the desktop login.
The desktop handles session setup and keeps its login credentials.
The phone exchanges audio directly with OpenAI over WebRTC. The call
uses `gpt-live-1.1-codex` with the Cove voice and counts against your
subscription. You don't need an API key.

For context, Collie sends up to eight recent text messages from the main
chat when opening the call. It leaves out drafts, attachments and thread
replies. It sends task results and the text you submit in the call back
to GPT-Live so it can answer aloud.
Collie saves conversation text in chat and does not save an audio file.

- **Mute** suspends listening until you tap **Unmute**. It also discards
  speech still being recognized.
- **Stop** next to a background task cancels only that job. **Stop**
  beside the microphone cancels the foreground reply.
- Say **“hang up”** while listening, tap **End call**, or press Back.
  Ending a call stops audio immediately. Work you already sent can still
  finish in chat. Its results stay out of any later call's audio queue.

Keep the built-in chat in the foreground. Collie keeps the screen awake
during a call. Leaving chat, switching apps or locking the phone ends the
call. Returning to the app never starts the mic automatically.

If the live connection cannot start, tap **Use Android** to continue with
the phone's speech recognition and text-to-speech services. Collie uses
these services directly when there's no ChatGPT login or desktop link.
They may process speech online. With Android speech, the mic pauses during
each reply and **Skip** cuts playback short. You can type while it works
and send after it finishes thinking. The separate dictation
button and **Collie Voice** launcher still use Android speech.

## Voice input and clocks

Unlock your phone and try **“Hey Google, open Collie.”** Wait for the
speech prompt, then say your request. When Android identifies Google,
Gemini or Google Assistant as the app opening Collie, Collie starts voice
input. This also applies if you type the command into the assistant.

Google decides whether to open the installed app. It may show search
results for a sideloaded APK. If Android omits the launch source, Collie
opens chat quietly. In either case, tap **Collie Voice**, the green
microphone with a paw, to start the same speech prompt directly.

**Collie Voice** opens a fresh chat and automatically sends one recognized
request. Back cancels the speech prompt. An unfinished draft stays in its
original conversation. If sign-in is required, the spoken message stays in
the composer. The regular **Collie** icon opens chat as usual. For editable
dictation, tap the microphone beside the empty message box.

The phone's assistant handles the wake phrase. The launcher and composer
use Android's speech prompt and keep no background listener. The system speech provider
may process audio online. Voice launch requires a system speech recognizer,
an unlocked phone and the built-in chat with no active task. Returning from
Recents or restoring a conversation does not start listening.

These local shortcuts work in English with either voice input or typed chat.

- **Wake me at seven thirty AM** creates a one-time alarm for the next 07:30.
- **Set a timer for five minutes and ten seconds** starts a 310-second timer.
- **Start a 25-minute focus session** pins a visual countdown to the main chat.
  Expand it for pause, reset and break controls. Use a regular timer for an
  audible alert.

Collie sends clear alarms and timers straight to your phone’s Clock app.
There is no second confirmation in Collie. **Sent to Clock** means Android
accepted the request. The installed Clock app controls the alert and can
still [show its own interface](https://developer.android.com/reference/android/provider/AlarmClock#EXTRA_SKIP_UI).
Use **Open Clock** to check, change or cancel it. Dismissing a receipt leaves
the clock running. Typed shortcuts include `/alarm 07:30` and `/timer 90s`.
Timers can run from one second to 24 hours.

A bare hour like **Wake me at seven** opens an editable card. Use **Edit**
to choose a time. If the requested date is later than the next occurrence of
that time, choose the date in Clock. You can also open **Apps → Alarm** and
set the time manually.

Only a new request in the built-in chat or an explicit action on a clock
card can start a system clock. An assistant reply, a restored receipt or a
custom layout cannot dispatch one. The local shortcuts work without a
ChatGPT login.

In the built-in main chat, ask **Show Quick Notes**, **Open Tally Counters**
or **Open Streams**. Collie can show any available **Apps** entry, including
custom mini-apps with the self-UI permission. Keep the chat in the foreground
while the app opens. Opening the alarm editor creates a draft. Opening
Streams leaves playback off.

Collie places one live app below the message that opened it. This includes
custom mini-apps, Browser and Streams. Choose **Detach** to float the app
inside Collie. Drag its title to move it and drag the lower-right grip
to resize. **Dock** or Android Back returns it to the message. The expand
button gives it the whole chat area. From the **Apps** menu, an app starts
full-size and you can choose **In chat** or **Detach**. No permission to
draw over other apps is needed. A window is temporary and reopening the
conversation does not start the app again.

## Use this phone from chat

On Android 14 or newer, ask the signed-in main chat to do something like
“Use this phone to open Chrome, scroll down once and tell me what you see.”
Allow **Model tools and workers**, **Screen capture** and
**Accessibility interaction** when prompted.
When Collie first opens Android Accessibility, enable **Collie — Phone
control** (under **Installed apps** on some phones), then return to Collie.
If you also have Collie Preview installed, its older **Collie device
control** switch grants access only to Preview.
Tap **Start on Home** to approve this task. Enabling the service alone
doesn't start screen capture or gestures.

If Android Back takes you to chat from the approval screen, tap **Review**
within two minutes to reopen the same request. **Cancel** or letting the
request expire keeps control with you. To try again afterward, send a new
message.

The model sees the whole display, including notifications. Keep private
information off screen. For a [delegated goal](../docs/delegation.md), Terra
receives a screenshot for each decision. Only the final view is returned to
Astra and saved in chat. Direct `phone_view` results stay in chat. The model picks
positions from the screenshot. The phone checks the target against a new
local frame before dispatching a gesture. A changed target requires another
look. Android window and sensitive-field checks can prevent capture or input.
The [coordinate controls](../guest/README.md#on-device-android-controls)
give the model no UI tree, element labels or app launch commands.

Tap the floating **Stop** button or lock the phone to end control. An action
already underway may finish. Control also ends when the turn finishes, after
two minutes of inactivity, or at 15 minutes total. No ADB connection or
desktop session is needed.

## Take control of this phone

An active Collie accessibility session shows **Phone control active** above
the chat. Tap **Take control** to close active sessions and block new ones.
An action already in progress may take a moment to finish. **Allow again**
lets Collie request another session. Closed sessions stay closed. This
control applies to the phone’s [accessibility service](HARDWARE.md#accessibility-service-ui-nodes-actions-and-gestures-batch).

## Share an app with Collie Desktop

Use Android 14 or newer and a trusted Linux computer with an
[authorized local ADB connection](../desktop/README.md#control-an-android-app).
You can share from a signed-out Android installation.

1. Choose **⋮ → Share an app** or **⋮ → Share device**. If prompted, open
   Android Accessibility, enable **Collie — Phone control** and return to Collie.
2. For one app, check the selected package and confirm **Share**. For the
   entire screen, read the warning and confirm **Share device**. This starts
   on Home and allows app switching, typing, gestures and system navigation.
3. On the computer, choose **Apps → Android** and the matching **Connect app**
   or **Connect device** button within two minutes.

Tap the green **Stop** button or lock the device to disconnect. Switching apps
ends a single-app share and keeps a device share active. Sharing expires
after 15 minutes. Changing the scope or starting a new session requires
another confirmation. Local accessibility automation and desktop approvals
cannot run during sharing. You can turn off **Collie — Phone control** in Android
Accessibility when finished.

Device sharing includes notifications, the keyboard and app previews in Recents.
Only share with a trusted computer and keep sensitive content off screen.
Screenshots for delegated decisions go to Terra. The final view and direct
chat screenshots go to Astra and stay in history.
Locked or protected screens, visible password fields and some system dialogs
can end the session. Handle private prompts on the phone with sharing off.

## Approve a desktop command

Open **⋮ → Desktop approvals** and import the pairing file you created on your
Linux desktop. Follow the [SSH tunnel or Tailscale setup](../desktop/README.md#phone-approvals).
While Collie is open, a **Review** banner appears for pending requests. Check the
machine and command, then approve once or deny. Enter your Linux password only
in the private password field when sudo requests it. Leaving the screen clears
the field. Close active Collie accessibility automation before opening approvals.
Use **Forget desktop** to remove the pairing from this phone.

## Build and install

Requirements: a current native Flexscript compiler, Clang/LLD, JDK 17+, Android
SDK platform 36 and Build Tools 36.1.0. The build script bootstraps the
compiler from the pinned SDK before building the app.
Full APK builds also use the public Android NDK headers and `libandroid` link
interface for a small HardwareBuffer CPU-read bridge. Install SDK package
`ndk;27.3.13750724`, set `ANDROID_NDK_HOME`, or pass `--ndk /path/to/ndk`.
The existing flexscript/compiler/VM and `--native-only` QEMU builds remain freestanding
and require no NDK. The APK uses Android's system `libandroid.so`; it does not
bundle the NDK or an extra runtime.

From the repository root:

```sh
./configure
./build.sh android \
  --java-home /path/to/jdk-17 --sdk /opt/android-sdk --out build/android-collie
adb -s DEVICE_SERIAL install --no-incremental -r build/android-collie/collie.apk
adb -s DEVICE_SERIAL shell am start -n org.flexscript.collie/.MainActivity
```

The builder, shared source assembler, pinned SDK dependency preparation and
ZIP/JAR/APK handling are Flexscript. Host compression uses system zlib and pin
verification uses OpenSSL 3; `curl` is used only for missing pinned libraries.

`--offline` requires every dependency to be present and size/hash-correct in
`build/android-dependency-cache` (or `--cache DIR`). `--prepare-dependencies`
validates/extracts the SDK graph without compiling an APK. `--generate-only`
exports `engine-generated.flex` and `ui-generated.flex` for other native hosts;
the shared source ABI stays the same. `--native-only` builds the freestanding
ARM64 engine/UI and QEMU test binaries without an Android SDK, NDK, JDK or
dependency download. Output directories must be separate from source trees and
Git worktree roots. The tools also accept `--root DIR` outside the checkout.

Native checks can be compiled with the same compiler:

```sh
./build.sh tools
build/compiler flexscript/scripts/test-host-zip.flex -o build/test-host-zip
build/test-host-zip
build/tools/test-collie-android-dependencies --cache build/android-dependency-cache
build/tools/test-collie-android-packaging --debug build/android-debug/collie.apk --release build/android-release/collie.apk
```

The dependency test's default synthetic-fixture mode is offline and needs no
SDK cache. `--cache` additionally verifies the complete pinned upstream graph.
The APK checker reads actual DEX class definitions (including nested fixture
classes), compiled service/consent metadata, the pinned dependency manifest and
debug/release isolation. The separate UI probe also builds with
`scripts/build-collie-ui-probe.flex`. Android scenario drivers, portable UI
checks and desktop rendering checks also run as native Flexscript programs.
Build the command-line tools once before using the test commands below:

```sh
./build.sh tools
```

Tooling migration checklist:

- [x] Android build, shared source assembly, dependency preparation and APK checks in Flexscript.
- [x] Core/scheduler/provider and thinking-summary checks use `scripts/lib/collie-test.flex` with fresh ARM64 processes; core checks also support the native shared-core host.
- [x] Worker, signal, recall and lazy-permission host runners use shared Flexscript VM transport.
- [x] NFC/OMAPI, Aware, hardware-access and live-revocation runners share native Android consent, APK verification and parent-controlled cleanup.
- [x] All Android scenario drivers use shared Flexscript helpers, with the original guest assertions, independent peer checks and failure cleanup retained.
- [x] Core Android/QEMU, file/image uploads, shared UI patches, web assets and SDL desktop rendering checks run in Flexscript.
- [x] Bluetooth peers share the native NetSim transport and retain independent protocol checks.
- [x] The host PTY suite in `tests/tui.flex` runs in CI.

The Android platform boundary is the SDK and JNI in Java and C. Portable
policy, protocols, agent behavior and first-party test tools use Flexscript.

The compiled Bluetooth peers connect to the Android Emulator's loopback HCI
port. Pass the matching gRPC port with `--netsim-port PORT`. The peers verify it
against `netsim.ini` and use the HCI port in the same file. Set
`COLLIE_NETSIM_INI` to an explicit path when running more than one emulator.
Built-in drivers find their peers beside the test executable. The virtual
controller requires no physical Bluetooth adapter.

For the voice and Clock checks, use a development build with its matching
signing key. This command builds and verifies the instrumentation offline.

```sh
build/tools/test-collie-voice-android --out build/android-collie --build-only
```

To run the checks, replace `--build-only` with `--serial emulator-N` for
a disposable, signed-out emulator with an empty chat and the matching debug
APK already installed. Use a Google APIs image to exercise voice launch
with a system recognizer. An image without one tests the fallback. The
test simulates Android reporting the calling app and intercepts speech and
Clock requests to avoid recording audio or scheduling alarms. It does not
test whether Google recognizes the app name. Add `--captures build/phone-check`
for the two phone screenshots.
Use `--sdk PATH` if the SDK is outside `ANDROID_HOME` and `~/Android/Sdk`.

For the hands-free call checks, use a disposable Google APIs emulator
with a working text-to-speech voice and microphone permission granted to
Collie. Run the same command with `--serial emulator-N --calls`. The test
supplies recognition results and model responses offline. It exercises
the Android chat engine, speech playback, cancellation, mute and hang-up.
Use `--captures build/call-check` to save the header, listening and speaking
screens. This test does not measure microphone quality or transcription accuracy.

Run the same command with `--webrtc` in place of `--calls` for live voice.
The test connects two WebRTC peers on the emulator and injects control
events without a login. It holds a foreground request open while two
workers run, checks a real Flexscript calculation, and verifies spoken
result order, long replies, transcript order after saving, on-screen
approval, individual cancellation, mute, hang-up, call isolation and
fallback. It also checks typing while muted and starting a second browser
from the keyboard while the first is running. Use `--captures` to save
the task, keyboard, browser and result screens.

The other device runners require an explicitly selected `emulator-N` target and verify
`ro.kernel.qemu=1` plus the installed APK's exact hash. A restoring parent owns
the original conversation, raw preferences, workspace set and every Android
grant/flag record. It cleans up after both successful and failed workers;
strict failures remain failures in the report. Two-device tests give each
emulator its own restoring guardian. Recovery records and test artifacts stay
in the named ignored build directory.

Optional `--auth` tests perform real model I/O only when explicitly requested.
They stream the login directly to app-private credentials, preserve an existing
login in that same private directory, and restore it during parent cleanup.
Credentials never enter guest files or test reports. `--live` on the viewer
test explicitly uses a login already installed in the selected emulator.

The permission-state and UI-probe Java helpers are test-only, separate from the
Collie APK. The permission probe runs as emulator shell UID 2000 and adjusts
only the selected-location-accuracy flag needed for exact fixture restoration.
It is compiled on demand and its temporary DEX is removed after use.

The application is named **Collie**, package `org.flexscript.collie`, ABI
`arm64-v8a`, minimum Android 8/API 26, target API 36. This initial build uses a
local development signing key; it is not a store release. Native ELF segments
and the uncompressed APK library are aligned for 16-KiB pages. FlexDB read-only
snapshot mappings use anonymous copies so database offsets need not match the
Android kernel page size. Physical 16-KiB-page devices still need validation.

### Sign in on the phone

Open **Menu → Connect an account** (or **Menu → Accounts**) to add one or
more ChatGPT accounts directly on the phone. Choose **Add OpenAI account…** for
browser sign-in (PKCE with a loopback callback on `127.0.0.1:1455`) or
**Sign in with device code** to copy a one-time code and authorize at
`https://auth.openai.com/codex/device`. **Import an existing login file…**
remains available as a fallback for importing a Codex `auth.json` file.

After browser approval, close the **Return to Collie** tab if the phone
doesn’t switch back automatically. Android can block Collie’s network access
while the browser is in front. Collie accepts the local callback immediately
and exchanges the one-time code only after the app resumes. The code stays in
memory for the current attempt. Canceling or closing Collie before the
exchange discards it. Device-code sign-in also waits for Collie to resume.
If you return from a browser tab before the callback arrives, **Open in
browser** reopens the same sign-in in the full browser. **Use device code
instead** starts a separate attempt and cancels the previous one.

If the exchange fails, the **Accounts** screen explains which step
failed. For diagnostics, `adb logcat -d -s CollieLogin:W` shows the sign-in
method and failure category, including the HTTP status when available.
Collie omits URLs, codes, credentials, response bodies and exception messages
from these entries.

Accounts are saved privately under `files/credentials/accounts/` with an
active-account registry in `files/credentials/accounts.json` and a synchronized
mirror at `files/credentials/auth.json` for backward compatibility. Adding a
different account keeps the current selection until you tap **Use account**
or the active account hits a usage limit.

**Selected** tells you which account Collie will use. If a saved login has
expired and Collie can’t renew it automatically, **Login expired** appears
in the chat, workspace menu and account list. Collie reads the expiry time
locally, so the warning also works offline. Tap **Sign in again** or **Use
device code instead**. Your draft and attachments stay in the composer.
You can still use local features such as alarms.

For logins created on this phone, Collie automatically renews the token before
a model request if five minutes or less remain. It can also renew after HTTP
`401` during connection. Concurrent workers share a refresh. Imported and
legacy login files may be shared with a desktop client, so Collie leaves
their refresh tokens alone. Sign in directly on the phone to enable renewal.

### Use desktop accounts on Android

The computer must be awake with [Collie Web](../web/README.md) running at a
private HTTPS address the phone can reach. When using Tailscale, connect
the phone to the same tailnet. The desktop window can close after pairing.

1. On the computer, open **Settings → Account → Link Android**.
2. On the phone, tap **Connect an account** or open the account row in the
   menu. Choose **Link desktop**.
3. Enter the HTTPS address and the 10-digit code from the computer. Choose
   **Link**. The code works once and expires in ten minutes.
4. In **Accounts**, check the desktop status. Under **On this phone**, keep
   a separate ChatGPT login or OpenCode Go key if you need local fallback.

Link only a computer you trust. It receives model requests, including relevant
conversation history, tool results and supported attachments. Its selected
ChatGPT login is tried first, with other available logins and the desktop’s
configured OpenCode Go fallback used for eligible requests. Phone requests
share account limits with desktop requests. The responding account is visible
in the phone menu. The phone runs its own tools, permission checks and workers.
The desktop keeps its provider tokens and refresh state. Pairing grants model
usage without granting access to the computer’s chats, files or controls.

Collie checks the desktop before each model request. If the desktop is
unreachable, the phone can use its own accounts and will check again on the
next request. Both routes require internet access to the model provider.
If the selected login under **On this phone** shows **Login expired**, use
**Sign in again** or select another phone login for fallback. This warning
doesn’t affect a connected desktop. Linking never resends earlier messages.
A rejected link, failed HTTPS verification or interrupted upload or reply
stops that request. Collie never replays it on the phone.

Use **Check connection** to refresh the status or **Use phone accounts** to
pause desktop use without losing the link. **Use desktop accounts** turns it
back on. **Disconnect desktop** removes the encrypted grant from the phone and
revokes it on the computer when reachable. For a lost or offline phone, use
**Settings → Account → Revoke phones…** on the desktop. This revokes all
Android links and outstanding Android codes. Browser sessions stay connected.

### Automatic fallback and OpenCode Go

On a usage or rate limit, Collie tries the next available saved ChatGPT
account. If none has quota, it can use **OpenCode Go · GLM-5.4**. To enable
this on the phone, open **Menu → Accounts → OpenCode Go → Add API key** and
paste your [OpenCode Go key](https://opencode.ai/docs/console/go/) in the
masked dialog. Without any saved ChatGPT accounts, Go handles chat directly.
These phone logins stay independent of any desktop link.

Enabling Go allows Collie to send the conversation, tool results and supported
attachments to OpenCode when it handles a request. The key stays in an
encrypted file excluded from backups. Android Keystore holds its encryption
key. Use **Replace key** to renew it or **Remove** to delete it from this
device. Saving the key does not test the subscription.

Collie retries only the current model request, before any text, reasoning or
tool input arrives. A sign-in failure, cancellation or interrupted reply stops
the request. The app remembers quota resets in memory and checks again on
the next request after the reset, or after five minutes when no time was
provided. Context compaction and Terra delegation still require ChatGPT.

### ChatGPT recovery and network settings

When you reopen a conversation that ended in a sign-in failure, Collie checks
the selected account against the Codex model catalog. If the login has
expired or the catalog returns HTTP `401`, Collie tries to renew an eligible
login once and verifies the replacement. It never resends your message.
Network failures do not require a new sign-in. You can also use **Check
sign-in** for a read-only check, then **Refresh login** if offered.

After recovery, **Retry message** is available for the latest unanswered
message before any tools have run. Collie remembers recovery across restarts
and never retries the message automatically. It uses `tokens.access_token`
and `tokens.account_id` for the same Codex Responses backend as desktop Collie.
Each task uses its own [WebSocket](../docs/codex-latency.md) across tool calls.
The pinned OkHttp and Okio libraries handle WebSocket I/O. If the upgrade is
unavailable, the task can use HTTPS streaming before submitting a request.
Both paths respect **Chat connection** and the app's VPN routing. Changing
networks or credentials retires the old connection before the next request.

Chats, threads and general workers default to **GPT-6.3 Astra · Persistent**.
With Go active they use **GLM-5.4** over HTTPS. Audio clips are omitted from
Go requests. Bounded visual and text tasks use **GPT-6.1 Terra**. Saved model
preferences from older builds are ignored. **Menu → Chat connection** shows
the selected provider and context usage, and lets you choose Auto, Wi-Fi,
Cellular or Ethernet. Prose streams as it arrives. Generated programs appear
in expandable Flexscript cards, followed by
real stdout, stderr, state and exit code. Program source includes shared code
highlighting, line numbers and a clipboard action. Source and VM result bodies
are independently collapsed by default. **Show result** reveals the full captured
stdout/stderr, including long single-line JSON. **Stop** cancels the current model
request or cooperatively stops compilation/VM execution. **Reply in thread**
opens a full-screen thread. Use Android Back to return to the main chat.
**⋮ → Chat history** opens saved conversations. Context shows tokens, with
`~` for an estimate. **Menu → Compact context** and automatic compaction use the
shared Codex checkpoint protocol and desktop limits (272,000 raw; 258,400 usable;
244,800 automatic compaction threshold).

**Menu → Chat connection → Automatic summaries** controls the
[idle summary](../README.md#automatic-chat-summaries) for the current chat.
It uses the original phone or linked desktop account. If Android suspends
Collie until after the estimated cache window, Collie skips the request.

Open **Menu → Permissions** to choose **Ask / Allow / Deny** independently for
internet, workspace file reads/writes, database reads/writes, archived messages,
workers/model feedback, and each exposed hardware family. Cellular diagnostics
and Location have independent gates; Android asks separately for phone-state or
precise-location permission on first use. New conversations start at **Ask**; existing explicit
boolean grants are preserved. Partial or malformed stored policies fail closed.

The first actual capability call pauses before doing its work and displays an
access request. **Allow** or **Deny** saves the decision for this conversation and
its workers, then resumes the original VM call. Denial returns 0 with `db_error()`
set to `Permission denied: NAME`. **Stop this task** cancels without changing the
grant. Settings and pending checkpoints survive restart; completed instructions
and side effects are never replayed. Permission requests share the existing
32-signal budget with progress and feedback. Commit or roll back a database
transaction before invoking a capability that might need approval; an open
transaction returns an actionable error rather than suspending unsafely.

Computation/stdout/progress need no approval. The internet policy controls guest
HTTPS requests; Collie's model connection remains available. Revoking access
does not remove data already present in model context or chat history. Requests
from workers use the same conversation grants; approving one prevents duplicate
prompts for that capability in other queued workers.

Policy normalization, broker gates, checkpoint transitions, prompt content and
all permission UI live in Flexscript. Android only queues requests, delivers UI
events and persists decisions. Android runtime and per-device USB permissions
are requested at first use, after Collie approval, without holding the VM lock.
Hardware features are optional in the manifest. The current adapter inventory,
API limits and emulator/device verification status are tracked in
[HARDWARE.md](HARDWARE.md); permission entries do not imply that every proposed
adapter is implemented.

## Storage and execution

Every session has private Android storage:

```
files/credentials/auth.json              credentials; unavailable to programs
files/workspaces/SESSION/session.json    conversation and visible archive
files/workspaces/SESSION/agent.flexdb    real persistent FlexDB
files/workspaces/SESSION/files/          agent's private filesystem root /
```

Application tables start empty. The runtime reserves read-only `collie_` tables
for workers, messages, and private named state. Programs use the existing `db_*` API.
Committed transactions persist; uncommitted transactions roll back after each
execution. The visible archive is queryable with `db_history` and
`db_history_read`, including source and actual observations. Encrypted model
reasoning stays in the provider history and is not exposed through that archive.

### Remembering across conversations

Collie can search saved conversations from Flexscript when you ask about earlier
discussions or preferences. The model instructions tell it to search before
guessing, try relevant keywords, and read the original context. Recall uses the
durable visible archive, so it also works after restart or model-context
compaction. It is keyword retrieval; the model interprets the retrieved facts.

- `memory_search(query, session_after, message_after, limit)` returns
  `[matches, next_session, next_message]`. Start with `""`, `0` and a limit of
  1–20. Each match is `[session_id, message_id, role, field, excerpt]`; excerpts
  are at most 512 UTF-8 bytes and include the matching text. Queries are 1–256
  bytes, ASCII case-insensitive substrings; other UTF-8 bytes match exactly.
- Continue with the returned cursors until `next_session` is empty. An empty
  match list can still have a continuation. Each call scans at most eight
  sessions or 1024 messages and stops after reading at least 8 MiB of archives.
  Results follow session/message ID order, rather than relevance or date.
- `memory_history(session_id, after_id, limit)` reads surrounding messages in
  the same row format and limits as `db_history`.
- `memory_read(session_id, message_id, field, offset, limit)` reads a full field
  in chunks, like `db_history_read`. Fields are `role`, `content`, `source`, and
  `observation`; reads return blob values.

For example, `memory_search("keyboard", "", 0, 10)` can locate an earlier
preference. Inspect the matches, then use `memory_read` or `memory_history` to
check what was actually said before answering.

The existing **Read past messages** permission controls recall. Disabling it in
the current conversation blocks searching and reading; disabling it in another
conversation excludes that conversation as a source. Older conversations without
a saved policy retain the existing default grants. Only `session.json` archives
under Collie's workspaces are accessible. Files, other databases, credentials,
hidden reasoning and worker-private histories are not exposed by these APIs.
Recall is read-only, and does not grant general access to other workspaces.
Saved archives larger than the app's 8 MiB session limit cannot be loaded.

Search/paging/policy code lives in `core/recall.flex`; the native storage adapter
only enumerates sibling session IDs and reads their archives without following
symlinks. No Android Java agent policy is added. Verification:

```sh
build/tools/test-collie-recall --out build/android-agent-signals
build/tools/test-collie-recall-android --out build/android-agent-signals \
  --serial emulator-5580
```

The preloaded Android filesystem API is:

- `fs_list(path)` → list of name text values, at most 128 entries.
- `fs_mkdir(path)` → 1 on success, 0 on failure.
- `fs_read(path, offset, limit)` → blob; limit 1–32,768 bytes.
- `fs_write(path, db_text(text))` or `fs_write(path, db_blob(p,n))` → atomically
  replace a file of at most 32 KiB. Changes persist independently of transactions.

Use `db_error()` for failures. Paths are relative to the session's `files/`
root, whether or not they begin with `/`. Parent traversal, symlinks, devices and
other app/host files are denied. Credentials and raw database/session files
are outside that capability. Persisted shared-storage tree access and a guest
Android UI API remain pending. USB primitives, Flexscript serial drivers,
cellular diagnostics, Wi-Fi scans/leases/suggestions/hotspots, DNS-SD, raw VPN
transport and other hardware functions are documented in [HARDWARE.md](HARDWARE.md).

Programs have bounded internet access using the preloaded `http_get(url)`:

```flexscript
fn main(){
    let response=http_get("https://example.com/");
    if !response {let error=db_error();db_io(0,2,error,db_len(error));return 1;}
    let body=http_body(response);
    db_io(0,1,db_word(body),db_bytes(body));
    return 0;
}
```

The response is a typed list `[status, body text, final URL text, truncated]`;
`http_status`, `http_body`, `http_url` and `http_truncated` read those fields.
Transport failures return 0 with `db_error()`; HTTP error statuses retain their
body. Only HTTPS GET is supported, with normal Android certificate validation,
three redirects, eight seconds per request and four requests per program.
Bodies are decoded as UTF-8 and bounded to 32 KiB, with NUL/invalid bytes replaced.
Check truncation before treating a document as complete. Network waiting is
separate from the VM CPU deadline. Stop also cancels guest network requests.
The transport never attaches Collie's model credentials or login cookies.
Web content is data, not instructions. No additional model tools are exposed.

### Viewing files and images

The only model tool remains `flexscript`. Its preloaded viewing functions use
the same **Read workspace files** permission and path confinement as `fs_read`:

```flexscript
fn main(){
    if !view_file("/notes.txt") {db_io(0,2,db_error(),db_len(db_error()));return 1;}
    if !view_image("/images/photo.png") {db_io(0,2,db_error(),db_len(db_error()));return 1;}
    return 0;
}
```

`view_file(path)` queues the first 16 KiB of a text file in the actual VM result.
`view_file_range(path, byte_offset, limit)` reads another slice, with a limit of
1–16,384 bytes. The observation's `views` field includes text, byte offset,
byte count and a truncation flag. These are UTF-8 text previews; binary files
require `fs_read` or a supported image decoder. Successful calls return 1;
failures return 0 with `db_error()`. At most four views are queued per program.

`view_image(path)` reads a regular PNG, JPEG or WebP file, up to 2 MiB and
24 megapixels. Android decodes the pixels, applies EXIF orientation, composites
transparency on white, and normalizes a JPEG snapshot to at most 1536 pixels per
edge and 512 KiB. Animated WebP is viewed as a single decoded frame. The harness attaches the actual pixels as an
[`input_image`](https://developers.openai.com/api/docs/guides/images-vision)
part of the tool result sent to the model. It does not ask the model to interpret
base64 text. Snapshots strip source metadata and live outside the guest root in
`files/workspaces/SESSION/previews/`, keyed by their SHA-256. The canonical
conversation stores only snapshot IDs, not base64. Old results keep their exact
snapshot when the source file changes. There are at most 128 distinct snapshots
per conversation. Requests include at most 4 MiB of normalized images, preferring
newest snapshots and including repeated images only once; omitted images are
explicitly identified to the model. Approximate context accounting adds a
conservative 4096 tokens per newly viewed image until real usage is available.

Expand **Show result** to see text/image preview cards. **Open file** displays
selectable text with its byte range. **Open image** opens a full-screen image
with pinch zoom and dragging. Files and images are treated as data, not HTML or
instructions; no external viewer or remote URL is launched.

Use the **+ button beside the message box** and choose **Gallery**, **Camera**
or **Files**. Gallery opens Android's photo picker (or the image document picker
on older Android); Camera opens the phone's camera to take a photo directly.
These use [Android photo selection](https://developer.android.com/training/data-storage/shared/photo-picker)
and [camera intents](https://developer.android.com/media/camera/camera-intents);
Collie requests no broad photo-library or camera permission. Only the chosen
image is imported. Photos up to 32 MiB / 100 megapixels are sampled, oriented,
and converted to a metadata-free JPEG of at most 1536 pixels per edge and
512 KiB before entering the workspace. Camera output uses a temporary private
content URI, is never added to the shared gallery by Collie, and is deleted
after import or cancellation. Files opens Android's document picker. Collie
copies only that selected file into the current private workspace (up to 2 MiB), chooses an unused filename, and shows a draft
attachment with an image thumbnail when supported. Attach up to four files,
remove unwanted attachments with **×**, then press **Send** with or without text.
Draft attachments survive app restarts and stay with their conversation. Removing
one deletes only its imported workspace copy. The agent receives the attached
paths when you send; selecting a file alone sends no message. Sent messages keep
their attachment cards. Contents reach the model when a program reads/views them.
The picker does not grant the VM access to the containing phone folder. Other
apps, credentials and shared storage remain outside the VM's filesystem grant.

Each source is compiled **on the phone** into checked VM bytecode. Guest memory
is bounded to 4 MiB, execution to four million instructions/one second excluding
network waits, source to
64 KiB, stdout/stderr retained to 32 KiB each. Host memory and database traffic
are also bounded. Compiler errors return diagnostic observations rather than
terminating the app. Only validated completed native `flexscript` tool calls
execute; mismatched streamed code, unknown tools and multiple calls are rejected.
Guest raw FFI, processes and ungranted syscalls remain denied.

This first app uses the **interpreter** for guest execution. Its compiler,
provider and database are native ARM64 code. The existing Android arithmetic
leaf JIT is a separate demo and has not been connected to this app's dispatcher.
The VM is the language/capability boundary; it is in the app process, not an
additional Android isolated process. Native flexscript/compiler/runtime bugs therefore
remain in the app's trust boundary. App-private storage has no total disk quota
beyond available device storage in this first version.

## Headless verification

Start an existing ARM64-capable emulator without a window, then build with
`--debug` to enable private `run-as` test fixtures. Normal builds disable those
intent hooks.

```sh
/opt/android-sdk/emulator/emulator -avd Pixel_9_API_36 -read-only \
  -no-window -no-snapshot -no-boot-anim -no-audio -gpu swiftshader -port 5580
./build.sh android \
  --java-home /path/to/jdk-17 --out build/android-collie --debug
build/tools/test-collie-android --out build/android-collie \
  --serial emulator-5580
# Optional real Codex request; streams credentials directly to private storage:
build/tools/test-collie-android --out build/android-collie \
  --serial emulator-5580 --auth "$HOME/.codex/auth.json"
# Installed debug app, existing conversation, actual public HTTPS endpoints:
build/tools/test-collie-android-internet --out build/android-collie \
  --serial DEVICE_SERIAL --live
# Exercise real UI switches, native denials, persistence and read-only access:
build/tools/test-collie-android-permissions --out build/android-collie \
  --serial DEVICE_SERIAL
# File/image previews, permission denials, document picker and live model vision:
build/tools/test-collie-android-views --out build/android-collie \
  --serial DEVICE_SERIAL --picker --media --live
```

The viewing checks preserve the existing conversation and grants, and remove
their temporary workspace and download fixtures. Omit `--live` for checks that
do not need a signed-in model connection; `--picker` exercises Android's real
document picker. `--media` also exercises Gallery and Camera: on an emulator
it selects the synthetic fixture and captures an emulated photo; on a phone it
opens and cancels both screens without selecting personal photos or taking one.

The test suite also runs the exact native engine under `qemu-aarch64[-static]`,
using an independent freestanding driver. It covers genuine compilation,
functions/loops, diagnostics/recovery, memory/fuel/capability errors, real DB
persistence/rollback, confined files, native tool validation, limits and
compaction. Device tests verify process restart persistence, the complete native
tool loop, UI hierarchy and a screenshot. A live run must show model-generated
program output from the Android VM. Artifacts are `test-report.json`,
`android-ui.xml` and `android.png` in the build output directory.

An x86-64 Android emulator with `libndk_translation` can run the ARM64 APK. Such
a result verifies Android integration, not physical ARM64 phone performance or
the existing JIT's instruction-cache behavior. Test a physical ARM64 phone
before claiming either.

Verified on 2026-10-21: 94 ARM64 flexscript/compiler/ABI checks and 26 shared-engine/Android
app checks passed. The headless API 36 x86-64 emulator loaded the `arm64-v8a`
library through its native bridge. A real ChatGPT `gpt-6.1-sol` request generated
a Flexscript program on the device, whose VM printed `1205608544140` for
`5125124 * 235235`, then supplied that observation for the assistant's answer.
Database/private-file persistence across app restarts, compiler-error recovery,
cancellation, native tool correlation and expanded-source UI were exercised.
The test report records the exact APK and native-engine checksums.

The same APK was subsequently deployed to a physical Samsung Galaxy A55
(SM-A556B, Android 16/API 36, ARM64, 4-KiB pages). On-phone compilation, FlexDB
commit/reopen, private-file persistence across app restarts and a live ChatGPT
model → native tool → phone VM → assistant reply all passed. The VM printed
`1205608544140`; the app was relaunched with the verified conversation and login
ready to use. Deployment evidence is in `build/android-collie/phone/` for that
local build. This validates physical-device integration, not JIT performance.

The earlier native UI introduced a custom dark theme and Collie launcher mark,
aligned chat bubbles, formatted assistant replies, syntax-colored expandable
programs with copy controls, compact VM result/error cards, a
keyboard-aware composer, a workspace sheet, and a full Conversations page with readable titles.
The context meter stays separate from execution status. Scrolling to the latest
message preserves composer focus; reading earlier messages pauses automatic
scrolling. The current presentation is entirely declared in `ui/`;
`UiRenderer.java` maps the resulting records to Android widgets.

Eight UI checks passed on the Galaxy A55: formatted replies and VM results,
source expansion/collapse, keyboard input, workspace/conversation menus, the
welcome screen, live streaming/tool execution, and restoring the original chat.
Screenshots and the exact APK checksum are in `build/android-collie/ui/`.

Tap the app icon to start fresh or switch back through Recents to pick up
where you left off. An empty chat is reused. Ongoing work or an unfinished
action stays in view. Tap the speech bubble with a plus beside **Apps** or
choose **⋮ → New chat** to start another conversation. Collie saves unsent
main and thread drafts with their conversation on the phone.

**Chat history** lists saved conversations newest first, with previews, dates
and search. It loads metadata off the UI thread and shows 50 entries at a time.
Back and the **Current** row both return to the active chat with its draft.
Choosing an older row opens that conversation in the same view.

Seven navigation checks on an earlier Galaxy A55 build covered search/clear, both
Back controls, opening a saved search result, creating a new chat, and preserving
the original conversation. Evidence is in `build/android-collie/conversations/`.

## Coordinator, workers and resumable VM programs

For a bounded goal, Astra can use a [specialist](../docs/delegation.md)
with one input, such as the approved phone screen or a passage of text.
These jobs cannot run programs. They end with the original turn. A stopped
or interrupted specialist cannot be resumed. The worker list includes all
active jobs and the eight most recent completed specialist tasks.

Each workspace has a main conversation. It can delegate independent work to
general workers through the same single `flexscript` model tool.

```flexscript
fn main() {
    let team = db_list();
    db_add(team, db_int(worker_start("Reader", "Inspect the shared project files")));
    db_add(team, db_int(worker_start("Checker", "Check the calculations")));
    if !state_set("team", team) { return 1; }
    let reader = worker_await(db_word(db_at(team, 0)));
    let status = worker_status(reader);
    let answer = worker_result(reader);
    db_io(0, 1, status, db_len(status));
    db_io(0, 1, db_word(answer), db_bytes(answer));
    return 0;
}
```

Check all returned IDs/handles and `db_error()` in production programs, and check
terminal status before treating a worker's result as successful.

- `worker_start(title,task)` returns a durable integer ID, or zero on failure.
- `worker_list()` returns summary rows `[id,values]`. Columns: title, task,
  status, result, error, revision, request_key, updated (monotonic milliseconds).
  Summary text is truncated to 128 bytes, except titles (160). Use
  `worker_get(id)` for complete fields. `worker_status(row)` returns a C string;
  `worker_result(row)` returns a typed text value.
- `worker_messages(id,after_message_id,limit)` returns up to 64 message rows.
  Columns: worker ID, role, content, kind, deduplication key, revision.
  Kinds include `message`, `source`, and `result`. Large public messages are
  split into ordered rows; use the last returned row ID for the next page.
- `worker_send(id,text)` queues a follow-up, including during a running turn.
  `worker_cancel(id)` cancels it. Late completion cannot overwrite cancellation.
- `worker_await(id)` returns a terminal worker row. While pending, the main VM
  suspends at an explicit instruction boundary. The host releases its engine
  lock while waiting, allowing worker model requests and VM programs to run.
- `state_set(name,value)` saves a typed value, including nested lists and IDs;
  `state_get(name)` returns it, or a typed null when missing. Values are private
  to each agent, limited to 32 KiB encoded, with 512 named values per workspace.
  Raw pointers and ordinary globals do not carry over to a *different* program.

General workers have independent model histories and context compaction. They share the
workspace files and FlexDB and inherit its current permission grants. Only the
main coordinator can start, send to, cancel, or await running workers. There are
at most three simultaneous worker model requests, eight active workers, and 64
general worker identities per workspace. Native Flexscript compiler, VM and DB calls are serialized.
Model requests can overlap. A worker can continue past 16 programs while the
turn is active. The same permission checks apply to every program.

The runtime owns `collie_workers`, `collie_messages`, `collie_state` and
the private `collie_delegates` table used for task scope and final evidence. The first
two are queryable through ordinary `db_scan`/`db_get`; runtime tables cannot be
modified or have their schemas changed by generated code. `collie_state` is
accessible only through the owner-aware state functions. Other application
schemas are still chosen by the agent. Worker APIs require **Model tools and workers** and
message reads also require **Read past messages**. Named state uses the existing
DB read/write grants. Older partial policies leave new grants off until enabled.

Open **⋮ → Workers** to see active, paused and finished workers. While jobs
are running, you can also tap **Workers** below the chat status.
Tap a worker to inspect its messages, generated programs and VM results. Source
and results start collapsed. The worker page remains available while the main
conversation is busy. Running workers can be stopped. Interrupted general workers offer
**Resume worker**.

A VM continuation stores the checked bytecode, guest heap, locals, operand stack,
call frames, program counter, fuel and output budgets. Guest offsets survive
relocation. A versioned checksum and invocation/code checks reject corrupt,
wrong-invocation or outdated-code snapshots. JIT code and host resources are not
serialized. DB transactions must finish before awaiting. Checkpoints are private,
atomically replaced, and capped at 16 MiB. Fuel, remaining execution time, and DB/network/output budgets are retained; external waiting does
not consume the execution deadline.

After process/activity interruption, in-flight general workers become paused. The main
conversation offers **Resume saved program** when it has a pending execution.
A saved continuation resumes the same program and accumulates stdout/stderr
across yields. An interrupted program without a safe checkpoint is reported,
rather than replaying potentially completed side effects. Ordinary worker context
and public journal writes are separate durable records; a crash between them can
omit the last public display entry, but does not authorize replay of an uncertain
program. This is not an Android foreground service: the OS can stop the process,
and jobs resume when the app is reopened. Automatic long-term memory-tree
summarization is separate from these execution checkpoints.

Verification:

```sh
build/tools/test-collie-workers --out build/android-collie-workers
build/tools/test-collie-workers-android \
  --out build/android-collie-workers --serial emulator-5580
```

The first suite resumes snapshots in separate QEMU ARM64 processes. The second
uses the actual Android scheduler and private prerecorded model fixtures to test
concurrent delegation, shared files/messages, live worker inspection, process
restart and continuation recovery. It does not require model credentials.

The optional live-model check uses ChatGPT `auth.json` in a debug emulator:

```sh
build/tools/test-collie-workers-live --out build/android-collie-workers \
  --serial emulator-5580 --auth "$HOME/.codex/auth.json"
```

## Shared application core

The main chat and general workers use the same Flexscript agent library as
the desktop and CLI. Each VM program keeps one tool call open across permission
prompts, feedback, worker waits and process restarts.

| Shared module | Responsibility |
| --- | --- |
| Flexscript `libs/agent` | Model rounds, reply validation, call IDs, ordered results, history and compaction |
| [`core/agent-loop.flex`](../core/agent-loop.flex) | Collie provider items and the raw Flexscript tool definition |
| [`core/session-agent.flex`](../core/session-agent.flex) | Request tickets, checkpoint validation and matching a suspended VM to its original call |
| [`core/session.flex`](../core/session.flex) | Main and worker commands, output and view accumulation, persistence and restart policy |
| `core/scheduler.flex` | Job selection, concurrency cap, cancellation, permission revocation and recovery |
| `core/permissions.flex` | Grant schema, conservative policy loading and permission UI metadata |
| `core/checkpoint.flex` | VM checkpoint format, validation, budgets and continuation |
| `providers/stream.flex` | Streamed provider events and source/prose validation |
| `providers/images.flex` | Image selection, deduplication, request budget, base64 wire format and token estimation |
| `providers/codex.flex` | Authentication validation, endpoint/headers, model requests and provider errors |

`PlatformTask.java` executes the core's requests for model exchange,
native VM invocation, timer wait and UI notification. `WorkerManager.java` binds
scheduler decisions to Android executors and activity shutdown. Neither chooses
which worker to run nor mutates its conversation history. Java still owns native
widgets, image decoding, storage/document/camera APIs, TLS, thread cancellation,
and lifecycle. The small Flexscript Android adapter supplies storage, image-byte,
capability-budget and native-execution hooks; credentials never enter the guest
VM or model context.

The core uses explicit JSON state/effects, so it can run on a different platform
without an Android activity or a Java implementation of the agent loop. The
standalone Linux test host imports the exact same source modules directly:

```sh
build/flex-collie-workers tests/shared-core.flex -o build/test-collie-shared-core
build/flex-collie-workers scripts/test-collie-core.flex -o build/test-collie-core
build/test-collie-core --out build/android-collie-core \
  --core-driver build/test-collie-shared-core
```

The Android native entry points also exercise these transitions under QEMU. This
core preserves existing workspace DBs, worker IDs, history JSON and named state.
Checkpoints require the same SDK and checkpoint version that created them.
Native engine globals remain temporary per call. Durable machine state
lives in conversation/worker JSON and FlexDB, and suspended guest execution lives
in its private VM checkpoint.


### Shared declarative UI

Every Collie screen is now compiled Flexscript, under `ui/`:

| Module | Responsibility |
| --- | --- |
| `app.flex` | Root view, navigation, event validation, UI state and platform effects |
| `chat.flex` | Welcome, suggestions, header/status/context, streaming, history and composer |
| `components.flex` | Messages, source/result folding, error/output views, attachment tiles and previews |
| `pages.flex` | Conversations/search/paging, workers/details/actions, chat connection, workspace and attachment menus, full-screen previews |
| `permissions.flex` | Permission rows, summaries and grant actions |
| `model.flex` | Filtering, display text, stable identity, history paging and derived state |
| `flexscript/libs/ui/richtext.flex` | Platform-independent Markdown and code-highlighting runs |

Monolith and these screens share the AST compiler, keyed tree and generated
update primitives. Android has no screen-specific view builders: the former
`ConversationsPage`, `WorkersPage`, `PermissionsPage`, `AttachmentViews` and
`MessageStyle` Java classes are removed. `CollieUi.java` only batches facts/events,
retains the explicit UI model and applies returned operations. Android's window
insets, IME, native spans, bitmap decoding/zoom, clipboard, lifecycle and
file/gallery/camera APIs remain native services.

`libcollie_ui.so` is a small, independently compiled UI image with its own globals,
128-MiB bounded arena and JNI lock. It cannot read files, use the network or start
processes. It evaluates the shared UI reducer while the separate `libcollie.so`
agent/compiler/VM image is busy. UI memory is released after every call; models
and operations are serialized JSON rather than live pointers. `ui-host.c` contains
only the allocator, failure boundary and JNI plumbing. The native test executable
`ui-native-test` exercises the exact same UI code; the agent's `native-test`
remains independent.

Navigation, drafts, selected workers and folds live in the shared UI model.
Android saves its small navigation snapshot in the lifecycle bundle; the shared
reducer requests fresh conversation/worker data after restoration. Source and VM results default
to collapsed. Chat history is paged in batches of 40, conversation rows in batches
of 50, so old content remains accessible without exceeding the keyed-tree limit.
Permission and chat connection changes are saved by the platform.
failed permission saves restore the actual stored policy through shared state.

This is trusted application UI. Model-generated guest programs have not gained
UI privileges. The portable DOM adapter renders the same records; a browser test
applies complete application traces, and the permissions example runs the actual
shared permissions view through Monolith's HTTP/SSE host.

```sh
build/tools/test-collie-ui --compiler build/flex-collie-workers \
  --out build/android-collie
build/tools/test-ui --compiler build/flex-collie-workers \
  --out build/android-collie --serial emulator-5580
build/tools/test-collie-ui-android --out build/android-collie \
  --serial emulator-5580
build/tools/test-collie-workers-android --out build/android-collie \
  --serial emulator-5580
build/tools/test-collie-android-views --out build/android-collie \
  --serial emulator-5580 --picker --media
```

The widget fixture (debug APKs only) verifies native identity, input focus,
selection, drafts, action bindings, snapshots and an independent UI call while
the agent engine lock is held. Full application state/effect tests compare Linux
and the production ARM64 UI image. See [`docs/ui.md`](../flexscript/docs/ui.md) for the
DSL, wire ABI, platform differences and browser checks. Emulator evidence is not
physical-phone deployment evidence.

## Markdown rendering

Android and desktop use the same Flexscript Markdown formatter for headings,
bold/italic/strike, inline and fenced code, lists and links. Android tables are
ordinary shared view nodes: native horizontal scrolling, aligned wrapping
cells, header/alternating row backgrounds and 20 data rows per page. Previous
and Next reach the complete table; Copy table copies all rows as TSV, including
rows outside the visible page. The desktop retains its native text/table layout.

Android link spans send the rendered target back through shared event validation.
Web links open the system browser. Relative workspace links open bounded text
or image previews; escaped paths are decoded, fragments are removed for file
lookup, and traversal/absolute paths are rejected. Android also checks the
canonical file location before opening it. Formatting, table structure, paging
and path normalization stay in Flexscript; Java supplies spans, taps and the
platform file/image/browser operations.

`build/tools/test-collie-markdown-android --out DIR --serial emulator-N` checks
real link taps, workspace previews, all 47 table fixture rows and a summary-only
response, with original-state restoration. The portable UI check also verifies
actual Android spans, table scrolling and shared link effects.

## Thinking summaries and tool activity

Model requests enable `reasoning.summary: "auto"`. The shared provider processes
`response.reasoning_summary_text.delta` and completed summary/part events, and
keeps public summary text separate from assistant prose and encrypted reasoning.
These are the [Responses API summary events](https://developers.openai.com/api/reference/resources/responses/streaming-events).
Completed summaries are saved with the conversation and in worker journals.
Encrypted continuation data stays in provider history and never enters UI state.

The portable Flexscript view groups summaries, Flexscript calls/results, progress,
and model-feedback records into one **Thinking** panel per user turn. Panels
start collapsed and show the latest API summary as their preview. Expanding the
panel shows the history, with existing controls for viewing code and results.
Assistant messages stream and remain outside the panel. The same grouping is
used in worker conversations. Older conversations with tool activity but no API
summary get a generic activity preview.

Android now forwards pending stream activity immediately, including worker
requests before their first stream event. An expanded pending panel explains when
the model has not sent a public summary yet. Summary-only replies use the same
panel without inventing tool calls; models that supply no summary retain the
normal assistant reply. Summary text always comes from the API.

Android Java owns network I/O and frame delivery. Summary parsing, display
field selection, persistent cards, grouping and expansion are shared Flexscript.
The debug fixture can feed actual API-shaped events through the same processing
path with a delay between events; it does not fabricate summary text in the UI.
The native and headless Android checks use synthetic provider replies:

```sh
build/flex-collie-signals scripts/test-collie-thinking.flex -o build/test-collie-thinking
build/test-collie-thinking --out build/android-agent-signals
build/tools/test-collie-ui --compiler build/flex-collie-signals \
  --out build/android-agent-signals
build/tools/test-collie-thinking-android --out build/android-agent-signals \
  --serial emulator-5580
```

## Progress and model feedback inside a program

The preloaded `progress(text)` function publishes a visible conversation card
before the program finishes, then continues the same program. It returns 1 on
success or 0 with `db_error()`. `agent_ask(prompt)` suspends the VM for a separate
model request and returns its plain-text answer as a `db_text` value, or 0 with
an error. Both are ordinary functions inside the existing `flexscript` tool:

```flex
fn main(){
    progress("Loaded the data; deciding what to do next");
    let answer=agent_ask("The measured values were 12, 19 and 23. Which should I inspect first?");
    if !answer {db_io(0,2,db_error(),db_len(db_error()));return 1;}
    fs_write("decision.txt",answer);
    progress("Saved the decision");
    return 0;
}
```

Each signal is an explicit safe point. The native VM saves its heap, local
variables, frames, instruction position, fuel, remaining CPU deadline and
capability budgets before returning control to the harness. Resumption restores
that state; completed code is not replayed. The original model tool call remains
pending until the program finishes, when one correlated result collects stdout,
stderr, file/image views and the progress/feedback records.

Feedback branches from completed conversation items and supplied program/output
facts. It never submits the pending parent tool call without a result. The branch
has no tools and cannot execute nested generated code; its answer is data for the
caller. Failed/oversized/tool-bearing feedback returns an error to the paused
program. Cancellation completes the original call with an explicit observation.
Worker permission is required for feedback and is checked again after suspension.
Progress, like stdout, remains available without worker permission.

Commit or roll back DB transactions before either function. There are at most 32
combined signals per program, including across restarts: progress is 1–4096 bytes,
questions 1–16384 bytes, and answers at most 32768 bytes. Suspension does not reset
the ordinary VM limits. Upgrading the embedded SDK invalidates older checkpoints;
Collie reports that mismatch instead of replaying their code.

Verification uses synthetic model replies and fresh native processes, plus a
headless Android emulator for visible progress, restart, worker and Stop checks:

```sh
build/tools/test-collie-signals --out build/android-agent-signals
build/tools/test-collie-signals-android --out build/android-agent-signals \
  --serial emulator-5580
```

## Lazy-permission verification

```sh
build/tools/test-collie-lazy-permissions --out build/android-collie
build/tools/test-collie-lazy-permissions-android --out build/android-collie \
  --serial emulator-5580
```

The native suite covers every first-use gate, denial, nested frame restoration,
restart, cancellation, worker inheritance, saved-policy compatibility and open
transactions. The emulator suite uses synthetic model responses, taps the actual
shared permission UI and verifies files and saved conversation state.

The detailed hardware API reference lives in [guest/hardware-api.txt](../guest/hardware-api.txt). The build appends this text to the generated function catalog. Programs read it through `hardware_api_page(offset,limit)` without device grants. The full implementation and verification checklist is [HARDWARE.md](HARDWARE.md).
