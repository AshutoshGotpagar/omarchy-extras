# Extensions

Small Chromium extensions, each optional. Install any of them from the repo's root folder:

```bash
./install.sh window-fill no-av1
```

They're loaded unpacked through `--load-extension` in `~/.config/chromium-flags.conf`, so they run in every
Chromium profile, web apps included. Quit Chromium completely and start it again after installing.
`./uninstall.sh` removes them.

| Extension | What it does |
|---|---|
| [`window-fill`](window-fill/) | A player button and `w` key that make the video fill the window. |
| [`no-av1`](no-av1/) | Makes YouTube send VP9 instead of AV1, for machines without hardware AV1 decoding. |
