import { Client } from "./client.js";
import { el, icon, links, prose } from "./format.js";

const $ = selector => document.querySelector(selector);
const phone = matchMedia("(max-width: 820px)");
const drafts = new Map();
const threads = new Map();
const client = new Client({ connect, pair: showPairing, status, snapshot, notice });
let toastTimer, lastNotice, focusBeforeThread;
let browserDismissed = false, wasBoxActive = false, streamEpoch = 0, streamAbort = null, streamFrame = 0, lastMoveAt = 0;
const screenCanvas = $("#screen-canvas");
const screenCtx = screenCanvas.getContext("2d");
const isMessage = card => card.kind === "user" || card.kind === "assistant";
const plural = n => n === 1 ? "1 reply" : n + " replies";
const activityTitles = {
  source: "Flexscript", result: "Result", thinking: "Thinking", progress: "Progress",
  worker_result: "Worker result", feedback: "Feedback", error: "Error"
};

function showText(node, text) {
  node.textContent = text || "";
  node.hidden = !text;
}

function notice(text) {
  clearTimeout(toastTimer);
  showText($("#toast"), text);
  toastTimer = setTimeout(() => showText($("#toast"), ""), 4800);
}

async function copy(text) {
  try {
    await navigator.clipboard.writeText(text);
    notice("Copied");
  } catch { notice("Copy unavailable. Select the text to copy it."); }
}

function button(label, fn, css = "", symbol) {
  const b = el("button", css);
  b.type = "button";
  b.title = label;
  b.setAttribute("aria-label", label);
  if (symbol) b.append(icon(symbol));
  else b.textContent = label;
  b.onclick = fn;
  return b;
}

function byline(name, time) {
  const row = el("div", "byline");
  if (name === "Collie") {
    const avatar = el("img");
    avatar.src = "/collie.png";
    avatar.alt = "";
    row.append(avatar);
  }
  row.append(name);
  if (time) row.append(time);
  return row;
}

function drawMessage(card, parent) {
  const user = card.kind === "user";
  const article = el("article", "message " + card.kind + (parent ? " parent" : ""));
  const text = card.text || "";
  const time = el("time", "", card.local_stamp?.split(" ").at(-1));
  time.title = card.local_stamp || "";
  if (!user || parent) article.append(byline(user ? "You" : "Collie", time));
  article.append(user ? el("div", "prose", text) : prose(text));
  if (parent) return article;

  const actions = el("div", "actions");
  if (user) actions.append(time);
  if (!card.thread_id) {
    const reply = button("Reply in thread", () => openThread(card.id), "", "thread");
    reply.dataset.parent = card.id;
    actions.append(reply);
  }
  actions.append(button("Copy message", () => copy(text), "", "copy"));
  article.append(actions);
  return article;
}

function addCard(container, card) {
  if (isMessage(card)) {
    container.append(drawMessage(card, false));
    return;
  }
  if (!card.text) return;
  let activity = container.lastElementChild;
  if (activity?.tagName !== "DETAILS") {
    activity = el("details", "activity");
    const summary = el("summary");
    summary.append(icon("spark"), "Activity", icon("chevron"));
    activity.append(summary);
    container.append(activity);
  }
  const item = el("section", card.kind === "error" ? "error" : "");
  item.append(el("strong", "", activityTitles[card.kind] || "Activity"));
  if (["source", "result", "worker_result"].includes(card.kind)) item.append(el("pre", "", card.text));
  else if (card.kind === "error") links(item, card.text);
  else item.append(card.text);
  activity.append(item);
  if (card.kind === "error") activity.open = true;
}

