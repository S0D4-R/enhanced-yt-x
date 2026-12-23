-- Prepares the next items of the queue while the current one plays.
local AHEAD = 2
local helper = mp.get_opt("prefetch-helper")
local generation = 0

local function prefetch(pos, last, gen, retried)
  if gen ~= generation or pos > last then return end
  local url = mp.get_property("playlist/" .. pos .. "/filename")
  if not url or not url:find("^https?://") then return end
  mp.command_native_async({
    name = "subprocess",
    args = { helper, "--prefetch", url },
    playback_only = false,
    capture_stdout = true,
    capture_stderr = true,
  }, function(_, result)
    if result and result.status == 0 or retried then
      prefetch(pos + 1, last, gen)
    else
      mp.msg.verbose("retrying " .. url .. ": " .. tostring(result and result.stderr))
      prefetch(pos, last, gen, true)
    end
  end)
end

local function start()
  generation = generation + 1
  local pos = mp.get_property_number("playlist-pos", -1)
  if helper and pos >= 0 then prefetch(pos + 1, pos + AHEAD, generation) end
end

mp.register_event("file-loaded", start)
mp.register_script_message("queue-changed", start)
