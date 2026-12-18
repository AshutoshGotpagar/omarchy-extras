#!/bin/bash
# Remove everything install.sh added, for the current user.
#
#   ./uninstall.sh           remove all parts of omarchy-extras
#   ./uninstall.sh --purge   also delete the switcher's account list and settings backups
#
# Your Chromium profiles (and the Google accounts signed in to them) are left alone:
# remove extra profiles from Chromium's profile menu if you no longer want them.
set -euo pipefail

DEST=${XDG_DATA_HOME:-$HOME/.local/share}/omarchy-extras
BACKUP=$DEST/backup
CONFIG=${XDG_CONFIG_HOME:-$HOME/.config}
FLAGS=$CONFIG/chromium-flags.conf
HYPR=$CONFIG/hypr
STATE=$HOME/.local/state/yt-accounts  # where the helper keeps the account list
APPS=${XDG_DATA_HOME:-$HOME/.local/share}/applications

purge=false
case ${1:-} in
"") ;;
--purge) purge=true ;;
*) echo "Usage: ./uninstall.sh [--purge]" >&2; exit 1 ;;
esac

say() { echo "• $*"; }

# Drop every extension under $DEST from the --load-extension switches; drop a switch left empty.
if [[ -f $FLAGS ]] && grep -Fq -- "$DEST/" "$FLAGS"; then
  python3 - "$FLAGS" "$DEST/" <<'PY'
import sys
path, dest = sys.argv[1:]
out = []
for line in open(path).read().splitlines():
    if line.startswith("--load-extension="):
        keep = [p for p in line[len("--load-extension="):].split(",") if p and not p.startswith(dest)]
        if not keep:
            continue
        line = "--load-extension=" + ",".join(keep)
    out.append(line)
open(path, "w").write("\n".join(out) + "\n")
PY
  say "removed the extensions from $FLAGS"
fi

if [[ -f $HYPR/hyprland.lua ]] && grep -q 'require("hypr.youtube_accounts")' "$HYPR/hyprland.lua"; then
  # Remove exactly what install.sh appended, blank line included; else just the require line.
  python3 - "$HYPR/hyprland.lua" <<'PY2'
import sys
p = sys.argv[1]
s = open(p).read()
block = '\n-- YouTube account switcher (omarchy-extras)\nrequire("hypr.youtube_accounts")\n'
s = s.replace(block, "") if block in s else "".join(
    l for l in s.splitlines(True) if l.strip() != 'require("hypr.youtube_accounts")')
open(p, "w").write(s)
PY2
  say "removed require(\"hypr.youtube_accounts\") from hyprland.lua"
fi
if [[ -f $HYPR/youtube_accounts.lua ]]; then
  rm "$HYPR/youtube_accounts.lua"
  say "removed $HYPR/youtube_accounts.lua"
fi

if [[ -f $CONFIG/chromium/NativeMessagingHosts/com.local.yt_accounts.json ]]; then
  rm "$CONFIG/chromium/NativeMessagingHosts/com.local.yt_accounts.json"
  say "unregistered the native helper"
fi

saved=$BACKUP/${APPS#"$HOME"/}/YouTube.desktop
if [[ -f $saved ]]; then
  cp -a "$saved" "$APPS/YouTube.desktop"
  say "restored the YouTube launcher"
elif [[ -f $APPS/YouTube.desktop ]]; then
  sed -i '/^Exec=/ s| --profile-directory=Default||' "$APPS/YouTube.desktop"
fi

if [[ -d $DEST ]]; then
  [[ -d $BACKUP ]] && say "your original files are still in $BACKUP"
  find "$DEST" -mindepth 1 -maxdepth 1 ! -name backup -exec rm -rf {} +
  say "removed $DEST (except backup/)"
fi

if $purge && [[ -d $STATE ]]; then
  rm -rf "$STATE"
  say "deleted $STATE"
fi

echo
echo "Done. Quit Chromium completely and start it again."
