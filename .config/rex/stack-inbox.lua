-- Stack Inbox: open PRs and review requests grouped into Graphite stacks,
-- drawn by the gh stack-inbox extension in a floating layer.
--
-- One inbox at a time. The action opens it, minimizes it when it has focus,
-- shows it again when it is minimized or behind, and brings it over, still
-- running, when it is in another tab or session.

local LABEL = "Stack Inbox"
local BOUNDS = { 0.08, 0.08, 0.84, 0.84 }
local SHELL = "com.superlogical.terminal.shell"

local function call(method, params)
  local result, err = rex.call(method, params)
  if not result then error(method .. ": " .. tostring(err)) end
  return result
end

local function find_inboxes(here)
  local found = {}
  for _, session in ipairs(call("session.list", {}).sessions or {}) do
    local view = call("session.view", { session_id = session.session_id })
    for _, window in ipairs(view.windows or {}) do
      for _, layer in ipairs(window.layers or {}) do
        for _, block in ipairs(layer.blocks or {}) do
          if block.label == LABEL then
            local inbox = {
              session_id = session.session_id,
              window_id = window.window_id,
              active_window_id = view.active_window_id,
              layer = layer,
              block_id = block.block_id,
            }
            -- The one in this session wins over older copies elsewhere.
            if session.session_id == here then
              table.insert(found, 1, inbox)
            else
              table.insert(found, inbox)
            end
          end
        end
      end
    end
  end
  return found
end

local function window_of(session_id, block_id)
  local view = call("session.view", { session_id = session_id })
  for _, window in ipairs(view.windows or {}) do
    for _, layer in ipairs(window.layers or {}) do
      for _, block in ipairs(layer.blocks or {}) do
        if block.block_id == block_id then return window.window_id end
      end
    end
  end
  return view.active_window_id
end

local function close(inbox)
  if inbox.layer.kind == "tiled" then
    call("block.close", { session_id = inbox.session_id, block_id = inbox.block_id })
  else
    call("session.close_layer", { session_id = inbox.session_id, layer_id = inbox.layer.layer_id })
  end
end

local function open_new(ctx, window_id)
  call("session.new_layer", {
    session_id = ctx.session_id,
    window_id = window_id,
    bounds = BOUNDS,
    focus = true,
    layout = rex.layout.block{
      flavor = SHELL,
      label = LABEL,
      options = { command = { "gh", "stack-inbox" } },
    },
  })
end

-- A window moves between sessions, a block does not, so the inbox rides over
-- in a tab of its own that closes once the inbox leaves it.
local function carry_to_session(inbox, to_session_id)
  local holder = call("session.new_window", {
    session_id = inbox.session_id,
    focus = false,
    window_label = LABEL,
    layout = rex.layout.block{ flavor = SHELL, label = LABEL .. " (moving)" },
  })
  local placeholder = holder.block_ids[1]
  call("session.move_block", {
    session_id = inbox.session_id,
    block_id = inbox.block_id,
    anchor_block_id = placeholder,
  })
  call("block.close", { session_id = inbox.session_id, block_id = placeholder })
  call("session.transfer_window", {
    session_id = inbox.session_id,
    window_id = holder.window_id,
    to_session_id = to_session_id,
    focus = false,
  })
  -- Moving the inbox made the holder the active tab there; give it back.
  if inbox.active_window_id and inbox.active_window_id ~= inbox.window_id then
    pcall(rex.call, "session.focus_window", { session_id = inbox.session_id, window_id = inbox.active_window_id })
  end
end

local function bring_here(inbox, ctx)
  if inbox.session_id ~= ctx.session_id then
    carry_to_session(inbox, ctx.session_id)
  end
  call("session.move_block", {
    session_id = ctx.session_id,
    block_id = inbox.block_id,
    anchor_block_id = ctx.block_id,
  })
  local floated = call("session.float_block", {
    session_id = ctx.session_id,
    block_id = inbox.block_id,
    bounds = BOUNDS,
  })
  call("session.set_layer_state", {
    session_id = ctx.session_id,
    layer_id = floated.layer_id,
    state = "normal",
    focus = true,
  })
end

rex.action{
  name = "stack_inbox",
  title = "Stack Inbox",
  description = "Your open PRs and the PRs awaiting your review, grouped into Graphite stacks.",
  category = "GitHub",
  keywords = "graphite stacks pull requests reviews inbox",
  run = function(ctx)
    -- Reading or changing another session needs this connection attached to it.
    call("session.attach_all", { event_scope = "session" })
    local here = window_of(ctx.session_id, ctx.block_id)
    local inboxes = find_inboxes(ctx.session_id)
    for index = #inboxes, 2, -1 do
      close(inboxes[index])
    end
    local inbox = inboxes[1]
    if not inbox then
      open_new(ctx, here)
    elseif inbox.session_id ~= ctx.session_id or inbox.window_id ~= here or inbox.layer.kind == "tiled" then
      if inbox.block_id == ctx.block_id then return end
      bring_here(inbox, ctx)
    elseif inbox.layer.state ~= "minimized" and inbox.block_id == ctx.block_id then
      call("session.set_layer_state", {
        session_id = ctx.session_id,
        layer_id = inbox.layer.layer_id,
        state = "minimized",
      })
    else
      call("session.set_layer_state", {
        session_id = ctx.session_id,
        layer_id = inbox.layer.layer_id,
        state = "normal",
        focus = true,
      })
    end
  end,
}
