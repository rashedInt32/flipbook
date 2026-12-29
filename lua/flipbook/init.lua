-- Opens flipbook on the current file in a float, with the current line pinned, and brings old
-- versions back into the editor.
local git = require("flipbook.git")

local M = {}

local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h:h")

M.config = {
  -- The flipbook program: a path, or a name on $PATH. By default the one built in this repository.
  bin = nil,
}

local function warn(msg)
  vim.notify("flipbook: " .. msg, vim.log.levels.WARN)
end

function M.setup(opts)
  M.config = vim.tbl_extend("force", M.config, opts or {})
end

local function find_bin()
  local names = { M.config.bin or false, root .. "/bin/flipbook", "flipbook" }
  for _, name in ipairs(names) do
    -- `true`: 'wildignore' has no say in where the program is.
    local path = name and vim.fn.exepath(vim.fn.expand(name, true)) or ""
    if path ~= "" then
      return path
    end
  end
end

--- The background colour of an `OSC 11` answer, as `rrggbb`.
function M.parse_ground(seq)
  local r, g, b = seq:match("^\27%]11;rgba?:(%x+)/(%x+)/(%x+)")
  if r and #r >= 2 and #g >= 2 and #b >= 2 then
    return (r:sub(1, 2) .. g:sub(1, 2) .. b:sub(1, 2)):lower()
  end
end

local asked, ground = false, nil

--- The colour behind the text. A transparent theme has none of its own, so the terminal is asked,
--- once a session.
local function find_ground()
  local bg = vim.api.nvim_get_hl(0, { name = "Normal", link = false }).bg
  if bg then
    return ("%06x"):format(bg)
  end
  if not asked and vim.api.nvim_ui_send and #vim.api.nvim_list_uis() > 0 then
    asked = true
    local id = vim.api.nvim_create_autocmd("TermResponse", {
      callback = function(ev)
        ground = ground or M.parse_ground(type(ev.data) == "table" and ev.data.sequence or "")
      end,
    })
    vim.api.nvim_ui_send("\27]11;?\27\\")
    vim.wait(150, function()
      return ground ~= nil
    end, 5)
    -- A slow terminal's answer still counts for the next open.
    vim.defer_fn(function()
      pcall(vim.api.nvim_del_autocmd, id)
    end, 2000)
  end
  return ground
end

--- Reads the request flipbook sends when `o` or `c` is pressed.
function M.parse_request(seq)
  local verb, hash, line, path = seq:match("^\27%]7717;(%l+);(%x+);(%d+);([^\27\7]*)")
  if (verb == "open" or verb == "commit") and #hash >= 40 then
    return { verb = verb, hash = hash, line = tonumber(line), path = path }
  end
end

--- Fills a read-only split with text from git.
local function show(text, name, filetype)
  vim.cmd("rightbelow vsplit")
  local buf = vim.api.nvim_create_buf(false, true)
  vim.api.nvim_win_set_buf(0, buf)
  local lines = vim.split(text:gsub("\r\n", "\n"):gsub("\n$", "") .. "", "\n")
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].swapfile = false
  vim.bo[buf].modifiable = false
  -- Fails when the same version is already open; the buffer just stays unnamed.
  pcall(vim.api.nvim_buf_set_name, buf, name)
  if filetype then
    vim.bo[buf].filetype = filetype
  end
  vim.keymap.set("n", "q", "<cmd>close<cr>", { buffer = buf, desc = "Close" })
  return buf
end

--- Carries out a request: the file, or the whole commit, at that version.
local function carry_out(req, file)
  local top, err = git.run(git.place(file), { "rev-parse", "--show-toplevel" })
  if not top then
    return warn(err)
  end
  top = top:gsub("\n$", "")
  local short = req.hash:sub(1, 8)
  if req.verb == "open" then
    local text, why = git.run(top, { "show", "--no-textconv", req.hash .. ":" .. req.path })
    if not text then
      return warn(why)
    end
    local buf = show(text, ("git://%s/%s"):format(short, req.path), vim.filetype.match({ filename = req.path }))
    -- Opening flipbook from this buffer starts at this version.
    vim.b[buf].flipbook = { file = file, hash = req.hash }
    vim.api.nvim_win_set_cursor(0, { math.min(req.line, vim.api.nvim_buf_line_count(buf)), 0 })
  else
    -- A merge shows what it brought in, as flipbook's own steps do.
    local args = { "show", "--no-ext-diff", "--no-textconv", "--no-color", "--diff-merges=first-parent" }
    vim.list_extend(args, { "--src-prefix=a/", "--dst-prefix=b/", "--stat", "-p", req.hash })
    local text, why = git.run(top, args)
    if not text then
      return warn(why)
    end
    show(text, "git://" .. short, "git")
    vim.fn.search("\\V\\^diff --git \\.\\* b/" .. vim.fn.escape(req.path, "\\") .. "\\$", "cW")
  end
  vim.cmd("normal! zz")
