# make test FILE=tests/test_open.lua runs one Neovim test file.
.PHONY: build test test-blood test-nvim lint fmt

build:
	mkdir -p bin
	blood build flipbook.main -o bin/flipbook

test: test-blood test-nvim

test-blood:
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

lint:
	blood lint
	stylua --check lua plugin tests
	luacheck lua plugin tests

fmt:
	stylua lua plugin tests
