"""Not an extractor: makes yt-dlp see the latest cookies (see yt_x_cookies.py).
Only inside yt-x, which puts this folder in PYTHONPATH."""
import os
import sqlite3

import yt_x_cookies
from yt_dlp import cookies


def _open_database_copy(database_path, tmpdir):
    target = os.path.join(tmpdir, "temporary.sqlite")
    yt_x_cookies.copy(database_path, target)
    return sqlite3.connect(target).cursor()


if hasattr(cookies, "_open_database_copy"):
    cookies._open_database_copy = _open_database_copy

# YouTube's player, once analysed, serves for all its videos until it changes: this
# takes several seconds off each one. yt-dlp can keep it, but does not by default.
try:
    from yt_dlp.extractor.youtube.jsc._builtin.ejs import EJSBaseJCP

    EJSBaseJCP._ENABLE_PREPROCESSED_PLAYER_CACHE = True
except ImportError:
    pass
