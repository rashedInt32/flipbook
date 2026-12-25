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
      return old_start + math.min(lnum - new_start, old_count - 1), true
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
  local dir, base = vim.fs.dirname(name), vim.fs.basename(name)
  local head = M.run(dir, { "show", "--no-textconv", "HEAD:./" .. base })
  if not head then
    if not M.run(dir, { "rev-parse", "--show-toplevel" }) then
      return nil, base .. " is not in a git repository"
    end
    local last = M.run(dir, { "log", "-1", "--format=%H", "--", "./" .. base })
    if not last or last == "" then
      return nil, base .. " was never committed, so it has no history yet"
    end
    -- Removed from git but still on disk: its past is there, this line isn't.
    return lnum, false
  end
  head = head:gsub("\r\n", "\n")
  local now = table.concat(vim.api.nvim_buf_get_lines(buf, 0, -1, false), "\n") .. "\n"
  local diff = vim.text and vim.text.diff or vim.diff
  return M.map_line(diff(head, now, { result_type = "indices" }), lnum)
end

return M
