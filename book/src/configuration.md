# Configuration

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
