local theme = require "colors"
local colors = theme.sections.widgets.volume
local icons = require "icons"
local popup = require "helpers.popup"

local popup_width = popup.width
local device_color = theme.sections.text.secondary
local selected_device_color = theme.sections.accent

local function shell_escape(s)
  return "'" .. s:gsub("'", "'\\''") .. "'"
end

local volume = sbar.add("item", "right.volume", {
  position = "right",
  icon = { color = colors.icon },
  label = { drawing = false },
  background = { drawing = false },
})

local volume_slider = sbar.add("slider", popup_width, {
  position = "popup." .. volume.name,
  slider = {
    highlight_color = colors.slider.highlight,
    background = {
      height = 12,
      corner_radius = 6,
      color = colors.slider.bg,
      border_color = colors.slider.border,
      border_width = 2,
    },
    knob = { drawing = false },
  },
  background = { drawing = false },
  click_script = 'osascript -e "set volume output volume $PERCENTAGE"',
})

volume:subscribe("volume_change", function(env)
  local icon = icons.volume._0
  local level = tonumber(env.INFO) or 0

  if level > 60 then
    icon = icons.volume._100
  elseif level > 30 then
    icon = icons.volume._66
  elseif level > 10 then
    icon = icons.volume._33
  elseif level > 0 then
    icon = icons.volume._10
  end

  volume:set { icon = icon }
  volume_slider:set { slider = { percentage = level } }
end)

local function remove_devices()
  sbar.remove "/volume\\.device\\..*/"
end

local function load_devices()
  sbar.exec("SwitchAudioSource -t output -c", function(result)
    local current_device = type(result) == "string" and result:match "([^\r\n]+)" or ""
    sbar.exec("SwitchAudioSource -a -t output", function(available)
      if not popup.is_open(volume) or type(available) ~= "string" then
        return
      end
      remove_devices()
      local counter = 0

      for device in available:gmatch "[^\r\n]+" do
        local color = device == current_device and selected_device_color or device_color
        sbar.add("item", "volume.device." .. counter, {
          position = "popup." .. volume.name,
          width = popup_width,
          align = "center",
          label = { string = device, color = color },
          background = { drawing = false },
          click_script = "SwitchAudioSource -s "
            .. shell_escape(device)
            .. " && sketchybar --set /volume\\.device\\..*/ label.color="
            .. device_color
            .. " --set $NAME label.color="
            .. selected_device_color,
        })
        counter = counter + 1
      end
    end)
  end)
end

popup.attach(volume, {
  click = false,
  on_open = load_devices,
  on_close = remove_devices,
})

-- Left click toggles the slider/device popup; right click opens Sound settings.
volume:subscribe("mouse.clicked", function(env)
  if env.BUTTON == "right" then
    popup.close(volume)
    sbar.exec "open /System/Library/PreferencePanes/Sound.prefpane"
    return
  end
  popup.toggle(volume)
end)

volume:subscribe("mouse.scrolled", function(env)
  local delta = tonumber(env.SCROLL_DELTA) or 0
  sbar.exec('osascript -e "set volume output volume (output volume of (get volume settings) + ' .. delta .. ')"')
end)
