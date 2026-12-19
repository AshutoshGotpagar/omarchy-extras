// Relays requests from the YouTube page to the local helper program,
// which can see and swap the account windows of every profile.
//
// It also keeps YouTube's own preferences (the PREF cookie: theme, language,
// Restricted Mode, ...) the same in every account, whichever account you change
// them in. Each account reports its changes to the helper; the helper keeps the
// latest one from the account in front and pushes it to every account over a
// long-lived connection, and the open YouTube pages apply it on the spot (see
// content.js / theme.js).
//
// Chromium can keep running a cached copy of an old version of this file, even
// across restarts and a manifest version bump: until 2026-12-19 the profiles
// that existed before the PREF sync still ran the first version (then named
// background.js). So the file was renamed to load fresh everywhere, and it now
// checks itself: VERSION must match manifest.json's "version", which Chromium
// does read fresh. If they differ, the extension reloads once.
// When you change this file, bump both.
const VERSION = "0.3.0";
if (chrome.runtime.getManifest().version !== VERSION) {
  chrome.storage.local.get("reloadedFor", (s) => {
    const want = chrome.runtime.getManifest().version;
    if (s.reloadedFor === want) return; // tried once already; don't loop
    chrome.storage.local.set({ reloadedFor: want }, () => chrome.runtime.reload());
  });
}

const HOST = "com.local.yt_accounts";
const MAIN = "Default";
const PREF = { url: "https://www.youtube.com/", name: "PREF" };
// YouTube rewrites PREF while a page loads; that isn't a change to share.
const QUIET_AFTER_LOAD = 4000;

let profile = null; // this Chromium profile's directory, learned from the page
let shared; // latest shared PREF value pushed by the helper; null = none
let watchPort = null;
let quietUntil = 0;

const native = (msg) =>
  new Promise((resolve) => {
    chrome.runtime.sendNativeMessage(HOST, msg, (res) => {
      resolve(chrome.runtime.lastError ? { ok: false, error: chrome.runtime.lastError.message } : res);
    });
  });

// --- report this account's PREF changes ------------------------------------
let reportTimer = null;
function report() {
  clearTimeout(reportTimer);
  // A cookie overwrite arrives as "removed" then "added"; report once it settles.
  reportTimer = setTimeout(async () => {
    if (!profile) return;
    const c = await chrome.cookies.get(PREF).catch(() => null);
    // The helper keeps it only if it's new and this account's window is in front
    // (or, the first time, if this is the main account).
    native({ cmd: "set_prefs", profile, pref: c ? c.value : null });
  }, 300);
}

chrome.cookies.onChanged.addListener(({ cookie }) => {
  if (cookie.name !== "PREF" || !cookie.domain.endsWith("youtube.com")) return;
  if (profile && Date.now() > quietUntil) report();
});

// --- receive the shared PREF -----------------------------------------------
function sendToPages(pref) {
  chrome.tabs.query({ url: "https://www.youtube.com/*" }, (tabs) => {
    for (const t of tabs) chrome.tabs.sendMessage(t.id, { type: "yta-main-prefs", pref }, () => void chrome.runtime.lastError);
  });
}

function watch() {
  if (watchPort) return;
  // An open native port also keeps this service worker alive.
  watchPort = chrome.runtime.connectNative(HOST);
  watchPort.onMessage.addListener((msg) => {
    if (!("pref" in msg)) return;
    shared = msg.pref;
    sendToPages(shared);
  });
  watchPort.onDisconnect.addListener(() => {
    watchPort = null;
    setTimeout(start, 5000);
  });
  watchPort.postMessage({ cmd: "watch" });
}

function start() {
  if (!profile) return;
  watch();
  // Starts things off when nothing has been shared yet; otherwise the helper ignores it.
  if (profile === MAIN) report();
}

chrome.storage.local.get("profile", (s) => {
  if (s.profile && !profile) {
    profile = s.profile;
    start();
  }
});

chrome.runtime.onMessage.addListener((msg, _sender, reply) => {
  if (msg.cmd === "iam") {
    // A page loaded (see identify() in content.js): it tells us which profile this is.
    quietUntil = Date.now() + QUIET_AFTER_LOAD;
    if (msg.profile && msg.profile !== profile) {
      profile = msg.profile;
      chrome.storage.local.set({ profile });
      start();
    }
    reply({ ok: true, main: profile === MAIN, pref: shared });
    return false;
  }
  native(msg).then(reply);
  return true; // reply asynchronously
});
