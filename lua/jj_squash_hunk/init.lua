--- Squash the hunk under the cursor (or visual selection) from the jj working
--- change into its parent change. Inserted lines are selectable individually;
--- replacements and deletions move as whole hunks.
---
--- Usage: `:JJSquashHunk` (optionally with a range) or M.apply_hunks(bufnr, hunks).

local M = {}

local TITLE = "jj-squash-hunk.nvim"

-- Reserved for future user-configurable options; currently empty.
local config = {}

local busy = false

local function notify(msg, level)
  vim.notify(msg, level or vim.log.levels.INFO, { title = TITLE })
end

--- Run a subprocess without blocking the editor. Must be called inside a
--- vim.async task (nvim >= 0.13).
local function run(cmd, opts)
  local result = vim.async.await(3, vim.system, cmd, vim.tbl_extend("keep", opts or {}, { text = true }))
  -- vim.system's callback resumes us in a fast event context;
  -- hop back to the main loop so API calls are legal.
  vim.async.await(vim.schedule)
  return result
end

--- Quote a path as a TOML basic string, for embedding in a `--config` value.
local function toml_str(s)
  return '"' .. s:gsub("\\", "\\\\"):gsub('"', '\\"') .. '"'
end

local function to_lf(s)
  return (s:gsub("\r\n", "\n"))
end

