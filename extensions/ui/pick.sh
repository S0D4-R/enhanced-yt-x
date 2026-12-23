#!/bin/sh
# List of recommendations with pictures, in the terminal (used by recommend.lua).
#   pick.sh FOLDER < "number TAB picture TAB title TAB channel TAB details" lines
# Prints the key pressed ("ctrl-p" or nothing) and the number chosen.
# Colours of the theme, see theme.ui.
title="$(printf '%s' "${YT_X_COLORS:-252;238;10 0;240;255}" | cut -d' ' -f1)"
channel="$(printf '%s' "${YT_X_COLORS:-252;238;10 0;240;255}" | cut -d' ' -f2)"

if [ "$1" = "--preview" ]; then
  size="${FZF_PREVIEW_COLUMNS}x$((FZF_PREVIEW_LINES - 5))"
  if [ -s "$2" ]; then
    if [ -n "$KITTY_WINDOW_ID" ]; then
      kitten icat --clear --transfer-mode=memory --unicode-placeholder --stdin=no --place="$size@0x0" "$2" |
        sed '$d' | sed "$(printf '$s/$/\033[m/')"
    elif command -v chafa >/dev/null; then
      chafa -s "$size" "$2"
    fi
  fi
  printf '\n\033[1;38;2;%sm%s\033[0m\n\033[38;2;%sm%s\033[0m\n%s\n' "$title" "$3" "$channel" "$4" "$5"
  exit
fi

awk -F '\t' -v c="$channel" '{ printf "%s\t%s\t%s\t%s\t%s\t\033[1m%s\033[0m  \033[38;2;%sm%s\033[0m\n", $1, $2, $3, $4, $5, $3, c, $4 }' |
  fzf --ansi --height=100% --delimiter='\t' --with-nth=6 --expect=ctrl-p --prompt='Recommended: ' \
    --header='ENTER play next   CTRL-P play now   ESC close' --header-first \
    --preview="sh '$0' --preview {2} {3} {4} {5}" 2>/dev/tty | cut -f1
