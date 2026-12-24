#!/bin/sh
# Installs what enhanced-yt-x needs and copies it to ~/.config and ~/.local/bin.
# Files that would change are backed up first (*.bak-<date>). Run it again to update.
#   ./install.sh             asks before installing packages
#   ./install.sh --yes       does not ask
#   ./install.sh --no-deps   only copies the files
set -eu
here="$(cd "$(dirname "$0")" && pwd)"
config="${XDG_CONFIG_HOME:-$HOME/.config}"
bin="$HOME/.local/bin"
stamp="$(date +%Y%m%d%H%M%S)"
deps=1 yes=
for arg in "$@"; do
  case "$arg" in
  --yes) yes=1 ;;
  --no-deps) deps= ;;
  *) sed -n '2,6s/^# \{0,1\}//p' "$0"; exit 2 ;;
  esac
done

if [ "$(id -u)" = 0 ] && [ -n "${SUDO_USER:-}" ]; then
  echo "Run it without sudo, or it would be installed for root and not for $SUDO_USER. It asks for the password when needed." >&2
  exit 1
fi

old_path="$PATH"
PATH="$bin:$PATH"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
have() { command -v "$1" >/dev/null 2>&1; }
die() { echo "$*" >&2; exit 1; }

# --- Dependencies -------------------------------------------------------------
# The version of yt-x these extensions are written for.
ytx_url="https://raw.githubusercontent.com/Benexl/yt-x/36831087bd807ab9105c5367b4c009b228e3d800/yt-x"
ytx_sha="05cfce98fe2d3bf4ceded89e19f278c465bab4e2170916202432df8c763c49b4"

case "$(uname -m)" in
x86_64) go=amd64 rust=x86_64 ;;
aarch64) go=arm64 rust=aarch64 ;;
*) go='' rust='' ;;
esac

at_least() { # version, major, minor
  [ -n "$1" ] || return 1
  [ "${1%%.*}" -gt "$2" ] || { [ "${1%%.*}" -eq "$2" ] && [ "${1#*.}" -ge "$3" ]; }
}
kitty_version() {
  kitty --version 2>/dev/null | sed -n 's/^kitty \([0-9]*\.[0-9]*\).*/\1/p'
}
gpu=
for file in /dev/dri/renderD*; do [ -e "$file" ] && gpu=1; done

crt_ready() { # custom shaders, and what compiles them: kitty's own build brings it
  at_least "$(kitty_version)" 0 51 && { have slangc || [ -x "$(dirname "$(readlink -f "$(command -v kitty)")")/slangc" ]; }
}

packages() { # with the system's package manager
  missing=
  for cmd in mpv jq curl python3 ffmpeg flock sha256sum ip fzf chafa tmux ps fc-list; do
    have "$cmd" || missing="$missing $cmd"
  done
  # openSUSE and others split sqlite3 from python3.
  have python3 && ! python3 -c 'import sqlite3' 2>/dev/null && missing="$missing python3-sqlite3"
  # To read the sessions of Chromium, Chrome, Brave... which GNOME's keyring or KWallet protects.
  have python3 && ! python3 -c 'import secretstorage' 2>/dev/null && ! have zypper && missing="$missing python3-secretstorage"
  # To copy links.
  if [ "${XDG_SESSION_TYPE:-}" = x11 ]; then clipboard=xclip; else clipboard=wl-clipboard; fi
  have wl-copy || have xclip || missing="$missing $clipboard"
  # Debian's kitty is too old for the CRT filter: see downloads.
  kitty=kitty procps=procps-ng
  have pacman || have dnf || procps=procps
  if have apt-get && ! have pacman && [ -n "$go" ]; then kitty=; elif ! have kitty; then missing="$missing kitty"; fi
  if have pacman; then
    for cmd in yt-dlp deno slangc; do have "$cmd" || missing="$missing $cmd"; done
  fi
  [ -n "$missing" ] || return 0
  echo "Missing:$missing"

  common="mpv jq curl ffmpeg util-linux coreutils fzf $kitty chafa tmux $procps fontconfig $clipboard"
  if have pacman; then
    set -- pacman -S --needed ${yes:+--noconfirm} $common python python-secretstorage iproute2 libnotify yt-dlp yt-dlp-ejs deno shader-slang ttf-jetbrains-mono-nerd
  elif have apt-get; then
    set -- apt-get install ${yes:+-y} $common python3 python3-secretstorage iproute2 libnotify-bin
  elif have dnf; then
    set -- dnf install ${yes:+-y} $common python3 python3-secretstorage iproute libnotify
    # Fedora: ffmpeg-free, unless RPM Fusion's ffmpeg is there.
    if have ffmpeg; then set -- $(printf '%s\n' "$@" | grep -vx ffmpeg); else set -- $(printf '%s\n' "$@" | sed 's/^ffmpeg$/ffmpeg-free/'); fi
  elif have zypper; then
    set -- zypper ${yes:+--non-interactive} install $common python3 iproute2 libnotify-tools
  else
    die "Unknown package manager. Install these yourself and run it again:$missing"
  fi
  if [ "$(id -u)" != 0 ]; then
    have sudo || die "Run this as root, then run the installer again:  $*"
    set -- sudo "$@"
  fi
  echo "Running: $*"
  if have apt-get && ! have pacman; then $([ "$(id -u)" = 0 ] || echo sudo) apt-get update -q; fi
  "$@"
}

