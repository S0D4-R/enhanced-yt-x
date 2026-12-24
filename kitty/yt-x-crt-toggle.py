"""Turns the CRT filter on or off, and leaves a file while it is on so that yt-x
curves its thumbnails (see thumb.sh).  kitten yt-x-crt-toggle.py [on|off]"""
import os

from kittens.tui.handler import result_handler


def main(args):
    pass


@result_handler(no_ui=True)
def handle_result(args, answer, target_window_id, boss):
    flag = os.path.join(os.environ.get("XDG_RUNTIME_DIR") or "/tmp", f"yt-x-crt-{os.getpid()}")
    on = args[1] == "on" if len(args) > 1 else not os.path.exists(flag)
    if on:
        open(flag, "w").close()
    elif os.path.exists(flag):
        os.remove(flag)
    boss.shader_event("yt-x-crt-on" if on else "yt-x-crt-off")
    window = boss.window_id_map.get(target_window_id)
    if window and any(os.path.basename((p["cmdline"] or [""])[0]) == "fzf" for p in window.child.foreground_processes):
        window.write_to_child(b"\x1bOQ")  # F2: fzf draws the thumbnail again
