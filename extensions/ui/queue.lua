-- a: adds what is playing to your own queue (see queue.ui).   Q: opens it.
-- p: adds it to a playlist of your YouTube account (see youtube.py).
-- h: likes it in your account; again, takes the like back.   w: marks it as watched there.
-- While your queue plays, what is added to it from another tab goes in too.
local input = require("mp.input")
local utils = require("mp.utils")
local file = mp.get_opt("queue-file")
local account = os.getenv("YT_X_YTDL_BROWSER") or ""

local function notice(text) mp.add_timeout(0.2, function() mp.osd_message(text, 3) end) end

-- nil if it cannot be read, which is not the same as empty
local function read(path)
  local f = path and io.open(path, "r")
  if not f then return { title = "Queue", entries = {} } end
  local text = f:read("*a")
  f:close()
  return utils.parse_json(text)
end

local function select_item(prompt, items, submit)
  mp.set_property_native("user-data/yt-x/menu", true) -- hides the "now playing" screen
  input.select({
    prompt = prompt,
    items = items,
    submit = submit,
    closed = function() mp.set_property_native("user-data/yt-x/menu", false) end,
  })
end

local function video_id() return mp.get_property("path", ""):match("youtu.*[?&]v=([%w_-]+)") end

local function current()
  local url = mp.get_property("path", "")
  for _, entry in ipairs((read(mp.get_opt("history-queue")) or {}).entries or read(mp.get_opt("history-queue")) or {}) do
    if entry.url == url then return entry end
  end
  local id = video_id()
  if not id then return end
  return {
    id = id, url = url, title = mp.get_property("media-title"), duration = mp.get_property_number("duration"),
    channel = mp.get_property("metadata/by-key/Uploader") or mp.get_property("metadata/by-key/Channel"),
    thumbnails = { { url = "https://i.ytimg.com/vi/" .. id .. "/hqdefault.jpg" } },
  }
end

local known -- what has already come from the queue, by address

mp.add_key_binding("a", "queue-add", function()
  local entry, data = current(), read(file)
  if not entry then return notice("This cannot be added") end
  if not data then return notice("Unreadable queue, leaving it untouched") end
  for _, e in ipairs(data.entries) do
    if e.url == entry.url then return notice("Already in your queue") end
  end
  if known then known[entry.url] = true end -- it is already playing here
  data.entries[#data.entries + 1] = entry
  local json, tmp = utils.format_json(data), file .. ".tmp" .. utils.getpid()
  local f = json and io.open(tmp, "w")
  local ok = f and f:write(json)
  if f and f:close() and ok and os.rename(tmp, file) then
    notice("Added to your queue (" .. #data.entries .. ")")
  else
    notice("Could not save the queue")
  end
end)

mp.add_key_binding("Q", "queue-open", function()
  local data = read(file)
  if not data or #data.entries == 0 then return notice("Your queue is empty: \"a\" adds what is playing") end
  local items = {}
  for i, entry in ipairs(data.entries) do
    items[i] = string.format("%02d  %s", i, entry.title) .. (entry.channel and "  ·  " .. entry.channel or "")
  end
  select_item("My queue (Enter: play, Esc: close):", items, function(i)
    for n, item in ipairs(mp.get_property_native("playlist") or {}) do
      if item.filename == data.entries[i].url then return mp.commandv("playlist-play-index", n - 1) end
    end
    mp.commandv("script-message", "yt-x-play", utils.format_json({ data.entries[i] })) -- recommend.lua
  end)
end)

-- Account ------------------------------------------------------

local function run(command, callback)
  mp.command_native_async({
    name = "subprocess", args = command, playback_only = false, capture_stdout = true, capture_stderr = true,
  }, function(_, result)
    mp.osd_message("")
    if result and result.status == 0 then return callback(result.stdout) end
    local reason = result and result.stderr:gsub("%s+$", ""):match("[^\n]*$") or ""
    notice("YouTube: " .. (reason ~= "" and reason:sub(1, 150) or "it did not work"))
  end)
end

local function youtube(args, callback)
  local command = { "python3", "-I", mp.get_opt("download-dir") .. "/youtube.py" }
  for _, arg in ipairs(args) do command[#command + 1] = arg end
  run(command, callback)
end

-- The video that is playing, if there is an account to use it with.
local function video_for_account()
  local id = video_id()
  if account == "" then return notice("This needs an account: choose it in yt-x's main menu") end
  if not id then return notice("This is not a YouTube video") end
  return id
end

local liked = {} -- with "h", since the player was opened

mp.add_key_binding("h", "like", function()
  local id = video_for_account()
  if not id then return end
  local like = not liked[id]
  mp.osd_message(like and "Liking..." or "Taking the like back...", 30)
  youtube({ like and "like" or "unlike", account, id }, function()
    liked[id] = like
    notice(like and "♥ Liked   (h: take it back)" or "Like taken back")
  end)
end)

mp.add_key_binding("w", "watched", function()
  local id = video_for_account()
  if not id then return end
  mp.osd_message("Marking as watched...", 30)
  run({ "yt-dlp", "--quiet", "--no-warnings", "--cookies-from-browser", account, "--mark-watched", "--simulate",
    "--no-playlist", "https://www.youtube.com/watch?v=" .. id }, function() notice("Marked as watched in your account") end)
end)

mp.add_key_binding("p", "playlist-add", function()
  local id, title = video_for_account(), mp.get_property("media-title", "")
  if not id then return end
  mp.osd_message("Loading your playlists...", 30)
  youtube({ "list", account, id }, function(output)
    local list, items = {}, {}
    for key, inside, privacy, name in output:gmatch("([^\t\n]*)\t([^\t\n]*)\t([^\t\n]*)\t([^\n]*)") do
      list[#list + 1] = { id = key, inside = inside == "yes", name = name }
      items[#items + 1] = (inside == "yes" and "✓ " or "  ") .. name .. (privacy ~= "" and "  ·  " .. privacy or "")
    end
    if #list == 0 then return notice("Your account has no playlists") end
    select_item("Add \"" .. title:sub(1, 40) .. "\" to:", items, function(i)
      if list[i].inside then return notice("Already in " .. list[i].name) end
      mp.osd_message("Adding...", 30)
      youtube({ "add", account, id, list[i].id }, function() notice("Added to " .. list[i].name) end)
    end)
  end)
end)

-- Live queue --------------------------------------------------------------------

if mp.get_opt("queue-live") == "yes" then
  local last
  local function check()
    local stat = utils.file_info(file)
    if not stat or (last and stat.mtime == last.mtime and stat.size == last.size) then return end
    local data = read(file)
    if not data then return end
    last = stat
    local new, seen = {}, known or {}
    for _, entry in ipairs(data.entries or {}) do
      if not seen[entry.url] then new[#new + 1] = entry end
      seen[entry.url] = true
    end
    if known and #new > 0 then mp.commandv("script-message", "yt-x-append", utils.format_json(new)) end
    known = seen
  end
  check()
  mp.add_periodic_timer(2, check)
end
