-- Keys for yt-x's player. A user's own ~/.config/mpv/input.conf still wins.
-- F4 (quality) is in quality.lua.
local input = require("mp.input")

local function key(name, id, command)
  mp.add_key_binding(name, id, function() mp.command(command) end, { repeatable = true })
end

key("LEFT", "back", "osd-msg-bar seek -10 relative+exact")
key("RIGHT", "forward", "osd-msg-bar seek 10 relative+exact")
key("UP", "louder", "osd-msg-bar add volume 5")
key("DOWN", "quieter", "osd-msg-bar add volume -5")
key("Ctrl+UP", "louder-fine", "osd-msg-bar add volume 1")
key("Ctrl+DOWN", "quieter-fine", "osd-msg-bar add volume -1")
key("SPACE", "pause", "cycle pause")
-- kitty has its own CTRL-T and CTRL-W and this never sees them. Other terminals: see newtab.sh.
for name, option in pairs({ ["Ctrl+t"] = "", ["Ctrl+w"] = "--close", ["Ctrl+r"] = "YT_X_TAB=last", ["Ctrl+x"] = "YT_X_INCOGNITO=1" }) do
  mp.add_key_binding(name, "tab-" .. name, function()
    local args = { os.getenv("YT_X_NEW_TAB") }
    if option ~= "" then args[2] = option end
    mp.command_native_async({ name = "subprocess", playback_only = false, args = args }, function() end)
  end)
end
key("l", "fragment", "osd-msg ab-loop") -- start, end, off
key("k", "loop", "cycle-values loop-file inf no")

-- mpv counts the "\\n" in the status line to size the list. These are never printed
-- (the property does not exist): they leave room for the heading.
local menu_status = mp.get_property("term-status-msg") .. "${?user-data/yt-x/none:\\n\\n}"

local function menu_open() mp.set_property_native("user-data/yt-x/menu", true) end -- hides the "now playing" screen
local function menu_closed() mp.set_property_native("user-data/yt-x/menu", false) end