end

local function full_size()
  return { relative = "editor", row = 0, col = 0, width = vim.o.columns, height = vim.o.lines - vim.o.cmdheight }
end

--- Runs flipbook in a float over the whole editor.
local function run(cmd, file)
  local back = vim.api.nvim_get_current_win()
  local buf = vim.api.nvim_create_buf(false, true)
  local win = vim.api.nvim_open_win(
    buf,
    true,
    vim.tbl_extend("force", full_size(), { style = "minimal", border = "none", zindex = 60 })
  )
  vim.wo[win].winhighlight = "NormalFloat:Normal"
  local group = vim.api.nvim_create_augroup("flipbook_" .. buf, {})
  local req
  local shut = false
  vim.api.nvim_create_autocmd("TermRequest", {
    group = group,
    buffer = buf,
    callback = function(ev)
      req = M.parse_request(ev.data.sequence) or req
    end,
  })
  vim.api.nvim_create_autocmd("VimResized", {
    group = group,
    callback = function()
      if vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_win_set_config(win, full_size())
      end
    end,
  })
  local function done(code)
    local said = code ~= 0 and vim.api.nvim_buf_is_valid(buf) and vim.api.nvim_buf_get_lines(buf, 0, -1, false) or {}
    pcall(vim.api.nvim_del_augroup_by_id, group)
    if vim.api.nvim_win_is_valid(win) then
      vim.api.nvim_win_close(win, true)
    end
    if vim.api.nvim_buf_is_valid(buf) then
      vim.api.nvim_buf_delete(buf, { force = true })
    end
    if not shut then
      if vim.api.nvim_win_is_valid(back) then
        vim.api.nvim_set_current_win(back)
      end
      vim.cmd.stopinsert()
    end
    if req then
      carry_out(req, file)
    elseif code ~= 0 and not shut then
      local text = vim.trim(table.concat(said, " ")):gsub("%s*%[Process exited.*", ""):gsub("^flipbook: ", "")
      warn(text ~= "" and text or "stopped with code " .. code)
    end
  end
  local job = vim.fn.jobstart(cmd, {
    term = true,
    env = { COLORTERM = "truecolor" },
    on_exit = function(_, code)
      -- The last request may still be on its way through the terminal.
      vim.defer_fn(function()
        done(code)
      end, 20)
    end,
  })
  -- Closed with `:q` and not from inside: the program has nowhere left to draw.
  vim.api.nvim_create_autocmd("WinClosed", {
    group = group,
    pattern = tostring(win),
    callback = function()
      shut = true
      vim.fn.jobstop(job)
    end,
  })
  vim.cmd.startinsert()
end

--- Opens the current file's history with the current line pinned.
function M.open()
  local bin = find_bin()
  if not bin then
    return warn("program not found. Run `make build` in the plugin's folder, or set `bin` in setup().")
  end
  local buf = vim.api.nvim_get_current_buf()
  local lnum = vim.api.nvim_win_get_cursor(0)[1]
  local cmd = { bin, "--host", "nvim" }
  local old = vim.b[buf].flipbook
  local file
  local committed = true
  if old then
    file = old.file
    vim.list_extend(cmd, { "--at", old.hash })
  else
    file = vim.api.nvim_buf_get_name(buf)
    if file == "" or vim.bo[buf].buftype ~= "" then
      return warn("no file in this buffer")
    end
    file = vim.uv.fs_realpath(file) or file
    local line, state = git.committed_line(buf, file, lnum)
    if not line then
      return warn(tostring(state))
    end
    lnum, committed = line, state
  end
  if committed then
    table.insert(cmd, "--pin")
  else
    vim.notify("flipbook: this line isn't committed yet, so nothing is pinned")
  end
  local bg = find_ground()
  if bg then
    vim.list_extend(cmd, { "--ground", bg })
  end
  vim.list_extend(cmd, { "--", file, tostring(lnum) })
  run(cmd, file)
end

return M