class Pane {
  constructor(root) {
    this.root = root;
    root.append($("#pane").content.cloneNode(true));
    for (const name of ["scroll", "messages", "intro", "jump", "live", "composer", "decision", "send"]) {
      this[name] = root.querySelector("." + name);
    }
    const input = this.input = root.querySelector("textarea");
    this.thread = 0;
    this.follow = true;
    this.scroll.onscroll = () => {
      this.follow = this.scroll.scrollHeight - this.scroll.clientHeight - this.scroll.scrollTop < 64;
      this.jump.hidden = this.follow;
    };
    this.jump.onclick = () => { this.follow = true; this.bottom(); };
    this.root.querySelectorAll("[data-prompt]").forEach(b => {
      b.onclick = () => {
        input.value = b.dataset.prompt;
        input.oninput();
        input.focus();
      };
    });
    input.oninput = () => {
      if (this.key) drafts.set(this.key, input.value);
      this.fit();
      this.controls();
    };
    input.onkeydown = event => {
      if (event.key !== "Enter" || event.isComposing || event.shiftKey) return;
      if (matchMedia("(pointer: coarse)").matches && !event.ctrlKey && !event.metaKey) return;
      event.preventDefault();
      if (!client.state.busy) this.submit();
    };
    this.composer.onsubmit = event => { event.preventDefault(); this.submit(); };
    this.send.onclick = event => {
      if (client.state.busy) {
        event.preventDefault();
        client.command("cancel");
      }
    };
  }

  fit() {
    this.input.style.height = "auto";
    this.input.style.height = this.input.scrollHeight + "px";
  }

  bottom() {
    if (!this.follow || !this.root.clientWidth) return;
    this.scroll.scrollTop = this.scroll.scrollHeight;
    this.jump.hidden = true;
  }

  async submit() {
    if (client.state.busy || this.send.disabled) return;
    const key = this.key;
    const value = this.input.value;
    if (!value.trim()) return;
    if (new TextEncoder().encode(value).length > 32000) return notice("This message exceeds 32,000 bytes.");
    this.follow = true;
    if (!await client.command("send", { text: value, thread: this.thread })) return;
    if (drafts.get(key) === value) drafts.delete(key);
    if (key === this.key && value === this.input.value) {
      this.input.value = "";
      this.fit();
      this.controls();
      if (!phone.matches) this.input.focus();
      this.bottom();
    }
  }

  show(thread = 0, reset = false) {
    const key = client.state.session_id + "/" + thread;
    const changed = key !== this.key;
    if (changed) {
      this.key = key;
      this.thread = thread;
      this.follow = true;
      this.input.value = drafts.get(key) || "";
      this.input.placeholder = thread ? "Reply in thread…" : "Message Collie…";
      this.input.setAttribute("aria-label", thread ? "Reply in thread" : "Message Collie");
      this.fit();
    }
    if (changed || reset) {
      this.messages.replaceChildren();
      this.rendered = 0;
      if (thread) this.messages.append(drawMessage(client.cards[thread - 1], true));
    }
    for (; this.rendered < client.cards.length; this.rendered++) {
      const card = client.cards[this.rendered];
      if ((card.thread_id || 0) === thread) addCard(this.messages, card);
    }
    this.intro.hidden = thread !== 0 || !!this.messages.childElementCount || client.state.busy;
    this.updateLive();
    this.controls();
    this.bottom();
  }

  updateLive() {
    const { busy, reply_thread, stream, status: activity } = client.state;
    const active = busy && (reply_thread || 0) === this.thread;
    this.live.hidden = !active;
    if (!active) {
      this.live.replaceChildren();
      return;
    }
    if (!this.live.childElementCount) {
      this.live.append(byline("Collie"), el("div", "prose"), el("div", "working"));
    }
    showText(this.live.children[1], stream);
    this.live.lastElementChild.textContent = activity || (stream ? "Replying…" : "Working…");
  }

  controls() {
    const { busy, authenticated, reply_thread, continuation, permission_request: ask } = client.state;
    const here = this.thread === (reply_thread || 0);
    const stop = !!busy && here;
    if (stop !== this.stop) {
      this.stop = stop;
      this.send.replaceChildren(icon(stop ? "stop" : "send"));
      this.send.classList.toggle("stop", stop);
      this.send.setAttribute("aria-label", stop ? "Stop reply" : "Send message");
    }
    this.send.disabled = client.locked || (!stop && (busy || !authenticated || !!continuation || !this.input.value.trim()));
    const token = JSON.stringify([ask, here, continuation, !!busy, reply_thread, client.state.script_reason]);
    if (this.prompt !== token) {
      this.prompt = token;
      this.decision.replaceChildren();
      if (!here && (busy || continuation || ask?.request_id)) {
        const target = reply_thread ? "thread" : "main chat";
        this.decision.append(button("Go to active " + target, () => {
          if (reply_thread) openThread(reply_thread);
          else closeThread();
        }));
      } else if (ask?.request_id) this.permission(ask);
      else if (continuation && !busy) {
        const actions = el("footer");
        actions.append(button("Resume", () => client.command("resume"), "primary"),
          button("Discard", () => client.command("discard"), "danger"));
        this.decision.append(el("h3", "", "Program paused"),
          el("p", "", client.state.script_reason || "Resume the saved program or discard it."), actions);
      }
      this.decision.hidden = !this.decision.childElementCount;
    }
    this.decision.querySelectorAll("footer button").forEach(b => { b.disabled = client.locked; });
  }

