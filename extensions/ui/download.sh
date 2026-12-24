#!/bin/sh
# Downloads for yt-x's menu (download.ui) and for the "d" key in mpv (download.lua).
#   download.sh list < yt-dlp JSON               prints "label TAB quality"
#   download.sh formats COOKIES URL              same, asking YouTube
#   download.sh get QUALITY COOKIES URL [args]   args: extra yt-dlp options
#   download.sh background STATUS QUALITY COOKIES URL
#                                                writes its progress to STATUS
#   download.sh comments COOKIES URL            looks for chapters in the top comments:
#                                                "seconds TAB title"
# QUALITY: v<height>, f<format id>, audio (best, unconverted) or mp3
# COOKIES: "auto" (only if YouTube asks for an account; with a VPN, its own), "" (never) or a browser
umask 077
. "${0%/*}/vpn.sh"
err="$(mktemp)" || exit 1
trap 'rm -f "$err"' EXIT

list() {
  jq -r '
    def size: .filesize // .filesize_approx;
    def mb: if . then "  ~\(. / 1048576 | ceil) MB" else "" end;
    (.formats // []) as $all
    | [$all[] | select(.vcodec == "none" and (.abr // 0) > 0 and (.format_id | test("-drc") | not))] as $sound
    | ([$sound[] | .language_preference // -1] | max) as $main # original language
    | ([$sound[] | select((.language_preference // -1) == $main)] | sort_by(-.abr)) as $sound
    | ([$sound[] | select(.ext == "m4a")][0] // $sound[0] // {} | size // 0) as $extra
    | ([$all[] | select((.vcodec // "none") != "none" and .width and .height)
        | .res = ([.width, .height] | min) | select(.res >= 144)] | group_by(.res) | reverse[]
        | (map(select(size and (.vcodec | startswith("avc1")))) | max_by(.tbr // 0))
          // (map(select(size)) | max_by(.tbr // 0)) // .[0]
        | "Video  \(.res)p\(size | if . then . + $extra else . end | mb)\tv\(.res)"),
      ($sound[] | "Audio  \(.acodec | split(".")[0] | if . == "mp4a" then "m4a" else . end) \(.abr | round) kbps\(size | mb)\tf\(.format_id)"),
      (if ($sound | length) == 0 then "Audio  best quality\taudio" else empty end),
      "Audio  MP3 (converted, plays anywhere)\tmp3"'
}

# The comment with most timestamps, if it has 3 or more and they go in order.
timestamps() {
  jq -r '
    "(?:(?<h>[0-9]{1,2}):)?(?<m>[0-9]{1,3}):(?<s>[0-5][0-9])(?![0-9:])" as $stamp
    | [ .comments[]?.text // ""
        | [ split("\n")[]
            # Several in one line: one line each.
            | if ([scan($stamp)] | length) > 2 then gsub("(?<t>(?:[0-9]{1,2}:)?[0-9]{1,3}:[0-5][0-9])(?![0-9:])"; "\n\(.t)") | split("\n")[] else . end
            | (try capture($stamp) catch empty) as $t
            | { time: ((($t.h // "0") | tonumber) * 3600 + ($t.m | tonumber) * 60 + ($t.s | tonumber)),
                title: (gsub($stamp; "") | gsub("[[:cntrl:]]"; " ") | gsub("[(\\[{][ \\-–—]*[)\\]}]"; "")
                  | sub("^[^\\p{L}\\p{N}\"(\\[]+"; "") | sub("[\\s\\-–—|:~>]+$"; "") | .[0:100])  } ]
        | select(length >= 3)
        | select([range(1; length) as $i | select(.[$i].time < .[$i - 1].time)] | length == 0)
        | unique_by(.time) | select(length >= 3) ]
    | max_by(length) // [] | .[] | "\(.time)\t\(.title)"'
}

export YT_X_CHECK_SERVERS=1 # see yt_x.py

# yt-dlp with the chosen cookies. The refusals are the same as in ytdl-cache.sh.
run() {
  case "$cookies" in
  auto)
    if session="$(_yt_x_vpn_session)"; then
      cookies="$session"
      run "$@" && return
      [ -n "$session" ] && grep -qi 'not a bot' "$err" && echo "$YT_X_VPN_REFUSED" | tee -a "$err" >&2
      return 1
    fi
    if [ -n "$YT_X_YTDL_BROWSER" ] && grep -qxF -- "$url" "$YT_X_RESTRICTED" 2>/dev/null; then
      cookies="$YT_X_YTDL_BROWSER"
      run "$@"
      return
    fi
    yt-dlp "$@" 2>"$err" && return
    if [ -n "$YT_X_YTDL_BROWSER" ] && grep -qiE 'confirm your age|age-restricted|inappropriate|private video|members-only|join this channel|not a bot' "$err"; then
      cookies="$YT_X_YTDL_BROWSER"
      run "$@"
      return
    fi
    ;;
  "") yt-dlp "$@" 2>"$err" && return ;;
  *) yt-dlp --cookies-from-browser "$cookies" "$@" 2>"$err" && return ;;
  esac
  cat "$err" >&2
  return 1
}

get() {
  quality="$1" cookies="$2" url="$3"
  shift 3
  kind=audio suffix=
  case "$quality" in
  v*)
    kind=video suffix=" [${quality#v}p]"
    set -- "$@" -f 'bv*+ba/b' -S "res:${quality#v},vcodec:h264,acodec:m4a" --merge-output-format mp4
    ;;
  f*)
    suffix=' [%(abr).0fk]'
    set -- "$@" -f "${quality#f}/ba/b" --extract-audio --audio-format best
    ;;
  audio) set -- "$@" -f 'ba/b' --extract-audio --audio-format best ;;
  mp3) set -- "$@" -f 'ba/b' --extract-audio --audio-format mp3 --audio-quality 0 --embed-thumbnail --convert-thumbnails jpg ;;
  *) return 2 ;;
  esac
  case " $* " in
  *" --output "*) ;; # playlists: yt-x chooses the folder
  *) set -- "$@" --no-playlist --output "$YT_X_DOWNLOAD_DIR/$kind/individual/%(channel)s/%(title)s$suffix.%(ext)s" ;;
  esac
  set -- "$@" --embed-metadata --no-quiet --progress --print 'after_move:Saved: %(filepath)s' -- "$url"
  run "$@" && return
  # YouTube sometimes refuses a stream for no reason: a new address fixes it.
  grep -q 'HTTP Error 403' "$err" && run "$@"
}

case "$1" in
list) list ;;
formats)
  cookies="$2" url="$3"
  # A refused attempt prints "null" before the good answer.
  json="$(run -J --no-playlist -- "$url" | jq -c 'values')"
  [ -n "$json" ] || exit 1
  printf '%s' "$json" | list
  ;;
comments)
  cookies="$2" url="$3"
  json="$(run -J --no-playlist --write-comments --ignore-no-formats-error \
    --extractor-args 'youtube:comment_sort=top;max_comments=10,10,0,0;player_client=web;player_skip=js,configs;skip=hls,dash' -- "$url" | jq -c 'values')"
  [ -n "$json" ] || exit 1
  printf '%s' "$json" | timestamps
  ;;
get)
  shift
  get "$@"
  ;;
background)
  status="$2"
  shift 2
  say() { { printf '%s\n' "$1" >"$status"; } 2>/dev/null; } # yt-x may be gone already
  say "starting"
  {
    get "$@" --newline --progress-template 'download:progress %(progress._percent_str)s' 2>/dev/null
    printf 'exit %s\n' "$?"
  } | {
    saved=
    while IFS= read -r line; do
      case "$line" in
      "progress "*) say "$(printf '%s' "${line#progress }" | tr -d ' ')" ;;
      "Saved: "*) saved="${line#Saved: }" ;;
      "exit 0")
        say "done $saved"
        notify-send -a yt-x "Download finished" "${saved##*/}" 2>/dev/null
        ;;
      "exit "*)
        reason="$(grep '^ERROR' "$err" | tail -n 1 | cut -c1-200)"
        say "failed ${reason:-unknown error}"
        notify-send -a yt-x "Download failed" "$reason" 2>/dev/null
        ;;
      esac
    done
  }
  ;;
esac
