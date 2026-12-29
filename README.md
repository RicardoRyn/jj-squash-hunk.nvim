# jj-squash-hunk.nvim

> [!WARNING]
> This plugin is in **alpha**, and APIs, configuration, and behavior may change.

Squash the hunk under the cursor — or every hunk overlapping a visual selection — from the jj working change into its parent change. **Inserted lines** can be picked individually; **replacements** and **deletions** move as whole hunks.

[demo](https://private-user-images.githubusercontent.com/87841757/757326635-7796ea57-5b7d-4af9-b698-dc866d4443a6.mp4?jwt=eyJ0eXAiOiJKV1QiLCJhbGciOiJIUzI1NiJ9.eyJpc3MiOiJnaXRodWIuY29tIiwiYXVkIjoicmF3LmdpdGh1YnVzZXJjb250ZW50LmNvbSIsImtleSI6ImtleTUiLCJleHAiOjE3OTgxMTc3MjIsIm5iZiI6MTc5ODExNzQyMiwicGF0aCI6Ii84Nzg0MTc1Ny83NTczMjY2MzUtNzc5NmVhNTctNWI3ZC00YWY5LWI2OTgtZGM4NjZkNDQ0M2E2Lm1wND9YLUFtei1BbGdvcml0aG09QVdTNC1ITUFDLVNIQTI1NiZYLUFtei1DcmVkZW50aWFsPUFLSUFWQ09EWUxTQTUzUFFLNFpBJTJGMjAyNjEyMjQlMkZ1cy1lYXN0LTElMkZzMyUyRmF3czRfcmVxdWVzdCZYLUFtei1EYXRlPTIwMjYxMjI0VDEzMDM0MlomWC1BbXotRXhwaXJlcz0zMDAmWC1BbXotU2lnbmF0dXJlPWMzMDFmYTQ0MWFjMzc3ZTI5NGJmZWU1YTVmZDA2OGY0ZDg0OGVkZjJkOWVjODc1ZTg2ZWI5ZDRmOTU2MWE4NTkmWC1BbXotU2lnbmVkSGVhZGVycz1ob3N0JnJlc3BvbnNlLWNvbnRlbnQtdHlwZT12aWRlbyUyRm1wNCJ9.uTjAqm1lq4usL4kFj6Yaf2BYNR1pv-5u8gsIv9DRzY4)

## Why

jj has no staging area, so "I have reviewed this hunk" has nowhere to go. The manual answer is `jj squash -i`, which requires picking the hunk in a diff editor and costs several keystrokes per hunk. This plugin does it in one: the reviewed hunk moves into `@-`, the rest stays in `@` as work in progress.

## Requirements

- MacOS or Linux. Windows is untested: the diff editor is a headless `nvim -l` script with no shell dependency, so it is expected to work.
- Neovim >= 0.13 (`vim.async`, `vim.text.diff`, `vim.fs.relpath`)
- [`jj`](https://jj-vcs.github.io/jj/latest/) on `$PATH`
- optional: [jj.nvim](https://github.com/NicolasGB/jj.nvim) — its open `jj://` diff buffers are refreshed in place after a squash

## Install

### vim.pack

```lua
vim.pack.add({ "https://github.com/RicardoRyn/jj-squash-hunk.nvim" })
vim.keymap.set({ "n", "x" }, "<leader>ga", "<cmd>JJSquashHunk<cr>", { desc = "Squash hunk" })
```

### lazy.nvim

```lua
{
  "RicardoRyn/jj-squash-hunk.nvim",
  lazy = true,
  cmd = "JJSquashHunk",
  keys = {
    { "<leader>ga", "<cmd>JJSquashHunk<cr>", mode = { "n", "x" }, desc = "Squash hunk" },
  },
  opts = {},
}
```

## Configuration

```lua
require("jj_squash_hunk").setup({
  -- Append diagnostics to stdpath("log")/jj-squash-hunk.log and keep each
  -- squash's request/result temp files. Default: false.
  debug = false,
})
```

### Debugging

Enable `debug` and reproduce the problem. The log records validation failures, the save-prompt choice, the full `jj` argv (including `--config`), jj's exit code/stdout/stderr, diff-view refresh progress and every notification. The first debug call also logs the OS, Neovim and jj versions and `progpath`. File contents are never logged.

## Usage

| Command              | Action                                             |
| -------------------- | -------------------------------------------------- |
| `:JJSquashHunk`      | squash the hunk under the cursor into `@-`         |
| `:'<,'>JJSquashHunk` | squash every hunk overlapping the visual selection |
| `:5,12JJSquashHunk`  | squash the hunks overlapping lines 5-12            |

Lua API: `require('jj_squash_hunk').apply_hunks(bufnr, hunks)`.

- `bufnr`: buffer to squash; `0` or `nil` means the current buffer.
- `hunks`: buffer-side ranges — only `buf_start` and `buf_count` are read; `buf_count = 0` marks a deletion point.
    A plain line range is a single entry: `{ { buf_start = first, buf_count = last - first + 1 } }`.
    They are a target hint — every hunk of the plugin's own diff overlapping a range moves whole,
    except pure insertions, which are picked line by line.

```lua
-- squash lines 5-12 of the current buffer
require("jj_squash_hunk").apply_hunks(0, { { buf_start = 5, buf_count = 8 } })
```

### mini.diff integration

<details>
<summary>Click to show more</summary>

The signature matches mini.diff's source `apply_hunks` callback, so a jj source wires it directly:

```lua
require("mini.diff").setup({
  source = {
    {
      name = "jj",
      attach = function(buf_id) ... end,
      apply_hunks = require("jj_squash_hunk").apply_hunks,
    },
    require("mini.diff").gen_source.git(),
  },
  mappings = { apply = "<leader>ga" },
})
```

With `mappings.apply` set you get mini.diff's operator form (`<leader>gagh`), visual selection and `.` repeat for free.

</details>

## How it works

1. If the buffer has unsaved changes, a prompt offers **Yes** (save and squash), **No** (squash the last saved version without saving) and **Cancel** (do not squash). jj always snapshots files from disk.
2. The plugin runs `jj squash -i --from @ --into @- --use-destination-message -- <path>` asynchronously for the current file. It passes the file path and selected line ranges to a headless `nvim -l` diff editor.
3. That process compares jj's `$left` (parent) and `$right` (working change) versions with `vim.text.diff()`. It takes only the selected lines of pure insertions and keeps replacements and deletions whole.
4. The diff editor writes the parent version with the selected changes directly to `$output`. If nothing matches, it cancels the squash. Otherwise jj moves the selected changes into `@-` and leaves the rest in `@`.
5. The main Neovim process refreshes any matching jj.nvim diff view and reports the result.

## FAQ

- **Can I squash individual lines?** Yes, for pure insertions. Replacements and deletions move as whole hunks because the old and new lines don't map one to one. An insertion directly next to a replacement moves with it.
- **What if I added the file in `@`?** The plugin treats the missing parent version as empty, so the entire file counts as one insertion. Squashing selected lines creates the file in `@-` with just those lines. The remaining lines stay in `@`, and you can still select them individually.
- **How do I select a deletion if the lines are gone?** Select the line immediately before or after the deleted range. Either line selects the entire deletion hunk.
- **Will squashing rewrite a CRLF file?** No. The plugin preserves the parent's line endings, so it doesn't rewrite the whole file.
- **Why won't the command run?** The command only runs in file buffers, not in jj.nvim's revision views. If a squash is already running, wait for it to finish before starting another.
- **How do I undo a squash?** Run `jj undo` immediately after the squash. This moves the hunk back from `@-` to `@` and restores the working copy.
- **What happens to commit descriptions?** The parent keeps its description. Squashing the last hunk empties `@` and jj abandons it.

## Benchmark

From the project root, run:

```sh
nvim --clean -i NONE -l benchmarks/squash.lua          # 3 runs per size
nvim --clean -i NONE -l benchmarks/squash.lua 5 100000 # 5 runs at 100,000 lines
```

Each run creates a fresh temporary jj repo with two saved, snapshotted one-line replacements in an LF file. It runs `:JJSquashHunk` on the middle line, then verifies the parent received only that replacement and the working change and file stayed intact. Setup and verification are outside the timer.

Compare the medians in milliseconds. `total` measures command invocation through completion. `max gap` is the longest interval between main-loop probes scheduled every 5 ms, an estimate of editor stalls that also includes scheduling delays. The benchmark runs without jj.nvim or user configuration.

## License

[MITNC-1.1](LICENSE)
