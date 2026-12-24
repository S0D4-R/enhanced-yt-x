"""Makes sure that YouTube's video servers answer, and changes those that do not.

Each address names two servers, "mn=first,second": browsers go to the second when the
first fails, which happens with those that internet providers have at home, but
yt-dlp and mpv only know the first.

  yt_x_servers.py --test URL  shows what each server answers
  yt_x_servers.py --failed FILE.json  avoids its servers from now on. Exit code 3: no other works.
  yt_x_servers.py FILE.json   waits until they can be used and corrects the file. Exit code 3: its addresses no longer work.
"""
import json
import os
import re
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor

ANSWERS, REFUSED, DEAD = "answers", "refused", "dead"


def probe(url):
    """Asks for two bytes of the video."""
    result = subprocess.run(
        ["curl", "-sL", "-r", "0-1", "-o", os.devnull, "--connect-timeout", "4", "-m", "8", "-w", "%{http_code}", url],
        stdin=subprocess.DEVNULL, capture_output=True, text=True, check=False)
    code = result.stdout[-3:]
    if result.returncode or code.startswith("5"):
        return DEAD
    return REFUSED if code.startswith("4") else ANSWERS


def host(url):
    return url.split("/")[2]


def place(server):
    """Servers go together: "rr4---sn-abc.googlevideo.com" is one of those of "sn-abc"."""
    return server.split(".")[0].split("---")[-1]


def avoided():
    """Those that failed since yt-x was opened."""
    try:
        with open(os.path.join(os.environ["YT_X_YTDL_CACHE"], "bad-servers"), encoding="utf-8") as file:
            return set(file.read().split())
    except (KeyError, OSError):
        return set()


def others(url):
    """The second server, and the one that sends you to any that works."""
    second = re.search(r"[?&]mn=[^&]*?(?:%2C|,)([\w-]+)", url)
    number = re.search(r"[?&]fvip=(\d+)", url)
    if second and number:
        yield f"rr{number[1]}---{second[1]}.googlevideo.com"
    yield "redirector.googlevideo.com"


def videos(info):
    """Everything in the result that has the address of a video."""
    if isinstance(info, dict):
        if re.match(r"https://[^/]+\.googlevideo\.com/videoplayback\?", str(info.get("url"))):
            yield info
        info = list(info.values())
    if isinstance(info, list):
        for item in info:
            yield from videos(item)


def check(url):
    """Returns the server to use instead (None: the same) and how the first one is."""
    bad = avoided()
    state = DEAD if place(host(url)) in bad else probe(url)
    if state != ANSWERS:  # those at internet providers may also refuse what the others give
        for other in others(url):
            if place(other) not in bad and probe(url.replace(host(url), other, 1)) == ANSWERS:
                return other, state
    return None, state


def fix(info):
    """Changes the addresses in info. Returns (changed, whether some have no server)."""
    found = {}
    for video in [*videos(info.get("requested_formats") or []), *videos(info)]:
        found.setdefault(host(video["url"]), video["url"])  # one of each server is enough
    if not found:
        return False, False
    with ThreadPoolExecutor(len(found)) as pool:
        results = dict(zip(found, pool.map(check, found.values())))
    done = set()
    for video in videos(info):
        old = host(video["url"])
        if id(video) not in done and results.get(old, (None,))[0]:
            done.add(id(video))
            # The second server may be another for this format, if the first is the same.
            new = next(others(video["url"])) if results[old][0] != "redirector.googlevideo.com" else results[old][0]
            video["url"] = video["url"].replace(old, new, 1)
    return bool(done), any(state != ANSWERS and not other for other, state in results.values())


def wait(info):
    """YouTube refuses an address until its "available_at", as long as the advert would
    last. mpv only knows since 0.42 (Debian 13 has 0.40)."""
    chosen = info.get("requested_formats") or [info]
    until = max((video.get("available_at") or 0 for video in chosen), default=0)
    time.sleep(min(max(until - time.time(), 0), 60))


def test(address):
    """Prints what happens with a video, without addresses or IPs, to ask for help."""
    for command in (["mpv", "--version"], ["yt-dlp", "--version"], ["curl", "--version"]):
        print(command[0], subprocess.run(command, capture_output=True, text=True, check=False).stdout.split("\n")[0][:40])
    result = subprocess.run(["yt-dlp", "-J", "--no-playlist", "--", address], capture_output=True, text=True, check=False)
    if result.returncode:
        sys.exit(result.stderr[-500:])
    info = json.loads(result.stdout)
    chosen = info.get("requested_formats") or [info]
    print("wait:", max(round((video.get("available_at") or 0) - time.time()) for video in chosen), "s")
    for moment in ("at once", "after the wait", "10 s later"):
        for video in videos(chosen):
            url = video["url"]
            print(f"{moment}, {video.get('format_id')}:", ", ".join(
                f"{name.split('.')[0]} {probe(url.replace(host(url), name, 1))}" for name in (host(url), *others(url))))
        if moment == "at once":
            wait(info)
        elif moment == "after the wait":
            time.sleep(10)
    for video in videos(chosen):
        url = video["url"]
        seen = subprocess.run(
            ["curl", "-sL", "-r", "0-1", "-o", os.devnull, "-m", "8", "-w", "%{url_effective}",
             url.replace(host(url), "redirector.googlevideo.com", 1)], capture_output=True, text=True, check=False).stdout
        ip, mine = (re.search(rf"[?&]{key}=([^&]+)", seen) for key in ("ip", "mip"))
        print("the video is asked for from another public IP:", "yes" if mine and ip and mine[1] != ip[1] else "no")


def main(path, failed=False):
    with open(path, encoding="utf-8") as file:
        info = json.load(file)
    wait(info)
    if failed:
        servers = {place(host(video["url"])) for video in videos(info.get("requested_formats") or [info])}
        with open(os.path.join(os.environ["YT_X_YTDL_CACHE"], "bad-servers"), "a", encoding="utf-8") as file:
            file.writelines(name + "\n" for name in servers - {"redirector"})
    changed, useless = fix(info)
    if changed:
        with open(path + ".new", "w", encoding="utf-8") as file:
            json.dump(info, file)
        os.replace(path + ".new", path)
    return 3 if useless or (failed and not changed) else 0


if __name__ == "__main__":
    if sys.argv[1] == "--test":
        sys.exit(test(sys.argv[2]))
    sys.exit(main(sys.argv[-1], failed=sys.argv[1] == "--failed"))
