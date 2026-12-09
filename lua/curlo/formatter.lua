local M = {}

---@param body string valid JSON text
---@return string
local function pretty_json(body)
  local out, n = {}, 0
  local depth = 0
  local indent_cache = { [0] = "" }
  local function indent(d)
    local v = indent_cache[d]
    if not v then
      v = string.rep("  ", d)
      indent_cache[d] = v
    end
    return v
  end
  local function emit(x)
    n = n + 1
    out[n] = x
  end

  local i, len = 1, #body
  while i <= len do
    local c = body:sub(i, i)
    if c == '"' then
      local j = i + 1
      while true do
        j = body:find('["\\]', j)
        if not j then
          j = len
          break
        end
        if body:sub(j, j) == '"' then
          break
        end
        j = j + 2
      end
      emit(body:sub(i, j))
      i = j + 1
    elseif c == "{" or c == "[" then
      local close = c == "{" and "}" or "]"
      local nxt = body:find("%S", i + 1)
      if nxt and body:sub(nxt, nxt) == close then
        emit(c .. close)
        i = nxt + 1
      else
        depth = depth + 1
        emit(c .. "\n" .. indent(depth))
        i = i + 1
      end
    elseif c == "}" or c == "]" then
      depth = depth - 1
      emit("\n" .. indent(depth) .. c)
      i = i + 1
    elseif c == "," then
      emit(",\n" .. indent(depth))
      i = i + 1
    elseif c == ":" then
      emit(": ")
      i = i + 1
    elseif c:match("%s") then
      i = body:find("%S", i) or len + 1
    else
      local j = body:find("[%s,:%]}]", i) or len + 1
      emit(body:sub(i, j - 1))
      i = j
    end
  end
  return table.concat(out) .. "\n"
end

---@param body string
---@param filter string  jq filter expression (e.g. "." or ".items[]")
---@return string
local function format_json(body, filter)
  filter = filter or "."
  local jq_available = vim.fn.executable("jq") == 1

  if filter == "." and pcall(vim.json.decode, body) then
    return pretty_json(body)
  end

  if jq_available then
    local result = vim.fn.system({ "jq", filter }, body)
    if vim.v.shell_error == 0 and result and result ~= "" then
      return result
    end
    if filter ~= "." then
      vim.notify(
        string.format("[curlo] jq filter failed (exit %d): %s", vim.v.shell_error, vim.trim(result or "")),
        vim.log.levels.ERROR
      )
    end
    return body
  end

  if filter ~= "." then
    vim.notify("[curlo] jq filter requested but `jq` is not installed; showing unfiltered body", vim.log.levels.WARN)
  end
  return body
end

---@param body string
---@return string
local function format_xml(body)
  if vim.fn.executable("xmllint") == 1 then
    local result = vim.fn.system({ "xmllint", "--format", "-" }, body)
    if vim.v.shell_error == 0 and result and result ~= "" then
      return result
    end
  end
  return body
end

---@param body string Raw response body
---@param headers string Raw response headers (optional)
---@param cfg CurloConfig
---@param jq_filter string|nil  optional jq filter to apply when body is JSON
---@return string formatted_body
---@return string filetype suggested filetype for the buffer
function M.format(body, headers, cfg, jq_filter)
  headers = headers or ""
  local ct = ""

  if cfg.max_body_size and cfg.max_body_size > 0 and #body > cfg.max_body_size then
    return body, "text"
  end

  local val = headers:match("[\r\n][Cc]ontent%-[Tt]ype:%s*([^\r\n]+)")
    or headers:match("^[Cc]ontent%-[Tt]ype:%s*([^\r\n]+)")
  if val then
    ct = val:lower()
  end

  if cfg.format_json and (ct:find("application/json") or ct:find("text/json") or body:match("^%s*[%[{]")) then
    return format_json(body, jq_filter or "."), "json"
  end

  if
    cfg.format_xml
    and (ct:find("application/xml") or ct:find("text/xml") or ct:find("text/html") or body:match("^%s*<"))
  then
    return format_xml(body), "xml"
  end

  return body, "text"
end

M._pretty_json = pretty_json

return M