  permission(ask) {
    const decide = choice => client.command("permission", { id: ask.request_id, key: ask.key, choice });
    this.decision.append(el("h3", "", ask.title || ask.key));
    if (ask.detail || ask.operation) this.decision.append(el("p", "", ask.detail || ask.operation));
    if (!ask.can_allow) this.decision.append(el("p", "", "This access can’t be granted on the web."));
    this.decision.append(el("p", "", "Permission choices are saved for this chat and its workers."));
    const actions = el("footer");
    if (ask.can_allow) actions.append(button("Allow", () => decide("allow"), "primary"));
    actions.append(button("Deny", () => decide("deny")), button("Stop task", () => decide("stop"), "danger"));
    this.decision.append(actions);
  }

  clear() {
    this.key = this.prompt = null;
    this.input.value = "";
    this.messages.replaceChildren();
    this.live.replaceChildren();
    this.decision.replaceChildren();
  }
}

const main = new Pane($("#main-pane"));
const side = new Pane($("#thread-pane"));

function updateThreads() {
  threads.clear();
  for (const card of client.cards) {
    if (!card.thread_id || !isMessage(card)) continue;
    const thread = threads.get(card.thread_id) || { count: 0 };
    thread.count++;
    thread.last = card;
    threads.delete(card.thread_id);
    threads.set(card.thread_id, thread);
  }
  showText($("#threads b"), threads.size || "");
  main.messages.querySelectorAll("[data-parent]").forEach(b => {
    const n = threads.get(Number(b.dataset.parent))?.count || 0;
    if (Number(b.dataset.replies || "0") === n) return;
    b.dataset.replies = n;
    b.classList.toggle("has-replies", n > 0);
    b.replaceChildren(icon("thread"));
    if (n) b.append(plural(n));
    const label = n ? "View thread with " + plural(n) : "Reply in thread";
    b.setAttribute("aria-label", label);
    b.title = label;
  });
  if (!$("#thread").hidden && !$("#thread-list").hidden) drawThreads();
}

function drawThreads() {
  const list = $("#thread-list");
  list.replaceChildren();
  if (!threads.size) list.append(el("p", "empty-list", "Choose the reply icon under a message to start a thread."));
  for (const [id, info] of [...threads].reverse()) {
    const parent = client.cards[id - 1];
    if (!parent || !isMessage(parent)) continue;
    const link = button("Open thread", () => openThread(id), "thread-link");
    link.removeAttribute("aria-label");
    link.replaceChildren(el("strong", "ellipsis", parent.text),
      el("span", "ellipsis", info.last.text), el("small", "", plural(info.count)));
    list.append(link);
  }
}

function openThread(id) {
  if (id && !isMessage(client.cards[id - 1] || {})) return;
  closeBrowser(false);
  if ($("#thread").hidden) focusBeforeThread = document.activeElement;
  $("#thread").hidden = false;
  document.body.classList.add("thread-open");
  $("#thread-title").textContent = id ? "Thread" : "Threads";
  $("#thread-list").hidden = !!id;
  side.root.hidden = !id;
  if (id) {
    side.show(id);
    if (!phone.matches) side.input.focus();
    else $("#close-thread").focus();
  } else {
    drawThreads();
    $("#close-thread").focus();
  }
  main.bottom();
}

function closeThread() {
  if ($("#thread").hidden) return;
  document.body.classList.remove("thread-open");
  $("#thread").hidden = true;
  side.clear();
  main.fit();
  main.bottom();
  focusBeforeThread?.focus({ preventScroll: true });
  focusBeforeThread = null;
}

