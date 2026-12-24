#!/usr/bin/env python3
"""YouTube's own recommendations, as lists that yt-x and mpv can use (JSON).

    recommend.py related  ACCOUNT VIDEO_ID [FOLDER]   next to a video on the website
    recommend.py mixes    ACCOUNT [VIDEO_ID...]       mixes from the home page and those videos
    recommend.py playlist ACCOUNT URL                 first items of a mix or playlist
    recommend.py home     ACCOUNT CHANNEL...          front page of a channel: "@name" or "channel" "UC..."

ACCOUNT is a yt-dlp browser specification, or "-" to ask without an account.
With FOLDER, the thumbnails are saved there: ID.jpg and ID.bgra (raw, for mpv).
yt-dlp reads the browser's cookies; nothing here stores or prints them.
"""
import json
import re
import shutil
import subprocess
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.request import urlopen

sys.path.insert(0, str(Path(__file__).parent / "ytdlp"))  # to see the latest cookies
unpacked = Path.home() / ".local/share/enhanced-yt-x/unpacked"  # see bin/yt-dlp
if unpacked.is_dir():
    sys.path.insert(0, str(unpacked))
try:
    import yt_dlp
except ImportError:  # yt-dlp's official file is also a Python package
    sys.path.insert(0, shutil.which("yt-dlp") or "")
    import yt_dlp
from yt_dlp.networking import Request
from yt_x_channel import find, sections

SITE = "https://www.youtube.com/"
THUMB = (320, 180)
SHELF = 6  # items of each shelf, in the front page of a channel


def page(ydl, address):
    ydl.get_info_extractor("YoutubeTab").initialize()  # answers the notice about cookies, in Europe
    html = ydl.urlopen(Request(SITE + address)).read().decode("utf-8", "replace")
    start = re.search(r"var ytInitialData\s*=\s*", html)
    return json.JSONDecoder().raw_decode(html, start.end())[0] if start else {}


def clean(text):
    return re.sub(r"[\x00-\x1f\x7f]", " ", text or "").strip()


def seconds(text):
    total = 0
    for part in text.split(":"):
        total = total * 60 + int(part)
    return total


def entry(card):
    kind = card.get("contentType", "").rpartition("_")[2]
    if kind not in ("VIDEO", "PLAYLIST"):
        return None  # adverts and others
    key = card.get("contentId", "")
    video = key
    url = f"{SITE}watch?v={key}"
    if kind == "PLAYLIST":
        video = next((w["videoId"] for w in find(card, "watchEndpoint") if w.get("videoId")), None)
        url = f"{SITE}watch?v={video}&list={key}" if video else f"{SITE}playlist?list={key}"
    about = card.get("metadata", {}).get("lockupMetadataViewModel", {})
    rows = [
        [clean(part.get("text", {}).get("content")) for part in row.get("metadataParts", [])]
        for row in about.get("metadata", {}).get("contentMetadataViewModel", {}).get("metadataRows", [])
    ]
    rows = [[text for text in row if text] for row in rows]
    rows = [row for row in rows if row]
    badges = [b.get("text", "") for b in find(card, "thumbnailBadgeViewModel")]
    images = next((i.get("sources") for i in find(card.get("contentImage"), "image") if i.get("sources")), [])
    return {
        "id": key,
        "url": url,
        "title": clean(about.get("title", {}).get("content")) or key,
        "channel": " · ".join(rows[0]) if rows else None,
        "description": " · ".join(rows[1]) if len(rows) > 1 else None,
        "duration": next((seconds(b) for b in badges if re.fullmatch(r"[\d:]+", b)), None) if kind == "VIDEO" else None,
        "thumbnails": [{"url": image["url"]} for image in images],
        "availability": "subscriber_only" if "BADGE_MEMBERS_ONLY" in find(card, "badgeStyle") else None,
    }


def entries(data):
    seen = {}
    for card in find(data, "lockupViewModel"):
        item = entry(card)
        if item:
            seen.setdefault(item["id"], item)
    return list(seen.values())


