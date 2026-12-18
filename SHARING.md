# Sharing policy

This repo exists only to share. Everything in it is public, including its history.

## What goes in

Only what someone needs to use or understand a tool:

- the code and config of the tool, written so it works on any machine (paths from `$HOME` and XDG variables, never a real home folder),
- install and uninstall scripts,
- docs that explain how it works and how to use it.

## What never goes in

- Personal data: names other than in code, email addresses, account names or handles, channel IDs, avatars, screenshots that show accounts or feeds.
- Anything about one machine: home folder paths, user names, host names, serial numbers, network details.
- Secrets: private keys (`*.pem`), tokens, passwords, cookies, browser profile files.
- Runtime state: the account switcher's `accounts.json`, `main-prefs.json` and backups.
- Our own policies and preferences (for example our Chromium policy). Docs explain how such a thing works, with a generic example; readers write their own.
- Working notes, plans and decision logs. They stay outside this repo.

## How it's enforced

- **Before every commit:** `.githooks/pre-commit` runs `scripts/check-sharing.sh`. It refuses
  home paths, email addresses, private keys, tokens and channel IDs, files that hold browser data or state,
  and any personal string from the maintainer's machine (a private denylist kept outside the repo,
  the switcher's stored account names, Chromium's signed-in names, the user and host name).
  Turn it on once per clone: `git config core.hooksPath .githooks`.
- **The one key in the repo** is the switcher extension's public `key` in `manifest.json`. It's public by design (it fixes
  the extension ID), and `.gitleaks.toml` allows RSA public keys only. Its private key is never in the repo.
- **Commits** use a GitHub noreply email, never a real one. The hook checks this.
- **On GitHub:** the `Check sharing` workflow runs the same check on every push, plus gitleaks over the whole history.
- **Screenshots and recordings** use test accounts or blur the avatars, names and feed.

If something personal ever lands in a commit, don't just delete it in a new commit: rewrite the history
(`git filter-repo`) before pushing, or rotate the secret if it was already pushed.
