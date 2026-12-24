# Settings for kitty (see yt-x-crt.conf). Loaded but off until yt-x-crt or F2 turns it on.
from kitty.constants import version

if tuple(version) >= (0, 51):
    print("custom_shaders yt-x-crt")
    print("map --when-focus-on var:yt_x=1 f2 kitten yt-x-crt-toggle.py")
