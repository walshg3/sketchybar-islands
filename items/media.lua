local icons = require "icons"
local colors = require "colors"
local display = require "helpers.display"
local popup = require "helpers.popup"

local media_colors = colors.sections.media
local paused_color = colors.sections.text.muted

-- nowplaying-cli reads the system Now Playing session (MediaRemote), so it
-- works for any player (Spotify, Music, browsers) and, unlike
-- `tell application "Spotify"`, can never launch or relaunch an app.
-- One ~10ms process per poll; `--json` output arrives as a Lua table.
local nowplaying = "/opt/homebrew/bin/nowplaying-cli"
local query_command = nowplaying .. " get --json title artist playbackRate 2>/dev/null"

local function trim(value)
  return (type(value) == "string" and value or ""):gsub("^%s+", ""):gsub("%s+$", "")
end

display.mode(function(mode)
  local current_track = nil
  local update_generation = 0
  -- Wide (ultrawide) mode has room to expand the track text inline. In notch
  -- mode the item hugs the notch's left edge and expanding leftward runs over
  -- the left island, so the text lives in the popup below the bar instead.
  local inline = mode == "wide"
  -- Set when a new track opened the popup on its own; hover/click clears it
  -- so the auto-close timer leaves a popup the user is using alone.
  local auto_opened = false

  local media_playback = sbar.add("item", "center.media", {
    position = mode == "wide" and "center" or "q",
    drawing = false,
    updates = true,
    update_freq = 3,
    icon = {
      string = icons.music,
      color = media_colors.icon,
      padding_left = 8,
      padding_right = 6,
    },
    label = {
      drawing = inline,
      string = "",
      width = 0,
      max_chars = 45,
      color = media_colors.label,
      padding_right = 8,
    },
  })

  local update

  -- Notch mode: track text as the first popup row, ahead of the controls.
  local title = nil
  if not inline then
    title = sbar.add("item", "media_popup.title", {
      position = "popup." .. media_playback.name,
      icon = { drawing = false },
      label = {
        string = "",
        max_chars = 45,
        color = media_colors.label,
        padding_left = 8,
        padding_right = 10,
      },
      background = { drawing = false },
    })
  end

  local function control_button(icon, command)
    local button = sbar.add("item", {
      position = "popup." .. media_playback.name,
      padding_left = 6,
      padding_right = 6,
      icon = { string = icon },
      label = { drawing = false },
      background = { drawing = false },
    })
    button:subscribe("mouse.clicked", function()
      sbar.exec(nowplaying .. " " .. command)
      sbar.delay(0.4, function()
        update()
      end)
    end)
    return button
  end

  control_button(icons.media.back, "previous")
  control_button(icons.media.play_pause, "togglePlayPause")
  control_button(icons.media.forward, "next")

  local function collapse()
    if not inline then
      return
    end
    sbar.animate("tanh", 30, function()
      media_playback:set { label = { width = 0 } }
    end)
  end

  local function expand()
    if not inline then
      auto_opened = false
      popup.open(media_playback)
      return
    end
    sbar.animate("tanh", 30, function()
      media_playback:set { label = { width = "dynamic" } }
    end)
  end

  popup.attach(media_playback, {
    horizontal = true,
    -- In notch mode the item hugs the notch's left edge; a centered popup
    -- bleeds under the notch, so open it leftward instead.
    align = mode == "wide" and "center" or "right",
    on_close = collapse,
  })

  -- The center island is created here (not items/init.lua) because an empty
  -- regex bracket is dropped at creation, and center.media is async-created.
  require("helpers.islands").make "center"

  local function hide()
    popup.close(media_playback)
    current_track = nil
    media_playback:set {
      drawing = false,
      label = { string = "", width = 0 },
    }
  end

  update = function()
    update_generation = update_generation + 1
    local generation = update_generation

    sbar.exec(query_command, function(info)
      if generation ~= update_generation then
        return
      end
      if type(info) ~= "table" then
        hide()
        return
      end

      local track = trim(info.title)
      local artist = trim(info.artist)
      if track == "" or track == "null" then
        -- Nothing loaded in any player.
        hide()
        return
      end

      local playing = (tonumber(info.playbackRate) or 0) > 0
      local text = artist ~= "" and artist ~= "null" and (artist .. " - " .. track) or track
      local is_new_track = text ~= current_track
      current_track = text
      -- Paused stays visible (dimmed icon) so it can be resumed from the popup.
      media_playback:set {
        drawing = true,
        icon = { string = icons.music, color = playing and media_colors.icon or paused_color },
        label = { string = text },
      }
      if title then
        title:set { label = { string = text } }
      end

      if is_new_track and playing then
        if inline then
          expand()
          sbar.delay(5, function()
            if not popup.is_open(media_playback) and current_track == text then
              collapse()
            end
          end)
        elseif not popup.any_open() then
          -- Announce the new track briefly without stealing another popup.
          popup.open(media_playback)
          auto_opened = true
          sbar.delay(5, function()
            if auto_opened and current_track == text then
              auto_opened = false
              popup.close(media_playback)
            end
          end)
        end
      end
    end)
  end

  media_playback:subscribe("routine", update)
  media_playback:subscribe("mouse.entered", expand)
  media_playback:subscribe("mouse.exited", function()
    if inline and not popup.is_open(media_playback) then
      collapse()
    end
  end)

  update()
end)
