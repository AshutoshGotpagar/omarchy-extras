"""Give every YouTube account the same extension settings (Unhook, SponsorBlock).

Extension settings are small databases inside each Chromium profile. Chromium
locks them while a profile is loaded, and a profile stays loaded until
Chromium quits, even after its last window closes. So the helper copies them
right before it opens an account that isn't loaded yet; a settings change
reaches the other accounts after the next Chromium restart.

The newest change wins, whichever account it was made in. ext-settings.json
remembers, per extension, the shared settings and what each account held when
last seen. An account whose settings differ from what it held then has been
changed by hand; the most recently written of those becomes the source. Values
are compared after reading the databases (leveldb_read.py), because Chromium
rewrites the files without any setting changing, and counters that change as
you watch (SponsorBlock's minutes saved) are left out.
"""
import fcntl
import hashlib
import json
import os
import shutil
import time

import leveldb_read

CHROMIUM_DIR = os.path.expanduser("~/.config/chromium")
STATE_DIR = os.path.expanduser("~/.local/state/yt-accounts")
BACKUP_DIR = os.path.join(STATE_DIR, "backup")
MAIN = "Default"

# Where each extension keeps its settings (relative to the profile directory).
EXTENSIONS = {
    "khncfooichmfjbepaaaebmommgaepoid": [  # Unhook
        "Sync Extension Settings/{id}",
    ],
    "mnjggcdmjocbbbhaepdhchncahnbgone": [  # SponsorBlock
        "Sync Extension Settings/{id}",
        "Local Extension Settings/{id}",
    ],
}

NAMES = {"khncfooichmfjbepaaaebmommgaepoid": "Unhook", "mnjggcdmjocbbbhaepdhchncahnbgone": "SponsorBlock"}
# Values that change on their own while you watch: not settings.
VOLATILE = {b"minutesSaved", b"skipCount", b"sponsorTimesContributed", b"viewCount"}
SHARED = os.path.join(STATE_DIR, "ext-settings.json")

# Databases every loaded profile keeps open.
PROFILE_LOCKS = ["Extension State/LOCK", "Local Storage/leveldb/LOCK", "Sync Data/LevelDB/LOCK"]
SKIP_FILES = ("LOCK", "LOG", "LOG.old")


def _dirs(only=None):
    for ext_id, rels in EXTENSIONS.items():
        if only and ext_id != only:
            continue
        for rel in rels:
            yield rel.format(id=ext_id)


def _profiles():
    try:
        return sorted(d for d in os.listdir(CHROMIUM_DIR)
                      if (d == MAIN or d.startswith("Profile "))
                      and os.path.isfile(os.path.join(CHROMIUM_DIR, d, "Preferences")))
    except OSError:
        return []


def fingerprint(profile, ext_id):
    """A hash of an extension's settings in a profile, or None if it has none."""
    found = False
    items = []
    for rel in _dirs(ext_id):
        d = os.path.join(CHROMIUM_DIR, profile, rel)
        if not os.path.isdir(d):
            continue
        found = True
        for k, v in leveldb_read.read(d).items():
            if k not in VOLATILE:
                items.append((rel.split("/")[0], k.hex(), v.hex()))
    if not found:
        return None
    return hashlib.sha1(json.dumps(sorted(items)).encode()).hexdigest()


def _written(profile, ext_id):
    """When the extension's settings files in a profile were last written."""
    newest = 0
    for rel in _dirs(ext_id):
        for root, _, files in os.walk(os.path.join(CHROMIUM_DIR, profile, rel)):
            for f in files:
                if f not in SKIP_FILES:
                    try:
                        newest = max(newest, os.stat(os.path.join(root, f)).st_mtime)
                    except OSError:
                        pass
    return newest


def _load_shared():
    try:
        with open(SHARED) as f:
            return json.load(f)
    except (OSError, ValueError):
        return {}


def _save_shared(state):
    os.makedirs(STATE_DIR, exist_ok=True)
    tmp = SHARED + ".tmp"
    with open(tmp, "w") as f:
        json.dump(state, f, indent=1)
    os.replace(tmp, SHARED)


