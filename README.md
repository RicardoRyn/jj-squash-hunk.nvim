# jj-squash-hunk.nvim

> [!WARNING]
> This plugin is in **alpha**, and APIs, configuration and behavior may change.

Squash the hunk under the cursor — or every hunk overlapping a visual selection — from the jj working change into its parent change. **Inserted lines** can be picked individually; **replacements** and **deletions** move as whole hunks.

[demo](https://private-user-images.githubusercontent.com/87841757/749158279-05b073dd-1fa3-4ab7-af74-57e495e2345d.mov?jwt=eyJ0eXAiOiJKV1QiLCJhbGciOiJIUzI1NiJ9.eyJpc3MiOiJnaXRodWIuY29tIiwiYXVkIjoicmF3LmdpdGh1YnVzZXJjb250ZW50LmNvbSIsImtleSI6ImtleTUiLCJleHAiOjE3OTc2NDcwMTYsIm5iZiI6MTc5NzY0NjcxNiwicGF0aCI6Ii84Nzg0MTc1Ny83NDkxNTgyNzktMDViMDczZGQtMWZhMy00YWI3LWFmNzQtNTdlNDk1ZTIzNDVkLm1vdj9YLUFtei1BbGdvcml0aG09QVdTNC1ITUFDLVNIQTI1NiZYLUFtei1DcmVkZW50aWFsPUFLSUFWQ09EWUxTQTUzUFFLNFpBJTJGMjAyNjEyMTklMkZ1cy1lYXN0LTElMkZzMyUyRmF3czRfcmVxdWVzdCZYLUFtei1EYXRlPTIwMjYxMjE5VDAyMTgzNlomWC1BbXotRXhwaXJlcz0zMDAmWC1BbXotU2lnbmF0dXJlPTM4MzU3MThhY2U4N2QzM2M2MTVjNzMxZmVlMmQyYmQ4NGY5NGFlNTQ2NGRmYjI3Yjk5MzJkMDhhMGNmZGQ4NDgmWC1BbXotU2lnbmVkSGVhZGVycz1ob3N0JnJlc3BvbnNlLWNvbnRlbnQtdHlwZT12aWRlbyUyRnF1aWNrdGltZSJ9.xJO3FqMwPqSeYUPVgHel-0TuEKFjiR96H8kT29D2O8w)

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
vim.keymap.set("n", "<leader>gs", "<cmd>JJSquashHunk<cr>", { desc = "Squash hunk" })
vim.keymap.set("x", "<leader>gs", ":JJSquashHunk<cr>", { desc = "Squash selection" })
```

### lazy.nvim

```lua
{
  "RicardoRyn/jj-squash-hunk.nvim",
  lazy = true,
  cmd = "JJSquashHunk",
  keys = {
    { "<leader>gs", "<cmd>JJSquashHunk<cr>", desc = "Squash hunk" },
    { "<leader>gs", ":JJSquashHunk<cr>", mode = "x", desc = "Squash selection hunks" },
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

Lua API: `require('jj_squash_hunk').squash_lines(first, last)`.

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

[MIT](LICENSE)
