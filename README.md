# enhanced-yt-x

YouTube in the terminal: a set of extensions that make [yt-x](https://github.com/Benexl/yt-x) do more. Best in [kitty](https://sw.kovidgoyal.net/kitty/), and it works in any terminal. yt-x itself is not modified.

**Free to use, change and share. Not for sale**: see [Licence](#licence).

## What it adds

- **Search** with videos, playlists, mixes and channels together, `✓` / `◐` on what you have seen, and `[Members only]` on what a channel keeps for those who pay it. Paste a YouTube link to open its menu.
- **Channels** open with their sections (Home, Videos, Shorts, Live, Playlists, Search...) in a bar, inside the same tab. `←` / `→`, `Tab` or a click change of section; `Esc` leaves the channel.
- **The menu of a video** shows its thumbnail and details, like the lists.
- **Audio in the terminal** with bars that follow the music, lyrics and subtitles.
- **Playlists** that go on by themselves, with the next tracks prepared in advance.
- **Queue** of your own. Adding from one tab reaches the one that is playing. `Ctrl+Q`, or a click on `MY QUEUE`, opens it from any menu.
- **Recommended** and **Mixes**, with pictures, in the menus and while playing.
- **Tabs** in any terminal, reopened where they were after closing yt-x.
- **Sponsors skipped** with [SponsorBlock](https://sponsor.ajay.app).
- **Downloads** choosing quality, in the background.
- **Account** found by itself in your browsers (Firefox, Zen, LibreWolf, Chrome, Chromium, Brave, Edge... with their profiles and containers), or none. **Incognito** uses no account and keeps no history.
- **VPN account**: when a VPN is on (WireGuard, OpenVPN...), plays with another session. It asks the first time.
- **CRT filter** (`yt-x-crt`, or F2). With it the thumbnails are slightly curved, as in an old TV (`BEND_X` and `BEND_Y` in `thumb.sh`).
- **Thumbnails** that follow the size of the terminal, and go above the list in a narrow one.

## Install

```sh
git clone https://github.com/S0D4-R/enhanced-yt-x.git
cd enhanced-yt-x
./install.sh
```

The installer looks for what is missing and installs it:

- **With your package manager** (`pacman`, `apt`, `dnf` or `zypper`; it shows the command and asks): mpv, jq, curl, Python 3 (with secretstorage, to read the sessions of Chrome and its relatives), ffmpeg, fzf, tmux, chafa, wl-clipboard or xclip, fontconfig and kitty.
- **From their official GitHub releases, checking the checksum**, into `~/.local/bin`, only if your system lacks them or has a version that is too old: yt-x, yt-dlp, deno, fzf, the icon font (`~/.local/share/fonts`) and kitty (`~/.local/kitty.app`, about 50 MB; Debian's has no CRT filter).

Then it copies the extensions to `~/.config/yt-x` and adds its settings at the end of `~/.config/yt-x/config` (see `config.example`). It adds `~/.local/bin` to the `PATH` in `~/.bashrc` or `~/.zshrc` if it is missing, uses a lighter CRT filter if there is no graphics card, and tells you which YouTube sessions it found. Run it without `sudo`. Every settings file it changes is backed up as `*.bak-<date>`. `./install.sh --yes` does not ask; `./install.sh --no-deps` only copies the files.

| | |
|---|---|
| **Tested on** | Arch Linux, Debian 13 and Fedora 45. `zypper` (openSUSE) is not tested |
| **mpv** | 0.39 or newer. Ubuntu 24.04 has an older one, so the installer stops there |
| **Terminals** | Tried on Debian 13: kitty, Konsole, GNOME Terminal, Xfce Terminal, MATE Terminal, Alacritty and xterm. In those that cannot open tabs by themselves, yt-x runs inside its own tmux (`YT_X_TMUX=0` in the config file: never) |
| **CRT filter** | Only kitty 0.51 or newer can do it. From another terminal, `yt-x-crt` opens a kitty window. Without a graphics card it uses a lot of processor |
| **Pictures** | kitty, or any terminal that [chafa](https://hpjansson.org/chafa/) supports, such as Konsole |
| **Icons** | The installer adds the symbols of [Nerd Fonts](https://www.nerdfonts.com) if you have none |

To update: `git pull && ./install.sh`. If videos stop working, update yt-dlp first (`yt-dlp -U`, or your package manager).

To uninstall: delete the block between `# >>> enhanced-yt-x` and `# <<< enhanced-yt-x` in `~/.config/yt-x/config`, the folder `~/.config/yt-x/extensions/ui`, the lines `include yt-x-tabs.conf` and `include yt-x-crt.conf` in `~/.config/kitty/kitty.conf`, and `~/.local/share/konsole/yt-x.profile`.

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

## Tabs

| Key | |
|---|---|
| `Ctrl+T` | new tab |
| `Ctrl+W` | close it, even while typing a search |
| `Ctrl+R` | reopen the last one closed, where it was (kitty: also `Ctrl+Shift+T`) |
| `Ctrl+X` | incognito tab (kitty: also `Ctrl+Shift+N`) |
| `F2` | CRT filter (kitty) |

To change tab, the keys of your terminal: `Ctrl+Shift+←` `→` in kitty, `Shift+←` `→` in Konsole, `Ctrl+PgUp` `PgDn` in the others.

## If it does not find your account

It looks each time yt-x is opened until there is one. If there is only one session it is used, and if there are several it asks once. `Account` in the main menu looks again. Check that you are signed in at youtube.com in that browser, not in a private window.

## Privacy

- The browser session is read by yt-dlp when needed. Only the browser's name and profile folder are stored, in `~/.config/yt-x/my/`, never the cookies: they are copied to a temporary folder only while they are read. Results fetched with the session are cached only while yt-x is open.
- **SponsorBlock** gets the first 4 characters of the hash of each video's id (`b` turns skipping off, not the request; remove `sponsor.lua` from `playback.ui` for that).
- **Lyrics** (`y`) send the title and artist to [LRCLIB](https://lrclib.net).
- **Add to YouTube history** is off by default. When on, what you watch past 80 % is marked as watched in your account.
- **`p`**, **`h`** and **`w`** change your account: playlist, like and history.
- Videos are opened without the session, unless YouTube refuses: age-restricted or private ones, or everything when it takes the connection for a bot, as with many VPNs. With a VPN on, playback and downloads use the session chosen in `VPN account` instead; the menus and the keys that change your account keep using the main one.
- Opening the menu of a video already asks YouTube for it, as if you were going to play it, so that it starts sooner. It is not added to any history.
- Using your account with yt-dlp has some risk of YouTube limiting it.
- Do not publish `~/.config/yt-x/my/`: it has your history.

## Licence

You can use this program, change it and share it for free. **You cannot sell it**, nor sell a product or service whose value comes mostly from it.

- The code is under the MIT licence with the [Commons Clause](https://commonsclause.com), which is what forbids selling. Keep the [LICENSE](LICENSE) file in your copies. Because of that condition it is "source-available", not "open source" as the OSI defines it.
- Parts adapted from yt-x are MIT, (c) 2024 Benedict Xavier: [licenses/yt-x-MIT.txt](licenses/yt-x-MIT.txt).
- The CRT shader is based on kitty's and is CC BY-NC-SA 3.0 (no commercial use).
- The programs the installer downloads have their own licences. SponsorBlock data is CC BY-NC-SA 4.0.

It comes with no warranty. It is not affiliated with YouTube, Google, yt-x or kitty. Follow YouTube's terms and the copyright laws of your country, above all when downloading.
