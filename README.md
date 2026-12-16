# jj-squash-hunk.nvim

> [!WARNING]
> This plugin is in **alpha**. APIs, configuration and behavior may change
> without notice.

Squash the hunk under the cursor — or every hunk overlapping a visual selection —
from the jj working change into its parent change. **Inserted lines** can be picked
individually; **replacements** and **deletions** move as whole hunks.

[demo](https://private-user-images.githubusercontent.com/87841757/707834147-33a44eb3-dc72-4ec3-8305-a47036222491.mov?jwt=eyJ0eXAiOiJKV1QiLCJhbGciOiJIUzI1NiJ9.eyJpc3MiOiJnaXRodWIuY29tIiwiYXVkIjoicmF3LmdpdGh1YnVzZXJjb250ZW50LmNvbSIsImtleSI6ImtleTUiLCJleHAiOjE3OTQ4NDIzNDAsIm5iZiI6MTc5NDg0MjA0MCwicGF0aCI6Ii84Nzg0MTc1Ny83MDc4MzQxNDctMzNhNDRlYjMtZGM3Mi00ZWMzLTgzMDUtYTQ3MDM2MjIyNDkxLm1vdj9YLUFtei1BbGdvcml0aG09QVdTNC1ITUFDLVNIQTI1NiZYLUFtei1DcmVkZW50aWFsPUFLSUFWQ09EWUxTQTUzUFFLNFpBJTJGMjAyNjExMTYlMkZ1cy1lYXN0LTElMkZzMyUyRmF3czRfcmVxdWVzdCZYLUFtei1EYXRlPTIwMjYxMTE2VDE1MTQwMFomWC1BbXotRXhwaXJlcz0zMDAmWC1BbXotU2lnbmF0dXJlPWUxM2I3ZWUyOGM1OWQ0ODQwZDY5ZWM1OGVhMzBkOWQwNzhjZjMwNDM0ZDRlZGE1ZmRmYmFmNTFjNGUyYjM2MWEmWC1BbXotU2lnbmVkSGVhZGVycz1ob3N0JnJlc3BvbnNlLWNvbnRlbnQtdHlwZT12aWRlbyUyRnF1aWNrdGltZSJ9.fzb9oZef2zsdvMfm6Lxloo9f2IUoNw6pBf0o2YsDp7k)

## Why

jj has no staging area, so "I have reviewed this hunk" has nowhere to go. The
manual answer is `jj squash -i`, picking the hunk in a diff editor, which costs
several keystrokes per hunk. This plugin does it in one: the reviewed hunk moves
into `@-`, the rest stays in `@` as work in progress.

## Requirements

- MacOS or Linux. Windows is untested: the diff editor is a headless `nvim -l`
  script with no shell dependency, so it is expected to work.
- Neovim >= 0.13 (`vim.async`, `vim.text.diff`, `vim.fs.relpath`)
- [`jj`](https://jj-vcs.github.io/jj/latest/) on `$PATH`
- optional: [jj.nvim](https://github.com/NicolasGB/jj.nvim) — its open `jj://`
  diff buffers are refreshed in place after a squash
- optional: [gitsigns.nvim](https://github.com/lewis6991/gitsigns.nvim) — refreshed after a squash when it is installed

## Install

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

### vim.pack

```lua
vim.pack.add({ "https://github.com/RicardoRyn/jj-squash-hunk.nvim" })
vim.keymap.set("n", "<leader>gs", "<cmd>JJSquashHunk<cr>", { desc = "Squash hunk" })
vim.keymap.set("x", "<leader>gs", ":JJSquashHunk<cr>", { desc = "Squash selection" })
```

## Usage

| Command              | Action                                             |
| -------------------- | -------------------------------------------------- |
| `:JJSquashHunk`      | squash the hunk under the cursor into `@-`         |
| `:'<,'>JJSquashHunk` | squash every hunk overlapping the visual selection |
| `:5,12JJSquashHunk`  | squash the hunks overlapping lines 5-12            |

Lua API: `require('jj_squash_hunk').squash_lines(first, last)`.

## Configuration

There are no user-configurable options yet. `setup({})` is accepted and reserved
for future options:

```lua
require("jj_squash_hunk").setup({})
```

## How it works

1. If the buffer has unsaved changes, a prompt offers **Yes** (save and squash),
   **No** (squash the last saved version) or **Cancel**; jj always snapshots the
   file from disk. The parent version is read with `jj file show -r @-` and
   diffed against the current content with `vim.text.diff`.
2. The hunks overlapping the cursor line or selection are applied to the parent
   version, producing the content the parent should end up with. Pure insertions
   are split into single-line hunks first, so only the selected lines move.
3. `jj squash -i --from @ --into @- -- <path>` runs with a one-shot diff editor
   (a headless `nvim -l` script) that copies that prepared content into
   `$output`: what lands there is squashed, the rest stays in `@`. Only the
   current buffer's path is passed, so a squash always touches one file. The
   whole flow runs asynchronously (`vim.async`): the editor stays responsive and
   the result arrives as a notification.

## Notes

- Granularity follows hunk semantics, not file state: inserted lines are
  selectable one by one (including a file first added in `@`, which is one big
  insertion), while replacements and deletions move as whole hunks — their old
  and new sides have no line-level correspondence. An insertion directly
  adjacent to a replacement is part of that replacement hunk and moves with
  it.
- A file first added in `@`: the absent parent version is treated as empty, so
  squashing selected lines creates the file in `@-` with just those lines; the
  rest stays in `@` and remains line-selectable afterwards.
- Deleted lines count as hunks too; like gitsigns, a pure deletion belongs to
  the line before and after the removed range.
- The prepared content keeps the parent's line endings, so a CRLF file is not
  rewritten wholesale.
- The command refuses to run in non-file buffers (including jj.nvim's revision
  views), and invoking it again while a squash is in flight is rejected.
