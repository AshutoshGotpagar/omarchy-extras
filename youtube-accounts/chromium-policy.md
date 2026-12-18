# Same extensions in every account: Chromium policy

Optional. The installer doesn't do this.

Chromium installs extensions per profile, and each YouTube account is its own profile. So an extension you
install in your main account isn't in the others, and a new account starts with none. A Chromium **managed policy**
fixes that: Chromium reads JSON files from `/etc/chromium/policies/managed/` and applies them to every profile.

## How it works

- The `ExtensionSettings` policy lists extensions by their Chrome Web Store ID.
  `"installation_mode": "force_installed"` installs one in every profile, and the user can't remove it.
  `"removed"` uninstalls one everywhere and blocks it.
- A policy applies to **all** Chromium profiles, not just YouTube's. Only list extensions you want everywhere.
- Omarchy keeps its own policy files in the same folder. Use your own file name so they don't clash.

## Example

Find an extension's ID in its Chrome Web Store address (the 32 letters at the end). Then write a file like this,
with your own IDs in place of the placeholders:

```json
{
  "ExtensionSettings": {
    "<extension-id>": {
      "installation_mode": "force_installed",
      "update_url": "https://clients2.google.com/service/update2/crx"
    },
    "<another-extension-id>": {
      "installation_mode": "force_installed",
      "update_url": "https://clients2.google.com/service/update2/crx"
    }
  }
}
```

Install it (needs root), then quit Chromium completely and start it again:

```bash
sudo install -m 644 my-extensions.json /etc/chromium/policies/managed/
```

Check it at `chrome://policy`. To undo, delete the file and restart Chromium.

The Chromium documentation for `ExtensionSettings` lists the other options, such as pinning an extension to the toolbar
(`toolbar_pin`) or blocking it on certain sites (`runtime_blocked_hosts`).
