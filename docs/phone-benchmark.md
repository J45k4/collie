# Android visual control experiment

For the app's current goal-based worker, see [Task delegation](delegation.md).
The fixed task and timing results below describe the separate benchmark.

On the signed-out ColliePhone36 emulator, Terra took **15.3 seconds** to finish the median run, compared with **29.4 seconds** for Astra. Asking Astra whether to delegate added a variable delay. For this short task I would keep Astra in the chat and let a faster controller perform an already authorized sequence of routine actions. Return to Astra when the screen is unexpected or the result needs review.

This is an opt-in Flexscript benchmark. It leaves the installed app, ordinary chat model, login and settings alone. The [Codex WebSocket latency test](codex-latency.md) uses the same task to compare transports.

## Results on December 16, 2026

Each run started from Android Home. The task was to open Clock, switch to Chrome, visit Hacker News, scroll down once and report the first readable story number before and after the swipe.

| Controller | Round 1 | Round 2 | Round 3 | Median |
| --- | ---: | ---: | ---: | ---: |
| Terra | 16.194 s | 15.301 s | 13.263 s | 15.301 s |
| Astra decides whether to delegate | 20.950 s | 32.881 s | 22.617 s | 22.617 s |
| Astra | 25.585 s | 29.400 s | 32.245 s | 29.400 s |

All nine completed in six model requests, with no incorrect input or extra requests observed. All reported **1 → 5**. I checked the screenshots and then independently matched the first readable line after the swipe to the fifth row of each original page. The final benchmark also checks this match during live runs. An additional Terra run passed that check in 15.065 s. It is separate from the comparison.

The three rounds ran in rotated order, first Terra / Astra / hybrid, then Astra / hybrid / Terra, then hybrid / Terra / Astra. Timing starts before the first capture and stops after the last answer and fresh-screen check. Launching the benchmark, approving sharing, resetting the test tab and post-run scoring are outside the comparison. The first round is the one in the side-by-side video.

In hybrid mode Astra started Clock and chose whether to hand the next four steps to Terra. It delegated in rounds 1 and 3. In round 2 the initial decision took 11.36 seconds and Astra kept control. Astra saw both original screenshots at the end and independently read both numbers in all three hybrid runs. No extra model call was made purely to select a controller.

## What the numbers measure

- **Matched replay.** Two passes over the same six saved frames, reversing which model went first. Both got 12/12 decisions right. Terra returned sooner in 11 pairs. The median request took 1.233 s on Terra and 2.527 s on Astra.
- **Pointing without device access.** Eight targets per model on those frames. Both hit all six labeled rectangles and declined both missing links. The median request took 1.268 s on Terra and 6.900 s on Astra. The rectangles were specified before the run and never sent to either model.
- **Interruptions.** In two separate trials an external test input pressed Home or the Android Stop overlay while the second decision was pending. Home caused the pending Chrome launch to be rejected as stale. Stop disconnected the session. Neither interruption launched Chrome.

The configurations were GPT-6.3 Astra with Collie's persistent instructions and clock, and GPT-6.1 Terra with medium reasoning and priority requested. The provider reported the default tier for both. Both used the same Collie HTTPS transport, a fresh request per decision and one 540 × 960 JPEG, except for the two-image hybrid review. Request latency measures the HTTPS call through completion, including any passive phone refresh while waiting.

These are small, supervised trials of one fixed task. The harness gave both controllers the same compact action vocabulary and a list of successful actions. Only the tap required model-selected coordinates in the live test. App launch, focused-field entry and Go used Collie's Android bridge. The swipe was fixed. No UI tree was sent to the models. These timings apply only to this control loop. General phone autonomy and normal end-to-end Collie chat latency remain untested.

The [wait timing experiment](android-adaptive-waits.md) uses the same
task and adds a model-selected delay and optional early screenshots on a
persistent WebSocket.

## Reproduce

Use the current Collie tree with the Android device sharing changes and a Linux Flexscript compiler. From the project root, build and run the offline tests.

```sh
export FLEXSCRIPT_LIB="$PWD/flexscript/libs"
build/compiler scripts/benchmark-phone.flex -o build/benchmark-phone
build/benchmark-phone check
```

**Only use a dedicated test emulator with no personal data.** The live, replay and point modes send screenshots to the signed-in Codex provider and consume quota. Live mode performs real input. Use a portrait Pixel emulator with the tested English Clock layout, signed-out Chrome open on its standard new-tab page, and the Collie device-sharing app installed. The color and geometry checks are specific to this layout. Screen changes can still occur after a check.

Choose **Share device** in Android Collie and confirm the share. Keep the Stop control available. Substitute the selected emulator serial and local ADB server port in this example. Each run needs a fresh grant and a new output directory.

```sh
umask 077
build/benchmark-phone live emulator-5642 5147 terra build/terra-run > build/terra-run.jsonl
build/benchmark-phone check build/terra-run
```

Use `astra` or `hybrid` in place of `terra` for the other policies. Normal completion goes Back once to restore the new tab and returns Home. If the run stops, check the device before starting another run. Live mode limits decisions to nine and checks a 90-second deadline before each device command. The only possible text is the fixed Hacker News URL. Model output never becomes a program.

The script waits 650, 800, 500, 1600 and 1200 ms after the five input steps. Since the WebSocket experiment, a page still loading after 1600 ms gets up to eight extra local checks, 440 ms apart, before the run stops. This never repeats navigation. The controller requests a fresh frame before dispatch, rejecting a change in at least 15% of the sampled screen or 10% of a 48 × 48 target region. A pixel counts as changed if any RGB channel differs by at least 30. A stale proposal is discarded. Confirmed actions are never automatically repeated. The row check compares the first line against each original row and rejects a missing or ambiguous match.

The following modes have no phone connection. Review the saved images numbered `1.jpg` through `6.jpg` before sending them. Replay uses one to three paired passes. A pointing label has a one-based frame number, a named target and an inclusive pixel rectangle in left, top, right, bottom order. Use an empty rectangle for an absent target. Label each new set of images before testing and keep labels out of the model prompt.

```sh
build/benchmark-phone replay build/terra-run 2 > build/replay.jsonl
printf '%s\n' '[{"frame":3,"target":"the Chrome tab switcher","box":[413,119,451,158]}]' > build/targets.json
build/benchmark-phone point build/terra-run build/targets.json > build/points.jsonl
```

The benchmark writes JSON lines with the requested and served model, observed tier, response time, validated proposals and results. Keep the screenshots and logs in ignored local storage.
