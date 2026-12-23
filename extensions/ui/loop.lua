-- Loop button in mpv's on-screen bar (same as the k key).
-- Left click: repeat this item. Right click: repeat the whole queue.
local function opt(name, value)
  mp.commandv("change-list", "script-opts", "append", "osc-custom_button_1_" .. name .. "=" .. value)
end

opt("mbtn_left_command", "cycle-values loop-file inf no")
opt("mbtn_right_command", "cycle-values loop-playlist inf no")

local ready = false
local function update()
  local one = mp.get_property("loop-file") ~= "no"
  local all = mp.get_property("loop-playlist") ~= "no"
  opt("content", one and "↻ 1" or all and "↻ ∞" or "↻") -- short: mpv only makes an icon-sized area clickable
  if ready then
    mp.osd_message("Loop: " .. (one and "this item" or all and "whole queue" or "off"), 2)
  end
end

update()
mp.observe_property("loop-file", "string", update)
mp.observe_property("loop-playlist", "string", update)
mp.add_timeout(0.5, function() ready = true end)