def source_for(ext_id, state, log=lambda *a: None):
    """The profile holding the newest settings for an extension, updating `state`."""
    prints = {p: fp for p in _profiles() if (fp := fingerprint(p, ext_id))}
    if not prints:
        return None
    entry = state.get(ext_id)
    if entry is None:
        # First run: everyone's settings as they are count as seen; the main account's are shared.
        first = MAIN if MAIN in prints else next(iter(prints))
        entry = state[ext_id] = {"shared": prints[first], "from": first, "seen": dict(prints)}
    seen = entry["seen"]
    changed = [p for p, fp in prints.items() if fp != seen.get(p, fp) and fp != entry["shared"]]
    if changed:
        newest = max(changed, key=lambda p: _written(p, ext_id))
        entry.update(shared=prints[newest], **{"from": newest, "at": time.strftime("%F %T")})
        log("sync:", NAMES.get(ext_id, ext_id), "settings changed in", newest, "- sharing those")
    seen.update(prints)
    holders = [p for p, fp in prints.items() if fp == entry["shared"]]
    if not holders:
        return None
    return entry["from"] if entry["from"] in holders else (MAIN if MAIN in holders else holders[0])


def _locked(path):
    try:
        fd = os.open(path, os.O_RDWR)
    except OSError:
        return False
    try:
        fcntl.lockf(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        fcntl.lockf(fd, fcntl.LOCK_UN)
        return False
    except OSError:
        return True
    finally:
        os.close(fd)


def is_loaded(profile):
    """True while Chromium has this profile open (its databases are locked)."""
    base = os.path.join(CHROMIUM_DIR, profile)
    locks = PROFILE_LOCKS + [rel + "/LOCK" for rel in _dirs()]
    return any(_locked(os.path.join(base, lk)) for lk in locks)


def _listing(d):
    out = []
    for root, _, files in os.walk(d):
        for f in files:
            try:
                st = os.stat(os.path.join(root, f))
                out.append((root, f, st.st_size, st.st_mtime_ns))
            except OSError:
                out.append((root, f, None, None))
    return sorted(out)


def _copy_stable(src, dst):
    """Copy a database the main account may be writing; retry until it held still."""
    for _ in range(10):
        before = _listing(src)
        shutil.rmtree(dst, ignore_errors=True)
        try:
            shutil.copytree(src, dst, ignore=shutil.ignore_patterns(*SKIP_FILES))
        except (OSError, shutil.Error):
            time.sleep(0.2)
            continue
        if _listing(src) == before:
            return True
        time.sleep(0.2)
    shutil.rmtree(dst, ignore_errors=True)
    return False


def copy_into(profile, log=lambda *a: None):
    """Copy the newest extension settings into a profile that isn't loaded."""
    base = os.path.join(CHROMIUM_DIR, profile)
    if not os.path.isdir(base) or is_loaded(profile):
        return False  # brand-new profiles get the settings on their next opening
    state = _load_shared()
    plan = []
    for ext_id in EXTENSIONS:
        src = source_for(ext_id, state, log)
        if src and src != profile and fingerprint(profile, ext_id) != state[ext_id]["shared"]:
            plan += [(src, rel) for rel in _dirs(ext_id)]
    copied = []
    for src_profile, rel in plan:
        src = os.path.join(CHROMIUM_DIR, src_profile, rel)
        dst = os.path.join(base, rel)
        if not os.path.isdir(src):
            continue
        backup = os.path.join(BACKUP_DIR, profile, rel)
        if os.path.isdir(dst) and not os.path.exists(backup):
            shutil.copytree(dst, backup)  # keep the account's own original, once
        tmp = dst + ".yta-new"
        if not _copy_stable(src, tmp):
            log("sync: couldn't copy", rel, "for", profile)
            continue
        old = dst + ".yta-old"
        shutil.rmtree(old, ignore_errors=True)
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        if os.path.isdir(dst):
            os.rename(dst, old)
        os.rename(tmp, dst)
        shutil.rmtree(old, ignore_errors=True)
        copied.append(src_profile)
    # What this profile holds now counts as seen, so it isn't mistaken for a change.
    for ext_id in EXTENSIONS:
        if ext_id in state and (fp := fingerprint(profile, ext_id)):
            state[ext_id]["seen"][profile] = fp
    _save_shared(state)
    if copied:
        log("sync: copied settings into", profile, "from", ", ".join(sorted(set(copied))))
    return bool(copied)
