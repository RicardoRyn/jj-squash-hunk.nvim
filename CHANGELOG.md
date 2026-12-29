# Changelog

## [0.0.7](https://github.com/RicardoRyn/jj-squash-hunk.nvim/compare/v0.0.6...v0.0.7) (2026-12-29)


### Features

* add debug mode for troubleshooting ([f858b1a](https://github.com/RicardoRyn/jj-squash-hunk.nvim/commit/f858b1a4e5d2e2c35b4f388fa23c2387fd5bd20d))


### Bug Fixes

* prevent hang when squashing last hunk ([52ca7c7](https://github.com/RicardoRyn/jj-squash-hunk.nvim/commit/52ca7c75fcd9fda17566fa71dd259cba61368607))


### Code Refactoring

* **plugin:** support visual range in JJSquashHunk ([803b9a9](https://github.com/RicardoRyn/jj-squash-hunk.nvim/commit/803b9a9eb0080c58e49e5ca5c1e9df7176eabb98))


### Performance Improvements

* **jj:** simplify hunk selection logic ([fc4d61b](https://github.com/RicardoRyn/jj-squash-hunk.nvim/commit/fc4d61b9ff0aacde112cafb595e1e861e707f30f))
* **squash:** compute hunks in diff editor ([33d9c12](https://github.com/RicardoRyn/jj-squash-hunk.nvim/commit/33d9c12c55443b54e32829858c4cab26aca94e70))

## [0.0.6](https://github.com/RicardoRyn/jj-squash-hunk.nvim/compare/v0.0.5...v0.0.6) (2026-12-21)


### Code Refactoring

* **notify:** rename plugin title to jj-squash-hunk.nvim ([4ef9ffb](https://github.com/RicardoRyn/jj-squash-hunk.nvim/commit/4ef9ffbe8f31634a98d1b4bec7816cac6d9b8868))

## [0.0.5](https://github.com/RicardoRyn/jj-squash-hunk.nvim/compare/v0.0.4...v0.0.5) (2026-12-19)


### Features

* **api:** add mini.diff compatible apply_hunks ([1050e0c](https://github.com/RicardoRyn/jj-squash-hunk.nvim/commit/1050e0c468cb17d8edfc5aa1212d84df36d45db1))

## [0.0.4](https://github.com/RicardoRyn/jj-squash-hunk.nvim/compare/v0.0.3...v0.0.4) (2026-12-16)


### Features

* **squash:** pick individual inserted lines ([3baf1cf](https://github.com/RicardoRyn/jj-squash-hunk.nvim/commit/3baf1cf6603676a5a5d4cf97eb0069bffcb2f734)), closes [#6](https://github.com/RicardoRyn/jj-squash-hunk.nvim/issues/6)

## [0.0.3](https://github.com/RicardoRyn/jj-squash-hunk.nvim/compare/v0.0.2...v0.0.3) (2026-12-16)


### Features

* run squash asynchronously with vim.async ([9831bc5](https://github.com/RicardoRyn/jj-squash-hunk.nvim/commit/9831bc598780419b1dcb7bb64a16b96f32e8e2f8)), closes [#4](https://github.com/RicardoRyn/jj-squash-hunk.nvim/issues/4)
* **squash:** prompt before saving modified buffer ([c4daf08](https://github.com/RicardoRyn/jj-squash-hunk.nvim/commit/c4daf08843541f22333f7d6c255e36bc9a7a6a87)), closes [#5](https://github.com/RicardoRyn/jj-squash-hunk.nvim/issues/5)

## [0.0.2](https://github.com/RicardoRyn/jj-squash-hunk.nvim/compare/v0.0.1...v0.0.2) (2026-11-17)


### Bug Fixes

* use nvim -l diff editor and preserve CRLF ([edac824](https://github.com/RicardoRyn/jj-squash-hunk.nvim/commit/edac82489092ffd093cadbbf7c8be7fba233f497))

## 0.0.1 (2026-11-16)


### Features

* add jj squash hunk plugin ([3c8899c](https://github.com/RicardoRyn/jj-squash-hunk.nvim/commit/3c8899cd2c8b6fb01b06657aa42780fcb1fdf8d1))
