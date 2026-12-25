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
