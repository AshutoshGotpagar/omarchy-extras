"""Give every YouTube account the main account's extension settings.

Extension settings are small databases inside each Chromium profile. Chromium
locks them while a profile is loaded, and a profile stays loaded until
Chromium quits, even after its last window closes. So the helper copies them
right before it opens an account that isn't loaded yet; a settings change in
the main account reaches the other accounts after the next Chromium restart.
"""
import fcntl
import os
import shutil
import time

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

# Databases every loaded profile keeps open.
PROFILE_LOCKS = ["Extension State/LOCK", "Local Storage/leveldb/LOCK", "Sync Data/LevelDB/LOCK"]
SKIP_FILES = ("LOCK", "LOG", "LOG.old")


def _dirs():
    for ext_id, rels in EXTENSIONS.items():
        for rel in rels:
            yield rel.format(id=ext_id)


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
    """Copy the main account's extension settings into a profile that isn't loaded."""
    base = os.path.join(CHROMIUM_DIR, profile)
    if profile == MAIN or not os.path.isdir(base) or is_loaded(profile):
        return False  # brand-new profiles get the settings on their next opening
    for rel in _dirs():
        src = os.path.join(CHROMIUM_DIR, MAIN, rel)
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
    log("sync: copied settings into", profile)
    return True
