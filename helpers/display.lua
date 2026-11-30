local M = {}

local cache_file = "/tmp/sketchybar_display_mode"

-- Detect via AeroSpace monitor names instead of `sketchybar --query displays`:
-- a nested bar query during config load hits a busy bar and fails, while the
-- aerospace CLI is always answerable. Only built-in monitor(s) => notch mode.
local function mode_from_monitors(monitors)
  if type(monitors) ~= "string" or monitors:match "^%s*$" then
    return nil
  end
  for line in monitors:gmatch "[^\r\n]+" do
    if not line:find "Built%-in" then
      return "wide"
    end
  end
  return "notch"
end

function M.detect(callback)
  sbar.exec("/opt/homebrew/bin/aerospace list-monitors --format %{monitor-name}", function(monitors)
    callback(mode_from_monitors(monitors))
  end)
end

-- Resolved once per bar process and shared by every caller: a display change
-- kickstarts the whole bar (see refresh below), so the mode cannot go stale
-- within one process. Callers queued before detection finishes all run in
-- registration order once it does.
local resolved_mode = nil
local waiting = nil

function M.mode(callback)
  if resolved_mode then
    callback(resolved_mode)
    return
  end
  if waiting then
    waiting[#waiting + 1] = callback
    return
  end
  waiting = { callback }
  M.detect(function(mode)
    resolved_mode = mode or "wide"
    local queued = waiting
    waiting = nil
    for _, queued_callback in ipairs(queued) do
      queued_callback(resolved_mode)
    end
  end)
end

-- Convenience for mode-aware widgets: pick a value per mode.
function M.pick(mode, notch_value, wide_value)
  if mode == "notch" then
    return notch_value
  end
  return wide_value
end

local function refresh(reload_on_change)
  M.detect(function(mode)
    if not mode then
      return
    end
    sbar.exec("cat " .. cache_file .. " 2>/dev/null || true", function(cached)
      cached = type(cached) == "string" and cached:match "^%s*(.-)%s*$" or ""
      if cached == mode then
        return
      end
      sbar.exec("printf '%s' " .. mode .. " > " .. cache_file, function()
        if reload_on_change and cached ~= "" then
          -- Kickstart, not --reload: see items/theme.lua.
          sbar.exec "launchctl kickstart -k gui/$(id -u)/sh.brew.sketchybar"
        end
      end)
    end)
  end)
end

local watcher = sbar.add("item", "display.mode_watcher", {
  drawing = false,
  updates = true,
})

watcher:subscribe({ "display_change", "system_woke" }, function()
  refresh(true)
end)

refresh(false)

return M
