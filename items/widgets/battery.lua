local icons = require "icons"
local theme = require "colors"
local popup = require "helpers.popup"
local colors = theme.sections.widgets.battery

local battery = sbar.add("item", "right.battery", {
  position = "right",
  icon = {},
  label = { drawing = true },
  background = { drawing = false },
  update_freq = 180,
})

local state_row = popup.row(battery, "State:")
local remaining_row = popup.row(battery, "Time remaining:")

-- `pmset -g batt` reports e.g. "80%; AC attached; not charging",
-- "54%; charging; 1:12 remaining", "100%; charged", "61%; discharging".
-- "AC Power" alone does not mean charging (optimized/80% limit holds).
local function parse(info)
  info = type(info) == "string" and info or ""
  local charge = tonumber(info:match "(%d+)%%") or 0
  local state = (info:match "%d+%%;%s*([^;]+)" or ""):gsub("%s+$", "")
  local kind
  if state == "charging" or state == "finishing charge" then
    kind = "charging"
  elseif state == "charged" then
    kind = "charged"
  elseif state == "AC attached" or info:find("AC Power", 1, true) then
    kind = "plugged"
  else
    kind = "battery"
  end
  return charge, kind, info:match " (%d+:%d+) remaining"
end

local state_text = {
  charging = "Charging",
  charged = "Charged",
  plugged = "On AC, not charging",
  battery = "On battery",
}

local function level_style(charge)
  if charge > 80 then
    return icons.battery._100, colors.high
  elseif charge > 60 then
    return icons.battery._75, colors.high
  elseif charge > 40 then
    return icons.battery._50, colors.high
  elseif charge > 30 then
    return icons.battery._50, colors.mid
  elseif charge > 20 then
    return icons.battery._25, colors.mid
  end
  return icons.battery._0, colors.low
end

local function update()
  sbar.exec("pmset -g batt", function(info)
    local charge, kind, remaining = parse(info)
    local icon, color = level_style(charge)

    if kind == "charging" then
      icon, color = icons.battery.charging, colors.high
    elseif kind == "charged" then
      icon, color = icons.battery.charged, colors.high
    elseif kind == "plugged" then
      -- Held below full on AC: plug icon, keep the level color so a low
      -- charge that is not rising still reads as low.
      icon = icons.battery.plugged
    end

    battery:set {
      icon = { string = icon, color = color },
      label = { string = charge .. "%", color = color },
    }
    state_row:set { label = state_text[kind] }
    remaining_row:set { label = remaining and remaining ~= "0:00" and (remaining .. "h") or "No estimate" }
  end)
end

battery:subscribe({ "routine", "power_source_change", "system_woke" }, update)

popup.attach(battery, { on_open = update })
update()
