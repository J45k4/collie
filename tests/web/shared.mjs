// Real native UI + browser API + one real host. No provider or device access.
import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { once } from "node:events";
import { existsSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { binary, makeHost, message, program, streaming } from "./host.mjs";

// Exercise the normal (non-replay) startup path with no supplied data folder,
// a dummy video driver and an empty HOME. No personal account or desktop is used.
const normal = await makeHost({ defaultStore: true });
try {
  delete normal.env.DISPLAY;
  delete normal.env.WAYLAND_DISPLAY;
  delete normal.env.COLLIE_HEADLESS;
  delete normal.env.FLEX_GUI_BACKEND;
  normal.env.XDG_CACHE_HOME = normal.env.HOME;
  await normal.start();
  const token = (await normal.post("pair", { code: normal.code() })).token;
  const initial = await normal.post("sync", {}, token);
  assert.equal(initial.state.authenticated, false);
  assert.ok(!existsSync(join(normal.env.HOME, "collie-web")));
  const marker = join(normal.data, ".host.sock");
  const original = statSync(marker).ino;
  for (let i = 0; i < 2; i++) {
    const path = join(normal.env.HOME, "normal" + i + ".json");
    // Exercise both an absolute desktop launcher and a bare command from PATH.
    const proc = spawn(i ? "collie" : binary, ["--run-ms", "950", "--dump-state", path], {
      env: { ...normal.env, PATH: dirname(binary) + ":" + process.env.PATH, SDL_VIDEODRIVER: "dummy" },
      cwd: normal.env.HOME, stdio: ["ignore", "ignore", "pipe"]
    });
    let logs = "";
    proc.stderr.on("data", bytes => { logs += bytes; });
    const exited = once(proc, "exit");
    const kids = "/proc/" + proc.pid + "/task/" + proc.pid + "/children";
    await delay(500);
    const helpers = existsSync(kids) ? readFileSync(kids, "utf8").trim().split(/\s+/).filter(Boolean) : [];
    const approvals = helpers.some(pid => {
      try { return readFileSync("/proc/" + pid + "/cmdline", "utf8").split("\0").includes("--approval-client"); }
      catch { return false; }
    });
    const [exit] = await exited;
    assert.equal(exit, 0, logs);
    if (process.getuid() !== 0) assert.ok(approvals, "private approval helper is not attached");
    const state = JSON.parse(readFileSync(path, "utf8"));
    assert.equal(state.session_id, initial.state.session_id);
    assert.equal(statSync(marker).ino, original);
  }
  normal.revoke();
  await normal.post("sync", {}, token, 401);
  console.log("PASS headless startup, default data folder, two native attaches and browser revocation");
} finally { await normal.close(); }

const host = await makeHost();
const { data, post, fixture } = host;
const base = dirname(data);
const socket = join(data, ".host.sock");
let grant, counter = 0;
const open = new Set();

function event(at, key, action, value) {
  return { at, request: { action: "event", event: { key, action, action_id: 0,
    type: value === undefined ? "click" : "change", value } } };
}

function window(events = [], frames = 38, resume = false) {
  const num = ++counter;
  const state = join(base, "view" + num + ".json");
  const script = join(base, "events" + num + ".json");
  writeFileSync(script, JSON.stringify(events));
  const env = { ...host.env, COLLIE_HEADLESS: "1", SDL_VIDEODRIVER: "dummy" };
  for (const k of ["DISPLAY", "WAYLAND_DISPLAY", "FLEX_GUI_BACKEND"]) delete env[k];
  const proc = spawn(binary, ["--shared", ...(resume ? ["--resume"] : []), "--data", data, "--fixture", fixture, "--hidden",
    "--frames", String(frames), "--events", script, "--dump-state", state], { env, stdio: ["ignore", "ignore", "pipe"] });
  open.add(proc);
  let logs = "";
  proc.stderr.on("data", bytes => { logs += bytes; });
  const result = once(proc, "exit").then(([code, signal]) => {
    open.delete(proc);
    assert.equal(code, 0, "Desktop " + num + " failed " + (signal || code) + "\n" + logs);
    return JSON.parse(readFileSync(state, "utf8"));
  });
  result.catch(() => {}); // observed below after the other client has progressed
  return result;
}

const sync = () => post("sync", {}, grant);
const command = (s, action, fields = {}, status = 202) =>
  post("command", { run: s.run, edit: s.edit, session: s.state.session_id, action, ...fields }, grant, status);
async function until(test) {
  const deadline = Date.now() + 7000;
  let last;
  while (Date.now() < deadline) {
    const s = last = await sync();
    if (!s.state.pending && test(s)) return s;
    await delay(35);
  }
  throw Error("No matching state for " + test + "\n" + JSON.stringify({ state: last?.state, recent: last && texts(last).slice(-3) }).slice(-1400));
}
const submit = text => [event(80, "composer-draft", "draft", text), event(130, "composer-send", "send")];
const texts = s => s.cards.map(card => card.text);

try {
  assert.equal(statSync(binary).ino, statSync(join(dirname(binary), "collie-web")).ino);
  await host.start([
    program('fn main(){return !fs_write("handoff.txt",db_text("Exactly once"));}'),
    message("Desktop job completed")
  ]);
  grant = (await post("pair", { code: host.code(), remember: false })).token;
  const first = await sync();
  let inode = statSync(socket).ino;
  assert.equal(statSync(socket).mode & 0o077, 0);
  const a = await window(submit("Start on the desktop"));
  assert.equal(a.session_id, first.state.session_id);
  assert.ok(a.busy);
  const pending = await until(s => s.state.permission_request?.request_id);
  assert.equal(pending.state.permission_request.request_id, a.permission_request.request_id);
  assert.equal(pending.state.permission_request.key, "files_write");
  assert.deepEqual(texts(pending).filter(Boolean).slice(0, 1), ["Start on the desktop"]);
  assert.equal(statSync(socket).ino, inode);
  const resumed = await window();
  assert.equal(resumed.permission_request.request_id, a.permission_request.request_id);
  const prompt = pending.state.permission_request;
  await command(pending, "permission", { id: prompt.request_id, key: prompt.key, choice: "allow" });
  const finished = await until(s => !s.state.busy && texts(s).includes("Desktop job completed"));
  assert.equal(readFileSync(join(data, "sessions", a.session_id, "files/handoff.txt"), "utf8"), "Exactly once");
  await command(pending, "permission", { id: prompt.request_id, key: prompt.key, choice: "allow" }, 409);
  console.log("PASS desktop closed, original approval survived reconnect, browser finished the same VM turn");

  // A fixture sequence is per turn. Replace the first turn's tool call.
  await host.start([message("Browser follow-up")]);
  inode = statSync(socket).ino;
  const nextTurn = await sync();
  assert.deepEqual(texts(nextTurn), texts(finished));
  const blank = await window();
  assert.notEqual(blank.session_id, a.session_id);
  assert.equal(blank.cards.length, 0);
  await until(s => s.state.session_id === blank.session_id);
  const unsent = "Unsent desktop draft";
  const typed = await window([event(120, "composer-draft", "draft", unsent)]);
  assert.equal(typed.session_id, blank.session_id);
  const fresh = await window();
  assert.notEqual(fresh.session_id, typed.session_id);
  assert.equal(fresh.draft || "", "");
  const mirrored = await until(s => s.state.session_id === fresh.session_id);
  assert.ok(!JSON.stringify(mirrored).includes(unsent));
  await command(nextTurn, "send", { text: "stale", thread: 0 }, 409);
  await command(mirrored, "open", { id: typed.session_id });
  await until(s => s.state.session_id === typed.session_id);
  assert.equal((await window([], 38, true)).draft, unsent);
  const draft = await sync();
  assert.ok(!JSON.stringify(draft).includes(unsent));
  await command(draft, "open", { id: a.session_id });
  const restored = await until(s => s.state.session_id === a.session_id);
  assert.deepEqual(texts(restored), texts(finished));
  console.log("PASS fresh launches reuse blank chats, preserve local drafts and support --resume");
  const watching = window([], 70, true);
  await delay(240);
  await command(restored, "send", { text: "Continue from browser", thread: 0 });
  const after = await until(s => !s.state.busy && texts(s).includes("Browser follow-up"));
  const viewed = await watching;
  assert.equal(viewed.session_id, a.session_id);
  assert.deepEqual(texts(viewed), texts(after));
  assert.equal(texts(viewed).filter(x => x === "Start on the desktop").length, 1);
  assert.doesNotMatch(JSON.stringify(after), /auth_file|admin_request|accounts_registry|project_path|desktop.lock|workspace_root/);
  const switching = window([], 70, true);
  await delay(200);
  await command(after, "new");
  const next = await until(s => s.state.session_id !== a.session_id);
  const changed = await switching;
  assert.equal(changed.session_id, next.state.session_id);
  assert.equal(changed.cards.length, 0);
  await command(after, "send", { text: "stale", thread: 0 }, 409);
  await command(next, "open", { id: a.session_id });
  const reopened = await until(s => s.state.session_id === a.session_id);
  assert.deepEqual(texts(reopened), texts(after));
  assert.equal(statSync(socket).ino, inode);
  // Use native navigation, and make sure a browser still looking at the
  // old chat cannot post into the new one.
  const activate = id => window([
    { at: 100, request: { action: "native_key", code: 14, modifiers: 64 } }, // Ctrl+K
    event(800, "session-" + id, "open_session")
  ], 90, true);
  assert.equal((await activate(next.state.session_id)).session_id, next.state.session_id);
  const fromDesktop = await until(s => s.state.session_id === next.state.session_id);
  assert.equal(fromDesktop.cards.length, 0);
  await command(reopened, "send", { text: "wrong chat", thread: 0 }, 409);
  assert.equal((await activate(a.session_id)).session_id, a.session_id);
  assert.deepEqual(texts(await until(s => s.state.session_id === a.session_id)), texts(after));
  console.log("PASS messages and chat switches in both directions, stale browser sends rejected");

  await host.stop();
  assert.ok(!existsSync(socket));
  const sequence = [streaming("Stream in progress", "Stream in progress and done", 45)];
  writeFileSync(fixture, JSON.stringify(sequence));
  const firstWindow = window([], 150, true);
  for (let i = 0; i < 100 && !existsSync(socket); i++) await delay(25);
  const secondInode = statSync(socket).ino;
  await host.start(sequence);
  const before = await sync();
  assert.equal(before.state.session_id, a.session_id);
  assert.deepEqual(texts(before), texts(after));
  await command(before, "send", { text: "A new turn", thread: 0 });
  await until(s => s.state.stream === "Stream in progress");
  await host.stop();
  assert.equal(statSync(socket).ino, secondInode);
  await host.start(sequence);
  assert.equal(statSync(socket).ino, secondInode);
  const end = await until(s => !s.state.busy && texts(s).includes("Stream in progress and done"));
  assert.deepEqual(texts(await firstWindow), texts(end));
  console.log("PASS desktop first, web restart during streaming, no second host or lost reply");

  await host.start([streaming("Outdated", "Outdated answer", 250), message("Steered reply")]);
  const native = window([...submit("Show options"),
    event(1200, "composer-draft", "draft", "Prefer green"),
    event(1300, "composer-send", "send")], 145, true);
  const live = await until(s => s.state.stream === "Outdated");
  assert.equal(live.state.can_steer, false);
  await command(live, "steer", { text: "Web override", thread: 0 }, 409);
  const redirected = await until(s => !s.state.busy && texts(s).includes("Steered reply"));
  const finishedWindow = await native;
  assert.deepEqual(texts(redirected).slice(-3), ["Show options", "Prefer green", "Steered reply"]);
  assert.deepEqual(texts(finishedWindow), texts(redirected));
  assert.ok(!finishedWindow.steer_id);
  console.log("PASS native desktop steering and web isolation on the shared instance");
} finally {
  for (const proc of open) proc.kill();
  await host.close();
}
