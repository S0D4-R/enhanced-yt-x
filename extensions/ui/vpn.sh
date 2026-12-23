# Shared by the menus, ytdl-cache.sh and download.sh.

# "interface address" used to reach the internet.
_yt_x_net() {
  ip route get 1.1.1.1 2>/dev/null | sed -n 's/.* dev \([^ ]*\).* src \([^ ]*\).*/\1 \2/p'
}

# shortcut: WireGuard and tun/tap (OpenVPN, OpenConnect...) only; not L2TP or PPTP,
# which look like a home PPPoE line.
_yt_x_on_vpn() {
  _yt_x_dev="$(_yt_x_net)"
  _yt_x_dev="/sys/class/net/${_yt_x_dev%% *}"
  [ -e "$_yt_x_dev/tun_flags" ] || grep -qs '^DEVTYPE=wireguard' "$_yt_x_dev/uevent"
}

# Prints the session chosen for VPNs ("" for none). Returns 1 if it does not apply.
# $YT_X_VPN_ACCOUNT: file with the session, or "same", in its first line.
_yt_x_vpn_session() {
  [ -s "$YT_X_VPN_ACCOUNT" ] && _yt_x_on_vpn || return 1
  _yt_x_vpn="$(head -n 1 "$YT_X_VPN_ACCOUNT")"
  [ "$_yt_x_vpn" != "same" ] && printf '%s' "$_yt_x_vpn"
}

YT_X_VPN_REFUSED="ERROR: YouTube refused the VPN account. Open YouTube in that browser or container and check that it is signed in, or change \"VPN account\" in yt-x's main menu."
