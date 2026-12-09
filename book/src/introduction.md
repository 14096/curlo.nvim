# curlo.nvim

A Neovim plugin for writing and executing curl requests directly from the editor.



## Features

- Run the request under the cursor or every request in a file, with a formatted response in a split, float or tab
- Variables: magic values, `@name = value`, `.env`, process environment and interactive prompts
- Capture values from JSON responses and chain requests; filter responses with `jq`; write them to files
- Session history with navigation between responses
- Import Postman collections and OpenAPI / Swagger specs
- Export to a bash script or a Postman collection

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
