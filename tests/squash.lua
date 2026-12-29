-- Run with: nvim --clean -i NONE -l tests/squash.lua
local project = vim.fs.dirname(vim.fs.dirname(vim.fn.fnamemodify(arg[0], ":p")))
vim.opt.runtimepath:prepend(project)
local plugin = require("jj_squash_hunk")
local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")
vim.env.JJ_CONFIG = tmp .. "/config.toml"
vim.fn.writefile({ "user.name = 'Test'", "user.email = 'test@example.org'" }, vim.env.JJ_CONFIG)

local function check(name, base, saved, ranges, expected, warning, child_desc)
  local root = vim.fn.tempname()
  vim.fn.mkdir(root, "p")
  local function jj(...)
    local result = vim.system({ "jj", ... }, { cwd = root }):wait()
    assert(result.code == 0, result.stderr)
    return result.stdout
  end

  jj("git", "init")
  local path = "nested/file name.txt"
  local file = root .. "/" .. path
  vim.fn.mkdir(vim.fs.dirname(file), "p")
  vim.fn.writefile("unchanged\n", root .. "/other.txt")
  if base then
    vim.fn.writefile(base, file)
  end
  jj("commit", "-m", "Base")
  if not child_desc then
    -- Keep an unrelated change in @ except in the #13 case, which needs the
    -- squash to empty and abandon @ to trigger jj's description editor.
    vim.fn.writefile("unrelated change\n", root .. "/other.txt")
  end
  vim.fn.writefile(saved, file)
  jj("status")
  if child_desc then
    jj("describe", "-m", child_desc)
  end
  vim.cmd.edit(vim.fn.fnameescape(file))
  local message, level
  local notify = vim.notify
  vim.notify = function(msg, severity)
    message, level = msg, severity
  end
  plugin.apply_hunks(0, ranges)
  assert(vim.wait(10000, function()
    return message ~= nil
  end), name .. ": timed out")
  vim.notify = notify
  vim.cmd.bwipeout()
  print(name .. ": " .. message)
  assert(level == (warning and vim.log.levels.WARN or vim.log.levels.INFO), message)
  local parent = jj("file", "show", "-r", "@-", "--", path)
  assert(parent == expected, vim.inspect(parent))
  assert(jj("file", "show", "-r", "@-", "--", "other.txt") == "unchanged\n")
  assert(jj("file", "show", "-r", "@", "--", path) == saved)
  assert(table.concat(vim.fn.readfile(file, "b"), "\n") == saved)
  if child_desc then
    -- --use-destination-message keeps the parent's description (#13).
    assert(vim.trim(jj("log", "--no-graph", "-r", "@-", "-T", "description")) == "Base")
  end
end

local first = { { buf_start = 1, buf_count = 1 } }
check("no changes", "a\n", "a\n", first, "a\n", true)
check("missed hunk", "a\nb\n", "a\nB\n", first, "a\nb\n", true)
check("CRLF", "a\r\nb\r\nc\r\n", "A\r\nb\r\nC\r\n", first, "A\r\nb\r\nc\r\n")
check("deletion", "a\nb\nc\n", "b\nc\nd\n", first, "b\nc\n")
check("new file", nil, "a\nb\nc\nd\ne\n", {
  { buf_start = 5, buf_count = 1 },
  { buf_start = 2, buf_count = 2 },
  { buf_start = 1, buf_count = 2 },
}, "a\nb\nc\ne\n")
check("missing final newline", "a\nb\nc", "A\nb\nC", first, "A\nb\nc")
-- Squashing the last hunk empties @; with both commits described, jj would
-- otherwise open an editor for the combined description and hang (#13).
check("last hunk, both commits described", "a\n", "A\n", first, "A\n", false, "child description")

-- Debug mode: off by default; logs events and keeps temp files when enabled.
local log_file = vim.fs.joinpath(vim.fn.stdpath("log"), "jj-squash-hunk.log")
local backup = log_file .. ".test-backup"
local had_log = vim.fn.filereadable(log_file) == 1
if had_log then
  assert(vim.fn.rename(log_file, backup) == 0)
end

check("debug off", "a\n", "A\n", first, "A\n")
assert(vim.fn.filereadable(log_file) == 0, "debug off must not write a log")

plugin.setup({ debug = true })
check("debug on", "a\n", "A\n", first, "A\n")
local content = table.concat(vim.fn.readfile(log_file), "\n")
assert(content:find("env ", 1, true), "missing environment line")
assert(content:find("jj squash", 1, true), "missing squash event")
assert(content:find("stderr=", 1, true), "missing jj result")
local kept = content:match("kept request/result ([^\n]+)")
assert(kept, "missing kept temp file path")
assert(vim.fn.filereadable(kept) == 1, "request file was not kept")
assert(vim.fn.filereadable(kept .. ".result") == 1, "result file was not kept")
vim.fn.delete(kept)
vim.fn.delete(kept .. ".result")
plugin.setup({ debug = false })
vim.fn.delete(log_file)
if had_log then
  assert(vim.fn.rename(backup, log_file) == 0)
end
print("debug mode: ok")
