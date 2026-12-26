# Standalone Collie extraction

The application was extracted from Flexscript revision `d98c05f3a7de693442c5ea532ce515524f9e206c`.
`source-map.json` records each original path, destination and the SHA-256 of its
working-tree bytes. The pending change in `adapters/workspace.flex` was carried
across unchanged except for its SDK import path. The extraction preserves the original Flexscript history; this repository
records the source paths and working-tree hashes for provenance. The source
map is a historical record. Its Python paths refer to the extraction snapshot.
The current app, tests, demo and tooling use compiled entry points. Run
`./build.sh tools` to build the commands documented in this checkout.

## Ownership

Collie owns its session and provider adapters, permissions and automatic review policy,
UI screens, CLI, desktop and Android hosts, guest-facing tools, branding,
application tests, build generators, packaging and application benchmark workloads.
Flexscript owns the agent loop, compiler, interpreter/JIT, VM, FlexDB, networking, images,
TUI/GUI/UI primitives and generic language/library tests. Shared tests were split
so Flexscript's compiler tool registry and CI do not require a Collie checkout.
Generic JSON fixture utilities and neutral image fixtures now live in Flexscript.

## Dependency and build contract

`flexscript.lock` pins the SDK Git revision. `./configure` checks the ignored
`flexscript/` checkout in place or links an external checkout selected with
`--sdk PATH`. Use `--allow-sdk-mismatch` to select a different revision.
The script reports local SDK edits and leaves them intact. CI checks out
the pinned revision directly in `flexscript/`.

`flexscript-agent.rev` pins the shared agent modules independently.
`scripts/prepare-agent.sh` extracts those modules from Git under `build/agent`.
`core/agent-loop.flex` adapts Collie's verified provider items to the SDK.
`core/session-agent.flex` stores the SDK checkpoint alongside the session
and reattaches the existing message history when a host resumes a turn.

The CLI and embedded desktop/Android engines consume the same SDK. Source
assembly still flattens the compiler and adapts its allocation, cancellation and
host-call entry points. Android's allowlist accepts only the Collie source root
and the configured SDK root after canonicalizing paths. No reverse application
imports or compatibility links are installed in Flexscript.

The shell scripts are configuration/bootstrap conveniences. Actual app builders
remain Flexscript, and the packaged desktop works without Python or shell launchers.
The Android package ID remains `org.flexscript.collie`; this migration does not
install an APK or change signing credentials or user data.

## Native commands

Run `./build.sh tools` after changing a test or helper. Each entry point in
`scripts/` and `scripts/fixtures/` produces an executable of the same name
under `build/tools/`. Shared support stays in `scripts/lib/`. The PTY suite
builds as `test-tui`, and the recording example builds as `collie-linux-demo`.
The shared thread checks use `test-collie-threads`. Use
`test-collie-threads-desktop` for rendered conversations and draft recovery.

The desktop tests now drive the compiled service directly. The standalone
test rebuilds the package with only the native compiler toolchain in its
search path and runs it from a temporary directory. The disposable desktop
uses the compiled `container-start` and the [version 2 image](../desktop/README.md#container-desktop).
Android's [virtual peers](../android/README.md) run on the host.

## Subsequent SDK work

This is the repository extraction, not a new embedding ABI. A follow-up should
replace compiler-source rewriting with explicit compile/execute/cancel/host-call
interfaces; split generic VM snapshot mechanics out of the current Collie
checkpoint adapter; and package the reusable Android widget renderer separately
from its current application package and callbacks. Those adapters remain with
Collie in this first pass to preserve the existing runtime behavior. Compiler,
VM and existing reusable libraries have not been forked into this repository.

## Validation at extraction

The extraction was checked with the CLI suite, shared UI/core tests, Android
ARM64 native builds and QEMU worker/continuation tests, desktop workspace/docking
checks, and a packaged desktop run with Python absent from PATH. Flexscript's
portable UI, native widget, browser and generic tool checks pass independently.
The separate repository also builds its desktop and all 76 tools against the
pinned SDK revision in a separate checkout with no `apps/collie` source directory.
The offline PTY suite passes from the new repository.

At extraction, the CLI `--vm` suite exposed a database-program failure
(`exit_code: 4`) in both checkouts. On 2026-12-16 the current native CLI
passed all 177 checks with `--vm`, and the native PTY suite passed too.
Bubblewrap tests need a host environment where user namespaces are available.
