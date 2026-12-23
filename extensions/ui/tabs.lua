-- Notes what is playing and at which point, so that a closed tab can go on from
-- there (see tabs.ui). yt-x deletes the note when the player is closed normally.
local utils = require("mp.utils")
local file = mp.get_opt("tab-file")
local start = tonumber(mp.get_opt("tab-start"))
local last

local function write()
  local pos = mp.get_property_number("time-pos")
  if not pos then return end
  local json = utils.format_json({
    mode = mp.get_opt("tab-mode"),
    quality = mp.get_opt("tab-quality"),
    index = mp.get_property_number("playlist-pos"),
    title = mp.get_property("media-title"),
    pos = math.floor(pos),
  })
  if json == last then return end
  local f = io.open(file .. ".tmp", "w")
  if not f then return end
  local ok = f:write(json)
  if f:close() and ok and os.rename(file .. ".tmp", file) then last = json end
end

mp.add_periodic_timer(3, write)

mp.add_hook("on_load", 50, function()
  if not (mp.get_property("path") or ""):find("^https?://") then return end -- the list itself
  if start and start > 0 then mp.set_property("file-local-options/start", tostring(start)) end
  start = nil
end)
