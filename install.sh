#!/bin/bash
# Install parts of omarchy-extras for the current user.
#
#   ./install.sh                      the YouTube account switcher
#   ./install.sh window-fill no-av1   optional extensions (add youtube-accounts to get both)
#
# Files are copied, so this folder can be deleted afterwards. Nothing needs root.
# Every file this changes is backed up once to ~/.local/share/omarchy-extras/backup/.
# Undo with ./uninstall.sh.
set -euo pipefail

REPO=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
DEST=${XDG_DATA_HOME:-$HOME/.local/share}/omarchy-extras
BACKUP=$DEST/backup
CONFIG=${XDG_CONFIG_HOME:-$HOME/.config}
FLAGS=$CONFIG/chromium-flags.conf
HYPR=$CONFIG/hypr
HOST_NAME=com.local.yt_accounts
HOST_DIR=$CONFIG/chromium/NativeMessagingHosts
APPS=${XDG_DATA_HOME:-$HOME/.local/share}/applications
EXTENSIONS=(window-fill no-av1)

die() { echo "install: $*" >&2; exit 1; }
say() { echo "• $*"; }

usage() {
  echo "Usage: ./install.sh [youtube-accounts]$(printf ' [%s]' "${EXTENSIONS[@]}")"
  echo "With no arguments, installs youtube-accounts."
}

# Back a file up once, the first time omarchy-extras changes it.
backup() {
  local file=$1 saved=$BACKUP/${1#"$HOME"/}
  [[ -e $file && ! -e $saved ]] || return 0
  mkdir -p "$(dirname "$saved")"
  cp -a "$file" "$saved"
}

# Add an unpacked extension to the last --load-extension switch in chromium-flags.conf,
# the one Chromium honors. Creates the file from Omarchy's default if it's missing.
add_to_load_extension() {
  local path=$1
  if [[ ! -f $FLAGS ]]; then
    [[ -f /usr/share/omarchy/config/chromium-flags.conf ]] || die "no $FLAGS to add the extension to"
    cp /usr/share/omarchy/config/chromium-flags.conf "$FLAGS"
  fi
  grep -Fq -- "$path" "$FLAGS" && return 0
  backup "$FLAGS"
  if grep -q '^--load-extension=' "$FLAGS"; then
    local last
    last=$(grep -n '^--load-extension=' "$FLAGS" | tail -1 | cut -d: -f1)
    sed -i "${last}s|\$|,${path//|/\\|}|" "$FLAGS"
  else
    echo "--load-extension=$path" >>"$FLAGS"
  fi
}

# Web apps open in Chromium only if omarchy-launch-webapp picks it: the default browser
# when that's Chromium-based, otherwise Google Chrome if installed, then Chromium.
# Google Chrome ignores --load-extension, so it can't run these extensions.
check_chromium() {
  command -v chromium >/dev/null || die "Chromium isn't installed (omarchy install browser chromium)"
  local default
  default=$(omarchy-cmd-default-browser 2>/dev/null || true)
  case $default in
  chromium*) return 0 ;;
  google-chrome* | brave* | microsoft-edge* | opera* | vivaldi* | helium*)
    die "web apps open in your default browser ($default). This needs Chromium: make Chromium or a non-Chromium browser (Firefox, Zen) the default." ;;
  esac
  local dir
  IFS=: read -ra dirs <<<"${XDG_DATA_HOME:-$HOME/.local/share}:${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
  for dir in "${dirs[@]}"; do
    [[ -f $dir/applications/google-chrome.desktop ]] &&
      die "web apps open in Google Chrome, which ignores --load-extension. This needs web apps in Chromium (uninstall Chrome, or make Chromium the default browser)."
  done
  return 0
}

