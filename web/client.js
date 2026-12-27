// An origin includes the port. A cookie would also be sent to unrelated
// services sharing this computer's DNS name on other ports.
const grantKey = "collie.web.grant";
const storage = remembered => remembered ? localStorage : sessionStorage;

function savedGrant() {
  try { return sessionStorage.getItem(grantKey) || localStorage.getItem(grantKey); }
  catch { return null; }
}

function forget(grant) {
  for (const remembered of [true, false]) {
    try {
      const area = storage(remembered);
      if (area.getItem(grantKey) === grant) area.removeItem(grantKey);
    } catch { /* The browser may have disabled storage. */ }
  }
}

async function post(path, body, grant, signal) {
  const headers = { "Content-Type": "application/json", "X-Collie": "1" };
  if (grant) headers.Authorization = "Bearer " + grant;
  const response = await fetch("/api/" + path, {
    method: "POST", mode: "same-origin", credentials: "omit", redirect: "error",
    cache: "no-store", headers, body: JSON.stringify(body), signal
  });
  const result = await response.json();
  if (!response.ok) throw Object.assign(new Error(result.error), { status: response.status });
  return result;
}

export class Client {
  grant = savedGrant();
  online = false;
  sending = false;
  epoch = 0;
  cards = [];
  sessions = [];
  state = {};

  constructor(ui) {
    this.ui = ui;
    addEventListener("online", () => this.retry());
    addEventListener("offline", () => this.offline());
    document.addEventListener("visibilitychange", () => {
      if (!document.hidden && !this.online) this.retry();
    });
    addEventListener("storage", event => {
      if (event.key === grantKey && this.grant && event.oldValue === this.grant) this.reset();
    });
  }

  get locked() {
    return !this.online || this.sending || this.state.pending || !this.state.session_id;
  }

  async pair(code, remember) {
    const { token } = await post("pair", { code, remember }, null, AbortSignal.timeout(10000));
    try {
      sessionStorage.removeItem(grantKey);
      storage(remember).setItem(grantKey, token);
    } catch {
      this.ui.notice("This browser cannot save access. You’ll need another code after reloading.");
    }
    this.grant = token;
    this.start();
  }

  start() {
    if (!this.grant) return this.ui.pair();
    this.ui.connect();
    this.sync(++this.epoch);
  }

  async logout() {
    const epoch = this.epoch;
    try {
      await post("logout", {}, this.grant, AbortSignal.timeout(8000));
    } catch (error) {
      if (error.status !== 401) throw error;
    }
    if (this.epoch === epoch) this.reset();
  }

  reset(message) {
    this.epoch++;
    clearTimeout(this.timer);
    this.poll?.abort();
    forget(this.grant);
    this.grant = null;
    this.cursor = null;
    this.cards = [];
    this.sessions = [];
    this.state = {};
    this.sending = this.online = false;
    this.ui.pair(message);
  }

  offline() {
    if (!this.grant) return;
    this.online = false;
    this.ui.status();
  }

  retry() {
    if (!this.grant || this.online) return;
    clearTimeout(this.timer);
    this.poll?.abort();
    this.sync(this.epoch);
  }

  async sync(epoch, backoff = 600) {
    const controller = this.poll = new AbortController();
    const timeout = setTimeout(() => controller.abort(), 23000);
    let next;
    try {
      next = await post("sync", this.cursor || {}, this.grant, controller.signal);
    } catch (error) {
      if (epoch !== this.epoch || this.poll !== controller) return;
      if (error.status === 401) return this.reset("Your pairing ended. Enter a new code to reconnect.");
      this.offline();
      this.timer = setTimeout(() => this.sync(epoch, Math.min(8000, backoff * 2)), backoff);
      return;
    } finally { clearTimeout(timeout); }
    if (this.epoch !== epoch || this.poll !== controller) return;
    const wasOffline = !this.online;
    this.online = true;
    if (!next.unchanged) {
      const previous = this.cursor;
      const switched = this.state.session_id !== next.state.session_id;
      const reset = previous?.run !== next.run || previous.history !== next.history || switched;
      const menu = !!next.sessions;
      if (menu) this.sessions = next.sessions;
      if (!next.offset) this.cards = next.cards;
      else this.cards = this.cards.concat(next.cards);
      this.state = next.state;
      this.machine = next.machine;
      this.edit = next.edit;
      const { run, revision, history } = next;
      this.cursor = { run, revision, history, menu: next.menu, count: this.cards.length };
      this.ui.snapshot({ switched, reset, menu, added: next.cards.length });
    } else if (wasOffline) this.ui.status();
    this.sync(epoch);
  }

  // Never resend an uncertain action. Every write is tied to the exact
  // service instance, conversation and decision visible at submission.
  async command(action, fields = {}) {
    if (this.locked) return false;
    const epoch = this.epoch;
    const cmd = { ...fields, action, edit: this.edit, run: this.cursor.run, session: this.state.session_id };
    this.sending = true;
    this.ui.status();
    try {
      const accepted = await post("command", cmd, this.grant, AbortSignal.timeout(10000));
      if (epoch !== this.epoch || cmd.run !== this.cursor.run) return false;
      if (this.edit < accepted.edit) this.state.pending = true;
      return true;
    } catch (error) {
      if (epoch !== this.epoch) return false;
      if (error.status === 401) this.reset("Your pairing ended. Get a new code to reconnect.");
      else this.ui.notice(error.status ? error.message :
        "Delivery uncertain. Check the conversation before trying again.");
      return false;
    } finally {
      if (epoch === this.epoch) {
        this.sending = false;
        this.ui.status();
      }
    }
  }

  async screenFrame(frame, signal) {
    if (!this.online || !this.cursor?.run || !this.state.session_id || !this.grant) return null;
    const response = await fetch("/api/screen", {
      method: "POST", mode: "same-origin", credentials: "omit", redirect: "error",
      cache: "no-store",
      headers: { "Content-Type": "application/json", "X-Collie": "1", Authorization: "Bearer " + this.grant },
      body: JSON.stringify({ run: this.cursor.run, session: this.state.session_id, frame }),
      signal
    });
    if (response.status === 401) {
      this.reset("Your pairing ended. Enter a new code to reconnect.");
      return null;
    }
    if (response.status === 204) return { unchanged: true };
    if (!response.ok) throw Object.assign(new Error("Stream unavailable"), { status: response.status });
    return { frame: Number(response.headers.get("X-Collie-Frame")) || frame, blob: await response.blob() };
  }

  async screenInput(op, a = 0, b = 0, text = "") {
    if (!this.online || !this.cursor?.run || !this.state.session_id || !this.state.box_running || !this.state.box_manual) {
      return false;
    }
    try {
      await post("screen-input", { run: this.cursor.run, session: this.state.session_id, op, a, b, text },
        this.grant, AbortSignal.timeout(5000));
      return true;
    } catch (error) {
      if (error.status === 401) this.reset("Your pairing ended. Enter a new code to reconnect.");
      return false;
    }
  }
}
