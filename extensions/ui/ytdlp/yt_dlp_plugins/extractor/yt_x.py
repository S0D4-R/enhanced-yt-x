"""Not an extractor: makes yt-dlp see the latest cookies (see yt_x_cookies.py) and
read those of Chromium, Chrome, Brave... in any desktop.
Only inside yt-x, which puts this folder in PYTHONPATH."""
import contextlib
import functools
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


def _get_gnome_keyring_password(browser_keyring_name, logger, everything=cookies._get_gnome_keyring_password):
    """yt-dlp looks through the whole keyring and gives up if any entry fails, and
    GNOME's lists for a while some that are already deleted. This asks for the right ones."""
    if cookies.secretstorage:
        with contextlib.closing(cookies.secretstorage.dbus_init()) as con:
            for item in cookies.secretstorage.search_items(
                    con, {"xdg:schema": "chrome_libsecret_os_crypt_password_v2"}):
                if item.get_label() == f"{browser_keyring_name} Safe Storage":
                    return item.get_secret()
    return everything(browser_keyring_name, logger)


cookies._get_gnome_keyring_password = _get_gnome_keyring_password


class _Decryptor(cookies.LinuxChromeCookieDecryptor):
    """yt-dlp guesses from the desktop where the browser keeps its key, and fails if
    it is not there: today's browsers use the Secret Service wherever there is one
    (Hyprland, sway...). So: its guess first, and then the Secret Service."""

    @functools.lru_cache(maxsize=None)  # each place is asked once, and only if needed
    def _key(self, place):
        try:
            password = cookies._get_linux_keyring_password(
                self._browser_keyring_name, place or self._keyring, self._logger)
        except Exception as error:  # no such service, or it is locked
            self._logger.debug(f"keyring {place}: {error}")
            return None
        return self.derive_key(password) if password else None

    def decrypt(self, encrypted_value):
        if encrypted_value[:3] != b"v11":
            return super().decrypt(encrypted_value)
        self._cookie_counts["v11"] += 1
        for key in (lambda: self._key(None), lambda: self._key("GNOMEKEYRING"), lambda: self._empty_key):
            key = key()
            if key is None:
                continue
            text = cookies.aes_cbc_decrypt_bytes(encrypted_value[3:], key, b" " * 16)
            padding = text[-1]  # with a wrong key it is not a valid one
            if not 1 <= padding <= 16 or not text.endswith(bytes([padding]) * padding):
                continue
            try:
                return text[32 if self._meta_version >= 24 else 0:-padding].decode()
            except UnicodeDecodeError:
                continue
        self._logger.warning("cannot decrypt the cookies of this browser: its key was not found", only_once=True)
        return None


cookies.LinuxChromeCookieDecryptor = _Decryptor

# YouTube's player, once analysed, serves for all its videos until it changes: this
# takes several seconds off each one. yt-dlp can keep it, but does not by default.
try:
    from yt_dlp.extractor.youtube.jsc._builtin.ejs import EJSBaseJCP

    EJSBaseJCP._ENABLE_PREPROCESSED_PLAYER_CACHE = True
except ImportError:
    pass

# For the lists: which sections the channel has, and the card of a channel in searches.
try:
    import yt_x_channel
    from yt_dlp.extractor.youtube._tab import YoutubeTabBaseInfoExtractor as _Tabs

    def _extract_from_tabs(self, item_id, ytcfg, data, tabs, original=_Tabs._extract_from_tabs):
        result = original(self, item_id, ytcfg, data, tabs)
        result["yt_x_channel"] = yt_x_channel.sections(data)
        return result

    def _extract_response(self, *args, original=_Tabs._extract_response, **kwargs):
        response = original(self, *args, **kwargs)
        if kwargs.get("ep") == "search":
            yt_x_channel.channel_cards(response)
        return response

    _Tabs._extract_from_tabs = _extract_from_tabs
    _Tabs._extract_response = _extract_response
except (ImportError, AttributeError):  # another version of yt-dlp: the lists stay as they were
    pass

# Downloads: if a video server does not answer, use the other one that YouTube gives.
# (What is played goes through ytdl-cache.sh, which looks each time.)
if os.environ.get("YT_X_CHECK_SERVERS"):
    import yt_x_servers
    from yt_dlp.extractor.youtube import YoutubeIE

    def _real_extract(self, url, original=YoutubeIE._real_extract):
        info = original(self, url)
        yt_x_servers.fix(info)
        return info

    YoutubeIE._real_extract = _real_extract
