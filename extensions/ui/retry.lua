-- YouTube's servers sometimes refuse a video just after accepting it, so looking before
-- (ytdl-cache.sh) is not enough: if mpv could not open the video, or only opened the
-- picture or the sound, uses another server and tries again.
local helper = mp.get_opt("prefetch-helper")
local MAX = 3
-- mpv 0.42 and later insist for half a minute; older ones do not have these.
mp.set_property("curl-connect-timeout", "8")
mp.set_property("curl-max-retries", "1")
local url, start, tries, failed = nil, nil, 0, false

mp.add_hook("on_load", 30, function() -- after those of tabs.lua and quality.lua
  local path = mp.get_property("path", "")
  if path ~= url then url, tries, start = path, 0, nil end
  if start then
    mp.set_property("file-local-options/start", start)
  else
    start = mp.get_property("start")
  end
end)

-- Tells ytdl-cache.sh not to use that server again. Not if yt-dlp was what failed.
local function another_server()
  if not helper or tries >= MAX or not url or not url:find("^https?://[%w.]*youtu") then return false end
  tries = tries + 1
  local result = mp.command_native({
    name = "subprocess", args = { helper, "--failed", url }, playback_only = false, capture_stdout = true, capture_stderr = true,
  })
  if not result or result.status ~= 0 then return false end
  mp.msg.warn("That video server failed. Trying another...")
  mp.osd_message("Trying another video server...", 5)
  return true
end

mp.register_event("end-file", function(event) failed = event.reason == "error" end)
mp.add_hook("on_after_end_file", 40, function()
  if failed and another_server() then mp.commandv("playlist-play-index", "current") end
  failed = false
end)

local function lost(kind, option)
  if mp.get_property("options/" .. option) == "no" or mp.get_property_native("current-tracks/" .. kind) then return false end
  for _, track in ipairs(mp.get_property_native("track-list") or {}) do
    if track.type == kind and not track.albumart and not track.image then return true end
  end
  return false
end

mp.register_event("file-loaded", function()
  if (lost("video", "vid") or lost("audio", "aid")) and another_server() then
    mp.commandv("playlist-play-index", "current")
  else
    start = nil -- it plays: a later reload (F4) chooses its own place
  end
end)
