#!/bin/sh
# yt-dlp with a cache, used by mpv inside yt-x so that tracks change quickly.
#   ytdl-cache.sh <yt-dlp args> URL       (called by mpv)
#   ytdl-cache.sh --prefetch URL          (called by prefetch.lua)
#   ytdl-cache.sh --failed URL            (called by retry.lua: use another server)
# The cache lives in yt-x's session folder and is deleted when yt-x exits.
# The account session is only used when YouTube refuses the item without it
# (age-restricted, private or members-only). Those items are remembered in
# $YT_X_RESTRICTED so that next time the failing attempt is skipped.
# It is also used when YouTube takes the connection for a bot, as with many VPNs:
# from then on, for everything, until the connection changes or yt-x exits.
# With a VPN, the session chosen in "VPN account" takes its place, always.
umask 077 # results obtained with the session may contain cookies
dir="$YT_X_YTDL_CACHE"
{ [ -n "$dir" ] && mkdir -p "$dir"; } || exec yt-dlp "$@"

failed=
[ "$1" = "--failed" ] && failed=1
if [ "$1" = "--prefetch" ] || [ -n "$failed" ]; then
  # Same arguments mpv used last time (quality included), with another URL.
  url="$2"
  [ -s "$dir/last-args" ] || cp "$YT_X_LAST_ARGS" "$dir/last-args" 2>/dev/null || exit 1
  set --
  while IFS= read -r arg; do set -- "$@" "$arg"; done <"$dir/last-args"
  set -- "$@" "$url"
  prefetch=1
else
  tmp="$dir/last-args.$$"
  n=$#
  i=0
  for arg in "$@"; do
    i=$((i + 1))
    [ "$i" -lt "$n" ] && printf '%s\n' "$arg"
  done >"$tmp"
  mv "$tmp" "$dir/last-args"
  [ -n "$YT_X_LAST_ARGS" ] && cp "$dir/last-args" "$YT_X_LAST_ARGS.$$" && mv "$YT_X_LAST_ARGS.$$" "$YT_X_LAST_ARGS"
fi

# Stream addresses only work from the IP that asked for them. The interface number
# changes each time a VPN connects, even if its name and address do not.
. "${0%/*}/vpn.sh"
net="$(_yt_x_net)"
net="$net $(cat "/sys/class/net/${net%% *}/ifindex" 2>/dev/null)"
bot="$dir/bot-$(printf '%s' "$net" | tr -c 'A-Za-z0-9.' '-')"

key="$dir/$(printf '%s\n' "$net" "$@" | sha256sum | cut -d' ' -f1)"

# If the same item is already being prepared, wait for it instead of starting again.
exec 9>"$key.lock"
flock 9

# Is the video there? Its server may have stopped answering, and then the other one that
# YouTube gives is used. If the addresses kept here no longer work, new ones are asked for.
servers() {
  [ -n "$(find "$key.ok" -mmin -1 2>/dev/null)" ] && return 0 # just looked
  python3 "${0%/*}/ytdlp/yt_x_servers.py" "$key.json" >/dev/null 2>&1 9>&-
  [ $? -ne 3 ] && : >"$key.ok"
}
if [ -n "$failed" ]; then
  [ -s "$key.json" ] || exit 1
  rm -f "$key.ok"
  python3 "${0%/*}/ytdlp/yt_x_servers.py" --failed "$key.json" >/dev/null 2>&1 9>&- || rm -f "$key.json"
  exit 0
fi
fresh=1
[ -s "$key.json" ] && ! servers && rm -f "$key.json"

while :; do

  # Stream addresses expire after about 6 hours.
  if [ -z "$(find "$key.json" -mmin -240 2>/dev/null)" ]; then
    for item in "$@"; do :; done # last argument: the URL
    rc=1
    known=
    vpn=
    if session="$(_yt_x_vpn_session)"; then
      YT_X_YTDL_BROWSER="$session"
      [ -n "$session" ] && known=1 vpn=1
    fi
    [ -n "$YT_X_YTDL_BROWSER" ] && grep -qxF -- "$item" "$YT_X_RESTRICTED" 2>/dev/null && known=1
    [ -n "$YT_X_YTDL_BROWSER" ] && [ -e "$bot" ] && known=1
    if [ -z "$known" ]; then
      yt-dlp "$@" >"$key.tmp" 2>"$key.err" 9>&-
      rc=$?
      if [ "$rc" -ne 0 ] && grep -qi 'not a bot' "$key.err"; then
        if [ -n "$YT_X_YTDL_BROWSER" ]; then
          : >"$bot"
          known=1
        else
          echo "ERROR: YouTube does not trust this connection (a VPN?). Choose an account in yt-x's main menu, or another VPN server." >>"$key.err"
        fi
      fi
    fi
    if [ -n "$known" ] || { [ "$rc" -ne 0 ] && [ -n "$YT_X_YTDL_BROWSER" ] &&
      grep -qiE 'confirm your age|age-restricted|inappropriate|private video|members-only|join this channel|requested format is not available' "$key.err"; }; then
      yt-dlp --cookies-from-browser "$YT_X_YTDL_BROWSER" "$@" >"$key.tmp" 2>"$key.err" 9>&-
      rc=$?
      [ "$rc" -ne 0 ] && [ -n "$vpn" ] && grep -qi 'not a bot' "$key.err" && echo "$YT_X_VPN_REFUSED" >>"$key.err"
      [ "$rc" -eq 0 ] && [ -z "$known" ] && [ -n "$YT_X_RESTRICTED" ] && printf '%s\n' "$item" >>"$YT_X_RESTRICTED"
    fi
    [ "$rc" -ne 0 ] && grep -qiE 'members-only|join this channel' "$key.err" &&
      echo "ERROR: This video is only for the members who pay this channel. If you are one, choose that account in yt-x's main menu." >>"$key.err"
    cat "$key.err" >&2
    if [ "$rc" -ne 0 ] || ! [ -s "$key.tmp" ]; then
      cat "$key.tmp"
      exit "$rc"
    fi
    mv "$key.tmp" "$key.json"
    # Refused although new: some homes go out through several IPs, and it was for another.
    servers || { [ "$fresh" -lt 3 ] && fresh=$((fresh + 1)) && rm -f "$key.json" && continue; }
  fi
  break
done
[ -n "$prefetch" ] || cat "$key.json"
