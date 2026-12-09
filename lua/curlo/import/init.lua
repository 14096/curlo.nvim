local M = {}

---@class CurloImportItem
---@field group    string|nil   section title (folder / tag)
---@field name     string
---@field comments string[]|nil extra comment lines
---@field method   string
---@field url      string
---@field headers  {[1]:string,[2]:string}[]
---@field user     string|nil   value for -u
---@field body     CurloImportBody|nil

---@class CurloImportBody
---@field kind  "raw"|"urlencoded"|"form"|"binary"
---@field text  string|nil
---@field pairs {[1]:string,[2]:string}[]|nil
---@field path  string|nil

---@class CurloImportDoc
---@field source string
---@field vars   {[1]:string,[2]:string}[]
---@field items  CurloImportItem[]

local BARE = "^[%w_%-%.:/=@%%+,{}?&~]+$"

---@param s string
---@return string
function M.quote(s)
  if s ~= "" and s:match(BARE) then
    return s
  end
  if not s:find("'", 1, true) then
    return "'" .. s .. "'"
  end
  return '"' .. s:gsub("\\", "\\\\"):gsub('"', '\\"') .. '"'
end

---@param item CurloImportItem
---@return string[] lines
local function render_item(item)
  local args = {}
  local method = (item.method or "GET"):upper()
  local has_body = item.body ~= nil
  if method == "HEAD" then
    args[#args + 1] = "-I"
  elseif not ((method == "GET" and not has_body) or (method == "POST" and has_body)) then
    args[#args + 1] = "-X " .. method
  end
  args[#args + 1] = M.quote(item.url)
  for _, h in ipairs(item.headers or {}) do
    args[#args + 1] = "-H " .. M.quote(h[1] .. ": " .. h[2])
  end
  if item.user then
    args[#args + 1] = "-u " .. M.quote(item.user)
  end
  local b = item.body
  if b then
    if b.kind == "raw" then
      args[#args + 1] = "-d " .. M.quote(b.text or "")
    elseif b.kind == "urlencoded" then
      for _, p in ipairs(b.pairs) do
        args[#args + 1] = "--data-urlencode " .. M.quote(p[1] .. "=" .. p[2])
      end
    elseif b.kind == "form" then
      for _, p in ipairs(b.pairs) do
        args[#args + 1] = "-F " .. M.quote(p[1] .. "=" .. p[2])
      end
    elseif b.kind == "binary" then
      args[#args + 1] = "--data-binary " .. M.quote("@" .. (b.path or ""))
    end
  end

  local lines = {}
  local title = (item.name or ""):gsub("[\r\n]+", " ")
  if title ~= "" then
    lines[#lines + 1] = "# " .. title
  end
  for _, c in ipairs(item.comments or {}) do
    lines[#lines + 1] = "# " .. c
  end
  for i, a in ipairs(args) do
    local prefix = i == 1 and "curl " or "  "
    local suffix = i < #args and " \\" or ""
    lines[#lines + 1] = prefix .. a .. suffix
  end
  return lines
end

---@param doc CurloImportDoc
---@return string[]
function M.render(doc)
  local out = { "# Imported from " .. doc.source .. " by curlo.nvim", "" }
  if #doc.vars > 0 then
    for _, v in ipairs(doc.vars) do
      out[#out + 1] = string.format("@%s = %s", v[1], v[2])
    end
    out[#out + 1] = ""
  end

  local order, groups = {}, {}
  for _, item in ipairs(doc.items) do
    local g = item.group or ""
    if not groups[g] then
      groups[g] = {}
      order[#order + 1] = g
    end
    table.insert(groups[g], item)
  end
  for _, g in ipairs(order) do
    if g ~= "" then
      out[#out + 1] = "# ──────────────────────────────────────────────"
      out[#out + 1] = "# " .. g
      out[#out + 1] = "# ──────────────────────────────────────────────"
      out[#out + 1] = ""
    end
    for _, item in ipairs(groups[g]) do
      vim.list_extend(out, render_item(item))
      out[#out + 1] = ""
    end
  end
  return vim.split(table.concat(out, "\n"), "\n", { plain = true })
end

---@param data table
---@return "postman"|"openapi"|nil
function M.detect(data)
  if type(data) ~= "table" then
    return nil
  end
  if data.openapi or data.swagger then
    return "openapi"
  end
  if type(data.info) == "table" and (data.item or tostring(data.info.schema or ""):find("postman", 1, true)) then
    return "postman"
  end
  return nil
end

---@param path string
---@return table|nil data
---@return string|nil err
local function read_data(path)
  path = vim.fn.expand(path)
  if vim.fn.filereadable(path) ~= 1 then
    return nil, "cannot read file: " .. path
  end
  local text
  if path:match("%.ya?ml$") then
    local cmds = {
      { "yq", "-o=json", ".", path },
      { "python3", "-c", "import sys,json,yaml;print(json.dumps(yaml.safe_load(open(sys.argv[1]))))", path },
    }
    for _, cmd in ipairs(cmds) do
      if vim.fn.executable(cmd[1]) == 1 then
        local r = vim.system(cmd, { text = true }):wait()
        if r.code == 0 and r.stdout ~= "" then
          text = r.stdout
          break
        end
      end
    end
    if not text then
      return nil, "YAML needs `yq` (or python3 with PyYAML) on $PATH; alternatively convert the file to JSON"
    end
  else
    text = table.concat(vim.fn.readfile(path), "\n")
  end
  local ok, data = pcall(vim.json.decode, text, { luanil = { object = true, array = true } })
  if not ok then
    return nil, "invalid JSON: " .. tostring(data)
  end
  return data
end

---@param path   string
---@param format "postman"|"openapi"|nil  autodetected when nil
---@return string[]|nil lines
---@return string|nil err
---@return number|nil count
function M.import_file(path, format)
  local data, err = read_data(path)
  if not data then
    return nil, err
  end
  format = format or M.detect(data)
  if not format then
    return nil, "could not detect format; pass `postman` or `openapi` explicitly"
  end
  if format ~= "postman" and format ~= "openapi" then
    return nil, "unknown format: " .. tostring(format)
  end
  local ok, doc = pcall(require("curlo.import." .. format).convert, data, vim.fn.fnamemodify(path, ":t"))
  if not ok then
    return nil, "import failed: " .. tostring(doc)
  end
  if #doc.items == 0 then
    return nil, "no requests found"
  end
  return M.render(doc), nil, #doc.items
end

return M
