// Exercise the real web adapter and shared Flexscript service. All logins,
// provider events and requests stay in the temporary fixture.
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync, writeFileSync } from "node:fs";
import { execFileSync } from "node:child_process";
import { join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { binary, makeHost, message, program } from "./host.mjs";

export const limit = { type: "response.failed", response: { error: {
  code: "usage_limit_reached", message: "private diagnostic", resets_at: 4102444800 } } };
export const requestBody = (text = "Hi") => ({
  model: "gpt-6.3-astra", store: false, stream: true, instructions: "Answer briefly",
  input: [{ role: "user", content: [{ type: "input_text", text }] }],
  tools: [{ type: "custom", name: "flexscript" }], tool_choice: "auto"
});
export const glm = text => [{ choices: [{ index: 0, delta: { role: "assistant", content: text }, finish_reason: null }] },
  { choices: [{ index: 0, delta: {}, finish_reason: "stop" }] }, { usage: { prompt_tokens: 4, completion_tokens: 2 }, choices: [] }, "[DONE]"];
export const created = { type: "response.created", response: { id: "resp_phone" } };
export const complete = text => {
  const event = message(text);
  event.response.id = "resp_phone";
  return event;
};
export function fixture(sessions) {
  return { main: [message("unrelated desktop message")], phone: {
    accounts: [{ id: "first" }, { id: "second" }, { id: "opencode_go" }], sessions } };
}

// Exercise the real Account settings actions and production registry selection
// with a synthetic login. No model request is submitted in this test.
async function nativeSettings(host, api, pair, check) {
  const temp = host.env.HOME;
  const auth = join(temp, "synthetic.json");
  const env = { ...host.env, COLLIE_HEADLESS: "1", SDL_VIDEODRIVER: "dummy",
    COLLIE_OPENCODE_AUTH: join(temp, "no-go.json") };
  for (const k of ["DISPLAY", "WAYLAND_DISPLAY", "FLEX_GUI_BACKEND"]) delete env[k];
  host.env.COLLIE_OPENCODE_AUTH = env.COLLIE_OPENCODE_AUTH;
  const token = "e30." + Buffer.from(JSON.stringify({ exp: 4102444800, sub: "local-only",
    "https://api.openai.com/profile": { email: "linked@example.test" } })).toString("base64url") + ".fake";
  writeFileSync(auth, JSON.stringify({ auth_mode: "chatgpt",
    tokens: { account_id: "private-desktop-id", access_token: token, refresh_token: "do-not-export" } }));
  await host.start(null, ["--origin", "https://computer.test", "--auth", auth]);
  function desktop(actions) {
    const script = join(temp, "actions.json"), state = join(temp, "state.json");
    writeFileSync(script, JSON.stringify([["chat-menu","menu"], ["settings-nav-account","settings_section",2], ...actions]
      .map(([key, action, action_id = 0], n) => ({ at: 110 + 110*n, request: {
        action: "event", event: { key, action, action_id, type: "click" } } }))));
    execFileSync(binary, ["--shared", "--data", host.data, "--hidden", "--frames", "68",
      "--events", script, "--dump-state", state], { env, stdio: "pipe", timeout: 15000 });
    return JSON.parse(readFileSync(state, "utf8"));
  }
  const screen = desktop([["link-phone-pair", "phone_pair"]]);
  assert.equal(screen.phone_address, "https://computer.test", screen.phone_note || "Missing HTTPS address");
  assert.match(screen.phone_code, /^\d{5} \d{5}$/);
  const grant = await pair(screen.phone_code.replace(" ", ""));
  const info = await check(api("status", {}, grant));
  assert.deepEqual(JSON.parse(info), { provider: "codex", available: true, account_count: 1, label: "linked@example.test" });
  assert(!host.logs().includes(grant) && !host.logs().includes(screen.phone_code));
  const browser = (await host.post("pair", { code: host.code() })).token;
  const view = JSON.stringify(await host.post("sync", {}, browser));
  assert(!view.includes("phone_code") && !view.includes("linked@example.test") && !view.includes("phone_address"));
  const revoked = desktop([["link-phone-revoke","phone_confirm"], ["link-phone-ok","phone_revoke"]]);
  assert.match(revoked.phone_note, /revoked/);
  await check(api("status", {}, grant), 401);
  await host.post("sync", {}, browser);
}

export async function test() {
  const host = await makeHost();
  const modelCode = () => host.cli("pair", "--accounts").replace(/\s/g, "");
  const revoke = () => host.cli("revoke", "--accounts");
  const headers = { "X-Collie-Phone": "1", "Content-Type": "application/json" };
  function api(path, body = {}, grant, ticket, offset, extra = {}) {
    return fetch(host.base + "/api/models/" + path, { method: "POST",
      body: Buffer.isBuffer(body) ? body : JSON.stringify(body),
      headers: { ...headers, ...(grant && { Authorization: "Bearer " + grant }),
        ...(ticket && { "X-Collie-Ticket": ticket }),
        ...(offset !== undefined && { "X-Collie-Offset": String(offset), "Content-Type": "application/octet-stream" }),
        ...extra }, signal: AbortSignal.timeout(15000) });
  }
  async function check(res, status = 200) {
    const response = await res;
    const result = await response.text();
    assert.equal(response.status, status, response.status + " " + result.slice(0, 100));
    return result;
  }
  async function json(res) { return JSON.parse(await check(res)); }
  async function pair(code) { return (await json(api("pair", { code }))).token; }
  let grant;
  const status = (size = 0) => json(api("status", { size }, grant));
  const encode = (session, body = requestBody(), summary_route) => Buffer.from(JSON.stringify({ session, body, summary_route }));
  async function send(session, body, split, route) {
    const data = encode(session, body, route);
    const { ticket } = await status(data.length);
    assert.match(ticket, /^[0-9a-f]{32}$/);
    let at = 0;
    while (at < data.length) {
      const end = Math.min(data.length, at + (split && !at ? split : 60000));
      const res = api("part", data.subarray(at, end), grant, ticket, at);
      if (end === data.length) return { res: await res, ticket };
      await check(res, 204);
      if (at === 0) await check(api("part", data.subarray(at, end), grant, ticket, at), 409);
      at = end;
    }
  }
  async function run(session, body, split, route) {
    let { res, ticket } = await send(session, body, split, route);
    const out = [];
    for (let n = 0; n < 20; n++) {
      const lines = (await check(res)).trim().split("\n").map(line => JSON.parse(line));
      out.push(...lines);
      const end = out.at(-1);
      if (end.error || end.sdp || end.event === "[DONE]" || JSON.parse(end.event).type === "response.completed") {
        await check(api("part", encode(session), grant, ticket, 0), 404);
        return out;
      }
      res = await api("next", {}, grant, ticket);
    }
    throw new Error("Missing model completion");
  }
  try {
    const sessions = {
      chat: [{ account: "first", websocket: true, events: [created, complete("from desktop")] }],
      tool: [{ account: "first", events: [program('print("phone only");')] }],
      slow: [{ account: "first", delay: 5000, events: [message("too late")] }],
      reject: [{ account: "first", events: [{ type: "error", status: 401, error: {
        code: "unauthorized", message: "private diagnostic" } }] }, { account: "second", events: [message("wrong")] }],
      quota: [{ account: "first", events: [created, limit] }, { account: "second", events: [message("second login")] }],
      partial: [{ account: "second", events: [{ type: "response.output_text.delta", delta: "partial" }, limit] },
        { account: "opencode_go", events: glm("wrong") }],
      go: [{ account: "opencode_go", events: glm("glm reply") }]
    };
    const sdp = ["v=0", "m=audio 9 UDP/TLS/RTP/SAVPF 111", "a=sendrecv", "a=ice-ufrag:test",
      "a=ice-pwd:synthetic", "a=fingerprint:sha-256 12:34",
      "m=application 9 UDP/DTLS/SCTP webrtc-datachannel", "a=sctp-port:5000", ""].join("\r\n");
    const voice = {model: "gpt-live-1.1-codex", sdp, history: [{role: "user", text: "synthetic context"}]};
    const config = fixture(sessions);
    config.phone.voice = {status: 201, sdp: sdp.replace("synthetic", "answer")};
    await host.start(config);
    const wc = host.code(), pc = modelCode();
    await host.post("pair", { code: pc }, null, 401);
    await check(api("pair", { code: wc }), 401);
    await check(api("pair", { code: pc }, null, null, undefined, { Origin: host.base }), 403);
    await delay(800);
    grant = await pair(pc);
    assert.match(grant, /^[0-9a-f]{64}$/);
    const browser = (await host.post("pair", { code: wc })).token;
    await host.post("sync", {}, grant, 401);
    await check(api("status", {}, browser), 401);
    await check(api("status", {}, grant, null, undefined, { "Sec-Fetch-Site": "same-origin" }), 403);
    assert.deepEqual(await status(), { provider: "codex", available: true, account_count: 3 });
    const files = join(host.data, ".web");
    assert.equal(statSync(join(files, "model-devices.json")).mode & 0o077, 0);
    for (const f of readdirSync(files)) {
      const raw = readFileSync(join(files, f), "utf8");
      assert(!raw.includes(grant) && !raw.includes(pc));
    }
    await delay(800);
    await check(api("pair", { code: pc }), 401);
    await delay(800);
    const second = await pair(modelCode());
    const held = await status(500);
    assert.equal(held.summary_route, "desktop:first");
    await check(api("part", Buffer.from("abc"), second, held.ticket, 0), 404);
    await check(api("cancel", {}, second, held.ticket), 404);
    await check(api("cancel", {}, grant, held.ticket));
    await check(api("status", { size: 8388608 }, grant), 400);
    await check(api("logout", {}, second));
    await check(api("status", {}, second), 401);
    const broken = await status(3);
    await check(api("part", Buffer.from([0xf0, 0x80, 0xfe]), grant, broken.ticket, 0), 400);
    assert.deepEqual(await run("call", voice), [{provider: "codex", sdp: config.phone.voice.sdp}]);
    for (const bad of [{model: "gpt-live-1"}, {session: {}}, {url: "https://example.test/"},
        {sdp: sdp + "m=video 9 UDP/TLS/RTP/SAVPF 96\r\n"}, {sdp: sdp.repeat(2)}, {sdp: "invalid"},
        {history: [{role: "system", text: "no"}]}, {history: [{role: "user", text: "x", url: "file:"}]},
        {history: Array(9).fill(voice.history[0])}, {history: [{role: "assistant", text: "x".repeat(8193)}]}]) {
      assert.equal((await run("call", {...voice, ...bad}))[0].reason, "unsupported");
    }
    assert.equal((await run("call", voice, 0, "desktop:first"))[0].reason, "unsupported");
    assert(!host.logs().includes("a=ice-pwd") && !host.logs().includes("synthetic context"));
    const large = requestBody("hello 🐶" + "x".repeat(165000));
    const split = encode("chat", large).indexOf("🐶") + 1;
    const parts = await run("chat", large, split);
    assert.equal(parts.length, 2);
    assert(parts[0].websocket && parts[0].provider === "codex");
    assert.equal(parts[0].summary_route, held.summary_route);
    const pinned = { ...requestBody(), tool_choice: "none" };
    assert.equal((await run("chat", pinned, 0, held.summary_route))[0].summary_route, held.summary_route);
    assert.equal((await run("chat", pinned, 0, "desktop:second"))[0].reason, "unavailable");
    assert.equal(JSON.parse(parts[1].event).response.output[0].content[0].text, "from desktop");
    for (const bad of [{ url: "https://example.invalid" }, { store: true }, { model: "other" },
      { previous_response_id: "resp_desktop" }, { tools: [{ type: "web_search" }] }, { kind: "submit" }]) {
      assert.match((await run("chat", { ...requestBody(), ...bad }))[0].error, /Unsupported/);
    }
    const review = { ...requestBody(), model: "codex-auto-review", tools: [], tool_choice: "none",
      text: { format: { type: "json_schema", name: "permission_review" } } };
    assert((await run("chat", review)).at(-1).event);
    assert((await run("chat", { ...review, tools: requestBody().tools }))[0].error);
    const tool = await run("tool");
    assert.match(tool[0].event, /phone only/);
    const snapshot = await host.post("sync", {}, browser);
    assert(!JSON.stringify(snapshot).includes("phone only"));
    const data = encode("slow");
    const { ticket } = await status(data.length);
    const pending = api("part", data, grant, ticket, 0);
    await delay(180);
    await check(api("part", data, grant, ticket, 0), 409);
    await check(api("cancel", {}, grant, ticket));
    await check(pending, 409);
    const denied = await run("reject");
    assert(denied[0].error && !JSON.stringify(denied).includes("private diagnostic"));
    assert.equal(denied[0].reason, "login");
    const retry = await run("quota");
    assert.equal(retry.length, 1);
    assert.equal(retry[0].summary_route, "desktop:second");
    assert.match(retry[0].event, /second login/);
    const stop = await run("partial");
    assert.match(stop[0].event, /partial/);
    assert(stop[1].error && stop.length === 2);
    assert.equal((await status()).provider, "opencode_go");
    const go = await run("go");
    assert.equal((await run("call", voice))[0].reason, "unavailable");
    assert.equal(go[0].provider, "opencode_go");
    assert.match(go[0].event, /glm reply/);
    assert.equal(go.at(-1).event, "[DONE]");
    assert((await run("go", { ...requestBody(), model: "gpt-6.1-terra" }))[0].error);
    const compact = requestBody();
    compact.input.push({ type: "compaction_trigger" });
    assert((await run("go", compact))[0].error);
    await host.stop();
    await host.start(fixture(sessions));
    assert.equal((await status()).provider, "codex");
    const again = await status(data.length);
    const waiting = api("part", data, grant, again.ticket, 0);
    await delay(150);
    revoke();
    await check(waiting, 401);
    await check(api("status", {}, grant), 401);
    await host.post("sync", {}, browser);
    grant = await pair(modelCode());
    host.revoke();
    assert((await status()).available);
    await check(api("logout", {}, grant));
    await check(api("status", {}, grant), 401);
    assert(!host.logs().includes(grant));
    await nativeSettings(host, api, pair, check);
    console.log("Native account link passed · grant isolation, streaming, quotas, cancellation and revocation");
  } finally { await host.close(); }
}

if (process.argv[1] === new URL(import.meta.url).pathname) await test();