--- Split file content into lines, dropping only the final empty element
--- produced by the terminating newline.
local function split_lines(content)
  if content == "" then
    return {}
  end
  local lines = vim.split(content, "\n", { plain = true })
  if lines[#lines] == "" then
    table.remove(lines)
  end
  return lines
end

--- Compute hunks between two file contents with the builtin xdiff engine
--- Pure insertions (oldcount == 0) are split into one single-line hunk per
--- inserted line, so a selection can pick individual lines. Replacements and
--- deletions stay atomic: their old/new sides have no line-level correspondence.
---@return { oldstart: integer, oldcount: integer, newstart: integer, newcount: integer, newlines: string[] }[]?
local function diff_hunks(parent_content, current_content)
  local indices = vim.text.diff(parent_content, current_content, {
    result_type = "indices",
    -- ctxlen 0: each hunk is a maximal block of contiguous changed lines, the
    -- finest granularity (pure insertions are split per line below).
    ctxlen = 0,
  })
  if type(indices) ~= "table" then
    return nil
  end
  local current_lines = split_lines(current_content)
  local hunks = {}
  for _, h in ipairs(indices) do
    local oldstart, oldcount, newstart, newcount = h[1], h[2], h[3], h[4]
    if oldcount == 0 then
      for i = newstart, newstart + newcount - 1 do
        hunks[#hunks + 1] = {
          oldstart = oldstart,
          oldcount = 0,
          newstart = i,
          newcount = 1,
          newlines = { current_lines[i] },
        }
      end
    else
      local newlines = {}
      -- if remove something, newstart > newstart + newcount - 1, so this loop is skipped
      for i = newstart, newstart + newcount - 1 do
        newlines[#newlines + 1] = current_lines[i]
      end
      hunks[#hunks + 1] = {
        oldstart = oldstart,
        oldcount = oldcount,
        newstart = newstart,
        newcount = newcount,
        newlines = newlines,
      }
    end
  end
  return hunks
end

--- Build a selector returning the hunks whose new-side lines overlap any of the
--- given 1-based inclusive line ranges.
---@param ranges { [1]: integer, [2]: integer }[]
local function by_ranges(ranges)
  return function(hunks)
    local selected = {}
    for _, h in ipairs(hunks) do
      local s, e
      if h.newcount == 0 then
        s, e = math.max(1, h.newstart), h.newstart + 1
      else
        s, e = h.newstart, h.newstart + h.newcount - 1
      end
      for _, r in ipairs(ranges) do
        if s <= r[2] and e >= r[1] then
          selected[#selected + 1] = h
          break
        end
      end
    end
    return selected
  end
end

--- parent_lines with only the selected hunks applied.
local function apply_hunks(parent_lines, hunks)
  local out = {}
  local pos = 1
  for _, h in ipairs(hunks) do
    if h.oldcount == 0 then
      for i = pos, h.oldstart do
        out[#out + 1] = parent_lines[i]
      end
      pos = h.oldstart + 1
    else
      for i = pos, h.oldstart - 1 do
        out[#out + 1] = parent_lines[i]
      end
      pos = h.oldstart + h.oldcount
    end
    for _, l in ipairs(h.newlines) do
      out[#out + 1] = l
    end
  end
  for i = pos, #parent_lines do
    out[#out + 1] = parent_lines[i]
  end
  return out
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
      vim.api.nvim_buf_set_lines(buf, 0, -1, false, show.code == 0 and split_lines(to_lf(show.stdout)) or {})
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

--- Async body of the squash, run inside a vim.async task. `select` picks which
--- hunks to move into the parent.
local function squash(tmpdir, bufnr, filepath, root, relpath, select)
  local show = run({ "jj", "file", "show", "-r", "@-", "--", relpath }, { cwd = root, text = false })
  if show.code ~= 0 and not show.stderr:match("No such path") then
    return notify("jj file show failed:\n" .. vim.trim(show.stderr), vim.log.levels.ERROR)
  end
  local parent_raw = show.code == 0 and show.stdout or ""
  -- jj can store LF while the working copy uses CRLF (working-copy.eol-conversion);
  -- diffing the raw bytes would then mark every line as changed.
  local eol = parent_raw:find("\r\n", 1, true) and "\r\n" or "\n"
  local parent_content = to_lf(parent_raw)
  local parent_lines = split_lines(parent_content)

  -- Read the file from disk so the squash matches exactly what jj will snapshot.
  -- If the user declined to save, pending buffer edits are deliberately excluded.
  local fh = io.open(filepath, "rb")
  if not fh then
    return notify("Cannot read file: " .. filepath, vim.log.levels.ERROR)
  end
  local current_content = to_lf(fh:read("*a") or "")
  fh:close()

  local hunks = diff_hunks(parent_content, current_content)
  if not hunks then
    return notify("Failed to compute diff.", vim.log.levels.ERROR)
  end
  if #hunks == 0 then
    return notify("No changes between the parent change and this file.", vim.log.levels.WARN)
  end

  local selected = select(hunks)
  if #selected == 0 then
    return notify("No changed hunk under the cursor.", vim.log.levels.WARN)
  end

  -- Prepared content: parent with only the selected hunks applied, in the
  -- parent's own line endings. writefile() writes a Lua string as a blob, so the
  -- bytes land unmodified.
  local prepared = tmpdir .. "/prepared"
  local prepared_lines = apply_hunks(parent_lines, selected)
  vim.fn.writefile(#prepared_lines > 0 and (table.concat(prepared_lines, eol) .. eol) or "", prepared)

  -- One-shot diff editor: headless nvim copies the prepared file into $output.
  -- arg[1..3] are $left/$right/$output; jj passes arg[4]/arg[5] through verbatim.
  -- diff-editor.lua does only ONE thing: copy the prepare file to output/<relpath>.
  -- jj made two more comparisons at last: diff(left, output) and diff(output, right).
  local script = tmpdir .. "/diff-editor.lua"
  vim.fn.writefile({
    'local dest = arg[3] .. "/" .. arg[5]',
    'vim.fn.mkdir(vim.fn.fnamemodify(dest, ":h"), "p")',
    "assert(vim.uv.fs_copyfile(arg[4], dest))",
    "os.exit(0)",
  }, script)

  -- Snapshot the parent's id so refresh_jj_diff_views can find jj.nvim's diff
  -- scratch buffer. It is the change id, which a squash does not change; the
  -- refresh re-resolves it anyway for divergent parents or a moved `@-`.
  local old_parent_id = resolve_rev_id("@-", root)

  local sq = run({
    "jj",
    "squash",
    "-i",
    "--from",
    "@",
    "--into",
    "@-",
    "--config",
    "ui.diff-editor=[" .. table.concat({
      toml_str(vim.v.progpath),
      '"-l"',
      toml_str(script),
      '"$left"',
      '"$right"',
      '"$output"',
      toml_str(prepared),
      toml_str(relpath),
    }, ",") .. "]",
    "--config",
    "ui.diff-instructions=false",
    "--",
    relpath,
  }, { cwd = root })

  if sq.code ~= 0 then
    return notify("jj squash failed:\n" .. vim.trim(sq.stderr), vim.log.levels.ERROR)
  end

  refresh_jj_diff_views(old_parent_id, relpath, root, bufnr)

  -- Insertion sub-hunks are single lines; report them separately so a mixed
  -- selection (picked lines + whole replacement/deletion hunks) is visible.
  local nlines = 0
  for _, h in ipairs(selected) do
    if h.oldcount == 0 then
      nlines = nlines + 1
    end
  end
  local nhunks = #selected - nlines
  local parts = {}
  if nlines > 0 then
    parts[#parts + 1] = string.format("%d line(s)", nlines)
  end
  if nhunks > 0 then
    parts[#parts + 1] = string.format("%d hunk(s)", nhunks)
  end
  notify(string.format("Squashed %s of %s into the parent change.", table.concat(parts, " + "), relpath))
end

--- Shared prelude: validate the buffer, resolve paths, handle unsaved changes,
--- then run `squash` asynchronously with the given hunk selector.
---@param bufnr integer
---@param select fun(hunks: table[]): table[]
local function run_squash(bufnr, select)
  if busy then
    return notify("A squash is already in progress.", vim.log.levels.WARN)
  end
  local bufname = vim.api.nvim_buf_get_name(bufnr)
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
    local choice = vim.fn.confirm("Buffer has unsaved changes. Save before squashing?", "&Yes\n&No\n&Cancel", 3)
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
    local tmpdir = vim.fn.tempname()
    vim.fn.mkdir(tmpdir, "p")
    local ok, err = pcall(squash, tmpdir, bufnr, filepath, root, relpath, select)
    vim.fn.delete(tmpdir, "rf")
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
  run_squash(bufnr, by_ranges(ranges))
end

--- Merge {opts} into the config table (reserved for future options; currently
--- empty). The plugin registers no keymaps; map `:JJSquashHunk` or
--- `M.apply_hunks()` wherever you like.
---@param opts? table
function M.setup(opts)
  config = vim.tbl_extend("force", config, opts or {})
end

return M
