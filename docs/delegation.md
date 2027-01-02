# Task delegation

Tell Collie the outcome you want in the main chat. On Linux, ask “Find
Noisestorm’s channel on YouTube. Stay signed out and tell me its handle.”
Collie can start a visible guest Firefox session with **Internet access**
and hand the task to a visual worker. You can watch the desktop and choose
**Take control** at any time.

For a signed-in site, [open Personal or Work](../desktop/README.md#container-desktop)
and complete sign-in yourself. Only choose **Give to Collie** when the
profile is ready to share, then send the request. Stop to end access.

On Android, ask “Use Collie Browser to open https://example.org and read
the heading.” [Browser on this phone](../android/README.md#browse-on-this-phone)
can use its own saved site logins while you use other apps. Choose **Allow
this turn** to share the browser. The notification offers **View**, **Pause**
and **Stop**. In the preview, **Take over** ends agent access immediately.

For [a shared Android device](../desktop/README.md#control-an-android-app),
try “Open Chrome on the connected phone, scroll down one screen and tell
me the first visible headline.” To use the phone running Collie, follow
the [on-device approval steps](../android/README.md#use-this-phone-from-chat)
and say “on this phone” instead.

Astra plans the task, supplies a goal and checks the result. A visual
worker looks at the current screen, chooses one input and looks again.
It can also wait, report a blocker or send a question back to Astra.
Astra can refine a goal or ask you for missing information. You get
the result in the original chat or message thread.

## Parallel browsers

Ask for independent tasks in separate browsers in the same chat. For example,
“Check the train schedule in one browser and the ferry in another. Tell me
which leaves first.” The Android and Linux apps can run up to three
sessions. One preview shows the selected browser. Switching it does not
change which browser a worker sees. Take over or stop one while the
others continue.

- Android asks separately for each profile. Browser 1 reuses your original
  Collie profile. Browsers 2 and 3 require multi-profile WebView support.
  During a GPT-Live call you can ask for one task aloud and type another.
  A background call task can only use its assigned browser after approval.
- On Linux each guest gets a fresh container. You can also open Personal
  and Work yourself, then share either or both before sending the request.
  The paired web UI has one guest browser.
- Whole-phone control and Android device shares still need exclusive
  access. A browser grant never authorizes other apps on your phone.

In Flexscript, open the available browsers, start each task, then collect
their results. Waiting for the first task before starting the second would
run them one at a time.

```flexscript
fn main(){
    if !browser_open(1) || !browser_open(2){return 1;}
    let a=browser_start(1,"Open https://example.org","Read the heading.",12);
    if !a{return 1;}
    let b=browser_start(2,"Open https://example.com","Read the heading.",12);
    if !b{worker_cancel(a);return 1;}
    let first=delegate_wait(a);
    let second=delegate_wait(b);
    return !first || !second;
}
```

`browser_open(n)` asks for the corresponding app entry. It reuses an
already shared browser. `browser_start(n,goal,success,limit)` uses the
visual worker protocol below and returns its worker ID. Each result includes
`browser_slot`. Check the status and evidence for each one. The number
selects a browser within the current chat, never a credential or a login.
Only explicitly numbered jobs may use a multi-browser session. Closing and
reopening a slot invalidates pending input for the old display.

## What a worker receives

| Role | Target | Input and available actions |
| --- | --- | --- |
| `visual` | `desktop` | The chat's disposable Linux display at 960 × 540. Move, click, scroll, type literal text supplied in the goal and send a limited set of keys. |
| `visual` | `android` | A whole device shared with Collie Desktop using **Share device → Connect device**. Tap and swipe in a 540 × 960 image. |
| `visual` | `this_phone` | The current Android 14+ phone, after **Start on Home**. Same image coordinates and gestures. |
| `visual` | `browser` | Collie's private Android browser display at 540 × 960. Tap, swipe, type literal goal text and use browser editing keys. Requires an explicit profile grant for this turn. |
| `analysis` | `text` | Only the task and success condition. Put the material to analyze in the goal. One text response. |

The worker receives no parent transcript, file access, VM, shell, account
credentials, UI hierarchy or app-launch commands. Its model request has
no tools. A visual request carries the goal, the success condition, one
current JPEG, the last twelve accepted actions and the remaining budget.
The host validates the completed response and executes at most one action.
Whole-phone text entry uses taps on the visible keyboard. Long strings may
exhaust the budget. A single-app Android share uses its existing direct
controls. It cannot grant a worker the rest of the device.

**Keep sensitive information off screen.** Each decision screenshot goes
to the Codex provider, including visible notifications and keyboard content.
The app keeps the latest working frame in memory. It saves the final view
for Astra to inspect when a visual worker reports completion, uncertainty
or a blocker. A cancelled job returns no new frame. Earlier chat images
and reports remain in history. Direct screenshot calls still save each view.

## Ownership and stopping

- Allow **Model tools and workers** for delegation. The local phone also
  requires **Screen capture**, **Accessibility interaction**, Android's
  **Collie — Phone control** service and the user's on-device confirmation.
  A worker cannot grant itself access or open a connection.
- A task belongs to the turn that created it. Each screen has at most
  one visual worker. Other browsers and text tasks can run concurrently.
  A visual worker starts with a screenshot. Before input, the adapter
  compares a fresh view with the decision frame. A changed target causes
  the action to be skipped and a fresh view sent. This check is a heuristic.
  It cannot guarantee that a target stays still during input.
- **Take control** in the desktop panel revokes the selected display.
  With just one display it cancels the turn. Choose **Give to
  Collie** and send a new request to hand it back. The floating **Stop**
  on Android ends screen access. A gesture already in progress may finish.
  A late response cannot authorize another gesture. Jobs also expire on
  loss of permission, disconnect, turn end, interruption or timeout.
- Inspect the job in **Workers**. General workers can receive follow-ups.
  Specialist jobs have a fixed goal and cannot be resumed or retasked.
  Astra can start a new job with a clarified goal on the same approved
  screen. Stopping control ends that approval.

## Flexscript API

The app loads these helpers for coordinator programs that use delegation.
The simple form starts a worker and waits for it. In the Android app, the
first call opens the user approval dialog. Only the approved turn can
delegate to this tab. The worker sees the rendered page, never the phone's
other windows. Use exact URLs or search terms in the goal.

```flexscript
fn main(){
    if !app_open("browser"){return 1;}
    let report=delegate("visual","browser",
        "Open https://example.org and report the visible heading.");
    if !report{let e=db_error();db_io(0,1,e,db_len(e));return 1;}
    return 0;
}
```

On Linux the same app ID opens Firefox on the desktop target.

```flexscript
fn main(){
    if !app_open("browser"){return 1;}
    let report=delegate("visual","desktop",
        "In Firefox, visit about:robots and read the large heading.");
    if !report{let e=db_error();db_io(0,1,e,db_len(e));return 1;}
    return 0;
}
```

Independent goals can start together. Waiting checkpoints the VM, so
local variables survive and completed statements are not replayed.

```flexscript
fn main(){
    if !app_open("browser"){return 1;}
    let codes=delegate_start("analysis","text",
        "Extract distinct station codes from SUN-RIO-SUN.",
        "Return the codes in order of first appearance.",1);
    if !codes{return 1;}
    let page=delegate_start("visual","desktop",
        "Open Firefox and navigate to about:robots.",
        "Read the visible heading and leave it on screen.",12);
    if !page{worker_cancel(codes);return 1;}
    let a=delegate_wait(codes);
    let b=delegate_wait(page);
    return !a || !b;
}
```

`delegate_start(role,target,goal,success,limit)` returns a worker ID.
The goal accepts 1–8,192 UTF-8 bytes and the success condition 1–1,024.
The decision limit is 1–64, including waits and the final report. The
simple helper uses 32. Analysis always takes one decision. Each job has
a five-minute budget including queue time. The shared scheduler has
three execution slots and up to eight active or queued workers. A waiting
call task can lend its slot to its own browser worker.

`delegate_wait(id)` prints the report once per call and returns it as
`db_text`. Finished jobs return immediately. API failures, including an
unknown ID or a general worker ID, return 0 with `db_error()`. Inspect the
status and verify any screenshot before treating a report as successful.
The execution deadline does not discard an already finished result.
Collect it in the same turn while the display grant remains active.
Each program can collect up to four images, including direct views.

```json
{"worker":2,"status":"done","role":"visual","target":"desktop","decisions":4,"report":"Welcome Humans!"}
```

Report statuses include `done`, `ask`, `blocked` and `cancelled`. A job
stopped before it produces a report returns a cancellation error.
`worker_cancel(id)` stops an active job. `worker_list()` includes active
jobs and the latest eight finished specialist jobs alongside general
workers. Older reports remain accessible with `worker_get(id)`. The 64
general worker slots remain available across repeated delegations.

## Implementation and verification

[Routing](../lib/chat-model.flex) keeps GPT-6.3 Astra Persistent as
coordinator. Specialists use GPT-6.1 Terra with medium reasoning and
request priority service. The provider may serve a different tier.
Each worker can reuse its own Codex WebSocket across decisions. A failed
connection can use the existing HTTPS fallback before a request is sent.

The [scope and permission checks](../core/delegation.flex),
[model input and action validation](../core/specialists.flex) and
[worker transitions](../core/specialist-session.flex) are shared Flexscript.
A new role needs an explicit target and permission policy, a bounded
request and a result validator. The host adapters only execute operations
the role can produce. The existing worker scheduler, cancellation, journal
and VM continuation apply to each role.

With the tools and the corresponding desktop and Android test engines built,
run the credential-free checks below. The Podman test uses the local
[desktop image](../desktop/README.md#container-desktop) without internet.

```sh
build/tools/test-collie-delegation --desktop --out build/collie-desktop
build/tools/test-collie-delegation --out build/android-worker-tests
build/tools/test-collie-container --compiler build/compiler --out build/collie-desktop --delegate-only
build/tools/test-collie-container --compiler build/compiler --out build/collie-desktop --parallel-only
build/tools/test-collie-container --compiler build/compiler --out build/collie-desktop --takeover-only
```

For the Android consent and cancellation checks, use a disposable,
English-language Android 14+ emulator with the matching debug APK
installed, Collie initialized and its accessibility service initially off.
The test uses offline model replies. It temporarily installs a separate UI
probe, opens Accessibility from the actual setup screen, enables the service
and returns to Collie. It checks Back, Review and both Cancel buttons before
approving a swipe, running two goals under one approval and stopping a delayed
decision. Add `--review-timeout` to wait two minutes and verify that an
unanswered review expires without granting control.
The parent test checks that service access, the original conversation,
workspaces and permissions are restored.

```sh
build/tools/build-collie-ui-probe --out "$ANDROID_BUILD" --java-home "$JAVA_HOME"
build/tools/test-collie-accessibility-android --delegation --out "$ANDROID_BUILD" --serial "$ANDROID_SERIAL"
```
