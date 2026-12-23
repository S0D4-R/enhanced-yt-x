-- "Now playing" screen for audio in the terminal, with bars that follow the music.
-- "v" hides or shows it. The analysis runs on copies of the sound: what you hear
-- is untouched.
local FPS = 20
local BANDS = 22
local LATENCY = 3 -- frames; the analysis runs slightly ahead of the speakers
local RANGE = 40 -- dB between an empty and a full bar

local CH = { "FC", "LFE", "BL", "BR", "FLC", "FRC", "BC", "SL", "SR", "TC", "TFL",
  "TFC", "TFR", "TBL", "TBC", "TBR", "LFE2", "TSL", "TSR", "BFC", "BFL", "BFR" }
local BLOCKS = { "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█" }

local function rgb(r, g, b) return string.format("\27[38;2;%d;%d;%dm", r, g, b) end
-- Colours of the theme (theme.ui). The names are those of the default ones.
local theme = {}
for r, g, b in (os.getenv("YT_X_COLORS") or "252;238;10 0;240;255 255;42;109 111;106;148"):gmatch("(%d+);(%d+);(%d+)") do
  theme[#theme + 1] = { tonumber(r), tonumber(g), tonumber(b) }
end
local YELLOW, CYAN, PINK, DIM = rgb(unpack(theme[1])), rgb(unpack(theme[2])), rgb(unpack(theme[3])), rgb(unpack(theme[4]))

local function blend(from, to, mix)
  return rgb(from[1] + (to[1] - from[1]) * mix, from[2] + (to[2] - from[2]) * mix, from[3] + (to[3] - from[3]) * mix)
end
local BOLD, RESET = "\27[1m", "\27[0m"

-- Channels 1-2 carry the music; each of the other 22 holds one frequency band.
local function graph()
  local pan, filters = "pan=22.2|c0=c0|c1=c1", ""
  for i, name in ipairs(CH) do
    pan = pan .. "|c" .. (i + 1) .. "=0.5*c0+0.5*c1"
    local freq = 45 * (14000 / 45) ^ ((i - 1) / (BANDS - 1))
    filters = filters .. string.format(",bandpass=f=%.0f:width_type=o:w=0.45:c=%s", freq, name)
  end
  return "@viz:lavfi=[aformat=channel_layouts=stereo," .. pan .. filters
    .. ",astats=metadata=1:reset=1:measure_perchannel=Peak_level:measure_overall=none"
    .. ",pan=stereo|c0=c0|c1=c1]:o=[threads=1]"
end

local level, peak, queue, reference = {}, {}, {}, -30
for i = 1, BANDS do level[i], peak[i] = 0, 0 end

local function analyse()
  local data = not mp.get_property_native("pause") and mp.get_property_native("af-metadata/viz") or {}
  local now, loudest = {}, -90
  for i = 1, BANDS do
    local db = tonumber(data["lavfi.astats." .. (i + 2) .. ".Peak_level"]) or -90
    if db ~= db or db < -90 then db = -90 end
    db = db + i * 0.9 -- high notes carry less energy
    now[i] = db
    loudest = math.max(loudest, db)
  end
  reference = math.max(loudest, reference - 0.08, -55)
  queue[#queue + 1] = now
  if #queue <= LATENCY then return end
  now = table.remove(queue, 1)
  for i = 1, BANDS do
    local target = math.max(0, math.min(1, (now[i] - reference + RANGE) / RANGE))
    level[i] = target > level[i] and level[i] + (target - level[i]) * 0.7 or math.max(target, level[i] - 0.06)
    peak[i] = math.max(level[i], peak[i] - 0.015)
  end
end

local function clock(seconds)
  seconds = math.floor(seconds or 0)
  if seconds >= 3600 then
    return string.format("%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
  end
  return string.format("%02d:%02d", seconds / 60, seconds % 60)
end

-- Cuts text to a number of characters (not bytes).
local function cut(text, max)
  text = (text or ""):gsub("%c", " ")
  local out, count = {}, 0
  for char in text:gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    count = count + (#char >= 3 and 2 or 1) -- wide characters (Japanese, emoji)
    if count > max - 1 then out[#out + 1] = "…" count = max break end
    out[#out + 1] = char
  end
  return table.concat(out), count
end

local function clear_screen()
  local tty = io.open("/dev/tty", "w")
  if not tty then return end
  if os.getenv("KITTY_WINDOW_ID") then tty:write("\27_Ga=d\27\\") end -- pictures
  tty:write("\27[2J\27[H")
  tty:close()
end

-- Three recommendations near the end of a video, see recommend.lua.
local placed = "" -- what the pictures on the screen belong to

local function up_next(line, out, margin, inner, picture_rows, cards)
  local width = math.floor((inner - 4) / 3)
  line("")
  line(PINK .. "░▒▓ " .. YELLOW .. BOLD .. "UP NEXT" .. RESET .. DIM .. "  1, 2 or 3 to choose · r see them all")
  local top = #out
  for _ = 1, picture_rows do line("") end
  local titles, channels = {}, {}
  for i, card in ipairs(cards) do
    local title, used = cut(i .. "  " .. card.title, width)
    titles[i] = title .. (" "):rep(width - used)
    local channel, taken = cut(card.channel, width)
    channels[i] = channel .. (" "):rep(width - taken)
  end
  line(BOLD .. YELLOW .. table.concat(titles, "  "))
  line(CYAN .. table.concat(channels, "  "))

  local now = table.concat({ cards[1].picture, top, margin, width }, "|")
  if now == placed then return end
  placed = now
  clear_screen()
  if picture_rows == 0 or not os.getenv("KITTY_WINDOW_ID") then return end
  mp.add_timeout(0.15, function() -- once the text is in place
    for i, card in ipairs(cards) do
      mp.command_native_async({
        name = "subprocess", playback_only = false,
        args = { "sh", "-c", 'kitten icat --stdin=no --transfer-mode=file --align=left --place="$1" "$2" >/dev/tty', "sh",
          string.format("%dx%d@%dx%d", width, picture_rows, margin + (i - 1) * (width + 2), top), card.picture },
      }, function() end)
    end
  end)
end

local function render()
  local columns = mp.get_property_number("term-size/w", 80)
  local width = math.min(columns - 2, 180)
  local height = mp.get_property_number("term-size/h", 24)
  local cards = mp.get_property_native("user-data/yt-x/up-next") or {}
  local picture_rows, extra = 0, 0
  if #cards > 0 then
    picture_rows = math.max(0, math.min(math.floor(width / 3 / 4), height - 22))
    if picture_rows < 4 then picture_rows = 0 end
    extra = picture_rows + 4
  end
  local cues = mp.get_property_native("user-data/yt-x/cues") or {} -- see captions.lua
  if #cues > 0 then extra = extra + 4 end
  local rows = math.max(2, math.min(height - 12 - extra, 24))
  local gap = width < BANDS * 2 and 0 or 1 -- narrow terminals: no space between bars
  local bar = math.max(1, math.floor(width / BANDS) - gap)
  local inner = BANDS * (bar + gap) - gap
  local margin = (" "):rep(math.max(1, math.floor((columns - inner) / 2)))
  local out = { "" }
  local function line(text) out[#out + 1] = margin .. text .. RESET end

  local count = mp.get_property_number("playlist-count", 1)
  local head = YELLOW .. BOLD .. "NOW PLAYING " .. RESET .. CYAN
  if gap > 0 then head = PINK .. "░▒▓ " .. YELLOW .. BOLD .. "NOW PLAYING" .. RESET .. PINK .. " ▓▒░ " .. CYAN end
  if count > 1 then head = head .. string.format("%02d/%02d ", mp.get_property_number("playlist-pos-1", 1), count) end
  if mp.get_property("loop-file") ~= "no" then head = head .. YELLOW .. "↻ 1 " end
  if mp.get_property("loop-playlist") ~= "no" then head = head .. YELLOW .. "↻ ∞ " end
  if mp.get_property_native("ab-loop-a") ~= "no" and mp.get_property_native("ab-loop-a") then head = head .. YELLOW .. "A-B " end
  if mp.get_property_native("pause") then head = head .. PINK .. "PAUSED " end
  if mp.get_opt("history-file") == nil then head = head .. DIM .. "INCOGNITO" end
  line(head)
  line(BOLD .. YELLOW .. cut(mp.get_property("media-title"), inner))
  line(CYAN .. cut(mp.get_property("metadata/by-key/Artist") or mp.get_property("metadata/by-key/Uploader")
    or mp.get_property("metadata/by-key/Channel") or "", inner))

  for row = rows, 1, -1 do
    local mix = rows > 1 and (row - 1) / (rows - 1) or 0
    local cells = { mix < 0.5 and blend(theme[2], theme[1], mix * 2) or blend(theme[1], theme[3], mix * 2 - 1) }
    for i = 1, BANDS do
      local fill = math.floor((level[i] * rows - (row - 1)) * 8 + 0.5)
      local char = fill >= 8 and "█" or fill >= 1 and BLOCKS[fill]
        or (math.ceil(peak[i] * rows) == row and peak[i] > 0.02) and "▁" or row == 1 and "▁" or " "
      cells[#cells + 1] = char:rep(bar)
    end
    line(table.remove(cells, 1) .. table.concat(cells, (" "):rep(gap)))
  end

  local pos, total = mp.get_property_number("time-pos", 0), mp.get_property_number("duration", 0)
  local left, right = clock(pos), total > 0 and clock(total) or "LIVE"
  local track = math.max(5, inner - #left - #right - 2)
  local done = total > 0 and math.floor(math.min(1, pos / total) * (track - 1)) or track - 1
  line(YELLOW .. left .. " " .. PINK .. ("━"):rep(done) .. YELLOW .. "◆" .. DIM .. ("─"):rep(track - 1 - done)
    .. " " .. CYAN .. right)
  local downloads = mp.get_property_native("user-data/yt-x/download") or "" -- see download.lua
  local sleep = mp.get_property_native("user-data/yt-x/sleep") or "" -- see keys.lua
  local rate = mp.get_property_number("current-tracks/audio/hls-bitrate", 0)
  line(DIM .. string.format("VOL %d%%", mp.get_property_number("volume", 100)) .. "  ·  "
    .. (mp.get_property("audio-codec-name") or "") .. (rate > 0 and string.format(" %d kbps", rate / 1000) or "")
    .. (downloads ~= "" and "  ·  " .. PINK .. "DOWNLOADING " .. downloads or "")
    .. (sleep ~= "" and "  ·  " .. CYAN .. "SLEEP " .. sleep or ""))
  line(DIM .. cut("space pause · n go to minute · c chapters · j playlist · y lyrics · s subtitles", inner + 1))
  line(DIM .. cut("? all keys · a add to queue · Q my queue · p to YouTube playlist · h like · w watched · q quit", inner + 1))
  if #cues > 0 then
    local current = 0
    for i, cue in ipairs(cues) do
      if cue.from > pos then break end
      current = i
    end
    line("")
    for i = current - 1, current + 1 do
      local text, used = cut(cues[i] and cues[i].text or "", inner)
      line((i == current and BOLD .. YELLOW or DIM) .. text .. (" "):rep(inner - used)) -- over the previous one
    end
  end
  if #cards > 0 then
    up_next(line, out, #margin, inner, picture_rows, cards)
  elseif placed ~= "" then
    placed = ""
    clear_screen()
  end
  mp.set_property("term-status-msg", "$>" .. table.concat(out, "\n"))
end

local enabled, timer = false, nil

local function audio_only()
  return not mp.get_property_native("vo-configured") and mp.get_property("vid") == "no"
end

local plain_status = mp.get_property("term-status-msg")
local menu_open = false


local function tick()
  local open = mp.get_property_native("user-data/yt-x/menu") or false
  if open ~= menu_open then
    menu_open = open
    if open then
      -- Same text as in keys.lua: leaves room for the playlist heading.
      if placed ~= "" then placed = "" clear_screen() end
      mp.set_property("term-status-msg", plain_status .. "${?user-data/yt-x/none:\\n\\n}")
    else
      clear_screen()
    end
  end
  if open then return end
  analyse()
  render()
end

local function start()
  if enabled or not audio_only() then return end
  enabled = true
  mp.commandv("af", "add", graph())
  timer = mp.add_periodic_timer(1 / FPS, tick)
end

local function stop()
  if not enabled then return end
  enabled = false
  timer:kill()
  mp.commandv("af", "remove", "@viz")
  mp.set_property("term-status-msg", plain_status)
  clear_screen()
end

local wanted = true
mp.register_event("file-loaded", function()
  if not wanted then return end
  if not enabled then clear_screen() end
  start()
end)
mp.add_key_binding("v", "nowplaying", function()
  wanted = not enabled
  if enabled then stop() else start() end
end)