fetch() { # url, file
  curl -fsSL --retry 2 -o "$2" "$1" || die "Could not download $1"
}

check() { # file, sha256
  [ -n "$2" ] && [ "$(sha256sum "$1" | cut -d' ' -f1)" = "$2" ] || die "Wrong checksum: $1. Nothing was installed from it."
}

place() { # file, name: into ~/.local/bin
  mkdir -p "$bin"
  chmod 755 "$1"
  mv -f "$1" "$bin/$2"
  echo "Installed $bin/$2"
}

downloads() { # what distributions lack or have too old, from its own GitHub releases
  if ! have yt-x; then
    fetch "$ytx_url" "$tmp/yt-x"
    check "$tmp/yt-x" "$ytx_sha"
    place "$tmp/yt-x" yt-x
  elif [ "$(sha256sum "$(command -v yt-x)" | cut -d' ' -f1)" != "$ytx_sha" ]; then
    echo "Note: your yt-x is not the version this was tested with ($ytx_url)."
  fi

  # Older ones no longer work with YouTube.
  version="$(yt-dlp --version 2>/dev/null | cut -d. -f1-3 | tr -d .)" || version=
  if [ "${version:-0}" -lt 20251112 ] 2>/dev/null; then
    url="https://github.com/yt-dlp/yt-dlp/releases/latest/download"
    fetch "$url/yt-dlp" "$tmp/yt-dlp"
    fetch "$url/SHA2-256SUMS" "$tmp/sums"
    check "$tmp/yt-dlp" "$(awk '$2 == "yt-dlp" { print $1 }' "$tmp/sums")"
    place "$tmp/yt-dlp" yt-dlp
  fi

  # Much faster unpacked: see bin/yt-dlp.
  share="$HOME/.local/share/enhanced-yt-x"
  if [ -f "$bin/yt-dlp" ] && python3 -c 'import sys, zipfile; sys.exit(not zipfile.is_zipfile(sys.argv[1]))' "$bin/yt-dlp"; then
    mkdir -p "$share"
    mv -f "$bin/yt-dlp" "$share/yt-dlp"
  fi
  if [ -f "$share/yt-dlp" ]; then
    cp "$here/bin/yt-dlp" "$tmp/yt-dlp-run"
    place "$tmp/yt-dlp-run" yt-dlp
    "$bin/yt-dlp" --version >/dev/null
  fi

  if ! have deno; then # yt-dlp needs it for YouTube
    [ -n "$rust" ] || die "Install deno yourself: https://deno.com"
    file="deno-$rust-unknown-linux-gnu.zip"
    url="https://github.com/denoland/deno/releases/latest/download/$file"
    fetch "$url" "$tmp/$file"
    fetch "$url.sha256sum" "$tmp/sums"
    check "$tmp/$file" "$(grep -oE '[0-9a-fA-F]{64}' "$tmp/sums" | head -n 1 | tr 'A-F' 'a-f')"
    python3 -m zipfile -e "$tmp/$file" "$tmp"
    place "$tmp/deno" deno
  fi

  if ! echo x | fzf --filter=x --footer=x --ghost=x --gutter=' ' >/dev/null 2>&1; then
    [ -n "$go" ] || die "Install fzf 0.66 or newer yourself: https://github.com/junegunn/fzf"
    tag="$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/junegunn/fzf/releases/latest)" || die "Could not reach GitHub"
    tag="${tag##*/v}"
    file="fzf-$tag-linux_$go.tar.gz"
    url="https://github.com/junegunn/fzf/releases/download/v$tag"
    fetch "$url/$file" "$tmp/$file"
    fetch "$url/fzf_${tag}_checksums.txt" "$tmp/sums"
    check "$tmp/$file" "$(awk -v f="$file" '$2 == f { print $1 }' "$tmp/sums")"
    tar -xzf "$tmp/$file" -C "$tmp" fzf
    place "$tmp/fzf" fzf
  fi

  # The icons. kitty has them, but not other terminals.
  if [ -z "$(fc-list ':charset=f0004' family)" ]; then
    url="https://github.com/ryanoasis/nerd-fonts/releases/latest/download"
    fetch "$url/NerdFontsSymbolsOnly.zip" "$tmp/icons.zip"
    fetch "$url/SHA-256.txt" "$tmp/sums"
    check "$tmp/icons.zip" "$(awk '$2 == "NerdFontsSymbolsOnly.zip" { print $1 }' "$tmp/sums")"
    fonts="${XDG_DATA_HOME:-$HOME/.local/share}/fonts/nerd-symbols"
    mkdir -p "$fonts"
    python3 -m zipfile -e "$tmp/icons.zip" "$fonts"
    fc-cache -f "$fonts"
    echo "Installed $fonts"
  fi

  if ! crt_ready && [ -n "$go" ]; then
    case "$go" in amd64) arch=x86_64 ;; *) arch=arm64 ;; esac
    echo "Downloading kitty (about 50 MB), for the CRT filter: yours is $(kitty_version | grep . || echo missing)"
    fetch "https://api.github.com/repos/kovidgoyal/kitty/releases/latest" "$tmp/kitty.json"
    url="$(jq -r --arg a "-$arch.txz" '.assets[] | select(.name | endswith($a)) | .browser_download_url' "$tmp/kitty.json")"
    fetch "$url" "$tmp/kitty.txz"
    check "$tmp/kitty.txz" "$(jq -r --arg a "-$arch.txz" '.assets[] | select(.name | endswith($a)) | .digest | ltrimstr("sha256:")' "$tmp/kitty.json")"
    app="$HOME/.local/kitty.app" # where kitty's own installer puts it
    mkdir -p "$tmp/kitty.app" "$bin" "$HOME/.local/share/applications"
    python3 -W ignore -m tarfile -e "$tmp/kitty.txz" "$tmp/kitty.app" >/dev/null
    "$tmp/kitty.app/bin/kitty" --version >/dev/null || die "The kitty that was downloaded does not run here"
    [ ! -e "$app" ] || mv "$app" "$app.bak-$stamp"
    mv "$tmp/kitty.app" "$app"
    ln -sfn "$app/bin/kitty" "$bin/kitty"
    ln -sfn "$app/bin/kitten" "$bin/kitten"
    # So that the applications menu opens this one.
    for file in kitty kitty-open; do
      sed "s|^\(Try\)\{0,1\}Exec=kitty|\1Exec=$app/bin/kitty|; s|^Icon=kitty|Icon=$app/share/icons/hicolor/256x256/apps/kitty.png|" \
        "$app/share/applications/$file.desktop" >"$HOME/.local/share/applications/$file.desktop"
    done
    echo "Installed $app"
  fi
}

