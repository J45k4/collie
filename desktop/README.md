# Collie on Linux desktop

The native Wayland window runs a desktop layout with shared message views, pages, event reducer, provider
protocol, conversation machine, worker scheduler, permission gates, checked VM,
FlexDB and resumable VM checkpoints as the Android application. It starts from
`83e8b37` on `codex/collie-hardware-adapters`; the older `codex/collie-android`
branch is also included in this history.

On a Wayland session Collie selects its Flexscript Wayland/EGL/OpenGL renderer
and direct Fontconfig/FreeType/HarfBuzz text adapters. This path loads neither
SDL nor SDL_ttf. The initial target is Linux x86-64 with one application window.
X11 sessions continue through the retained SDL backend. Other GUI/OpenGL
applications keep their existing backend selection.

Use `FLEX_GUI_BACKEND=sdl2 ./build/collie-desktop/collie` for the compatibility
backend, or `FLEX_GUI_BACKEND=wayland` to require native Wayland explicitly.
An explicit `SDL_VIDEODRIVER`/`SDL_VIDEO_DRIVER` also selects compatibility unless
`FLEX_GUI_BACKEND` overrides it. A native initialization error is reported; it
never silently changes rendering backend. See
[the correctness acceptance report](../flexscript/docs/sdl-migration-correctness-2026-10-27.md)
for validation and platform limits.

Build in this worktree using a full Flexscript compiler:

```sh
flexscript flexscript/compiler/main.flex -o build/flex-collie-desktop
build/flex-collie-desktop desktop/build.flex -o build/build-collie-desktop
build/build-collie-desktop --compiler build/flex-collie-desktop
build/collie-desktop/collie
```

The first command builds this branch's compiler because the desktop engine uses
its native six-word C callback adapter. The engine currently uses the direct
native pipeline; the GUI uses the normal native IR pipeline. No QEMU, Android
SDK, JVM, browser, Python code generator for UI syntax, or installed-compiler
replacement is involved. The Flexscript build driver links the same shared
Android engine and bounded broker; its native syscall ABI, native callbacks, platform services
and application bootstrap change. Android sources are not modified by building.

Collie uses Flexscript for the app, container launcher, build drivers and tests.
Build the test executables from the repository root with `./build.sh tools`. Native Wayland dependencies are
libwayland-client/libwayland-egl/libwayland-cursor, EGL/OpenGL 3.3, xkbcommon,
Fontconfig, FreeType and HarfBuzz, plus system sans/monospace fonts. SDL2 2.26+
and SDL2_ttf are needed only for compatibility. Both paths use libpng16,
libturbojpeg, libwebp (libwebpdemux for animated WebP) and OpenSSL 3
libssl/libcrypto. A C compiler and OpenSSL development headers build the native
adapters, including the unprivileged sudo broker and askpass helper.
Install `zenity` or `kdialog` for file selection. `ffmpeg` enables one-shot Linux
V4L2 camera attachments; camera access remains subject to actual OS/device
permissions. Missing dialogs, cameras and platform adapters return actionable
errors. Camera capture happens only after selecting Camera; opening Collie does
not open a camera or make a model request.

By default the app reads the existing `$CODEX_HOME/auth.json` (or
`~/.codex/auth.json`) and stores its own conversations under
`$XDG_DATA_HOME/collie` (or `~/.local/share/collie`). Connect ChatGPT can import a
Codex `auth.json` through a file chooser, keeping an app-private copy. Model
credentials are never passed to guest HTTPS or hardware operations. Model TLS
uses the shared provider's exact endpoint and headers, rejects redirects, and
feeds all stream events back through the shared provider validator.

```sh
build/collie-desktop/collie --data /path/to/private/collie --auth /path/to/auth.json
```

The default view shows the main conversation. **Reply in thread** opens the
selected message and its replies on the right, or full screen in a narrow pane.
Use **Threads** to find recent replies. Escape or **×** returns to the main chat
and restores its draft.

Open the workspace with **☰** or **Ctrl+B**. The sidebar contains **Threads**,
**Files**, and **Git**. Pick a message under **Threads** to read its replies.
Choose **Main chat** to return to the conversation. File panels keep their
positions when you return to chat. Open a shell from **Apps → Terminal**.

Use **Settings → Model & context → Chat history** or **Ctrl+K** to find
older conversations in the project. Choosing one replaces the displayed
conversation. Collie keeps each session's messages, thread drafts and
permissions separate. On upgrade, a layout with several chat tabs reopens
only the active chat. Other session files stay on disk.

