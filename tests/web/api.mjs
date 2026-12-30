// Run with "node tests/web/api.mjs" after ./build.sh web.
import assert from "node:assert/strict";
import { existsSync, mkdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { get } from "node:http";
import { once } from "node:events";
import { createServer } from "node:net";
import { join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { makeHost, message, streaming, program, usageLimit } from "./host.mjs";

const host = await makeHost();
const { base, data, post, request } = host;
let token;

function withHost(address) {
  return new Promise((resolve, reject) => {
    get(base, { headers: { Host: address } }, response => {
      response.resume();
      resolve(response.statusCode);
    }).on("error", reject);
  });
}

function sync(s = {}) {
  const { run, revision, menu, history } = s;
  return post("sync", { run, revision, menu, history, count: s.cards?.length }, token);
}

function command(s, action, fields = {}, status = 202) {
  return post("command", { run: s.run, edit: s.edit, session: s.state.session_id, action, ...fields }, token, status);
}

async function until(predicate) {
  const deadline = Date.now() + 10000;
  let s;
  do {
    s = await sync();
    if (predicate(s) && !s.state.pending) return s;
    await delay(50);
  } while (Date.now() < deadline);
  throw new Error("Missing state for " + predicate + " " + JSON.stringify(s).slice(-1000));
}

async function access() {
  const page = await fetch(base);
  assert.equal(page.status, 200);
  assert.match(page.headers.get("content-security-policy"), /frame-ancestors 'none'/);
  assert.equal(page.headers.get("cache-control"), "no-store");
  assert.doesNotMatch(await page.text(), /auth\.json|session_id/);
  assert.equal(await withHost("wrong.invalid"), 403);
  assert.equal(await withHost("localhost:" + host.port), 200);
  assert.equal((await fetch(base + "/.web/browsers.json")).status, 404);
  assert.equal((await request("pair", {}, null, { Origin: "https://wrong.invalid" })).status, 403);
  assert.equal((await request("pair", {}, null, { "X-Collie": "" })).status, 403);
  await post("sync", {}, null, 401);
  await post("command", { action: "new" }, "0".repeat(64), 401);
  const old = host.code();
  const code = host.code();
  assert.match(code, /^\d{10}$/);
  await post("pair", { code: old }, null, 401);
  await post("pair", { code }, null, 429);
  await delay(800);
  token = (await post("pair", { code, remember: true })).token;
  assert.ok(/^[a-f0-9]{64}$/.test(token));
  const records = readFileSync(join(data, ".web/browsers.json"), "utf8");
  assert.ok(!records.includes(token) && !host.logs().includes(token) && !host.logs().includes(code));
  assert.equal(JSON.parse(records)[0].expires, 0);
  assert.equal(statSync(data).mode & 0o777, 0o700);
  assert.equal(statSync(join(data, ".web/browsers.json")).mode & 0o077, 0);
  assert.equal((await request("sync", {}, token, { "Content-Type": "text/plain" })).status, 403);
  assert.equal((await request("sync", {}, token, { "Sec-Fetch-Site": "cross-site" })).status, 403);
  await post("sync", "invalid", token, 400);
  const first = await sync();
  assert.equal(first.state.authenticated, true);
  assert.equal(first.state.idle_summary_disabled, false);
  await command(first, "idle_summary_setting", { disabled: "no" }, 409);
  await command(first, "idle_summary_setting", { disabled: true });
  const disabled = await until(s => s.state.idle_summary_disabled);
  await command(disabled, "idle_summary_setting", { disabled: false });
  await until(s => s.state.idle_summary_disabled === false);
  assert.deepEqual(first.cards, []);
  assert.doesNotMatch(JSON.stringify(first), /auth\.json|auth_file|accounts|workspace|accounts\.json|login_view|\.web\/|settings|permissions/);
  await delay(800);
  await post("pair", { code }, null, 401);
  console.log("PASS origin checks, one-time pairing, protected state and private files");
}

async function conversation() {
  const initial = await sync();
  const text = "こんにちは ✨";
  await command(initial, "send", { text, thread: 123 }, 409);
  await command(initial, "send", { text, thread: -1 }, 409);
  await command(initial, "open", { id: "../settings" }, 409);
  await command(initial, "send", { text: " ", thread: 0 }, 409);
  await command(initial, "send", { text: "x".repeat(32001), thread: 0 }, 409);
  await command(initial, "admin_decision", { allowed: true }, 409);
  await command(initial, "upload", { path: "x" }, 409);
  const held = sync(initial);
  const duplicate = await Promise.all([0, 1].map(() => request("command", {
    run: initial.run, edit: initial.edit, session: initial.state.session_id,
    action: "send", text, thread: 0, kind: "open_session", attachments: [{ path: "x" }]
  }, token)));
  assert.deepEqual(duplicate.map(r => r.status).sort(), [202, 409]);
  assert.ok((await held).revision > initial.revision);
  const ready = await until(s => !s.state.busy && s.cards.length === 2);
  assert.equal(ready.cards[0].text, text);
  assert.equal(ready.cards[1].text, "Hello!");
  assert.equal(ready.cards[1].id, 2);
  await command(initial, "new", {}, 409);
  await command(ready, "send", { text: "In a thread", thread: 2 });
  const reply = await until(s => !s.state.busy && s.cards.length === 4);
  assert.equal(reply.cards[2].thread_id, 2);
  assert.equal(reply.cards[3].thread_id, 2);
  const delta = await sync(ready);
  assert.equal(delta.offset, 2);
  assert.deepEqual(delta.cards, reply.cards.slice(2));
  await command(reply, "send", { text, thread: 3 }, 409);
  await command(reply, "new");
  const second = await until(s => s.state.session_id && s.state.session_id !== ready.state.session_id);
  assert.deepEqual(second.cards, []);
  assert.equal(second.sessions.length, 2);
  await command(second, "open", { id: ready.state.session_id });
  const opened = await until(s => s.state.session_id === ready.state.session_id);
  assert.deepEqual(opened.cards, reply.cards);
  await host.start([message("Restarted")]);
  const restarted = await until(s => s.state.session_id === ready.state.session_id);
  assert.notEqual(opened.run, restarted.run);
  assert.deepEqual(restarted.cards, opened.cards);
  await command(opened, "new", {}, 409);
  console.log("PASS live updates, duplicate rejection, thread replies, chat switching and restart");
}

async function permissions() {
  await host.start([program('fn main(){return !fs_write("web.txt",db_text("A real write"));}'), message("Saved")]);
  const ready = await sync();
  await command(ready, "send", { text: "Write a file", thread: 0 });
  const question = await until(s => s.state.permission_request?.request_id);
  const { key, request_id: id, can_allow } = question.state.permission_request;
  assert.equal(key, "files_write");
  assert.ok(can_allow);
  const file = join(data, "sessions", ready.state.session_id, "files/web.txt");
  assert.ok(!existsSync(file));
  await command(question, "permission", { id: id + 1, key, choice: "allow" }, 409);
  await command(question, "permission", { id, key: "history", choice: "allow" }, 409);
  await command(question, "permission", { id, key, choice: "allow" });
  const saved = await until(s => !s.state.busy && s.cards.at(-1)?.text === "Saved");
  assert.ok(!saved.state.permission_request?.request_id);
  assert.equal(readFileSync(file, "utf8"), "A real write");
  await command(saved, "permission", { id, key, choice: "allow" }, 409);
  assert.ok(saved.state.grants.some(g => g.key === key && g.allowed));
  await command(saved, "ask_again", { key: "approval_reviewer" }, 409);
  await command(saved, "ask_again", { key, allowed: true });
  await until(s => !s.state.grants.some(g => g.key === key));
  await host.start([program('fn main(){return !fs_write("denied.txt",db_text("No"));}'), message("Denied")]);
  await command(await sync(), "send", { text: "Check permission again", thread: 0 });
  const again = await until(s => s.state.permission_request?.request_id);
  await command(again, "permission", { id: again.state.permission_request.request_id, key, choice: "deny" });
  const denied = await until(s => !s.state.busy && s.state.grants.some(g => g.key === key && !g.allowed));
  assert.ok(!existsSync(join(data, "sessions", denied.state.session_id, "files/denied.txt")));
  console.log("PASS real VM program, approval, saved decision reset, new prompt and denial");
}

async function checkpoint() {
  // Keep the local read pending until the VM's script deadline expires.
  const peer = createServer(socket => socket.on("error", () => {}));
  peer.listen(0, "127.0.0.1");
  await once(peer, "listening");
  try {
    const source = '// collie: 250ms pause\nfn main(){let c=net_tcp_connect("default","127.0.0.1",' +
      peer.address().port + ',1000);if !c{return 9;}device_read(db_word(c),1,350);return 0;}';
    const sequence = [program(source), message("Program resumed")];
    await host.start(sequence);
    await command(await sync(), "send", { text: "Pause the program", thread: 0 });
    const question = await until(s => s.state.permission_request?.request_id);
    const { key, request_id: id } = question.state.permission_request;
    assert.equal(key, "network");
    await command(question, "permission", { id, key, choice: "allow" });
    const paused = await until(s => !s.state.busy && s.state.script_paused);
    assert.ok(paused.state.continuation);
    await command(paused, "send", { text: "Blocked", thread: 0 }, 409);
    await host.start(sequence);
    const restored = await sync();
    assert.ok(restored.state.continuation);
    await command(restored, "resume");
    const finished = await until(s => !s.state.busy && s.cards.at(-1)?.text === "Program resumed");
    assert.ok(!finished.state.continuation);
    await host.start([program(source), message("Discarded")]);
    await command(await sync(), "send", { text: "Stop this one", thread: 0 });
    const next = await until(s => !s.state.busy && s.state.script_paused);
    await command(next, "discard");
    await until(s => !s.state.busy && !s.state.continuation);
    console.log("PASS paused program survives server restart, resumes or is discarded");
  } finally { peer.close(); }
}

async function steering() {
  await host.start([streaming("Partial", "Partial reply superseded", 250), message("Used new guidance")]);
  const ready = await sync();
  await command(ready, "steer", { text: "Stale", thread: 0 }, 409);
  const count = ready.cards.length;
  await command(ready, "send", { text: "Plan", thread: 0 });
  const busy = await until(s => s.state.busy && s.state.stream === "Partial");
  assert.equal(busy.state.can_steer, true);
  assert.ok(!JSON.stringify(busy).includes("steer_id"));
  await command(busy, "steer", { text: "Wrong thread", thread: 1 }, 409);
  await command(busy, "steer", { text: "No thread" }, 409);
  await command(busy, "steer", { text: "   ", thread: 0 }, 409);
  await command(busy, "steer", { text: "Use green", thread: 0 });
  await command(busy, "steer", { text: "Duplicate", thread: 0 }, 409);
  const idle = await until(s => !s.state.busy && s.cards.at(-1)?.text === "Used new guidance");
  assert.equal(idle.state.can_steer, false);
  assert.ok(!idle.state.stream);
  assert.deepEqual(idle.cards.slice(count).filter(c => ["assistant","user"].includes(c.kind)).map(c => c.text),
    ["Plan", "Use green", "Used new guidance"]);
  console.log("PASS steer a live reply, discard stale output and reject duplicate and wrong-thread updates");
}

async function cancelAndUnpair() {
  await host.start([streaming("Partial", "Partial reply finished", 250)]);
  const ready = await sync();
  await command(ready, "send", { text: "Count", thread: 0 });
  const busy = await until(s => s.state.busy && s.state.stream === "Partial");
  await command(busy, "cancel");
  const idle = await until(s => !s.state.busy);
  assert.ok(!idle.cards.some(c => c.text === "Partial reply finished"));
  const other = (await post("pair", { code: host.code() })).token;
  const grantRows = JSON.parse(readFileSync(join(data, ".web/browsers.json"), "utf8"));
  assert.ok(grantRows[0].expires > Date.now());
  await post("logout", {}, other);
  await post("sync", {}, other, 401);
  const current = await sync();
  const pending = request("sync", { run: current.run, revision: current.revision }, token);
  await delay(80);
  host.revoke();
  assert.equal((await pending).status, 401);
  await post("sync", {}, token, 401);
  console.log("PASS streaming, cancellation, individual disconnect and revocation during a live wait");
}

async function login() {
  await host.start(null);
  token = (await post("pair", { code: host.code() })).token;
  const s = await sync();
  assert.equal(s.state.authenticated, false);
  await command(s, "send", { text: "offline", thread: 0 }, 409);
  // CODEX_HOME points at the temporary parent of data. No provider request.
  writeFileSync(join(data, "../auth.json"), JSON.stringify({
    auth_mode: "chatgpt", tokens: { account_id: "fixture-local-id", access_token: "fixture-local-token" }
  }), { mode: 0o600 });
  await command(s, "refresh_login");
  const refreshed = await until(s => s.state.authenticated);
  assert.doesNotMatch(JSON.stringify(refreshed), /fixture-local-|access_token|account_id|accounts|auth\.json/);
  console.log("PASS browser pairing is independent of host login, and login refresh exposes no credentials");
}

async function largeHistory() {
  await host.stop();
  const dir = join(data, "sessions", "large");
  mkdirSync(dir, { recursive: true });
  const cards = Array.from({ length: 40 }, (_, i) => ({
    kind: i % 2 ? "assistant" : "user", text: "Message " + i + " " + "x".repeat(10000)
  }));
  writeFileSync(join(dir, "session.json"), JSON.stringify({ cards, messages: [] }));
  writeFileSync(join(data, "settings.json"), JSON.stringify({ current: "large" }));
  await host.start([]);
  // The host sends a clear event before the large session packet. It must
  // be impossible for the first browser sync to see that intermediate state.
  const first = await sync();
  assert.equal(first.state.session_id, "large");
  assert.equal(first.cards.length, cards.length);
  assert.ok(first.cards.every((c, i) => c.text === cards[i].text && c.id === i + 1));
  console.log("PASS first sync waits for complete history across multiple pipe buffers");
}

async function usageLimitError() {
  const { year, response } = usageLimit();
  await host.start([response]);
  const ready = await sync();
  await command(ready, "send", { text: "Check limit", thread: 0 });
  const failed = await until(s => !s.state.busy && s.cards.at(-1)?.kind === "error");
  const err = failed.cards.at(-1).text;
  assert.ok(err.includes("You've hit your usage limit. Visit https://chatgpt.com/settings/usage to purchase more credits or try again at "), err);
  assert.ok(err.includes(String(year)), err);
  console.log("PASS usage limit error preserves credits link and reset time");
}

try {
  await host.start([message("Hello!")]);
  await access();
  await conversation();
  await permissions();
  await checkpoint();
  await steering();
  await cancelAndUnpair();
  await login();
  await largeHistory();
  await usageLimitError();
} finally { await host.close(); }
