// Optional headless Chromium check using playwright-core and a private profile.
// No browser or Node runtime is shipped in the Linux web package.
import assert from "node:assert/strict";
import { mkdirSync } from "node:fs";
import { join } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { makeHost, streaming, program, message, usageLimit } from "./host.mjs";
const { chromium } = await import(process.env.COLLIE_PLAYWRIGHT || "playwright-core");
const images = process.env.COLLIE_SCREENSHOTS;
if (images) mkdirSync(images, { recursive: true });

const host = await makeHost();
const errors = [];
let browser;
const answer = [
  "I’d start with a short **morning walk** by the lake, then head into town.",
  "",
  "| Time | Plan |", "| --- | --- |", "| 09:00 | Lakeside trail |", "| 11:00 | Coffee and pastries |",
  "",
  "Pack a water bottle and a light jacket. [Check the forecast](https://example.com/weather) before you leave."
].join("\n");
async function snap(page, name) {
  if (images) await page.screenshot({ path: join(images, name + ".png"), animations: "disabled" });
}
async function sizeCheck(page) {
  const overflow = await page.evaluate(() => Array.from(document.querySelectorAll(
    "body, #shell, #room, #pairing, #rail, #thread, .composer, .scroll, .messages, .prose, .decision"
  )).filter(n => n.clientWidth && n.scrollWidth > n.clientWidth + 2)
    .map(n => [n.id || n.className, n.scrollWidth, n.clientWidth]));
  assert.deepEqual(overflow, []);
}
async function pageAt(width, height, mobile = false) {
  const page = await browser.newPage({ viewport: { width, height }, hasTouch: mobile, isMobile: mobile, reducedMotion: "reduce" });
  page.setDefaultTimeout(7500);
  page.on("pageerror", e => { errors.push(String(e)); console.error(e.message); });
  page.on("console", m => {
    if (m.type() === "error" && !m.text().includes("Failed to load resource")) errors.push(m.text());
  });
  page.on("request", r => {
    if (!r.url().startsWith(host.base + "/") || r.url().includes("?")) errors.push("Unexpected browser request");
  });
  await page.goto(host.base);
  await page.locator("#pair-form").waitFor();
  return page;
}

async function pair(page, remember = true) {
  if (!remember) await page.uncheck("#remember");
  await page.fill("#pair-code", host.code());
  await page.click("#pair-button");
  await page.locator("body.online #shell").waitFor();
  await page.waitForFunction(() => !document.querySelector("#create").disabled);
}

async function send(page, text, pane = "#main-pane") {
  await page.fill(pane + " textarea", text);
  await page.click(pane + ' [aria-label="Send message"]');
}

async function desktop(page) {
  await snap(page, "pairing");
  await pair(page);
  await page.locator(".intro:visible").waitFor();
  await snap(page, "welcome");
  await page.locator(".suggestions button").first().click();
  assert.match(await page.inputValue("#main-pane textarea"), /plan my day/);
  const title = "Plan a quiet Saturday by the lake";
  await page.fill("#main-pane textarea", title);
  await page.press("#main-pane textarea", "Enter");
  await page.locator("#main-pane .live .prose").waitFor();
  await page.locator("#main-pane .assistant table").waitFor();
  await page.locator("#main-pane .live").waitFor({ state: "hidden" });
  assert.equal(await page.locator("#main-pane .assistant .prose a").getAttribute("rel"), "noopener noreferrer");
  await page.fill("#main-pane textarea", "Keep this draft in the main chat");
  await page.click("#main-pane .assistant [data-parent]");
  assert.ok(await page.isVisible("#room") && await page.isVisible("#thread"));
  await send(page, "What should I pack?", "#thread-pane");
  await page.locator("#thread-pane .assistant:not(.parent)").waitFor();
  assert.equal(await page.locator("#main-pane .assistant").count(), 1);
  assert.equal(await page.innerText("#main-pane .has-replies"), "2 replies");
  assert.equal(await page.inputValue("#main-pane textarea"), "Keep this draft in the main chat");
  await sizeCheck(page);
  await snap(page, "thread-desktop");
  await page.fill("#thread-pane textarea", "Thread draft");
  await page.keyboard.press("Escape");
  await page.click("#threads");
  await page.click(".thread-link");
  assert.equal(await page.inputValue("#thread-pane textarea"), "Thread draft");
  await page.click("#close-thread");
  await page.click("#create");
  await page.locator(".intro:visible").waitFor();
  assert.equal(await page.inputValue("#main-pane textarea"), "");
  await page.fill("#search", "Saturday");
  await page.getByRole("button", { name: title }).click();
  await page.locator("#main-pane .assistant table").waitFor();
  assert.equal(await page.inputValue("#main-pane textarea"), "Keep this draft in the main chat");
  await page.reload();
  await page.locator("#main-pane .assistant table").waitFor();
  await snap(page, "chat-desktop");
  console.log("PASS Chromium pairing, streaming, rich text, side thread, drafts and chat history");
}

