local icons = require "icons"
local theme = require "colors"
local popup = require "helpers.popup"
local colors = theme.sections.brew

local brew = sbar.add("item", "right.brew", {
  position = "right",
  drawing = false,
  updates = true, -- default when_shown never wakes a hidden item
  update_freq = 3600,
  icon = {
    string = icons.gear,
    color = colors.icon,
  },
  label = { string = "0" },
  background = { drawing = false },
})

-- `brew outdated` is slow and hits the network, so its result is cached in
-- a file and re-run at most every 6h (routine, wake and boot all go through
-- the throttle). Right click, or the popup's refresh row, forces a re-run.
-- The python wrapper restores SIGCHLD (see README gotcha 9) and only
-- rewrites the cache when brew succeeds; `__ok__` marks a usable result.
local cache_file = "/tmp/sketchybar_brew_outdated"
local max_age_minutes = 360
local fetch_command = [[/usr/bin/python3 -c "import signal, subprocess; ]]
  .. [[signal.signal(signal.SIGCHLD, signal.SIG_DFL); ]]
  .. [[out = subprocess.run(['/opt/homebrew/bin/brew', 'outdated', '--quiet'], ]]
  .. [[capture_output=True, text=True, check=True).stdout; ]]
  .. [[open(']]
  .. cache_file
  .. [[', 'w').write(out); print(out, end='')" && echo __ok__]]
local cached_command = "if [ -n \"$(find "
  .. cache_file
  .. " -mmin -"
  .. max_age_minutes
  .. " 2>/dev/null)\" ]; then cat "
  .. cache_file
  .. " && echo __ok__; else "
  .. fetch_command
  .. "; fi"

local packages = {}

local function remove_rows()
  sbar.remove "/brew\\.outdated\\..*/"
end

local function fill_popup()
  remove_rows()
  if not popup.is_open(brew) then
    return
  end
  local shown = math.min(#packages, 10)
  for index = 1, shown do
    sbar.add("item", "brew.outdated." .. index, {
      position = "popup." .. brew.name,
      icon = { drawing = false },
      label = { string = packages[index], width = popup.width, align = "left" },
      background = { drawing = false },
    })
  end
  if #packages > shown then
    sbar.add("item", "brew.outdated.more", {
      position = "popup." .. brew.name,
      icon = { drawing = false },
      label = {
        string = "+" .. (#packages - shown) .. " more",
        color = theme.sections.text.muted,
        width = popup.width,
        align = "left",
      },
      background = { drawing = false },
    })
  end
end

local function apply(output)
  if type(output) ~= "string" or not output:find("__ok__", 1, true) then
    return
  end
  packages = {}
  for raw in output:gmatch "[^\r\n]+" do
    local line = raw:match "^%s*(.-)%s*$"
    if line ~= "" and line ~= "__ok__" then
      packages[#packages + 1] = line
    end
  end
  local count = #packages
  local color = count >= 10 and colors.alert or colors.icon
  brew:set {
    drawing = count > 0,
    icon = { color = color },
    label = { string = tostring(count), color = color },
  }
  if count == 0 then
    popup.close(brew)
  elseif popup.is_open(brew) then
    fill_popup()
  end
end

local function refresh(force)
  sbar.exec(force and fetch_command or cached_command, apply)
end

popup.attach(brew, {
  click = false,
  on_open = fill_popup,
  on_close = remove_rows,
})
popup.action(brew, "Refresh now", function()
  refresh(true)
end)

brew:subscribe("mouse.clicked", function(env)
  if env.BUTTON == "right" then
    refresh(true)
    return
  end
  popup.toggle(brew)
end)

brew:subscribe({ "routine", "system_woke" }, function()
  refresh(false)
end)

refresh(false)
