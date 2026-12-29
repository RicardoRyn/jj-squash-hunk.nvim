if vim.g.loaded_jj_squash_hunk then
  return
end
if vim.fn.has("nvim-0.13") == 0 then
  vim.notify("jj-squash-hunk.nvim requires Neovim >= 0.13 (vim.async)", vim.log.levels.ERROR)
  return
end
vim.g.loaded_jj_squash_hunk = true

vim.api.nvim_create_user_command("JJSquashHunk", function(opts)
  local first, last = opts.line1, opts.line2
  local mode = vim.fn.mode()
  -- <cmd> keeps Visual mode active without passing an Ex range.
  if opts.range == 0 and (mode == "v" or mode == "V" or mode == "\22") then
    local anchor, cursor = vim.fn.line("v"), vim.fn.line(".")
    first, last = math.min(anchor, cursor), math.max(anchor, cursor)
    vim.cmd.normal({ args = { vim.keycode("<Esc>") }, bang = true })
  end

  require("jj_squash_hunk").apply_hunks(0, {
    { buf_start = first, buf_count = last - first + 1 },
  })
end, {
  range = true,
  desc = "Squash hunk(s)",
})
