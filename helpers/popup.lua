-- Shared popup behaviour and styling for bar items.
--
-- * One popup open at a time: opening one closes whichever was open.
-- * Every popup closes when the mouse leaves the item and its popup
--   (mouse.exited.global).
-- * One set of geometry (y_offset, row widths) instead of per-widget magic
--   numbers. Background/border come from the popup defaults in default.lua.
--
-- Open state is tracked here in Lua, so callers never need a
-- `:query().popup.drawing` round trip.

local colors = require("colors").sections

local M = {
  y_offset = 4,
  width = 250,
  key_width = 110,
  value_width = 140,
  row_height = 26,
}

local registry = {}
local open_name = nil

function M.is_open(item)
  return open_name == item.name
end

function M.any_open()
  return open_name ~= nil
end

function M.close(item)
  if open_name ~= item.name then
    return
  end
  open_name = nil
  item:set { popup = { drawing = false } }
  local entry = registry[item.name]
  if entry and entry.on_close then
    entry.on_close()
  end
end

function M.close_all()
  if open_name and registry[open_name] then
    M.close(registry[open_name].item)
  end
end

function M.open(item)
  if open_name == item.name then
    return
  end
  M.close_all()
  open_name = item.name
  item:set { popup = { drawing = true } }
  local entry = registry[item.name]
  if entry and entry.on_open then
    entry.on_open()
  end
end

function M.toggle(item)
  if M.is_open(item) then
    M.close(item)
  else
    M.open(item)
  end
end

-- Register an item as a popup owner. opts:
--   align       popup alignment (default "center")
--   horizontal  lay rows out horizontally (default false)
--   on_open     called after the popup is shown (fill rows here)
--   on_close    called after the popup is hidden (remove dynamic rows here)
--   click       false to skip the default left-click toggle (caller handles it)
function M.attach(item, opts)
  opts = opts or {}
  registry[item.name] = {
    item = item,
    on_open = opts.on_open,
    on_close = opts.on_close,
  }
  item:set {
    popup = {
      align = opts.align or "center",
      horizontal = opts.horizontal or false,
      y_offset = M.y_offset,
      height = M.row_height,
    },
  }
  item:subscribe("mouse.exited.global", function()
    M.close(item)
  end)
  if opts.click ~= false then
    item:subscribe("mouse.clicked", function()
      M.toggle(item)
    end)
  end
  return item
end

-- A key/value row in `parent`'s popup. Returns the row item; update its
-- value with row:set { label = "..." }.
function M.row(parent, key, opts)
  opts = opts or {}
  local config = {
    position = "popup." .. parent.name,
    icon = {
      string = key,
      color = opts.key_color or colors.text.secondary,
      width = opts.key_width or M.key_width,
      align = "left",
    },
    label = {
      string = opts.value or "--",
      color = opts.value_color or colors.text.primary,
      width = opts.value_width or M.value_width,
      align = "right",
    },
    background = { drawing = false },
    click_script = opts.click_script,
  }
  if opts.name then
    return sbar.add("item", opts.name, config)
  end
  return sbar.add("item", config)
end

-- A full-width clickable action row (e.g. "Open Activity Monitor"). `action`
-- is a shell command or a Lua function; the popup closes after it runs.
function M.action(parent, text, action)
  local row = sbar.add("item", {
    position = "popup." .. parent.name,
    icon = { drawing = false },
    label = {
      string = text,
      color = colors.accent,
      width = M.key_width + M.value_width,
      align = "center",
    },
    background = { drawing = false },
  })
  row:subscribe("mouse.clicked", function()
    M.close(parent)
    if type(action) == "function" then
      action()
    else
      sbar.exec(action)
    end
  end)
  return row
end

return M
