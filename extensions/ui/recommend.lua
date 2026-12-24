-- YouTube's recommendations while playing (see recommend.py).
--   r: the whole list with pictures, in the terminal or over the video.
--   Near the end of a single video, three of them appear: 1, 2 or 3 plays it next.
local assdraw = require("mp.assdraw")
local utils = require("mp.utils")

local dir, work = mp.get_opt("download-dir"), mp.get_opt("download-work")
local pictures = work .. "/recommended"
local account = os.getenv("YT_X_YTDL_BROWSER") or ""
if account == "" then account = "-" end

local function run(args, stdin, callback)
  mp.command_native_async({
    name = "subprocess", args = args, stdin_data = stdin, playback_only = false,
    capture_stdout = true, capture_stderr = true,
  }, function(_, result) callback(result or { status = -1, stdout = "" }) end)
end

local function notice(text) mp.add_timeout(0.2, function() mp.osd_message(text, 3) end) end
local function in_window() return mp.get_property_native("vo-configured") end
local function video_id() return mp.get_property("path", ""):match("youtu.*[?&]v=([%w_-]+)") end
local function picture(item, kind) return pictures .. "/" .. item.id .. kind end
local function clock(s)
  s = math.floor(s)
  return s >= 3600 and string.format("%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) or string.format("%d:%02d", s / 60, s % 60)
end

-- Lists -----------------------------------------------------------------------

local lists, waiting = {}, {}

local function load_list(id, callback)
  if lists[id] then return callback(lists[id]) end
  if waiting[id] then
    table.insert(waiting[id], callback)
    return
  end
  waiting[id] = { callback }
  run({ "python3", "-I", dir .. "/recommend.py", "related", account, id, pictures }, nil, function(result)
    local data = result.status == 0 and utils.parse_json(result.stdout)
    local list = data and data.entries or {}
    for _, item in ipairs(list) do
      if item.availability == "subscriber_only" then item.channel = "[Members only] " .. (item.channel or "") end
    end
    if #list > 0 then lists[id] = list end
    local callbacks = waiting[id]
    waiting[id] = nil
    for _, done in ipairs(callbacks) do done(list) end
  end)
end

-- Queue -----------------------------------------------------------------------

local added = 0 -- items waiting right after the current one, in the order chosen
local files = 0
mp.register_event("start-file", function() added = 0 end)

-- last: at the end of the queue, instead of after the current item
local function enqueue(items, now, last)
  if #items == 0 then return notice("Nothing to add") end
  files = files + 1
  local path = string.format("%s/added.%d.%d.m3u8", work, utils.getpid(), files)
  local f = io.open(path, "w")
  if not f then return notice("Could not add it") end
  f:write("#EXTM3U\n")
  for _, item in ipairs(items) do
    f:write("#EXTINF:-1,", (item.title or item.url):gsub("[\r\n]", " "), "\n", item.url, "\n")
  end
  f:close()

  -- The local history takes the details from here.
  local queue = mp.get_opt("history-queue")
  f = queue and io.open(queue, "r")
  if f then
    local known = utils.parse_json(f:read("*a")) or {}
    f:close()
    for _, item in ipairs(items) do known[#known + 1] = item end
    f = io.open(queue, "w")
    if f then f:write(utils.format_json(known)) f:close() end
  end

  local at = mp.get_property_number("playlist-pos", 0) + 1 + (now and 0 or added)
  if last then at = mp.get_property_number("playlist-count", 0) end
  mp.commandv("loadlist", path, "insert-at", at)
  if not last then added = added + #items end
  if now then
    mp.commandv("playlist-play-index", at)
  else
    mp.commandv("script-message", "queue-changed") -- prefetch.lua prepares it
    notice((last and "Added: " or "Next: ") .. (#items > 1 and #items .. " items" or items[1].title))
  end
end

mp.register_script_message("yt-x-append", function(json) enqueue(utils.parse_json(json) or {}, false, true) end) -- queue.lua
mp.register_script_message("yt-x-play", function(json) enqueue(utils.parse_json(json) or {}, true) end)

local function choose(item, now)
  if not item.url:find("[?&]list=") then return enqueue({ item }, now) end
  mp.osd_message("Adding " .. item.title .. "...", 30)
  local current = video_id()
  run({ "python3", "-I", dir .. "/recommend.py", "playlist", account, item.url }, nil, function(result)
    mp.osd_message("")
    local data = result.status == 0 and utils.parse_json(result.stdout)
    local items = {}
    for _, e in ipairs(data and data.entries or {}) do
      if e.url and e.id ~= current then items[#items + 1] = e end
    end
    enqueue(items, now)
  end)
end

-- Cards over the video ----------------------------------------------------------

-- Colours of the theme (theme.ui), as "BBGGRR".
local theme = {}
for r, g, b in (os.getenv("YT_X_COLORS") or "252;238;10 0;240;255"):gmatch("(%d+);(%d+);(%d+)") do
  theme[#theme + 1] = string.format("%02X%02X%02X", b, g, r)
end

local overlay = mp.create_osd_overlay("ass-events")
local shown_pictures = 0
local FIRST_ID = 20 -- of the picture overlays

local function clear_cards()
  overlay:remove()
  for i = 0, shown_pictures - 1 do mp.commandv("overlay-remove", FIRST_ID + i) end
  shown_pictures = 0
end

local function ass_text(text, room, size)
  local out, used = {}, 0
  for char in (text or ""):gmatch("[%z\1-\127\194-\244][\128-\191]*") do
    used = used + (#char >= 3 and 0.8 or 0.42) * size
    if used > room - size then out[#out + 1] = "…" break end
    out[#out + 1] = char == "\\" and "\\\226\129\160" or char == "{" and "\\{" or char
  end
  return table.concat(out)
end

-- boxes: { x, y, item, label, selected }; w, h: size of a picture
local function draw_cards(boxes, w, h, heading, footer)
  clear_cards()
  local W, H = mp.get_osd_size()
  local size = math.max(14, math.floor(h * 0.15))
  local ass = assdraw.ass_new()
  local function text(x, y, s, colour, value, bold)
    ass:new_event()
    ass:append(string.format("{\\an7\\pos(%d,%d)\\fs%d\\bord1.5\\shad0\\q2\\b%d\\1c&H%s&\\3c&H000000&}%s", x, y, s, bold and 1 or 0, colour, value))
  end
  local function box(x0, y0, x1, y1, colour, alpha)
    ass:new_event()
    ass:append(string.format("{\\an7\\pos(0,0)\\bord0\\shad0\\1c&H%s&\\1a&H%s&}", colour, alpha))
    ass:draw_start()
    ass:rect_cw(x0, y0, x1, y1)
    ass:draw_stop()
  end
  local yellow, cyan, white = theme[1], theme[2], "FFFFFF"

  if heading.dim then box(0, 0, W, H, "0F0A0A", "20") end
  text(heading.x, heading.y, size * 1.25, yellow, heading.text, true)
  if footer then text(footer.x, footer.y, size * 1.15, white, ass_text(footer.text, W - footer.x * 2, size * 1.15), true) end
  for _, b in ipairs(boxes) do
    if b.selected then box(b.x - 4, b.y - 4, b.x + w + 4, b.y + h + 4, yellow, "00") end
    local label = (b.label and b.label .. "  " or "") .. b.item.title
    text(b.x, b.y + h + 6, size, b.selected and yellow or white, ass_text(label, w, size), true)
    local info = b.item.channel or ""
    if b.item.duration then info = clock(b.item.duration) .. "  " .. info end
    text(b.x, b.y + h + 8 + size, size * 0.9, cyan, ass_text(info, w, size * 0.9))
    local file = picture(b.item, ".bgra")
    local stat = utils.file_info(file)
    if stat and stat.size == 320 * 180 * 4 and shown_pictures < 40 then
      mp.commandv("overlay-add", FIRST_ID + shown_pictures, math.floor(b.x), math.floor(b.y), file, 0, "bgra",
        320, 180, 320 * 4, math.floor(w), math.floor(h))
      shown_pictures = shown_pictures + 1
    end
  end
  overlay.res_x, overlay.res_y, overlay.data = W, H, ass.text
  overlay:update()
end

-- Whole list --------------------------------------------------------------------

local busy = false
local keep_open

-- If the video ends while choosing, wait for the choice.
local function begin_choice()
  busy = true
  keep_open = mp.get_property("keep-open")
  mp.set_property("keep-open", "yes")
  mp.set_property_native("user-data/yt-x/menu", true) -- hides the "now playing" screen
end

local function end_choice(item, now)
  busy = false
  local ended = mp.get_property_native("eof-reached")
  mp.set_property("keep-open", keep_open)
  mp.set_property_native("user-data/yt-x/menu", false)
  if item then
    choose(item, now or ended)
  elseif ended then
    mp.commandv("playlist-next", "force")
  end
end

local function pick_in_terminal(list)
  local lines = {}
  for i, item in ipairs(list) do
    local fields = { i, picture(item, ".jpg"), item.title, item.channel or "",
      (item.duration and clock(item.duration) .. "   " or "") .. (item.description or "") }
    for n, field in ipairs(fields) do fields[n] = tostring(field):gsub("%c", " ") end
    lines[i] = table.concat(fields, "\t")
  end
  begin_choice()
  mp.set_property("terminal", "no") -- the list gets the keyboard; the sound goes on
  run({ dir .. "/pick.sh" }, table.concat(lines, "\n") .. "\n", function(result)
    mp.set_property("terminal", "yes")
    local key, number = (result.stdout or ""):match("^([^\n]*)\n(%d+)")
    end_choice(number and list[tonumber(number)], key == "ctrl-p")
  end)
end

local function pick_in_window(list)
  local selected, top = 1, 0
  local COLS, ROWS = 4, 3
  local place = {} -- where each visible card is, for the mouse

  local function draw()
    local W, H = mp.get_osd_size()
    if W == 0 then return end
    local w = math.min(W * 0.92 / COLS - 16, (H * 0.8 / ROWS) / (9 / 16 * 1.45))
    local h = w * 9 / 16
    local step_x, step_y = w + 16, h * 1.45
    local x0, y0 = (W - step_x * COLS + 16) / 2, H * 0.09
    local row = math.floor((selected - 1) / COLS)
    top = math.max(math.min(top, row), row - ROWS + 1)
    local boxes = {}
    place = {}
    for i = top * COLS + 1, math.min(#list, (top + ROWS) * COLS) do
      local n = i - top * COLS - 1
      local b = { x = x0 + n % COLS * step_x, y = y0 + math.floor(n / COLS) * step_y, item = list[i], selected = i == selected }
      boxes[#boxes + 1] = b
      place[i] = { b.x, b.y, b.x + w, b.y + step_y }
    end
    draw_cards(boxes, w, h,
      { x = x0, y = H * 0.025, dim = true, text = "RECOMMENDED   {\\b0}Enter: play next   p: play now   Esc: close" },
      { x = x0, y = H * 0.925, text = list[selected].title })
  end

  local names = {}
  local function close(item, now)
    for _, name in ipairs(names) do mp.remove_key_binding(name) end
    mp.unobserve_property(draw)
    clear_cards()
    end_choice(item, now)
  end
  local function bind(key, action)
    names[#names + 1] = "recommend-" .. key
    mp.add_forced_key_binding(key, "recommend-" .. key, action, { repeatable = true })
  end
  local function move(by)
    return function()
      selected = math.max(1, math.min(#list, selected + by))
      draw()
    end
  end
  begin_choice()
  bind("LEFT", move(-1))
  bind("RIGHT", move(1))
  bind("UP", move(-COLS))
  bind("DOWN", move(COLS))
  bind("WHEEL_UP", move(-COLS))
  bind("WHEEL_DOWN", move(COLS))
  bind("ENTER", function() close(list[selected]) end)
  bind("p", function() close(list[selected], true) end)
  bind("ESC", function() close() end)
  bind("r", function() close() end)
  bind("MBTN_LEFT", function()
    local mouse = mp.get_property_native("mouse-pos") or {}
    for i, b in pairs(place) do
      if mouse.x >= b[1] and mouse.x <= b[3] and mouse.y >= b[2] and mouse.y <= b[4] then return close(list[i]) end
    end
  end)
  mp.observe_property("osd-dimensions", "native", draw)
end

-- Up next -----------------------------------------------------------------------

local offer, dismissed
local single = false

local function hide_offer()
  if not offer then return end
  offer = nil
  for i = 1, 3 do mp.remove_key_binding("up-next-" .. i) end
  mp.set_property_native("user-data/yt-x/up-next", {})
  if not busy then clear_cards() end
end

local function draw_offer()
  if not offer or busy or not in_window() then return end
  local W, H = mp.get_osd_size()
  if W == 0 then return end
  local w = math.min(W * 0.22, H * 0.36)
  local h = w * 9 / 16
  local x0, y0 = W - (w + 16) * #offer - 16, H * 0.82 - h * 1.4
  local boxes = {}
  for i, item in ipairs(offer) do boxes[i] = { x = x0 + (i - 1) * (w + 16), y = y0, item = item, label = tostring(i) } end
  draw_cards(boxes, w, h, { x = x0, y = y0 - h * 0.25, text = "UP NEXT   {\\b0}1, 2 or 3   r: more" })
end

local function show_offer(list)
  local queued = {}
  for _, e in ipairs(mp.get_property_native("playlist") or {}) do queued[e.filename] = true end
  offer = {}
  for _, item in ipairs(list) do
    if #offer < 3 and not queued[item.url] and not item.url:find("[?&]list=") then offer[#offer + 1] = item end
  end
  if #offer == 0 then offer = nil return end
  for i, item in ipairs(offer) do
    mp.add_forced_key_binding(tostring(i), "up-next-" .. i, function()
      hide_offer()
      dismissed = true
      choose(item)
    end)
  end
  if in_window() then
    draw_offer()
  else
    local cards = {} -- drawn by nowplaying.lua
    for i, item in ipairs(offer) do cards[i] = { title = item.title, channel = item.channel or "", picture = picture(item, ".jpg") } end
    mp.set_property_native("user-data/yt-x/up-next", cards)
  end
end
mp.observe_property("osd-dimensions", "native", draw_offer)

mp.register_event("file-loaded", function()
  dismissed = false
  if mp.get_property_number("playlist-count") == 1 then single = true end
end)
mp.register_event("end-file", hide_offer)

mp.add_periodic_timer(0.5, function()
  local id, left = video_id(), mp.get_property_number("time-remaining")
  if not single or not id or not left or busy or dismissed then return end
  if mp.get_property_number("duration", 0) < 60 or mp.get_property("loop-file") ~= "no" or mp.get_property("loop-playlist") ~= "no"
    or mp.get_property_number("playlist-pos", 0) + 1 < mp.get_property_number("playlist-count", 1) or left > 60 then
    return hide_offer()
  end
  if left > 20 then hide_offer() end
  if not lists[id] and not waiting[id] then
    load_list(id, function(list) if #list == 0 then dismissed = true end end)
  elseif lists[id] and left <= 20 and not offer then
    show_offer(lists[id])
  end
end)

mp.add_key_binding("r", "recommended", function()
  local id = video_id()
  if busy then return end
  if not id then return notice("No recommendations for this") end
  if not lists[id] then mp.osd_message("Loading recommendations...", 30) end
  load_list(id, function(list)
    mp.osd_message("")
    if busy or video_id() ~= id then return end
    if #list == 0 then return notice("Could not load the recommendations") end
    hide_offer()
    if in_window() then pick_in_window(list) else pick_in_terminal(list) end
  end)
end)
