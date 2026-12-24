#!/bin/sh
# Draws a thumbnail as big as fits in the preview, whatever the size of the terminal.
#   thumb.sh FILE [LINES to leave for the text]
# With the CRT filter on (see yt-x-crt-toggle.py) it is slightly curved, as in an old TV.
file="$1"
cols="${FZF_PREVIEW_COLUMNS:-80}" lines="${FZF_PREVIEW_LINES:-24}"
rows=$((lines - ${2:-8})) # in a low window, half for each
[ "$rows" -ge $((lines / 2)) ] || rows=$((lines / 2))
[ "$rows" -ge 1 ] || rows=1

W=960 H=540
BEND_X=0.03 BEND_Y=0.045 # how much the sides and the top and bottom bulge
cache="${XDG_CACHE_HOME:-$HOME/.cache}/yt-x/crt"

curved() { # sets $file to a curved copy; the first time takes about 0.3 s
  map="$cache/map-$W-$BEND_X-$BEND_Y.png" new="$cache/${file##*/}.png" # icat draws a WebP with transparency wrong
  if ! [ -s "$new" ]; then
    mkdir -p "$cache"
    find "$cache" -type f -mtime +2 -exec rm -f {} +
    if ! [ -s "$map" ]; then # where each point comes from, with round corners. Only once
      u="((X+0.5)/$W*2-1)" v="((Y+0.5)/$H*2-1)"
      x="($u*(1+$BEND_X*$v*$v))" y="($v*(1+$BEND_Y*$u*$u))"
      inside="lt(pow(abs($x),24)+pow(abs($y),24),1)"
      ffmpeg -v error -y -f lavfi -i "nullsrc=s=${W}x$H:d=0.04:r=25,format=gray16le,split[a][b];
        [a]geq=lum='if($inside,($x+1)/2*$W,65535)'[x];[b]geq=lum='if($inside,($y+1)/2*$H,65535)'[y];
        [x][y]vstack" -frames:v 1 -c:v png -f image2 -update 1 "$map.$$" </dev/null && mv "$map.$$" "$map"
    fi
    ffmpeg -v error -y -i "$file" -i "$map" -filter_complex "
      [0]scale=$W:$H:force_original_aspect_ratio=decrease,vignette=PI/8,format=gbrap,pad=$W:$H:-1:-1:black@0[a];
      [1]format=gray16le,split[m][n];[m]crop=$W:$H:0:0[x];[n]crop=$W:$H:0:${H}[y];
      [a][x][y]remap=fill=black@0,format=rgba" \
      -frames:v 1 -c:v png -compression_level 3 -f image2 -update 1 "$new.$$" </dev/null && mv "$new.$$" "$new"
  fi 2>/dev/null
  [ -s "$new" ] && file="$new"
}

if [ -n "$KITTY_WINDOW_ID" ] || [ "$CONFIG_IMAGE_RENDERER" = "icat" ]; then
  [ -n "$KITTY_PID" ] && [ -e "${XDG_RUNTIME_DIR:-/tmp}/yt-x-crt-$KITTY_PID" ] && curved
  # shellcheck disable=SC2086
  drawing="$(kitten icat --clear --transfer-mode=file --unicode-placeholder --stdin=no --scale-up $CONFIG_ICAT_ARGS \
    --place="${cols}x$rows@0x0" "$file" | sed '$d' | sed "$(printf '$s/$/\033[m/')")"
  # The picture goes in a temporary file (t=t) that kitty deletes when it reads it, but
  # fzf may draw the same preview several times. So: a file that stays, one per window.
  sent="$(printf '%s\n' "$drawing" | sed -n 's/.*,t=t,[^;]*;\([A-Za-z0-9+/]*\).*/\1/p' | head -n 1)"
  if [ -n "$sent" ]; then
    padded="$sent"
    while [ $((${#padded} % 4)) -ne 0 ]; do padded="$padded="; done
    picture="$(printf '%s' "$padded" | base64 -d)"
    stays="${XDG_RUNTIME_DIR:-$cache}/yt-x-thumb-$KITTY_PID-$KITTY_WINDOW_ID"
    [ -d "${stays%/*}" ] || mkdir -p "${stays%/*}"
    if cp "$picture" "$stays.$$" && mv "$stays.$$" "$stays"; then
      rm -f "$picture"
      drawing="$(printf '%s\n' "$drawing" | sed "s|,t=t,|,t=f,|; s|;$sent|;$(printf '%s' "$stays" | base64 -w 0 | tr -d =)|")"
    fi
  fi
  printf '%s\n' "$drawing"
elif command -v chafa >/dev/null 2>&1; then
  # shellcheck disable=SC2086
  chafa $CONFIG_CHAFA_ARGS -s "${cols}x$rows" "$file"
else
  echo "Install chafa to see the pictures here"
fi
