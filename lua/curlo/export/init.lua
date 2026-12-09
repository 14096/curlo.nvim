local M = {}

local FORMATS = {
  shell = { module = "curlo.export.shell", ext = ".sh", executable = true },
  postman = { module = "curlo.export.postman", ext = ".postman_collection.json" },
}

M.formats = { "shell", "postman" }

---@param bufnr number
---@param path string|nil  destination; defaults to the buffer name with the format's extension
---@param format "shell"|"postman"|nil  defaults to "shell"
---@return string|nil written_path
---@return string|nil err
---@return number|nil count
---@return string[]|nil warnings
function M.export_buffer(bufnr, path, format)
  format = format or "shell"
  local spec = FORMATS[format]
  if not spec then
    return nil, "unknown export format: " .. tostring(format)
  end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local name = vim.api.nvim_buf_get_name(bufnr)
  if not path or path == "" then
    if name == "" then
      return nil, "buffer has no name; pass a destination path"
    end
    path = name:gsub("%.curl$", "") .. spec.ext
  end
  path = vim.fn.fnamemodify(vim.fn.expand(path), ":p")

  local source = name ~= "" and vim.fn.fnamemodify(name, ":t") or nil
  local out, count, warnings = require(spec.module).convert(lines, source)
  if count == 0 then
    return nil, "no curl commands found in buffer"
  end
  if vim.fn.writefile(out, path) ~= 0 then
    return nil, "could not write " .. path
  end
  if spec.executable then
    vim.uv.fs_chmod(path, tonumber("755", 8))
  end
  return path, nil, count, warnings
end

return M
