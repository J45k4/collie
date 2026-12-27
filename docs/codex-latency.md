# Codex WebSocket latency in Collie

Collie uses WebSocket by default for Codex Responses on Android, Linux desktop
and the CLI. A warm WebSocket saved **310 ms per decision** in the earlier
screenshot experiment. In the live Android test the difference between medians
was **138 ms for the whole task**. Those measurements used Terra. Normal chat
continues to use Astra with Persistent reasoning.

## What ships in Collie

Each task opens a verified TLS connection to
`wss://chatgpt.com/backend-api/codex/responses` on demand. The CLI keeps the
credential worker alive for the turn. Android and desktop workers have their
own connections. A task sends a single `response.create` at a time, with its
full validated input and `store: false`. It can reuse the connection after a
tool call, feedback or compaction. The experimental `previous_response_id`
probe below stays separate. Image generation, sign-in and guest HTTP keep
their existing transports.

The shared provider accepts Codex connection metadata before
`response.created` and checks the response ID before accepting completed
output. A task retires a connection on cancellation, failure or completion.
Before reuse it checks for a changed login and an idle gap of 45 seconds or
more. Android also checks the selected network.

If a network blocks the WebSocket upgrade, Collie can send the original POST
over HTTPS and read its SSE stream. Login rejection and rate limiting remain
visible. Once a WebSocket write starts, Collie never repeats that generation
automatically over either transport, even if it loses the connection before
the first event arrives.

## Check the production transports

Run the local tests after `./build.sh tools`. The second command also tests
the Android adapter on the JVM using the verified JARs from an Android build.
These checks use a private loopback TLS server and synthetic credentials.

```sh
build/tools/test-collie-codex-socket
build/tools/test-collie-codex-socket --android-cache build/android-dependency-cache
```

To run the packaged adapter in an existing emulator, supply the debug APK
and its ADB serial. The check uses a temporary reverse port, runs the test
class directly with `app_process` and removes the test files. The installed
app and its login stay in place.

```sh
build/tools/test-collie-codex-socket --emulator emulator-5642 --debug-apk build/debug/collie.apk
```

For a live Linux diagnostic, set `COLLIE_TRACE_TRANSPORT=1` when launching
the desktop service or running the CLI with `--stream`. A successful tool
turn reports `WebSocket opened` followed by `WebSocket reused`. These lines
contain no credentials or model content.

The [Android follow-up](android-adaptive-waits.md) holds the connection
type constant and compares fixed, model-selected and adaptive waits.

## Measurements on December 16, 2026

Each pair sent the same prompt and the same 540 × 960 JPEG to GPT-6.1 Terra. Both paths requested medium reasoning and priority. The provider reported `default` for every Terra reply. These results compare transports and cannot establish whether the provider applied Fast mode.

| Trial | Pairs | HTTPS median | WebSocket median | Faster over WebSocket |
| --- | ---: | ---: | ---: | ---: |
| First text, fresh HTTPS | 24 | 1,084.5 ms | 802 ms | 22 of 24 |
| Complete decision, fresh HTTPS | 24 | 1,181.5 ms | 871.5 ms | 21 of 24 |
| First text, reused HTTPS | 12 | 1,093 ms | 917.5 ms | 9 of 12 |
| Complete decision, reused HTTPS | 12 | 1,190 ms | 993.5 ms | 9 of 12 |

All 72 actions passed the expected action and story checks. The main test used Collie Desktop's HTTPS client, which opens a new connection per POST. WebSocket setup took 407 ms once. A separate control kept both connections open, with setup times of 40 ms for HTTPS and 501 ms for WebSocket. The control used Collie's HTTP/1.1 response reader on a single verified TLS session. Each comparison interleaved pairs in alternating order and reversed the order for each frame on the next pass. Provider load can change between runs. Compare the columns within each row.

- **First text** starts immediately before dispatch and ends at the first nonempty text delta.
- **Complete decision** ends after decoding the final JSON from a matching completed response. It includes receiving the end of the HTTP body. Local action checks and phone input follow separately. The table excludes one-time setup for reusable connections. Fresh HTTPS includes setup on each request.
- **Independent requests** use the same body, with only the `response.create` envelope added for WebSocket. They use `store: false`, one request at a time and no previous response ID. A transport failure stops the run. There is no automatic retry or fallback.

