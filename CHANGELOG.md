# Changelog

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)

## [Unreleased]

## [0.0.2] - 2026-10-23

### Added

- `:CurloCancel` command to cancel the in-flight request. Starting a new request also cancels a running one.
- `max_time` config option (default `30` seconds) applied as `--max-time` unless the request already sets `-m`/`--max-time`. Set to `0` to disable.
- Tests for the runner, request info extraction, command quoting and parser start rows.

### Changed

- `:CurloRunAll` runs requests sequentially, so captured variables are available to later requests. It stops at the first failure.
- Any non-zero curl exit code is reported as an error; partial output is shown in the error view.
- curl runs with `-sS` so its error messages are visible.
- The displayed command is quoted with `vim.fn.shellescape`.
- The result window shows the inferred HTTP method (`GET`, `POST` for body flags, `HEAD` for `-I`) when `-X` is not given.
- URL detection supports `--url`, scheme-less URLs and combined short flags (e.g. `-sSd`), and no longer mistakes flag values for the URL.
- `parser.extract_all` returns the `start_row` of each command.

### Fixed

- `@var = value` definition lines were parsed as curl commands by `:CurloRunAll`.
- Header temp file is removed when curl fails to start.
- Random values (`{{uuid}}`, `{{randomint}}`) are seeded, so they differ between sessions.

## [0.0.1] - 2026-07-31

### Added

- Run the curl command under the cursor (`:CurloRun`) and all commands in a buffer (`:CurloRunAll`).
- Result window in `vsplit`, `split`, `float` or `tab` mode, with JSON/XML formatting and optional headers.
- Variables: `@name = value` definitions, `.env` files, environment variables and magic variables (`{{uuid}}`, `{{timestamp}}`, `{{date}}`, `{{randomint}}`).
- Response captures into runtime variables (`@var <- $.path`) and `:CurloReset`.
- Output redirection (`>> path`) and jq filters (`| filter`).
- Session history (`:CurloHistory`).
- Animated loading spinner.
- `curl` filetype with syntax highlighting.
