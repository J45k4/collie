#!/usr/bin/env bash
# Assemble a fresh candidate without any production credentials.
set -euo pipefail
source scripts/release/common.sh
out=${1:?Provide a new output directory}
tag=${2:?Provide a version tag or rehearse}
previous=${3:?Provide the latest published tag}
old_apk=${4:?Provide the latest public APK}
[[ $(apk_certificate "$old_apk") == "$publisher" ]] || release_error "Previous APK signature mismatch"
read -r old_version old_code < <(apk_version "$old_apk")
[[ $old_version == "${previous#v}" ]] || release_error "Previous APK version mismatch"

mkdir "$out"
out=$(realpath "$out")
candidate="$out/candidate"
mkdir "$candidate"
build/compiler scripts/release/package.flex -o "$out/package"
read -r version code < <("$out/package" "$tag" "$previous" "$old_code")
awk -v section="## $version" '
    /^## / { if (capture) exit; capture = $0 == section; next }
    capture { print }
' CHANGELOG.md > "$candidate/notes.md"
grep -q '[[:alnum:]]' "$candidate/notes.md" || release_error "Missing changelog entry for $version"

# The test tree also contains fixtures, screenshots and generated source.
# Use a clean build for packaging and have the actual updater parse it.
build/compiler desktop/build.flex -o "$out/build-desktop"
"$out/build-desktop" --compiler build/compiler --out "$out/desktop"
"$out/package" "$out"
for app in collie collie-web; do
    [[ $("$out/collie-$version-linux-x86_64/$app" --version) == "Collie $version" ]]
done

build/compiler scripts/build-collie-android.flex -o "$out/build-android"
android=("$out/build-android" --compiler build/compiler --sdk "$ANDROID_HOME" --java-home "$JAVA_HOME"
         --ndk "${ANDROID_NDK_HOME:-$ANDROID_HOME/ndk/27.3.13750724}")
"${android[@]}" --debug --out "$out/debug"
"${android[@]}" --offline --out "$out/release"
build/compiler scripts/test-collie-android-packaging.flex -o "$out/check-apk"
"$out/check-apk" --debug "$out/debug/collie.apk" --release "$out/release/collie.apk" \
    --aapt2 "$ANDROID_HOME/build-tools/36.1.0/aapt2"
build/compiler scripts/test-collie-voice-android.flex -o "$out/check-voice"
"$out/check-voice" --out "$out/debug" --sdk "$ANDROID_HOME" --java-home "$JAVA_HOME" --build-only
# Only the aligned, unsigned release payload crosses into the signing job.
install -m 600 "$out/release/aligned.apk" "$candidate/aligned.apk"
[[ $(apk_version "$candidate/aligned.apk") == "$version $code" ]]
digest=$(candidate_digest "$candidate" "$version")
printf 'version=%s\ncode=%s\nprevious=%s\ndigest=%s\n' "$version" "$code" "$previous" "$digest" >> "${GITHUB_OUTPUT:-/dev/stdout}"
