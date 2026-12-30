#!/usr/bin/env bash
# No network or production credentials. Check the real handoff and release
# commands against a temporary signing identity and a simulated GitHub CLI.
set -euo pipefail
umask 077
source scripts/release/common.sh
package=$(realpath "$1")
candidate=$(realpath "$2")
root=$(mktemp -d)
trap 'rm -rf -- "$root"' EXIT
reject() {
    if "$@" >"$root/rejected" 2>&1; then release_error "Unexpected success for $1"; fi
}

for tag in "$VERSION" "v$VERSION"; do
    [[ $("$package" "$tag" v0.0.0 1) == "$VERSION $VERSION_CODE" ]]
    reject "$package" "$tag" "$VERSION" "$((VERSION_CODE-1))"
    reject "$package" "$tag" 0.0.0 "$VERSION_CODE"
done
reject "$package" "$VERSION-rc1" 0.0.0 1
reject "$package" 0.0.0 0.0.0 1
echo 'PASS release tag and Android code ordering'

mkdir -p "$root/scripts" "$root/android" "$root/bin"
cp -R scripts/release "$root/scripts/"
cp android/ReleasePackage.java "$root/android/"
cd "$root"
keytool -genkeypair -alias collie -keyalg RSA -keysize 2048 -validity 1 \
    -storetype PKCS12 -keystore test.p12 -storepass rehearsal -dname CN=Rehearsal
test_cert=$(keytool -exportcert -alias collie -storetype PKCS12 -keystore test.p12 \
    -storepass rehearsal | sha256sum | cut -d' ' -f1)
export COLLIE_ANDROID_PASSWORD=rehearsal COLLIE_ANDROID_P12_BASE64
COLLIE_ANDROID_P12_BASE64=$(base64 -w0 test.p12)
reject bash scripts/release/sign.sh "$candidate" wrong-key
grep -q 'Signing key differs' rejected
sed -i "s/$publisher/$test_cert/" android/ReleasePackage.java
CANDIDATE_SHA256=invalid reject bash scripts/release/sign.sh "$candidate" changed
grep -q 'Candidate digest mismatch' rejected
bash scripts/release/sign.sh "$candidate" signed
unset COLLIE_ANDROID_P12_BASE64 COLLIE_ANDROID_PASSWORD
[[ $(apk_certificate "signed/collie-$VERSION-android-arm64.apk") == "$test_cert" ]]
echo 'PASS temporary signing, wrong-key rejection and artifact integrity'

# Limit every publication command to the local fixtures, including on tag runs.
unset GH_TOKEN GITHUB_TOKEN
export PATH="$root/bin:$PATH" GH_CONFIG_DIR="$root/gh-config"
export GITHUB_REPOSITORY=J45k4/collie GITHUB_REF_TYPE=tag GITHUB_EVENT_NAME=push
export GITHUB_REF_NAME="v$VERSION" GITHUB_SHA=fixture-commit PREVIOUS_TAG=0.0.0
cat >bin/git <<'GIT'
#!/usr/bin/env bash
set -eu
[[ $1 == ls-remote ]]
printf 'tag-object\trefs/tags/%s\n%s\trefs/tags/%s^{}\n' "$GITHUB_REF_NAME" \
    "${REMOTE_COMMIT:-$GITHUB_SHA}" "$GITHUB_REF_NAME"
GIT
cat >bin/gh <<'GH'
#!/usr/bin/env bash
set -eu
case "$1 $2 $3" in
    "release view --json")
        if [[ $4 == tagName ]]; then echo "${LATEST:-$PREVIOUS_TAG}"; else cat published; fi ;;
    "api --paginate repos/J45k4/collie/releases") echo "${EXISTING:-$PREVIOUS_TAG}" ;;
    "release create $GITHUB_REF_NAME")
        [[ $4 == --verify-tag && $5 == --draft && $8 == --notes-file && -s $9 && $# == 12 ]]
        shift 9
        for file in "$@"; do
            jq -cn --arg name "$(basename "$file")" --arg digest "sha256:$(sha256sum "$file" | cut -d' ' -f1)" \
                --argjson size "$(stat -c %s "$file")" '{name:$name,size:$size,digest:$digest,state:"uploaded"}'
        done | jq -s --arg tag "$GITHUB_REF_NAME" \
            '{databaseId:42,tagName:$tag,isDraft:true,isPrerelease:false,assets:.}' >draft ;;
    "release view $GITHUB_REF_NAME")
        if [[ -v CORRUPT ]]; then jq '.assets[0].digest="wrong"' draft; else cat draft; fi ;;
    "api --method PATCH")
        [[ $4 == repos/J45k4/collie/releases/42 && $6 == draft=false && $8 == make_latest=true ]]
        jq '.isDraft=false' draft >published ;;
    *) exit 2 ;;
esac
GH
chmod +x bin/git bin/gh
publish=(bash scripts/release/publish.sh signed "$candidate/notes.md")
GITHUB_EVENT_NAME=workflow_dispatch reject "${publish[@]}"
REMOTE_COMMIT=moved reject "${publish[@]}"
LATEST=1.0.0 reject "${publish[@]}"
EXISTING="$GITHUB_REF_NAME" reject "${publish[@]}"
[[ ! -e draft && ! -e published ]]
CORRUPT=yes reject "${publish[@]}"
[[ -s draft && ! -e published ]]
"${publish[@]}"
jq -e '.isDraft==false and (.assets | length)==3' published >/dev/null
echo 'PASS simulated draft, changed tag, stale release, duplicate, corrupt digest and publication'
