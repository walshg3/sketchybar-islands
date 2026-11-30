local icons = require "icons"
local theme = require "colors"
local colors = theme.sections.widgets.messages

local messages = sbar.add("item", "right.messages", {
  position = "right",
  drawing = false,
  updates = true, -- default when_shown never wakes a hidden item
  icon = {
    color = colors.icon,
    string = icons.message,
  },
  label = { string = "", color = colors.icon },
  background = { drawing = false },
  update_freq = 30,
  click_script = "open -a 'Messages'",
})

-- The predicate matches Messages' own partial index
-- message_idx_unread_incoming_msgs_unsorted exactly, so SQLite searches that
-- index instead of scanning the whole (~600MB) message table; `text != ''`
-- is then checked on the handful of matching rows only. Read-only open so
-- the bar never takes a write lock on Messages' database.
-- Requires Full Disk Access for the SketchyBar process.
local unread_query = [[sqlite3 -readonly ~/Library/Messages/chat.db "SELECT COUNT(*) FROM message ]]
  .. [[WHERE is_read = 0 AND is_from_me = 0 AND item_type = 0 AND is_finished = 1 ]]
  .. [[AND is_system_message = 0 AND text != ''" 2>/dev/null]]

local function update()
  sbar.exec(unread_query, function(output)
    local count = tonumber(type(output) == "string" and output:match "%d+" or output) or 0
    messages:set {
      drawing = count > 0,
      label = { string = count > 99 and "99+" or tostring(count) },
    }
  end)
end

messages:subscribe({ "routine", "system_woke" }, update)
update()
