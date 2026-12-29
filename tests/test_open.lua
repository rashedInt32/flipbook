-- Drives the real program in a child Neovim, against a real repository.
local eq = MiniTest.expect.equality
local child = MiniTest.new_child_neovim()
local dir

local function sh(script)
  local res = vim.system({ "bash", "-ec", script }, { cwd = dir, text = true }):wait()
  assert(res.code == 0, res.stderr)
  return vim.trim(res.stdout)
end

local function wait_for(what, lua)
  for _ = 1, 150 do
    if child.lua_get(lua) then
      return
    end
    vim.uv.sleep(20)
  end
  error("never happened: " .. what .. "\n" .. tostring(child.get_screenshot()))
end

local function screen_has(text)
  child.lua([[_G.screen = function()
    local rows = {}
    for r = 1, vim.o.lines do
      for c = 1, vim.o.columns do
        rows[#rows + 1] = vim.fn.screenstring(r, c)
      end
      rows[#rows + 1] = "\n"
    end
    return table.concat(rows)
  end]])
  wait_for("screen shows " .. text, ("_G.screen():find(%q, 1, true) ~= nil"):format(text))
end

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      dir = vim.uv.fs_realpath(vim.fn.tempname():match("^(.*)/")) .. "/repo" .. vim.uv.hrtime()
      vim.fn.mkdir(dir, "p")
      sh([[
        git init -q -b main . && git config user.email t@example.com && git config user.name T
        git config commit.gpgsign false
        printf 'one\n\tlet total = 1;\nthree\n' > old.ts && git add -A && git commit -qm first
        git mv old.ts 'new name.ts' && git commit -qm moved
        printf 'zero\none\n\tlet total = 2;\nthree\n' > 'new name.ts' && git commit -qam second
      ]])
      child.restart({ "-u", "tests/minimal_init.lua" })
      child.o.lines, child.o.columns = 30, 110
      child.cmd("edit " .. vim.fn.fnameescape(dir .. "/new name.ts"))
    end,
    post_once = child.stop,
  },
})

local function open(line)
  child.api.nvim_win_set_cursor(0, { line, 0 })
  child.lua("require('flipbook').open()")
  screen_has("3 / 3")
end

local function closed()
  wait_for("float closes", "vim.bo.buftype ~= 'terminal'")
end

T["opens in a float with the line pinned, and q comes back"] = function()
  open(3)
  screen_has("◆")
  eq(child.lua_get("vim.api.nvim_win_get_config(0).relative"), "editor")
  child.type_keys("q")
  closed()
  eq(child.lua_get("#vim.api.nvim_list_wins()"), 1)
  eq(child.api.nvim_win_get_cursor(0), { 3, 0 })
  eq(child.fn.mode(), "n")
end

T["o opens the old version, at its old path, on the pinned line"] = function()
  open(3)
  child.type_keys("b")
  screen_has("1 / 3")
  child.type_keys("o")
  closed()
  wait_for("split", "#vim.api.nvim_list_wins() == 2")
  eq(child.api.nvim_buf_get_lines(0, 0, -1, false), { "one", "\tlet total = 1;", "three" })
  eq(child.api.nvim_win_get_cursor(0)[1], 2)
  eq(child.bo.modifiable, false)
  eq(child.bo.filetype, "typescript")
  eq(child.api.nvim_buf_get_name(0):match("old%.ts$"), "old.ts")
  -- From there, flipbook opens at that version again.
  child.lua("require('flipbook').open()")
  screen_has("1 / 3")
end

T["o means the pinned line, even after versions without it"] = function()
  open(1)
  child.type_keys("h")
  screen_has("does not exist here")
  child.type_keys("j", "j", "b")
  screen_has("3 / 3")
  child.type_keys("o")
  closed()
  wait_for("split", "#vim.api.nvim_list_wins() == 2")
  eq(child.api.nvim_get_current_line(), "zero")
end

