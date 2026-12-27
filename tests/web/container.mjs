// Real offline Podman + Firefox streaming check via Collie Web API and Chromium.
// Run with: node tests/web/container.mjs (requires localhost/collie-youtube-demo:2).
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { makeHost, message, program } from "./host.mjs";

const { chromium } = await import(process.env.COLLIE_PLAYWRIGHT || "playwright-core");

function containers() {
  const out = execFileSync("podman", ["ps", "-aq", "--filter", "name=^collie-desktop-"], { encoding: "utf8" }).trim();
  return out ? out.split(/\s+/) : [];
}

function assertClean(baseline) {
  const leaked = containers().filter(id => !baseline.includes(id));
  assert.deepEqual(leaked, [], "Leaked containers: " + leaked.join(", "));
}

const baseline = containers();
execFileSync("podman", ["image", "exists", "localhost/collie-youtube-demo:2"], { stdio: "ignore" });

const host = await makeHost();
// Keep Podman's local image storage visible while isolating Collie data and Codex auth.
host.env.COLLIE_TEST_CONTAINER = "1";
host.env.HOME = process.env.HOME;
if (process.env.XDG_DATA_HOME) host.env.XDG_DATA_HOME = process.env.XDG_DATA_HOME;
else delete host.env.XDG_DATA_HOME;
if (process.env.XDG_CONFIG_HOME) host.env.XDG_CONFIG_HOME = process.env.XDG_CONFIG_HOME;
else delete host.env.XDG_CONFIG_HOME;

const { base, data, post, request } = host;
let token;

const sync = () => post("sync", {}, token);
const command = (s, action, fields = {}, status = 202) =>
  post("command", { run: s.run, edit: s.edit, session: s.state.session_id, action, ...fields }, token, status);

async function until(predicate, timeout = 25000) {
  const deadline = Date.now() + timeout;
  let last;
  while (Date.now() < deadline) {
    last = await sync();
    if (!last.state.pending && predicate(last)) return last;
    await delay(100);
  }
  throw new Error("Timed out waiting for " + predicate + " " + JSON.stringify(last?.state).slice(-800));
}

async function waitForClean() {
  const deadline = Date.now() + 6000;
  while (Date.now() < deadline) {
    if (containers().every(id => baseline.includes(id))) return;
    await delay(150);
  }
  assertClean(baseline);
}

async function screen(s, frame = 0, headers = {}, grant = token) {
  return request("screen", { run: s.run, session: s.state.session_id, frame }, grant, headers);
}

async function screenInput(s, body, status = 202, headers = {}, grant = token) {
  const res = await request("screen-input", { run: s.run, session: s.state.session_id, ...body }, grant, headers);
  assert.equal(res.status, status, "screen-input expected " + status + " got " + res.status + " " + await res.clone().text());
  return res;
}

async function waitForFrame(s, afterFrame, timeout = 12000) {
  const deadline = Date.now() + timeout;
  let current = afterFrame;
  while (Date.now() < deadline) {
    const res = await screen(s, current);
    if (res.status === 200) {
      assert.equal(res.headers.get("content-type"), "image/jpeg");
      const frame = Number(res.headers.get("x-collie-frame"));
      const bytes = Buffer.from(await res.arrayBuffer());
      assert.ok(frame > afterFrame, "Expected frame > " + afterFrame + ", got " + frame);
      assert.ok(bytes.length > 100 && bytes[0] === 0xff && bytes[1] === 0xd8, "Invalid JPEG frame");
      return { frame, bytes };
    }
    assert.equal(res.status, 204, "Unexpected /api/screen status " + res.status);
    await delay(80);
  }
  throw new Error("Timed out waiting for screen frame > " + afterFrame);
}

async function sizeCheck(page) {
  const overflow = await page.evaluate(() => Array.from(document.querySelectorAll(
    "body, #shell, #room, #browser-panel, .browser-body, #box-live, .screen-wrap, .screen-bar, #screen-input-bar, .screen-keys"
  )).filter(n => n.clientWidth && n.scrollWidth > n.clientWidth + 2)
    .map(n => [n.id || n.className, n.scrollWidth, n.clientWidth]));
  assert.deepEqual(overflow, []);
}

async function canvasHasContent(page) {
  return page.evaluate(() => {
    const c = document.getElementById("screen-canvas");
    const ctx = c.getContext("2d");
    const data = ctx.getImageData(0, 0, c.width, c.height).data;
    for (let i = 0; i < data.length; i += 400) {
      const r = data[i], g = data[i + 1], b = data[i + 2];
      if (Math.abs(r - 8) > 6 || Math.abs(g - 15) > 6 || Math.abs(b - 19) > 6) return true;
    }
    return false;
  });
}

