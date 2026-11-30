local icons = require "icons"
local theme = require "colors"
local display = require "helpers.display"
local popup = require "helpers.popup"
local colors = theme.sections.stats

-- Register the event before any subscription; the provider's own
-- registration happens too late for subscriptions made at config load.
sbar.add("event", "system_stats")

local provider_bin = "/opt/homebrew/bin/stats_provider"
local function provider_args(interface)
  return " --cpu usage --memory ram_usage --disk free usage --network " .. interface .. " --interval 2"
end
-- pgrep + kill by pid (never killall/pkill).
local stop_provider = "for pid in $(pgrep -x stats_provider); do kill $pid; done"
-- Network speeds follow the default-route interface (Wi-Fi, Ethernet, a
-- full-tunnel VPN), re-resolved on network change, wake and once a minute.
local resolve_interface = "route -n get default 2>/dev/null | awk '/interface:/{print $2; exit}'"

local interface = nil
local latest = {
  cpu = "--",
  ram = "--",
  rx = "--",
  tx = "--",
  disk_free = "--",
  disk_usage = "--",
}

-- Inline speeds (wide mode only). Widths are measured, not guessed: the
-- widest provider output ("10.5MB/s") renders at ~84px per side at this font,
-- so 85 fixed keeps the island from jittering and the 6px gap keeps down/up
-- apart. In notch mode the two columns (~178pt) would push the right island
-- under the notch, so they live in the stats popup instead.
local net = sbar.add("item", "right.stats.net", {
  position = "right",
  drawing = false,
  icon = {
    string = icons.wifi.download .. " --",
    color = colors.net_down,
    width = 85,
    padding_right = 6,
  },
  label = {
    string = icons.wifi.upload .. " --",
    color = colors.net_up,
    width = 85,
  },
  background = { drawing = false },
  click_script = "open -a 'Activity Monitor'",
})

-- CPU (icon side) and RAM (label side) share one item so the popup has a
-- single owner: mouse.exited.global then closes it reliably. The module's
-- graph add segfaults against sketchybar v2.24, so CPU is a percent only.
local stats = sbar.add("item", "right.stats", {
  position = "right",
  update_freq = 60,
  updates = true,
  icon = {
    string = icons.cpu .. "  --",
    color = colors.cpu,
    font = { size = 13.0 },
    padding_right = 12,
  },
  label = {
    string = icons.ramicons.ram .. "  --",
    color = colors.ram,
  },
  background = { drawing = false },
})

local rows = {
  cpu = popup.row(stats, "CPU", { key_color = colors.cpu }),
  ram = popup.row(stats, "Memory", { key_color = colors.ram }),
  rx = popup.row(stats, icons.wifi.download .. " Download", { key_color = colors.net_down }),
  tx = popup.row(stats, icons.wifi.upload .. " Upload", { key_color = colors.net_up }),
  interface = popup.row(stats, "Interface"),
  disk_free = popup.row(stats, "Disk free", { key_color = colors.disk }),
  disk_usage = popup.row(stats, "Disk used", { key_color = colors.disk }),
}
popup.action(stats, "Open Activity Monitor", "open -a 'Activity Monitor'")

local function fill_popup()
  rows.cpu:set { label = latest.cpu }
  rows.ram:set { label = latest.ram }
  rows.rx:set { label = latest.rx }
  rows.tx:set { label = latest.tx }
  rows.interface:set { label = interface or "--" }
  rows.disk_free:set { label = latest.disk_free }
  rows.disk_usage:set { label = latest.disk_usage }
end

popup.attach(stats, { on_open = fill_popup })

local show_inline_net = false
display.mode(function(mode)
  show_inline_net = mode == "wide"
  net:set { drawing = show_inline_net }
end)

-- Start, restart (interface changed) or respawn (provider died across
-- sleep/wake) the provider. `boot` adds the shell-side startup delay:
-- spawning it while the bar is still processing config makes its initial
-- mach registration fail and it exits. Shell sleep, NOT sbar.delay: a
-- top-level sbar.delay (before the event loop exists) segfaults the module.
local function sync_provider(boot)
  sbar.exec(resolve_interface, function(output)
    local resolved = type(output) == "string" and output:match "^%s*(%S+)" or nil
    resolved = resolved or interface or "en0"
    local command
    if resolved ~= interface then
      interface = resolved
      latest.rx, latest.tx = "--", "--"
      command = (boot and "sleep 3; " or "") .. stop_provider .. "; sleep 0.5; " .. provider_bin .. provider_args(interface)
    else
      command = "pgrep -x stats_provider >/dev/null || { sleep 1; " .. provider_bin .. provider_args(interface) .. "; }"
    end
    sbar.exec(command)
  end)
end

sync_provider(true)

stats:subscribe({ "routine", "system_woke", "wifi_change" }, function()
  sync_provider(false)
end)

stats:subscribe("system_stats", function(env)
  latest.cpu = env.CPU_USAGE or latest.cpu
  latest.ram = env.RAM_USAGE or latest.ram
  latest.disk_free = env.DISK_FREE or latest.disk_free
  latest.disk_usage = env.DISK_USAGE or latest.disk_usage
  if interface then
    latest.rx = env["NETWORK_RX_" .. interface] or latest.rx
    latest.tx = env["NETWORK_TX_" .. interface] or latest.tx
  end

  stats:set {
    icon = { string = icons.cpu .. "  " .. latest.cpu },
    label = { string = icons.ramicons.ram .. "  " .. latest.ram },
  }
  if show_inline_net then
    net:set {
      icon = { string = icons.wifi.download .. " " .. latest.rx },
      label = { string = icons.wifi.upload .. " " .. latest.tx },
    }
  end
  if popup.is_open(stats) then
    fill_popup()
  end
end)
