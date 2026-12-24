#!/bin/sh
# Tabs of yt-x in any terminal.
#   newtab.sh [--only-tab] [NAME=value]  opens yt-x in a new tab, or if there is no
#                                        way to, in a new window (not with --only-tab)
#   newtab.sh --close            closes the yt-x this comes from ($YT_X_PID)
#   newtab.sh --native           can this terminal open its own tabs? If not, tabs.ui
#                                puts yt-x inside tmux, which can
#   newtab.sh --konsole-profile  see below
self="$(cd "$(dirname "$0")" && pwd)/newtab.sh"
window=1 native=
# The same words as in kitty/yt-x-tabs.conf and yt-x-crt-auth.py.
# shellcheck disable=SC2016
run='PATH="$HOME/.local/bin:$PATH" exec yt-x'
have() { command -v "$1" >/dev/null 2>&1; }

# Konsole only opens a tab in a window that is open through D-Bus, and only with
# a profile that was there when it started. So install.sh makes one: "yt-x", which
# looks like the default one and runs this file with --run.
waiting="${XDG_RUNTIME_DIR:-/tmp/yt-x-$(id -u)}/yt-x-new-tabs"
konsole_profile() {
  data="${XDG_DATA_HOME:-$HOME/.local/share}/konsole"
  parent="$(sed -n 's/^DefaultProfile=//p' "${XDG_CONFIG_HOME:-$HOME/.config}/konsolerc" 2>/dev/null | head -n 1)"
  if [ "$parent" != "yt-x.profile" ] && [ -f "$data/${parent:-none}" ]; then parent="$data/$parent"; else parent="FALLBACK/"; fi
  mkdir -p "$data"
  printf '[General]\nName=yt-x\nParent=%s\nCommand=sh "%s" --run\nLocalTabTitleFormat=%%w\n' "$parent" "$self" >"$data/yt-x.profile"
}
konsole_call() {
  busctl --user call "$KONSOLE_DBUS_SERVICE" "$KONSOLE_DBUS_WINDOW" org.kde.konsole.Window "$@" 2>/dev/null
}
konsole_ready() {
  [ -n "$KONSOLE_DBUS_SERVICE" ] && have busctl && konsole_call profileList | grep -q '"yt-x"'
}
konsole_tab() {
  if [ -n "$1" ]; then
    (umask 077 && mkdir -p "$waiting" && printf '%s\n' "$1" >"$waiting/$(date +%s%N)-$$") || return 1
  fi
  konsole_call newSession ss yt-x "$HOME" >/dev/null
}

case "$1" in
--konsole-profile)
  konsole_profile
  exit
  ;;
--run)
  for file in "$waiting"/*; do
    mv "$file" "$waiting/.$$" 2>/dev/null || continue
    variable="$(cat "$waiting/.$$")"
    rm -f "$waiting/.$$"
    break
  done
  exec env ${variable:+"$variable"} sh -c "$run"
  ;;
--close)
  [ -n "$YT_X_PID" ] && kill -s HUP -- "-$(ps -o pgid= -p "$YT_X_PID" | tr -d ' ')"
  exit
  ;;
--native)
  native=1
  shift
  ;;
--only-tab)
  window=
  shift
  ;;
esac

if [ -n "$TMUX" ]; then
  [ -n "$native" ] || tmux new-window env "$@" sh -c "$run"
  exit
fi
if [ -n "$KITTY_WINDOW_ID" ]; then
  [ -n "$native" ] && exit
  kitten @ launch --type=tab --keep-focus ${1:+--env "$1"} sh -c "$run" >/dev/null 2>&1 && exit
fi

pid=$PPID
while [ "${pid:-0}" -gt 1 ]; do
  name="$(cat "/proc/$pid/comm" 2>/dev/null)"
  case "$name" in
  konsole)
    konsole_ready || break
    [ -n "$native" ] || konsole_tab "$@"
    exit
    ;;
  gnome-terminal* | xfce4-terminal* | mate-terminal* | ptyxis* | wezterm*)
    [ -n "$native" ] && exit
    case "$name" in
    gnome*) exec gnome-terminal --tab -- env "$@" sh -c "$run" ;;
    ptyxis*) exec ptyxis --tab -- env "$@" sh -c "$run" ;;
    xfce4*) exec xfce4-terminal --tab -x env "$@" sh -c "$run" ;;
    mate*) exec mate-terminal --tab -x env "$@" sh -c "$run" ;;
    wezterm*) exec wezterm cli spawn -- env "$@" sh -c "$run" ;;
    esac
    ;;
  esac
  pid="$(sed -n 's/^PPid:[^0-9]*//p' "/proc/$pid/status" 2>/dev/null)"
done

[ -z "$native" ] && [ -n "$window" ] || exit 1
if have kitty; then
  exec kitty --detach env "$@" sh -c "$run"
elif have x-terminal-emulator; then
  x-terminal-emulator -e env "$@" sh -c "$run" >/dev/null 2>&1 &
else
  exit 1
fi
