-- F4: change the YouTube quality while playing, keeping the position.
-- Lists video resolutions (when there is video) and audio qualities.
-- The choice stays for the rest of the queue.
local input = require("mp.input")
local utils = require("mp.utils")

local resume_at

-- Runs before yt-dlp is called for the reloaded item.
mp.add_hook("on_load", 5, function()
  if resume_at then
    mp.set_property("file-local-options/start", tostring(resume_at))
    resume_at = nil
  end
end)

local function available()
  local raw = mp.get_property_native("user-data/mpv/ytdl/json-subprocess-result")
  local info = raw and raw.stdout and utils.parse_json(raw.stdout)
  local seen, list = {}, {}
  for _, f in ipairs(info and info.formats or {}) do
    if f.vcodec and f.vcodec ~= "none" and f.width and f.height then
      local res = math.min(f.width, f.height) -- vertical videos too
      if res >= 144 and not seen[res] then
        seen[res] = true
        list[#list + 1] = res
      end
    end
  end
  if #list == 0 then list = { 2160, 1440, 1080, 720, 480, 360 } end
  table.sort(list, function(a, b) return a > b end)
  return list
end

local function apply(res)
  local raw = mp.get_property_native("ytdl-raw-options") or {}
  raw["format-sort"] = "res:" .. res
  mp.set_property_native("ytdl-raw-options", raw)
  if not mp.get_property_bool("demuxer-via-network") or mp.get_property_native("seekable") then
    resume_at = mp.get_property_number("time-pos")
  end
  mp.osd_message("Quality: " .. res .. "p", 3)
  mp.commandv("playlist-play-index", "current")
end

-- Audio qualities are already available as tracks: switching needs no reload.
local function audio_tracks()
  local list = {}
  for _, t in ipairs(mp.get_property_native("track-list") or {}) do
    if t.type == "audio" and (t["hls-bitrate"] or 0) > 0 then list[#list + 1] = t end
  end
  table.sort(list, function(a, b) return a["hls-bitrate"] > b["hls-bitrate"] end)
  return list
end

local wanted_audio -- { codec, bitrate }

mp.register_event("file-loaded", function()
  if not wanted_audio then return end
  local best, best_diff
  for _, t in ipairs(audio_tracks()) do
    local diff = math.abs(t["hls-bitrate"] - wanted_audio.bitrate)
    if t.codec ~= wanted_audio.codec then diff = diff + 5000 end
    if not best or diff < best_diff then best, best_diff = t, diff end
  end
  if best then mp.set_property_number("aid", best.id) end
end)

mp.add_key_binding("F4", "quality", function()
  local items, actions, current = {}, {}, 1

  local w, h = mp.get_property_number("width"), mp.get_property_number("height")
  if w and h and not mp.get_property_native("current-tracks/video/image") then
    for _, res in ipairs(available()) do
      items[#items + 1] = "Video  " .. res .. "p"
      actions[#items] = function() apply(res) end
      if res == math.min(w, h) then current = #items end
    end
  end

  for _, t in ipairs(audio_tracks()) do
    local label = string.format("Audio  %d kbps  %s", math.floor(t["hls-bitrate"] / 1000 + 0.5), t.codec)
    items[#items + 1] = label .. (t.selected and "  (current)" or "")
    actions[#items] = function()
      wanted_audio = { codec = t.codec, bitrate = t["hls-bitrate"] }
      mp.set_property_number("aid", t.id)
      mp.osd_message(label, 3)
    end
    if t.selected and not (w and h) then current = #items end
  end

  if #items == 0 then
    mp.osd_message("No other qualities available")
    return
  end
  mp.set_property_native("user-data/yt-x/menu", true) -- hides the "now playing" screen
  input.select({
    prompt = "Quality:",
    items = items,
    default_item = current,
    submit = function(i) actions[i]() end,
    closed = function() mp.set_property_native("user-data/yt-x/menu", false) end,
  })
end)
