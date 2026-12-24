# Tabs of yt-x in terminals without their own (see tabs.ui). A tmux server apart:
# it neither reads nor changes yours.
set -g default-terminal "tmux-256color"
set -as terminal-features ",*:RGB:title"
set-environment -g COLORTERM truecolor
set -g escape-time 10
set -g mouse on
set -g set-clipboard on
set -g allow-passthrough on
set -g focus-events on
set -g extended-keys on
set -g set-titles on
set -g set-titles-string "#{pane_title}"
set -g destroy-unattached on # closing the terminal closes yt-x too
set -g prefix None
set -g prefix2 None
unbind -a

bind -n C-t new-window "PATH=\"$HOME/.local/bin:$PATH\" exec yt-x"
bind -n C-r new-window "PATH=\"$HOME/.local/bin:$PATH\" YT_X_TAB=last exec yt-x"
bind -n C-x new-window "PATH=\"$HOME/.local/bin:$PATH\" YT_X_INCOGNITO=1 exec yt-x"
bind -n C-S-t new-window "PATH=\"$HOME/.local/bin:$PATH\" YT_X_TAB=last exec yt-x"
bind -n C-S-n new-window "PATH=\"$HOME/.local/bin:$PATH\" YT_X_INCOGNITO=1 exec yt-x"
bind -n C-w kill-window
bind -n C-PPage previous-window
bind -n C-NPage next-window
bind -n C-S-Left previous-window
bind -n C-S-Right next-window
bind -n C-Tab next-window
bind -n C-S-Tab previous-window
bind -n MouseDown1Status select-window -t =

# The bar is only there with two tabs or more.
set -g status off
set-hook -g window-linked 'if -F "#{>:#{session_windows},1}" "set status on" "set status off"'
set-hook -g window-unlinked 'if -F "#{>:#{session_windows},1}" "set status on" "set status off"'
set -g status-position top
set -g status-style "bg=#0b0714,fg=#00f0ff"
set -g status-left ""
set -g status-right "Ctrl+PgUp / PgDn "
set -g status-right-style "fg=#6b6b8f"
set -g window-status-format " #{=30:pane_title} "
set -g window-status-current-format " #{=30:pane_title} "
set -g window-status-current-style "bg=#3b0f2f,fg=#fcee0a,bold"
