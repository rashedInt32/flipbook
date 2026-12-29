-- Runs tools/get.sh in a copy of the plugin's folder, against a release on disk.
local eq = MiniTest.expect.equality
local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
local dir

local function sh(script, vars)
  return vim.system({ "bash", "-ec", script }, { cwd = dir, text = true, env = vars }):wait()
end

--- Runs the script on a made-up machine, so the tests pass on any real one.
local function get(system, machine, macos)
  local fake = dir .. "/fake"
  vim.fn.mkdir(fake, "p")
  vim.fn.writefile({ "#!/bin/sh", ('[ "$1" = -s ] && echo %s || echo %s'):format(system, machine) }, fake .. "/uname")
  vim.fn.writefile({ "#!/bin/sh", "echo " .. macos }, fake .. "/sw_vers")
  sh("chmod +x fake/*")
  return sh("sh tools/get.sh", {
    PATH = fake .. ":" .. os.getenv("PATH"),
    FLIPBOOK_RELEASES = "file://" .. dir .. "/releases",
  })
end

local T = MiniTest.new_set({
  hooks = {
    pre_case = function()
      dir = vim.fn.tempname()
      vim.fn.mkdir(dir .. "/tools", "p")
      vim.uv.fs_copyfile(root .. "/tools/get.sh", dir .. "/tools/get.sh")
      local res = sh([[
        printf 'Package {\n    name: "flipbook"\n    version: "1.2.3"\n}\n' > package.blood
        mkdir -p releases/v1.2.3 bin
        echo old > bin/flipbook
        echo new > flipbook
        tar -czf releases/v1.2.3/flipbook-1.2.3-macos-arm64.tar.gz flipbook
        rm flipbook
        cd releases/v1.2.3 && shasum -a 256 *.tar.gz > ../../tools/checksums.txt
      ]])
      assert(res.code == 0, res.stderr)
    end,
  },
})

local function program()
  return vim.fn.readfile(dir .. "/bin/flipbook")[1]
end

T["the released program lands in bin"] = function()
  local res = get("Darwin", "arm64", "15.0")
  eq(res.stderr, "flipbook: version 1.2.3 is ready in bin/\n")
  eq(res.code, 0)
  eq(program(), "new")
end

T["a changed download is refused, and the old program stays"] = function()
  sh("echo x >> releases/v1.2.3/*.tar.gz")
  local res = get("Darwin", "arm64", "27.2.1")
  eq(res.code, 1)
  eq(res.stderr:find("not the released program", 1, true) ~= nil, true)
  eq(program(), "old")
end

T["a missing download says what it wanted"] = function()
  sh("rm releases/v1.2.3/*")
  local res = get("Darwin", "arm64", "15.0")
  eq(res.code, 1)
  eq(res.stderr:find("could not download", 1, true) ~= nil, true)
  eq(program(), "old")
end

T["other machines and unreleased versions are told apart from failures"] = function()
  eq(get("Linux", "x86_64", "0").code, 3)
  eq(get("Darwin", "x86_64", "15.0").code, 3)
  eq(get("Darwin", "arm64", "14.7").code, 3)
  sh(": > tools/checksums.txt")
  eq(get("Darwin", "arm64", "15.0").code, 3)
  eq(program(), "old")
end

return T
