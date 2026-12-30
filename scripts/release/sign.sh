#!/usr/bin/env bash
# Keep the keystore out of the checkout, the command line and all artifacts.
set -euo pipefail
umask 077
keystore=${COLLIE_ANDROID_P12_BASE64:?Missing production keystore}
password=${COLLIE_ANDROID_PASSWORD:?Missing keystore password}
unset COLLIE_ANDROID_P12_BASE64 COLLIE_ANDROID_PASSWORD
source scripts/release/common.sh

candidate=${1:?Provide candidate directory}
out=${2:?Provide a new output directory}
[[ $VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && $VERSION_CODE =~ ^[1-9][0-9]*$ ]]
[[ $(candidate_digest "$candidate" "$VERSION") == "$CANDIDATE_SHA256" ]] || release_error "Candidate digest mismatch"
apk="collie-$VERSION-android-arm64.apk"
archive="collie-$VERSION-linux-x86_64.tar.gz"
temp=$(mktemp -d)
trap 'rm -rf -- "$temp"' EXIT
printf '%s' "$keystore" | base64 --decode > "$temp/android.p12"
unset keystore
cert=$(STORE_PASS="$password" keytool -exportcert -alias collie -storetype PKCS12 \
    -keystore "$temp/android.p12" -storepass:env STORE_PASS | sha256sum | cut -d' ' -f1)
[[ $cert == "$publisher" ]] || release_error "Signing key differs from the public update certificate"
STORE_PASS="$password" apksigner sign --ks "$temp/android.p12" --ks-type PKCS12 \
    --ks-key-alias collie --ks-pass env:STORE_PASS --v4-signing-enabled false \
    --out "$temp/$apk" "$candidate/aligned.apk"
unset password
rm -f -- "$temp/android.p12"

[[ $(apk_certificate "$temp/$apk") == "$publisher" ]] || release_error "Signed APK certificate mismatch"
[[ $(apk_version "$temp/$apk") == "$VERSION $VERSION_CODE" ]] || release_error "Signed APK version mismatch"
zipalign -c -P 16 4 "$temp/$apk"
mkdir "$out"
install -m 600 "$temp/$apk" "$candidate/$archive" "$out/"
(
    cd "$out"
    for file in "$apk" "$archive"; do
        [[ -s $file && $(stat -c %s "$file") -le 67108864 ]] || release_error "Invalid update size"
    done
    sha256sum "$apk" "$archive" > SHA256SUMS
    sha256sum --check SHA256SUMS
)