Run `./configure` from the repository root to verify the Flexscript SDK.
The repository-level `./build.sh desktop` builds this target.
Legacy compiler paths in the detailed examples can be replaced with `build/compiler`.

## Script timing

On Linux, open **Settings → Model & context → Script timing** or choose
**Timing** on a running or paused script. **Per script** lets Astra choose
the interval and action for each Flexscript call. Without a declaration the
script pauses after 30 seconds.

Choose **Pause**, **Stop** or **Ask Astra** to override script declarations
in this chat. Enter a whole number of milliseconds or seconds, such as
`750ms` or `5s`, and choose **Apply**. The range is 250 ms to 5 minutes.
The override persists when you reopen the chat. Choose **Per script** to
clear it. Changes during execution take effect at the next checkpoint.

- **Pause** saves the program and shows the latest output. Choose **Resume**
  to continue with a fresh interval or **Stop** to discard the saved program.
  Collie saves the program's memory across restarts. A live connection to a
  device or socket may need to be reopened after a restart.
- **Stop** ends the script and the current reply. Earlier effects remain.
- **Ask Astra** uses one additional model request at each interval. Astra
  receives the program, its bounded output and progress, and conversation
  context. The review has no tools and can only continue, pause or stop.
  It requires **Model tools and workers** access. Missing access, an
  unavailable model or an unclear reply leaves the script paused. After
  eight automatic reviews, the next interval needs a manual resume.

The clock counts running time, including device waits. Waiting for permission
or a model reply does not count. A device operation or transaction can finish
before a pause or stop takes effect. The 40-second watchdog still applies to
each engine call. Collie saves checkpoints at safe points about every 10 seconds
during longer intervals, without asking the model for another turn. VM memory,
fuel, CPU and permission limits still apply. This setting covers main scripts
in desktop chats and message threads. Workers keep their existing limits.

