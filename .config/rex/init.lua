-- tmux prefix bindings, translated and verified in the migration instructions.
rex.bind("ctrl+a>c", "client.tab.new")
rex.bind("ctrl+a>x", "close_pane_or_tab")
rex.bind("ctrl+a>enter", "pane.zoom")
rex.bind("ctrl+a>ctrl+a", "pane.send_key", { key = "ctrl+a" })
rex.bind("ctrl+a>shift+\\", "pane.split", { direction = "down" })
rex.bind("ctrl+a>-", "pane.split", { direction = "right" })
rex.bind("ctrl+a>r", "client.config.reload")

-- Tab picker and navigation.
rex.bind("ctrl+a>w", "pane.go_to")
rex.bind("ctrl+a>n", "client.tab.next")
rex.bind("ctrl+a>p", "client.tab.previous")
for index = 1, 9 do
  rex.bind("ctrl+a>" .. index, "client.tab.goto", { index = index })
end

-- Move between panes; Ctrl+arrows after the leader resize by 5 percent.
for _, direction in ipairs({ "left", "right", "up", "down" }) do
  rex.bind("ctrl+a>" .. direction, "pane.focus", { direction = direction })
  rex.bind("ctrl+a>ctrl+" .. direction, "pane.resize", {
    direction = direction,
    amount = 5,
  })
end

-- User decision: clear with Cmd+K; open the native sesh-style picker with leader K.
rex.bind("cmd+k", "com.superlogical.terminal.clear")
require("session-picker")
rex.bind("ctrl+a>k", "native_session_picker")
rex.bind("ctrl+a>shift+k", "native_session_sources")

-- Session picker, moved off cmd+k (which clears the terminal, line 28).
rex.bind("shift+cmd+k", "session.switch")

require("stack-inbox")
rex.bind("ctrl+a>g", "stack_inbox")

-- Close the focused pane, or the tab when it is the last pane.
rex.action({
  name = "close_pane_or_tab",
  title = "Close Pane or Tab",
  run = function(ctx)
    local view, err = rex.call("session.view", { session_id = ctx.session_id })
    if not view then error(err) end
    for _, window in ipairs(view.windows or {}) do
      local count, contains_focused = 0, false
      for _, layer in ipairs(window.layers or {}) do
        for _, block in ipairs(layer.blocks or {}) do
          count = count + 1
          if block.block_id == ctx.block_id then contains_focused = true end
        end
      end
      if contains_focused then
        rex.client.queue(count > 1 and "pane.close" or "client.tab.close", {})
        return
      end
    end
    rex.client.queue("pane.close", {})
  end,
})