T["c shows the whole commit"] = function()
  open(3)
  child.type_keys("c")
  closed()
  wait_for("split", "vim.bo.filetype == 'git'")
  local text = table.concat(child.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  eq(text:find("second", 1, true) ~= nil, true)
  eq(text:find("+\tlet total = 2;", 1, true) ~= nil, true)
end

T["c shows what a merge brought in"] = function()
  sh([[
    git checkout -qb side && printf 'zero\none\n\tlet total = 3;\nthree\n' > 'new name.ts' && git commit -qam side
    git checkout -q main && echo x > other && git add -A && git commit -qm other
    git merge -q --no-ff -m merged side
  ]])
  child.cmd("edit!")
  child.api.nvim_win_set_cursor(0, { 3, 0 })
  child.lua("require('flipbook').open()")
  screen_has("4 / 4")
  child.type_keys("c")
  closed()
  wait_for("split", "vim.bo.filetype == 'git'")
  local text = table.concat(child.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  eq(text:find("merged", 1, true) ~= nil, true)
  eq(text:find("+\tlet total = 3;", 1, true) ~= nil, true)
end

T["w says why, and c opens the commit it is about"] = function()
  sh([[
    git checkout -qb side && printf 'zero\none\n\tlet total = 3;\nthree\n' > 'new name.ts'
    git commit -qam 'fix: count the tax' -m 'Totals were short by one on refunds.'
    git checkout -q main && echo x > other && git add -A && git commit -qm other
    git merge -q --no-ff -m 'Totals add up' side
    echo four >> 'new name.ts' && git commit -qam 'a later version'
  ]])
  child.cmd("edit!")
  child.api.nvim_win_set_cursor(0, { 3, 0 })
  child.lua("require('flipbook').open()")
  screen_has("5 / 5")
  child.type_keys("w")
  screen_has("Totals add up")
  screen_has("fix: count the tax")
  screen_has("Totals were short by one on refunds.")
  screen_has("5 / 5")
  child.type_keys("N")
  screen_has("4 / 5")
  child.type_keys("N")
  screen_has("second")
  child.type_keys("n", "l")
  screen_has("5 / 5")
  child.type_keys("c")
  closed()
  wait_for("split", "vim.bo.filetype == 'git'")
  local text = table.concat(child.api.nvim_buf_get_lines(0, 0, -1, false), "\n")
  eq(text:find("Totals add up", 1, true) ~= nil, true)
  eq(text:find("a later version", 1, true), nil)
end

T["c lands on this file, not on one whose path ends the same"] = function()
  sh("mkdir apps && echo 1 > apps/package.json && echo 1 > package.json && git add -A && git commit -qm both")
  child.cmd("edit " .. dir .. "/package.json")
  child.lua("require('flipbook').open()")
  screen_has("1 / 1")
  child.type_keys("c")
  closed()
  wait_for("split", "vim.bo.filetype == 'git'")
  eq(child.api.nvim_get_current_line(), "diff --git a/package.json b/package.json")
end

T["o opens a version with a NUL byte"] = function()
  sh([[printf 'a\0b\nend\n' > 'new name.ts' && git commit -qam nul]])
  child.cmd("edit!")
  child.lua("require('flipbook').open()")
  screen_has("4 / 4")
  child.type_keys("o")
  closed()
  wait_for("split", "#vim.api.nvim_list_wins() == 2")
  eq(child.lua_get("{ vim.api.nvim_get_current_line():byte(1, -1) }"), { 97, 0, 98 })
  eq(child.api.nvim_buf_line_count(0), 2)
end

T["'wildignore' doesn't hide the program"] = function()
  child.o.wildignore = "*/bin/*"
  open(3)
end

T["closing the float with :q stops the program"] = function()
  open(3)
  child.lua("_G.job = vim.bo.channel")
  child.type_keys("<C-\\><C-n>")
  child.cmd("quit")
  wait_for("the program stops", "vim.fn.jobwait({ _G.job }, 0)[1] ~= -1")
  wait_for(
    "its buffer goes",
    [[#vim.tbl_filter(function(b)
    return vim.bo[b].buftype == "terminal" end, vim.api.nvim_list_bufs()) == 0]]
  )
  eq(child.lua_get("#vim.api.nvim_list_wins()"), 1)
  eq(child.cmd_capture("messages"):find("stopped with code") == nil, true)
end

--- Collects what reaches the `+` register, so the real clipboard is left alone.
local function fake_clipboard()
  child.lua([[vim.g.clip = {}; vim.g.clipboard = { name = "test",
    copy = { ["+"] = function(l, t) vim.g.clip = { l, t } end, ["*"] = function() end },
    paste = { ["+"] = function() return vim.g.clip end, ["*"] = function() return {} end } }]])
end

T["y copies when Neovim runs inside tmux"] = function()
  child.fn.setenv("TMUX", "/tmp/none,1,0")
  child.fn.setenv("TERM_PROGRAM", "tmux")
  fake_clipboard()
  open(3)
  child.type_keys("y")
  screen_has("copied line 3")
  wait_for("clipboard", "vim.fn.getreg('+') ~= ''")
  eq(child.fn.getreg("+"), "\tlet total = 2;\n")
end

T["y copies the line it was pressed on, whatever key follows"] = function()
  fake_clipboard()
  open(3)
  child.lua("vim.api.nvim_chan_send(vim.bo.channel, 'yj')")
  wait_for("clipboard", "vim.fn.getreg('+') ~= ''")
  eq(child.fn.getreg("+"), "\tlet total = 2;\n")
end

T["a file whose folder is gone still opens"] = function()
  sh("mkdir gone && echo hi > gone/f.ts && git add -A && git commit -qm add")
  child.cmd("edit " .. dir .. "/gone/f.ts")
  sh("git rm -qr gone && git commit -qm removed && rm -rf gone")
  child.lua("require('flipbook').open()")
  screen_has("2 / 2")
  child.type_keys("h")
  screen_has("1 / 2")
  child.type_keys("o")
  closed()
  wait_for("split", "#vim.api.nvim_list_wins() == 2")
  eq(child.api.nvim_get_current_line(), "hi")
end

T["y copies the old line exactly, ready to paste as a line"] = function()
  fake_clipboard()
  open(3)
  child.type_keys("b")
  screen_has("1 / 3")
  child.type_keys("y")
  screen_has("copied line 2")
  wait_for("clipboard", "vim.fn.getreg('+') ~= ''")
  eq(child.fn.getreg("+"), "\tlet total = 1;\n")
end

T["unsaved lines above don't move the pin"] = function()
  child.api.nvim_buf_set_lines(0, 0, 0, false, { "x", "y" })
  open(5)
  child.type_keys("y")
  screen_has("copied line 3 ")
end

T["an uncommitted line opens without a pin"] = function()
  child.api.nvim_buf_set_lines(0, 1, 1, false, { "brand new" })
  open(2)
  screen_has("pin line")
end

T["files with no history say why and open nothing"] = function()
  child.lua([[vim.g.said = ""; vim.notify = function(m) vim.g.said = m end]])
  sh("echo hi > untracked.ts")
  child.cmd("edit " .. dir .. "/untracked.ts")
  child.lua("require('flipbook').open()")
  eq(child.lua_get("vim.g.said"), "flipbook: untracked.ts was never committed, so it has no history yet")
  eq(child.lua_get("#vim.api.nvim_list_wins()"), 1)
  child.cmd("enew")
  child.lua("require('flipbook').open()")
  eq(child.lua_get("vim.g.said"), "flipbook: no file in this buffer")
end

T["a file outside git says so"] = function()
  child.lua([[vim.g.said = ""; vim.notify = function(m) vim.g.said = m end]])
  local out = vim.uv.fs_realpath(vim.fn.tempname():match("^(.*)/")) .. "/loose.ts"
  child.cmd("edit " .. out)
  child.lua("require('flipbook').open()")
  eq(child.lua_get("vim.g.said"), "flipbook: loose.ts is not in a git repository")
end

T["a file removed from git but still on disk keeps its past"] = function()
  sh("git rm -q --cached 'new name.ts' && git commit -qm untrack")
  child.api.nvim_win_set_cursor(0, { 2, 0 })
  child.lua("require('flipbook').open()")
  screen_has("4 / 4")
  child.type_keys("h")
  screen_has("3 / 4")
end

T["requests and colours are read strictly"] = function()
  local f = require("flipbook")
  local hash = ("a"):rep(40)
  eq(
    f.parse_request("\27]7717;open;" .. hash .. ";12;a b;c.ts"),
    { verb = "open", hash = hash, line = 12, path = "a b;c.ts" }
  )
  eq(f.parse_request("\27]7717;rm;" .. hash .. ";12;x"), nil)
  eq(f.parse_request("\27]7717;open;--output=x;12;x"), nil)
  eq(f.parse_request("\27]7717;open;abc;12;x"), nil)
  eq(f.parse_ground("\27]11;rgb:0404/1010/1d1d"), "04101d")
  eq(f.parse_ground("\27]10;rgb:0404/1010/1d1d"), nil)
end

return T
