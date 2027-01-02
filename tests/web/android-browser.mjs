// Run on a disposable Android 16 AVD named CollieBrowserCheck with a debug APK.
// ANDROID_SERIAL=emulator-5588 node tests/web/android-browser.mjs
// The app runs real VM programs, WebView and worker transitions. Only the model
// replies and site are fixtures. The system UI driver never supplies page state to the worker.
import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { randomUUID, createHash } from "node:crypto";
import { once } from "node:events";
import { writeFile } from "node:fs/promises";
import { createServer } from "node:http";
import { setTimeout as delay } from "node:timers/promises";
import { promisify } from "node:util";

const serial = process.env.ANDROID_SERIAL;
assert.match(serial ?? "", /^emulator-\d+$/);
const pkg = "org.flexscript.collie";
const command = promisify(execFile);
const raw = async (...args) => (await command("adb", ["-s", serial, ...args],
    { timeout: 50000, encoding: "buffer", maxBuffer: 4 << 20 })).stdout;
const adb = async (...args) => (await raw(...args)).toString().trim();
const shell = (...args) => adb("shell", ...args);
assert.equal((await adb("emu", "avd", "name")).split(/\r?\n/)[0], "CollieBrowserCheck");
assert.equal(await shell("getprop", "ro.kernel.qemu"), "1");
assert.equal(await shell("getprop", "ro.hardware"), "ranchu");
const runAs = (...args) => adb("exec-out", "run-as", pkg, ...args);
assert.match(await runAs("id"), /^uid=\d+/);
await runAs("mkdir", "-p", "files/test");

const events = [];
const profileKey="p"+randomUUID().replaceAll("-","");
const html = (heading, text) => '<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1">' +
    '<style>body{margin:0;font:18px sans-serif;background:#f3f5fc;color:#213553}' +
    'header{padding:4vw;background:#235685;color:white}input,button{box-sizing:border-box;' +
    'position:absolute;left:5vw;width:90vw;top:14vh;height:12vh;font:20px sans-serif}' +
    'button{background:#12875a;color:white;top:30vh;border:0;border-radius:20px}' +
    'section{padding:5vw;margin:4vw;height:20vh;background:#d7e5ef;border-radius:12px}</style>' +
    '<header>' + heading + '</header>' + text;

const site = createServer((req, res) => {
    const path = req.url;
    const saved = /\bcollie_test=present\b/.test(req.headers.cookie || "");
    const profile=new RegExp("\\b"+profileKey+"=([123])\\b").exec(req.headers.cookie || "")?.[1];
    events.push({ path, saved, profile });
    res.setHeader("Content-Type", "text/html; charset=utf-8");
    res.setHeader("Cache-Control", "no-store");
    if (/^\/parallel\/[123]$/.test(path)) {
        const n=path.at(-1), name=["","North","South","West"][n];
        res.setHeader("Set-Cookie",profileKey+"="+n+"; Path=/; Max-Age=86400; HttpOnly; SameSite=Lax");
        res.end(html(name+" studio",'<section>Browser '+n+'</section>'+
            '<button onclick="fetch(\'/confirm/'+n+'/\' + localStorage.getItem(\''+profileKey+'\'))">Confirm '+name+'</button>'+
            '<script>localStorage.setItem("'+profileKey+'","'+n+'");fetch("/ready/'+n+'")</script>'));
    } else if (path.startsWith("/check/")) {
        res.end(html("Check "+path.at(-1),'<script>fetch("/storage/'+path.at(-1)+'/"+(localStorage.getItem("'+profileKey+'")||"empty"))</script>'));
    } else if (path === "/login") {
        res.setHeader("Set-Cookie", "collie_test=present; Path=/; Max-Age=86400; HttpOnly; SameSite=Lax");
        res.end(html("Demo login", '<script>localStorage.setItem("test","saved");fetch("/signed-in")</script>'));
    } else if (path === "/demo") {
        res.end(html(saved ? "Welcome back, Demo" : "Signed out",
            '<input placeholder="Enter text" id="entry" autocomplete="off">' +
            '<button onclick="location.href=\'/next?text=\'+encodeURIComponent(entry.value)">Read article</button>' +
            '<script>fetch("/storage/"+(localStorage.getItem("test")||"empty"));' +
            'fetch("/viewport/"+innerWidth+"/"+devicePixelRatio)</script>'));
    } else if (path.startsWith("/next?")) {
        res.end(html("Article", Array.from({length: 16}, (_, i) => "<section>Section " + (i+1) + "</section>").join("") +
            '<script>let sent=false;onscroll=()=>{if(scrollY>90 && !sent){sent=true;fetch("/scroll")}}</script>'));
    } else if (path === "/private") {
        res.end(html("Private field", '<input type="password" placeholder="Password" oninput="fetch(\'/typed\')">'));
    } else if (path === "/manual") {
        res.end(html("Manual takeover", '<button onclick="fetch(\'/human\')">Human only</button>'));
    } else if (path === "/delivery") {
        res.end(html("Delivery details", '<section>Home delivery<br><strong>12:00 to 18:00</strong></section>' +
            '<button onclick="fetch(\'/human\')">Review delivery</button>'));
    } else res.end("OK");
});
site.listen(0, "127.0.0.1");
await once(site, "listening");

