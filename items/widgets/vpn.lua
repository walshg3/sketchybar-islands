local icons = require "icons"
local theme = require "colors"
local color = theme.sections.widgets.wifi.vpn

local vpn = sbar.add("item", "right.vpn", {
  position = "right",
  drawing = false,
  updates = true, -- default when_shown never wakes a hidden item
  update_freq = 60,
  icon = {
    string = icons.wifi.vpn,
    color = color,
  },
  label = { color = color, max_chars = 12 },
  background = { drawing = false },
  click_script = "open 'x-apple.systempreferences:com.apple.Network-Settings.extension'",
})

-- Active tunnel = a utun interface carrying a network service (scutil --nwi).
-- Name it after the connected VPN service from `scutil --nc list` (e.g.
-- "Work VPN"); VPNs that do not register a service just show "VPN".
local command = [[if scutil --nwi | grep -q 'utun'; then ]]
  .. [[name=$(scutil --nc list | awk -F'"' '/\(Connected\)/ {print $2; exit}'); ]]
  .. [[printf '%s' "${name:-VPN}"; fi]]

local function update_vpn()
  sbar.exec(command, function(output)
    local name = type(output) == "string" and output:match "^%s*(.-)%s*$" or ""
    vpn:set {
      drawing = name ~= "",
      label = name,
    }
  end)
end

vpn:subscribe({ "routine", "wifi_change", "system_woke" }, update_vpn)
update_vpn()
