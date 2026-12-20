# jj-squash-hunk.nvim

> [!WARNING]
> This plugin is in **alpha**, and APIs, configuration and behavior may change.

Squash the hunk under the cursor — or every hunk overlapping a visual selection — from the jj working change into its parent change. **Inserted lines** can be picked individually; **replacements** and **deletions** move as whole hunks.

[demo](https://private-user-images.githubusercontent.com/87841757/749339629-50404be3-a8c6-4a8c-ab91-6f18e1e746f3.mov?jwt=eyJ0eXAiOiJKV1QiLCJhbGciOiJIUzI1NiJ9.eyJpc3MiOiJnaXRodWIuY29tIiwiYXVkIjoicmF3LmdpdGh1YnVzZXJjb250ZW50LmNvbSIsImtleSI6ImtleTUiLCJleHAiOjE3OTc2NzA2MDgsIm5iZiI6MTc5NzY3MDMwOCwicGF0aCI6Ii84Nzg0MTc1Ny83NDkzMzk2MjktNTA0MDRiZTMtYThjNi00YThjLWFiOTEtNmYxOGUxZTc0NmYzLm1vdj9YLUFtei1BbGdvcml0aG09QVdTNC1ITUFDLVNIQTI1NiZYLUFtei1DcmVkZW50aWFsPUFLSUFWQ09EWUxTQTUzUFFLNFpBJTJGMjAyNjEyMTklMkZ1cy1lYXN0LTElMkZzMyUyRmF3czRfcmVxdWVzdCZYLUFtei1EYXRlPTIwMjYxMjE5VDA4NTE0OFomWC1BbXotRXhwaXJlcz0zMDAmWC1BbXotU2lnbmF0dXJlPTljYzcwMzJhNGQxMDQ4NGI1MWYwN2U0MjBhZGE1YjMxYjdhMGFhNWFlZTgzOWY2MTBmNmM3NGExNjU1NTQ0NWYmWC1BbXotU2lnbmVkSGVhZGVycz1ob3N0JnJlc3BvbnNlLWNvbnRlbnQtdHlwZT12aWRlbyUyRnF1aWNrdGltZSJ9.Yhf2lH46TblwTCzyKz1tkAw27jScXV5CM2UXWE0UEfw)

## Why

jj has no staging area, so "I have reviewed this hunk" has nowhere to go. The manual answer is `jj squash -i`, picking the hunk in a diff editor, which costs several keystrokes per hunk. This plugin does it in one: the reviewed hunk moves into `@-`, the rest stays in `@` as work in progress.

## Requirements

- MacOS or Linux. Windows is untested: the diff editor is a headless `nvim -l` script with no shell dependency, so it is expected to work.
- Neovim >= 0.13 (`vim.async`, `vim.text.diff`, `vim.fs.relpath`)
- [`jj`](https://jj-vcs.github.io/jj/latest/) on `$PATH`
- optional: [jj.nvim](https://github.com/NicolasGB/jj.nvim) — its open `jj://` diff buffers are refreshed in place after a squash

## Install

### vim.pack

```lua
vim.pack.add({ "https://github.com/RicardoRyn/jj-squash-hunk.nvim" })
vim.keymap.set("n", "<leader>ga", "<cmd>JJSquashHunk<cr>", { desc = "Squash hunk" })
vim.keymap.set("x", "<leader>ga", ":JJSquashHunk<cr>", { desc = "Squash selection" })
```

### lazy.nvim

```lua
{
  "RicardoRyn/jj-squash-hunk.nvim",
  lazy = true,
  cmd = "JJSquashHunk",
  keys = {
    { "<leader>ga", "<cmd>JJSquashHunk<cr>", desc = "Squash hunk" },
    { "<leader>ga", ":JJSquashHunk<cr>", mode = "x", desc = "Squash selection hunks" },
  },
  opts = {},
}
```

## Configuration

There are no user-configurable options yet. `setup({})` is accepted and reserved for future options:

```lua
require("jj_squash_hunk").setup({})
```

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

With `mappings.apply` set you get mini.diff's operator form (`<leader>gagh`), visual selection and `.` repeat for free. The plugin has no dependency on mini.diff.

</details>

## How it works

1. If the buffer has unsaved changes, a prompt offers **Yes** (save and squash), **No** (squash the last saved version without saving) and **Cancel** (do not squash). jj always snapshots files from disk.
2. The parent version is read with `jj file show -r @-` and diffed against the current content with `vim.text.diff()`, so no diff text is parsed.
3. Pure insertions are split into single-line hunks; the hunks overlapping the cursor line or selection are applied to the parent version, which yields the content `@-` should end up with.
4. `jj squash -i --from @ --into @- -- <path>` runs with a one-shot diff editor — a headless `nvim -l` script that copies the prepared content into `$output`. What lands in `$output` is squashed; the rest stays in `@`. Only the current buffer's path is passed, so a squash always touches one file.
5. The whole flow runs asynchronously (`vim.async`): the editor stays responsive while jj works, and the result arrives as a notification.

## FAQ

- **Can I squash individual lines?** Yes, for pure insertions. Replacements and deletions move as whole hunks because the old and new lines don't map one to one. An insertion directly next to a replacement moves with it.
- **What if I added the file in `@`?** The plugin treats the missing parent version as empty, so the entire file counts as one insertion. Squashing selected lines creates the file in `@-` with just those lines. The remaining lines stay in `@`, and you can still select them individually.
- **How do I select a deletion if the lines are gone?** Select the line immediately before or after the deleted range. Either line selects the entire deletion hunk.
- **Will squashing rewrite a CRLF file?** No. The plugin preserves the parent's line endings, so it doesn't rewrite the whole file.
- **Why won't the command run?** The command only runs in file buffers, not in jj.nvim's revision views. If a squash is already running, wait for it to finish before starting another.
- **How do I undo a squash?** Run `jj undo` immediately after the squash. This moves the hunk back from `@-` to `@` and restores the working copy.

## License

[MITNC-1.0](LICENSE)
