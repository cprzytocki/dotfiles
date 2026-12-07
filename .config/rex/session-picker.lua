-- Native replacement for tmux's leader-k / sesh / fzf popup.
-- Presets migrated from ~/.config/sesh/sesh.toml; edit them here for Rex.
-- Leader-k opens compact results; leader-Shift-K opens the separate source menu.
local user_home = assert(os.getenv("HOME"))
local presets = {
  { name = "Downloads 📥", title = "Downloads", path = user_home .. "/Downloads", startup = "ls" },
  { name = "tmux config", path = user_home, startup = "hx .tmux.conf" },
}
local default_startup = "hx ."
local session_status = require("session-status")

local function short_path(path)
  if path == user_home then return "~" end
  if path:sub(1, #user_home + 1) == user_home .. "/" then
    return "~" .. path:sub(#user_home + 1)
  end
  return path
end

local function normalize(path)
  if path == "~" then path = user_home end
  if path:sub(1, 2) == "~/" then path = user_home .. path:sub(2) end
  if path:sub(1, 1) ~= "/" then error("Enter an absolute path or ~/folder") end
  if path ~= "/" then path = path:gsub("/+$", "") end
  return path
end

local function sessions()
  local result, err = rex.call("session.list")
  if not result then error(err) end
  return result.sessions or {}
end

local function select_session(id)
  rex.client.queue("session.select", { session_id = id })
end

local function open_directory(entry)
  local path = normalize(entry.path)
  -- Rex otherwise silently falls back to home for nonexistent directories.
  local directory = rex.exec({ "/bin/test", "-d", path }, { timeout = 5 })
  if not directory or not directory.ok then error("Directory does not exist: " .. path) end
  local label = entry.name or short_path(path)
  for _, session in ipairs(sessions()) do
    if session.label == label then
      select_session(session.session_id)
      return
    end
  end
  if #label > 128 then error("Folder name is too long for a Rex session label") end
  local created, err = rex.call("session.create", {
    label = label,
    initial_windows = {{
      window_label = entry.name or path:match("([^/]+)$") or "/",
      layout = rex.layout.block{
        flavor = "com.superlogical.terminal.shell",
        options = {
          cwd = path,
          initial_input = (entry.startup or default_startup) .. "\n",
        },
      },
    }},
  })
  if not created then error(err) end
  select_session(created.session_id)
end

local sources = {
  { "all", "All", "Sessions, saved configs, and recent folders" },
  { "sessions", "Sessions", "Running Rex sessions" },
  { "configs", "Configs", "Saved session presets" },
  { "recent", "Recent folders", "Your zoxide history" },
  { "find", "Find folders", "Search home, including hidden folders, two levels deep" },
  { "close", "Close session", "Choose a Rex session to close" },
}

local function build_items(source, ctx)
  local items, entries, seen = {}, {}, {}
  local function add(entry, item)
    if #items >= 2000 or entries[item.id] then return end
    entries[item.id] = entry
    table.insert(items, item)
  end
  if source == "all" or source == "sessions" or source == "close" then
    for _, session in ipairs(sessions()) do
      local title = session.label
      for _, preset in ipairs(presets) do
        if title == preset.name then title = preset.title or title; break end
      end
      add({ session_id = session.session_id }, {
        id = session.session_id, title = session_status.marker(session.session_id) .. " " .. title,
        subtitle = source == "close" and "Close this session and all its panes" or nil,
      })
    end
  end
  if source == "all" or source == "configs" then
    for index, preset in ipairs(presets) do
      seen[preset.path] = true
      add(preset, {
        id = "config:" .. index, title = preset.title or preset.name,
        subtitle = short_path(preset.path),
      })
    end
  end
  if source == "all" or source == "recent" or source == "find" then
    local argv = source == "find"
      and { "/opt/homebrew/bin/fd", "-H", "-d", "2", "-t", "d", "-E", ".Trash", "-0", ".", user_home }
      or { "/opt/homebrew/bin/zoxide", "query", "-l" }
    local result, err = rex.exec(argv, { timeout = 5 })
    if result and result.ok then
      local pattern = source == "find" and "[^%z]+" or "[^\r\n]+"
      for raw_path in result.stdout:gmatch(pattern) do
        local path = normalize(raw_path)
        if not seen[path] then
          seen[path] = true
          add({ path = path }, {
            id = "dir:" .. path, title = short_path(path),
          })
        end
      end
    else
      -- Sessions and configs remain usable if a directory source is unavailable.
      add({ problem = err or (result and result.stderr) or "Directory lookup failed" }, {
        id = "source_error", title = "Directory source unavailable",
        subtitle = "Select for details; other sources are still available",
      })
    end
  end
  return items, entries
end

local function pick(options)
  local chosen, why, detail = rex.ui.pick(options)
  if chosen == nil and why ~= "cancelled" and why ~= "timeout" then
    error("Picker: " .. tostring(why) .. " " .. (detail or ""))
  end
  return chosen
end

local function choose_source()
  local items = {}
  for _, mode in ipairs(sources) do
    table.insert(items, {
      id = mode[1], title = mode[2], subtitle = mode[3],
    })
  end
  return pick{
    title = "Session sources",
    placeholder = "Choose a source",
    items = items,
  }
end

local function run_picker(ctx, args)
  local source = args.source or "all"
  local valid = false
  for _, mode in ipairs(sources) do if mode[1] == source then valid = true end end
  if not valid then error("Unknown picker source: " .. source) end
  local items, entries = build_items(source, ctx)
  local chosen = pick{
    title = "Sessions & Projects · " .. source,
    placeholder = source == "close" and "Choose a session to close" or "Filter or type ~/folder",
    items = items,
    allow_other = source ~= "close",
  }
  if chosen == nil then return end
  if type(chosen) == "table" then
    open_directory({ path = chosen.text })
    return
  end
  local entry = assert(entries[chosen], "Unknown picker item")
  if entry.problem then error(entry.problem) end
  if entry.session_id then
    select_session(entry.session_id)
    if source == "close" then rex.client.queue("session.close") end
  else
    open_directory(entry)
  end
end

rex.action{
  name = "native_session_picker",
  title = "Sessions & Projects…",
  description = "Switch Rex sessions or open saved configs, zoxide folders, and directories.",
  category = "Session",
  keywords = "sesh project directory zoxide find leader k",
  args = { source = "string?" },
  run = run_picker,
}

rex.action{
  name = "native_session_sources",
  title = "Sessions & Projects: Choose Source…",
  category = "Session",
  keywords = "sesh filter source configs zoxide folders close",
  run = function(ctx)
    local source = choose_source()
    if source then run_picker(ctx, { source = source }) end
  end,
}