async function phone(page, other) {
  await sizeCheck(page);
  await snap(page, "pairing-phone");
  await pair(page, false);
  assert.equal(await page.evaluate(() => localStorage.length), 0);
  await page.tap("#main-pane .assistant [data-parent]");
  assert.ok(await page.isVisible("#thread"));
  assert.ok(!await page.isVisible("#room"));
  await sizeCheck(page);
  await snap(page, "thread-phone");
  await page.tap("#close-thread");
  await page.tap("#menu");
  await page.locator("#sessions:visible").waitFor();
  await snap(page, "chats-phone");
  await page.tap("#hide-rail");
  await send(page, '<img src=x onerror=alert(1)> [link](javascript:alert(1))');
  await other.locator("#main-pane .assistant").nth(1).waitFor();
  assert.equal(await page.locator(".user .prose img").count(), 0);
  await sizeCheck(page);
  await page.setViewportSize({ width: 390, height: 844 });
  await snap(page, "chat-phone");
  await page.tap("#menu");
  await page.tap("#host");
  await page.tap("#logout");
  await page.locator("#pair-form:visible").waitFor();
  assert.equal(await page.locator(".assistant").count(), 0);
  assert.equal(await page.evaluate(() => sessionStorage.length), 0);
  assert.ok(await other.isVisible("#shell"));
  console.log("PASS phone pairing, 320px layout, full-screen threads, live second browser and disconnect");
}

async function reconnect(page) {
  await page.fill("#main-pane textarea", "My offline draft");
  await host.stop();
  await page.locator("#banner:visible").waitFor();
  assert.ok(await page.isDisabled("#main-pane .send"));
  await host.start([
    program('fn main(){return !fs_write("trip.txt",db_text("Walk by the lake"));}'),
    message("Saved. <svg onload=alert(1)> [link](javascript:alert(1))")
  ]);
  await page.locator("body.online").waitFor();
  assert.equal(await page.inputValue("#main-pane textarea"), "My offline draft");
  await send(page, "Save this plan in my files");
  await page.getByRole("button", { name: "Allow", exact: true }).waitFor();
  await snap(page, "permission");
  await page.getByRole("button", { name: "Allow", exact: true }).click();
  const response = page.locator("#main-pane .assistant").last();
  await page.getByText("Saved. <svg", { exact: false }).waitFor();
  assert.equal(await response.locator(".prose svg,.prose a").count(), 0);
  await page.click(".activity summary");
  await page.getByText("Flexscript", { exact: true }).waitFor();
  await sizeCheck(page);
  await page.getByRole("button", { name: "Chat permissions" }).click();
  await snap(page, "saved-permissions");
  await page.getByRole("button", { name: "Ask again for Write workspace files" }).click();
  await page.locator("#chat-access").waitFor({ state: "hidden" });
  await page.click("#close-dialog");
  await host.start([streaming("An early draft", "An early draft to discard", 250),message("Updated plan")]);
  await page.locator("body.online").waitFor();
  await page.waitForFunction(() => !document.querySelector("#create").disabled);
  await send(page, "Write a plan");
  await page.getByText("An early draft", { exact: true }).waitFor();
  await page.locator('#main-pane [aria-label="Steer reply"]').waitFor();
  assert.ok(await page.isVisible('#main-pane [aria-label="Stop reply"]'));
  const editor = page.locator("#main-pane textarea");
  await editor.fill("Focus on today");
  await sizeCheck(page);
  await snap(page, "steering");
  await editor.press("Enter");
  await page.getByText("Updated plan", { exact: true }).waitFor();
  assert.equal(await editor.inputValue(), "");
  assert.equal(await page.getByText("Focus on today", { exact: true }).count(), 1);
  assert.equal(await page.getByText("An early draft to discard", { exact: true }).count(), 0);
  console.log("PASS live web steering with a separate Stop and keyboard submit");
  await host.start([streaming("Waiting…", "Waiting… Too late", 250)]);
  await page.locator("body.online").waitFor();
  await page.waitForFunction(() => !document.querySelector("#create").disabled);
  await send(page, "Run this until I stop it");
  await page.locator("#main-pane .live .prose").waitFor();
  await page.click('#main-pane [aria-label="Stop reply"]');
  await page.locator("#main-pane .live").waitFor({ state: "hidden" });
  await delay(50);
  const limit = usageLimit();
  await host.start([limit.response]);
  await page.locator("body.online").waitFor();
  await page.waitForFunction(() => !document.querySelector("#create").disabled);
  await send(page, "Trigger usage limit");
  const errSection = page.locator("#main-pane .activity[open] section.error").last();
  await errSection.waitFor();
  const errLink = errSection.locator("a");
  assert.equal(await errLink.getAttribute("href"), "https://chatgpt.com/settings/usage");
  assert.equal(await errLink.getAttribute("target"), "_blank");
  assert.equal(await errLink.getAttribute("rel"), "noopener noreferrer");
  assert.match(await errSection.innerText(), new RegExp(`You've hit your usage limit.*${limit.year}`));
  assert.equal(await errSection.locator("img,svg,script").count(), 0);
  host.revoke();
  await page.locator("#pair-form:visible").waitFor();
  assert.equal(await page.locator(".message").count(), 0);
  console.log("PASS reconnect with draft, decision, activity, escaped content, stop and remote revocation");
}

try {
  await host.start([streaming("I’d start with a short", answer, 10)]);
  browser = await chromium.launch({ executablePath: process.env.CHROMIUM || "/usr/bin/chromium",
    args: ["--disable-dev-shm-usage", "--no-first-run"], headless: true });
  const primary = await pageAt(1440, 960);
  await desktop(primary);
  const small = await pageAt(320, 640, true);
  await phone(small, primary);
  await reconnect(primary);
  assert.deepEqual(errors, []);
} catch (error) {
  let index = 0;
  for (const context of browser?.contexts() || []) {
    for (const page of context.pages()) await snap(page, "failure-" + (++index)).catch(() => {});
  }
  throw error;
} finally {
  await browser?.close();
  await host.close();
}
