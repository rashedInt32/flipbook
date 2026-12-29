# make test FILE=tests/test_open.lua runs one Neovim test file.
.PHONY: get fetch build test test-blood test-nvim lint fmt

# package.blood pins the Blood version. This lets blood download it without asking, since a plugin
# manager has no terminal to ask in.
export BLOOD_TOOLCHAIN_AUTO ?= 1

# Downloads the released program. Only where there is none does it build one, which needs Blood.
get:
	@sh tools/get.sh || { [ $$? -eq 3 ] && $(MAKE) build; }

# Blood does not download packages during a build.
fetch:
	blood pkg fetch

build: fetch
	mkdir -p bin
	blood build flipbook.main -o bin/flipbook

test: test-blood test-nvim

test-blood: fetch
	blood test

deps/mini.nvim:
	mkdir -p deps
	git clone --depth 1 https://github.com/echasnovski/mini.nvim deps/mini.nvim

# The Neovim tests drive the real program.
test-nvim: build deps/mini.nvim
ifdef FILE
	nvim --headless --noplugin -u tests/minimal_init.lua -c "lua MiniTest.run_file('$(FILE)')"
else
	nvim --headless --noplugin -u tests/minimal_init.lua -c "lua MiniTest.run()"
endif

lint: fetch
	blood lint
	stylua --check lua plugin tests
	luacheck lua plugin tests

fmt:
	stylua lua plugin tests
