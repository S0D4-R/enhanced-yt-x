-- s: YouTube's subtitles (automatic ones too).   y: lyrics, from https://lrclib.net
-- With a window they are normal subtitles; in the terminal nowplaying.lua shows them.
-- The choice stays for the rest of the queue.
local input = require("mp.input")
local utils = require("mp.utils")
local work = mp.get_opt("download-work")
local mine = (os.getenv("LANG") or ""):match("^%l%l") or "en"

local wanted -- { lyrics = true } or { lang =, auto = }
local track, files = nil, 0

local function notice(text) mp.add_timeout(0.2, function() mp.osd_message(text, 3) end) end

local function fetch(args, callback)
  local url = mp.get_property("path")
  local command = { "curl", "-sfLG", "--compressed", "--max-time", "20", "-A", "yt-x" }
  for _, arg in ipairs(args) do command[#command + 1] = arg end
  mp.command_native_async({
    name = "subprocess", playback_only = false, capture_stdout = true, args = command,
  }, function(_, result)
    if mp.get_property("path") ~= url then return end -- another video by now
    callback(result and result.status == 0 and utils.parse_json(result.stdout) or nil)
  end)
end

local function info()
  local raw = mp.get_property_native("user-data/mpv/ytdl/json-subprocess-result")
  return raw and raw.stdout and utils.parse_json(raw.stdout) or {}
end

local function clear()
  mp.set_property_native("user-data/yt-x/cues", {})
  if track then mp.commandv("sub-remove", track) end
  track = nil
end

local function stamp(s)
  local ms = math.floor(s * 1000 + 0.5)
  return string.format("%02d:%02d:%02d,%03d", ms / 3600000, ms / 60000 % 60, ms / 1000 % 60, ms % 1000)
end

-- cues: { from, to, text }, in order
local function show(cues, title)
  clear()
  for i, cue in ipairs(cues) do
    if cues[i + 1] then cue.to = math.min(cue.to or math.huge, cues[i + 1].from) end
    cue.to = cue.to or cue.from + 10
  end
  if mp.get_property("vid") == "no" then -- the window may not be open yet
    mp.set_property_native("user-data/yt-x/cues", cues)
    return
  end
  files = files + 1
  local path = string.format("%s/captions.%d.%d.srt", work, utils.getpid(), files)
  local f = io.open(path, "w")
  if not f then return notice("Could not show them") end
  for i, cue in ipairs(cues) do
    if cue.text ~= "" and cue.to > cue.from then
      f:write(i, "\n", stamp(cue.from), " --> ", stamp(cue.to), "\n", cue.text, "\n\n")
    end
  end
  f:close()
  if mp.commandv("sub-add", path, "select", title) then track = mp.get_property_number("sid") end
  mp.set_property_native("sub-visibility", true)
end

-- Subtitles ---------------------------------------------------------------------

local function json3(formats)
  for _, format in ipairs(formats or {}) do
    if format.ext == "json3" then return format.url end
  end
end

local function load_subtitles(quiet)
  local data = info()
  local url = json3((data[wanted.auto and "automatic_captions" or "subtitles"] or {})[wanted.lang])
  if not url then return quiet or notice("No subtitles in that language") end
  fetch({ url }, function(result)
    if not result then return notice("YouTube did not give the subtitles, try again later") end
    local cues = {}
    for _, event in ipairs(result.events or {}) do
      local text = ""
      for _, seg in ipairs(event.segs or {}) do text = text .. (seg.utf8 or "") end
      text = text:gsub("\n%s*\n", "\n"):gsub("^%s+", ""):gsub("%s+$", "")
      if text ~= "" then
        local from = event.tStartMs / 1000
        cues[#cues + 1] = { from = from, to = from + (event.dDurationMs or 5000) / 1000, text = text }
      end
    end
    show(cues, "YouTube " .. wanted.lang)
  end)
end

mp.add_key_binding("s", "subtitles", function()
  local data = info()
  local list = {}
  for kind, auto in pairs({ subtitles = false, automatic_captions = true }) do
    for lang, formats in pairs(data[kind] or {}) do
      if json3(formats) then
        local original = auto and lang:find("-orig$")
        local name = (formats[1].name or lang) .. "  [" .. lang .. "]" .. (auto and "  automatic" or "")
        -- Written by people, the original automatic one, the user's language, the rest.
        local order = not auto and 1 or original and 2 or lang == mine and 3 or lang == "en" and 4 or 5
        list[#list + 1] = { lang = lang, auto = auto, name = name, order = order }
      end
    end
  end
  if #list == 0 then return notice("This video has no subtitles") end
  table.sort(list, function(a, b)
    if a.order ~= b.order then return a.order < b.order end
    return a.name < b.name
  end)
  local items, current = { "Off" }, 1
  for i, entry in ipairs(list) do
    items[i + 1] = entry.name
    if wanted and wanted.lang == entry.lang and wanted.auto == entry.auto then current = i + 1 end
  end
  mp.set_property_native("user-data/yt-x/menu", true) -- hides the "now playing" screen
  input.select({
    prompt = "Subtitles:",
    items = items,
    default_item = current,
    submit = function(i)
      wanted = list[i - 1]
      if wanted then load_subtitles() else clear() end
    end,
    closed = function() mp.set_property_native("user-data/yt-x/menu", false) end,
  })
end)

-- Lyrics ------------------------------------------------------------------------

local NOISE = { "official", "oficial", "video", "audio", "lyric", "letra", "remaster", "visuali", "hd", "4k" }

-- "Artist - Song (Official Video) [4K]" -> "Artist - Song"
local function clean(title)
  local function drop(part)
    for _, word in ipairs(NOISE) do
      if part:lower():find(word, 1, true) then return "" end
    end
  end
  return (title:gsub("%s*|.*$", ""):gsub("%b()", drop):gsub("%b[]", drop):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

local function parse_lrc(text)
  local cues = {}
  for line in text:gmatch("[^\r\n]+") do
    local m, s, words = line:match("^%[(%d+):([%d.]+)%]%s*(.-)%s*$")
    if m then cues[#cues + 1] = { from = m * 60 + s, text = words } end
  end
  return cues
end

local function load_lyrics()
  local data = info()
  local title = clean(data.track or data.title or mp.get_property("media-title", ""))
  local artist = data.artist or (data.artists or {})[1]
  if not artist and not title:find(" [-–] ") then
    artist = (data.channel or data.uploader or ""):gsub(" %- Topic$", ""):gsub("VEVO$", "")
  end
  local length = mp.get_property_number("duration", 0)
  fetch({ "--data-urlencode", "q=" .. title .. (artist and " " .. artist or ""), "https://lrclib.net/api/search" }, function(result)
    if not result then return notice("Could not look for the lyrics") end
    local best, off
    for _, song in ipairs(result) do
      local diff = math.abs((song.duration or 0) - length)
      if song.syncedLyrics and (not best or diff < off) then best, off = song, diff end
    end
    if not best then return notice("No lyrics found") end
    show(parse_lrc(best.syncedLyrics), "Lyrics")
    notice("Lyrics: " .. best.artistName .. " - " .. best.trackName
      .. (off > 4 and "   (another version: they may be out of step)" or ""))
  end)
end

mp.add_key_binding("y", "lyrics", function()
  if wanted and wanted.lyrics then
    wanted = nil
    clear()
    return notice("Lyrics: off")
  end
  wanted = { lyrics = true }
  mp.osd_message("Looking for the lyrics...", 20)
  load_lyrics()
end)

mp.register_event("end-file", function()
  track = nil -- mpv removes it
  mp.set_property_native("user-data/yt-x/cues", {})
end)
mp.register_event("file-loaded", function()
  if not wanted or not mp.get_property("path", ""):find("^https?://") then return end
  if wanted.lyrics then load_lyrics() else load_subtitles(true) end
end)