-- List with a heading above it when it is shown in the terminal.
local function menu(heading, items, current, submit)
  if not mp.get_property_native("vo-configured") then
    local width = math.max(20, mp.get_property_number("term-size/w", 60) - 1)
    local side = string.rep("-", math.floor((math.min(width, 70) - #heading - 2) / 2))
    -- Printed once the list is open, after enough empty lines to push away the
    -- "now playing" screen, so that it sits right above the first item.
    -- "\r" writes over the "[keys]" prefix.
    local blank = ("\r        \n"):rep(mp.get_property_number("term-size/h", 24))
    mp.set_property("term-status-msg", menu_status)
    mp.add_timeout(0.05, function()
      mp.msg.info(blank .. "\r\27[1;38;2;" .. ((os.getenv("YT_X_COLORS") or "252;238;10"):match("^%S+")) .. "m" .. side .. " " .. heading .. " " .. side .. "\27[0m")
    end)
  end
  menu_open()
  input.select({
    prompt = heading .. " (Enter: choose, Esc: close):",
    items = items,
    default_item = current,
    submit = submit,
    closed = menu_closed,
  })
end

local function clock(seconds)
  seconds = math.floor(seconds)
  local h, m, s = math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60
  return h > 0 and string.format("%d:%02d:%02d", h, m, s) or string.format("%02d:%02d", m, s)
end

local function row(selected, label, title) return string.format("%s %s  %s", selected and "▶" or " ", label, title) end

mp.add_key_binding("j", "playlist", function()
  local items, current = {}, 1
  for i, entry in ipairs(mp.get_property_native("playlist") or {}) do
    if entry.playing then current = i end
    items[i] = row(entry.playing, string.format("%02d", i), entry.title or entry.filename)
  end
  menu("PLAYLIST", items, current, function(i) mp.commandv("playlist-play-index", i - 1) end)
end)

-- Shown once the "now playing" screen is back, which clears the terminal.
local function notice(text)
  mp.add_timeout(0.2, function() mp.osd_message(text, 3) end)
end

local from_comments = {} -- chapters found in the comments, by address
local searching

local function show_chapters()
  local chapters = mp.get_property_native("chapter-list") or {}
  local playing = mp.get_property_number("chapter", -1) + 1 -- 0: before the first one
  local items = {}
  for i, chapter in ipairs(chapters) do
    items[i] = row(i == playing, clock(chapter.time), chapter.title or "Chapter " .. i)
  end
  local heading = from_comments[mp.get_property("path")] and "CHAPTERS FROM THE COMMENTS" or "CHAPTERS"
  menu(heading, items, math.max(playing, 1), function(i) mp.set_property_number("chapter", i - 1) end)
end

-- Many videos without chapters have them in one of the top 10 comments.
local function search_comments(url)
  if searching == url then return end
  searching = url
  mp.osd_message("No chapters: looking for them in the comments...", 30)
  mp.command_native_async({
    name = "subprocess", playback_only = false, capture_stdout = true, capture_stderr = true,
    args = { mp.get_opt("download-dir") .. "/download.sh", "comments", "auto", url },
  }, function(_, result)
    searching = nil
    if mp.get_property("path") ~= url then return end -- another video by now
    mp.osd_message("")
    if not result or result.status ~= 0 then return notice("Could not read the comments") end
    local length = mp.get_property_number("duration", math.huge)
    local chapters = {}
    for time, title in result.stdout:gmatch("(%d+)\t([^\n]*)") do
      if tonumber(time) < length then
        chapters[#chapters + 1] = { time = tonumber(time), title = title ~= "" and title or nil }
      end
    end
    from_comments[url] = chapters
    if #chapters == 0 then return notice("No chapters, not even in the comments") end
    mp.set_property_native("chapter-list", chapters)
    show_chapters()
  end)
end

-- Playing it again (or changing the quality) loses them.
mp.register_event("file-loaded", function()
  local chapters = from_comments[mp.get_property("path")]
  if chapters and #chapters > 0 then mp.set_property_native("chapter-list", chapters) end
end)

mp.add_key_binding("c", "chapters", function()
  local url = mp.get_property("path", "")
  if mp.get_property_number("chapters", 0) > 0 then
    show_chapters()
  elseif from_comments[url] then
    notice("No chapters, not even in the comments")
  elseif url:find("^https?://[%w.]*youtu") and mp.get_opt("download-dir") then
    search_comments(url)
  else
    notice("This video has no chapters")
  end
end)

key("0", "start", "osd-msg-bar seek 0 absolute+exact")

-- "5" is minute 5; "1:30" and "1:02:03" work too.
local function parse_time(text)
  text = text:gsub("%s", "")
  if text:match("^%d+$") then return tonumber(text) * 60 end
  local h, m, s = text:match("^(%d+):(%d%d?):(%d%d?)$")
  if not h then h, m, s = 0, text:match("^(%d+):(%d%d?)$") end
  return m and h * 3600 + m * 60 + s
end

mp.add_key_binding("n", "go-to", function()
  menu_open()
  input.get({
    prompt = "Go to (5 = minute 5, 1:30, 1:02:03), length " .. clock(mp.get_property_number("duration", 0)) .. ":",
    submit = function(text)
      local time, length = parse_time(text), mp.get_property_number("duration")
      if not time then
        notice("Not a valid time: " .. text)
      elseif length and time >= length then
        notice("It only lasts " .. clock(length))
      else
        mp.command("osd-msg-bar seek " .. time .. " absolute+exact")
      end
    end,
    closed = menu_closed,
  })
end)

-- Sleep timer: pauses, so that everything stays where it was.
local sleep_timer, sleep_at_end

local function sleep_off()
  if sleep_timer then sleep_timer:kill() end
  sleep_timer, sleep_at_end = nil, false
  mp.set_property_native("user-data/yt-x/sleep", "")
end

local function sleep_now()
  sleep_off()
  mp.set_property_native("pause", true)
  notice("Sleep timer: paused")
end

mp.register_event("file-loaded", function()
  if sleep_at_end == "next" then sleep_now() end
end)
mp.register_event("end-file", function(event)
  if sleep_at_end and event.reason == "eof" then sleep_at_end = "next" end
end)

mp.add_key_binding("z", "sleep", function()
  local minutes = { 15, 30, 45, 60, 90 }
  local items = { "Off", "When this ends" }
  for i, m in ipairs(minutes) do items[i + 2] = m .. " minutes" end
  menu("SLEEP TIMER", items, 1, function(i)
    sleep_off()
    if i == 1 then return notice("Sleep timer: off") end
    local text = "when this ends"
    if i == 2 then
      sleep_at_end = true
    else
      sleep_timer = mp.add_timeout(minutes[i - 2] * 60, sleep_now)
      text = os.date("%H:%M", os.time() + minutes[i - 2] * 60)
    end
    mp.set_property_native("user-data/yt-x/sleep", text)
    notice("It will pause " .. (i == 2 and text or "at " .. text))
  end)
end)

local HELP = {
  { "space", "pause" }, { "left / right", "10 seconds back / forward" },
  { "up / down", "volume (with Ctrl: little by little)" }, { "0", "back to the start" },
  { "n", "go to a minute" }, { "c", "chapters" }, { "j", "playlist" }, { "< / >", "previous / next" },
  { "k", "repeat this one" }, { "l", "repeat a fragment (start, end, off)" }, { "F4", "quality" },
  { "s", "subtitles" }, { "y", "lyrics" }, { "r", "recommended" }, { "d", "download" },
  { "a", "add to my queue" }, { "Q", "my queue" }, { "p", "add to a playlist of my YouTube account" },
  { "h", "like in my account (again: take it back)" }, { "w", "mark as watched in my account" },
  { "z", "sleep timer" }, { "b", "sponsors: go back to the last one skipped, or on / off" },
  { "v", "bars (only audio)" }, { "q", "quit" }, { "Ctrl+T", "new tab" }, { "Ctrl+W", "close the tab" },
  { "Ctrl+R", "reopen the last tab closed" }, { "Ctrl+X", "incognito tab" }, { "F2", "CRT filter (kitty)" },
}
mp.add_key_binding("?", "help", function()
  local items = {}
  for i, entry in ipairs(HELP) do items[i] = entry[1] .. "  ·  " .. entry[2] end
  menu("KEYS", items, 1, function() end)
end)

-- Title of the terminal tab. Until it loads, the one yt-x put stays.
mp.register_event("file-loaded", function() mp.set_property("term-title", "♪${media-title}") end)
