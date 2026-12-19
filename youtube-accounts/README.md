# YouTube account switcher

Several YouTube accounts in one YouTube web app, switched from a row of avatars in YouTube's own header.
Every account stays loaded, so switching is instant: no page reload, no animation, and the pointer doesn't move.

Install from the repo's root folder with `./install.sh`, then quit Chromium completely and start it again.

## How it behaves

- The avatar row sits next to the YouTube logo. Click an avatar to switch. The current account has a ring,
  and accounts you haven't opened yet are faded. The video you leave is paused.
- **`+`** adds an account. It opens a new Chromium profile on Google sign-in, and the account joins the row by itself.
- An account opens the first time you switch to it. Nothing is preloaded. It loads out of sight and swaps in once its page is ready.
- It acts like one app: one window you can tile next to other apps, and closing it closes every account.
- The YouTube launcher and `Super + Shift + Y` always start the main account, Chromium profile `Default`,
  through `host/yt-open`, which first copies in the newest extension settings.

## How it works

- Each account is its own Chromium profile and its own app window, with class `chrome-youtube.com__-<Profile>`.
- **Hyprland** (`hypr/youtube_accounts.lua`, required from `hyprland.lua`):
  - The account on screen is a normal tiled window ("the slot"). The others wait floating on the hidden workspace
    `special:youtube-accounts`, with `render_unfocused`, and a 200 ms timer keeps them at the slot's exact size.
    Hyprland groups don't work for this: hidden group members get no frame callbacks, so Chromium never redraws them at a new size.
  - `yta.switch(address)` swaps a waiting window into the slot with animations off, refreshes the border,
    and puts the pointer back.
  - New account windows open hidden. A duplicate of an open account is closed and the open one shown.
    Closing the slot closes the rest.
- **Extension** (`extension/`, Manifest V3, loaded in every profile through `--load-extension` in `~/.config/chromium-flags.conf`):
  - `content.js` draws the avatar row and reads the signed-in account from YouTube's `/getAccountSwitcherEndpoint`.
    To learn which profile its window is, it puts a one-off marker in the page title for the helper to find.
  - `worker.js` talks to the native helper and syncs YouTube's settings. The public `key` in `manifest.json` fixes the
    extension's ID, which the native helper's registration allows.
  - Chromium can keep running a cached copy of an old service worker, even across restarts. So `worker.js` has a `VERSION`
    that must match `"version"` in `manifest.json`; if they differ, it reloads the extension once. Bump both when you change it.
- **Native helper** (`host/yt-accounts-host`, Python, registered in `~/.config/chromium/NativeMessagingHosts/com.local.yt_accounts.json`):
  keeps the account list in `~/.local/state/yt-accounts/accounts.json`, opens accounts with
  `omarchy-launch-webapp … --profile-directory=…`, and switches through `hyprctl eval "yta.switch(…)"`.

## Settings across accounts

- **YouTube's own settings** (theme, language, Restricted Mode) live in YouTube's `PREF` cookie, separately in each profile.
  Change them in any account and every other open account follows, live. Each account's extension reports changes to the
  helper, which keeps a change only from the account in front, once it has finished opening (YouTube also rewrites `PREF`
  by itself in background windows and while a page loads), and pushes it to every account. Settings are compared as a set,
  so a value never bounces between accounts. The theme changes in place, without a reload.
- **Extension settings:** if you use Unhook or SponsorBlock, change them in any account; the newest change wins.
  `host/ext_sync.py` copies them into an account just before it opens. It compares the values in each account's settings
  databases (`host/leveldb_read.py`, read-only), ignoring SponsorBlock's counters, and remembers in
  `~/.local/state/yt-accounts/ext-settings.json` what each account held, so it can tell which account you changed last.
  Each account's own settings are backed up once to `~/.local/state/yt-accounts/backup/`. A change reaches the others after
  the next Chromium restart, because Chromium keeps a profile's settings locked until it quits.
- **Same extensions in every account:** Chromium installs extensions per profile, so a new account starts without your
  extensions. To give every profile the same ones automatically, see [Chromium policy](chromium-policy.md).

## Privacy and permissions

Everything stays on your machine. The extension makes no requests of its own beyond YouTube's
`/getAccountSwitcherEndpoint` (on youtube.com, with your existing YouTube session, to read the account name and avatar)
and, for a new account, opening Google's sign-in page.

- **Extension permissions:** `nativeMessaging` (to talk to the local helper), `cookies` (to read and write YouTube's
  `PREF` cookie, the settings sync), `storage`, and access to `*.youtube.com` only.
- **Stored locally,** in `~/.local/state/yt-accounts/`: each account's display name, handle, avatar URL and profile
  folder, the shared `PREF` value, which extension settings each account held, and backups of each account's original settings. `./uninstall.sh --purge` deletes it.
- **The native helper** only runs `hyprctl` and `omarchy-launch-webapp`, and reads and writes the files above and the
  Unhook and SponsorBlock settings folders inside your Chromium profiles.

## Limits

- Chromium and Hyprland only. Google Chrome ignores `--load-extension`, so it can't load the extension.
- One YouTube app window. The accounts share its place in your layout.
- Extension settings reach other accounts only after a Chromium restart (see above).
- Each account is a separate Google sign-in in its own Chromium profile, so you sign in once per account.

## Cost

Every account is a full Chromium profile with its own window. Each account you open uses a few hundred MB of RAM,
a little CPU while it waits in the background (it keeps rendering so it's ready to swap in), and disk for its own cache.
An account you don't open costs nothing. The first switch to an account takes a few seconds while Chromium starts its profile.

## Uninstall

`./uninstall.sh` from the repo's root folder. Your Chromium profiles and the accounts signed in to them stay;
remove extra profiles from Chromium's profile menu if you don't want them.
