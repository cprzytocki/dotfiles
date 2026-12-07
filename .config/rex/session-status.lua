-- Snapshot of the same OSC 7501 records used by Rex's agent indicators.
-- Attention takes priority when a session has several panes or task records.
local priorities = { idle = 0, done = 1, working = 2, blocked = 3, error = 4 }
local dots = { idle = "⚪", unknown = "⚪", done = "🟢", working = "🔵", blocked = "🟡", error = "🔴" }
local status = {}

function status.read(session_id)
  local blocks = rex.call("session.list_blocks", { session_id = session_id })
  if not blocks then return "unknown" end
  local state, incomplete = "idle", false
  for _, block in ipairs(blocks.blocks or {}) do
    if block.creator_name == "com.superlogical.terminal" and block.block_id then
      local result = rex.call("com.superlogical.terminal.program_status", {
        session_id = session_id,
        block_id = block.block_id,
        args = {},
      })
      if result then
        for _, record in ipairs(result.records or {}) do
          local candidate = priorities[record.state] and record.state or "idle"
          if priorities[candidate] > priorities[state] then state = candidate end
        end
      else
        -- Closed panes, older servers, and unavailable remote panes stay neutral.
        incomplete = true
      end
    end
  end
  if incomplete and state == "idle" then return "unknown" end
  return state
end

function status.marker(session_id)
  return dots[status.read(session_id)]
end

return status
