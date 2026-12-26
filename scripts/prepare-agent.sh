#!/bin/sh
# Keep the renderer/compiler checkout intact. Only the agent modules come
# from this independent SDK revision.
set -eu
cd "$(dirname -- "$0")/.."
read -r revision < flexscript-agent.rev
case "$revision" in ''|*[!0-9a-f]*) echo 'Invalid agent revision' >&2; exit 1 ;; esac
[ "${#revision}" -eq 40 ] || { echo 'Invalid agent revision' >&2; exit 1; }
dest="build/agent-$revision"
if [ ! -f "$dest/libs/agent/host-loop.flex" ]; then
    repo=
    for candidate in "${FLEXSCRIPT_AGENT_REPO:-}" ../flexscript flexscript build/agent-source; do
        if [ -n "$candidate" ] && git -C "$candidate" cat-file -e "$revision:libs/agent/host-loop.flex" 2>/dev/null; then
            repo=$candidate
            break
        fi
    done
    [ -n "$repo" ] || { echo "Missing Flexscript agent $revision. Set FLEXSCRIPT_AGENT_REPO to a checkout containing it." >&2; exit 1; }
    mkdir -p build
    stage=$(mktemp -d build/.agent-XXXXXXXX)
    trap 'rm -rf -- "$stage"' EXIT
    git -C "$repo" archive "$revision" libs/agent | tar -xf - -C "$stage"
    [ -f "$stage/libs/agent/host-loop.flex" ]
    mv -T "$stage" "$dest" 2>/dev/null || [ -f "$dest/libs/agent/host-loop.flex" ]
fi
ln -sfnT "agent-$revision/libs/agent" build/agent
printf '%s\n' "$revision" > build/agent-revision
