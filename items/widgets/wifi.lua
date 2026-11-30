local icons = require "icons"
local theme = require "colors"
local display = require "helpers.display"
local popup = require "helpers.popup"
local colors = theme.sections.widgets.wifi

local wifi = sbar.add("item", "right.wifi", {
  position = "right",
  icon = { color = colors.icon },
  label = { drawing = false, color = colors.icon, max_chars = 16 },
  background = { drawing = false },
})

local network_row = popup.row(wifi, "Network:")
local ip = popup.row(wifi, "IP:")
local mask = popup.row(wifi, "Subnet mask:")
local router = popup.row(wifi, "Router:")

-- macOS (14.4+) redacts the SSID in `ipconfig getsummary` (and every other
-- CLI) unless the caller has Location Services permission, which a bar
-- process cannot get. The SSID line is still present while associated, so
-- connected/disconnected stays reliable; the name is shown only when it is
-- actually readable (e.g. after `sudo ipconfig setverbose 1`).
local ssid_command = [[ipconfig getsummary en0 | awk -F ' SSID : ' '/ SSID : / {print $2; exit}']]

-- Notch mode: keep the label short so the right island stays clear.
display.mode(function(mode)
  wifi:set { label = { max_chars = display.pick(mode, 10, 20) } }
end)

local function readable(ssid)
  return ssid ~= "" and ssid ~= "<redacted>"
end

local function update_wifi()
  sbar.exec(ssid_command, function(output)
    local ssid = type(output) == "string" and output:match "^%s*(.-)%s*$" or ""
    local connected = ssid ~= ""
    wifi:set {
      icon = {
        string = connected and icons.wifi.connected or icons.wifi.disconnected,
        color = connected and colors.icon or colors.disconnected,
      },
      label = {
        drawing = connected and readable(ssid),
        string = readable(ssid) and ssid or "",
      },
    }
    network_row:set {
      label = not connected and "Not connected" or (readable(ssid) and ssid or "Hidden by macOS"),
    }
  end)
end

wifi:subscribe({ "wifi_change", "system_woke" }, update_wifi)
update_wifi()

local function fill_popup()
  update_wifi()
  sbar.exec("ipconfig getifaddr en0", function(result)
    ip:set { label = type(result) == "string" and result:match "%S+" or "--" }
  end)
  sbar.exec("networksetup -getinfo Wi-Fi | awk -F 'Subnet mask: ' '/^Subnet mask: / {print $2}'", function(result)
    mask:set { label = type(result) == "string" and result:match "%S+" or "--" }
  end)
  sbar.exec("networksetup -getinfo Wi-Fi | awk -F 'Router: ' '/^Router: / {print $2}'", function(result)
    router:set { label = type(result) == "string" and result:match "%S+" or "--" }
  end)
end

popup.attach(wifi, { on_open = fill_popup })

local function copy_label_to_clipboard(env)
  local label = sbar.query(env.NAME).label.value
  if not label or label == "--" then
    return
  end
  sbar.exec("printf '%s' '" .. label:gsub("'", "'\\''") .. "' | pbcopy")
  sbar.set(env.NAME, { label = { string = icons.clipboard, align = "center" } })
  sbar.delay(1, function()
    sbar.set(env.NAME, { label = { string = label, align = "right" } })
  end)
end

ip:subscribe("mouse.clicked", copy_label_to_clipboard)
mask:subscribe("mouse.clicked", copy_label_to_clipboard)
router:subscribe("mouse.clicked", copy_label_to_clipboard)
