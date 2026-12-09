# Changelog

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)

## [Unreleased]

## [0.1.0] - 2026-12-09

### Added

- `:CurloImport [postman|openapi] {file}` converts a Postman collection (v2.x) or an OpenAPI 3.x / Swagger 2.0 spec (JSON, or YAML via `yq`) into a new `.curl` buffer. The format is auto-detected when omitted. Folders/tags become sections, Postman variables become `@name = value`, Postman `:id` path variables are substituted, and OpenAPI path/required parameters become prompt variables with example defaults.
- `:CurloExport [shell|postman] [path]` exports the buffer. `postman` writes a Postman v2.1 collection (comment banners become folders, the comment above a request becomes its name, `@name = value` and `{{?prompts}}` become collection variables, `{{uuid}}`/`{{timestamp}}`/`{{randomint}}` map to Postman dynamic variables, captures become a test script; `| jq` filters and `>>` redirects are dropped with a warning). `shell` (the default) exports to an executable bash script (variables, magic values, prompts via `read`, captures and `| jq` filters via `jq`, `>>` via `tee`).
- Prompt variables: `{{?name}}` and `{{?name:default}}` ask for a value via `vim.ui.input` when the request runs. The last answer is offered as the next default; dismissing a prompt cancels the request.
- `abort_on_unresolved` config option (default `false`) to skip requests that still contain unresolved `{{variables}}`.
- `max_body_size` config option (default 5 MB). Larger responses are shown truncated and are not formatted. Set to `0` to disable.
- Config validation for `display`, `max_time`, `max_body_size` and `abort_on_unresolved`.
- JSON capture paths support chained indices (`$.a[1][1]`), quoted keys (`$['key.with.dot']`) and negative indices (`$.items[-1]`).
- Variables whose values contain other `{{variables}}` are expanded recursively (with a cycle and depth guard).
- `sample.curl` showcasing every feature against public APIs (jsonplaceholder, httpbin).

### Changed

- `.env` is looked up in the `.curl` file's directory and its parent directories, and is cached by modification time.
- JSON is pretty-printed natively; `jq` is only invoked for filters or input `vim.json` cannot parse. The `python3` fallback was removed.
- Formatted responses are cached, so toggling headers no longer reformats the body.

### Fixed

- Newlines and blank lines inside quoted multi-line values (e.g. JSON bodies) are preserved instead of being collapsed into spaces, and a `\` after a closing quote no longer leaks into the arguments.
- `| <jq filter>` lines were parsed as curl commands by `:CurloRunAll` and hid following capture directives.
- A default `--max-time` was injected even when the request used `-m30` or `--max-time=30`.
- `:CurloRunAll` resolved `.env` from whichever buffer was current instead of the buffer being run.
- Unresolved variable names are reported in a stable (sorted) order.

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
