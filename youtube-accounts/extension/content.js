// YouTube Accounts: adds a row of account avatars to the YouTube header.
// Each account lives in its own Chromium profile and its own app window,
// kept loaded, so switching only brings another window to the front.
(() => {
  const ROW_ID = "yta-row";
  const ask = (msg) =>
    new Promise((resolve) => {
      try {
        chrome.runtime.sendMessage(msg, (res) => resolve(res || { ok: false }));
      } catch (e) {
        resolve({ ok: false, error: String(e) }); // extension reloaded under us
      }
    });

  let me = null; // { profile, app }
  let accounts = [];

  // Which profile is this window? Chromium won't tell an extension, so we put a
  // one-off marker in the window title and let the helper find that window.
  async function identify() {
    const cached = sessionStorage.getItem("yta-me");
    if (cached) return JSON.parse(cached);
    const nonce = "yta-" + Math.random().toString(36).slice(2, 10);
    const original = document.title;
    document.title = nonce;
    const res = await ask({ cmd: "identify", nonce });
    document.title = original;
    const result = { app: !!res.app, profile: res.profile || null, known: !!res.known };
    sessionStorage.setItem("yta-me", JSON.stringify(result));
    return result;
  }

  // Find the signed-in account (name, handle, photo) from YouTube's own account menu data.
  async function signedInAccount() {
    try {
      const r = await fetch("/getAccountSwitcherEndpoint", { credentials: "include" });
      if (!r.ok) return null;
      const data = JSON.parse((await r.text()).replace(/^\)\]\}'\s*/, ""));
      const items = [];
      (function walk(node) {
        if (!node || typeof node !== "object") return;
        if (node.accountName && node.accountPhoto) items.push(node);
        for (const v of Object.values(node)) walk(v);
      })(data);
      const item = items.find((i) => i.isSelected) || items[0];
      if (!item) return null;
      const text = (t) => (t && (t.simpleText || (t.runs || []).map((x) => x.text).join(""))) || "";
      const thumbs = item.accountPhoto.thumbnails || [];
      return {
        name: text(item.accountName),
        handle: text(item.channelHandle) || text(item.accountByline),
        photo: (thumbs[thumbs.length - 1] || {}).url || "",
      };
    } catch {
      return null;
    }
  }

  // --- Same YouTube preferences in every account --------------------------
  // YouTube keeps its own settings (theme, language, Restricted Mode, ...) in
  // the PREF cookie, per profile. The latest change, from whichever account you
  // made it in, is pushed here by worker.js; apply it, switching the theme in
  // place if it differs.
  const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
  const readPref = () => {
    const m = document.cookie.match(/(?:^|;\s*)PREF=([^;]*)/);
    return m ? m[1] : null;
  };
  const writePref = (v) => {
    document.cookie =
      v == null
        ? "PREF=; Domain=.youtube.com; Path=/; Max-Age=0; Secure"
        : `PREF=${v}; Domain=.youtube.com; Path=/; Max-Age=34560000; Secure`;
  };
  // Flags 165 (dark) and 174 (light) live in f6; neither means "use device theme".
  const themeOf = (pref) => {
    const m = /(?:^|&)f6=([0-9a-fA-F]+)/.exec(pref || "");
    const f6 = m ? parseInt(m[1], 16) : 0;
    return f6 & 0x400 ? "on" : f6 & 0x80000 ? "off" : "device";
  };

  // The same settings can come in a different order; compare them as a set.
  const same = (a, b) => (a || "").split("&").filter(Boolean).sort().join("&") === (b || "").split("&").filter(Boolean).sort().join("&");

  let prefChain = Promise.resolve();
  function applyMainPrefs(pref) {
    if (pref === undefined || !me || !me.app || !me.profile) return;
    prefChain = prefChain.then(async () => {
      const current = readPref();
      if (same(current, pref)) return;
      ask({ cmd: "backup_prefs", profile: me.profile, pref: current }); // kept once, by the helper
      const want = themeOf(pref);
      if (themeOf(current) !== want) {
        document.documentElement.setAttribute("data-yta-theme", want);
        document.dispatchEvent(new Event("yta-set-theme")); // theme.js, in YouTube's own world
        // YouTube saves its PREF right after; wait for that so the full value lands last.
        for (let i = 0; i < 40 && themeOf(readPref()) !== want; i++) await sleep(50);
      }
      writePref(pref);
    });
  }

  chrome.runtime.onMessage.addListener((msg) => {
    if (msg && msg.type === "yta-main-prefs") applyMainPrefs(msg.pref);
  });

  function render() {
    const start = document.querySelector("ytd-masthead #start");
    if (!start) return;
    let row = document.getElementById(ROW_ID);
    if (!row) {
      row = document.createElement("div");
      row.id = ROW_ID;
      start.appendChild(row);
    }
    row.replaceChildren();

    for (const a of accounts) {
      const btn = document.createElement("button");
      btn.className = "yta-avatar";
      if (a.profile === me.profile) btn.classList.add("yta-current");
      if (!a.running) btn.classList.add("yta-cold");
      btn.title = [a.name, a.handle].filter(Boolean).join(" · ");
      const img = document.createElement("img");
      img.src = a.photo || "";
      img.alt = a.name || a.profile;
      img.referrerPolicy = "no-referrer";
      btn.appendChild(img);
      btn.addEventListener("click", () => switchTo(a, btn));
      row.appendChild(btn);
    }

    const add = document.createElement("button");
    add.className = "yta-avatar yta-add";
    add.title = "Add an account";
    add.textContent = "+";
    add.addEventListener("click", () => ask({ cmd: "add", from: me.profile }));
    row.appendChild(add);
  }

  function switchTo(a, btn) {
    if (a.profile === me.profile) return;
    // Pause here before leaving, so the hidden account doesn't keep playing.
    document.querySelectorAll("video").forEach((v) => v.pause());
    // An account that isn't open yet loads out of sight; this one stays on screen
    // until it's ready, so show that something is happening.
    if (!a.running) btn.classList.add("yta-loading");
    ask({ cmd: "switch", profile: a.profile, from: me.profile });
  }

  function applyList(res) {
    accounts = res.accounts;
    render();
  }

  async function refresh() {
    const res = await ask({ cmd: "list" });
    if (res.ok) applyList(res);
  }

  async function init() {
    me = await identify();
    if (!me.app || !me.profile) return; // a normal browser tab, not the YouTube app

    // Tell the extension which profile this is; it answers with the shared preferences.
    ask({ cmd: "iam", profile: me.profile }).then((r) => applyMainPrefs(r.pref));

    const account = await signedInAccount();
    if (!account) {
      // A new account window that isn't signed in yet: go straight to Google sign-in, once.
      if (!me.known && !sessionStorage.getItem("yta-signin")) {
        sessionStorage.setItem("yta-signin", "1");
        location.href =
          "https://accounts.google.com/ServiceLogin?service=youtube&continue=" +
          encodeURIComponent("https://www.youtube.com/");
      }
      return;
    }

    const res = await ask({ cmd: "register", profile: me.profile, ...account });
    if (res.ok) applyList(res);
    else render();

    // YouTube is a single-page app and rebuilds its header; put the row back.
    document.addEventListener("yt-navigate-finish", render);
    // Check at most once per frame, so watching the page costs next to nothing.
    let queued = false;
    new MutationObserver(() => {
      if (queued) return;
      queued = true;
      requestAnimationFrame(() => {
        queued = false;
        if (!document.getElementById(ROW_ID)) render();
      });
    }).observe(document.body, { childList: true, subtree: true });

    // Coming back to this window: pick up accounts added or opened elsewhere.
    window.addEventListener("focus", refresh);
    document.addEventListener("visibilitychange", () => {
      if (document.visibilityState === "visible") refresh();
    });
  }

  init();
})();
