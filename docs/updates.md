# App updates

The Android and Linux apps check the [latest stable Collie release](https://github.com/J45k4/collie/releases/latest)
on GitHub about once a day while open. Android starts automatic downloads
on unmetered connections. Checks run separately from your conversations
and use no chat account or model quota.

While the update downloads, a thin line along the bottom of the chat’s
top bar tracks the bytes received. A percentage appears beside the
controls when there’s room. You can keep chatting during the download.

After the download passes verification, a card in the main chat lets you
choose **Install** or **Later**. Collie waits until the chat is idle to
show the card. **Later** hides it for that download, even after a restart.
You can still install it from **App updates**.

| App | Where to find App updates |
|---|---|
| Android | Open **⋮** and scroll down |
| Linux desktop | Open **Settings → Model & context** (**Model** in narrow windows) |

Use **Auto-download** to turn automatic checks and downloads off or on.
**Check now** also works when automatic checks are off. On Android this
can use mobile data. If a check fails, Collie retries in about an hour
when automatic checks are on.

Version 0.0.1 predates this feature. [Install 0.0.2](../CHANGELOG.md#002)
manually once to start receiving future releases.

## Android

Use the public ARM64 APK. When you tap **Install…**, Android may ask you
to allow installs from Collie. Confirm **Update** in the Android installer
to finish. Cancelling leaves the current app installed. Save or send
pending attachments and finish active tasks first. Collie saves text
drafts before asking Android to update.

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

For each new release, increase both values in [lib/version.flex](../lib/version.flex).
Publish the stable tag `X.Y.Z` or `vX.Y.Z` with
`collie-X.Y.Z-linux-x86_64.tar.gz` and `collie-X.Y.Z-android-arm64.apk`
using the same public Android signing key. Keep each file at or below
64 MiB. Run `build/tools/test-collie-updates` after `./build.sh tools`
to check version selection, verification and installation in a temporary
directory without contacting GitHub.
