# Collie

See the [0.0.7 installation guide and release notes](CHANGELOG.md#007)
for Android ARM64 and Linux x86-64.

On Android, tap **Call Collie** in the chat header for a
[hands-free conversation](android/README.md#call-collie). With an eligible
ChatGPT login on the phone or a linked desktop, GPT-Live lets you interrupt
spoken replies and keep talking while Collie works. You can also type
with the microphone on or muted. Ask for a second, independent task and
Collie can run it in the background. Each result
appears in chat and can be announced during the call. Android speech is
also available.
The **Collie Voice** launcher sends one spoken request in a fresh chat.
The regular **Collie** icon opens chat quietly.

In [Collie Browser on Android](android/README.md#browse-on-this-phone),
tap **×** to hide the browser and keep a shortcut in chat. Tap the shortcut
to return to the same page. Collie can keep browsing while the preview is hidden.

Try “Check the train times in one browser and the weather in another.”
On Android with a compatible WebView and in Collie Desktop on Linux,
[up to three browsers](docs/delegation.md#parallel-browsers) can work at
once. Switch between their previews in chat or take over one while
the others continue.

To redirect a reply on Android, Linux or the web, type in the active chat
or thread and press the up arrow. **Steer reply** replaces an unfinished
model response. If a tool is running, Collie applies your message after
that step finishes. Use the square **Stop** button to cancel the task.
A paired web browser can steer replies started on the web.

[App updates](docs/updates.md) checks GitHub for newer stable releases
and downloads them in the background. Watch progress in the top bar,
then choose **Install** or **Later**. Starting in 0.0.6, Android lets you
install while a task is running or a browser is open. Draft attachments
stay with the chat. If an older public Android build asks you to finish
tasks first, open the [release APK](https://github.com/J45k4/collie/releases/latest)
and choose **Update**. Keep the existing app installed.

A conversational agent harness written in Flexscript. Ordinary text streams to
the user. The model has one native tool, `flexscript`, which accepts raw source
and executes it in the restricted VM. Collie returns program output and errors
with the matching tool call ID; the model can answer in prose or call it again.

Each session also has a persistent FlexDB workspace. It starts with **no tables**:
the agent chooses its own schemas, queries and workflow by writing Flexscript.
The harness supplies language/runtime APIs and access limits, not an agent-memory
schema. Committed data survives subsequent programs, model-context compaction,
and session resume.

The CLI, authentication, WebSocket and HTTPS transports, tool handling, agent loop and
Linux execution adapter use Flexscript. The build, test runners, emulator
peers, benchmarks and container launcher also compile with Flexscript.
Collie needs no Python installation. Linux networking uses Flexscript's
existing OpenSSL FFI. Linux isolation uses Bubblewrap and prlimit. Android
now has a [native app](android/README.md) that embeds the same compiler, checked
VM, provider protocol and FlexDB behind Android lifecycle, UI and network adapters.
On Android, [account fallback](android/README.md#automatic-fallback-and-opencode-go)
tries other saved ChatGPT accounts on a usage limit and can use OpenCode Go
with GLM-5.4 when enabled on the phone.

On Linux, `collie` opens the desktop and `collie serve` runs the
[browser interface](web/README.md) from the same executable. They share one
host, active chat, history, account and running tasks. Start either first.
Keep the server running to continue from a phone after closing the window.

Run `./build.sh web --install`, then `collie serve`. Open the
[local app](http://127.0.0.1:8789/) and run `collie pair` in another terminal
for a one-time code. The [remote access guide](web/README.md#remote-access)
covers SSH tunnels, Tailscale and your own HTTPS domain.

Android, desktop, web and terminal chats open a [Codex WebSocket](docs/codex-latency.md)
by default and reuse it for tool results in the same turn. HTTPS streaming
remains available if the network blocks the upgrade. A dropped connection
after dispatch stops the request to avoid duplicate generations or actions.

Launching the [Linux desktop app](desktop/README.md) or tapping the Android
app icon opens a fresh chat. If Collie is still working, it keeps that chat
open. Use **New chat** in the header (**Ctrl+N** on desktop) to start another
conversation in the same view. On Android, look for the speech bubble with a
plus next to **Apps**. Returning from another app keeps your place.

Choose **Reply in thread** under your message or Collie’s reply for a follow-up.
The thread opens on the right on desktop and fills the screen on phones and
narrow windows. Select the reply count or **Threads** to pick it up again.
Use **×**, Escape or Android Back to return to the main chat.
On desktop, **Ctrl+B** opens the Threads, Files and Git sidebar. Older chats
stay in **Chat history**, available from Settings or **Ctrl+K** on desktop
and **⋮** on Android. Selecting an older chat reuses the main view.

A thread starts with the selected message and, for a reply from Collie, the
question that prompted it. Each thread keeps its own draft and model history.
Files, workspace data and permissions are shared with the main chat. Collie
can respond in one place at a time within a conversation.

Ask the main chat to **show Quick Notes**, **open Focus Timer** or **show
Tally Counters**. Collie can open the apps available in **Apps** for you.
On Linux, ask **open Blender** to launch an installed desktop app or **go
to YouTube** to browse in a visible guest Firefox window. Launching a host
app does not share your desktop with the model.

On Android and Linux, apps opened from the main chat appear under the
message that requested them. Choose **Detach** to float the live app
inside Collie, drag the title to move it and use the lower-right corner
to resize it. **Dock** puts it back under the same message. You can also
expand it to use the whole chat area. Collie shows one live app at a time.
Installed Linux programs and Android's system Clock use their own windows.

Type **Set a timer for five minutes** or **Wake me at 7:30 AM** in the main
chat. Clear requests start immediately. On [Android](android/README.md#voice-input-and-clocks)
the microphone accepts the same requests and the phone’s Clock app handles
the alert. On [Linux](desktop/README.md#apps-and-clocks) keep Collie running
for alerts. A focus session is a separate countdown you can pin in chat.

On Android, [link your desktop accounts](android/README.md#use-desktop-accounts-on-android)
to use your computer’s subscriptions while connected. Phone logins remain
available when the computer is offline.

Open **Apps → Streams** to watch a desktop, webcam or RTSP feed and choose
audio from the same computer or a different one. [Pair a Linux publisher](docs/streams.md)
with Collie on Linux or Android. Watching a feed does not send it to the model.
On Linux, **Attach 5s** takes a short clip for your draft. Ask Collie to listen
to the sound or inspect a specific moment in the video. Try the
[disposable Linux desktop example](examples/linux-desktop/README.md) to see
Flexscript drive Firefox with mouse, keyboard and screen feedback.

On Linux, ask **show Firefox profiles** or open **Apps → Container desktop**.
Choose **Personal** or
**Work** to [keep Firefox sign-ins across sessions](desktop/README.md#container-desktop).
Sign in yourself, then choose **Give to Collie**. A new guest session
started from chat forgets its data when you stop it.

Give the chat one goal, such as “Open YouTube in the container and find
Noisestorm’s channel. Tell me the handle.” Astra can [delegate the screen
work to Terra](docs/delegation.md), check the final screenshot and reply in
the same chat. Terra chooses each action from the current pixels. There is
no model picker or second conversation to manage.

On Android, ask “Open example.org in Collie Browser and read the heading.”
[Collie's on-phone browser](android/README.md#browse-on-this-phone) keeps
its own site logins. Approve access for one turn, then use other apps while
Collie browses. The notification lets you watch, pause, take over or stop.
Tap the thumbnail above the answer to continue in the same tab yourself.
Older cards marked **Saved view** show the screenshot from that reply.

On Android 14 or newer, [ask Collie to operate this phone](android/README.md#use-this-phone-from-chat).
It takes a screenshot, taps or swipes at coordinates, then checks the result
in a fresh image. Tap **Stop** on the phone to end control.

You can also [control Android from Collie Desktop](desktop/README.md#control-an-android-app).
On an Android 14+ device or emulator, choose **⋮ → Share an app** to limit
control to one app, or **⋮ → Share device** to switch apps and navigate Android.
Confirm on Android, then open **Apps → Android** on the connected Linux
computer and choose **Connect app** or **Connect device** to match. Ask Collie
to use the screen or choose **Take control**. **Stop** on either side disconnects.

On Linux, Collie can propose a command to run as root. Review the exact arguments
and choose **Approve once** or **Deny**. Only enter your password in the protected
sudo field. [Set up phone approvals](desktop/README.md#phone-approvals) to review
requests in Collie on Android over an SSH tunnel or Tailscale.

## Automatic chat summaries

On desktop, web and Android, automatic summaries are on by default for
ChatGPT chats. When a completed turn reaches 32,000 tokens of context,
Collie schedules one follow-up to the same model on the same account.
It sends the conversation and a private request for a short continuation
note, with tools disabled. This uses one extra ChatGPT request. The note
stays out of the visible chat and your original history remains available.

Collie aims for 25 minutes after the last model request began. The
30-minute cache window is an estimate. A cache hit is never guaranteed.
A new turn supersedes the pending summary, including when you reply in
a thread. Only the latest turn's context is summarized. If Collie misses
the window, loses the account, or gets an unusable reply, it keeps the
old context and skips the summary. Normal context-limit compaction still
applies.

You can leave the chat while Collie runs. Keep the desktop host running
for desktop and web chats. Android can delay or suspend background work.
Change **Automatic summaries** per conversation under **Settings → Model
& context** on desktop, **Connection** on the web, or **Menu → Chat
connection** on Android.

## Build and run

Collie uses the Flexscript compiler, VM, FlexDB and UI, network and image
libraries from the Git-ignored `flexscript/` directory. This can be a checkout
at the revision in `flexscript.lock` or a symlink to an external checkout.

Install a native Flexscript compiler. For a fresh checkout, fetch the
pinned SDK from the Collie repository root.

```sh
git clone --no-checkout https://github.com/J45k4/flexscript.git flexscript
git -C flexscript checkout --detach "$(cat flexscript.lock)"
```

Then configure and build Collie.

```sh
./configure
./build.sh cli
./build.sh desktop
./build.sh tools
./build.sh android --native-only --out build/android-worker-tests
```

`./configure` checks the local `flexscript/` checkout first. If it is absent,
the script links `../flexscript` by default. Use `./configure --sdk PATH` to
link a different checkout. The script never replaces a real directory.

The CLI, desktop and Android hosts use the Flexscript agent library.
[`flexscript-agent.rev`](flexscript-agent.rev) pins it separately so the
compiler and graphics checkout can stay at `flexscript.lock`. Configuration
extracts only `libs/agent` into `build/` from a local Git repository containing
that commit. It looks in `../flexscript` and `flexscript/` by default. For a
separate clone, run `FLEXSCRIPT_AGENT_REPO=/path/to/flexscript ./configure`.
Fetch both pinned commits first if working from a shallow checkout.

The shared loop tracks model rounds, commentary, tool IDs and checkpoints.
Collie supplies the provider transports, permission checks and restricted VM.
An interrupted VM call keeps its original ticket across suspension and resume.
If the VM has no safe checkpoint, Collie records the uncertain outcome and
lets the model see it without running the program again.
Resuming a model request keeps the current round and replaces the old
request ticket. Resuming a manual compaction ends at the checkpoint.

The pinned SDK includes the fix for hidden Wayland windows and scaled
texture readback. See the [graphics checks](patches/README.md#flexscript-graphics)
for verification.

Set `FLEXSCRIPT_COMPILER=/path/to/compiler` to choose the bootstrap compiler.
`build.sh` compiles the selected SDK into `build/compiler` before building the
requested target. `./configure --allow-sdk-mismatch` explicitly permits a different
SDK revision for development; a modified SDK working tree is reported.

Run `flexscript collie.flex` to build and open the desktop directly from source.
`flexscript run collie.flex` also works, and desktop options are forwarded.
Use `flexscript main.flex` for terminal chat.

You can also run the CLI with `build/collie`, or the desktop with
`build/collie-desktop/collie`. The desktop package also runs from other directories.
The CLI needs OpenSSL 3, trusted certificates, Bubblewrap, prlimit and ldd;
restricted VM execution requires working user namespaces.

After configuration, you can also build directly with Flexscript.

```sh
flexscript run main.flex
build/compiler scripts/build-collie.flex -o build/build-collie
build/build-collie --compiler build/compiler
build/compiler desktop/build.flex -o build/build-desktop
build/build-desktop --compiler build/compiler
```

For a full Android APK, install the SDK/NDK requirements in
[android/README.md](android/README.md), then use `./build.sh android`.
Build outputs and development signing keys are local, ignored files. Reuse an
existing signing key explicitly when preparing an update for an installed app.

```sh
./build.sh test
./build.sh test --vm
./build.sh tools
build/tools/test-collie-ui --compiler build/compiler --out build/android-worker-tests
build/tools/test-collie-core --desktop --out build/collie-desktop
build/tools/test-collie-idle-summary --desktop --out build/collie-desktop
build/tools/test-collie-idle-summary --out build/android-worker-tests
build/tools/test-collie-idle-desktop --out build/collie-desktop
build/tools/test-collie-workspace --out build/collie-desktop
build/tools/test-collie-docking --out build/collie-desktop
```

The migration boundaries and remaining SDK extraction work are documented in
[docs/migration.md](docs/migration.md).

## Interactive terminal

Run Collie without arguments to open the full-screen chat UI using your existing
Codex ChatGPT `auth.json`. Collie checks the login before entering terminal mode
and connects when you send a task.

Chats, threads and general workers use **GPT-6.3 Astra with persistent reasoning**
(`gpt-6.3-astra`). The Android and Linux apps route bounded visual and text tasks
to **GPT-6.1 Terra**. Opening an older chat preserves its history and ignores
the previous model choice. See [model routing](lib/chat-model.flex).

Collie uses the [Codex client mapping for Persistent](https://github.com/openai/codex/blob/rust-v0.177.4/codex-rs/protocol/src/openai_models/reasoning_effort.rs).
On the ChatGPT route, `reasoning.effort` is `disabled` to remove the fixed effort
budget. Collie sends persistence instructions, the current UTC time and a
24-hour deadline that refreshes every 12 hours. Tool calls and automatic
compaction keep the original turn clock. The time reminders stay out of chat
history and VM input. A response can finish as soon as the task is complete.
Longer runs can use more account quota. Stop a running turn with Escape in
the terminal or **Stop** in the app.

The UI uses the same `flexscript/libs/tui` widgets as `llm.flex`. Omit the task to open it,
or use `--tui` to start with an initial task:

```sh
./build/collie
./build/collie --tui 'Calculate 6*7' --stream
./build/collie --resume latest
```

The UI supports streamed prose, a multiline Unicode editor, prompt history,
selection, clipboard copy/paste, mouse scrolling, resizing, and cancelling a
running turn with Escape. Enter sends; Ctrl+J or Alt+Enter adds a newline.
Bracketed paste preserves newlines without sending. Ctrl+C copies a selection
or exits; Ctrl+D exits. Terminal modes are restored on exit and termination signals.

Generated code appears under a collapsible Flexscript heading. Click it or use
Ctrl+T to toggle the latest block, including the actual VM stdout. `--stream`
expands code while it arrives; `/code` (or `/code on`) shows all generated
programs and their VM stdout, including future programs. `/code off` collapses them.
Compiler and VM errors remain visible in yellow even with code collapsed.
The editor stays usable during model requests and VM execution.

GPT-6.3 Astra uses a 272,000-token context
window, with 258,400 usable tokens (95%) and automatic compaction at 244,800
tokens (90%). A larger window in another client's model cache does not change
this default. The count uses the latest
reported token total, including reasoning, without accumulating past requests.
Pending messages and compacted contexts use Codex's text/encrypted-content
estimates and are marked `~` and `(est)`. `?` means no count yet. Missing or invalid
model metadata uses Codex's 272,000-token fallback. The footer tracks the current
conversation's byte size, message count, and number of successful compactions.
Usage and encrypted checkpoints survive resume and reset with `/new`. `/history` shows the usable and auto-compaction thresholds.

Automatic compaction follows Codex's foreground V2 flow. Before a model request,
Collie compares active context usage with the model's `auto_compact_token_limit`,
defaulting to 90% of the context window and capped at that threshold. Reaching
the usable context window also triggers compaction, as in Codex. Use `/compact`
to compact immediately, or `--context-window N` and `--auto-compact N` to override
the defaults within the model's advertised maximum and 90% cap. For example,
`--context-window 500000` explicitly selects 475,000 usable tokens and a
450,000-token compaction trigger for the default model.

In the TUI, `/context` shows the current limits. Use `/context 500000` to
change the window, `/compact 300000` to change the compaction threshold,
or `/context default` to restore both model defaults. `/compact default`
resets just the threshold. Changes preserve the conversation, apply to the next
request, and are saved with the session. The panel shows the effective limits
after applying the model's caps. `/compact` still compacts immediately.

Compaction sends a `compaction_trigger` to the same Codex Responses backend and
requires a completed response containing exactly one encrypted compaction item.
It keeps up to 64,000 estimated tokens of the newest user requests, followed by
that checkpoint; prior assistant replies and VM observations remain in the
visible transcript and are represented by the checkpoint in model context.
The next request carries the opaque item back to the model. Compaction never
executes code or emits its output as user prose. Cancellation, invalid responses,
or failures leave the last committed model context intact. A backend
`context_length_exceeded` error also triggers one compaction/retry attempt.

The model-window calculations, compaction trigger, retained user history,
checkpoint validation and token estimates follow `openai/codex` revision
`89461ea`. The terminal reads existing Codex model metadata to honor smaller
limits. It leaves the cache unchanged.

`/help` lists shortcuts. `/new` resets the conversation, `/clear` clears only the
display, `/model` shows the fixed model and reasoning mode, and `/logs` shows
host diagnostics. Follow-up prompts include previous replies and VM observations.
Cancelled or failed turns are marked explicitly in model history.

Sessions are saved atomically with mode 0600 under
`$XDG_STATE_HOME/collie/sessions` (default `~/.local/state/collie/sessions`).
Use `--history-dir PATH` to select a directory, `/sessions` to list saved chats,
and `/resume latest` or `/resume ID` to restore one. Sessions include the model,
conversation context, code, and observations; they do not contain login tokens.
Model context has an 8 MiB transport guard; sessions are bounded to 16 MiB.
Collie also compacts near the 4,095-item context limit during long tool runs.
The local visible transcript is bounded separately (about 7 MiB or 4,000 items);
start another conversation with `/new` if that archive fills. Model compaction
does not silently erase transcript entries.

Passing a quoted task without `--tui` retains the plain streaming CLI for pipes
and scripts. Authentication and restricted guest execution are shared by both modes.

Rejection reasons and diagnostics from the compiler and VM always appear on stderr.
Reply-format failures say `reply rejected`, source-policy failures say
`program rejected`, and execution failures include the exit status and error text.
The same observations still go back to the model for correction. User prose on
stdout is unaffected; no tracing or streaming flag is needed to see errors.

The default guest compiler is discovered alongside the executable in the
repository build directory (`flex-android`, `flex`, `flexscript`, then `stage2`).
Both repository-root and application-local builds work independently of the
current directory. Override it with `--compiler /path/to/flex` or
`COLLIE_COMPILER`.
Use `--max-steps N` to cap a turn at 1 to 32 model replies. By default a turn
continues until completion, cancellation, an error, or a resource limit.

## Authentication

Collie reads the ChatGPT login cached by `codex login` in
`$CODEX_HOME/auth.json`, defaulting to `~/.codex/auth.json`. Select another file
with `--auth-file /path/to/auth.json`. It authenticates to the Codex Responses
backend using `tokens.access_token` and `tokens.account_id`. No OpenAI API key is
used. Keyring-only logins are not supported.

The cache is reread on every request and never modified. Codex remains responsible
for refreshing it. Credentials stay in the native provider worker and never enter
model messages, transcripts, or guest mounts.

Requests advertise one `custom` tool named `flexscript`, use `tool_choice: "auto"`,
disable parallel calls, and set `store: false`. Encrypted reasoning items are
preserved alongside tool calls for stateless continuation. TLS verifies
the certificate and hostname; redirects are rejected. The transport follows the
Codex CLI's backend protocol, which can change.

## Tool calls

The bootstrap prompt is in [providers/instructions.flex](providers/instructions.flex).
Collie uses the Responses API's [native custom tools](https://developers.openai.com/api/docs/guides/function-calling#custom-tools):
one tool named `flexscript` accepts raw code, without tags, JSON wrapping or Markdown
fences. Assistant messages are separate prose and never execute.

For example, the model can say "I'll check the VM" and call `flexscript` with:

```flexscript
fn main() {
    let s = "VM is working.\n";
    syscall(1, 1, s, 15, 0, 0, 0);
    return 0;
}
```

Collie executes the completed `custom_tool_call` and sends a
`custom_tool_call_output` with its matching `call_id`. Its output is a JSON
string containing `state`, `stdout`, `stderr`, `exit_code` and truncation
information. Compiler errors, VM traps and source-policy rejections return
through this same result channel so the model can repair the program. Diagnostics
remain visible in the terminal. Program output is not automatically the final
user answer: the model can explain it in its next message.

Both `return 0` and `return 42` produce a result. A completed response without a
tool call finishes the turn. Exhausting the reply or conversation limit exits
unsuccessfully.

Source deltas stream into the code viewer, independently of prose. Execution
waits for `response.completed`, a completed tool item, and a matching source and
item ID. Interrupted streams, unknown tools, malformed IDs, oversized input and
multiple calls never execute. Literal `<FLEXSCRIPT>` in prose is just text.
Saved conversations from the earlier tagged protocol remain readable.

Try the loop without a model or credentials:

```sh
./build/collie --replay tests/fixtures/greeting.json 'Hello'
./build/collie --replay tests/fixtures/repair.json 'Print 42' --stream
```

Replay files contain an array. A string is ordinary assistant prose. An object
has an `output` array of Responses items, for example:

```json
[
  {"output": [{
    "type": "custom_tool_call",
    "name": "flexscript",
    "call_id": "fixture-call",
    "status": "completed",
    "input": "fn main(){return 42;}"
  }]},
  "The program returned 42."
]
```

Replay call IDs are regenerated for each invocation so repeated turns do not
reuse IDs. Replay never requires credentials.

## Traces

Add `--trace` to save replies to `collie-trace.json` in the current directory,
with mode 0600. Select another filename with `--trace trace.json` or
`--trace=trace.json`. Collie reports the saved path.

Each record contains the full model reply (`text`), user prose (`message`),
tool input (`source`), the native `tool_call` when present, and an `observation`
for each program result. Encrypted reasoning remains in model history, not the
visible transcript or guest history.

```sh
./build/collie 'Calculate 6*7' --trace
jq -r '.[] | select(.source != "") | .source' collie-trace.json
```

## VM boundary

In Android and desktop **Permissions → Access scope**, choose **Workspace** to
allow files and FlexDB in the current workspace without prompting. On desktop,
the file root is the explicitly selected project folder; Android uses this
conversation's private files. Existing path and symlink boundaries remain enforced.
Network, hardware, selected Android document trees, workers and cross-chat recall
stay at Ask, and existing Deny choices remain denied. Selecting Workspace reduces
previously broader outside grants and revokes their active resources.

Access scope is independent of Approval mode: combine Workspace with Ask me or
Auto-review for requests outside those local capabilities. Editing an individual
grant selects Custom while preserving all other current limits; selecting Custom
also keeps the current limits instead of restoring older broader grants. Both
choices persist with the conversation and are inherited by its workers.

The Android and desktop Permissions view has an **Approval mode** selector:
**Ask me** (the default) or **Auto-review**. Capability settings remain separate:
Allow runs normally, Deny blocks access, and Ask pauses the VM for the selected
reviewer. Auto-review sends the exact operation arguments, current program and
bounded visible conversation evidence to a separate, tools-free model request.
The preferred model is `codex-auto-review`; a transport/model availability failure
retries once with GPT-6.3 Astra in the same isolated, tool-free role.

An approval covers one operation, including any additional capability checks and
Android consent needed to finish that same call. It never changes Ask to Allow.
Even identical later calls need new reviews. Denials and failed reviews return an
error without performing the operation; three consecutive denials stop the turn.
Changing grants, selecting Ask me, or changing user instructions during review
invalidates its authority. Android's OS permissions and selected-folder boundaries
remain enforced. Reviews use additional model requests and appear in Thinking.
Before a reviewed continuation starts, the harness durably records its checkpoint.
If an interruption leaves that same checkpoint behind, its completion is reported
as uncertain and it is not replayed automatically.
VM approval checkpoints still cannot suspend an open database transaction.
Workspace already allows the local database capabilities unless explicitly denied;
Custom transactional work needs its required capabilities set to Allow first.

The shared policy, evidence builder and JSON validation live in
[`core/autoreview.flex`](core/autoreview.flex). This is model-based judgment,
alongside the existing VM restrictions; it is not a deterministic safety guarantee.

Programs are self-contained. Imports and compiler extensions are unavailable.
Each round gets fresh memory. Programs can calculate, write stdout/stderr, and
use the provided `db_*` functions to query and mutate their session workspace.
On Linux, host files, user stdin, network, processes, and raw FFI remain unavailable.
The Android app additionally grants its private workspace filesystem and bounded
HTTPS GET through `http_get(url)`; see the [Android API](android/README.md).

The [guest API](guest/README.md) includes table/column discovery, typed values,
transactions, row creation/update/deletion, paged scans, and adding, renaming or
dropping columns. Filters and joins are ordinary Flexscript code. Uncommitted
work is rolled back at program exit or failure; previously committed work remains.
No workspace schema is created by Collie.

`db_history()` and `db_history_read()` expose the archived user/assistant messages,
generated programs and VM observations for read-only inspection. This archive
survives model-context compaction and occupies a separate sidecar file, rather
than imposing tables on the agent's database. Credentials and hidden model
reasoning are not included.

TUI workspace files live under `HISTORY_DIR/workspaces/SESSION_ID.flexdb` with
mode 0600. `/history` shows the path. `/new` selects a new workspace and `/resume`
restores the selected session's database. Plain CLI invocations choose a new
workspace under `$XDG_STATE_HOME/collie/workspaces` by default. Use a fixed path
to share state across CLI invocations (or explicitly share TUI sessions):

```sh
./build/collie --workspace ./build/my-agent.flexdb 'Organize this task however you find useful'
./build/collie --workspace ./build/my-agent.flexdb 'Inspect what you saved and continue'
```

Limits: 64 KiB code and 64 KiB user prose per reply, 4 MiB guest memory, 1,000,000
fuel, a 1-second VM deadline, and 1 MiB combined output. Observations retain
32 KiB per output stream and report truncation. Binary NUL displays as `\0`;
invalid UTF-8 displays as replacement characters. The serialized conversation
has a separate 8 MiB host transport guard and is compacted automatically.

Compilation runs before VM permissions apply. Collie therefore isolates compiler
and VM together in Bubblewrap with private filesystem and network namespaces.
Only the compiler, its runtime libraries, and the current source file are mounted
from the host, together with the trusted guest SDK. The database stays in the
native adapter: a bounded value protocol on stderr/stdin connects guest API calls
to the actual FlexDB engine. The VM never receives database file descriptors,
host pointers, credentials, or unrestricted file access. Request/response frames
are capped at 64 KiB, values at 32 KiB, pages at 128 rows, and calls at 1024 per
program, with a 1 MiB response budget. Oversized pages return an error so the
agent can request fewer rows. Workspace history is bounded to 16 MiB/4095 entries.
A 5-second outer watchdog, 1-GiB address-space limit, and bounded
output also cover compilation. Isolation failures stop the session. This bootstrap
is not a hardened multi-user execution service.

## Check

When changing `guest/runtime.flex`, regenerate its embedded source with
`build/compiler scripts/embed-collie-guest.flex` before a direct build.
The repository build/test driver regenerates it automatically, and the native
suite checks that the embedded source matches the SDK file.

From the repository root:

```sh
./build.sh tools
build/tools/test-collie --compiler build/compiler --vm
build/tools/test-tui --compiler build/compiler --vm
```

CI runs both suites against the freshly bootstrapped compiler without model
credentials or an external network connection.

The underlying application-local suite remains available from the Collie root:

```sh
cd /path/to/collie
build/compiler tests/test.flex -o build/test-collie
./build/test-collie build/compiler build/collie
./build/test-collie build/compiler build/collie --vm
```

The first run checks auth, HTTP/SSE parsing, native tool identities and call/result pairs, message
streaming, and chat without execution. The second also exercises the real VM,
compiler and protocol repair, resource traps, traces, and isolation failures.
Delayed fixtures verify that prose and optional code previews appear before
response completion without duplication.
The offline PTY suite also checks editing, paste, multi-turn context, private
session files and resume, model switching, resize, cancellation, mouse code
expansion, inline VM diagnostics, and terminal restoration on signals. The
test host in [tests/tui.flex](tests/tui.flex) drives an actual pseudoterminal.
