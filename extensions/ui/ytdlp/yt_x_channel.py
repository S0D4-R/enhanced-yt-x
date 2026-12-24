"""The sections of a channel ("Home", "Videos", "Shorts"...), from any of its pages."""

# Those that are lists of something. Not the posts, nor the shop.
KNOWN = ("featured", "videos", "shorts", "streams", "releases", "podcasts", "courses", "shows", "playlists", "search")


def find(node, key):
    if isinstance(node, dict):
        for name, value in node.items():
            if name == key:
                yield value
            else:
                yield from find(value, key)
    elif isinstance(node, list):
        for value in node:
            yield from find(value, key)


def sections(page):
    """None if the page is not of a channel."""
    base, names = None, []
    for kind in ("tabRenderer", "expandableTabRenderer"):
        for tab in find(page, kind):
            for command in find(tab.get("endpoint"), "webCommandMetadata"):
                address, _, name = command.get("url", "").partition("?")[0].rpartition("/")
                if address.startswith(("/@", "/channel/", "/c/", "/user/")) and name in KNOWN and name not in names:
                    base = "https://www.youtube.com" + address
                    names.append(name)
    return {"base": base, "sections": names} if base else None


def channel_cards(page):
    """Searching for a well-known channel shows a card that yt-dlp does not read. Turns
    it into one of the usual ones."""
    for contents in find(page, "contents"):
        for item in contents if isinstance(contents, list) else [contents]:
            if not isinstance(item, dict):
                continue
            if "officialCardViewModel" not in item:
                channel_cards(item)
                continue
            header = next(find(item["officialCardViewModel"], "pageHeaderViewModel"), {})
            key = next((e.get("browseId") for e in find(header, "browseEndpoint")
                        if str(e.get("browseId")).startswith("UC")), None)
            title = next((t.get("content") for t in find(header.get("title"), "text")), None)
            if not key or not title:
                continue
            texts = [t.get("content") or "" for t in find(header.get("metadata"), "text") if isinstance(t, dict)]
            images = next((i.get("sources") for i in find(header.get("image"), "image") if i.get("sources")), [])
            item["channelRenderer"] = {
                "channelId": key,
                "title": {"simpleText": title},
                "subscriberCountText": {"simpleText": next((t for t in texts if "subscriber" in t), "")},
                "thumbnail": {"thumbnails": images},
            }
            del item["officialCardViewModel"]