let browser;
const errors = [];
try {
  const greenUrl = "data:text/html,<body%20bgcolor=green>COL";
  const redUrl = "data:text/html,<body%20bgcolor=red>MANUAL";
  const script =
    'fn main(){if !app_open("browser") || !desktop_key("ctrl+l") || !desktop_type("' + greenUrl +
    '") || !desktop_key("enter") || !desktop_view(900){let e=db_error();db_io(0,1,e,db_len(e));return 1;}return 0;}';
  await host.start([program(script), message("Opened green page.")]);
  token = (await post("pair", { code: host.code() })).token;
  const initial = await sync();
  assert.equal(initial.state.box_available, true);
  assert.equal(initial.state.box_running, false);
  assert.equal((await screen(initial, 0)).status, 204);

  // Security boundaries while idle.
  assert.equal((await screen(initial, 0, {}, "0".repeat(64))).status, 401);
  assert.equal((await screen(initial, 0, { Origin: "https://wrong.invalid" })).status, 403);
  assert.equal((await screen(initial, 0, { "X-Collie": "" })).status, 403);
  await screenInput(initial, { op: 2, a: 10, b: 10, text: "" }, 401, {}, "0".repeat(64));
  await screenInput(initial, { op: 2, a: 10, b: 10, text: "" }, 403, { Origin: "https://wrong.invalid" });
  await screenInput(initial, { op: 2, a: 10, b: 10, text: "" }, 409);

  await command(initial, "send", { text: "Open green page", thread: 0 });
  const prompt = await until(s => s.state.permission_request?.request_id);
  const ask = prompt.state.permission_request;
  assert.equal(ask.key, "internet");
  assert.equal(ask.can_allow, true);
  await command(prompt, "permission", { id: ask.request_id, key: ask.key, choice: "allow" });

  const live = await until(s => s.state.box_running && !s.state.busy && s.cards.at(-1)?.text === "Opened green page.", 35000);
  const firstFrame = await waitForFrame(live, 0);
  const second = await screen(live, firstFrame.frame);
  assert.ok(second.status === 204 || (second.status === 200 && Number(second.headers.get("x-collie-frame")) > firstFrame.frame));

  // Manual input is rejected before takeover.
  await screenInput(live, { op: 2, a: 10, b: 10, text: "" }, 409);
  await command(live, "box_take");
  const manual = await until(s => s.state.box_manual);

  // Validate payload checks while manual.
  await screenInput(manual, { op: 9, a: 0, b: 0, text: "" }, 400);
  await screenInput(manual, { op: 2, a: 960, b: 10, text: "" }, 400);
  await screenInput(manual, { op: 5, a: 0, b: 0, text: "bad \u2603" }, 400);

  // Navigate manually and verify the typed URL never reaches chat/session state.
  await screenInput(manual, { op: 2, a: 480, b: 270, text: "" });
  await screenInput(manual, { op: 4, a: 0, b: 0, text: "ctrl+l" });
  await screenInput(manual, { op: 5, a: 0, b: 0, text: redUrl });
  await screenInput(manual, { op: 4, a: 0, b: 0, text: "enter" });
  const afterManual = await waitForFrame(manual, firstFrame.frame);
  assert.ok(afterManual.frame > firstFrame.frame);

  const syncedAfter = await sync();
  const savedText = readFileSync(join(data, "sessions", manual.state.session_id, "session.json"), "utf8");
  assert.ok(!JSON.stringify(syncedAfter).includes("MANUAL") && !savedText.includes("MANUAL"));
  assert.ok(!existsSync(join(data, "browser-profiles")) && !existsSync(join(data, "test-browser-profiles")));

  await command(syncedAfter, "box_release");
  const released = await until(s => s.state.box_running && !s.state.box_manual);
  await command(released, "box_stop");
  const stopped = await until(s => !s.state.box_running && !s.state.box_starting);
  assert.equal((await screen(stopped, 0)).status, 204);
  await waitForClean();

  // Spoofed profile/phone arguments on box_start must be ignored.
  await command(stopped, "box_start", { profile: 1, phone: 1 });
  const guest = await until(s => s.state.box_running, 25000);
  assert.ok(!existsSync(join(data, "browser-profiles")) && !existsSync(join(data, "test-browser-profiles")));
  await command(guest, "box_stop");
  await until(s => !s.state.box_running);
  await waitForClean();
  console.log("PASS web container API: chat launch, JPEG stream, auth/validation, manual control, isolation, stop");

  // Chromium desktop and phone UI checks.
  browser = await chromium.launch({ executablePath: process.env.CHROMIUM || "/usr/bin/chromium",
    args: ["--disable-dev-shm-usage", "--no-first-run"], headless: true });
  for (const vp of [{ width: 1440, height: 960, mobile: false }, { width: 390, height: 844, mobile: true }]) {
    const page = await browser.newPage({ viewport: { width: vp.width, height: vp.height }, hasTouch: vp.mobile, isMobile: vp.mobile, reducedMotion: "reduce" });
    page.setDefaultTimeout(20000);
    page.on("pageerror", e => errors.push(String(e)));
    page.on("console", m => {
      if (m.type() === "error" && !m.text().includes("Failed to load resource")) errors.push(m.text());
    });
    page.on("request", r => {
      if (!r.url().startsWith(base + "/") || r.url().includes("?")) errors.push("Unexpected request: " + r.url());
    });
    await page.goto(base);
    await page.fill("#pair-code", host.code());
    await page.click("#pair-button");
    await page.locator("#browser:visible").waitFor();
    await page.click("#browser");
    await page.click("#box-start");
    await page.locator("#box-live:visible").waitFor();
    await page.locator("#screen-loading").waitFor({ state: "hidden" });
    assert.ok(await canvasHasContent(page), "Canvas remained blank at " + vp.width);
    await sizeCheck(page);
    await page.click("#box-control");
    await page.locator("#screen-input-bar:visible").waitFor();
    await sizeCheck(page);
    await page.click("#box-stop");
    await page.locator("#box-idle:visible").waitFor();
    await waitForClean();
    await page.close();
  }
  assert.deepEqual(errors, []);
  console.log("PASS Chromium desktop (1440x960) and phone (390x844) live stream canvas and controls");
} finally {
  await browser?.close();
  await host.close();
  assertClean(baseline);
}
