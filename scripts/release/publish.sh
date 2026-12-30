#!/usr/bin/env bash
# Run only after signing has finished and the key has been discarded.
set -euo pipefail
source scripts/release/common.sh
out=${1:?Provide signed assets}
notes=${2:?Provide release notes}
tag=$GITHUB_REF_NAME
[[ $GITHUB_REPOSITORY == J45k4/collie && $GITHUB_EVENT_NAME == push && $GITHUB_REF_TYPE == tag ]]
[[ $VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ && ${tag#v} == "$VERSION" && -s $notes ]]
export GH_REPO="$GITHUB_REPOSITORY"
apk="collie-$VERSION-android-arm64.apk"
archive="collie-$VERSION-linux-x86_64.tar.gz"
[[ $(apk_certificate "$out/$apk") == "$publisher" ]]
[[ $(apk_version "$out/$apk") == "$VERSION $VERSION_CODE" ]]
(cd "$out" && sha256sum "$apk" "$archive" | cmp SHA256SUMS -)

check_refs() {
    local commit latest
    commit=$(git ls-remote --exit-code origin "refs/tags/$tag" "refs/tags/$tag^{}" |
        awk '/\^\{\}$/ {peeled=$1; next} {ref=$1} END {print peeled ? peeled : ref}')
    [[ $commit == "$GITHUB_SHA" ]] || release_error "Tag moved"
    latest=$(gh release view --json tagName --jq .tagName)
    [[ $latest == "$PREVIOUS_TAG" ]] || release_error "Latest release changed during build"
}

# GitHub's uploaded digests and sizes are the updater's trust inputs.
expected=$(
    for file in "$apk" "$archive" SHA256SUMS; do
        jq -cn --arg name "$file" --arg digest "sha256:$(sha256sum "$out/$file" | cut -d' ' -f1)" \
            --argjson size "$(stat -c %s "$out/$file")" '{name:$name,digest:$digest,size:$size,state:"uploaded"}'
    done | jq -s 'sort_by(.name)'
)
verify_assets() {
    jq -e --arg tag "$tag" --argjson draft "$1" --argjson expected "$expected" '
        .tagName == $tag and .isDraft == $draft and .isPrerelease == false and
        ([.assets[] | {name,size,digest,state}] | sort_by(.name)) == $expected' >/dev/null ||
        release_error "GitHub release metadata or assets differ from the verified files"
}

check_refs
# Never replace a draft or an existing public asset, even on a workflow rerun.
tags=$(gh api --paginate "repos/$GH_REPO/releases" --jq '.[].tag_name')
if grep -Fxq "$tag" <<<"$tags"; then release_error "Release or draft already exists for $tag"; fi
gh release create "$tag" --verify-tag --draft --title "Collie $VERSION" --notes-file "$notes" \
    "$out/$apk" "$out/$archive" "$out/SHA256SUMS"
fields=databaseId,tagName,isDraft,isPrerelease,assets
draft=$(gh release view "$tag" --json "$fields")
verify_assets true <<<"$draft"
id=$(jq -er .databaseId <<<"$draft")
check_refs
# Promote precisely the draft we checked.
gh api --method PATCH "repos/$GH_REPO/releases/$id" -F draft=false -f make_latest=true --jq .html_url
gh release view --json "$fields" | verify_assets false
