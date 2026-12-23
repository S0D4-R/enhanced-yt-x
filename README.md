# enhanced-yt-x

YouTube in the terminal: a set of extensions that make [yt-x](https://github.com/Benexl/yt-x) do more. Made for [kitty](https://sw.kovidgoyal.net/kitty/). yt-x itself is not modified.

**Free to use, change and share. Not for sale**: see [Licence](#licence).

## What it adds

- **Search** with videos, playlists, mixes and channels together, and `✓` / `◐` on what you have seen. Paste a YouTube link to open its menu.
- **The menu of a video** shows its thumbnail and details, like the lists.
- **Audio in the terminal** with bars that follow the music, lyrics and subtitles.
- **Playlists** that go on by themselves, with the next tracks prepared in advance.
- **Queue** of your own. Adding from one tab reaches the one that is playing. `Ctrl+Q`, or a click on `MY QUEUE`, opens it from any menu.
- **Recommended** and **Mixes**, with pictures, in the menus and while playing.
- **Tabs** in kitty, reopened where they were after closing yt-x.
- **Sponsors skipped** with [SponsorBlock](https://sponsor.ajay.app).
- **Downloads** choosing quality, in the background.
- **Account** taken from a browser session, or none. **Incognito** uses no account and keeps no history.
- **VPN account**: when a VPN is on (WireGuard, OpenVPN...), plays with another session. It asks the first time.
- **CRT filter** (`yt-x-crt`, or F2).

## Install

```sh
git clone https://github.com/S0D4-R/enhanced-yt-x.git
cd enhanced-yt-x
./install.sh
```

The installer looks for what is missing and installs it:

- **With your package manager** (`pacman`, `apt`, `dnf` or `zypper`; it shows the command and asks): mpv, jq, curl, Python 3, ffmpeg, fzf, kitty and chafa.
- **From their official GitHub releases, checking the checksum**, into `~/.local/bin`, only if your system lacks them or has a version that is too old: yt-x, yt-dlp, deno and fzf.

Then it copies the extensions to `~/.config/yt-x` and adds its settings at the end of `~/.config/yt-x/config` (see `config.example`). Every file it changes is backed up as `*.bak-<date>`. `./install.sh --yes` does not ask; `./install.sh --no-deps` only copies the files.

| | |
|---|---|
| **Tested on** | Arch Linux, Debian 13 and Fedora 45. `zypper` (openSUSE) is not tested |
| **mpv** | 0.39 or newer. Ubuntu 24.04 has an older one, so the installer stops there |
| **kitty** | 0.51 or newer for the tabs and the CRT filter. Without it, the rest works |
| **Pictures** | kitty, or any terminal that [chafa](https://hpjansson.org/chafa/) supports, such as Konsole |
| **Icons** | kitty has them. Other terminals need a [Nerd Font](https://www.nerdfonts.com) |

To update: `git pull && ./install.sh`. If videos stop working, update yt-dlp first (`yt-dlp -U`, or your package manager).

To uninstall: delete the block between `# >>> enhanced-yt-x` and `# <<< enhanced-yt-x` in `~/.config/yt-x/config`, the folder `~/.config/yt-x/extensions/ui`, and the line `include yt-x-crt.conf` in `~/.config/kitty/kitty.conf`.

## Keys while playing

| Key | | Key | |
|---|---|---|---|
| `space` | pause | `?` | all the keys |
| `←` `→` | 10 seconds | `↑` `↓` | volume (`Ctrl`: fine) |
| `0` | start | `n` | go to a minute |
| `c` | chapters (or those in the comments) | `j` | playlist |
| `k` | repeat | `l` | repeat a fragment |
| `F4` | quality | `d` | download |
| `s` | subtitles | `y` | lyrics |
| `r` | recommended | `z` | sleep timer |
| `a` | add to your queue | `Q` | your queue |
| `p` | add to a playlist of your YouTube account | `h` | like (again: take it back) |
| `w` | mark as watched in your account | | |
| `b` | sponsors: undo the last skip, or on / off | `v` | bars |

In kitty: `Ctrl+T` new tab, `Ctrl+W` close, `Ctrl+Shift+T` reopen, `Ctrl+Shift+N` incognito, `F2` CRT.
`Ctrl+W` closes the tab even while typing a search.

## Privacy

- The browser session is read by yt-dlp when needed. Only the browser's name and profile folder are stored, in `~/.config/yt-x/my/`, never the cookies. Results fetched with the session are cached only while yt-x is open.
- **SponsorBlock** gets the first 4 characters of the hash of each video's id (`b` turns skipping off, not the request; remove `sponsor.lua` from `playback.ui` for that).
- **Lyrics** (`y`) send the title and artist to [LRCLIB](https://lrclib.net).
- **Add to YouTube history** is off by default. When on, what you watch past 80 % is marked as watched in your account.
- **`p`**, **`h`** and **`w`** change your account: playlist, like and history.
- Videos are opened without the session, unless YouTube refuses: age-restricted or private ones, or everything when it takes the connection for a bot, as with many VPNs. With a VPN on, playback and downloads use the session chosen in `VPN account` instead; the menus and the keys that change your account keep using the main one.
- Using your account with yt-dlp has some risk of YouTube limiting it.
- Do not publish `~/.config/yt-x/my/`: it has your history.

## Licence

You can use this program, change it and share it for free. **You cannot sell it**, nor sell a product or service whose value comes mostly from it.

- The code is under the MIT licence with the [Commons Clause](https://commonsclause.com), which is what forbids selling. Keep the [LICENSE](LICENSE) file in your copies. Because of that condition it is "source-available", not "open source" as the OSI defines it.
- Parts adapted from yt-x are MIT, (c) 2024 Benedict Xavier: [licenses/yt-x-MIT.txt](licenses/yt-x-MIT.txt).
- The CRT shader is based on kitty's and is CC BY-NC-SA 3.0 (no commercial use).
- The programs the installer downloads have their own licences. SponsorBlock data is CC BY-NC-SA 4.0.

It comes with no warranty. It is not affiliated with YouTube, Google, yt-x or kitty. Follow YouTube's terms and the copyright laws of your country, above all when downloading.
