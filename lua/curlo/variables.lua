local capture = require("curlo.capture")

local M = {}

math.randomseed(vim.uv.hrtime() % 2147483647)

---@return string UUID v4
local function generate_uuid()
  local random = math.random
  local fmt = "%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x"
  return string.format(
    fmt,
    random(0, 255),
    random(0, 255),
    random(0, 255),
    random(0, 255),
    random(0, 255),
    random(0, 255),
    bit.bor(random(0, 255), 0x40),
    random(0, 255),
    bit.bor(random(0, 255), 0x80),
    random(0, 255),
    random(0, 255),
    random(0, 255),
    random(0, 255),
    random(0, 255),
    random(0, 255),
    random(0, 255)
  )
end

---@return string Unix timestamp in seconds
local function get_timestamp()
  return tostring(os.time())
end

---@return string Date in yyyy-MM-dd format
local function get_date()
  return os.date("%Y-%m-%d")
end

---@return string Random integer from 1 to 9999
local function get_random_int()
  return tostring(math.random(1, 9999))
end

---@param lines string[]
---@return table<string,string>  map of lowercased name → raw value
function M.extract_definitions(lines)
  local vars = {}
  for _, line in ipairs(lines) do
    local name, value = line:match("^%s*@([%w_][%w_%-.]*) *= *(.-)%s*$")
    if name then
      vars[name:lower()] = value
    end
  end
  return vars
end

---@param path string  absolute path to the .env file
---@return table<string,string>
local function load_dotenv(path)
  local vars = {}
  local f = io.open(path, "r")
  if not f then
    return vars
  end
  for line in f:lines() do
    line = line:match("^%s*(.-)%s*$") -- trim
    if line ~= "" and line:sub(1, 1) ~= "#" then
      local key, val = line:match("^([%w_][%w_%.]*)%s*=%s*(.*)$")
      if key then
        val = val:match('^"(.*)"$') or val:match("^'(.*)'$") or val
        vars[key] = val
      end
    end
  end
  f:close()
  return vars
end

local env_cache = {}

---@param path string
---@return table<string,string>
local function load_dotenv_cached(path)
  local stat = vim.uv.fs_stat(path)
  if not stat then
    env_cache[path] = nil
    return {}
  end
  local mtime = stat.mtime.sec * 1e9 + stat.mtime.nsec
  local cached = env_cache[path]
  if cached and cached.mtime == mtime and cached.size == stat.size then
    return cached.vars
  end
  local vars = load_dotenv(path)
  env_cache[path] = { mtime = mtime, size = stat.size, vars = vars }
  return vars
end

---@param curl_file_path string
---@return table<string,string>
function M.load_env_file(curl_file_path)
  if not curl_file_path or curl_file_path == "" then
    return {}
  end
  local dir = vim.fn.fnamemodify(curl_file_path, ":p:h")
  local found = vim.fs.find(".env", { path = dir, upward = true, type = "file", limit = 1 })[1]
  if not found then
    return {}
  end
  return load_dotenv_cached(found)
end

---@param file_vars table<string,string>  from extract_definitions (lowercased keys)
---@param env_vars  table<string,string>  from load_env_file (original case keys)
---@param overrides table<string,string>|nil  exact-key values (e.g. prompt answers) checked first
---@return table<string,string>
function M.build_context(file_vars, env_vars, overrides)
  overrides = overrides or {}
  local runtime = capture.runtime()
  local env_lower = {}
  for k, v in pairs(env_vars) do
    local lk = k:lower()
    if env_lower[lk] == nil or k == lk then
      env_lower[lk] = v
    end
  end
  return setmetatable({}, {
    __index = function(_, key)
      local ov = overrides[key]
      if ov ~= nil then
        return ov
      end
      local lkey = key:lower()

      if lkey == "uuid" then
        return generate_uuid()
      elseif lkey == "timestamp" then
        return get_timestamp()
      elseif lkey == "date" then
        return get_date()
      elseif lkey == "randomint" then
        return get_random_int()
      end

      local rv = runtime[lkey]
      if rv ~= nil then
        return rv
      end
      local fv = file_vars[lkey]
      if fv ~= nil then
        return fv
      end
      local ev = env_vars[key]
      if ev ~= nil then
        return ev
      end
      ev = env_lower[lkey]
      if ev ~= nil then
        return ev
      end
      return os.getenv(key)
    end,
  })
end

local MAX_EXPANSION_DEPTH = 10

---@class CurloPrompt
---@field key     string  the full placeholder content, e.g. "?name:default"
---@field name    string  label shown to the user
---@field default string|nil

---@type table<string,string>  last answer per prompt name, offered as the next default
local last_answers = {}

---@param argv string[]
---@return CurloPrompt[]  unique prompts, in order of appearance
function M.find_prompts(argv)
  local prompts, seen = {}, {}
  for _, token in ipairs(argv) do
    for inner in token:gmatch("{{([^}]+)}}") do
      local key = inner:match("^%s*(.-)%s*$")
      if key:sub(1, 1) == "?" and not seen[key] then
        seen[key] = true
        local name, default = key:match("^%?([^:]+):(.*)$")
        table.insert(prompts, { key = key, name = name or key:sub(2), default = default })
      end
    end
  end
  return prompts
end

---Ask for each prompt in turn via vim.ui.input.
---@param prompts CurloPrompt[]
---@param on_done fun(answers:table<string,string>|nil)  nil when the user cancelled
function M.ask_prompts(prompts, on_done)
  local answers = {}
  local function step(i)
    local p = prompts[i]
    if not p then
      on_done(answers)
      return
    end
    local initial = last_answers[p.name] or p.default or ""
    vim.ui.input({ prompt = p.name .. ": ", default = initial }, function(input)
      if input == nil then
        on_done(nil)
        return
      end
      if input == "" then
        input = p.default or ""
      end
      answers[p.key] = input
      last_answers[p.name] = input
      step(i + 1)
    end)
  end
  step(1)
end

---@param s string
---@param ctx table<string,string>
---@param unresolved string[]
---@param stack table<string,boolean>  names currently being expanded (cycle guard)
---@param depth number
---@return string
local function substitute(s, ctx, unresolved, stack, depth)
  if not s:find("{{", 1, true) then
    return s
  end
  local result = s:gsub("{{([^}]+)}}", function(name)
    name = name:match("^%s*(.-)%s*$")
    local val = ctx[name]
    if val == nil or stack[name:lower()] or depth >= MAX_EXPANSION_DEPTH then
      if val == nil then
        unresolved[#unresolved + 1] = name
      end
      return "{{" .. name .. "}}"
    end
    stack[name:lower()] = true
    local expanded = substitute(val, ctx, unresolved, stack, depth + 1)
    stack[name:lower()] = nil
    return expanded
  end)
  return result
end

---@param argv string[]
---@param ctx table<string,string>
---@return string[] resolved_argv
---@return string[] unresolved  deduplicated list of unresolved names
function M.resolve_argv(argv, ctx)
  local resolved = {}
  local unresolved_set = {}
  for _, token in ipairs(argv) do
    local unres = {}
    table.insert(resolved, substitute(token, ctx, unres, {}, 0))
    for _, name in ipairs(unres) do
      unresolved_set[name] = true
    end
  end
  local unresolved = {}
  for name in pairs(unresolved_set) do
    table.insert(unresolved, name)
  end
  table.sort(unresolved)
  return resolved, unresolved
end

return M
