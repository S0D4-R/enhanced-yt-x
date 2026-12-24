import re

ALLOWED = ("kitten yt-x-crt-toggle.py on", "kitten yt-x-crt-toggle.py off")
# Opening yt-x tabs, new or closed before: only yt-x, in a new tab (see newtab.sh).
LAUNCH = {"args": ["sh", "-c", 'PATH="$HOME/.local/bin:$PATH" exec yt-x'], "type": "tab", "keep_focus": True}
TAB = re.compile(r"YT_X_TAB=([0-9]+-[0-9]+|last)|YT_X_INCOGNITO=1")


def is_yt_x_tab(payload):
    env = payload.get("env") or []
    return (
        all(payload.get(k) == v for k, v in LAUNCH.items())
        and len(env) <= 1
        and all(TAB.fullmatch(e) for e in env)
        and not any(payload.get(k) for k in ("allow_remote_control", "remote_control_password", "watcher", "copy_env"))
    )


def is_cmd_allowed(pcmd, window, from_socket, extra_data):
    payload = pcmd.get("payload") or {}
    if pcmd["cmd"] == "launch":
        return is_yt_x_tab(payload)
    return pcmd["cmd"] == "action" and payload.get("action") in ALLOWED
