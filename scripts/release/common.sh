#!/usr/bin/env bash
# Shared release checks. Run from the repository root with Bash.
release_error() { echo "Collie release: $*" >&2; exit 1; }

# GitHub hosts SDK 36.1.0 alongside other build tools.
export PATH="${ANDROID_HOME:?}/build-tools/36.1.0:$PATH"
publisher=$(sed -nE 's/^ *private static final String PUBLISHER = "([a-f0-9]{64})";$/\1/p' android/ReleasePackage.java)
[[ $publisher =~ ^[0-9a-f]{64}$ ]] || release_error "Missing Android publisher pin"

apk_certificate() {
    apksigner verify --print-certs "$1" | sed -nE 's/^Signer #[0-9]+ certificate SHA-256 digest: (.*)$/\1/p'
}

apk_version() {
    aapt2 dump badging "$1" |
        sed -nE "s/^package: name='org\.flexscript\.collie' versionCode='([0-9]+)' versionName='([0-9]+\.[0-9]+\.[0-9]+)'.*/\2 \1/p"
}

# Bind the three handoff files to the tested job independently of the artifact.
candidate_digest() {
    (cd "$1" && sha256sum aligned.apk "collie-$2-linux-x86_64.tar.gz" notes.md) | sha256sum | cut -d' ' -f1
}
