#!/usr/bin/env python3
"""Finds browser profiles with an open YouTube session, for yt-x.

Prints one line per session: label <TAB> yt-dlp browser spec <TAB> profile path.
Only cookie *names* and dates are read. Values are never read, printed or stored.
"""
import hashlib
import json
import os
import re
import sqlite3
import sys
import tempfile
import time
from pathlib import Path
from urllib.parse import quote

sys.path.insert(0, str(Path(__file__).parent / "ytdlp"))
import yt_x_cookies  # noqa: E402

HOME = Path.home()
CONFIG = HOME / ".config"
FLATPAK = HOME / ".var/app"

FIREFOX = {
    "Firefox": [HOME / ".mozilla/firefox", CONFIG / "mozilla/firefox",
                FLATPAK / "org.mozilla.firefox/.mozilla/firefox",
                FLATPAK / "org.mozilla.firefox/config/mozilla/firefox",
                HOME / "snap/firefox/common/.mozilla/firefox"],
    "Zen": [CONFIG / "zen", HOME / ".zen", FLATPAK / "app.zen_browser.zen/.zen"],
    "LibreWolf": [HOME / ".librewolf", CONFIG / "librewolf/librewolf",
                  FLATPAK / "io.gitlab.librewolf-community/.librewolf"],
    "Floorp": [HOME / ".floorp", FLATPAK / "one.ablaze.floorp/.floorp"],
    "Waterfox": [HOME / ".waterfox"],
}
CHROMIUM = {  # yt-dlp name: (label, folders)
    "chromium": ("Chromium", [CONFIG / "chromium", HOME / "snap/chromium/common/chromium",
                              FLATPAK / "org.chromium.Chromium/config/chromium"]),
    "chrome": ("Chrome", [CONFIG / "google-chrome", CONFIG / "google-chrome-beta", CONFIG / "google-chrome-unstable",
                          FLATPAK / "com.google.Chrome/config/google-chrome"]),
    "brave": ("Brave", [CONFIG / "BraveSoftware/Brave-Browser", CONFIG / "BraveSoftware/Brave-Browser-Beta",
                        CONFIG / "BraveSoftware/Brave-Browser-Nightly",
                        HOME / "snap/brave/current/.config/BraveSoftware/Brave-Browser",
                        FLATPAK / "com.brave.Browser/config/BraveSoftware/Brave-Browser"]),
    "edge": ("Edge", [CONFIG / "microsoft-edge", FLATPAK / "com.microsoft.Edge/config/microsoft-edge"]),
    "opera": ("Opera", [CONFIG / "opera"]),
    "vivaldi": ("Vivaldi", [CONFIG / "vivaldi", FLATPAK / "com.vivaldi.Vivaldi/config/vivaldi"]),
}


def rows(database, query):
    wal = Path(f"{database}-wal")
    try:
        if wal.exists() and wal.stat().st_size:  # the latest cookies are there
            with tempfile.TemporaryDirectory() as folder:  # only for this user
                copy = Path(folder) / "cookies.sqlite"
                yt_x_cookies.copy(str(database), str(copy))
                return read(copy, "", query)
        return read(database, "?mode=ro&immutable=1", query)
    except OSError:
        return []


def read(database, options, query):
    try:
        con = sqlite3.connect(f"file:{quote(str(database))}{options}", uri=True)
        try:
            return con.execute(query).fetchall()
        finally:
            con.close()
    except sqlite3.Error:
        return []


# The containers that come with the browser have no name in containers.json.
BUILT_IN = {1: "Personal", 2: "Work", 3: "Banking", 4: "Shopping"}


def container_names(profile):
    try:
        identities = json.loads((profile / "containers.json").read_text())["identities"]
    except (OSError, ValueError, KeyError):
        identities = []
    return BUILT_IN | {i.get("userContextId"): i["name"] for i in identities if i.get("name")}


def container_folder(profile, number):
    """yt-dlp only finds containers by name, and yt-x does not allow spaces in it.
    So: a folder with a link to the cookies and a containers.json with a plain name."""
    data = Path(os.environ.get("XDG_DATA_HOME") or HOME / ".local/share")
    folder = data / "yt-x-profiles" / f"{hashlib.sha256(str(profile).encode()).hexdigest()[:12]}-{number}"
    folder.mkdir(parents=True, exist_ok=True)
    link = folder / "cookies.sqlite"
    if not link.is_symlink():
        link.symlink_to(profile / "cookies.sqlite")
    (folder / "containers.json").write_text(
        json.dumps({"identities": [{"userContextId": number, "name": f"container-{number}"}]}))
    return folder


def firefox_sessions():
    for browser, folders in FIREFOX.items():
        for database in (d for f in folders for d in f.glob("*/cookies.sqlite")):
            profile = database.parent
            names = container_names(profile)
            for attributes, used in rows(database, """
                    SELECT originAttributes, MAX(lastAccessed) / 1000000 FROM moz_cookies
                    WHERE host LIKE '%youtube.com' AND name = 'LOGIN_INFO'
                    GROUP BY originAttributes"""):
                container = re.fullmatch(r"\^userContextId=(\d+)", attributes)
                if container:
                    number = int(container[1])
                    name = names.get(number, f"container {number}")
                elif attributes:
                    continue  # private or partitioned storage
                else:
                    name = None
                title = profile.name.partition(".")[2] or profile.name
                label = f"{browser} - {title}" + (f" - {name}" if name else "")
                if name:
                    yield used, label, f"firefox:{{}}::container-{number}", container_folder(profile, number)
                else:
                    yield used, label, "firefox:{}::none", profile


def chromium_sessions():
    for key, (browser, folders) in CHROMIUM.items():
        for folder in folders:
            found = set(folder.glob("*/Cookies")) | set(folder.glob("*/Network/Cookies"))
            for database in found:
                profile = database.parent.parent if database.parent.name == "Network" else database.parent
                for (used,) in rows(database, """
                        SELECT MAX(last_access_utc, creation_utc) / 1000000 - 11644473600 FROM cookies
                        WHERE host_key LIKE '%youtube.com' AND name = 'LOGIN_INFO'
                        ORDER BY 1 DESC LIMIT 1"""):
                    yield used, f"{browser} - {profile.name}", key + ":{}", profile


def main():
    for used, label, spec, profile in sorted([*firefox_sessions(), *chromium_sessions()],
                                             key=lambda s: s[0], reverse=True):
        days = max(0, int((time.time() - used) / 86400))
        when = "used today" if days == 0 else f"used {days} days ago"
        sys.stdout.write(f"{label} ({when})\t{spec}\t{profile}\n")


main()
