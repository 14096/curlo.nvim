local parser = require("curlo.parser")
local capture = require("curlo.capture")
local common = require("curlo.export.common")

local M = {}

local SCHEMA = "https://schema.getpostman.com/json/collection/v2.1.0/collection.json"

local function obj(...)
  return { __ordered = true, ... }
end

local function encode(v, level)
  level = level or 0
  if type(v) ~= "table" then
    return vim.json.encode(v)
  end
  local pad, pad_in = string.rep("  ", level), string.rep("  ", level + 1)
  local parts = {}
  if v.__ordered then
    for _, pair in ipairs(v) do
      if pair[2] ~= nil then
        parts[#parts + 1] = pad_in .. vim.json.encode(pair[1]) .. ": " .. encode(pair[2], level + 1)
      end
    end
    if #parts == 0 then
      return "{}"
    end
    return "{\n" .. table.concat(parts, ",\n") .. "\n" .. pad .. "}"
  end
  if #v == 0 then
    return "[]"
  end
  for _, x in ipairs(v) do
    parts[#parts + 1] = pad_in .. encode(x, level + 1)
  end
  return "[\n" .. table.concat(parts, ",\n") .. "\n" .. pad .. "]"
end

local DYNAMIC = { uuid = "$guid", timestamp = "$timestamp", randomint = "$randomInt" }

---Convert curlo placeholders to Postman syntax; prompts become collection variables.
---@param s string
---@param vars table  { list = {}, seen = {} } collection variables being collected
---@return string
local function pm(s, vars)
  return (s:gsub("{{([^}]+)}}", function(inner)
    local name = inner:match("^%s*(.-)%s*$")
    if name:sub(1, 1) == "?" then
      local key, default = name:match("^%?([^:]+):(.*)$")
      key = key or name:sub(2)
      if not vars.seen[key:lower()] then
        vars.seen[key:lower()] = true
        vars.list[#vars.list + 1] = { key, default or "" }
      end
      return "{{" .. key .. "}}"
    end
    local dyn = DYNAMIC[name:lower()]
    if dyn then
      return "{{" .. dyn .. "}}"
    end
    return "{{" .. name .. "}}"
  end))
end

local LONG = {
  ["-X"] = "--request",
  ["-H"] = "--header",
  ["-d"] = "--data",
  ["-F"] = "--form",
  ["-u"] = "--user",
  ["-I"] = "--head",
  ["-G"] = "--get",
  ["-A"] = "--user-agent",
  ["-b"] = "--cookie",
  ["-e"] = "--referer",
  ["-T"] = "--upload-file",
}

local TAKES_VALUE = {}
for _, f in ipairs({
  "--request",
  "--header",
  "--data",
  "--data-raw",
  "--data-binary",
  "--data-ascii",
  "--data-urlencode",
  "--json",
  "--form",
  "--user",
  "--user-agent",
  "--cookie",
  "--referer",
  "--url",
  "--upload-file",
  "-o",
  "--output",
  "-c",
  "--cookie-jar",
  "-m",
  "--max-time",
  "--connect-timeout",
  "-x",
  "--proxy",
  "--cert",
  "--key",
  "--cacert",
  "--retry",
  "-w",
  "--write-out",
}) do
  TAKES_VALUE[f] = true
end

---Split "a=b" at the first "=".
local function split_kv(s)
  local k, v = s:match("^([^=]*)=(.*)$")
  if k then
    return k, v
  end
  return s, ""
end

---Normalise argv into a flat list of { flag, value } (combined short flags expanded).
local function flags_of(argv)
  local out, i = {}, 2
  while i <= #argv do
    local a = argv[i]
    local flag, value
    if a:match("^%-%-[%w%-]+=") then
      flag, value = a:match("^(%-%-[%w%-]+)=(.*)$")
    elseif a:match("^%-%-") then
      flag = a
    elseif a:match("^%-%a$") then
      flag = LONG[a] or a
    elseif a:match("^%-%a.+$") then
      local letters = a:sub(2)
      local consumed = false
      for idx = 1, #letters do
        local f = "-" .. letters:sub(idx, idx)
        local long = LONG[f] or f
        if TAKES_VALUE[long] or TAKES_VALUE[f] then
          local rest = letters:sub(idx + 1)
          if rest ~= "" then
            out[#out + 1] = { long, rest }
          else
            out[#out + 1] = { long, argv[i + 1] }
            i = i + 1
          end
          consumed = true
          break
        end
        out[#out + 1] = { long }
      end
      if not consumed then
        flag = nil
      end
      i = i + 1
      goto continue
    else
      out[#out + 1] = { "url", a }
      i = i + 1
      goto continue
    end
    if value == nil and TAKES_VALUE[flag] then
      value = argv[i + 1]
      i = i + 1
    end
    out[#out + 1] = { flag, value }
    i = i + 1
    ::continue::
  end
  return out
end

---@param raw string
---@return table url object
local function url_object(raw)
  local protocol, rest = raw:match("^(%a[%w+.-]*)://(.*)$")
  rest = rest or raw
  local without_query, query = rest:match("^([^?]*)%?(.*)$")
  without_query = without_query or rest
  local host_port, path = without_query:match("^([^/]*)/(.*)$")
  host_port = host_port or without_query
  local host, port = host_port:match("^(.-):(%d+)$")
  host = host or host_port
  local host_parts = {}
  if host:find("{{", 1, true) then
    host_parts[1] = host
  else
    for part in host:gmatch("[^.]+") do
      host_parts[#host_parts + 1] = part
    end
  end
  local path_parts = {}
  for part in (path or ""):gmatch("[^/]+") do
    path_parts[#path_parts + 1] = part
  end
  local q
  if query and query ~= "" then
    q = {}
    for pair in query:gmatch("[^&]+") do
      local k, v = split_kv(pair)
      q[#q + 1] = obj({ "key", k }, { "value", v })
    end
  end
  return obj(
    { "raw", raw },
    { "protocol", protocol },
    { "host", host_parts },
    { "port", port },
    { "path", #path_parts > 0 and path_parts or nil },
    { "query", q }
  )
end

local function basic_auth(user_pass)
  local user, pass = user_pass:match("^([^:]*):(.*)$")
  user = user or user_pass
  return obj(
    { "type", "basic" },
    {
      "basic",
      {
        obj({ "key", "username" }, { "value", user }, { "type", "string" }),
        obj({ "key", "password" }, { "value", pass or "" }, { "type", "string" }),
      },
    }
  )
end

---@param argv string[]
---@param vars table
---@return table|nil request   Postman `request` object
local function request_of(argv, vars)
  local method, url, user
  local headers, data, urlencoded, form = {}, {}, {}, {}
  local file_body
  local head, get = false, false

  for _, f in ipairs(flags_of(argv)) do
    local flag, value = f[1], f[2]
    if flag == "--request" then
      method = value
    elseif flag == "--url" or flag == "url" then
      url = url or value
    elseif flag == "--header" and value then
      local k, v = value:match("^%s*([^:]+):%s*(.*)$")
      if k then
        headers[#headers + 1] = { k, v }
      end
    elseif flag == "--user-agent" and value then
      headers[#headers + 1] = { "User-Agent", value }
    elseif flag == "--cookie" and value and value:find("=", 1, true) then
      headers[#headers + 1] = { "Cookie", value }
    elseif flag == "--referer" and value then
      headers[#headers + 1] = { "Referer", value }
    elseif (flag == "--data" or flag == "--data-raw" or flag == "--data-ascii" or flag == "--data-binary") and value then
      if value:sub(1, 1) == "@" and flag ~= "--data-raw" then
        file_body = value:sub(2)
      else
        data[#data + 1] = value
      end
    elseif flag == "--json" and value then
      data[#data + 1] = value
      headers[#headers + 1] = { "Content-Type", "application/json" }
      headers[#headers + 1] = { "Accept", "application/json" }
    elseif flag == "--data-urlencode" and value then
      local k, v = value:match("^([^=@]*)=(.*)$")
      urlencoded[#urlencoded + 1] = { k or "", v or value }
    elseif flag == "--form" and value then
      local k, v = split_kv(value)
      form[#form + 1] = { k, v }
    elseif flag == "--upload-file" and value then
      file_body = value
      method = method or "PUT"
    elseif flag == "--user" and value then
      user = value
    elseif flag == "--head" then
      head = true
    elseif flag == "--get" then
      get = true
    end
  end
  if not url then
    return nil
  end

  local body
  if #form > 0 then
    local items = {}
    for _, p in ipairs(form) do
      if p[2]:sub(1, 1) == "@" then
        items[#items + 1] = obj({ "key", p[1] }, { "type", "file" }, { "src", p[2]:sub(2) })
      else
        items[#items + 1] = obj({ "key", p[1] }, { "value", pm(p[2], vars) }, { "type", "text" })
      end
    end
    body = obj({ "mode", "formdata" }, { "formdata", items })
  elseif #urlencoded > 0 and #data == 0 then
    local items = {}
    for _, p in ipairs(urlencoded) do
      items[#items + 1] = obj({ "key", p[1] }, { "value", pm(p[2], vars) }, { "type", "text" })
    end
    body = obj({ "mode", "urlencoded" }, { "urlencoded", items })
  elseif file_body then
    body = obj({ "mode", "file" }, { "file", obj({ "src", file_body }) })
  elseif #data > 0 then
    local text = table.concat(data, "&")
    local is_json = false
    for _, h in ipairs(headers) do
      if h[1]:lower() == "content-type" and h[2]:lower():find("json", 1, true) then
        is_json = true
      end
    end
    if not is_json and text:match("^%s*[%[{]") and pcall(vim.json.decode, text) then
      is_json = true
    end
    body = obj(
      { "mode", "raw" },
      { "raw", pm(text, vars) },
      { "options", is_json and obj({ "raw", obj({ "language", "json" }) }) or nil }
    )
  end

  if get and body and body.__ordered and body[1][2] == "raw" then
    url = url .. (url:find("?", 1, true) and "&" or "?") .. body[2][2]
    body = nil
  end

  if not method then
    method = head and "HEAD" or ((body or #data > 0) and "POST" or "GET")
  end

  local auth
  if user then
    auth = basic_auth(pm(user, vars))
  end
  local header_items = {}
  for _, h in ipairs(headers) do
    local token = h[1]:lower() == "authorization" and h[2]:match("^[Bb]earer%s+(.+)$")
    if token and not auth then
      auth = obj(
        { "type", "bearer" },
        { "bearer", { obj({ "key", "token" }, { "value", pm(token, vars) }, { "type", "string" }) } }
      )
    else
      header_items[#header_items + 1] = obj({ "key", h[1] }, { "value", pm(h[2], vars) })
    end
  end

  return obj(
    { "method", method:upper() },
    { "header", header_items },
    { "body", body },
    { "url", url_object(pm(url, vars)) },
    { "auth", auth }
  )
end

---@param segs (string|number)[]
---@return string JS expression reading from `json`
local function js_path(segs)
  local e = "json"
  for _, seg in ipairs(segs) do
    if type(seg) == "number" then
      e = seg < 0 and string.format("%s.at(%d)", e, seg) or string.format("%s[%d]", e, seg)
    else
      e = string.format("%s[%s]", e, vim.json.encode(seg))
    end
  end
  return e
end

---@param caps CurloCapture[]
---@return table|nil event
local function capture_event(caps)
  local exec = { "const json = pm.response.json();" }
  for _, c in ipairs(caps) do
    local segs = capture._parse_path(c.path)
    if segs then
      exec[#exec + 1] = string.format(
        "{ const v = %s; if (v !== undefined && v !== null) pm.collectionVariables.set(%s, typeof v === 'object' ? JSON.stringify(v) : v); }",
        js_path(segs),
        vim.json.encode(c.var)
      )
    end
  end
  if #exec == 1 then
    return nil
  end
  return obj({ "listen", "test" }, { "script", obj({ "type", "text/javascript" }, { "exec", exec }) })
end

local function is_rule(line)
  local body = line:match("^%s*#%s*(.-)%s*$")
  if not body or #body < 4 then
    return false
  end
  local rest = body
  for _, ch in ipairs({ "─", "━", "═", "=", "-", "_", "*", "~" }) do
    rest = rest:gsub(ch == "-" and "%-" or (ch == "*" and "%*" or ch), "")
  end
  return rest == ""
end

---@param lines string[]
---@return table[] folders  { row = number, title = string }
---@return table<number,boolean> banner_rows
local function find_folders(lines)
  local folders, banner = {}, {}
  for i = 1, #lines - 2 do
    if is_rule(lines[i]) and is_rule(lines[i + 2]) then
      local title = lines[i + 1]:match("^%s*#%s*(.-)%s*$")
      if title and title ~= "" and not is_rule(lines[i + 1]) then
        folders[#folders + 1] = { row = i, title = title }
        banner[i], banner[i + 1], banner[i + 2] = true, true, true
      end
    end
  end
  return folders, banner
end

---@param lines string[]
---@param row number  1-based start row of the request
---@param banner table<number,boolean>
---@return string|nil
local function name_above(lines, row, banner)
  local first
  local i = row - 1
  while i >= 1 and lines[i]:match("^%s*#") and not banner[i] and not is_rule(lines[i]) do
    first = lines[i]:match("^%s*#%s*(.-)%s*$")
    i = i - 1
  end
  if first and first ~= "" then
    return first
  end
end

---@param lines string[]
---@param source string|nil
---@return string[] json
---@return number count
---@return string[] warnings
function M.convert(lines, source)
  local cmds = parser.extract_all(lines)
  local folders, banner = find_folders(lines)
  local vars = { list = {}, seen = {} }
  for _, d in ipairs(common.definitions(lines)) do
    if not vars.seen[d.name] then
      vars.seen[d.name] = true
      vars.list[#vars.list + 1] = { d.orig, d.value }
    end
  end
  local defined_count = #vars.list

  local root, folder_items, current_folder = {}, {}, nil
  local warnings, count = {}, 0
  local jq_dropped, redirect_dropped, skipped = 0, 0, 0

  for _, cmd in ipairs(cmds) do
    local request = request_of(cmd.argv, vars)
    if not request then
      skipped = skipped + 1
    else
      local url = request[4][2][1][2]
      local method = request[1][2]
      local name = name_above(lines, cmd.start_row or 1, banner) or (method .. " " .. url)
      local caps = capture.find_captures_at_cursor(lines, cmd.start_row or 1)
      local event = #caps > 0 and capture_event(caps) or nil
      local item = obj(
        { "name", pm(name, vars) },
        { "event", event and { event } or nil },
        { "request", request }
      )
      if cmd.jq_filter then
        jq_dropped = jq_dropped + 1
      end
      if cmd.output_file then
        redirect_dropped = redirect_dropped + 1
      end

      local folder
      for _, f in ipairs(folders) do
        if f.row < (cmd.start_row or 1) then
          folder = f
        end
      end
      if folder then
        if folder ~= current_folder then
          current_folder = folder
          local entry = { title = folder.title, items = {} }
          folder_items[#folder_items + 1] = entry
          root[#root + 1] = entry
        end
        local entry = folder_items[#folder_items]
        entry.items[#entry.items + 1] = item
      else
        root[#root + 1] = item
      end
      count = count + 1
    end
  end

  local items = {}
  for _, e in ipairs(root) do
    if e.title then
      items[#items + 1] = obj({ "name", e.title }, { "item", e.items })
    else
      items[#items + 1] = e
    end
  end

  local variables = {}
  for _, v in ipairs(vars.list) do
    variables[#variables + 1] = obj({ "key", v[1] }, { "value", v[2] }, { "type", "string" })
  end

  local name = source and source:gsub("%.curl$", "") or "curlo export"
  local collection = obj(
    { "info", obj({ "name", name }, { "schema", SCHEMA }) },
    { "item", items },
    { "variable", #variables > 0 and variables or nil }
  )

  if jq_dropped > 0 then
    warnings[#warnings + 1] = string.format("%d `| jq` filter(s) have no Postman equivalent and were dropped", jq_dropped)
  end
  if redirect_dropped > 0 then
    warnings[#warnings + 1] = string.format("%d `>>` redirect(s) were dropped", redirect_dropped)
  end
  if skipped > 0 then
    warnings[#warnings + 1] = string.format("%d command(s) without a URL were skipped", skipped)
  end
  if #vars.list > defined_count then
    warnings[#warnings + 1] = "prompt variables ({{?x}}) became collection variables"
  end

  return vim.split(encode(collection) .. "\n", "\n", { plain = true }), count, warnings
end

M._encode = encode

return M
