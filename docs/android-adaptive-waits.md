# When should Collie look at Android again?

For the tested Chrome task, let the model choose each delay. The clearest
saving came after the swipe. Extra local samples helped when returning
Home, but they did not make the browser task consistently faster.

## Using it in Collie

Connect [a shared Android app or device](../desktop/README.md#control-an-android-app)
and ask Collie to operate it. Normal chat still uses Astra. The model
can call [`phone_view_ready(max_wait_ms)`](../guest/README.md#shared-android-app-on-linux)
after an action. A script can still use `phone_view(delay_ms)` for a fixed delay.

- The new function accepts 0–2,000 ms. It schedules a final capture at
  the deadline if no earlier frame qualifies. Capture, Android throttling
  and transport may add time. With no previous view it takes a single
  capture. Zero means no added delay.
- One selected image counts against the four-view limit. Intermediate
  samples can update the live preview. Only the requested view enters
  the conversation. Takeover cancels a pending wait and invalidates the
  script's previous view.
- Before a tap, scroll or swipe, Collie takes a fresh local image. It
  refuses the gesture if at least 15% of sampled screen pixels changed.
  A tap or either swipe endpoint also fails if 10% of its 48 × 48 patch
  changed. A change means a difference of at least 30 in any RGB channel.
  The script must inspect a new view to try again. Collie never relocates
  a tap. Small changes and changes after the check can still slip through.

### How early return works

[The Flexscript observer](../desktop/phone/observe.flex) compares 90 × 150
grayscale samples, skipping the status and navigation bars. It needs a
change in at least 3% of the samples and edges in at least 1%. It can then
use two detailed views with at most 1% movement and at least 100 ms between
them, or three detailed views spanning at least 400 ms with continued
movement. Blank screens and returns to the original view reset the sequence.
The model still has to verify that the intended result is visible.

The helper spaces optional probes 440 ms apart and reserves a slot for
the last capture. Android device mode checks the app window before reading
the display. An initial pilot hit Android's [screenshot rate limit](https://developer.android.com/reference/android/accessibilityservice/AccessibilityService#ERROR_TAKE_SCREENSHOT_INTERVAL_TIME_SHORT)
after the later display read. The adapter now paces captures from the
last request and handles throttling within the existing bounded capture
loop, rechecking the shared window. It never retries input. Protected
screens, revoked access and Stop still end sharing.

## Live comparison, December 16, 2026

Each run opened Clock, switched to signed-out Chrome, focused the address
field, visited Hacker News, scrolled once and reported the first readable
story number before and after the swipe. A local row match checked the
answer. The model saw screenshots, the task and the successful action
history. The action vocabulary, URL and swipe were constrained as described
in the [phone benchmark](phone-benchmark.md).

The experiment used GPT-6.1 Terra, medium reasoning, one new Codex WebSocket
per run and one request in flight. All replies reported `default` even though
the request specified `priority`. These results cannot confirm Fast routing.
Elapsed time includes setup, inference, input, screen checks and capture.
The initial phone grant, returning Home and recording padding are excluded.

| Wait policy | Round 1 | Round 2 | Round 3 | Median | Median after swipe |
| --- | ---: | ---: | ---: | ---: | ---: |
| Fixed delays | 12.437 s | 11.569 s | 12.763 s | 12.437 s | 1,237 ms |
| Terra chooses | 11.408 s | 11.909 s | 12.466 s | 11.909 s | 536 ms |
| Terra chooses, early checks enabled | 12.251 s | 11.985 s | 13.587 s | 12.251 s | 530 ms |

All nine runs verified **story 1 → story 5** in six model requests each.
The order rotated through fixed / adaptive / model, adaptive / model / fixed
and model / fixed / adaptive. The fixed delays were 650, 800, 500, 1,600 and
1,200 ms. Terra generally chose 500, 1,000, 500, 2,000 and 500 ms. Once it
chose 600 ms for the first delay. Each action's `wait_ms` describes the
**next** observation. The final decision must set it to zero.

Terra's median time after the swipe fell by 701 ms. Its longer waits for
Chrome and the page offset part of that saving. No early frame qualified
in these three adaptive runs. They used 28 observation captures in total,
versus 18 per other policy, excluding pre-input checks and keepalives.
The three groups' median times spent on model requests alone were 5.118,
5.055 and 5.498 s respectively. The samples are small, and model and page
latency vary. The task times do not establish an overall winner.

### Other runs and checks

- An earlier nine-run comparison used a shorter timing prompt and did
  not reserve the final capture slot. Median times were 14.371 s fixed,
  18.123 s model and 16.549 s adaptive. Four stale proposals required a
  new request, two per model-timed group. One early frame qualified.
  The checker originally skipped one complete number at the toolbar edge.
  After correcting its scan start and testing clipped numbers, all nine
  saved runs matched story 5. The original logs retain the initial failure.
- After the table above, the scheduler also started skipping the first
  probe if the budget cannot accommodate a confirming probe and the final
  capture. A separate live check verified 1 → 5 in 17.338 s, with nine
  observation captures and seven requests. Chrome changed during an address
  field decision. The controller discarded the stale proposal before typing.
- In the desktop chat VM, three runs returned a verified Home view in 915,
  905 and 929 ms for the complete Home-and-view script with a 2,000 ms ceiling.
  The last run used the installed desktop binaries.
  A tap based on the previous Home view was rejected after launching Clock.
  In single-app mode, the stopwatch started and paused. Taking over during
  a wait cancelled the script without saving the interrupted view or the
  manual city search. These tests use scripted model replies and real input
  through Collie on the emulator.

## Reproduce

Build the [optional WebSocket tool](codex-latency.md#reproduce) and follow
the [emulator setup](phone-benchmark.md#reproduce). The live command uses
the signed-in Codex account, sends screenshots and operates a real test
emulator. Use an emulator without personal data, grant **Share device**
for each run and use a new output directory.

```sh
umask 077
probe=build/codex-latency/codex-latency
"$probe" check
"$probe" live emulator-5642 5147 websocket build/wait-1 adaptive > build/wait-1.jsonl
build/benchmark-phone check build/wait-1
```

Choose `fixed` (the default), `model` or `adaptive`. Keep the transport
constant between policies. Each decision logs `ceiling_ms`, `observed_after_ms`,
`captures` and `observation`. The latter records immediate, ceiling, stable
or motion. A loaded page is still a precondition for scrolling. Up to eight
additional local page checks spaced 440 ms apart are logged as
`load_rechecks` outside the chosen wait. No page navigation is replayed.
See the [desktop test instructions](../desktop/README.md#control-an-android-app)
for the VM, stale tap and takeover checks.
