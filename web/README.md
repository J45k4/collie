# Collie Web

Run `collie` for the native window and `collie serve` for browser access.
Both use one executable and connect to a single background host per data
folder. Start either first. The host owns the Codex connection, Flexscript
VM, files and conversation history. Keep the computer awake and the web
service running to continue a task on your phone after closing the window.

The desktop and all paired browsers share the **active conversation**.
Changing chats in one view changes the others. A newly connected client
can see the current reply and answer a pending permission request. Pair
only trusted browsers. They can read the desktop's chat history, use the
selected model account, and approve supported actions.

In **Connection**, turn **Automatic summaries for this chat** on or off.
The host can [summarize a long ChatGPT conversation](../README.md#automatic-chat-summaries)
with one extra request even after you close the browser. The desktop and
browser share this setting.

For the [native Android app](../android/README.md#use-desktop-accounts-on-android),
choose **Settings → Account → Link Android** on the desktop. The phone
keeps its own conversations and permissions and uses the desktop only for
model requests. It has a separate pairing code and grant from browsers.

Use **Reply in thread** under a message for a side conversation. On a
phone the thread takes over the screen. Unsent drafts stay local to the
view. A browser cannot send files waiting in the desktop composer.

## Start locally

Use a configured checkout with the same Flexscript compiler and SDK as the
[desktop app](../desktop/README.md). Building requires the desktop build dependencies, including a C compiler, OpenSSL development headers and
libmicrohttpd headers (`libmicrohttpd` on Arch, `libmicrohttpd-dev` on Ubuntu).
Runtime dependencies include libmicrohttpd, OpenSSL 3, Bubblewrap and
`prlimit` from util-linux. No display server or Node installation is needed
on the host.

```sh
./build.sh web
build/collie-web/collie serve
```

Open [Collie](http://127.0.0.1:8789/) and run this in another host terminal.

```sh
build/collie-web/collie pair
```

Enter the 10 digits in the pairing screen. A code works once and expires in
10 minutes, after five incorrect guesses, or when you generate another code.
Keep it private. A paired browser can use your model account, read chats and
make decisions that grant the agent access. Only pair your own browsers.

The host uses the Linux app's existing account handling, including local
`$CODEX_HOME/auth.json` or `~/.codex/auth.json` discovery. If you have no
login yet, sign in with Codex on the host and click **Check again** in
the browser. An explicit `serve --auth /absolute/path/to/auth.json` is
also supported. Never paste the login file or a pairing code into chat.

The shared data folder is `$XDG_DATA_HOME/collie` or
`~/.local/share/collie`. A private Unix socket connects one native window
and one web server to that host. Browser grants live in `.web` outside
conversation folders. For a separate instance, pass the same
`--data /absolute/path` to the window, `serve`, `pair` and `revoke`. The
directory must be private and owned by you (mode 0700). The first client
selects the host's login options. A conflicting explicit login or fixture
is rejected instead of changing an existing host.

When upgrading an older standalone web installation, keep
`~/.local/share/collie-web` as a backup. The new server uses your desktop's
account settings and sessions. Older web-only history stays in the old
folder until you copy it. With both apps stopped and backed up, copy only
missing, non-conflicting conversation directories from the old `sessions`
folder into the shared `sessions` folder. Leave login files and browser
grants behind. Pair browsers again to grant them access to desktop chats.

## Install for your user

```sh
./build.sh web --install
systemctl --user daemon-reload
systemctl --user start collie-web
collie pair
```

The installer puts the app under `~/.local/opt/collie` and links
`~/.local/bin/collie`. The old `collie-web` command links to the same file.
The systemd user unit keeps its name `collie-web.service` and now runs
`collie serve`. Add `~/.local/bin`
to `PATH` if needed. The installer leaves activation up to you. To start
on future logins, run `systemctl --user enable collie-web`. To stop the
service and disable startup, run `systemctl --user disable --now collie-web`.
A user service follows the lifetime of your user manager. With user lingering enabled, it can start at boot before graphical login.

To upgrade, rerun the installer, reload the unit and use `systemctl --user restart collie-web`
when no turns are running. Inspect host errors with `journalctl --user -u collie-web`.

## Remote access

The listener always binds **127.0.0.1**. The default port is 8789.
Changing `--port` changes the loopback port. Changing `--origin` tells
Collie which HTTPS addresses to accept behind a proxy. It does not publish
a domain, create a certificate, open a firewall port or enable Tailscale.

### SSH

With SSH access, forward the port from a second computer.

```sh
ssh -N -L 127.0.0.1:8789:127.0.0.1:8789 user@host
```

Keep the tunnel open and visit [the forwarded app](http://127.0.0.1:8789/)
on that computer. Use the same port at both ends for the browser's Host
header. Pair as above. No extra origin is required.

### Give Collie a separate Tailscale hostname

The optional [tsnet](https://tailscale.com/docs/features/tsnet) adapter gives
Collie its own tailnet IP and name. That lets both the computer and Collie
use HTTPS port 443 on the same machine. The adapter listens on the tailnet
only and passes requests to `127.0.0.1:8789`. It leaves the computer's other
Tailscale routes alone. Keep the web server on its default loopback port.

Install Collie Web first. Building the adapter requires Go 1.27.4 or newer
on Linux. Enable MagicDNS and HTTPS in your tailnet, check that the name
`collie` is available and grant access only to trusted devices. As with other
[Tailscale HTTPS certificates](https://tailscale.com/docs/how-to/set-up-https-certificates),
the certificate name is visible in public certificate transparency logs.
The site itself stays private.

From the checkout, build the adapter and install the user unit.

```sh
mkdir -p build/collie-tailnet
(cd web/tailnet && CGO_ENABLED=0 go build -mod=readonly -trimpath -ldflags="-s -w" -o ../../build/collie-tailnet/collie-tailnet .)
install -m700 build/collie-tailnet/collie-tailnet "$HOME/.local/opt/collie/collie-tailnet"
install -Dm644 web/collie-tailnet.service "${XDG_DATA_HOME:-$HOME/.local/share}/systemd/user/collie-tailnet.service"
systemctl --user daemon-reload
```

For initial enrollment, run the following command with the adapter stopped.
Open the login link in your own browser and choose the computer's tailnet.
The command prints the assigned name and exits without serving any requests.

```sh
TS_NO_LOGS_NO_SUPPORT=true "$HOME/.local/opt/collie/collie-tailnet" --login
```

Use the assigned hostname in both lines below in `~/.config/collie-web/options`.
Create the parent directory if necessary and keep any other web options.
The adapter checks that the enrolled device matches the configured name.

```ini
COLLIE_WEB_OPTIONS="--origin https://collie.example.ts.net"
COLLIE_TAILNET_DOMAIN=collie.example.ts.net
```

When no turns are running, reload the origin and start the adapter with
Collie Web.

```sh
systemctl --user enable collie-tailnet.service
systemctl --user restart collie-web.service
systemctl --user status collie-tailnet.service
```

On an authorized device, visit `https://collie.example.ts.net/` using the
actual hostname and pair the browser as above. Direct access to port 8789
on Collie's tailnet address should fail to connect. Use only the adapter
for this identity. A general userspace Tailscale daemon can also forward
connections to other local services.

The adapter stops and starts with Collie Web. Enable `collie-web.service`
separately for automatic startup. Keep the identity directory
`${XDG_STATE_HOME:-$HOME/.local/state}/collie-tailnet` private. To renew
an expired login, stop `collie-tailnet.service`, repeat the enrollment
command and start the unit again.

To disconnect this route while keeping Collie Web available locally, run
`systemctl --user disable --now collie-tailnet.service`. To retire the
identity permanently, also remove the Collie device from the Tailscale
admin console.

### Use an extra port on the computer’s Tailscale hostname

[Tailscale Serve](https://tailscale.com/docs/features/tailscale-serve) can
provide HTTPS for the computer's full tailnet DNS name. Connect the phone
or laptop to the same tailnet and restrict access to trusted devices in
your Tailscale policy. Check `tailscale serve status` and select an unused
port. The example uses 8443. Replace the example hostname in both places
with your computer's name.

For the user service, set the following line in `~/.config/collie-web/options`
(create the parent directory if necessary).

```ini
COLLIE_WEB_OPTIONS="--origin https://machine.example.ts.net:8443"
```

For a foreground process, pass the same `--origin` argument to `serve`.
After the host has the correct origin, enable only the intended private
listener and verify the address printed by Tailscale.

```sh
systemctl --user restart collie-web
tailscale serve --bg --https=8443 http://127.0.0.1:8789
tailscale serve status
```

Open `https://machine.example.ts.net:8443/` and pair this browser.
Use `tailscale serve --https=8443 off` to remove that dedicated listener.
Other sites can keep their existing ports. Do not use Funnel for private access.

### Your own domain

You can also use `https://collie.example.com` over your private network.
Point private DNS at an HTTPS reverse proxy that is only reachable by
authorized devices, configure a certificate for that hostname and proxy
the entire origin to `http://127.0.0.1:8789` on the same host. Preserve
the original `Host` (including any non-default port), `Origin`, `Authorization`,
`Content-Type` and `X-Collie` headers. For native Android access also forward
`X-Collie-Phone`, `X-Collie-Ticket` and `X-Collie-Offset`. Keep the request
body limit at 64 KiB or higher. Allow more than 15 seconds for a
held sync request. Do not cache responses or log request bodies or tokens.
Give Collie a dedicated origin, with no other web apps sharing that origin.

Pass `--origin https://collie.example.com` to `serve`. Use an exact lowercase
HTTPS address without a path. You can repeat this option to allow both the
custom domain and the Tailscale address. Each browser origin pairs separately.

## Native Android model access

The computer and phone need the updated builds. Use a configured private
HTTPS origin and keep the service running. With multiple origins, the desktop
shows the first one. Any configured HTTPS origin for this same service works.

For a headless installation, run `collie pair --accounts` on the host. Enter
that one-time code and the HTTPS address in the native Android app under
**Accounts → Link desktop**. To revoke every phone grant and pending Android
code, run `collie revoke --accounts`. Use the same `--data` folder as the
service. Ordinary `collie pair` and `collie revoke` apply only to browsers.

The phone can spend subscription quota and sends prompt history, tool results
and attachments to the computer for inference. Its grant exposes the model
route, account count and current account label. OAuth credentials and Go keys
stay on the host. The server stores hashes for up to 16 phone grants in the
private data directory. Android keeps its grant in encrypted storage excluded
from backups. Removing a phone link leaves local phone accounts in place.

A linked phone can also use the host's ChatGPT subscription to start a
GPT-Live call. The desktop forwards the audio connection offer and up to
eight recent chat messages to OpenAI. Audio and live captions travel
directly between the phone and OpenAI. Revoking the grant prevents new
requests. End an established call on the phone to close its media connection.

The native client checks availability before sending the prompt. It uploads
larger requests in ordered parts, then reads batches of model events. Tickets
belong to one grant. Cancellation, revocation and an abandoned request stop
the host exchange. The linked route accepts no browser commands and never
runs the phone’s tool calls on the computer.

## Access and boundaries

- **Connection → Disconnect this browser** removes the current grant.
  `collie revoke` on the host invalidates all browser grants and pending browser codes.
  A browser will need to pair again. Disconnecting leaves running tasks alone.
- The browser stores a random bearer token in origin-scoped storage.
  **Remember this browser** stays signed in until you disconnect or run `collie revoke`. Uncheck it for tab session
  storage with a 12-hour maximum. At most 16 grants are kept. Pairing
  codes and browser tokens are stored as hashes on the host.
- The web API accepts a limited set of chat actions. It uses the Linux
  service's permission prompts. **Allow** and **Deny** persist in that
  conversation for the agent and its workers. **Stop task** cancels the
  request without saving a permission decision. When tasks are idle,
  open the lock icon in the header or **Connection** and choose **Ask again**
  to clear a decision for this conversation.
- The web version supports text, streaming replies, activity,
  message threads, chat history, program pause/resume, cancellation,
  permission decisions, and isolated guest Firefox container browsing with live
  screen streaming and manual control. Host Linux app launching, saved Firefox
  profiles, Android sharing, camera and desktop streaming, file pickers,
  account import and administrator prompts stay outside the web interface.

## Verification

Run the following after building. The checks start temporary loopback
hosts with synthetic model events and temporary home directories.

```sh
node tests/web/api.mjs
node tests/web/proxy.mjs
node tests/web/shared.mjs
node tests/web/models.mjs
```

For the native end-to-end check, install the debug APK on a dedicated Android
emulator and run `ANDROID_SERIAL=emulator-5554 node tests/web/android-models.mjs`
with its actual serial. The test starts a temporary private HTTPS listener,
uses an emulator-only reverse port and synthetic logins, and trusts its test
certificate only in the debug test client. Set `COLLIE_WEB` to the freshly
built `collie` executable when using a non-default output folder.

For the optional Tailscale adapter, test request forwarding, rejected
destinations and private state handling without enrolling a device.

```sh
(cd web/tailnet && CGO_ENABLED=0 go test -mod=readonly ./...)
```

The API, proxy and handoff tests use Node 20+ and the `openssl` CLI.
The handoff test also uses SDL's dummy video driver. It runs the native UI
against the same temporary host, with no display server or model credentials. The optional visual and
interaction tests use `playwright-core` and Chromium. Set `COLLIE_PLAYWRIGHT`
to the absolute module entry point if it is outside local package resolution.
Set `CHROMIUM` to override `/usr/bin/chromium`.

```sh
COLLIE_SCREENSHOTS=build/web-screens node tests/web/browser.mjs
```
