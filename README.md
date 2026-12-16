# jj-squash-hunk.nvim

Squash the hunk under the cursor — or every hunk overlapping a visual selection —
from the jj working change into its parent change.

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

```lua
require("jj_squash_hunk").setup({
  diff_context = 0, -- vim.text.diff ctxlen
})
```

`diff_context` controls how a change is cut into hunks. The default `0` makes each
hunk a maximal block of contiguous changed lines, which matches what gitsigns-style
signs show. Larger values merge changes separated by at most `2 * diff_context`
unchanged lines into a single hunk.

## How it works

1. If the buffer has unsaved changes, a prompt offers **Yes** (save and squash),
   **No** (squash the last saved version) or **Cancel**; jj always snapshots the
   file from disk. The parent version is read with `jj file show -r @-` and
   diffed against the current content with `vim.text.diff`.
2. The hunks overlapping the cursor line or selection are applied to the parent
   version, producing the content the parent should end up with.
3. `jj squash -i --from @ --into @- -- <path>` runs with a one-shot diff editor
   (a headless `nvim -l` script) that copies that prepared content into
   `$output`: what lands there is squashed, the rest stays in `@`. Only the
   current buffer's path is passed, so a squash always touches one file. The
   whole flow runs asynchronously (`vim.async`): the editor stays responsive and
   the result arrives as a notification.

## Notes

- A file first added in `@`: the absent parent version is treated as empty, so
  squashing a hunk creates the file in `@-` with just those lines.
- Deleted lines count as hunks too; like gitsigns, a pure deletion belongs to
  the line before and after the removed range.
- The command refuses to run in non-file buffers (including jj.nvim's revision
  views), and invoking it again while a squash is in flight is rejected.