function navigation(show) {
  const visible = phone.matches && show;
  $("#shade").hidden = !visible;
  document.body.classList.toggle("nav-open", visible);
  $("#room").inert = visible;
  $("#menu").setAttribute("aria-expanded", visible);
  if (visible) $("#hide-rail").focus();
  else if (phone.matches) $("#menu").focus();
}

function drawMenu() {
  const nav = $("#sessions");
  const search = $("#search").value.trim().toLocaleLowerCase();
  const today = new Date();
  today.setHours(0, 0, 0, 0);
  let group;
  const items = [];
  for (const session of client.sessions) {
    const name = session.empty ? "New chat" : session.title || "Conversation";
    if (!name.toLocaleLowerCase().includes(search)) continue;
    const next = session.updated >= today ? "Today" :
      (session.updated >= today - 6 * 86400000 ? "This week" : "Earlier");
    if (group !== next) items.push(el("div", "group", group = next));
    const link = button(name, () => changeChat(session.id), "nav-item");
    link.replaceChildren(el("span", "", name));
    if (session.id === client.state.session_id) link.setAttribute("aria-current", "page");
    items.push(link);
  }
  if (!items.length) items.push(el("p", "empty-list", search ? "No matching chats" : "No conversations yet"));
  nav.replaceChildren(...items);
}

async function changeChat(id) {
  if (client.locked) return;
  if (id === client.state.session_id) {
    navigation(false);
    closeThread();
    return;
  }
  if (client.state.busy) return notice("Finish or stop the active reply before switching chats.");
  if (!await client.command(id ? "open" : "new", id ? { id } : {})) return;
  navigation(false);
  closeThread();
  $("#search").value = "";
  drawMenu();
  if (!phone.matches) main.input.focus();
}

function savedAccess() {
  const summary = $("#idle-summary");
  summary.checked = !client.state.idle_summary_disabled;
  summary.disabled = !client.online || client.locked || !!client.state.busy;
  const { grants = [], can_reset } = client.state;
  const section = $("#chat-access");
  section.hidden = $("#access").hidden = !grants.length;
  const list = $("#grants");
  const version = JSON.stringify([client.state.session_id, grants]);
  if (list.dataset.version !== version) {
    list.dataset.version = version;
    list.replaceChildren();
    for (const grant of grants) {
      const row = el("div", "grant");
      const name = el("span", "", grant.title);
      name.append(el("small", grant.allowed ? "allowed" : "", grant.allowed ? "Allowed" : "Denied"));
      const reset = button("Ask again", () => client.command("ask_again", { key: grant.key }));
      reset.setAttribute("aria-label", "Ask again for " + grant.title);
      row.append(name, reset);
      list.append(row);
    }
  }
  $("#access-hint").hidden = !!can_reset;
  for (const reset of list.querySelectorAll("button")) reset.disabled = !can_reset || client.locked;
}

function resetCanvas() {
  streamFrame = 0;
  screenCtx.fillStyle = "#080f13";
  screenCtx.fillRect(0, 0, screenCanvas.width, screenCanvas.height);
  $("#screen-loading").hidden = false;
}

function stopStream() {
  streamEpoch++;
  streamAbort?.abort();
  streamAbort = null;
}

async function runStream(epoch) {
  while (epoch === streamEpoch && client.online && client.state.box_running &&
         !$("#browser-panel").hidden && !document.hidden) {
    const controller = streamAbort = new AbortController();
    const timer = setTimeout(() => controller.abort(), 12000);
    try {
      const result = await client.screenFrame(streamFrame, controller.signal);
      if (epoch !== streamEpoch) return;
      if (!result) break;
      if (result.unchanged) continue;
      streamFrame = result.frame;
      const bitmap = await createImageBitmap(result.blob);
      if (epoch !== streamEpoch) { bitmap.close(); return; }
      screenCtx.drawImage(bitmap, 0, 0, screenCanvas.width, screenCanvas.height);
      bitmap.close();
      $("#screen-loading").hidden = true;
    } catch {
      if (epoch !== streamEpoch) return;
      await new Promise(resolve => setTimeout(resolve, 350));
    } finally {
      clearTimeout(timer);
      if (streamAbort === controller) streamAbort = null;
    }
  }
}

