-- Skips sponsors, self-promotion, "subscribe" reminders and intros, with the times
-- collected by SponsorBlock (https://sponsor.ajay.app, CC BY-NC-SA 4.0). Only the
-- first 4 characters of the hash of the video's id are sent: the server cannot
-- tell which video it is.
-- b: just after a skip, goes back and plays that part. Otherwise, on or off.
local utils = require("mp.utils")
local NAMES = { sponsor = "sponsor", selfpromo = "self-promotion", interaction = "reminder", intro = "intro" }
local QUERY = [[
hash="$(printf '%s' "$1" | sha256sum | cut -c1-4)"
exec curl -sfG --max-time 10 --data-urlencode 'categories=["sponsor","selfpromo","interaction","intro"]' \
  "https://sponsor.ajay.app/api/skipSegments/$hash"]]

local on, parts, skipped, skipped_at = true, {}, nil, 0

local function check()
  local pos = mp.get_property_number("time-pos")
  if not on or not pos then return end
  for _, part in ipairs(parts) do
    if not part.keep and pos >= part.from and pos < part.to - 0.5 then
      local length = mp.get_property_number("duration", part.to)
      mp.commandv("seek", math.min(part.to, length), "absolute+exact")
      skipped, skipped_at = part, mp.get_time()
      mp.osd_message("Skipped: " .. NAMES[part.kind] .. "   (b: go back)", 4)
      return
    end
  end
end
local timer = mp.add_periodic_timer(0.2, check, true)

mp.register_event("file-loaded", function()
  parts, skipped = {}, nil
  timer:kill()
  local url = mp.get_property("path", "")
  local id = url:match("youtu.*[?&]v=([%w_-]+)")
  if not id then return end
  mp.command_native_async({
    name = "subprocess", playback_only = false, capture_stdout = true, args = { "sh", "-c", QUERY, "sh", id },
  }, function(_, result)
    if mp.get_property("path") ~= url then return end
    for _, video in ipairs(result and utils.parse_json(result.stdout or "") or {}) do
      for _, s in ipairs(video.videoID == id and video.segments or {}) do
        if s.actionType == "skip" and NAMES[s.category] then
          parts[#parts + 1] = { from = s.segment[1], to = s.segment[2], kind = s.category }
        end
      end
    end
    if #parts > 0 then timer:resume() end
  end)
end)

mp.add_key_binding("b", "sponsor", function()
  if skipped and mp.get_time() - skipped_at < 10 then
    skipped.keep = true
    mp.commandv("seek", skipped.from, "absolute+exact")
    skipped = nil
  else
    on = not on
    mp.osd_message("Skip sponsors: " .. (on and "on" or "off"), 2)
  end
end)
