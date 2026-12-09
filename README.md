# curlo.nvim

![logo](./assets/logo.png)

---

<div style="display: flex; gap: 10px;">
  <img src="./assets/screen01.png" alt="01" width="300"/>
  <img src="./assets/screen02.png" alt="02" width="300"/>
</div>

A Neovim plugin for writing and executing curl requests directly from the editor.

## Requirements

- Neovim ≥ 0.9
- `curl` on `$PATH`
- Optional: `jq` for JSON filters (`| <filter>`) and non-standard JSON, `xmllint` for XML formatting. Plain JSON is formatted natively.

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
Reference them in requests with `{{name}}` (lookup is case-insensitive).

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

Write capture directives after a request block (separated by a blank line):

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
magic variables       ({{uuid}}, {{timestamp}}, {{date}}, {{randomint}})
      ↓
captured runtime vars (set by @var <- $.path directives)
      ↓
@name = value         (file-local definitions)
      ↓
.env file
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

Requires `jq` to be installed and on `$PATH`. If `jq` is unavailable, the unfiltered body is shown instead.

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

## Similar Plugins

- [kulala.nvim](https://github.com/mistweaverco/kulala.nvim)
- [curl.nvim](https://github.com/oysandvik94/curl.nvim)
- [rest.nvim](https://github.com/rest-nvim/rest.nvim)