function syncStream() {
  const active = client.online && !!client.state.box_running && !$("#browser-panel").hidden && !document.hidden;
  if (!active) {
    stopStream();
    return;
  }
  if (streamAbort) return;
  runStream(++streamEpoch);
}

function openBrowser() {
  closeThread();
  $("#browser-panel").hidden = false;
  document.body.classList.add("browser-open");
  updateBrowser();
  if (client.state.box_running && client.state.box_manual) screenCanvas.focus();
  main.bottom();
}

function closeBrowser(userInitiated = false) {
  if ($("#browser-panel").hidden) return;
  if (userInitiated && (client.state.box_running || client.state.box_starting)) browserDismissed = true;
  stopStream();
  document.body.classList.remove("browser-open");
  $("#browser-panel").hidden = true;
  main.fit();
  main.bottom();
}

function updateBrowser() {
  const { box_available, box_running, box_manual, box_starting, box_error, busy, continuation, status: activity } = client.state;
  const active = !!(box_running || box_starting);
  $("#browser").hidden = !(box_available || active);
  $("#browser .dot").hidden = !active;
  const prevActive = wasBoxActive;
  wasBoxActive = active;
  if (active && !prevActive) {
    browserDismissed = false;
    openBrowser();
  } else if (!active && prevActive) {
    browserDismissed = false;
    resetCanvas();
    stopStream();
  }
  $("#box-stop").hidden = !active;
  $("#box-stop").disabled = client.locked;
  $("#box-idle").hidden = active;
  $("#box-starting").hidden = !box_starting || !!box_running;
  $("#box-live").hidden = !box_running;
  $("#box-start").disabled = client.locked || !!busy || !!continuation;
  showText($("#box-error"), box_running ? "" : box_error);
  showText($("#box-live-error"), box_running ? box_error : "");
  $("#box-owner").textContent = box_manual ? "You have control" : "Live · Linux";
  $("#box-control").textContent = box_manual ? "Give to Collie" : (busy ? "Stop and take control" : "Take control");
  $("#box-control").disabled = client.locked || (!!box_manual && !!busy);
  $("#screen-input-bar").hidden = !box_manual;
  screenCanvas.classList.toggle("manual", !!box_manual);
  showText($("#box-activity"), box_running && busy ? activity : "");
  $("#box-guide").textContent = box_manual
    ? "Click or type inside Firefox, or use the controls below. Choose Give to Collie when you’re done."
    : "Ask Collie to browse in chat, or take control to use your mouse and keyboard.";
  if (browserDismissed && !active) browserDismissed = false;
  syncStream();
}

function canvasPoint(event) {
  const rect = screenCanvas.getBoundingClientRect();
  if (!rect.width || !rect.height) return null;
  const x = Math.max(0, Math.min(959, Math.round((event.clientX - rect.left) * 960 / rect.width)));
  const y = Math.max(0, Math.min(539, Math.round((event.clientY - rect.top) * 540 / rect.height)));
  return [x, y];
}

function keyName(event) {
  const map = {
    Enter: "enter", Backspace: "backspace", Tab: "tab", Escape: "esc",
    ArrowUp: "Up", ArrowDown: "Down", ArrowLeft: "Left", ArrowRight: "Right",
    Home: "Home", End: "End", PageUp: "pageup", PageDown: "pagedown",
    Insert: "Insert", Delete: "Delete"
  };
  let key = map[event.key];
  if (!key && /^F([1-9]|1[0-2])$/.test(event.key)) key = event.key;
  if (!key && (event.ctrlKey || event.altKey) && /^[a-z0-9]$/i.test(event.key)) key = event.key.toLowerCase();
  if (!key) return null;
  if (event.shiftKey && event.key.length === 1) key = "shift+" + key;
  else if (event.shiftKey && !["enter", "backspace", "esc"].includes(key)) key = "shift+" + key;
  if (event.altKey) key = "alt+" + key;
  if (event.ctrlKey) key = "ctrl+" + key;
  return key;
}

