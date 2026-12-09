local M = {}

local function enabled(list)
  local out = {}
  for _, e in ipairs(list or {}) do
    if not e.disabled and e.key and e.key ~= "" then
      out[#out + 1] = { e.key, e.value ~= nil and tostring(e.value) or "" }
    end
  end
  return out
end

---@param auth table
---@param key string
local function auth_get(auth, key)
  local t = auth[auth.type]
  if type(t) ~= "table" then
    return nil
  end
  if t[1] ~= nil then
    for _, e in ipairs(t) do
      if e.key == key then
        return e.value
      end
    end
    return nil
  end
  return t[key]
end

---@param url any
---@return string
local function url_of(url)
  if type(url) == "string" then
    return url
  end
  if type(url) ~= "table" then
    return ""
  end
  if url.raw and url.raw ~= "" then
    return url.raw
  end
  local host = type(url.host) == "table" and table.concat(url.host, ".") or url.host or ""
  local path = type(url.path) == "table" and table.concat(url.path, "/") or url.path or ""
  local s = (url.protocol and (url.protocol .. "://") or "") .. host
  if url.port then
    s = s .. ":" .. url.port
  end
  if path ~= "" then
    s = s .. "/" .. path
  end
  local q = {}
  for _, p in ipairs(enabled(url.query)) do
    q[#q + 1] = p[1] .. "=" .. p[2]
  end
  if #q > 0 then
    s = s .. "?" .. table.concat(q, "&")
  end
  return s
end

local function has_header(headers, name)
  for _, h in ipairs(headers) do
    if h[1]:lower() == name:lower() then
      return true
    end
  end
  return false
end

---@param req table|string
---@param auth table|nil
---@return table item fields (method, url, headers, user, body, comments)
local function convert_request(req, auth)
  if type(req) == "string" then
    return { method = "GET", url = req, headers = {} }
  end
  local url = url_of(req.url)
  if type(req.url) == "table" then
    for _, v in ipairs(req.url.variable or {}) do
      if v.key and v.value ~= nil and v.value ~= "" then
        url = url:gsub("/:" .. vim.pesc(v.key) .. "%f[^%w_]", function()
          return "/" .. tostring(v.value)
        end)
      end
    end
  end
  local item = {
    method = (req.method or "GET"):upper(),
    url = url,
    headers = enabled(req.header),
    comments = {},
  }

  local b = req.body
  if type(b) == "table" and b.mode then
    if b.mode == "raw" and b.raw and b.raw ~= "" then
      item.body = { kind = "raw", text = b.raw }
      local lang = b.options and b.options.raw and b.options.raw.language
      if lang == "json" and not has_header(item.headers, "Content-Type") then
        table.insert(item.headers, { "Content-Type", "application/json" })
      end
    elseif b.mode == "urlencoded" then
      item.body = { kind = "urlencoded", pairs = enabled(b.urlencoded) }
    elseif b.mode == "formdata" then
      local pairs_ = {}
      for _, e in ipairs(b.formdata or {}) do
        if not e.disabled and e.key then
          if e.type == "file" then
            local src = type(e.src) == "table" and e.src[1] or e.src
            pairs_[#pairs_ + 1] = { e.key, "@" .. (src or "") }
          else
            pairs_[#pairs_ + 1] = { e.key, tostring(e.value or "") }
          end
        end
      end
      item.body = { kind = "form", pairs = pairs_ }
    elseif b.mode == "file" and b.file and b.file.src then
      item.body = { kind = "binary", path = b.file.src }
    elseif b.mode == "graphql" and b.graphql then
      local vars = b.graphql.variables
      if type(vars) == "string" and vars ~= "" then
        local ok, decoded = pcall(vim.json.decode, vars)
        vars = ok and decoded or nil
      end
      item.body = {
        kind = "raw",
        text = vim.json.encode({ query = b.graphql.query or "", variables = vars }),
      }
      if not has_header(item.headers, "Content-Type") then
        table.insert(item.headers, { "Content-Type", "application/json" })
      end
    end
  end

  local a = req.auth or auth
  if type(a) == "table" and a.type and a.type ~= "noauth" and not has_header(item.headers, "Authorization") then
    if a.type == "bearer" then
      table.insert(item.headers, { "Authorization", "Bearer " .. tostring(auth_get(a, "token") or "") })
    elseif a.type == "basic" then
      item.user = tostring(auth_get(a, "username") or "") .. ":" .. tostring(auth_get(a, "password") or "")
    elseif a.type == "apikey" then
      local key, value = auth_get(a, "key"), tostring(auth_get(a, "value") or "")
      if key then
        if auth_get(a, "in") == "query" then
          item.url = item.url .. (item.url:find("?", 1, true) and "&" or "?") .. key .. "=" .. value
        else
          table.insert(item.headers, { key, value })
        end
      end
    else
      table.insert(item.comments, "auth type '" .. a.type .. "' is not converted")
    end
  end
  return item
end

---@param data table  parsed collection
---@param source string
---@return CurloImportDoc
function M.convert(data, source)
  local doc = { source = "Postman collection " .. source, vars = {}, items = {} }
  if data.info and data.info.name then
    doc.source = string.format("Postman collection '%s'", data.info.name)
  end
  for _, v in ipairs(data.variable or {}) do
    if v.key and v.key:match("^[%w_][%w_%-.]*$") and not v.disabled then
      doc.vars[#doc.vars + 1] = { v.key, v.value ~= nil and tostring(v.value) or "" }
    end
  end

  local function walk(items, path, auth)
    for _, it in ipairs(items or {}) do
      if it.item then
        local p = vim.list_extend(vim.list_slice(path), { it.name or "folder" })
        walk(it.item, p, it.auth or auth)
      elseif it.request then
        local conv = convert_request(it.request, it.auth or auth)
        conv.name = it.name or ""
        conv.group = #path > 0 and table.concat(path, " / ") or nil
        doc.items[#doc.items + 1] = conv
      end
    end
  end
  walk(data.item, {}, data.auth)
  return doc
end

return M
