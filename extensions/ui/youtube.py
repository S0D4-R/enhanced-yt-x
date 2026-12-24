#!/usr/bin/env python3
"""Playlists and likes of the YouTube account, for the keys "p" and "h" (queue.lua).

    youtube.py list ACCOUNT VIDEO_ID                 "ID TAB yes|no TAB privacy TAB title" lines;
                                                     "yes": the video is already in it
    youtube.py add  ACCOUNT VIDEO_ID PLAYLIST_ID     adds the video to that playlist
    youtube.py like|unlike ACCOUNT VIDEO_ID

ACCOUNT is a yt-dlp browser specification. yt-dlp reads the browser's cookies;
nothing here stores or prints them.
"""
import shutil
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent / "ytdlp"))  # to see the latest cookies
unpacked = Path.home() / ".local/share/enhanced-yt-x/unpacked"  # see bin/yt-dlp
if unpacked.is_dir():
    sys.path.insert(0, str(unpacked))
try:
    import yt_dlp
except ImportError:  # yt-dlp's official file is also a Python package
    sys.path.insert(0, shutil.which("yt-dlp") or "")
    import yt_dlp


def main():
    action, account, video, *rest = sys.argv[1:]
    options = yt_dlp.parse_options(["--quiet", "--no-warnings", "--cookies-from-browser", account]).ydl_opts
    with yt_dlp.YoutubeDL(options) as ydl:
        site = ydl.get_info_extractor("Youtube")
        site.initialize()
        if not site.is_authenticated:
            sys.exit("That browser is not signed in to YouTube")
        config = site.extract_ytcfg(video, site._download_webpage("https://www.youtube.com/", video))

        def call(endpoint, query):
            return site._call_api(endpoint, query, video, headers=site.generate_api_headers(ytcfg=config),
                                  context=site._extract_context(config))

        if action in ("like", "unlike"):
            call("like/like" if action == "like" else "like/removelike", {"target": {"videoId": video}})
        elif action == "list":
            answer = call("playlist/get_add_to_playlist", {"videoIds": [video], "excludeWatchLater": False})
            for part in answer.get("contents") or []:
                for item in (part.get("addToPlaylistRenderer") or {}).get("playlists") or []:
                    entry = item.get("playlistAddToOptionRenderer")
                    if entry:
                        title = entry["title"].get("simpleText") or "".join(r["text"] for r in entry["title"].get("runs", []))
                        print(entry["playlistId"], "yes" if entry.get("containsSelectedVideos") == "ALL" else "no",
                              entry.get("privacy", "").lower(), " ".join(title.split()), sep="\t")
        else:
            answer = call("browse/edit_playlist", {
                "playlistId": rest[0],
                "actions": [{"action": "ACTION_ADD_VIDEO", "addedVideoId": video, "dedupeOption": "DEDUPE_OPTION_CHECK"}],
            })
            if answer.get("status") != "STATUS_SUCCEEDED":
                sys.exit("YouTube did not accept it")


main()
