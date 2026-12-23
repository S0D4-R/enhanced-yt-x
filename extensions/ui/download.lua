-- d: download what is playing, choosing the quality and the cookies.
-- The download goes on by itself, even if mpv or yt-x are closed.
local input = require("mp.input")
local utils = require("mp.utils")

local dir = mp.get_opt("download-dir") -- folder of the extensions
local work = mp.get_opt("download-work") -- yt-x's session folder
local helper = dir .. "/download.sh"

local function session(cookies, label) return { cookies = cookies, label = label } end
local AUTO = session("auto", "only if YouTube asks")
local NONE = session("", "none")
local using = (os.getenv("YT_X_YTDL_BROWSER") or "") ~= "" and AUTO or NONE

local function run(args, stdin, callback)
  mp.command_native_async({
    name = "subprocess", args = args, stdin_data = stdin, playback_only = false,
    capture_stdout = true, capture_stderr = true,
  }, function(_, result) callback(result or { status = -1, stdout = "", stderr = "" }) end)
end

local function select_item(prompt, items, submit)
  mp.set_property_native("user-data/yt-x/menu", true) -- hides the "now playing" screen
  input.select({
    prompt = prompt,
    items = items,
    submit = function(i) mp.add_timeout(0.1, function() submit(i) end) end, -- once this menu has closed
    closed = function() mp.set_property_native("user-data/yt-x/menu", false) end,
  })
end

local active, count = {}, 0

local poll
local function update()
  local shown = {}
  for status, item in pairs(active) do
    local f = io.open(status, "r")
    local text = f and f:read("*l") or item.text -- empty while it is being written
    item.text = text
    if f then f:close() end
    local result, detail = text:match("^(%a+) (.*)")
    if result == "done" or result == "failed" then
      active[status] = nil
      os.remove(status)
      mp.osd_message(result == "done" and "Downloaded: " .. item.title or "Download failed: " .. detail, 5)
    else
      shown[#shown + 1] = text == "starting" and "0%" or text
    end
  end
  mp.set_property_native("user-data/yt-x/download", table.concat(shown, " "))
  if not next(active) then poll:kill() end
end
poll = mp.add_periodic_timer(0.5, update, true)

local function download(url, title, quality)
  count = count + 1
  local status = string.format("%s/download.%d.%d", work, utils.getpid(), count)
  active[status] = { title = title, text = "starting" }
  mp.command_native({
    name = "subprocess", detach = true, playback_only = false,
    args = { helper, "background", status, quality, using.cookies, url },
  })
  mp.osd_message("Downloading: " .. title, 3)
  poll:resume()
end

local choose_quality

local function fetch_formats(url, title)
  mp.osd_message("Checking qualities...", 30)
  run({ helper, "formats", using.cookies, url }, nil, function(result)
    mp.osd_message("")
    if result.status ~= 0 then
      mp.osd_message(result.stderr:match("ERROR[^\n]*") or "Could not read the qualities", 5)
    end
    choose_quality(url, title, result.stdout)
  end)
end

local function choose_cookies(url, title)
  run({ "python3", "-I", dir .. "/accounts.py" }, nil, function(result)
    local sessions, items = { AUTO }, { "Only if YouTube asks" }
    if (os.getenv("YT_X_YTDL_BROWSER") or "") == "" then sessions, items = {}, {} end
    for line in result.stdout:gmatch("[^\n]+") do
      local label, spec, profile = line:match("^(.-)\t(.-)\t(.*)$")
      if label then
        sessions[#sessions + 1] = session((spec:gsub("{}", function() return profile end)), label)
        items[#items + 1] = label
      end
    end
    sessions[#sessions + 1] = NONE
    items[#items + 1] = "No cookies"
    select_item("Cookies for downloads:", items, function(i)
      using = sessions[i]
      fetch_formats(url, title)
    end)
  end)
end

choose_quality = function(url, title, list)
  local items, qualities = {}, {}
  for line in list:gmatch("[^\n]+") do
    local label, quality = line:match("^(.-)\t(.*)$")
    if label then
      items[#items + 1] = label
      qualities[#items] = quality
    end
  end
  items[#items + 1] = "Cookies: " .. using.label .. " (change)"
  select_item("Download:", items, function(i)
    if qualities[i] then download(url, title, qualities[i]) else choose_cookies(url, title) end
  end)
end

mp.add_key_binding("d", "download", function()
  local url, title = mp.get_property("path", ""), mp.get_property("media-title", "")
  if not url:find("^https?://") then
    mp.osd_message("Nothing to download")
    return
  end
  -- The qualities are already known from when it started playing.
  local raw = mp.get_property_native("user-data/mpv/ytdl/json-subprocess-result")
  if not (raw and raw.stdout and raw.stdout ~= "") then return fetch_formats(url, title) end
  run({ helper, "list" }, raw.stdout, function(result) choose_quality(url, title, result.stdout) end)
end)
