# Working on flipbook

- `src/` is the program, in Blood. `history` loads the git log and gives lines an identity, `reel` moves them, `draw` paints a frame, `why` reads and shows commit messages, `paint` holds the colours, `main` reads options and runs the loop.
- `lua/` and `plugin/` are the Neovim side. They start the program with `--host nvim` and read the `OSC 7717` request it sends for `o` and `c`. Change both ends together.
- Run `make test` and `make lint` after edits. Don't run `blood test` and `blood lint` at the same time: they share one store.
- Text from git is untrusted. It reaches the screen only through `clean`.
- An idle view must draw nothing. `Reel.busy` decides.
- `blood guide list` shows the language docs.
