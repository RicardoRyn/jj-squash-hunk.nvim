-- Run with: nvim --clean -i NONE -l benchmarks/squash.lua [runs] [lines]
local uv = vim.uv
local runs = tonumber(arg[1] or "3")
local sizes = { 1000, 10000, 100000 }
if arg[2] then
  sizes = { tonumber(arg[2]) or 0 }
end
assert(runs and runs >= 1 and runs % 1 == 0, "runs must be a positive integer")
assert(sizes[1] >= 10 and sizes[1] % 1 == 0, "lines must be an integer >= 10")
local timeout_ms = 60000
local probe_ms = 5
local function now()
  return uv.hrtime() / 1e6
end

local project = vim.fs.dirname(vim.fs.dirname(vim.fn.fnamemodify(arg[0], ":p")))
vim.opt.runtimepath:prepend(project)
dofile(project .. "/plugin/jj_squash_hunk.lua")
require("jj_squash_hunk")

-- Neovim owns this temporary directory and cleans it up on exit.
local tmp = vim.fn.tempname()
vim.fn.mkdir(tmp, "p")
vim.env.JJ_CONFIG = tmp .. "/config.toml"
vim.fn.writefile({
  "user.name = 'Benchmark'",
  "user.email = 'bench@example.org'",
  "snapshot.max-new-file-size = 0",
  "ui.paginate = 'never'",
}, vim.env.JJ_CONFIG)

local function jj(root, ...)
  local result = vim.system({ "jj", ... }, { cwd = root }):wait()
  assert(result.code == 0, result.stderr)
  return result.stdout
end

local function measure()
  local message, level
  local notify = vim.notify
  vim.notify = function(msg, severity, opts)
    if opts and opts.title == "jj-squash-hunk.nvim" then
      message, level = msg, severity
    else
      notify(msg, severity, opts)
    end
  end
  collectgarbage("collect")
  local timer = assert(uv.new_timer())
  local start = now()
  local last, gap = start, 0
  local function tick()
    local t = now()
    gap, last = math.max(gap, t - last), t
  end
  timer:start(probe_ms, probe_ms, vim.schedule_wrap(tick))
  vim.cmd.JJSquashHunk()
  local done = vim.wait(timeout_ms, function()
    return message ~= nil
  end, 1)
  tick()
  timer:close()
  vim.notify = notify
  assert(done, "Squash timed out or was interrupted")
  assert(level == vim.log.levels.INFO, message)
  return last - start, gap
end

local file = "fixture.txt"
local function sample(n)
  local root = vim.fn.tempname()
  jj(tmp, "git", "init", "--colocate", root)
  local path = root .. "/" .. file
  local lines = {}
  local padding = string.rep("x", 70)
  for i = 1, n do
    lines[i] = string.format("%08d %s", i, padding)
  end
  vim.fn.writefile(lines, path)
  jj(root, "commit", "-m", "Base")
  local middle, other = math.floor(n / 2), n - 1
  local original = lines[other]
  lines[middle] = "Selected replacement"
  lines[other] = "Unselected replacement"
  vim.fn.writefile(lines, path)
  jj(root, "status") -- Snapshot before timing, like reviewing an existing diff.
  vim.cmd.edit(vim.fn.fnameescape(path))
  vim.api.nvim_win_set_cursor(0, { middle, 0 })
  local elapsed, gap = measure()
  vim.cmd.bwipeout()

  local current = table.concat(lines, "\n") .. "\n"
  assert(table.concat(vim.fn.readfile(path, "b"), "\n") == current, "Working file changed")
  assert(jj(root, "file", "show", "-r", "@", "--", file) == current, "Incorrect working change")
  lines[other] = original
  assert(jj(root, "file", "show", "-r", "@-", "--", file) == table.concat(lines, "\n") .. "\n", "Incorrect parent")
  return elapsed, gap
end

local function median(values)
  table.sort(values)
  local mid = (#values + 1) / 2
  return (values[math.floor(mid)] + values[math.ceil(mid)]) / 2
end

print("Neovim " .. tostring(vim.version()) .. " | " .. vim.trim(jj(tmp, "--version")))
print("One replacement out of two | milliseconds | main-loop probe: " .. probe_ms .. " ms")
for _, n in ipairs(sizes) do
  local times, gaps = {}, {}
  print(string.format("\n%d lines (%.2f MB)", n, n * 80 / 1e6))
  for i = 1, runs do
    times[i], gaps[i] = sample(n)
    print(string.format("  run %d    total %8.1f    max gap %8.1f", i, times[i], gaps[i]))
  end
  print(string.format("  median   total %8.1f    max gap %8.1f", median(times), median(gaps)))
end
