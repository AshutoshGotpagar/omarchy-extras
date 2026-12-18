# omarchy-extras

Small tools for [Omarchy](https://omarchy.org): Hyprland config and Chromium extensions.
Each one is self-contained and optional.

| Part | What it does | Install |
|---|---|---|
| [`youtube-accounts`](youtube-accounts/) | Several YouTube accounts in one YouTube app, switched from a row of avatars in YouTube's header. Every account stays loaded, so switching is instant. | `./install.sh` |
| [`extensions/window-fill`](extensions/window-fill/) | A player button (and `w` key) that fills the window with the video, like fullscreen but inside the window. | `./install.sh window-fill` |
| [`extensions/no-av1`](extensions/no-av1/) | Makes YouTube send VP9 instead of AV1. Useful only if your machine can't decode AV1 in hardware. | `./install.sh no-av1` |

## Install

Clone this repo, then from its folder:

```bash
./install.sh                                   # the YouTube account switcher
./install.sh youtube-accounts window-fill      # pick any parts
```

Then quit Chromium completely and start it again.

- Nothing needs root. Files are copied to `~/.local/share/omarchy-extras/`, so you can delete the clone afterwards.
- Every file the installer changes is backed up once to `~/.local/share/omarchy-extras/backup/`.
- **Undo:** `./uninstall.sh` removes all parts (`--purge` also deletes the switcher's account list).

## Requirements

- Omarchy with Hyprland's Lua config (`~/.config/hypr/hyprland.lua`). Tested on Omarchy 4.6 and Hyprland 0.57.
- Chromium installed (`omarchy install browser chromium`), with `python3`.
- Web apps running in **Chromium**. Extensions are loaded with Chromium's `--load-extension` flag, which
  Google Chrome ignores. The installer checks this and stops if your web apps open in Chrome, Brave or another browser.
  Your main browser can be anything; Firefox or Zen as the default is fine.

## License

MIT. See [LICENSE](LICENSE). What may and may not be added to this repo is in [SHARING.md](SHARING.md).