check_mpv() {
  version="$(mpv --version 2>/dev/null | sed -n '1s/^mpv v\{0,1\}\([0-9]*\.[0-9]*\).*/\1/p')"
  [ -z "$version" ] || at_least "$version" 0 39 ||
    die "mpv 0.39 or newer is needed, and this system has $version. Nothing else was installed. Use a newer release of your distribution, or a newer mpv: https://mpv.io/installation"
}

if [ -n "$deps" ]; then
  packages
  check_mpv
  downloads
fi

missing=
for cmd in yt-x mpv yt-dlp fzf jq curl python3 flock sha256sum ip; do
  have "$cmd" || missing="$missing $cmd"
done
[ -z "$missing" ] || die "Install these first:$missing"
check_mpv

# --- Files --------------------------------------------------------------------
put() { # source, destination
  mkdir -p "$(dirname "$2")"
  if [ -f "$2" ] && ! cmp -s "$1" "$2"; then cp -p "$2" "$2.bak-$stamp"; fi
  cp -p "$1" "$2"
}

(cd "$here/extensions" && find . -type f ! -path '*/__pycache__/*') | while IFS= read -r file; do
  put "$here/extensions/$file" "$config/yt-x/extensions/${file#./}"
done

[ -f "$config/yt-x/config" ] || yt-x --config-write --version >/dev/null
if ! grep -q '^# >>> enhanced-yt-x' "$config/yt-x/config"; then
  cp -p "$config/yt-x/config" "$config/yt-x/config.bak-$stamp"
  { echo; cat "$here/config.example"; } >>"$config/yt-x/config"
