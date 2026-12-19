if vim.g.loaded_jj_squash_hunk then
  return
end
if vim.fn.has("nvim-0.13") == 0 then
  vim.notify("jj-squash-hunk.nvim requires Neovim >= 0.13 (vim.async)", vim.log.levels.ERROR)
  return
end
vim.g.loaded_jj_squash_hunk = true

vim.api.nvim_create_user_command("JJSquashHunk", function(opts)
  -- A line range is a single hunk-shaped range.
  require("jj_squash_hunk").apply_hunks(0, {
    { buf_start = opts.line1, buf_count = opts.line2 - opts.line1 + 1 },
  })
end, {
  range = true,
  desc = "Squash hunk(s)",
})
