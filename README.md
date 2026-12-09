# curlo.nvim

![logo](./assets/logo.png)

---

<div style="display: flex; gap: 10px;">
  <img src="./assets/screen01.png" alt="01" width="300"/>
  <img src="./assets/screen02.png" alt="02" width="300"/>
</div>

A Neovim plugin for writing and executing curl requests directly from the editor.

Documentation: <https://14096.github.io/curlo.nvim/>

## Requirements

- Neovim ≥ 0.10
- `curl` on `$PATH`
- Optional: `jq` for JSON filters (`| <filter>`) and non-standard JSON, `xmllint` for XML formatting. Plain JSON is formatted natively.
- Optional: `yq` (or python3 with PyYAML) to import YAML OpenAPI specs

## Installation

**lazy.nvim**

```lua
{
  "14096/curlo.nvim",
  ft = "curl",
  config = function()
    require("curlo").setup()
  end,
}
```

## Usage

Create a file with the `.curl` extension, put the cursor on a request and press `<leader>cc` (or run `:CurloRun`).
The leading `curl` is optional, and requests are separated by blank lines or `#` comments.

```curl
# Simple GET
curl https://jsonplaceholder.typicode.com/todos/1

# Multi-line: backslash continuations or indented lines
curl -X POST https://jsonplaceholder.typicode.com/posts \
  -H "Content-Type: application/json" \
  -d '{
    "title": "hello",
    "userId": 1
  }'
```

Quoted values may span several lines (including blank lines); their newlines are sent to curl unchanged.

A ready-to-run tour of every feature (methods, variables, prompts, captures, jq, redirects, errors) against public
APIs is in [`sample.curl`](./sample.curl).

In the result window: `q` close, `H` toggle headers, `[` / `]` previous / next response (the last 100 responses of the
session are kept), `?` help. `setup()` validates its options and raises an error for invalid values.

## Configuration

Default configuration:

```lua
require("curlo").setup({
  -- keymap applied in .curl buffers
  keymap      = "<leader>cc",
  keymap_opts = { noremap = true, silent = true, desc = "Run curl under cursor" },

  -- result window mode: "vsplit" | "split" | "float" | "tab"
  display          = "vsplit",
  result_win_width  = 80,   -- columns, used by "vsplit"
  result_win_height = 20,   -- rows,    used by "split"

  -- floating window options (used when display = "float")
  float = {
    width  = 0.6,        -- fraction of editor width  (≤1.0) or absolute columns (>1.0)
    height = 0.8,        -- fraction of editor height (≤1.0) or absolute rows    (>1.0)
    border = "rounded",  -- any border accepted by nvim_open_win
    title  = " curlo ",  -- set to "" or nil to disable
  },

  max_time            = 30,         -- default --max-time in seconds (0 disables)
  abort_on_unresolved = false,      -- skip requests that still contain {{unresolved}} variables
  max_body_size       = 5242880,    -- bytes; larger responses are truncated and not formatted (0 disables)

  -- response formatting
  show_headers = false,  -- show full response headers by default
  format_json  = true,
  format_xml   = true,
})
```

## Variables

### Magic variables

Magic variables automatically generate dynamic values.

| Variable        | Value                            | Format/Range                  | Example             |
| --------------- | -------------------------------- | ----------------------------- | ------------------- |
| `{{uuid}}`      | Random UUID v4                   | 36-char UUID string           | `550e8400-e29b-...` |
| `{{timestamp}}` | Current Unix timestamp (seconds) | Numeric (seconds since epoch) | `1783436416`        |
| `{{date}}`      | Current date                     | `yyyy-MM-dd`                  | `2026-07-07`        |
| `{{randomint}}` | Random integer                   | 1 to 9999                     | `4283`              |

All magic variables are **case-insensitive** and generate a new value each time they're referenced.

**Examples:**

```
# API request with request ID and timestamp
curl -X POST https://api.example.com/events
  -H "X-Request-ID: {{uuid}}"
  -H "X-Timestamp: {{timestamp}}"
  -d '{"event": "signup", "date": "{{date}}"}'
```

### Local variables

Define variables anywhere in your `.curl` file using `@name = value`.
Reference them in requests with `{{name}}` (lookup is case-insensitive). Definitions may appear before or after the
requests that use them; if a name is defined twice, the last definition wins. Values may reference other variables.

```
@base_url = https://api.example.com
@token    = my-secret-token

curl {{base_url}}/users
  -H "Authorization: Bearer {{token}}"
  -H "Accept: application/json"

curl -X DELETE {{base_url}}/users/42
  -H "Authorization: Bearer {{token}}"
```

### Environment variables

Place a `.env` file in the same directory as the `.curl` file (parent directories are searched too, nearest wins):

```sh
# .env
BASE_URL=https://api.example.com
TOKEN=my-secret-token
```

Then reference with the same `{{NAME}}` syntax:

```
curl {{BASE_URL}}/users
  -H "Authorization: Bearer {{TOKEN}}"
```

### Prompt variables

`{{?name}}` asks for a value via `vim.ui.input` each time the request runs. Use `{{?name:default}}` to
provide a default (used when the answer is empty). The last answer is offered as the next default, and
the same prompt used several times in a request is asked once. Dismissing a prompt cancels the request.

```curl
curl https://api.example.com/users/{{?id}}?env={{?env:dev}}
```

## Captures

Extract values from a JSON response and store them as runtime variables, available to all subsequent requests in the same session.