See the [Flexscript timing syntax](../guest/README.md#script-timing-on-linux).

## Apps and clocks

Open **Apps** in the main chat to find **Alarms & Timers**, **Focus Timer**,
**Quick Notes** and **Tally Counters**. Apps open to the right of the chat
or fill the conversation area in a narrow window. Closing an app returns to
your draft. Notes, counters and clocks are local to the desktop data folder.

Send a complete English request in the main chat to start a clock immediately.
For example, try **Set a timer for five minutes and ten seconds**, **Wake me
at 7:30 AM**, `/timer 90s` or `/alarm 07:30`. A bare hour like **seven**
needs AM or PM. Use local time for alarms and a duration between one second
and 24 hours for timers. You can also enter **07:30** or **15 minutes** in
**Apps → Alarms & Timers**. Use **All clocks** to cancel an alert or dismiss
one that has fired. Closing its chat card leaves the clock running.

Keep Collie running and the computer awake for timely alerts. Collie saves
deadlines and shows overdue clocks after a restart. It uses the desktop
notification service and the system sound theme when available.

**Start a 25-minute focus session** or `/focus 25` opens an inline countdown.
Expand it to see the dial, switch to a break or unpin it. Use a regular timer
when you want an alert.

## Administrator commands

Ask Collie in a desktop chat to do something that needs sudo. The proposal shows
the Linux account and host, the reason and the exact list of arguments. Review
every argument, especially shell scripts and paths that could change before a
command starts. **Approve once** authorizes just this invocation. **Deny** or
Escape declines it. Every proposal needs a new decision, including identical
commands and commands covered by a passwordless sudo rule. Auto-review cannot
approve one.

If sudo asks for a password, enter it in **Administrator approval** on the
device where you approved. Never put it in a message, script or command argument.
Collie passes it to sudo through a private askpass channel. The command itself
has no interactive input. Its output can contain private information and is
shared with the model and saved in the desktop chat.

The [desktop guest API](../guest/README.md#administrator-commands-on-linux)
accepts any absolute executable path with literal arguments. Collie starts
`/usr/bin/sudo -k -A -u root --` with that argument list, an explicit environment
and working directory `/`. System sudo rules still apply. The adapter needs
Linux procfs, locked memory, and the matching `admin.so` and `collie-askpass`
from the desktop package. Keep the installation outside writable agent projects.
Restart Collie after upgrading either file.

Only one proposal can be pending. Review expires after five minutes. A password
challenge expires after 110 seconds and accepts one response of up to 255 UTF-8 bytes. A second factor,
an interactive terminal or a password retry requires handling outside this flow.
The execution timeout is two minutes. Cancelling a running process cannot undo
changes. Check the machine before retrying an interrupted operation. Resuming a
saved program never repeats an unresolved administrator command automatically.

## Container desktop

In the Linux main chat, open **Apps → Container desktop → Start desktop**.
Then send a message such as “Open Firefox in this container and play Noisestorm’s
Crab Rave on YouTube. Stay signed out and decline optional cookies.” The button
**Draft a YouTube request** puts an editable example in an empty composer.

- **Sound** plays the container’s own audio. Playback starts muted.
- **Take control** cancels the current turn and blocks model input and screenshots.
  Click the preview to use your mouse and keyboard. Typing supports printable
  ASCII, common shortcuts and navigation keys. There is no host clipboard bridge.
- **Give to Collie** returns control. Send a new message to continue.
- **Stop**, closing the panel, leaving the chat or quitting Collie deletes the
  container. Each session lasts up to one hour. Screenshots requested by the
  model are sent with the next turn and remain in chat history. Avoid sensitive data.

Each start creates a rootless Podman container with its own X11 display, Firefox
profile and virtual audio output. There is no host display socket, home directory
mount or published control port. The browser has network access through pasta.
The model uses [Flexscript desktop controls](../guest/README.md#container-desktop-on-linux).
The Linux host requires Podman with crun and pasta, plus `pacat` for sound.
The packaged `container-device` and `container-start` run inside the image.
Rebuild the local image once when upgrading from `:1`. The current launcher
uses JWM and requires the `:2` image. Collie only runs a locally built image.

```sh
podman build -t localhost/collie-youtube-demo:2 -f examples/linux-desktop/Containerfile examples/linux-desktop
```

For an offline check with a temporary chat, run
`build/tools/test-collie-container --audio`. It uses a local Firefox page
and a second isolated audio sink. No account or physical audio device is needed.

## Live streams

The optional `collie-stream` worker publishes or receives WebRTC video and audio.
[Set up Streams](../docs/streams.md) to watch a window, monitor, webcam or RTSP
camera in the chat's side panel. Capture starts only for subscribed tracks.
The worker uses a bounded anonymous frame buffer. Playback alone sends no media
to the model. **Attach 5s** saves an explicit sample in the current workspace
and puts it in the composer. Open it to review the sampled frames or listen
locally. You can also use **+ → Files** for an existing recording. See
[media sharing and limits](../docs/streams.md#ask-collie-about-a-clip) and the
[restricted Linux desktop demo](../examples/linux-desktop/README.md).

## Phone approvals

Phone access is optional and disabled by default. Keep the Linux desktop app
running on the computer that will execute commands. Use the same Collie version
on Android. The phone can inspect and answer a pending approval. This connection
does not provide remote chat or a shell.

1. On the computer, choose a **new private directory outside the workspace**.
   The packaged `collie-pair` tool uses the OpenSSL command-line tools. Run one
   of the following options as your regular Linux user.

   **SSH tunnel** — create a loopback profile and forward port 48743 in your
   existing SSH client on the phone.

   ```sh
   build/collie-desktop/collie-pair "$HOME/.collie-approvals"
   ```

   For an SSH client with a command line, run this on the phone and keep it open.

   ```sh
   ssh -N -L 127.0.0.1:48743:127.0.0.1:48743 user@desktop
   ```

   **Tailscale** — connect both devices to your tailnet. Use the desktop's
   Tailscale IPv4 address on `tailscale0` and allow only the intended phone
   to reach this port in your tailnet policy.

   ```sh
   build/collie-desktop/collie-pair "$HOME/.collie-approvals" "$(tailscale ip -4)"
   ```

2. Start the desktop with this profile. If another Collie instance already has
   the same data directory open, close it first.

   ```sh
   build/collie-desktop/collie --approvals "$HOME/.collie-approvals"
   ```

3. Transfer **only** `$HOME/.collie-approvals/phone.collie` privately to your
   phone. In Android Collie, open **⋮ → Desktop approvals → Choose pairing file**.
   Import only a file you created on the intended desktop. Delete the transfer
   copies on both devices after import. Keep the desktop profile and its other
   files private. Anyone holding a copy of the pairing file can decide requests
   while this profile is enabled.

4. With Collie open on the phone, tap the **Review** banner when it appears or
   open **Desktop approvals** directly. Check the machine, reason and arguments
   before approving. You can return to chat while waiting for the next request.
   There are no background notifications.

The pairing file contains the endpoint, the desktop certificate fingerprint and
a random client key. The Android app checks the pinned TLS certificate before
sending the key or a password. It encrypts the saved pairing with Android
Keystore. The sudo password is separate from the pairing and is never saved.

If the phone is lost or the pairing file is exposed, close the desktop and
restart it without `--approvals` to revoke access. To re-enable access, make
a fresh profile in another directory and import it on the trusted phone.
**Forget desktop** deletes the local phone pairing only. Repeat pairing after
the one-year certificate expires.

## Dockable workspace

Chat, file editors and Git diffs share a workspace with tabs and nested
horizontal and vertical splits. Drag a tab onto the centre of another panel
to join its tab group or onto an edge to create a split. The highlighted
drop region previews the result. Drag a divider to resize either direction. A
wider grab area, a highlighted divider and a resize cursor help you find it.
Click a divider and use the arrow keys for smaller adjustments. The **⋯** menu offers Move left/right/above/below, Join another
tab group, and Reset layout. Moving a panel preserves its buffer. Reset layout
joins the existing panels without discarding their data.

**Files** browses the selected project folder, expands directories, and opens
UTF-8 files up to 256 KiB. Editors have line numbers, syntax colours, indentation,
undo/redo, and find. Ctrl+S saves, Ctrl+F opens find, Ctrl+Z undoes, and Ctrl+Y or
Ctrl+Shift+Z redoes. Tab inserts four spaces; Enter retains indentation. Dirty
tabs show a dot. Closing a dirty file offers Save and close, Discard changes, or
Keep editing. Save checks for external changes before replacing the file and
preserves its executable permissions. A failed save keeps the buffer open.

**Git** shows the current branch and staged, unstaged and untracked changes.
Choosing a change opens a read-only diff tab. Refresh reloads the file tree and
Git status. These controls do not stage, commit or push changes.

For the previous multi-chat workspace, launch with `--multi-chat`. In that
mode, the **Chats** sidebar groups conversations by project or lists them by
recent activity. Selecting one opens or focuses its panel. **Ctrl+N** opens
another chat. Up to eight chat panels can run independently. Closing one
lets its response finish in the background.

The desktop layout, open files, unsaved contents, and bounded editor history are
saved in `DATA/workspaces/desktop.json`. The first run imports the previous
project/personal layout while keeping its original file. Each conversation saves
its own draft and history in its session directory. Files retain their original
folder when another chat becomes active. The workspace supports up to 24 panels
and six split levels.

Below 680 pixels of workspace width, the saved splits are displayed as a single
tab group. Expanding the window restores the splits. Narrow windows expose Files
and Git through the workspace toolbar and a dismissible sidebar drawer.

## Terminal app

Open **Apps → Terminal** or press **Ctrl+J**. The app appears beside the
workspace, or fills a narrow window. It opens a local shell in the selected
project folder using `$SHELL` (falling back to `/bin/sh`) and a Linux PTY.
For a separate Linux desktop with its own browser, use **Apps → Container
desktop**.

Choose **+ New** to start another shell. Use the shell selector to switch
between up to eight sessions. **×** or **Ctrl+J** hides the app and keeps
your jobs running. Reopening it brings back a shell for the current project.
To stop a shell and its jobs, choose **End shell** and confirm. Use **Close**
to dismiss a shell that already exited.

Quitting Collie ends these sessions. Shells and their output stay out of chat
history and saved layouts. When Collie opens an older layout it removes the
old terminal tabs and keeps your file edits and chat panels.

The terminal supports colours, cursor movement, scrollback, alternate-screen
applications, Unicode, paste, resize, and Ctrl+C to interrupt foreground jobs.
It implements a subset of the xterm control sequences.

Run the native workspace integration checks headlessly after building:

```sh
build/tools/test-collie-workspace --out build/collie-desktop
build/tools/test-collie-docking --out build/collie-desktop
build/tools/test-collie-multichat --out build/collie-desktop
# Use the same checks on an explicitly selected private headless Wayland display:
# build/tools/test-collie-multichat --wayland-session PATH/TO/session.json
```

The checks replay normalized GUI pointer/key/text events, project file writes,
restart recovery, Git status/diffs, and PTY shell input, hiding, colour and
foreground interruption without opening desktop windows or requesting a model.
The docking checks compare live native widgets with a fresh declarative tree
after repeated edge moves, joins, nested splits and reset, including promotion
of an existing panel out of a removed outer split.

Select **Personal** or the project name at the bottom of **Threads** to
choose a project. **Choose folder…** adds a project named after the folder.
Choosing an existing project opens its latest conversation. Each project
keeps its own files and history.

The gear opens a dedicated **Settings** page with **Model & context**,
**Permissions**, and **Account** navigation. Wide windows use a navigation
column; narrow windows use tabs. Workspace permissions apply to the current
conversation and its workers. **Model & context** shows the fixed model and
lets you compact the conversation. Login import leaves the Account section open. Back or Escape returns
to the conversation with its draft intact. The sidebar footer contains Workers
and the settings gear.

If ChatGPT rejects a login, choose **Sign in again** in the notice or under
the failed message. Finish sign-in in your browser. Refreshing the selected
account returns you to the same chat or thread and preserves your draft.
Choose **Retry message** to request the missing reply. This action is available
only for the last message when no tools or partial replies intervened.

Account lists saved OpenAI logins by name, email and plan when available. Choose
**Add OpenAI account…** to start browser sign-in through the installed Codex CLI.
**Sign in with device code** is available when a browser callback is inconvenient;
Collie shows the one-time code and opens the verification page. You can reopen or
copy the sign-in link, switch methods, or cancel. The login runs asynchronously
and adding keeps the current selection. **Use account** selects a saved login for subsequent messages,
image generation, feedback and workers across conversations. The choice survives
restart. Stop active replies and workers before adding or switching accounts.
**Import an existing login file…** remains a secondary option. Signing in or
importing the same account updates its login instead of creating a duplicate.

Each login attempt uses its own private Codex home under `account-logins/`, with
file-backed credentials, and the structured `account/login/start`,
`account/login/completed` and `account/login/cancel` protocol. It never signs out
the user's normal Codex CLI. Cancel and app shutdown stop the login process and
remove unfinished credentials. A completed login keeps its private home as the
saved account's credential source. An occupied browser callback port is left
alone; use device code or finish that other login first.

This adapter was checked against the installed Codex CLI 0.164.0 source,
commit `6aaac694803004a63c6f393d153c96d22521a6b9`:
[CLI login methods](https://github.com/openai/codex/blob/6aaac694803004a63c6f393d153c96d22521a6b9/codex-rs/cli/src/main.rs),
[managed login protocol](https://github.com/openai/codex/blob/6aaac694803004a63c6f393d153c96d22521a6b9/codex-rs/app-server/src/request_processors/account_processor.rs),
and [official authentication documentation](https://learn.chatgpt.com/docs/auth).
The CLI also supports API keys and enterprise access tokens; Collie's current
Codex transport uses the browser and device-code ChatGPT login methods.

Collie checks `~/.codex/auth.json` at startup, when you open Account and
before model requests. If `CODEX_HOME` is set, it checks that directory
instead. With no saved accounts, the first available Codex login becomes
the selected account. If you have already signed in through Collie, a newer
Codex login for the same user and account can refresh the saved credentials.
Expired files and other identities cannot replace a working login. After a
refresh, choose **Retry message** to resend an eligible failed message.
Collie does not resend it automatically.

Collie leaves the original files unchanged and stores private copies with mode
0600 under `accounts/` in its data folder. `accounts.json` stores the registry
and selection. An explicit `--auth` selects the supplied login and disables
automatic Codex discovery for that run.

Opening Account refreshes display details. Credentials stay in the host, and
account metadata stays out of saved conversation history and guest inputs.
Fixture runs do not read the host's identity unless an auth file is explicitly
supplied.

Project chats share the chosen host folder through `fs_*`, file previews, links
and attachments. The model receives the real folder path for explaining where
files were created. File grants still apply per conversation, and workers use
the same project folder. Chat history, drafts, images, credentials and each
conversation's `agent.flexdb` remain in Collie's data directory; `projects.json`
stores the folder registry and `session.json` stores the project ID. A missing
project folder does not redirect file operations into a private workspace.

The launcher preserves explicit display/backend settings. When both DISPLAY and
WAYLAND_DISPLAY are missing, it can discover one owned Wayland socket in the
user's runtime directory. It does not guess between multiple sessions, change
desktop configuration, or attach headless runs to the desktop. To inspect video
initialization without creating a window, run
`build/collie-desktop/collie --video-diagnostics`. Startup failures print the
relevant display settings, selected GUI backend and video driver.

The desktop UI supports streaming replies and public thinking summaries,
collapsible source/results, text selection and clipboard, multiline Unicode
editing, searchable chat history, message threads,
manual/automatic compaction, per-conversation Ask/Allow/Deny, progress and model
feedback, durable workers and journals, named VM state, cross-chat recall, file
and image attachments, image previews with zoom/pan, and text previews. Enter
sends, Shift+Enter inserts a newline, Tab moves focus, and Escape goes back.
Stop cancels the current turn and its active workers. Source, local variables,
heap and instruction position survive approved suspension in the same shared
checkpoint format as Android. An interrupted non-checkpointed program is never
automatically replayed. Closing the window cancels tasks and saves state; opening
a conversation does not automatically resume a model request.

The Thinking panel appears as soon as a main request starts. Before summary
content arrives it shows a waiting status; public summaries replace that preview
and can be expanded. Replies with no public summaries retain their ordinary
answer without adding synthetic thinking cards. Summary requests use
`reasoning.summary: "auto"`, as described in the
[official OpenAI documentation](https://developers.openai.com/api/docs/guides/reasoning#reasoning-summaries).

The default window is 1280 × 860. Wide windows have a persistent, searchable
conversation sidebar with recent previews and direct access to workers and
workspace permissions. Conversations are ordered by saved message activity;
opening or reading one, editing a draft, and saving settings keep its position.
Vertical scrollbars widen when the pointer approaches the edge. Drag the thumb
to scroll directly, or click the track to page up/down.
The sidebar scrolls independently while the mode controls and tools stay fixed.
Drag the divider at the sidebar's right edge to resize it. Its width is saved
across conversations and restarts. The sidebar stays between 220 and 520 pixels,
and shrinks temporarily on smaller windows to leave at least 520 pixels for the
main pane; the preferred width returns when the window is widened.
When the divider has keyboard focus, Left/Right adjusts the width in 16-pixel steps.
In `--multi-chat` mode, clicking a sidebar conversation paints its highlight before processing
message Markdown or loading engine state. The title and a loading pane follow;
the selected conversation's messages and draft appear when ready. Rapid clicks
keep the latest selection, and completed older loads cannot replace it.
Chat and composer width are capped at 820 pixels for
comfortable reading. Below 960 pixels, navigation becomes compact. Ctrl+B
toggles the sidebar on wider windows; its state survives reopening the
conversation. Resizing preserves the draft. The composer gets a green outline
and active background when focused; clicking immediately shows its caret.
Replies render Markdown headings, bold/italic text, lists, inline/fenced code,
strikethrough, pipe tables and links. Table columns honor left/center/right
alignment and wrap long cells. Selection spans the full message, and copied
tables use tabs between cells. Drag to select text, then use Ctrl+C; Ctrl+A selects the
focused message. You can start a text-selection drag in the transcript gutter
or blank space above/below a message. Drag selection caches layout and character positions; the event
loop wakes on input instead of imposing a fixed sleep after each frame.
Clicking a web link opens the browser. Relative file links such
as `[tetris.html](tetris.html)` open the file inside the chosen project folder,
or the current personal conversation's `files` folder, stored under
`$XDG_DATA_HOME/collie/sessions/SESSION/files` (default
`~/.local/share/collie/sessions/SESSION/files`). Merely displaying a message never
opens a link. Raw HTML is displayed as text. Pipe tables are bounded to 16 columns and 256
rows per table.
All conversations, threads, and workers use **GPT-6.3 Astra · Persistent**.
Older saved model choices are ignored. Press Ctrl+, to see the model and
manage context in Settings. Stop ends the current run.

| Shortcut | Action |
| --- | --- |
| Ctrl+K | Search chat history |
| Ctrl+B | Toggle the workspace sidebar |
| Ctrl+O | Attach a file |
| Ctrl+, | Open Settings |
| Ctrl+L | Focus the composer |
| Ctrl+Q | Quit and save |
| Escape | Close the current panel or return to the composer |

The Permissions page lists the eleven implemented desktop grant categories;
unsupported phone capabilities are omitted. Compact rows place Ask/Allow/Deny
next to their descriptions. The worker scheduler sleeps when no workers are
active, and empty UI updates do not invalidate or rebuild the retained renderer.
Build outputs are replaced atomically, allowing a running window to finish with
its current executable. Close and reopen Collie to load a rebuilt desktop UI.

The native Flexscript UI owns presentation; a separate compiled Flexscript
service owns OS lifecycle, TLS, file choosers and platform adapters. HTTPS uses
the native [Flexscript HTTP library](../flexscript/libs/http/README.md) with verified
OpenSSL TLS, incremental streaming, bounded responses, deadlines and cancellation.
There is no curl executable or libcurl dependency. The native
[Flexscript image library](../flexscript/libs/image/README.md) owns PNG/JPEG/WebP
decoding adapters, EXIF orientation, alpha-correct resizing and JPEG snapshots,
without GDK Pixbuf or Pillow. Codec libraries remain runtime dependencies.
Snapshots fit within 1536 pixels and 512 KiB, trying JPEG quality 85, 70 and 50.
The build driver rasterizes toolbar icons directly in Flexscript into PNGs.
Shared Flexscript owns
application policy. The
UI and engine have separate memory, so networking and VM work do not block the
native event loop. Engine calls serialize like Android's ENGINE lock because
FlexDB takes an exclusive lease per operation. Model network waits do not hold
that engine lease. Only one desktop process can open a given data folder.

## Image generation

The desktop guest SDK provides `imagen(prompt, path)` using the existing Codex
ChatGPT login. For example:

```flexscript
fn main() {
    let image = imagen("A friendly collie in a watercolor illustration", "assets/collie.png");
    if !image {
        let error = db_error();
        db_io(0, 2, error, db_len(error));
        return 1;
    }
    return 0;
}
```

The original PNG is saved in the selected project folder, or the personal chat's
`files` folder. Parent directories are created as needed. The chat and model
receive a persisted image preview automatically. The function returns a `db_text`
containing the relative path, or `0` with `db_error()` on failure. It requires
**Model tools and workers** (`workers`) and **Write workspace files**
(`files_write`); Ask prompts happen before dispatch. Close any database
transaction first. The native VM suspends while the provider runs and resumes
its existing stack and heap. Stop cancels the request. Credentials and image
bytes stay in the host; base64 is not printed into tool output.

Prompts are limited to 16 KiB, paths to 1024 bytes, and each program to four
images. Output paths must be relative `.png` paths within the project, without
symlink traversal. PNGs are limited to 12 MiB and 40 megapixels. A private
request journal recovers completed results and prevents automatically repeating
requests whose outcome is uncertain after interruption. An uncertain request
returns an error; a new `imagen` call explicitly requests another image.

The initial provider is `codex`, using
`https://chatgpt.com/backend-api/codex/images/generations`, verified against the
installed Codex client and a live request. This is a Codex backend endpoint,
whose contract can change independently of the public OpenAI API. It uses the
Codex server's default image model independently of the chat model.
Private `settings.json` can set `image_provider` (default `codex`),
`image_size` (default `1024x1024`), `image_quality` (default `auto`),
`image_background` (default `auto`) and optionally `image_model`.

[`host/imagegen.flex`](host/imagegen.flex) isolates provider transport from VM and file handling. Future
adapters register through `ImageGenerators.register(name, provider)` and implement
`generate(prompt, options, task, transport, request_id)`, returning PNG bytes.
Only the Codex adapter receives Codex credentials; another provider must supply
its own authentication. The shared function and checkpoint protocol are portable,
but the image provider host adapter is currently implemented for desktop only.

## Hardware support

App feature parity does not make Android OS services portable. The desktop
permission screen and model instructions identify Linux adapters explicitly.
The currently implemented guest adapters are bounded default-route TCP/UDP and
HTTPS, DNS/interface inventory, power-supply and thermal facts, IIO sensor
metadata, and USB metadata. Opaque socket handles are conversation-owned and are
closed on revocation, session change and shutdown. No device or network state is
invented. See [hardware-api.txt](hardware-api.txt) for actual contracts.

Linux Bluetooth/BLE, NFC/HCE, UWB, Wi-Fi Direct/Aware, cellular, secure element,
Keystore/biometrics, USB transfers/serial, sensor streaming, guest camera/audio/
MIDI, screen capture, accessibility and VPN adapters still require platform
implementations. Calls return explicit unsupported errors. UI camera
attachments are separate from a guest camera API. Per-transport model routing
currently uses the system default network. The shared Android implementations
remain available on the Android branch; no Android hardware feature is presented
as Linux support merely because its permission is allowed.

## Headless checks

Run `build/tools/test-collie-admin --out build/collie-desktop` with a JDK,
OpenSSL, and loopback networking available. It exercises the real desktop UI and
Android transport against a fake sudo process. The production broker disables
privileged operations for headless, fixture and event replay runs.

```sh
./build.sh tools
build/tools/test-collie-desktop --out build/collie-desktop
build/tools/test-collie-desktop-launch --out build/collie-desktop
build/tools/test-collie-desktop-layout --out build/collie-desktop
build/tools/test-collie-threads-desktop --out build/collie-desktop
build/tools/test-collie-account --out build/collie-desktop
build/tools/test-collie-login --out build/collie-desktop
build/tools/test-collie-relogin --out build/collie-desktop
build/tools/test-collie-imagegen --out build/collie-desktop
build/tools/test-collie-core --desktop --out build/collie-desktop
build/tools/test-collie-signals --desktop --out build/collie-desktop
build/tools/test-collie-workers --desktop --out build/collie-desktop
build/tools/test-collie-lazy-permissions --desktop --out build/collie-desktop
build/tools/test-collie-recall --desktop --out build/collie-desktop
build/tools/test-collie-thinking --desktop --out build/collie-desktop
build/tools/test-collie-native --out build/collie-desktop --compiler build/compiler
build/tools/test-collie-native-platform --out build/collie-desktop --compiler build/compiler
build/tools/test-collie-standalone --out build/collie-desktop --compiler build/compiler
```

The desktop suite uses fixture model responses and real native VM/database/
checkpoint processes. It unsets DISPLAY/WAYLAND_DISPLAY, uses SDL's dummy video
driver, disables camera/dialog access, and captures actual rendered chat and
permissions PNGs under `build/collie-desktop/`. It needs private local socket IPC
and local fixture servers. The login tests use synthetic accounts and the
loopback callback port 1455. Run them sequentially. The tests drive the
compiled service and its native adapters. The desktop executable accepts `--hidden --frames N --width W
--height H --capture FILE.rgba --dump-state FILE.json` for bounded headless
checks. `--events FILE.json` supplies timed shared UI requests for deterministic
end-to-end tests. Ordinary startup does not print the conversation to stdout.

These checks do not constitute a live model request or physical-camera/device
verification.

The GUI build uses the portable UI compiler's `desktop-source:cu_desktop` profile: desktop
view branches are selected at build time, only reachable/public view templates
get update functions, and immutable static properties are emitted as compact
name/value tables. Views referenced by ordinary Flexscript functions remain
update roots. Generic/Android UI generation keeps its existing behavior.
The presentation binary opts into `--native-literals shared`; GUI literals are
immutable metadata, while engine/guest and ordinary compiler builds retain
writable literal storage.

The private compositor tests use the stock UI and a separate headless Sway
session. They require a GPU render node, Sway, D-Bus, Fcitx5 with Pinyin,
wtype and the Wayland development libraries. Install grim for compositor
screenshots. From the repository root run

```sh
./build.sh tools
export FLEXSCRIPT_LIB="$PWD/flexscript/libs"
build/tools/build-ui-benchmark --compiler build/compiler --out build/migration
build/compiler flexscript/tests/ui/wayland-ime.flex -o build/wayland-ime
build/compiler flexscript/tests/ui/wayland-wait.flex -o build/wayland-wait
build/compiler flexscript/tests/ui/idle-focus.flex -o build/idle-focus
build/tools/test-wayland-ime-session --binary build/wayland-ime \
  --collie build/collie-desktop/collie --wait-fixture build/wayland-wait \
  --benchmark build/migration/ui-benchmark --benchmark-feedback \
  --paired-benchmark build/migration/ui-benchmark --idle-focus build/idle-focus
```

Add `--paired-performance` for seven paired runs of each primary workload.
The shorter presentation checks establish correctness only. The optional
`--typing-protocol-trace build/migration/ui-benchmark` records synthetic
text input on this disposable display. The harness stops the compositor
and removes its runtime directory on exit.

### Chat-switch responsiveness checks

Cached chat focus uses a lightweight acknowledgement; it does not re-run the
engine or resend a loaded transcript. Superseded tab selections and complete
navigation snapshots coalesce within an input batch. Typing, submit, cancel,
file operations and partial navigation updates preserve their ordering. The
native event pump processes a bounded batch before rendering and reclaiming its
frame arena. Workspace modal/focus guards use scalar state instead of reparsing
all open chats for every platform event.

```sh
build/tools/test-collie-chat-switch --package build/collie-desktop --out build/chat-switch-check
```

The test sends 120 rapid tab requests followed immediately by typing, checks the
input target and saved drafts, and compares the live native tree to a fresh
render. Add `--session PRIVATE_SESSION.json` for an already isolated Wayland
session. Its time bound is a liveness regression, not physical input latency.
`COLLIE_TRACE_UI=1` enables opt-in reducer/apply/serialization/effect timings,
queue byte counts and service command timings on stderr, without message text.

### Idle service memory

The desktop service keeps the shared field list in its chat state and skips
idle chats unless a scheduler update is pending. Every 32 polls it checks
arena growth, even if the UI has sent no commands. More than 8 MiB of growth
since the last compaction triggers another compaction.

`build/tools/test-collie-native` opens six synthetic chats in the same service
mode as the desktop app. It measures anonymous memory plus swap while idle,
then verifies that the service responds to a command. This check covers the
service process independently of the renderer.
