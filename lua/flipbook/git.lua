-- The git side: which committed line the cursor is on, and old versions of files.
local M = {}

--- Runs git in `dir`. Arguments go as a list, so no shell ever sees a path.
---@return string? stdout, string? err
function M.run(dir, args)
  local cmd = vim.list_extend({ "git", "-C", dir }, args)
  local ok, res = pcall(function()
    return vim.system(cmd, { text = false }):wait(10000)
  end)
  if not ok then
    return nil, tostring(res)
  end
  if res.code ~= 0 then
    return nil, vim.trim(res.stderr or "") ~= "" and vim.trim(res.stderr) or "git failed"
  end
  return res.stdout
end

--- The folder to run git in for a file, and the file's path from there. A file can outlive its
--- folder in the history, so this is the nearest folder that is left.
---@return string dir, string rel
function M.place(name)
  local dir, rel = vim.fs.dirname(name), vim.fs.basename(name)
  while not vim.uv.fs_stat(dir) and vim.fs.dirname(dir) ~= dir do
    dir, rel = vim.fs.dirname(dir), vim.fs.basename(dir) .. "/" .. rel
  end
  return dir, rel
end

--- Follows a buffer line back through a diff's hunks to the committed text.
--- Returns the committed line, and false when the buffer line is new.
---@param hunks integer[][] `{ old_start, old_count, new_start, new_count }`, as `vim.text.diff` gives them
---@param lnum integer
---@return integer line, boolean committed
function M.map_line(hunks, lnum)
  local shift = 0
  for _, h in ipairs(hunks) do
    local old_start, old_count, new_start, new_count = h[1], h[2], h[3], h[4]
    if new_count > 0 and lnum >= new_start and lnum < new_start + new_count then
      if old_count == 0 then
        return math.max(old_start, 1), false
      end
      -- Lines past the last old one were added below the edit.
      local nth = lnum - new_start
      return old_start + math.min(nth, old_count - 1), nth < old_count
    end
    -- With no new lines, `new_start` is the line before the removal.
    local last = new_count > 0 and new_start + new_count - 1 or new_start
    if lnum <= last then
      break
    end
    shift = shift + old_count - new_count
  end
  return lnum + shift, true
end

--- The line at HEAD that `lnum` in the buffer came from, unsaved edits included.
---@return integer? line, boolean|string committed_or_error
function M.committed_line(buf, name, lnum)
  local dir, rel = M.place(name)
  local base = vim.fs.basename(name)
  local head = M.run(dir, { "show", "--no-textconv", "HEAD:./" .. rel })
  if not head then
    if not M.run(dir, { "rev-parse", "--show-toplevel" }) then
      return nil, base .. " is not in a git repository"
    end
    local last = M.run(dir, { "--literal-pathspecs", "log", "-1", "--format=%H", "--", "./" .. rel })
    if not last or last == "" then
      return nil, base .. " was never committed, so it has no history yet"
    end
    -- Removed from git but still on disk: its past is there, this line isn't.
    return lnum, false
  end
  head = head:gsub("\r\n", "\n")
  local now = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n") .. "\n"
  local diff = vim.text and vim.text.diff or vim.diff
  -- `linematch` pairs the lines inside a changed block by their text instead of their order.
  return M.map_line(diff(head, now, { result_type = "indices", linematch = 60 }), lnum)
end

return M
