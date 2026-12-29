# flipbook

"Why is this line like this?" Watch one file change through its whole git history, in the terminal
or inside Neovim.

https://github.com/user-attachments/assets/456f57d5-c91d-48b1-bb40-e5de07fb2341

New lines write themselves in green, deleted lines burn out red, and edits light up gold. Everything
else slides to its new place. Pin a line and it holds still while the file moves around it, back to
the commit where it was born. Press `w` to read why: the message of the commit that wrote the line.

Early: v0.1. I use it on macOS (Apple silicon) with Neovim 0.13. I haven't tried it on Linux.

## Install

On a Mac with Apple silicon and macOS 15 or newer, `make get` downloads the ready-made program (under
1 MB) and checks it against the checksum in this repository. You only need git and make, which come with
Apple's command line tools.

Anywhere else, `make get` builds it. It is written in [Blood](https://github.com/anomalyco/blood), so that
needs Blood and Clang 16+. The Blood version is pinned to 0.0.25. If yours is different, the build
downloads that one and leaves your default alone. `make build` always builds it yourself.

### Neovim

With lazy.nvim:

```lua
{
  "rashedInt32/flipbook",
  build = "make get",
  cmd = "Flipbook",
  keys = {
    { "<leader>gv", function() require("flipbook").open() end, desc = "Flipbook: this line's history" },
  },
  opts = {}, -- { bin = "/path/to/flipbook" } to run another build
}
```

It opens over the editor with the line under the cursor pinned. Unsaved and uncommitted edits are
fine: the line is traced back to its committed version first. See `:help flipbook`.

### Terminal

```sh
git clone https://github.com/rashedInt32/flipbook && cd flipbook
make get                      # writes bin/flipbook, which you can copy to your $PATH
flipbook src/config.ts        # open a file
flipbook src/config.ts 120    # with the cursor on line 120
```

## Keys

| Key | Does |
| --- | --- |
| `n` `N` | the pinned line's next, previous edit |
| `b` | go to the commit where the line was born |
| `w` | why the line reads like this: its commit's message, open while you step |
| `y` `Y` | copy the line as it was, the commit hash |
| `o` `c` | open this version, the whole commit (in Neovim) |
| `←` `→` or `h` `l` | one version back, forward (`H` `L` for ten) |
| `0` `$` | first, last version |
| `space` | play or pause (`+` `-` change speed) |
| `tab` | go to the next change you haven't seen |
| `enter` | pin the cursor's line, or let it go |
| `j` `k`, `ctrl-d` `ctrl-u`, `g` `G` | move through the code |
| mouse | drag the timeline, click a line to pin it |
| `?` `q` | keys, quit |

## Reading the screen

- The bar beside each line is its age: near-white when just written, gold for a few versions, then a
  quiet blue-grey. The strip on the right shows the same for the whole file.
- The timeline shows how much each version changed. Red means mostly deletions.
- A change off screen waits until you scroll to it. A count at the edge tells you how many there are.
- Playback gives big commits more time than small ones, and fits long histories into about 2 minutes.

The colours come from my editor theme and fade into your terminal's own background.

## How it works

One `git log -p` with full context gives every version and every change. flipbook reads it from the
oldest version up and gives each line an identity: an unchanged line keeps it, an edited line keeps
it too if at least half the text survived, and anything else is a birth or a death. When you move
between versions, each line starts from where it is drawn now, so you can change direction mid-move.

It draws nothing while nothing moves, so an idle view costs no measurable CPU.

`w` reads only git, so it works offline. For a merge it shows the messages of the commits inside it that
touched the file, since that is where the reason usually is. If nobody wrote a reason, it says so.

## Limits

- It follows the main line of history: a merged branch shows as one step.
- It shows committed versions only.
- Colours are made for a dark, truecolor terminal. There is no light version yet.
- After a jump of several versions, only lines the landed commit wrote wait off screen.
- Lines are cut at 600 characters, and long lines don't wrap.
- Very large files wait on git: a 224-version, 16,800-line file takes about 0.8 seconds to open.

## Development

```sh
make test     # the program's tests, then Neovim tests that drive the real program
make lint
bin/flipbook --bench FILE
```

## Credits

[git-history](https://github.com/pomber/git-history) and
[gitlogue](https://github.com/unhappychoice/gitlogue) made watching code change fun first.

## License

MIT