function status() {
  document.body.classList.toggle("online", client.online);
  const label = client.online ? "Connected" : client.cursor ? "Reconnecting…" : "Connecting…";
  document.querySelectorAll(".status").forEach(s => { s.textContent = label; });
  const signedOut = client.online && client.state.authenticated === false;
  let message = "";
  if (!client.online) {
    message = client.cursor ? "Reconnecting to your computer… Your draft is still here." : "Connecting to your computer…";
  } else if (signedOut) {
    message = "Sign in to Codex on " + client.machine + " to send messages.";
  }
  $("#banner").hidden = !message;
  $("#banner span").textContent = message;
  $("#refresh-login").hidden = !signedOut;
  $("#refresh-login").disabled = client.locked || !!client.state.busy;
  $("#create").disabled = $("#mobile-new").disabled = client.locked || !!client.state.busy;
  savedAccess();
  updateBrowser();
  main.controls();
  if (!$("#thread").hidden && !side.root.hidden) side.controls();
}

function snapshot({ switched, reset, menu, added }) {
  if (switched) {
    wasBoxActive = false;
    browserDismissed = false;
    resetCanvas();
    closeBrowser(false);
    closeThread();
  }
  if (menu || switched) {
    $("#device").textContent = $("#connected-name").textContent = client.machine;
    const current = client.sessions.find(row => row.id === client.state.session_id);
    $("#title").textContent = current?.empty ? "New chat" : current?.title || "Main chat";
    drawMenu();
  }
  const alert = client.state.notice_id && client.cursor.run + client.state.notice_id;
  if (alert && alert !== lastNotice) {
    lastNotice = alert;
    notice(client.state.notice);
  }
  status();
  main.show(0, reset);
  if (reset || added) updateThreads();
  if (!$("#thread").hidden && !side.root.hidden) {
    if (!client.cards[side.thread - 1]) closeThread();
    else side.show(side.thread, reset);
  }
  main.bottom();
}

function showPairing(message) {
  $("#connection").close();
  navigation(false);
  wasBoxActive = false;
  browserDismissed = false;
  resetCanvas();
  closeBrowser(false);
  $("#browser").hidden = true;
  closeThread();
  main.clear();
  side.clear();
  lastNotice = null;
  drafts.clear();
  threads.clear();
  $("#thread-list").replaceChildren();
  $("#sessions").replaceChildren();
  savedAccess();
  $("#search").value = "";
  $("#title").textContent = "Main chat";
  $("#device").textContent = $("#connected-name").textContent = "Your computer";
  $("#shell").hidden = true;
  $("#pairing").hidden = false;
  $("#pair-code").value = "";
  if (!phone.matches) $("#pair-code").focus();
  showText($("#pair-error"), message);
  showText($("#toast"), "");
}

function connect() {
  $("#pair-code").value = "";
  $("#pairing").hidden = true;
  $("#shell").hidden = false;
  status();
}

