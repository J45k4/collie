# App updates

The Android and Linux apps check the [latest stable Collie release](https://github.com/J45k4/collie/releases/latest)
on GitHub about once a day while open. Android starts automatic downloads
on unmetered connections. Checks run separately from your conversations
and use no chat account or model quota.

While the update downloads, a thin line along the bottom of the chat’s
top bar tracks the bytes received. A percentage appears beside the
controls when there’s room. You can keep chatting during the download.

After the download passes verification, a card in the main chat lets you
choose **Install** or **Later**. On Linux the card waits until the chat
is idle. **Later** hides it for that download, even after a restart.
You can still install it from **App updates**.

| App | Where to find App updates |
|---|---|
| Android | Open **⋮** and scroll down |
| Linux desktop | Open **Settings → Model & context** (**Model** in narrow windows) |

Use **Auto-download** to turn automatic checks and downloads off or on.
**Check now** also works when automatic checks are off. On Android this
can use mobile data. If a check fails, Collie retries in about an hour
when automatic checks are on.

Version 0.0.1 predates this feature. [Install 0.0.7](../CHANGELOG.md#007)
manually once to start receiving future releases.

## Android

Use the public ARM64 APK. When you tap **Install…**, Android may ask you
to allow installs from Collie. Confirm **Update** in the Android installer
to finish. Starting in 0.0.6, you can install with a browser or mini-app
open, even during a reply. Collie saves text drafts and keeps imported
attachments with the chat. Installing closes Collie, including open tabs,
and can interrupt active tasks. Cancelling leaves the current app installed.

If an older public build asks you to finish tasks or remove attachments,
download the [latest public APK](https://github.com/J45k4/collie/releases/latest)
and choose **Update** in Android. Keep the existing app installed.

The public APK must match the installed app’s package name and public
signing certificate and have a higher Android version code. A privately
signed or development build shows a message and skips the public feed.
To keep its data, update that installation with an APK signed using its
original key. Uninstalling the app can erase local chats and accounts.

## Linux desktop and Collie Web

Use a user-owned installation in `~/.local/opt/collie` or keep the
extracted release’s original `collie-X.Y.Z-linux-x86_64` directory name.
The directory must be writable by you alone and its parent must allow
creating and renaming directories. The updater uses `/usr/bin/curl` and
`libarchive.so.13`. Update managed installations through their original
package manager.

**Install** exchanges the complete application directory with the staged
bundle in one operation. It leaves the old files in a sibling directory
named `.collie-previous-<version>-<id>`. The application launcher and
local Tailscale helper are preserved. Your chat data lives separately.

Reopen Collie to run the new desktop version. If you run Collie Web,
restart its service when idle to load the new host. The update leaves
running sessions alone. Only the local desktop window offers installation.

## Release checks

Both apps use [GitHub’s latest release API](https://docs.github.com/en/rest/releases/releases#get-the-latest-release).
They require a newer stable `X.Y.Z` version, a matching uploaded asset
under `J45k4/collie`, its exact size and its [SHA-256 digest](https://docs.github.com/en/rest/releases/assets#get-a-release-asset).
They check the bytes again at install time. Android also checks the APK
signer against the public certificate in [ReleasePackage.java](../android/ReleasePackage.java).
Linux validates the archive’s contents and trusts GitHub over HTTPS for
the digest. It does not have a separate publisher signature.

## Publishing a stable version

Pushing a new version tag to `J45k4/collie` starts the
[Collie workflow](../.github/workflows/collie.yml). A push to `master`
alone runs the tests. Pull requests and manual runs cannot publish.

1. Increase the stable version and Android version code in
   [lib/version.flex](../lib/version.flex). Add a `## X.Y.Z` section to
   [CHANGELOG.md](../CHANGELOG.md) with the public release notes.
2. Push the changes to `master`. Wait for the tests and verify the
   commit you want to ship. For a full rehearsal, use **Actions → Collie
   → Run workflow** and enable **rehearse_release**, or run
   `gh workflow run collie.yml --ref master -f rehearse_release=true`.
   This also works for the current version. It builds both packages,
   tests the artifact transfer, signs with a disposable key and simulates
   the GitHub release locally on the runner.
3. Tag that commit with the exact version, optionally prefixed with `v`.
   For example, after preparing 0.0.8, run
   `git tag -a 0.0.8 <commit> -m "Collie 0.0.8"` and
   `git push origin refs/tags/0.0.8`. **This publishes automatically.**

The workflow requires a commit in `master` history and compares both
version numbers against the latest signed public APK. It tests the
Linux archive with Collie's own installer and checks the Android package
and signing certificate. A separate job uploads exactly three files to
a draft, checks GitHub's sizes and SHA-256 digests, then publishes it as
the latest stable release.

- `collie-X.Y.Z-android-arm64.apk`
- `collie-X.Y.Z-linux-x86_64.tar.gz`
- `SHA256SUMS`

The temporary Actions artifact contains an **unsigned** APK. Download
the signed APK from the [release page](https://github.com/J45k4/collie/releases/latest).
If publication fails, inspect the run and any draft before retrying.
The workflow refuses to replace an existing release or draft. Remove
only a confirmed failed draft before rerunning. If the one-day candidate
artifact has expired, rerun all jobs for the original tag.

### Signing configuration

The `collie-release` [GitHub environment](https://docs.github.com/en/actions/reference/workflows-and-actions/deployments-and-environments)
accepts only tags matching `[0-9]*.[0-9]*.[0-9]*` or
`v[0-9]*.[0-9]*.[0-9]*`. Keep access to release tags and workflow edits
restricted to trusted maintainers. Only the signing step receives the
environment secrets `COLLIE_ANDROID_P12_BASE64` (base64 of the public
release PKCS12 keystore, alias `collie`) and `COLLIE_ANDROID_PASSWORD`.
Keep backups outside GitHub. Private device keys stay local.

Run `build/tools/test-collie-updates` after `./build.sh tools` to check
version selection, verification and installation using offline fixtures.
