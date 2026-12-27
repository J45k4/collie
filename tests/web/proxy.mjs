// An isolated HTTPS reverse proxy. Test the public Host and Origin seen by
// Collie without touching DNS, Tailscale, a provider login or a real certificate.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { once } from "node:events";
import { readFileSync } from "node:fs";
import { request as forward } from "node:http";
import { createServer, request } from "node:https";
import { join } from "node:path";
import { makeHost } from "./host.mjs";

const host = await makeHost();
const primary = "collie.example.test";
const other = "machine.example.test:8443";
let cert, proxy;
function via(address, path, body, grant, origin = "https://" + address) {
  return new Promise((resolve, reject) => {
    const req = request({
      hostname: "127.0.0.1", port: proxy.address().port, ca: cert, servername: address.split(":")[0],
      path, method: body ? "POST" : "GET",
      headers: { Host: address, Origin: origin, "X-Collie": "1", "Content-Type": "application/json",
        ...(grant && { Authorization: "Bearer " + grant }) }
    }, res => {
      let text = "";
      res.setEncoding("utf8").on("data", data => { text += data; });
      res.on("end", () => resolve({ status: res.statusCode, text }));
    });
    req.on("error", reject);
    req.end(body ? JSON.stringify(body) : undefined);
  });
}

try {
  const keyFile = join(host.data, "../key.pem");
  const certFile = join(host.data, "../certificate.pem");
  execFileSync("openssl", ["req", "-x509", "-nodes", "-newkey", "ec",
    "-pkeyopt", "ec_paramgen_curve:prime256v1", "-days", "1",
    "-subj", "/CN=" + primary, "-addext", "subjectAltName=DNS:collie.example.test,DNS:machine.example.test",
    "-keyout", keyFile, "-out", certFile], { stdio: "pipe" });
  cert = readFileSync(certFile);
  await host.start(null, ["--origin", "https://" + primary + ":443", "--origin", "https://" + other]);
  proxy = createServer({ cert, key: readFileSync(keyFile) }, (incoming, outgoing) => {
    const upstream = forward(host.base + incoming.url, { method: incoming.method, headers: incoming.headers }, response => {
      outgoing.writeHead(response.statusCode, response.headers);
      response.pipe(outgoing);
    });
    upstream.on("error", () => outgoing.destroy());
    incoming.pipe(upstream);
  });
  proxy.listen(0, "127.0.0.1");
  await once(proxy, "listening");
  assert.equal((await via(primary, "/")).status, 200);
  assert.equal((await via(other, "/")).status, 200);
  assert.equal((await via("machine.example.test", "/")).status, 403);
  const code = host.code();
  assert.equal((await via(primary, "/api/pair", { code }, null, "https://" + other)).status, 403);
  const paired = await via(primary, "/api/pair", { code });
  assert.equal(paired.status, 200);
  const token = JSON.parse(paired.text).token;
  const snapshot = await via(primary, "/api/sync", {}, token);
  assert.equal(snapshot.status, 200);
  assert.equal(JSON.parse(snapshot.text).state.authenticated, false);
  assert.equal((await via(other, "/api/sync", {})).status, 401);
  assert.equal((await via(primary, "/api/logout", {}, token)).status, 200);
  assert.equal((await via(primary, "/api/sync", {}, token)).status, 401);
  console.log("PASS HTTPS reverse proxy, two allowed origins, cross-origin rejection and logout");
} finally {
  proxy?.close();
  await host.close();
}
