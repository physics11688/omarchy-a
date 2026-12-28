// Offline DOM fixture: no connection to YouTube, media or browser profile.
const fs = require("node:fs");
const vm = require("node:vm");
const assert = require("node:assert/strict");
const path = require("node:path");
const file = name => fs.readFileSync(path.join(__dirname, "youtube-check", name), "utf8");
const script = new vm.Script(file("measure.js"));
const events = () => ({
  handlers: {},
  addEventListener(key, fn) { this.handlers[key] = fn; },
  removeEventListener(key, fn) { if (this.handlers[key] === fn) delete this.handlers[key]; }
});
let tick, now = 0, frames = 0, lost = 0, bg = true, hidden = false;
const elements = [];
const video = Object.assign(events(), {
  currentTime: 4, currentSrc: "blob:a", videoWidth: 1280, videoHeight: 720, playbackRate: 1,
  buffered: {length: 2, start: i => i ? 3 : 0, end: i => i ? 9 : 1},
  getVideoPlaybackQuality: () => ({totalVideoFrames: frames, droppedVideoFrames: lost})
});
const doc = Object.assign(events(), {
  body: {append(el) { el.isConnected = true; }},
  head: {append(el) { el.isConnected = true; hidden = true; }},
  createElement(tag) {
    const el = {tag, style: {}, append() {}, attachShadow() {return this;},
      remove() {this.isConnected = false; if(tag === "style") hidden = false;}};
    elements.push(el);
    return el;
  },
  querySelector: name => name === "video" ? video : name.includes("cinematics") && bg ? {} : null
});
const ctx = vm.createContext({document: doc, window: events(), location: {href:"test"},
  performance: {now: () => now}, setInterval(fn) {tick = fn;}, clearInterval() {tick = null;}});
script.runInContext(ctx);
const info = elements.find(el => el.tag === "div" && el.textContent);
const button = elements.find(el => el.tag === "button");
function advance() {now += 1000; frames += 60; lost += 3; tick();}
advance();
assert.match(info.textContent, /57.0 fps.*5.0 秒/);
assert.match(info.textContent, /3 \/ 60.*5.00%/);
for (const change of [() => video.handlers.seeking(), () => video.handlers.pause(),
    () => video.videoWidth = 1920, () => video.playbackRate = 2, () => video.currentSrc = "blob:b",
    () => doc.handlers.visibilitychange(), () => ctx.location.href = "test2"]) {
  change(); advance();
  assert.match(info.textContent, /0 \/ 0/);
  advance(); assert.match(info.textContent, /3 \/ 60/);
}
for (let i = 0; i < 10; i++) advance();
assert.match(info.textContent, /画質を一段/);
video.currentTime = 8.8; advance();
assert.match(info.textContent, /先読みが少ない/);
bg = false; button.onclick(); assert.equal(hidden, false);
bg = true; button.onclick(); assert.equal(hidden, true);
script.runInContext(ctx);
assert.equal(hidden, false);
assert.equal(tick, null);
assert.deepEqual(Object.keys(video.handlers), []);
assert.deepEqual(Object.keys(doc.handlers), []);
console.log("Playback interval, resets, optional background and cleanup passed");

// A retry on the same tab must clear both the error badge and tooltip.
(async () => {
  let click, badge, title;
  const manifest = JSON.parse(file("manifest.json"));
  const browser = {
    runtime: {getManifest: () => manifest},
    action: {
      onClicked: {addListener: fn => { click = fn; }},
      setBadgeText: args => { badge = args.text; },
      setTitle: args => { title = args.title; }
    },
    scripting: {executeScript: async () => {}}
  };
  vm.runInNewContext(file("start.js"), {browser, URL});
  await click({id: 1, url: "https://example.org"});
  assert.equal(badge, "!");
  await click({id: 1, url: "https://www.youtube.com/watch?v=test"});
  assert.equal(badge, "");
  assert.equal(title, manifest.action.default_title);
})().catch(error => { console.error(error); process.exitCode = 1; });
