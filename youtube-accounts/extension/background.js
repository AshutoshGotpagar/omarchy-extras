// Relays requests from the YouTube page to the local helper program,
// which can see and swap the account windows of every profile.
//
// It also keeps YouTube's own preferences (the PREF cookie: theme, language,
// Restricted Mode, ...) the same in every account. The main account (profile
// "Default") holds them: here they're sent to the helper whenever they change.
// In every other account a long-lived helper connection pushes them back, and
// the open YouTube pages apply them on the spot (see content.js / theme.js).
const HOST = "com.local.yt_accounts";
const MAIN = "Default";
const PREF = { url: "https://www.youtube.com/", name: "PREF" };

let profile = null; // this Chromium profile's directory, learned from the page
let mainPref; // last main-account PREF value pushed to this (non-main) profile; null = none
let watchPort = null;

const native = (msg) =>
  new Promise((resolve) => {
    chrome.runtime.sendNativeMessage(HOST, msg, (res) => {
      resolve(chrome.runtime.lastError ? { ok: false, error: chrome.runtime.lastError.message } : res);
    });
  });

// --- main account: report PREF changes -------------------------------------
let pushTimer = null;
function pushMainPref() {
  clearTimeout(pushTimer);
  // A cookie overwrite arrives as "removed" then "added"; report once it settles.
  pushTimer = setTimeout(async () => {
    const c = await chrome.cookies.get(PREF);
    native({ cmd: "set_main_prefs", pref: c ? c.value : null });
  }, 300);
}

chrome.cookies.onChanged.addListener(({ cookie }) => {
  if (profile === MAIN && cookie.name === "PREF" && cookie.domain.endsWith("youtube.com")) pushMainPref();
});

// --- other accounts: receive the main account's PREF -----------------------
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
    mainPref = msg.pref;
    sendToPages(mainPref);
  });
  watchPort.onDisconnect.addListener(() => {
    watchPort = null;
    setTimeout(start, 5000);
  });
  watchPort.postMessage({ cmd: "watch" });
}

function start() {
  if (!profile) return;
  if (profile === MAIN) pushMainPref();
  else watch();
}

chrome.storage.local.get("profile", (s) => {
  if (s.profile && !profile) {
    profile = s.profile;
    start();
  }
});

chrome.runtime.onMessage.addListener((msg, _sender, reply) => {
  if (msg.cmd === "iam") {
    // The page found out which profile this is (see identify() in content.js).
    if (msg.profile && msg.profile !== profile) {
      profile = msg.profile;
      chrome.storage.local.set({ profile });
      start();
    }
    reply({ ok: true, main: profile === MAIN, pref: mainPref });
    return false;
  }
  native(msg).then(reply);
  return true; // reply asynchronously
});
