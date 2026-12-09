local M = {}

local METHODS = { "get", "put", "post", "delete", "patch", "head", "options", "trace" }
local MAX_DEPTH = 5

local EMPTY_DICT_MT = getmetatable(vim.empty_dict())

local function sorted_keys(t)
  local keys = {}
  for k in pairs(t) do
    keys[#keys + 1] = k
  end
  table.sort(keys, function(a, b)
    return tostring(a) < tostring(b)
  end)
  return keys
end

local function resolve(root, node)
  local hops = 0
  while type(node) == "table" and type(node["$ref"]) == "string" and hops < 10 do
    local path = node["$ref"]:match("^#/(.*)$")
    if not path then
      return node
    end
    local cur = root
    for seg in path:gmatch("[^/]+") do
      seg = seg:gsub("~1", "/"):gsub("~0", "~")
      cur = type(cur) == "table" and cur[seg] or nil
    end
    node = cur or {}
    hops = hops + 1
  end
  return node
end

local function encode(v, level)
  level = level or 0
  local pad, pad_in = string.rep("  ", level), string.rep("  ", level + 1)
  if type(v) ~= "table" then
    return vim.json.encode(v)
  end
  if getmetatable(v) == EMPTY_DICT_MT or next(v) == nil then
    return getmetatable(v) == EMPTY_DICT_MT and "{}" or "[]"
  end
  local parts = {}
  if vim.islist and vim.islist(v) or (not vim.islist and vim.tbl_islist(v)) then
    for _, x in ipairs(v) do
      parts[#parts + 1] = pad_in .. encode(x, level + 1)
    end
    return "[\n" .. table.concat(parts, ",\n") .. "\n" .. pad .. "]"
  end
  for _, k in ipairs(sorted_keys(v)) do
    parts[#parts + 1] = pad_in .. vim.json.encode(tostring(k)) .. ": " .. encode(v[k], level + 1)
  end
  return "{\n" .. table.concat(parts, ",\n") .. "\n" .. pad .. "}"
end

local FORMATS = {
  ["date-time"] = "2024-01-01T00:00:00Z",
  date = "2024-01-01",
  email = "user@example.com",
  uuid = "00000000-0000-0000-0000-000000000000",
  uri = "https://example.com",
  hostname = "example.com",
  ipv4 = "127.0.0.1",
  binary = "@./file",
}

local function sample(root, schema, depth)
  schema = resolve(root, schema)
  if type(schema) ~= "table" or depth > MAX_DEPTH then
    return nil
  end
  if schema.example ~= nil then
    return schema.example
  end
  if schema.default ~= nil then
    return schema.default
  end
  if schema.enum and schema.enum[1] ~= nil then
    return schema.enum[1]
  end
  if schema.allOf then
    local merged = {}
    for _, sub in ipairs(schema.allOf) do
      local v = sample(root, sub, depth + 1)
      if type(v) == "table" then
        merged = vim.tbl_extend("force", merged, v)
      end
    end
    return next(merged) and merged or vim.empty_dict()
  end
  local alt = schema.oneOf or schema.anyOf
  if alt and alt[1] then
    return sample(root, alt[1], depth + 1)
  end

  local t = schema.type
  if t == nil then
    t = schema.properties and "object" or (schema.items and "array" or nil)
  end
  if t == "object" then
    local obj = {}
    for _, k in ipairs(sorted_keys(schema.properties or {})) do
      local prop = resolve(root, schema.properties[k])
      if not (type(prop) == "table" and prop.readOnly) then
        local v = sample(root, prop, depth + 1)
        if v ~= nil then
          obj[k] = v
        end
      end
    end
    return next(obj) and obj or vim.empty_dict()
  elseif t == "array" then
    local v = sample(root, schema.items, depth + 1)
    return v ~= nil and { v } or {}
  elseif t == "string" then
    return FORMATS[schema.format] or "string"
  elseif t == "integer" or t == "number" then
    return schema.minimum or 0
  elseif t == "boolean" then
    return true
  end
  return nil
end

---@return string|nil
local function param_example(root, p)
  local s = resolve(root, p.schema) or {}
  local v = p.example
  if v == nil then
    v = s.example
  end
  if v == nil then
    v = p["x-example"]
  end
  if v == nil then
    v = p.default
  end
  if v == nil then
    v = s.default
  end
  if v == nil then
    v = (p.enum or s.enum or {})[1]
  end
  if type(v) == "table" or v == nil then
    return nil
  end
  v = tostring(v)
  if v:find("}", 1, true) or v:find("\n", 1, true) then
    return nil
  end
  return v
end

local function prompt(root, p)
  local ex = param_example(root, p)
  return "{{?" .. p.name .. (ex and (":" .. ex) or "") .. "}}"
end

local function base_url(root)
  local url
  if root.openapi then
    local server = root.servers and root.servers[1]
    if server and server.url then
      url = server.url:gsub("{([^}]+)}", function(name)
        local var = server.variables and server.variables[name]
        return var and var.default and tostring(var.default) or name
      end)
    end
  else
    local scheme = root.schemes and root.schemes[1] or "https"
    url = scheme .. "://" .. (root.host or "localhost") .. (root.basePath or "")
  end
  url = url or "http://localhost"
  return (url:gsub("/+$", ""))
end

---@return table|nil scheme
local function security_scheme(root, op)
  local sec = op.security
  if sec == nil then
    sec = root.security
  end
  local req = sec and sec[1]
  if not req then
    return nil
  end
  local name = sorted_keys(req)[1]
  if not name then
    return nil
  end
  local defs = (root.components and root.components.securitySchemes) or root.securityDefinitions or {}
  return resolve(root, defs[name])
end

---@param root table
---@param op table
---@param path_params table[]
---@return table[]
local function collect_params(root, op, path_params)
  local seen, list = {}, {}
  for _, group in ipairs({ path_params or {}, op.parameters or {} }) do
    for _, raw in ipairs(group) do
      local p = resolve(root, raw)
      if type(p) == "table" and p.name and p["in"] then
        local key = p["in"] .. ":" .. p.name
        if seen[key] then
          list[seen[key]] = p
        else
          list[#list + 1] = p
          seen[key] = #list
        end
      end
    end
  end
  return list
end

local function json_like(ctype)
  return ctype:find("json", 1, true) ~= nil
end

local function pick_content(content)
  if type(content) ~= "table" or next(content) == nil then
    return nil
  end
  if content["application/json"] then
    return "application/json"
  end
  local keys = sorted_keys(content)
  for _, k in ipairs(keys) do
    if json_like(k) then
      return k
    end
  end
  return keys[1]
end

local function scalar_pairs(value)
  local out = {}
  if type(value) == "table" then
    for _, k in ipairs(sorted_keys(value)) do
      local v = value[k]
      out[#out + 1] = { k, type(v) == "table" and vim.json.encode(v) or tostring(v) }
    end
  end
  return out
end

local function body_from_value(ctype, value, item)
  if value == nil then
    return
  end
  if ctype == "application/x-www-form-urlencoded" then
    item.body = { kind = "urlencoded", pairs = scalar_pairs(value) }
  elseif ctype:find("multipart/form-data", 1, true) then
    item.body = { kind = "form", pairs = scalar_pairs(value) }
  else
    item.body = { kind = "raw", text = type(value) == "string" and value or encode(value) }
    if ctype ~= "" then
      table.insert(item.headers, { "Content-Type", ctype })
    end
  end
end

local function first_example(root, media)
  if media.example ~= nil then
    return media.example
  end
  if type(media.examples) == "table" then
    local k = sorted_keys(media.examples)[1]
    if k then
      local ex = resolve(root, media.examples[k])
      if type(ex) == "table" and ex.value ~= nil then
        return ex.value
      end
    end
  end
  return sample(root, media.schema, 0)
end

---@param data table  parsed OpenAPI 3.x / Swagger 2.0 document
---@param source string
---@return CurloImportDoc
function M.convert(data, source)
  local title = data.info and data.info.title
  local doc = {
    source = string.format("OpenAPI '%s' (%s)", title or source, source),
    vars = { { "baseUrl", base_url(data) } },
    items = {},
  }
  local var_seen = { baseUrl = true }
  local function need_var(name, value)
    if not var_seen[name] then
      var_seen[name] = true
      doc.vars[#doc.vars + 1] = { name, value or "change-me" }
    end
  end

  for _, path in ipairs(sorted_keys(data.paths or {})) do
    local path_item = resolve(data, data.paths[path])
    for _, method in ipairs(METHODS) do
      local op = path_item[method]
      if type(op) == "table" then
        local params = collect_params(data, op, path_item.parameters)
        local url_path = path:gsub("{([^}]+)}", function(name)
          for _, p in ipairs(params) do
            if p["in"] == "path" and p.name == name then
              return prompt(data, p)
            end
          end
          return "{{?" .. name .. "}}"
        end)

        local item = {
          group = op.tags and op.tags[1] or "default",
          name = string.format("%s %s%s", method:upper(), path, op.summary and (" - " .. op.summary) or ""),
          comments = {},
          method = method:upper(),
          headers = {},
        }
        if op.operationId then
          table.insert(item.comments, "operationId: " .. op.operationId)
        end
        if op.deprecated then
          table.insert(item.comments, "DEPRECATED")
        end

        local query, optional = {}, {}
        local form_pairs, has_file = {}, false
        local swagger2_body
        for _, p in ipairs(params) do
          if p["in"] == "query" then
            if p.required then
              query[#query + 1] = p.name .. "=" .. prompt(data, p)
            else
              optional[#optional + 1] = p.name
            end
          elseif p["in"] == "header" and p.required then
            item.headers[#item.headers + 1] = { p.name, prompt(data, p) }
          elseif p["in"] == "body" then
            swagger2_body = p
          elseif p["in"] == "formData" then
            local is_file = p.type == "file"
            has_file = has_file or is_file
            form_pairs[#form_pairs + 1] = { p.name, is_file and "@./file" or (param_example(data, p) or "value") }
          end
        end
        if #optional > 0 then
          table.insert(item.comments, "optional query: " .. table.concat(optional, ", "))
        end

        local scheme = security_scheme(data, op)
        if scheme then
          local st = scheme.type
          if st == "basic" or (st == "http" and scheme.scheme == "basic") then
            need_var("username", "user")
            need_var("password", "change-me")
            item.user = "{{username}}:{{password}}"
          elseif st == "apiKey" and scheme.name then
            need_var("apiKey")
            if scheme["in"] == "query" then
              query[#query + 1] = scheme.name .. "={{apiKey}}"
            else
              table.insert(item.headers, { scheme.name, "{{apiKey}}" })
            end
          elseif st then
            need_var("token")
            table.insert(item.headers, { "Authorization", "Bearer {{token}}" })
          end
        end

        if data.openapi then
          local rb = resolve(data, op.requestBody)
          local ctype = type(rb) == "table" and pick_content(rb.content)
          if ctype then
            body_from_value(ctype, first_example(data, rb.content[ctype]), item)
          end
        elseif swagger2_body then
          local ctype = (op.consumes or data.consumes or { "application/json" })[1]
          body_from_value(ctype, sample(data, swagger2_body.schema, 0), item)
        elseif #form_pairs > 0 then
          item.body = { kind = has_file and "form" or "urlencoded", pairs = form_pairs }
        end

        item.url = "{{baseUrl}}" .. url_path .. (#query > 0 and ("?" .. table.concat(query, "&")) or "")
        doc.items[#doc.items + 1] = item
      end
    end
  end
  return doc
end

M._encode = encode
M._sample = sample

return M
