local git = require("flipbook.git")
local eq = MiniTest.expect.equality
local T = MiniTest.new_set()

local function map(old, new, lnum)
  local line, committed = git.map_line(vim.text.diff(old, new, { result_type = "indices" }), lnum)
  return { line, committed }
end

T["unchanged text maps to itself"] = function()
  eq(map("a\nb\nc\n", "a\nb\nc\n", 2), { 2, true })
end

T["lines added above shift the line back"] = function()
  eq(map("a\nb\nc\n", "x\ny\na\nb\nc\n", 4), { 2, true })
end

T["lines removed above shift it forward"] = function()
  eq(map("a\nb\nc\nd\n", "c\nd\n", 1), { 3, true })
  eq(map("a\nb\nc\nd\n", "a\nd\n", 1), { 1, true })
  eq(map("a\nb\nc\nd\n", "a\nd\n", 2), { 4, true })
end

T["an edited line maps to the line it was"] = function()
  eq(map("a\nb\nc\n", "a\nB\nc\n", 2), { 2, true })
end

T["a new line is not committed"] = function()
  eq(map("a\nb\n", "a\nnew\nb\n", 2), { 1, false })
  eq(map("a\nb\n", "new\na\nb\n", 1), { 1, false })
end

T["a line added under an edited one is not committed"] = function()
  eq(map("a\nb\nc\n", "a\nB\nnew\nc\n", 3), { 2, false })
end

T["lines in an uneven block are paired by their text"] = function()
  local old = { "const a = 1;", "const b = 2;", "end();" }
  local buf = vim.api.nvim_create_buf(false, true)
  local dir = vim.fn.tempname()
  vim.fn.mkdir(dir, "p")
  vim.fn.writefile(old, dir .. "/f.ts")
  local script = "git init -q . && git add -A && git -c user.name=T -c user.email=t@example.com "
    .. "-c commit.gpgsign=false commit -qm one"
  local res = vim.system({ "bash", "-ec", script }, { cwd = dir, text = true }):wait()
  assert(res.code == 0, res.stderr)
  local function from(lines, lnum)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    local line, committed = git.committed_line(buf, dir .. "/f.ts", lnum)
    return { line, committed }
  end
  local grown = { "const z = 0;", "const a = 10;", "const b = 20;", "end();" }
  eq(from(grown, 1)[2], false)
  eq(from(grown, 2), { 1, true })
  eq(from(grown, 3), { 2, true })
  eq(from({ "const a = 10;", "const brandnew = 5;", "const b = 2;", "end();" }, 2)[2], false)
  eq(from({ "const b = 20;", "end();" }, 1), { 2, true })
end

T["every surviving line maps to the same text"] = function()
  math.randomseed(7)
  for _ = 1, 200 do
    local old, new = {}, {}
    for i = 1, 30 do
      old[i] = "line " .. i
      if math.random() > 0.2 then
        new[#new + 1] = old[i]
      end
      if math.random() > 0.8 then
        new[#new + 1] = "new " .. math.random(1e6)
      end
    end
    for n, text in ipairs(new) do
      if text:match("^line") then
        local got = map(table.concat(old, "\n") .. "\n", table.concat(new, "\n") .. "\n", n)
        eq(got[2], true)
        eq(old[got[1]], text)
      end
    end
  end
end

return T
