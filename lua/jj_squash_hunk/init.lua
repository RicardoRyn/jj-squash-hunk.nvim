--- Squash the hunk under the cursor (or visual selection) from the jj working
--- change into its parent change. Inserted lines are selectable individually;
--- replacements and deletions move as whole hunks.
---
--- Usage: `:JJSquashHunk` (optionally with a range) or M.apply_hunks(bufnr, hunks).

local M = {}

local TITLE = "jj-squash-hunk.nvim"

---@class jj_squash_hunk.Config
---@field debug? boolean Log diagnostics and keep temp files. Default false.
local config = {}

local log_path = vim.fs.joinpath(vim.fn.stdpath("log"), "jj-squash-hunk.log")

local function log(msg)
  if not config.debug then
    return
  end
  pcall(function()
    vim.fn.mkdir(vim.fs.dirname(log_path), "p")
    vim.fn.writefile({ os.date("%Y-%m-%d %H:%M:%S ") .. msg }, log_path, "a")
  end)
end

local env_logged = false

-- One blocking `jj --version` per session, only in debug mode.
local function log_env()
  if env_logged or not config.debug then
    return
  end
  env_logged = true
  local ok, res = pcall(function()
    return vim.system({ "jj", "--version" }, { text = true }):wait()
  end)
  log(string.format(
    "env os=%s nvim=%s jj=%s progpath=%s log=%s",
    vim.uv.os_uname().sysname,
    tostring(vim.version()),
    ok and vim.trim(res.stdout) or "unavailable",
    vim.v.progpath,
    log_path
  ))
end

local busy = false

local function notify(msg, level)
  log("notify " .. msg)
  vim.notify(msg, level or vim.log.levels.INFO, { title = TITLE })
end

--- Run a subprocess without blocking the editor. Must be called inside a
--- vim.async task (nvim >= 0.13).
local function run(cmd, opts)
  log("run " .. vim.json.encode(cmd))
  local result = vim.async.await(3, vim.system, cmd, vim.tbl_extend("keep", opts or {}, { text = true }))
  -- vim.system's callback resumes us in a fast event context;
  -- hop back to the main loop so API calls are legal.
  vim.async.await(vim.schedule)
  log("exit code=" .. result.code)
  return result
end

--- Quote a path as a TOML basic string, for embedding in a `--config` value.
local function toml_str(s)
  return '"' .. s:gsub("\\", "\\\\"):gsub('"', '\\"') .. '"'
end

--- Resolve a revision the same way jj.nvim does.
local function resolve_rev_id(rev, root)
  local res = run({ "jj", "log", "--no-graph", "-r", rev, "-T", "if(divergent, commit_id, change_id)" }, { cwd = root })
  if res.code ~= 0 then
    return nil
  end
  return vim.trim(res.stdout)
end

