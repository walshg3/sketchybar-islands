-- AI coding agent activity (Claude Code, Codex) across T3 Code, terminals
-- and Rex. Driven by the `agent_status` event that helpers/agent_status.sh
-- fires from the agents' hooks:
--
--   AGENT=claude|codex STATE=working|waiting|done|end SESSION=<id>
--   HOST=<bundle id> PROJECT=<cwd basename> SEQ=<epoch seconds, sub-second>
--
-- Hidden when no session is tracked. Waiting (needs Greg: permission prompt,
-- question) wins over working, which wins over done. Click for a popup of
-- sessions (a row focuses its host app); right click jumps to the most
-- urgent session.

local theme = require "colors"
local popup = require "helpers.popup"
local colors = theme.sections.agents

local config_dir = os.getenv "CONFIG_DIR" or (os.getenv "HOME" .. "/.config/sketchybar")
local hook = config_dir .. "/helpers/agent_status.sh"

local glyphs = {
  working = "􀆿", -- sparkles
  waiting = "􀉼", -- hand.raised.fill
  done = "􀁣", -- checkmark.circle.fill
}

-- Seconds without an update before a session is dropped (crashed sessions,
-- missed SessionEnd).
local ttl = {
  working = 30 * 60,
  waiting = 120 * 60,
  done = 10 * 60,
}
local tombstone_ttl = 10 * 60

local hosts = {
  ["com.t3tools.t3code"] = "T3 Code",
  ["com.mitchellh.ghostty"] = "Ghostty",
  ["com.superlogical.rex"] = "Rex",
  ["com.openai.codex"] = "Codex app",
  ["com.apple.Terminal"] = "Terminal",
  ["com.googlecode.iterm2"] = "iTerm",
  ["com.microsoft.VSCode"] = "VS Code",
}

local rank = { waiting = 1, working = 2, done = 3 }

sbar.add("event", "agent_status")

local agents = sbar.add("item", "right.agents", {
  position = "right",
  drawing = false,
  updates = true, -- default when_shown never wakes a hidden item
  update_freq = 60,
  icon = { string = glyphs.working, color = colors.working },
  label = { drawing = false, color = colors.waiting },
  background = { drawing = false },
})

local sessions = {} -- key -> { agent, session, state, host, project, seq, updated }
local ended = {} -- key -> { seq, at }: drops late events after SessionEnd
local last_waiting = 0

local function shell_quote(value)
  return "'" .. tostring(value):gsub("'", "'\\''") .. "'"
end

local function host_name(bundle)
  if not bundle or bundle == "" then
    return "?"
  end
  return hosts[bundle] or bundle:match "([^.]+)$" or bundle
end

local function age(seconds)
  if seconds < 60 then
    return "now"
  elseif seconds < 3600 then
    return math.floor(seconds / 60) .. "m"
  end
  return math.floor(seconds / 3600) .. "h"
end

local function sorted_sessions()
  local list = {}
  for _, s in pairs(sessions) do
    list[#list + 1] = s
  end
  table.sort(list, function(a, b)
    if rank[a.state] ~= rank[b.state] then
      return rank[a.state] < rank[b.state]
    end
    return a.seq > b.seq
  end)
  return list
end

local function focus(s)
  if not s or not s.host or s.host == "" then
    return
  end
  sbar.exec(shell_quote(hook) .. " --focus " .. shell_quote(s.host) .. " " .. shell_quote(s.project or ""))
end

local function remove_rows()
  sbar.remove "/agents\\.row\\..*/"
end

local function fill_popup()
  remove_rows()
  if not popup.is_open(agents) then
    return
  end
  local now = os.time()
  for index, s in ipairs(sorted_sessions()) do
    local project = s.project ~= "" and s.project or "?"
    if #project > 20 then
      project = project:sub(1, 19) .. "…"
    end
    local row = sbar.add("item", "agents.row." .. index, {
      position = "popup." .. agents.name,
      scroll_texts = false,
      icon = {
        string = glyphs[s.state] .. "  " .. project,
        color = colors[s.state],
        width = 185,
        align = "left",
      },
      label = {
        string = s.agent .. " · " .. host_name(s.host) .. " · " .. age(now - s.updated),
        color = theme.sections.text.secondary,
        width = 165,
        align = "right",
      },
      background = { drawing = false },
    })
    row:subscribe("mouse.clicked", function()
      popup.close(agents)
      focus(s)
    end)
  end
end

local function render()
  local counts = { working = 0, waiting = 0, done = 0 }
  for _, s in pairs(sessions) do
    counts[s.state] = counts[s.state] + 1
  end
  local total = counts.working + counts.waiting + counts.done

  if total == 0 then
    agents:set { drawing = false }
    popup.close(agents)
    last_waiting = 0
    return
  end

  local state = counts.waiting > 0 and "waiting" or counts.working > 0 and "working" or "done"
  local count = counts[state]
  -- Waiting always shows its count (sessions blocked on Greg); the others
  -- only when more than one.
  local show_count = state == "waiting" or count > 1
  agents:set {
    drawing = true,
    icon = { string = glyphs[state], color = colors[state] },
    label = { drawing = show_count, string = tostring(count), color = colors[state] },
  }

  if counts.waiting > last_waiting then
    agents:set { icon = { y_offset = 4 } }
    sbar.animate("sin", 20, function()
      agents:set { icon = { y_offset = 0 } }
    end)
  end
  last_waiting = counts.waiting

  if popup.is_open(agents) then
    fill_popup()
  end
end

local function expire()
  local now = os.time()
  for key, s in pairs(sessions) do
    if now - s.updated > (ttl[s.state] or ttl.working) then
      sessions[key] = nil
    end
  end
  for key, t in pairs(ended) do
    if now - t.at > tombstone_ttl then
      ended[key] = nil
    end
  end
end

agents:subscribe("agent_status", function(env)
  local agent = env.AGENT or "agent"
  local id = env.SESSION or ""
  local state = env.STATE or ""
  if id == "" or (state ~= "end" and not rank[state]) then
    return
  end
  local key = agent .. ":" .. id
  local seq = tonumber(env.SEQ) or 0
  -- Triggers run detached in the hook, so drop anything older than what we
  -- already applied (e.g. a Stop arriving after its SessionEnd).
  if ended[key] and seq <= ended[key].seq then
    return
  end
  local s = sessions[key]
  if s and seq > 0 and seq < s.seq then
    return
  end

  if state == "end" then
    sessions[key] = nil
    ended[key] = { seq = seq, at = os.time() }
  else
    s = s or { agent = agent, session = id }
    s.state = state
    s.seq = seq
    s.updated = os.time()
    if env.HOST and env.HOST ~= "" then
      s.host = env.HOST
    end
    if env.PROJECT and env.PROJECT ~= "" then
      s.project = env.PROJECT
    end
    s.project = s.project or ""
    sessions[key] = s
  end
  render()
end)

agents:subscribe({ "routine", "system_woke" }, function()
  expire()
  render()
end)

popup.attach(agents, {
  click = false,
  align = "right",
  on_open = fill_popup,
  on_close = remove_rows,
})

agents:subscribe("mouse.clicked", function(env)
  if env.BUTTON == "right" then
    popup.close(agents)
    focus(sorted_sessions()[1])
    return
  end
  popup.toggle(agents)
end)