def short(card):
    key = next((w.get("videoId") for w in find(card, "reelWatchEndpoint")), None)
    texts = card.get("overlayMetadata", {})
    image = next((i.get("sources") for i in find(card, "image") if i.get("sources")), [])
    return key and {
        "id": key,
        "url": f"{SITE}shorts/{key}",
        "title": clean(texts.get("primaryText", {}).get("content")) or key,
        "description": clean(texts.get("secondaryText", {}).get("content")) or None,
        "thumbnails": [{"url": i["url"]} for i in image],
    }


def home(data):
    """Its shelves, one after another, with a few items of each."""
    name = next((m.get("title") for m in find(data, "channelMetadataRenderer")), None)
    tab = next((t for t in find(data, "tabRenderer") if t.get("selected")), {})
    seen = {}
    for section in find(tab, "itemSectionRenderer"):
        for kind in ("shelfRenderer", "reelShelfRenderer"):
            for shelf in find(section, kind):
                title = shelf.get("title", {})
                title = clean(title.get("simpleText") or "".join(r.get("text", "") for r in title.get("runs", [])))
                items = entries(shelf) + [i for i in map(short, find(shelf, "shortsLockupViewModel")) if i]
                for item in [i for i in items if i["id"] not in seen][:SHELF]:
                    if not item.get("description"):  # there is no channel in these
                        item["description"], item["channel"] = item.get("channel"), None
                    item["channel"] = item.get("channel") or name
                    seen[item["id"]] = {**item, "yt_x_shelf": title}
    return {"title": f"{name} - Home", "entries": list(seen.values()), "yt_x_channel": sections(data)}


def save_thumbnail(item, folder):
    target = folder / f"{item['id']}.jpg"
    try:
        with urlopen(item["thumbnails"][-1]["url"], timeout=8) as answer:
            target.write_bytes(answer.read())
        width, height = THUMB
        subprocess.run(
            ["ffmpeg", "-v", "error", "-y", "-i", target, "-frames:v", "1", "-vf",
             f"scale={width}:{height}:force_original_aspect_ratio=increase,crop={width}:{height}",
             "-pix_fmt", "bgra", "-f", "rawvideo", target.with_suffix(".bgra")],
            stdin=subprocess.DEVNULL, timeout=8, check=True)
    except (OSError, IndexError, subprocess.SubprocessError):
        pass  # that one is shown without a picture


def main():
    action, account, *rest = sys.argv[1:]
    options = ["--quiet", "--no-warnings"]
    if account != "-":
        options += ["--cookies-from-browser", account]
    if action == "playlist":
        options += ["--flat-playlist", "--playlist-end", "30"]
    with yt_dlp.YoutubeDL(yt_dlp.parse_options(options).ydl_opts) as ydl:
        if action == "playlist":
            data = ydl.sanitize_info(ydl.extract_info(rest[0], download=False))
            result = {"title": data.get("title"), "entries": data.get("entries") or []}
        elif action == "mixes":
            found = {}
            for address in ["", *(f"watch?v={video}" for video in rest)]:
                for item in entries(page(ydl, address)):
                    if "list=RD" in item["url"]:
                        found.setdefault(item["id"], item)
            # "My Mix" first
            result = {"title": "Mixes", "entries": sorted(found.values(), key=lambda i: not i["id"].startswith("RDMM"))}
        elif action == "home":
            result = home(page(ydl, "/".join(rest) + "/featured?hl=en&persist_hl=0"))
        else:
            result = {"title": "Recommended", "entries": entries(page(ydl, f"watch?v={rest[0]}"))}
    if action == "related" and len(rest) > 1:
        folder = Path(rest[1])
        folder.mkdir(parents=True, exist_ok=True)
        with ThreadPoolExecutor(8) as pool:
            list(pool.map(lambda item: save_thumbnail(item, folder), result["entries"]))
    json.dump(result, sys.stdout)


main()
