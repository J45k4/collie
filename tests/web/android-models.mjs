// Run with a dedicated debug emulator and its debug APK already installed.
// COLLIE_WEB=... ANDROID_SERIAL=emulator-... node tests/web/android-models.mjs
// No physical device or production CA changes. The test cert is trusted by
// one debug-only client and the proxy listens only on loopback.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { createServer } from "node:https";
import { readFileSync } from "node:fs";
import { once } from "node:events";
import { join } from "node:path";
import { randomUUID } from "node:crypto";
import { setTimeout as delay } from "node:timers/promises";
import { makeHost, message, program } from "./host.mjs";
import { fixture, limit, created, complete, glm } from "./models.mjs";

const serial = process.env.ANDROID_SERIAL;
assert.match(serial ?? "", /^emulator-\d+$/);
const adb = (args, input) => execFileSync("adb", ["-s", serial, ...args],
    { input, encoding: "utf8", stdio: ["pipe", "pipe", "pipe"], timeout: 30000 }).trim();
assert.equal(adb(["shell", "getprop", "ro.kernel.qemu"]), "1");
const pkg = "org.flexscript.collie";
const runAs = (...args) => adb(["exec-out", "run-as", pkg, ...args]);
const name = "link-" + randomUUID();
const dir = "files/test/" + name;
runAs("mkdir", "-p", "files/test");
const host = await makeHost();
let bridge, port, mapped = false, chunks = 0, drops = 0, cancels = 0, calls = 0;
const requests = [];
try {
  const local = { account: "first" }, next = { account: "second" }, go = { account: "opencode_go" };
  const config = fixture({
    [name]: [{ ...local, websocket: true, events: [created, complete("from desktop")] }],
    summary: [{ ...local, websocket: true, events: [created, complete("summary via desktop")] }],
    chunks: [{ ...local, events: [message("chunked")] }],
    tool: [{ ...local, events: [program('fn main(){syscall(1,1,"calculated42",12,0,0,0);return 0;}')] }],
    rotate: [{ ...local, events: [limit] }, { ...next, events: [message("other login")] }],
    go: [{ ...next, events: [limit] }, { ...go, events: glm("desktop GLM") }],
    drop: [{ ...go, events: glm("lost") }]
  });
  config.phone.voice = {status: 201, sdp: ["v=0", "m=audio 9 UDP/TLS/RTP/SAVPF 111", "a=sendrecv",
    "a=ice-ufrag:test", "a=ice-pwd:answer", "a=fingerprint:sha-256 12:34",
    "m=application 9 UDP/DTLS/SCTP webrtc-datachannel", "a=sctp-port:5000", ""].join("\r\n")};
  await host.start(config);
  const key = join(host.env.HOME, "key.pem"), cert = join(host.env.HOME, "cert.pem");
  execFileSync("openssl", ["req", "-x509", "-nodes", "-newkey", "rsa:2048", "-keyout", key,
    "-out", cert, "-days", "1", "-subj", "/CN=localhost", "-addext", "subjectAltName=IP:127.0.0.1"],
    { stdio: "ignore" });
  bridge = createServer({ key: readFileSync(key), cert: readFileSync(cert) }, async (req, res) => {
    try {
      assert.equal(req.method, "POST");
      assert.match(req.url, /^\/api\/models\/(pair|status|part|next|cancel|logout)$/);
      const data = [];
      for await (const bytes of req) data.push(bytes);
      const body = Buffer.concat(data);
      assert(body.length <= 65536 && !body.includes("dummy-go-credential-android-test"));
      const headers = {};
      for (const [k,v] of Object.entries(req.headers)) {
        if (k === "content-type" || k === "authorization" || k.startsWith("x-collie-")) headers[k] = v;
      }
      if (headers.authorization) assert.match(headers.authorization, /^Bearer [a-f0-9]{64}$/);
      if (req.url.endsWith("/part")) chunks++;
      if (req.url.endsWith("/cancel")) cancels++;
      const response = await fetch(host.base + req.url, { method: "POST", headers, body });
      const result = Buffer.from(await response.arrayBuffer());
      requests.push(req.url.split("/").pop() + " " + response.status);
      if (req.url.endsWith("/part") && body.includes('"session":"drop"')) {
        drops++;
        res.destroy();
        return;
      }
      if (result.includes("m=audio")) {
        // The proxy can retire a pooled connection while the caller speaks.
        // Finish the answer intact, then close without a Connection header.
        calls++;
        const socket = req.socket;
        res.once("finish", () => socket.end());
      }
      res.writeHead(response.status, { "Content-Type": response.headers.get("content-type") || "application/json" });
      res.end(result);
    } catch (error) {
      console.error("Loopback forwarding failed", error.name);
      res.destroy();
    }
  });
  bridge.listen(0, "127.0.0.1");
  await once(bridge, "listening");
  port = "tcp:" + bridge.address().port;
  adb(["reverse", "--no-rebind", port, port]);
  mapped = true;
  const setup = { session: name, desktop_account_tests: {
    cert: readFileSync(cert, "utf8"), address: "https://127.0.0.1:" + bridge.address().port,
    code: host.cli("pair", "--accounts").replace(/\s/g, "")
  }};
  adb(["shell", "-T", "run-as " + pkg + " sh -c 'cat >" + dir + ".json'"], JSON.stringify(setup));
  adb(["shell", "am", "start", "-n", pkg + "/.MainActivity", "--es", "test_case", name]);
  let report;
  for (let n = 0; n < 180 && !report; n++) {
    await delay(500);
    try { report = JSON.parse(runAs("cat", dir + ".result.json")); } catch {}
  }
  assert(report, "No Android report");
  const result = report.desktop_accounts;
  assert(result?.ok && report.ok, result?.failure || "Android link test failed");
  assert.equal(result.local_requests, 2);
  assert(chunks >= 8 && drops === 1 && cancels >= 1 && calls === 1);
  assert.equal(requests.filter(x => x === "pair 200").length, 1);
  assert(requests.includes("status 401"));
  console.log("Native Android ↔ shared desktop over HTTPS passed", { chunks, drops, cancels, local: result.local_requests });
} catch (error) {
  console.error("Loopback trace", requests.join(" · "));
  throw error;
} finally {
  if (mapped) adb(["reverse", "--remove", port]);
  if (bridge) { bridge.close(); bridge.closeAllConnections(); }
  runAs("rm", "-f", dir + ".json", dir + ".result.json");
  await host.close();
}
