-- Adds each item to yt-x's local history once it has played for 5 seconds,
-- and notes it as watched when it reaches 80%.
local utils = require("mp.utils")

local function read_json(path)
  local f = io.open(path, "r")
  if not f then return nil, false end
  local text = f:read("*a")
  f:close()
  return utils.parse_json(text), text ~= ""
end

local file = mp.get_opt("history-file")
local limit = tonumber(mp.get_opt("history-limit")) or 200
local by_url = {}
local function read_queue()
  for _, e in ipairs(read_json(mp.get_opt("history-queue") or "") or {}) do
    by_url[e.url] = e
  end
end
read_queue()

local function record(entry)
  local data, has_content = read_json(file)
  if not data and has_content then
    mp.msg.error("unreadable history, leaving it untouched: " .. file)
    return
  end
  local entries = {}
  for _, e in ipairs(data and data.entries or {}) do
    if e.id ~= entry.id then entries[#entries + 1] = e end
  end
  entries[#entries + 1] = entry
  while #entries > limit do table.remove(entries, 1) end

  local json = utils.format_json({ entries = entries })
  local tmp = file .. ".tmp" .. utils.getpid() -- several players may run at once
  local f = json and io.open(tmp, "w")
  if not f then return end
  local ok = f:write(json)
  if f:close() and ok then os.rename(tmp, file) end
end

local watched_file = mp.get_opt("history-watched")
local current

local function mark_watched(id)
  if not watched_file then return end
  local f = io.open(watched_file, "r")
  if f then
    for line in f:lines() do
      if line == id then f:close() return end
    end
    f:close()
  end
  f = io.open(watched_file, "a")
  if f then f:write(id .. "\n") f:close() end
end

-- Also in the YouTube account, if it was turned on in the main menu (account.ui).
local function mark_in_account(id)
  local browser = os.getenv("YT_X_YTDL_BROWSER") or ""
  if mp.get_opt("history-account") ~= "yes" or browser == "" then return end
  mp.command_native({
    name = "subprocess", detach = true, playback_only = false,
    args = { "yt-dlp", "--quiet", "--no-warnings", "--cookies-from-browser", browser, "--mark-watched", "--simulate",
      "--no-playlist", "https://www.youtube.com/watch?v=" .. id },
  })
end

mp.observe_property("percent-pos", "number", function(_, percent)
  if current and percent and percent >= 80 then
    mark_watched(current)
    mark_in_account(current)
    current = nil
  end
end)

local timer
mp.register_event("file-loaded", function()
  local url = mp.get_property("path")
  if not by_url[url] then read_queue() end -- added while playing, see recommend.lua
  local entry = by_url[url]
  current = entry and entry.id
  if timer then timer:kill() end
  if entry then timer = mp.add_timeout(5, function() record(entry) end) end
end)
mp.register_event("end-file", function()
  current = nil
  if timer then timer:kill() end
end)