$("#pair-form").onsubmit = async event => {
  event.preventDefault();
  const code = $("#pair-code").value.replace(/[\s-]/g, "");
  if (!/^\d{10}$/.test(code)) return showText($("#pair-error"), "Enter the 10 digits shown on your computer.");
  $("#pair-button").disabled = true;
  showText($("#pair-error"), "");
  try { await client.pair(code, $("#remember").checked); }
  catch (error) {
    showText($("#pair-error"), error.status ? error.message : "Can’t reach Collie. Check the connection and try a fresh code.");
    $("#pair-code").select();
  } finally { $("#pair-button").disabled = false; }
};
$("#copy-command").onclick = () => copy("collie pair");
$("#refresh-login").onclick = () => client.command("refresh_login");
$("#threads").onclick = () => openThread(0);
$("#close-thread").onclick = closeThread;
$("#browser").onclick = () => {
  if (!$("#browser-panel").hidden) closeBrowser(true);
  else { browserDismissed = false; openBrowser(); }
};
$("#close-browser").onclick = () => closeBrowser(true);
$("#box-start").onclick = () => client.command("box_start");
$("#box-stop").onclick = () => client.command("box_stop");
$("#box-control").onclick = () => client.command(client.state.box_manual ? "box_release" : "box_take");
$("#screen-type-form").onsubmit = event => {
  event.preventDefault();
  const input = $("#screen-type-input");
  const text = input.value;
  if (!text) return;
  const clean = text.replace(/[^\x20-\x7e]/g, "").slice(0, 512);
  if (!clean) return notice("Only printable ASCII text can be typed into Firefox.");
  client.screenInput(5, 0, 0, clean);
  input.value = "";
};
document.querySelectorAll(".screen-keys button").forEach(b => {
  b.onclick = () => {
    if (b.dataset.key) client.screenInput(4, 0, 0, b.dataset.key);
    else if (b.dataset.scroll) client.screenInput(3, Number(b.dataset.scroll), 0, "");
  };
});
screenCanvas.addEventListener("pointerdown", event => {
  if (!client.state.box_running || !client.state.box_manual) return;
  const point = canvasPoint(event);
  if (!point) return;
  event.preventDefault();
  screenCanvas.focus();
  client.screenInput(2, point[0], point[1], event.button === 2 ? "right" : "");
});
screenCanvas.addEventListener("contextmenu", event => {
  if (client.state.box_running && client.state.box_manual) event.preventDefault();
});
screenCanvas.addEventListener("pointermove", event => {
  if (event.pointerType !== "mouse" || !client.state.box_running || !client.state.box_manual) return;
  const now = performance.now();
  if (now - lastMoveAt < 40) return;
  const point = canvasPoint(event);
  if (!point) return;
  lastMoveAt = now;
  client.screenInput(1, point[0], point[1], "");
});
screenCanvas.addEventListener("wheel", event => {
  if (!client.state.box_running || !client.state.box_manual) return;
  const point = canvasPoint(event);
  if (!point) return;
  event.preventDefault();
  const raw = Math.round(event.deltaY / 40) || Math.sign(event.deltaY);
  if (!raw) return;
  const steps = Math.max(-12, Math.min(12, raw));
  client.screenInput(1, point[0], point[1], "");
  client.screenInput(3, steps, 0, "");
}, { passive: false });
screenCanvas.addEventListener("keydown", event => {
  if (!client.state.box_running || !client.state.box_manual) return;
  if (event.metaKey) return;
  const combo = keyName(event);
  if (combo) {
    event.preventDefault();
    client.screenInput(4, 0, 0, combo);
    return;
  }
  if (!event.ctrlKey && !event.altKey && event.key.length === 1) {
    const code = event.key.charCodeAt(0);
    if (code >= 32 && code <= 126) {
      event.preventDefault();
      client.screenInput(5, 0, 0, event.key);
    }
  }
});
screenCanvas.addEventListener("paste", event => {
  if (!client.state.box_running || !client.state.box_manual) return;
  const raw = event.clipboardData?.getData("text") || "";
  const clean = raw.replace(/[^\x20-\x7e]/g, "").slice(0, 512);
  if (!clean) return;
  event.preventDefault();
  client.screenInput(5, 0, 0, clean);
});
document.addEventListener("visibilitychange", syncStream);
$("#menu").onclick = () => navigation(true);
$("#shade").onclick = $("#hide-rail").onclick = () => navigation(false);
$("#search").oninput = drawMenu;
$("#create").onclick = $("#mobile-new").onclick = () => changeChat();
$("#access").onclick = $("#host").onclick = () => {
  showText($("#logout-error"), "");
  $("#connection").showModal();
};
$("#close-dialog").onclick = () => $("#connection").close();
$("#idle-summary").onchange = async event => {
  const disabled = !event.target.checked;
  await client.command("idle_summary_setting", { disabled });
  savedAccess();
};
$("#logout").onclick = async () => {
  $("#logout").disabled = true;
  try { await client.logout(); }
  catch { showText($("#logout-error"), "Couldn’t disconnect. Check your connection or run collie revoke on your computer."); }
  finally { $("#logout").disabled = false; }
};
document.addEventListener("keydown", event => {
  if (event.key !== "Escape" || $("#connection").open) return;
  if (document.activeElement === screenCanvas && client.state.box_manual) return;
  if (!$("#shade").hidden) navigation(false);
  else if (!$("#browser-panel").hidden) closeBrowser(true);
  else closeThread();
});
phone.onchange = () => navigation(false);
const observer = new ResizeObserver(() => {
  main.bottom();
  side.bottom();
});
observer.observe(main.scroll);
observer.observe(side.scroll);
client.start();
