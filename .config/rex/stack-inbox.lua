-- Stack Inbox: open PRs and review requests grouped into Graphite stacks,
-- drawn by the gh stack-inbox extension in a floating layer.

rex.action{
  name = "stack_inbox",
  title = "Stack Inbox",
  description = "Your open PRs and the PRs awaiting your review, grouped into Graphite stacks.",
  category = "GitHub",
  keywords = "graphite stacks pull requests reviews inbox",
  run = function(ctx)
    local created, err = rex.call("session.new_layer", {
      session_id = ctx.session_id,
      bounds = { 0.08, 0.08, 0.84, 0.84 },
      focus = true,
      layout = rex.layout.block{
        flavor = "com.superlogical.terminal.shell",
        label = "Stack Inbox",
        options = { command = { "gh", "stack-inbox" } },
      },
    })
    if not created then error(err) end
  end,
}
