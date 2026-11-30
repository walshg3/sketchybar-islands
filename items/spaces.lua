local colors = require "colors"
colors = colors.sections
local icons = require "icons"
local icon_map = require "helpers.icon_map"

sbar.add("event", "aerospace_workspace_change")
sbar.add("event", "aerospace_focus_change")

-- SketchyBar can start before AeroSpace at login. Retry asynchronously so
-- the other items load while we wait for the workspace list. Give up after
-- MAX_WORKSPACE_ATTEMPTS (about a minute) so a missing AeroSpace doesn't
-- spawn a process every second forever; `sketchybar --reload` tries again.
local MAX_WORKSPACE_ATTEMPTS = 60

local function with_workspaces(callback, attempt)
  attempt = attempt or 1
  sbar.exec("aerospace list-workspaces --all 2>/dev/null", function(spaces)
    if type(spaces) ~= "string" or spaces:match "^%s*$" then
      if attempt >= MAX_WORKSPACE_ATTEMPTS then
        io.stderr:write("spaces: no AeroSpace workspaces after " .. attempt .. " attempts; giving up\n")
        return
      end
      -- A shell delay is safe before the event loop starts; sbar.delay is not.
      sbar.exec("sleep 1", function()
        with_workspaces(callback, attempt + 1)
      end)
      return
    end
    callback(spaces)
  end)
end

with_workspaces(function(spaces)
  local space_items = {}
  local order = {}

  for space_name in spaces:gmatch "[^\r\n]+" do
    local space = sbar.add("item", "left.space." .. space_name, {
      position = "left",
      icon = {
        string = space_name,
        color = colors.spaces.idle,
        padding_left = 6,
        padding_right = 4,
      },
      label = {
        font = "sketchybar-app-font-bg:Regular:14.0",
        string = " —",
        color = colors.spaces.glyph,
        y_offset = -1,
        padding_left = 0,
        padding_right = 8,
      },
      background = {
        drawing = false,
        color = colors.spaces.underline,
        height = 2,
        corner_radius = 1,
        y_offset = -14,
      },
      click_script = "aerospace workspace " .. space_name,
      padding_left = space_name == "1" and 0 or 2,
      padding_right = 0,
    })

    local function set_selected(selected)
      space:set {
        icon = { color = selected and colors.spaces.focused or colors.spaces.idle },
        background = { drawing = selected },
      }
    end

    space_items[space_name] = {
      item = space,
      set_selected = set_selected,
      label = " —",
    }
    order[#order + 1] = space_name
  end

  -- One `aerospace list-windows --all` per refresh for every workspace,
  -- instead of one query per workspace per event (11 items x 3 events was
  -- 22-33 spawns per switch). Events that land while a query is in flight
  -- set `dirty` and coalesce into a single follow-up query.
  local in_flight, dirty = false, false

  local function refresh_windows()
    if in_flight then
      dirty = true
      return
    end
    in_flight = true
    sbar.exec("aerospace list-windows --all --format '%{workspace}|%{app-name}' 2>/dev/null", function(windows)
      local lines = {}
      if type(windows) == "string" then
        for ws, app in windows:gmatch "([^|\r\n]+)|([^\r\n]*)" do
          local icon = icon_map[app] or icon_map["default"]
          lines[ws] = (lines[ws] or "") .. " " .. icon
        end
      end

      local changed = {}
      for name, entry in pairs(space_items) do
        local label = lines[name] or " —"
        if label ~= entry.label then
          entry.label = label
          changed[#changed + 1] = entry
        end
      end
      if #changed > 0 then
        sbar.animate("tanh", 10, function()
          for _, entry in ipairs(changed) do
            entry.item:set { label = entry.label }
          end
        end)
      end

      in_flight = false
      if dirty then
        dirty = false
        refresh_windows()
      end
    end)
  end

  -- Subscribe once, on a single always-drawn item, so each event fires one
  -- handler rather than one per workspace.
  local observer = space_items[order[1]].item
  observer:subscribe("aerospace_workspace_change", function(env)
    for name, entry in pairs(space_items) do
      entry.set_selected(env.FOCUSED_WORKSPACE == name)
    end
    refresh_windows()
  end)
  observer:subscribe({ "aerospace_focus_change", "space_windows_change" }, refresh_windows)
  refresh_windows()

  -- Restore visual order (async-created spaces land after mode/menus) and
  -- rebuild the left island so the bracket picks up the new members. One
  -- shell invocation so the moves and the bracket rebuild stay ordered.
  local move_command = "sketchybar"
  for space_name in spaces:gmatch "[^\r\n]+" do
    move_command = move_command .. " --move left.space." .. space_name .. " before left.menus_toggle"
  end
  sbar.exec(move_command .. require("helpers.islands").refresh_command "left")

  sbar.exec("aerospace list-workspaces --focused", function(focused)
    focused = focused:match("^%s*(.-)%s*$")
    for name, item in pairs(space_items) do
      item.set_selected(name == focused)
    end
  end)
end)

local spaces_indicator = sbar.add("item", "left.menus_toggle", {
  position = "left",
  icon = {
    padding_left = 6,
    padding_right = 8,
    string = icons.switch.on,
    color = colors.accent,
  },
  label = {
    drawing = false,
  },
  padding_left = 0,
  padding_right = 4,
})

spaces_indicator:subscribe("swap_menus_and_spaces", function()
  local currently_on = spaces_indicator:query().icon.value == icons.switch.on
  spaces_indicator:set {
    icon = currently_on and icons.switch.off or icons.switch.on,
  }
end)

spaces_indicator:subscribe("mouse.clicked", function()
  sbar.trigger "swap_menus_and_spaces"
end)