fi

version="$(kitty_version)"
kitty_include() {
  put "$here/kitty/$1" "$config/kitty/$1"
  mkdir -p "$config/kitty"
  touch "$config/kitty/kitty.conf"
  if ! grep -q "^include $1" "$config/kitty/kitty.conf"; then
    [ -f "$config/kitty/kitty.conf.bak-$stamp" ] || cp -p "$config/kitty/kitty.conf" "$config/kitty/kitty.conf.bak-$stamp"
    printf '\ninclude %s\n' "$1" >>"$config/kitty/kitty.conf"
  fi
}
if at_least "$version" 0 41; then
  put "$here/kitty/yt-x-crt-auth.py" "$config/kitty/yt-x-crt-auth.py"
  kitty_include yt-x-tabs.conf
fi
if at_least "$version" 0 51; then
  cp -r "$here/kitty/shaders" "$tmp/shaders"
  # Without a graphics card everything is drawn by the processor: no bloom, which is a third of the work.
  [ -n "$gpu" ] || sed -i '/BLOOM/d; /shaders bloom/d' "$tmp/shaders/yt-x-crt.pipeline"
  for file in "$tmp"/shaders/*; do put "$file" "$config/kitty/shaders/${file##*/}"; done
  put "$here/bin/yt-x-crt" "$bin/yt-x-crt"
  put "$here/kitty/yt-x-crt.py" "$config/kitty/yt-x-crt.py"
  put "$here/kitty/yt-x-crt-toggle.py" "$config/kitty/yt-x-crt-toggle.py"
  kitty_include yt-x-crt.conf
fi
if have konsole; then sh "$config/yt-x/extensions/ui/newtab.sh" --konsole-profile; fi
# The windows that are open read their settings again.
pkill -USR1 -u "$(id -u)" -x kitty 2>/dev/null || true

case ":$old_path:" in
*":$bin:"*) ;;
*)
  # shellcheck disable=SC2016
  line='export PATH="$HOME/.local/bin:$PATH"'
  shell="${SHELL:-}"
  case "${shell##*/}" in
  bash) rc="$HOME/.bashrc" ;;
  zsh) rc="${ZDOTDIR:-$HOME}/.zshrc" ;;
  *) rc= ;;
  esac
  if [ -z "$rc" ]; then
    echo "Add ~/.local/bin to your PATH, for example in ~/.profile:  $line"
  elif ! grep -qsF "$line" "$rc"; then
    printf '\n%s\n' "$line" >>"$rc"
    echo "Added ~/.local/bin to the PATH in $rc"
  fi
  ;;
esac

echo
if crt_ready; then
  echo "CRT filter: ready. Open kitty and run yt-x-crt"
  [ -n "$gpu" ] || echo "  No graphics card found (a virtual machine?): the filter is a lighter one, but it will still use a lot of processor."
else
  echo "CRT filter: not available, it needs kitty 0.51 or newer with slangc (kitty here: ${version:-none}). The rest works."
fi
echo "YouTube sessions found in your browsers (yt-x uses the only one, or asks which):"
python3 -I "$config/yt-x/extensions/ui/accounts.py" | cut -f1 | sed 's/^/  /' | grep . || echo "  none yet. Sign in to YouTube with a browser and open yt-x again: it looks by itself"
echo "Done. Run: yt-x   (terminal windows that were open: close them first)"
