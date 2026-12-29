-- Invoked by jj as nvim -l diff-editor.lua $left $right $output <request>.
local left, right, output, request = unpack(arg)
local selection = vim.json.decode(vim.fn.readfile(request)[1])

local function report(result)
  vim.fn.writefile({ vim.json.encode(result) }, request .. ".result")
end

local function cancel(message)
  report({ warning = message })
  -- A successful exit with untouched output could select the entire file.
  os.exit(1)
end

local function read(dir)
  local path = dir .. "/" .. selection.path
  local stat, err, code = vim.uv.fs_lstat(path)
  if code == "ENOENT" then
    return nil
  end
  assert(stat, err)
  assert(stat.type == "file", "Expected a regular file: " .. path)
  local file = assert(io.open(path, "rb"))
  local content = assert(file:read("*a"))
  file:close()
  return content
end

local function to_lf(s)
  if not s:find("\r\n", 1, true) then
    return s, "\n"
  end
  return (s:gsub("\r\n", "\n")), "\r\n"
end

-- Keep the terminator with each line so a missing final newline stays missing.
local function split_lines(content)
  local lines = {}
  local start = 1
  while start <= #content do
    local last = content:find("\n", start, true) or #content
    lines[#lines + 1] = content:sub(start, last)
    start = last + 1
  end
  return lines
end

--- Select only the requested lines of insertions. Replacements and deletions
--- stay atomic; either line adjacent to a deletion can select it.
---@param ranges { [1]: integer, [2]: integer }[]
local function select_hunks(indices, current_lines, ranges)
  table.sort(ranges, function(a, b)
    return a[1] < b[1]
  end)
  local selected = {}
  for _, h in ipairs(indices) do
    local oldstart, oldcount, newstart, newcount = unpack(h)
    local first, last = newstart, newstart + newcount - 1
    if newcount == 0 then
      first, last = math.max(1, newstart), newstart + 1
    end
    for _, r in ipairs(ranges) do
      if r[1] > last then
        break
      end
      if r[2] >= first then
        local from, to = newstart, newstart + newcount - 1
        if oldcount == 0 then
          from, to = math.max(first, r[1]), math.min(last, r[2])
        end
        local newlines = {}
        for i = from, to do
          newlines[#newlines + 1] = current_lines[i]
        end
        selected[#selected + 1] = { oldstart = oldstart, oldcount = oldcount, newlines = newlines }
        if to == last or oldcount > 0 then
          break
        end
        -- Skip lines already selected by an overlapping range.
        first = to + 1
      end
    end
  end
  return selected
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

local function summarize(selected)
  local nlines, nhunks = 0, 0
  for _, h in ipairs(selected) do
    if h.oldcount == 0 then
      nlines = nlines + #h.newlines
    else
      nhunks = nhunks + 1
    end
  end
  local parts = {}
  if nlines > 0 then
    parts[#parts + 1] = string.format("%d line(s)", nlines)
  end
  if nhunks > 0 then
    parts[#parts + 1] = string.format("%d hunk(s)", nhunks)
  end
  return table.concat(parts, " + ")
end

local parent = read(left)
local current = read(right)
if not current then
  if not parent then
    cancel("No changes between the parent change and this file.")
  end
  cancel("Cannot squash hunks from a deleted file.")
end

local base, eol = to_lf(parent or "")
local content, current_eol = to_lf(current)
if not parent then
  eol = current_eol
end
local indices = vim.text.diff(base, content, { result_type = "indices", ctxlen = 0 })
assert(type(indices) == "table", "Failed to compute diff.")
if #indices == 0 then
  cancel("No changes between the parent change and this file.")
end
local selected = select_hunks(indices, split_lines(content), selection.ranges)
if #selected == 0 then
  cancel("No changed hunk under the cursor.")
end

local lines = apply_hunks(split_lines(base), selected)
local dest = output .. "/" .. selection.path
vim.fn.mkdir(vim.fs.dirname(dest), "p")
local result = table.concat(lines)
if eol == "\r\n" then
  result = result:gsub("\n", eol)
end
vim.fn.writefile(result, dest)
report({ summary = summarize(selected) })