--- jj.nvim's open_vdiff shows the parent version in a scratch buffer named
--- `jj://<parent_id>/<relpath>`. After a squash the parent was rewritten, so
--- reload that buffer in place and recompute the diff.
local function refresh_jj_diff_views(old_parent_id, relpath, root, file_bufnr)
  if not old_parent_id then
    return
  end
  local prefix = "jj://" .. old_parent_id .. "/"
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    -- Buffers may be wiped while an await inside this loop suspends the task.
    local name = vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_get_name(buf) or ""
    if name:sub(1, #prefix) == prefix and name:sub(#prefix + 1) == relpath then
      local show = run({ "jj", "file", "show", "-r", "@-", "--", relpath }, { cwd = root })
      if not vim.api.nvim_buf_is_valid(buf) then
        return
      end
      local lines = show.code == 0 and vim.split(show.stdout, "\n", { plain = true }) or {}
      if lines[#lines] == "" then
        table.remove(lines)
      end
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
      vim.bo[buf].modified = false
      local new_parent_id = resolve_rev_id("@-", root)
      if new_parent_id and new_parent_id ~= old_parent_id then
        pcall(vim.api.nvim_buf_set_name, buf, "jj://" .. new_parent_id .. "/" .. relpath)
      end
      for _, win in ipairs(vim.api.nvim_list_wins()) do
        if vim.wo[win].diff then
          local wbuf = vim.api.nvim_win_get_buf(win)
          if wbuf == buf or wbuf == file_bufnr then
            vim.api.nvim_win_call(win, function()
              vim.cmd("diffupdate")
            end)
          end
        end
      end
    end
  end
end

local function squash(request, bufnr, root, relpath, ranges)
  local script = assert(vim.api.nvim_get_runtime_file("lua/jj_squash_hunk/diff-editor.lua", false)[1])
  log(string.format("squash %s ranges=%s request=%s", relpath, vim.json.encode(ranges), request))
  -- Keep arbitrary paths and large range lists out of jj's argument templates.
  vim.fn.writefile({ vim.json.encode({ path = relpath, ranges = ranges }) }, request)

  -- Only jj.nvim revision buffers for this path need the pre-squash parent ID.
  local old_parent_id
  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_get_name(buf):match("^jj://[^/]+/(.*)$") == relpath then
      old_parent_id = resolve_rev_id("@-", root)
      break
    end
  end

  local sq = run({
    "jj",
    "squash",
    "-i",
    "--from",
    "@",
    "--into",
    "@-",
    "--use-destination-message",
    "--config",
    "ui.diff-editor=[" .. table.concat({
      toml_str(vim.v.progpath),
      '"-l"',
      toml_str(script),
      '"$left"',
      '"$right"',
      '"$output"',
      toml_str(request),
    }, ",") .. "]",
    "--config",
    "ui.diff-instructions=false",
    "--",
    relpath,
  }, { cwd = root })
  log("jj squash stdout=" .. vim.json.encode(sq.stdout or "") .. " stderr=" .. vim.json.encode(sq.stderr or ""))

  local result = {}
  local response = request .. ".result"
  if vim.fn.filereadable(response) == 1 then
    result = vim.json.decode(vim.fn.readfile(response)[1])
  end
  if sq.code ~= 0 then
    if result.warning then
      return notify(result.warning, vim.log.levels.WARN)
    end
    if sq.stderr:find("No changes selected", 1, true) then
      return notify("No changes between the parent change and this file.", vim.log.levels.WARN)
    end
    return notify("jj squash failed:\n" .. vim.trim(sq.stderr), vim.log.levels.ERROR)
  end

  log("refresh jj diff views")
  refresh_jj_diff_views(old_parent_id, relpath, root, bufnr)
  log("refresh done")
  local summary = result.summary or "changes"
  notify(string.format("Squashed %s of %s into the parent change.", summary, relpath))
end

---@param bufnr integer
---@param ranges integer[][]
local function run_squash(bufnr, ranges)
  log_env()
  if busy then
    return notify("A squash is already in progress.", vim.log.levels.WARN)
  end
  local bufname = vim.api.nvim_buf_get_name(bufnr)
  log("apply " .. bufname)
  -- The URI-scheme check catches virtual buffers like jj.nvim's `jj://<id>/<path>`
  -- revision views, which deliberately use buftype="".
  if bufname == "" or vim.bo[bufnr].buftype ~= "" or bufname:match("^%w[%w+-.]*://") then
    return notify("Buffer is not a normal file.", vim.log.levels.WARN)
  end

  -- Resolve symlinks up front: vim.fs.relpath() compares literal prefixes and
  -- returns nil when one side is /var/... and the other /private/var/...
  local filepath = vim.uv.fs_realpath(bufname) or bufname
  local root = vim.fs.root(filepath, ".jj")
  if not root then
    return notify("Not inside a jj repository.", vim.log.levels.WARN)
  end

  local relpath = vim.fs.relpath(root, filepath)
  if not relpath then
    return notify("Cannot resolve path relative to the jj root.", vim.log.levels.ERROR)
  end

  -- jj snapshots the file on disk. Saving includes pending buffer edits in the
  -- squash; declining keeps them in the buffer and squashes the saved version.
  if vim.bo[bufnr].modified then
    log("buffer modified: prompting to save")
    local choice = vim.fn.confirm("Buffer has unsaved changes. Save before squashing?", "&Yes\n&No\n&Cancel", 3)
    log("save prompt choice=" .. choice)
    if choice == 1 then
      local ok, err = pcall(vim.api.nvim_buf_call, bufnr, function()
        vim.cmd("write")
      end)
      if not ok then
        return notify("Failed to save buffer: " .. tostring(err), vim.log.levels.ERROR)
      end
    elseif choice ~= 2 then
      return
    end
  end

  -- Everything below runs in a vim.async task: subprocess waits suspend the
  -- task instead of blocking the editor. State (bufnr, paths, range) was
  -- snapshotted above, so the user may keep editing or switch windows meanwhile.
  busy = true
  vim.async.run(function()
    local request = vim.fn.tempname()
    local ok, err = pcall(squash, request, bufnr, root, relpath, ranges)
    if config.debug then
      log("kept request/result " .. request)
    else
      vim.fn.delete(request)
      vim.fn.delete(request .. ".result")
    end
    busy = false
    if not ok then
      notify("Squash failed:\n" .. tostring(err), vim.log.levels.ERROR)
    end
  end)
end

--- Squash the given hunks into the parent change (`@-`).
---
--- `hunks` are buffer-side ranges in MiniDiff-hunk-specification form: only
--- <buf_start> and <buf_count> are read (`buf_count = 0` marks a deletion point).
--- They are a target hint: every hunk of this plugin's own diff overlapping one
--- of the ranges moves whole, except pure insertions, picked line by line.
--- A plain line range is a single hunk:
--- `{ { buf_start = first, buf_count = last - first + 1 } }`.
---
--- The signature matches mini.diff's source `apply_hunks` callback, so a jj
--- source can wire it directly:
--- `apply_hunks = require("jj_squash_hunk").apply_hunks`.
---@param bufnr integer Buffer to squash; 0 or nil means the current buffer.
---@param hunks { buf_start: integer, buf_count: integer }[]
function M.apply_hunks(bufnr, hunks)
  if type(hunks) ~= "table" or #hunks == 0 then
    return
  end
  if bufnr == nil or bufnr == 0 then
    bufnr = vim.api.nvim_get_current_buf()
  end
  local ranges = {}
  for _, h in ipairs(hunks) do
    local from = math.max(h.buf_start, 1)
    local to = h.buf_count > 0 and (h.buf_start + h.buf_count - 1) or from
    ranges[#ranges + 1] = { from, to }
  end
  run_squash(bufnr, ranges)
end

--- Merge {opts} into the config table.
---
--- `debug = true` appends timestamped diagnostics to
--- `stdpath("log")/jj-squash-hunk.log`: validation failures, the save-prompt
--- choice, the full jj argv, exit code/stdout/stderr, refresh progress and
--- every notification. It also keeps each squash's request/result temp files.
--- File contents are never logged. Default false.
---@param opts? jj_squash_hunk.Config
function M.setup(opts)
  config = vim.tbl_extend("force", config, opts or {})
end

return M