### Live Android task

Collie opened Clock, switched to signed-out Chrome, focused the address field, visited Hacker News, scrolled once and checked the first readable story. The timer includes WebSocket setup, all six requests, frame capture, input, page loading, fixed waits and fresh-screen checks. It excludes granting access and returning Home. All six runs went from story 1 to 5, confirmed by matching the top readable story after scrolling against the original screen.

| Pair | Order | Fresh HTTPS | WebSocket | Extra page checks |
| --- | --- | ---: | ---: | --- |
| 1 | WebSocket first | 13.738 s | 14.261 s | 2 on WebSocket |
| 2 | HTTPS first | 13.726 s | 11.211 s | None |
| 3 | WebSocket first | 15.254 s | 13.600 s | 3 on HTTPS |
| **Median** | | **13.738 s** | **13.600 s** | |

The WebSocket took 400–444 ms to open on each live run. With setup included, the first decision took 1,440 vs 1,220 ms, 1,195 vs 1,117 ms and 1,621 vs 1,491 ms (WebSocket vs HTTPS). The first action reached the phone later in all three pairs. The median time spent on requests including setup was 7.168 s for HTTPS and 6.810 s for WebSocket. Fixed waits alone used 4.75 s per task. Three pairs on one emulator give limited evidence about real-world speed.

The initial pilot used a single 1.6 s load check. WebSocket finished in 11.347 s. HTTPS stopped safely before the swipe because the page was still loading. Both pilot runs are excluded. The six timed runs above used the same bounded local rechecks for both transports.

### Astra continuation

A separate two-turn probe used the normal GPT-6.3 Astra persistent request with synthetic text. The first turn acknowledged a random tag. The follow-up sent only the new user message plus the [previous response ID](https://developers.openai.com/api/docs/guides/websocket-mode) on the same connection. It asserted that the tag was absent from the outgoing body and verified that Astra returned the tag exactly. No tools ran. The two replies took 8.784 s and 6.508 s. This checks continuity on a live socket. Reconnects, tool-result replay and the speed of normal chat remain untested.

## Reproduce

Start with a [configured Collie checkout](../README.md) and `build/compiler`. The pinned Flexscript revision predates the native WebSocket library. The optional builder reads four files from [the upstream module commit](https://github.com/J45k4/flexscript/commit/c6346d2ffeb88fc510d09417466eb626a4feb9d6) into a private temporary search path and removes it after compilation. There is no checkout change or automatic download. If that commit is missing from a shallow clone, fetch it first.

```sh
git -C flexscript fetch https://github.com/J45k4/flexscript.git c6346d2ffeb88fc510d09417466eb626a4feb9d6
```

Build and check without authentication or network access.

```sh
export FLEXSCRIPT_LIB="$PWD/flexscript/libs"
build/compiler scripts/build-codex-latency.flex -o build/build-codex-latency
build/build-codex-latency
probe=build/codex-latency/codex-latency
"$probe" check
```

The remaining commands send requests to the signed-in Codex account and consume quota. Use only a dedicated test emulator with no personal data. Follow the [phone benchmark setup](phone-benchmark.md) for a fresh device grant, the right emulator serial and local ADB server port. Live mode performs real input. Give each run a new output directory. Review the saved images before uploading them again with `replay` or `reuse`. The `continuation` probe uses no images.

```sh
umask 077
"$probe" live emulator-5642 5147 websocket build/ws-run > build/ws-run.jsonl
# Grant Share device again before the next live run.
"$probe" live emulator-5642 5147 https build/http-run > build/http-run.jsonl
"$probe" replay build/ws-run 4 > build/fresh.jsonl
"$probe" reuse build/ws-run 2 > build/reused.jsonl
"$probe" continuation > build/continuation.jsonl
```

Group `paired` events by `round` and `stage`. Each group has one `websocket` and one `https` or `keepalive` result. Use `first_text_ms` and `ms` for the table, `setup_ms` from the `connected` event for setup and the final `trial` event's `elapsed_ms` for live timing. Logs omit credentials, raw provider output and response IDs. Keep saved frames and logs private.