Write capture directives after a request block (at most one blank line between the request and its captures):

```
# Step 1: obtain an access token
curl -X POST https://auth.example.com/oauth/token
  -H "Content-Type: application/x-www-form-urlencoded"
  -d "grant_type=client_credentials&client_id=myapp&client_secret=secret"

@access_token <- $.access_token
@expires_in   <- $.expires_in

# Step 2: use the captured token
curl https://api.example.com/users
  -H "Authorization: Bearer {{access_token}}"
  -H "Accept: application/json"
```

### Syntax

```
@var_name <- $.json.path
```

| Example                         | Extracts      |
| ------------------------------- | ------------- |
| `@token <- $.access_token`      | Top-level key |
| `@city  <- $.user.address.city` | Nested path   |
| `@first <- $.items[0].name`     | Array element |
| `@last  <- $.items[-1].id`      | Last element  |
| `@v     <- $['a.b'].c`          | Quoted key    |
| `@x     <- $.m[1][0]`           | Chained index |

### Resolution priority

Variable resolution follows this order (highest to lowest priority):

```
prompt answers        ({{?name}}, asked when the request runs)
      ↓
magic variables       ({{uuid}}, {{timestamp}}, {{date}}, {{randomint}})
      ↓
captured runtime vars (set by @var <- $.path directives)
      ↓
@name = value         (file-local definitions)
      ↓
.env file             (exact name first, then case-insensitive)
      ↓
$PROCESS_ENV
```

## jq filtering

Append `| <jq filter>` on its own line immediately after a request block to filter the JSON response through [`jq`](https://jqlang.github.io/jq/) before it's displayed (and before it's written to a file, if `>> path` is also used).

```
curl https://api.example.com/users
| .[] | select(.active == true)
```

```
curl https://api.example.com/users/1
>> ~/responses/user.json
| { id, name }
```

Requires `jq` to be installed and on `$PATH`. If `jq` is unavailable, or the filter fails, a message is shown and the unfiltered body is displayed as is.

## Output redirection

Append `>> path` on its own line immediately after a request block to write the formatted response body to a file.

```
curl https://api.example.com/users/1
>> ~/responses/user.json
```

## Commands

| Command         | Description                             |
| --------------- | --------------------------------------- |
| `:CurloRun`     | Run the curl request under the cursor   |
| `:CurloRunAll`  | Run all requests in the current buffer  |
| `:CurloHistory` | Browse the session history of responses |
| `:CurloReset`   | Clear all captured variables            |
| `:CurloCancel`  | Cancel the in-flight request            |
| `:CurloImport`  | Import a Postman / OpenAPI file         |
| `:CurloExport`  | Export as a shell script / Postman      |

## Import and export

### Import

```vim
:CurloImport [postman|openapi] {file}
```

Converts a Postman collection (v2.x) or an OpenAPI 3.x / Swagger 2.0 spec into a new `curl` buffer (the format is
auto-detected when omitted). Save it with `:w api.curl`. YAML specs need `yq` (or python3 with PyYAML) on `$PATH`.

- **Postman:** folders become sections; collection variables become `@name = value`; headers, raw / urlencoded /
  form-data / file / GraphQL bodies and bearer / basic / API-key auth are converted; `:id` path variables are
  substituted. `{{vars}}` are kept as is.
- **OpenAPI:** tags become sections; the server URL becomes `@baseUrl`; path params and required query/header params
  become prompt variables (`{{?petId}}`, with an example as default); request bodies are generated from examples or
  schemas (`$ref` resolved); the first security scheme becomes `{{token}}` / `{{apiKey}}` / `{{username}}` variables.

### Export

```vim
:CurloExport [shell|postman] [path]
```

Without a format, the buffer is exported as a shell script. The default path is the buffer name with the format's
extension (`.sh` or `.postman_collection.json`).

**shell** writes an executable bash script. Variables become shell variables, magic variables use `uuidgen` /
`date` / `$RANDOM`, prompts use `read`, captures and `| jq` filters use `jq`, and `>> file` uses `tee`. A `.env`
next to the script is sourced. The script runs from its own directory, so relative paths (`-d @body.json`,
`>> out.json`) resolve against it. Prompts are asked once per script run, and `jq` is required when the file uses
captures or `| jq` filters.

**postman** writes a Postman collection (v2.1) that Postman and compatible tools can import:

- Comment banners (a `# ────` line, a `# Title` line, another `# ────` line) become folders.
- The comment directly above a request becomes its name; otherwise `METHOD url` is used.
- `@name = value` definitions become collection variables; `{{?name:default}}` prompts become collection variables
  too; `{{uuid}}`, `{{timestamp}}` and `{{randomint}}` map to Postman's `{{$guid}}`, `{{$timestamp}}` and
  `{{$randomInt}}`.
- Headers, raw / urlencoded / form-data / file bodies, `-u` basic auth and `Authorization: Bearer` headers (as bearer
  auth) are converted.
- Captures (`@x <- $.a.b`) become a test script that sets collection variables.
- `| jq` filters and `>>` redirects have no Postman equivalent; they are dropped and reported in a warning.

Importing the exported collection with `:CurloImport` gives back an equivalent `.curl` file.

## Similar Plugins

- [kulala.nvim](https://github.com/mistweaverco/kulala.nvim)
- [curl.nvim](https://github.com/oysandvik94/curl.nvim)
- [rest.nvim](https://github.com/rest-nvim/rest.nvim)