async function until(description, check, ms = 45000) {
    const end = Date.now() + ms;
    do {
        const result = await check();
        if (result) return result;
        await delay(400);
    } while (Date.now() < end);
    throw Error("Timed out waiting for " + description);
}
const seen = path => events.find(e => e.path === path);
const hit = path => until(path, () => seen(path));
const press = key => shell("input", "keyevent", key);
const launch = () => shell("am", "start", "-W", "-n", pkg + "/.MainActivity");
const visible = async () => {
    await shell("uiautomator", "dump", "/sdcard/collie-browser.xml");
    const xml = await adb("exec-out", "cat", "/sdcard/collie-browser.xml");
    return Array.from(xml.matchAll(/<node [^>]+>/g), n =>
        Object.fromEntries(Array.from(n[0].matchAll(/(\S+?)="([^"]*)"/g), x => [x[1],x[2]])));
};
const match = (n,k) => [n.text,n["content-desc"]].some(s =>
    s && (k instanceof RegExp ? k.test(s) : s.toLowerCase() === k.toLowerCase()));
const find = k => until(String(k), async () => (await visible()).find(n => match(n,k)));
async function onlyShortcut(label) {
    const nodes = await until(label, async () => {
        const rows = await visible();
        return rows.some(n => match(n,label)) && rows;
    });
    const shortcuts = nodes.filter(n => match(n,/^(Show browser · |Open Collie’s browser)/));
    assert.equal(shortcuts.length,1,"Expected a single browser shortcut in the conversation");
    for (const control of ["Browser address","Hide browser","View","Pause","Resume","Take over",
        "Live browser preview. Take over to interact."])
        assert.ok(!nodes.some(n => match(n,control)),"Hidden browser still shows " + control);
    assert.ok(nodes.some(n => match(n,"Message Collie")),"Chat composer is missing");
}
async function tap(k) {
    const n = await find(k);
    const [l,t,r,b] = n.bounds.match(/\d+/g).map(Number);
    await shell("input", "tap", String((l+r)>>1), String((t+b)>>1));
    await delay(480);
}
async function drag(label,dx,dy) {
    const box = async () => (await find(label)).bounds.match(/\d+/g).map(Number);
    const [l,t,r,b] = await box();
    const x=(l+r)>>1, y=(t+b)>>1;
    await shell("input","swipe",String(x),String(y),String(x+dx),String(y+dy),"450");
    const [left,top] = await box();
    assert.ok(Math.abs(left-l-dx)<4 && Math.abs(top-t-dy)<4,"Window handle failed to follow the pointer");
}
const active = async () => (await shell("dumpsys", "activity", "services", pkg)).includes("CollieBrowserService");
const display = async () => (await shell("dumpsys", "display")).includes('DisplayDeviceInfo{"Collie Browser"');
const released = () => until("service and display release", async () => !(await active()) && !(await display()));

const completed = (output, delay = 0, model) => ({
    type: "response.completed", response: {status: "completed", model, output: [output]}, _delay_ms: delay
});
const answer = (text, delay, model) => completed({type: "message", role: "assistant", status: "completed",
    content: [{type: "output_text",text}]}, delay, model);
const step = (a, delay = 0) => answer(JSON.stringify(a), delay, "gpt-6.1-terra");
const navigate = (url, delay = 0) => [
    step(["key","ctrl+l",300], delay), step(["type",url,300]), step(["key","enter",1650])
];
async function start(url, actions, custom, conversation = {}) {
    const name = "b-" + randomUUID();
    const goal = "Open " + url + ". " + (conversation.prompt || "Type clouds then click the green button and scroll down.");
    const input = custom ?? 'fn main(){if !app_open("browser"){let e=db_error();db_io(0,1,e,db_len(e));return 1;}' +
        'if !delegate("visual","browser",' + JSON.stringify(goal) +
        '){let e=db_error();db_io(0,1,e,db_len(e));return 2;}return 0;}';
    const test = { session: name, prompt: conversation.prompt || goal,
        initial_permissions: {workers:true, internet:true, screen_capture:false, accessibility:false},
        responses: [completed({type:"custom_tool_call",id:"ctc_browser",call_id:"call_browser",name:"flexscript",input},800),
            answer(conversation.reply || "Browser fixture complete.")],
        worker_responses: {1:actions} };
    return startCase(test);
}
async function startCase(test) {
    const name = test.session;
    const request = Buffer.from(JSON.stringify(test)).toString("base64");
    await shell("run-as " + pkg + " sh -c 'echo " + request + " | base64 -d > files/test/" + name + ".json'");
    await shell("am", "start", "-W", "-n", pkg + "/.MainActivity", "--es", "test_case", name);
    return name;
}
async function reportFor(name) {
    const report = await until("completed test " + name, async () => {
        const json = await runAs("cat","files/test/" + name + ".result.json");
        return json.startsWith("{") && JSON.parse(json);
    }, 190000);
    assert.ok(report.ok,report.error);
    return report;
}
async function result(name) {
    const report = await reportFor(name);
    return JSON.parse(report.messages.find(m => m.type === "custom_tool_call_output").output);
}
async function steer(text) {
    await find("Stop response");
    await tap("Message Collie");
    await shell("input","text",text.replaceAll(" ","%s"));
    await tap("Steer reply");
    await shell("input","keyevent","KEYCODE_ESCAPE");
}
async function approve() {
    await tap("Allow this turn");
    const next = await find(/^(Browser live|Allow)$/i);
    if (next.package.endsWith("permissioncontroller")) await tap("Allow");
    await find("Browser live");
}
async function manual(url) {
    await tap("App Gallery");
    await tap("Open Browser");
    await tap("Browser address");
    await shell("input","text",url);
    await press("KEYCODE_ENTER");
}
const idle = () => Array.from({length: 12}, () => step(["wait",1100],10000));
// The three workers navigate to a shared origin before any worker is
// allowed to tap. Each page writes the same cookie and storage key with
// a distinct value. Reading them again on tap catches cross-session leaks.
async function parallel(base) {
    const open=async (count,kind,takeover=false) => {
        const session="b-"+randomUUID(),worker_responses={};
        let input='fn fail(){let e=db_error();db_io(0,1,e,db_len(e));return 1;}fn main(){';
        for (let n=1;n<=count;n++) input+='if !browser_open('+n+'){return fail();}';
        for (let n=1;n<=count;n++) {
            const url=base+"/"+kind+"/"+n;
            input+='let w'+n+'=browser_start('+n+',"Open '+url+'","Verify the page title",14);if !w'+n+'{return fail();}';
            const late=kind==="parallel" ? [step(["wait",450],takeover ? 14000 : 9000),
                step(["tap",230,392,400],takeover ? 17000 : 9500)] : [];
            worker_responses[n]=[...navigate(url),...late,step(["done","Verified studio "+n],750)];
        }
        for (let n=count;n>0;n--) input+='delegate_wait(w'+n+');';
        input+='return 0;}';
        await startCase({session,prompt:"Compare "+count+" studios in separate browsers.",
            initial_permissions:{workers:true,internet:true,screen_capture:false,accessibility:false},
            responses:[completed({type:"custom_tool_call",id:"ctc_many",call_id:"call_many",name:"flexscript",input},800),
                answer("I checked the studios.")],worker_responses});
        for (let n=1;n<=count;n++) {
            if (n>1) await find("Let Collie use Browser "+n+"?");
            await tap("Allow this turn");
            if (n===1) {
                const next=await find(/^(Browser live|Allow|Let Collie use Browser 2\?)$/i);
                if (next.package.endsWith("permissioncontroller")) await tap("Allow");
            }
        }
        return session;
    };
    const first=await open(3,"parallel");
    await Promise.all([1,2,3].map(n=>hit("/ready/"+n)));
    assert.ok(!events.some(e=>e.path.startsWith("/confirm/")),"No concurrent session interval");
    const count=async()=>((await shell("dumpsys","display")).match(/DisplayDeviceInfo\{"Collie Browser"/g)||[]).length;
    assert.equal(await count(),3,"Expected three independent Android displays");
    const notifications=async()=>new Set((await shell("cmd","notification","list")).split(/\r?\n/)
        .map(row=>row.split("|")).filter(parts=>parts[1]===pkg).map(parts=>Number(parts[2])));
    await until("three per-browser controls",async()=>{
        const keys=await notifications();
        return [5184,5185,5186].every(key=>keys.has(key));
    });
    await tap("Browser 2");
    await find("Browser 2 live");
    if (process.env.COLLIE_TEST_PARALLEL)
        await writeFile(process.env.COLLIE_TEST_PARALLEL,await raw("exec-out","screencap","-p"));
    const out=await result(first);
    const reports=out.stdout.trim().split("\n").map(line=>JSON.parse(line));
    assert.deepEqual(reports.map(r=>[r.browser_slot,r.status,r.report]),[3,2,1].map(n=>[n,"done","Verified studio "+n]));
    assert.equal(new Set(out.views.map(f=>f.image_id)).size,3);
    for (const n of [1,2,3]) assert.equal(seen("/confirm/"+n+"/"+n)?.profile,String(n),"Incorrect storage for tab "+n);
    await released();
    console.log("PASS three simultaneous private displays, real pixel taps, isolated cookies and storage, three distinct screenshots");
    await find("Open Collie’s browser 3");
    if (process.env.COLLIE_TEST_PARALLEL_CARDS)
        await writeFile(process.env.COLLIE_TEST_PARALLEL_CARDS,await raw("exec-out","screencap","-p"));
    await tap("Open Collie’s browser 2");
    await find("South studio");
    await tap("Browser 3");
    await find("West studio");
    await tap("Browser 1");
    await find("North studio");
    assert.equal(events.filter(e=>e.path.startsWith("/parallel/")).length,3,"Human switch reloaded a tab");
    await tap("Browser 2");
    await tap("Clear data");await tap("Clear data");
    await delay(800);
    await shell("am","force-stop",pkg);
    await launch();await find("Message Collie");
    const checked=await result(await open(3,"check"));
    assert.equal(checked.views.length,3);
    assert.equal(seen("/storage/1/1")?.profile,"1");
    assert.ok(seen("/storage/2/empty") && !seen("/storage/2/empty").profile);
    assert.equal(seen("/storage/3/3")?.profile,"3");
    await released();
    console.log("PASS inline result cards reopen the right tabs, independent sign-ins persist across restart and clear per profile");
    events.length=0;
    const last=await open(2,"parallel",true);
    await Promise.all([hit("/ready/1"),hit("/ready/2")]);
    await delay(3300);
    await tap("Take over");
    await find("North studio");
    await until("second browser surviving takeover",async()=>await count()===1 && await active());
    await until("second notification surviving takeover",async()=>{
        const keys=await notifications();
        return !keys.has(5184) && keys.has(5185) && !keys.has(5186);
    });
    await hit("/confirm/2/2");
    const remaining=await result(last);
    assert.ok(!events.some(e=>e.path.startsWith("/confirm/1/")),"A revoked tap was delivered");
    assert.match(remaining.stdout,/Verified studio 2/);
    await released();
    assert.ok(!(await notifications()).has(5185),"Last browser notification outlived its grant");
    console.log("PASS takeover cancels one pending click while the second worker, notification and display continue");
}

try {
    // The AVD aliases the host's loopback at 10.0.2.2. No ADB tunnel or LAN listener.
    const base = "http://10.0.2.2:" + site.address().port, url = base + "/demo";
    await shell("am","force-stop",pkg);
    await launch();
    await find("Message Collie");
    if (process.argv.includes("--parallel")) {
        await parallel(base);
    } else {
    const redirected = await startCase({session:"b-"+randomUUID(), prompt:"First message",
        responses:[answer("Superseded",20000),answer("Followed update")]});
    await steer("Choose green");
    const steered = await reportFor(redirected);
    assert.deepEqual(steered.messages.map(m => [m.role,m.content]),
        [["user","First message"],["user","Choose green"],["assistant","Followed update"]]);
    console.log("PASS mid-response steering replaces the pending model response");
    await shell("am","force-stop",pkg);
    await launch();
    await manual(base + "/login");
    assert.equal((await hit("/signed-in")).saved,true);
    await tap("Detach");
    await drag(/Move window .*Your browser/i,0,86);
    await drag("Resize window",-50,-86);
    await tap("Dock in chat");
    await find("Message Collie");
    await find("Demo login");
    await tap("Hide browser");
    await onlyShortcut("Show browser · Your browser");
    await tap("Show browser · Your browser");
    await find("Message Collie");
    await find("Demo login");
    assert.equal(events.filter(e=>e.path==="/login").length,1,"Reparenting reloaded the page");
    await released();
    await tap("Done");
    await shell("am","force-stop",pkg);
    await launch();
    console.log("PASS private manual login, drag, resize, dock, hide and restore without reload or display grant");

    const denied = await start(url,navigate(url));
    await tap(/DON.T ALLOW/i);
    assert.match((await result(denied)).stdout,/did not grant/);
    const direct = await start(url,[], 'fn main(){if delegate("visual","browser","show profile"){return 1;}' +
        'let e=db_error();db_io(0,1,e,db_len(e));return 0;}');
    assert.match((await result(direct)).stdout,/not shared/);
    await released();
    assert.equal(seen("/demo"),undefined);
    console.log("PASS explicit rejection and missing grant both block access");

    const id = await start(url, [
        ...navigate(url,12000), step(["wait",1550],4500), step(["tap",195,260,1250],1250),
        step(["type","clouds",1100],1250), step(["tap",230,392,1800],1100),
        step(["wait",1500],3000), step(["swipe",300,740,260,235,1200],900),
        step(["done","Visible sections."],700)
    ]);
    await approve();
    await press("KEYCODE_HOME");
    await delay(900);
    const focus = async () => (await shell("dumpsys window | grep mCurrentFocus")).match(/Window\{[^\n]+Launcher[^\n]*/i)?.[0];
    const home = await until("Android launcher",focus);
    assert(!seen("/demo"),"The page must load after leaving Collie");
    const output = await result(id);
    assert.equal(JSON.parse(output.stdout).status,"done",output.stdout);
    assert.equal((await focus()),home);
    for (const path of ["/demo","/storage/saved","/next?text=clouds","/scroll"])
        assert.equal(seen(path)?.saved,true,"Missing signed-in interaction " + path +
            ". Fixture requests: " + events.map(e => e.path.split("?")[0]).join(", "));
    assert.ok(events.some(e => e.path.startsWith("/viewport/360/")),"Wrong mobile viewport");
    const [frame] = output.views;
    assert.deepEqual([frame.width,frame.height,frame.mime],[540,960,"image/jpeg"]);
    const image = await raw("exec-out","run-as",pkg,"cat","files/workspaces/"+id+"/previews/"+frame.image_id+".jpg");
    assert.equal(createHash("sha256").update(image).digest("hex"),frame.image_id);
    await released();
    console.log("PASS saved login, local storage, background typing, tap, scroll and final screen");

    const secret = await start(base + "/private", [
        ...navigate(base+"/private"), step(["wait",1200],3000), step(["tap",195,260,1250],900),
        step(["type","clouds",1000],900), step(["done","No text expected."])
    ]);
    await approve();
    const refusal = JSON.parse((await result(secret)).stdout);
    assert.equal(refusal.status,"blocked",refusal.report);
    assert.match(refusal.report,/private information/);
    assert.equal(seen("/typed"),undefined);
    await released();
    console.log("PASS agent cannot type in a password field");

    // The test model starts choosing a valid tap, then a human pauses that
    // decision and resumes. The pre-pause tap must never reach the page.
    const delivery = {prompt:"Check my home delivery booking.",
        reply:"Your delivery window is 12:00 to 18:00. Tap the card above to review the booking."};
    const delayed = await start(base + "/delivery", [...navigate(base+"/delivery"),
        step(["tap",230,392,500],20000),step(["done","Found your delivery window\nThe page shows 12:00 to 18:00."],8000)], null, delivery);
    await approve();
    await hit("/delivery");
    // Let navigation settle and the worker start the delayed tap. Pause
    // before driving the keyboard so IME startup cannot race that decision.
    await delay(5000);
    if (process.env.COLLIE_TEST_INLINE)
        await writeFile(process.env.COLLIE_TEST_INLINE, await raw("exec-out","screencap","-p"));
    await tap("Pause");
    await find("Browser paused");
    await steer("Check the time");
    await tap("Resume");
    await tap("Hide browser");
    await onlyShortcut("Show browser · Browser live");
    if (process.env.COLLIE_TEST_SHORTCUT)
        await writeFile(process.env.COLLIE_TEST_SHORTCUT, await raw("exec-out","screencap","-p"));
    assert.ok(await display() && await active(),"Hiding the preview stopped the browser");
    const observed = JSON.parse((await result(delayed)).stdout);
    assert.equal(observed.status,"done",observed.report);
    const history = (await reportFor(delayed)).messages;
    assert.equal(history.at(-3).type,"custom_tool_call_output");
    assert.equal(history.at(-2).content,"Check the time");
    assert.equal(history.at(-1).content,delivery.reply);
    await find("Check the time");
    assert.equal(seen("/human"),undefined);
    await released();
    console.log("PASS a decision made before pause cannot click after resume");
    // Completing a normal turn should release the agent, but leave a compact
    // handoff to the same WebView immediately above the final message.
    const card = await find("Open Collie’s browser");
    await onlyShortcut("Open Collie’s browser");
    await find("Found your delivery window");
    const reply = await find(delivery.reply);
    assert.ok(+card.bounds.match(/\d+/g)[3] <= +reply.bounds.match(/\d+/g)[1]);
    if (process.env.COLLIE_TEST_SCREENSHOT)
        await writeFile(process.env.COLLIE_TEST_SCREENSHOT, await raw("exec-out","screencap","-p"));
    await tap("Open Collie’s browser");
    await find("Your browser");
    await tap("Dock in chat");
    await tap("Hide browser");
    await onlyShortcut("Open Collie’s browser");
    await tap("Open Collie’s browser");
    await tap("Review delivery");
    await hit("/human");
    assert.equal(events.filter(e=>e.path==="/delivery").length,1,"Reopening the card reloaded the page");
    await released();
    await tap("Done");
    await tap("View saved browser screenshot");
    await find("Collie’s browser");
    assert.equal(events.filter(e=>e.path==="/delivery").length,1,"Viewing a saved screenshot reopened the site");
    await press("KEYCODE_BACK");
    console.log("PASS hidden preview becomes one result, hide preserves the human tab and Done keeps a saved view");
    events.length=0;

    const detached = await start(base+"/manual", [...navigate(base+"/manual"),step(["done","Ready for review"],12000)]);
    await approve();
    await hit("/manual");
    await tap("Detach");
    const handle = (await find("Resize window")).bounds;
    await result(detached);
    await released();
    await find("Your browser");
    assert.equal((await find("Resize window")).bounds,handle,"A human handoff moved the floating browser");
    await tap("Human only");
    await hit("/human");
    assert.equal(events.filter(e=>e.path==="/manual").length,1,"Handoff reloaded a floating browser");
    await tap("Done");
    console.log("PASS a detached browser stays in place after the agent finishes");
    events.length=0;

    const takeover = await start(base + "/manual",[...navigate(base+"/manual"),...idle()]);
    await approve();
    await find("Message Collie");
    await hit("/manual");
    await tap("Detach");
    await find("Resize window");
    assert.ok(await display());
    await tap("Dock in chat");
    await tap("View");
    assert.equal(events.filter(e=>e.path==="/manual").length,1,"Changing preview placement restarted navigation");
    await tap("Pause");
    await tap("Resume");
    await find("Browser live");
    await tap("Hide browser");
    await onlyShortcut("Show browser · Browser live");
    await press("KEYCODE_SLEEP");
    await delay(1500);
    await press("KEYCODE_WAKEUP");
    await shell("wm","dismiss-keyguard");
    await onlyShortcut("Show browser · Browser paused");
    await tap("Show browser · Browser paused");
    await find("Browser paused");
    await find("Message Collie");
    assert.equal(events.filter(e=>e.path==="/manual").length,1,"Restoring the preview reloaded the page");
    await tap("Resume");
    await tap("Take over");
    await find("Your browser");
    await released();
    assert.match((await result(takeover)).stderr,/cancelled/i);
    assert.equal(seen("/human"),undefined);
    await tap("Human only");
    await hit("/human");
    await tap("Done");
    console.log("PASS pause, lock, manual resume and takeover with the same page");

    const stopped = await start(url,idle());
    await approve();
    await tap("Hide browser");
    await onlyShortcut("Show browser · Browser live");
    await press("KEYCODE_HOME");
    await delay(1000);
    await shell("cmd statusbar expand-notifications");
    await find("Collie is browsing");
    await tap("Pause");
    await find("Collie Browser paused");
    await tap("Resume");
    await tap("View");
    await find("Browser live");
    await find("Take over");
    await tap("Hide browser");
    await press("KEYCODE_HOME");
    await delay(1000);
    await shell("cmd statusbar expand-notifications");
    await tap("Stop");
    await shell("cmd statusbar collapse");
    await released();
    assert.match((await result(stopped)).stderr,/cancelled/i);
    await launch();
    await find("Message Collie");
    assert.ok(!(await visible()).some(n => match(n,/^Show browser · /)),"Stop left a dead browser shortcut");
    console.log("PASS notification pause, resume, view and stop while the preview is hidden");

    await tap("App Gallery");
    await tap("Open Browser");
    await tap("Clear data");
    await tap("Clear data");
    await delay(900);
    events.length=0;
    await manual(url);
    assert.equal((await hit("/storage/empty")).saved,false);
    await tap("Done");
    console.log("PASS clearing the test profile signs out and removes web storage");
    }
} finally {
    site.close();
    site.closeAllConnections();
}