install_youtube_accounts() {
  [[ -f $HYPR/hyprland.lua ]] || die "no $HYPR/hyprland.lua: this needs an Omarchy with Hyprland's Lua config (Omarchy 4.5 or later)"
  command -v hyprctl >/dev/null || die "hyprctl not found"
  command -v python3 >/dev/null || die "python3 not found"
  command -v omarchy-launch-webapp >/dev/null || die "omarchy-launch-webapp not found: is this Omarchy?"
  check_chromium

  local src=$REPO/youtube-accounts dst=$DEST/youtube-accounts
  rm -rf "$dst"
  mkdir -p "$dst"
  cp -a "$src/extension" "$src/host" "$dst/"
  chmod 755 "$dst/host/yt-accounts-host" "$dst/host/yt-open"
  say "copied the extension and helper to $dst"

  # Native messaging host: tells Chromium where the helper is and which extension may talk to it.
  # The extension ID is fixed by the public "key" in its manifest.json.
  mkdir -p "$HOST_DIR"
  python3 - "$dst/host/yt-accounts-host" "$HOST_DIR/$HOST_NAME.json" <<'PY'
import json, sys
host, out = sys.argv[1:]
json.dump({
    "name": "com.local.yt_accounts",
    "description": "YouTube Accounts window switcher",
    "path": host,
    "type": "stdio",
    "allowed_origins": ["chrome-extension://nbfangbmkglfaehfljpcjjapgjgieeag/"],
}, open(out, "w"), indent=2)
PY
  say "registered the native helper in $HOST_DIR"

  add_to_load_extension "$dst/extension"
  say "added the extension to --load-extension in $FLAGS"

  backup "$HYPR/youtube_accounts.lua"
  sed "s|@YT_OPEN@|$dst/host/yt-open|" "$src/hypr/youtube_accounts.lua" >"$HYPR/youtube_accounts.lua"
  if ! grep -q 'require("hypr.youtube_accounts")' "$HYPR/hyprland.lua"; then
    backup "$HYPR/hyprland.lua"
    printf '\n-- YouTube account switcher (omarchy-extras)\nrequire("hypr.youtube_accounts")\n' >>"$HYPR/hyprland.lua"
  fi
  say "installed $HYPR/youtube_accounts.lua and required it from hyprland.lua"

  # The YouTube launcher always starts the main account, Chromium profile "Default", through yt-open,
  # which first copies in the newest extension settings.
  local desktop=$APPS/YouTube.desktop
  if [[ -f $desktop ]]; then
    if ! grep -qx "Exec=$dst/host/yt-open" "$desktop"; then
      backup "$desktop"
      sed -i "s|^Exec=.*|Exec=$dst/host/yt-open|" "$desktop"
    fi
  else
    mkdir -p "$APPS"
    sed "s|@YT_OPEN@|$dst/host/yt-open|" "$src/YouTube.desktop" >"$desktop"
  fi
  say "pointed the YouTube launcher at the main account"
}

install_extension() {
  local name=$1
  check_chromium
  rm -rf "$DEST/extensions/$name"
  mkdir -p "$DEST/extensions"
  cp -a "$REPO/extensions/$name" "$DEST/extensions/$name"
  add_to_load_extension "$DEST/extensions/$name"
  say "installed extension $name"
}

parts=("$@")
[[ ${#parts[@]} -gt 0 ]] || parts=(youtube-accounts)
for part in "${parts[@]}"; do
  case $part in
  youtube-accounts) ;;
  -h | --help) usage; exit 0 ;;
  *) [[ " ${EXTENSIONS[*]} " == *" $part "* ]] || { usage >&2; exit 1; } ;;
  esac
done

mkdir -p "$DEST"
for part in "${parts[@]}"; do
  case $part in
  youtube-accounts) install_youtube_accounts ;;
  *) install_extension "$part" ;;
  esac
done

echo
echo "Done. Quit Chromium completely (close every Chromium window and web app) and start it again."
[[ " ${parts[*]} " == *" youtube-accounts "* ]] && echo "Then open YouTube with Super + Shift + Y."
exit 0
