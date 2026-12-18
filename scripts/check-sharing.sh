#!/bin/bash
# Refuse personal data in this repo. See SHARING.md.
#
#   scripts/check-sharing.sh           check what is staged for the next commit (the pre-commit hook)
#   scripts/check-sharing.sh --all     check every tracked file (CI, or by hand)
#
# Generic checks run everywhere. On the maintainer's machine it also checks for
# personal strings that are never written into the repo itself:
#   - a private denylist, one string per line: ${XDG_CONFIG_HOME:-~/.config}/omarchy-extras/denylist
#   - the names and handles the account switcher has stored, and Chromium's signed-in names
#   - this machine's user name and git email
# Host names (often "omarchy") and Chromium profile labels (often "Work") are ordinary words, so they're skipped.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"

mode=staged
[[ ${1:-} == --all ]] && mode=all

if [[ $mode == staged ]]; then
  mapfile -t files < <(git diff --cached --name-only --diff-filter=ACMR)
  show() { git show ":$1"; }
else
  mapfile -t files < <(git ls-files)
  show() { cat -- "$1"; }
fi
[[ ${#files[@]} -gt 0 ]] || exit 0

fail=0
report() { echo "check-sharing: $1" >&2; fail=1; }

# Files that hold keys, browser data or the switcher's state never belong here.
for f in "${files[@]}"; do
  case ${f##*/} in
  *.pem | *.key | *.crx | id_rsa* | id_ed25519* | accounts.json | main-prefs.json | Preferences | "Local State" | Cookies* | *.sqlite | *.db | .env*)
    report "$f: this kind of file can hold keys or personal data" ;;
  esac
done

# Patterns that point at a person or a machine.
generic=(
  '/home/[A-Za-z0-9._-]+'                       # home folder paths
  '/Users/[A-Za-z0-9._-]+'
  '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' # email addresses
  '-----BEGIN [A-Z ]*PRIVATE KEY-----'
  '\bUC[A-Za-z0-9_-]{22}\b'                     # YouTube channel IDs
  '\b(ghp|gho|github_pat|sk-ant|sk|xox[bp])[-_][A-Za-z0-9_-]{16,}' # tokens
)
for f in "${files[@]}"; do
  for re in "${generic[@]}"; do
    hits=$(show "$f" | grep -nE -- "$re" | grep -vE 'noreply@|@users\.noreply\.github\.com|example\.(com|org)' || true)
    [[ -z $hits ]] || report "$f: matches ${re}"$'\n'"$hits"
  done
done

# Personal strings from this machine (never stored in the repo).
# The denylist matches anywhere; names found on the machine match as whole words.
denied=()
denylist=${XDG_CONFIG_HOME:-$HOME/.config}/omarchy-extras/denylist
[[ -f $denylist ]] && mapfile -t denied < <(grep -v '^\s*\(#\|$\)' "$denylist")
personal=("$(id -un)" "$(git config user.email || true)")
if command -v python3 >/dev/null; then
  mapfile -t -O "${#personal[@]}" personal < <(python3 - <<'PY'
import json, os
def load(p):
    try:
        return json.load(open(os.path.expanduser(p)))
    except Exception:
        return {}
for a in load("~/.local/state/yt-accounts/accounts.json").get("accounts", []):
    for k in ("name", "handle"):
        if a.get(k):
            print(a[k])
for p in load("~/.config/chromium/Local State").get("profile", {}).get("info_cache", {}).values():
    for k in ("gaia_name", "gaia_given_name", "user_name", "gaia_id"):
        if p.get(k):
            print(p[k])
PY
  )
fi
check_strings() {
  local how=$1 s f
  shift
  for s in "$@"; do
    s=${s#@}
    [[ ${#s} -ge 4 ]] || continue   # too short to check without false alarms
    for f in "${files[@]}"; do
      show "$f" | grep -qiF $how -- "$s" && report "$f: contains a personal string from this machine (not shown here)"
    done
  done
  return 0
}
check_strings "" "${denied[@]}"
check_strings -w "${personal[@]}"

# Commits made here should carry the GitHub noreply address, not a real email.
email=$(git config user.email || true)
if [[ $mode == staged && $email != *@users.noreply.github.com ]]; then
  report "git user.email is '$email'. Use your GitHub noreply address: git config user.email <id>+<login>@users.noreply.github.com"
fi

if [[ $fail -ne 0 ]]; then
  echo "check-sharing: refused. This repo is public: see SHARING.md." >&2
  exit 1
fi
