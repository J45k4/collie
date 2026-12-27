// Start the real headless host against a temporary home. Model responses
// are deterministic, with no ChatGPT credentials or external network needed.
import assert from "node:assert/strict";
import { execFileSync, spawn } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { once } from "node:events";
import { createServer } from "node:net";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import { setTimeout as delay } from "node:timers/promises";

export const binary = resolve(process.env.COLLIE_WEB || "build/collie-web/collie");

function completed(item) {
  return { type: "response.completed", response: { status: "completed", output: [item],
    usage: { input_tokens: 20, output_tokens: 10, total_tokens: 30 } } };
}

export function message(text) {
  return completed({ type: "message", role: "assistant", content: [{ type: "output_text", text }] });
}

let nextCall = 1;
export function program(input) {
  const id = nextCall++;
  return completed({ type: "custom_tool_call", name: "flexscript", status: "completed",
    id: "ctc_web" + id, call_id: "call_web" + id, input });
}

export function streaming(text, final, count = 6) {
  assert.ok(final.startsWith(text));
  return { events: [{ type: "response.output_text.delta", delta: text },
    ...Array(count).fill({ type: "response.created" }),
    { type: "response.output_text.delta", delta: final.slice(text.length) }, message(final)] };
}

// Same-day resets show only a time. Pick a future date far enough from
// New Year that the year stays the same in every local time zone.
export function usageLimit() {
  const year = new Date().getUTCFullYear() + 1;
  const reset = Date.UTC(year, 0, 15, 12, 16) / 1000;
  const response = {
    type: "error",
    error: { type: "usage_limit_reached", code: "usage_limit_reached", plan_type: "prolite", resets_at: reset }
  };
  return { year, response };
}

export async function makeHost({ defaultStore = false } = {}) {
  const temp = mkdtempSync(join(tmpdir(), "collie-web-test-"));
  const data = join(temp, defaultStore ? "collie" : "data");
  const storage = defaultStore ? [] : ["--data", data];
  const fixture = join(temp, "fixture.json");
  const env = { ...process.env, HOME: temp, XDG_CONFIG_HOME: temp, XDG_DATA_HOME: temp, CODEX_HOME: temp };
  const server = createServer();
  server.listen(0, "127.0.0.1");
  await once(server, "listening");
  const port = server.address().port;
  server.close();
  await once(server, "close");
  const base = "http://127.0.0.1:" + port;
  let proc, exited, logs;
  const cli = (command, ...options) => execFileSync(binary, [command, ...options, ...storage],
    { env, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] }).trim();
  async function stop() {
    if (!proc) return;
    if (proc.exitCode === null) proc.kill("SIGTERM");
    const timer = setTimeout(() => proc.kill("SIGKILL"), 9500);
    const [exit, signal] = await exited;
    clearTimeout(timer);
    proc = null;
    assert.equal(exit, 0, "Server shutdown " + (signal || exit) + "\n" + logs);
  }
  async function start(sequence, extra = []) {
    await stop();
    const args = ["serve", "--port", String(port), ...storage, ...extra];
    if (sequence) {
      writeFileSync(fixture, JSON.stringify(sequence));
      args.push("--fixture", fixture);
    }
    proc = spawn(binary, args, { env, stdio: ["ignore", "ignore", "pipe"] });
    exited = once(proc, "exit");
    logs = "";
    proc.stderr.on("data", data => { logs += data; });
    for (let i = 0; i < 250 && proc.exitCode === null; i++) {
      if (logs.includes("listening on " + base)) return;
      await delay(40);
    }
    throw new Error("Host startup failed\n" + logs);
  }
  async function close() {
    try { await stop(); } finally { rmSync(temp, { recursive: true, force: true }); }
  }
  const code = () => cli("pair").replace(/\s/g, "");
  const revoke = () => cli("revoke");
  async function request(path, body = {}, grant, headers = {}) {
    return fetch(base + "/api/" + path, { method: "POST",
      body: typeof body === "string" ? body : JSON.stringify(body),
      headers: { "Content-Type": "application/json", "X-Collie": "1", Origin: base,
        ...(grant && { Authorization: "Bearer " + grant }), ...headers },
      signal: AbortSignal.timeout(20000) });
  }
  async function post(path, body, grant, status = 200) {
    const response = await request(path, body, grant);
    const result = await response.json();
    assert.equal(response.status, status, path + " " + response.status + " " + (result.error || ""));
    return result;
  }
  return { start, stop, close, request, post, base, data, port, code, revoke, cli, fixture, env, logs: () => logs };
}
