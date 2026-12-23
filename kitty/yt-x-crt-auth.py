import re

ALLOWED = ("shader_event yt-x-crt-on", "shader_event yt-x-crt-off")
# Reopening the tabs yt-x had when it was closed: only yt-x, in a new tab.
LAUNCH = {"args": ["yt-x"], "type": "tab", "keep_focus": True}
TAB = re.compile(r"YT_X_TAB=[0-9]+-[0-9]+")


def is_reopened_tab(payload):
    env = payload.get("env") or []
    return (
        all(payload.get(k) == v for k, v in LAUNCH.items())
        and len(env) == 1
        and TAB.fullmatch(env[0]) is not None
        and not any(payload.get(k) for k in ("allow_remote_control", "remote_control_password", "watcher", "copy_env"))
    )


def is_cmd_allowed(pcmd, window, from_socket, extra_data):
    payload = pcmd.get("payload") or {}
    if pcmd["cmd"] == "launch":
        return is_reopened_tab(payload)
    return pcmd["cmd"] == "action" and payload.get("action") in ALLOWED
