local window = require("curlo.window")
local capture = require("curlo.capture")

local M = {}

local current = nil

---@param argv string[]
---@return string
local function argv_to_str(argv)
  local parts = {}
  for _, a in ipairs(argv) do
    if a:match("^[%w_%-%.:/=@%%+,]+$") then
      table.insert(parts, a)
    else
      table.insert(parts, vim.fn.shellescape(a))
    end
  end
  return table.concat(parts, " ")
end

local BODY_FLAGS = {}
for _, f in ipairs({
  "-d",
  "--data",
  "--data-raw",
  "--data-binary",
  "--data-ascii",
  "--data-urlencode",
  "-F",
  "--form",
  "-T",
  "--upload-file",
  "--json",
}) do
  BODY_FLAGS[f] = true
end

local ARG_FLAGS = {}
for _, f in ipairs({
  "-o",
  "--output",
  "-H",
  "--header",
  "-u",
  "--user",
  "-A",
  "--user-agent",
  "-b",
  "--cookie",
  "-c",
  "--cookie-jar",
  "-e",
  "--referer",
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
  ARG_FLAGS[f] = true
end

local SHORT_ARG = "oHuAbcemxw"
local SHORT_BODY = "dFT"

---@param argv string[]
---@return string url
---@return string method  explicit or implied (-I → HEAD, body → POST, else GET)
local function extract_request_info(argv)
  local explicit, implied = "", "GET"
  local scheme_url, flag_url, positional
  local function mark_body()
    if implied ~= "HEAD" then
      implied = "POST"
    end
  end
  local i = 2
  while i <= #argv do
    local a = argv[i]
    if (a == "-X" or a == "--request") and argv[i + 1] then
      explicit = argv[i + 1]
      i = i + 1
    elseif a:match("^%-X.") then
      explicit = a:sub(3)
    elseif a:match("^%-%-request=") then
      explicit = a:sub(11)
    elseif a == "--url" and argv[i + 1] then
      flag_url = argv[i + 1]
      i = i + 1
    elseif a:match("^%-%-url=") then
      flag_url = a:sub(7)
    elseif a == "--head" then
      implied = "HEAD"
    elseif BODY_FLAGS[a] then
      mark_body()
      i = i + 1
    elseif a:match("^%-%-data[%w%-]*=") then
      mark_body()
    elseif ARG_FLAGS[a] then
      i = i + 1
    elseif a:match("^%-%a+$") and #a > 2 then
      -- combined short flags, e.g. -sSd or -sI; only the last one can take a value
      if a:find("I", 2, true) then
        implied = "HEAD"
      end
      local last = a:sub(-1)
      if SHORT_BODY:find(last, 1, true) then
        mark_body()
        i = i + 1
      elseif SHORT_ARG:find(last, 1, true) then
        i = i + 1
      end
    elseif a == "-I" then
      implied = "HEAD"
    elseif a:match("^https?://") then
      scheme_url = a
    elseif not a:match("^%-") and not positional then
      positional = a
    end
    i = i + 1
  end
  return flag_url or scheme_url or positional or "", explicit ~= "" and explicit or implied
end

---@param argv string[]
---@return string[] modified_argv
---@return string   header_tmp_path
local function inject_header_capture(argv)
  local tmp = vim.fn.tempname()
  local result = { argv[1] } -- "curl"
  table.insert(result, "-D")
  table.insert(result, tmp)
  table.insert(result, "-sS")
  for i = 2, #argv do
    table.insert(result, argv[i])
  end
  return result, tmp
end

---@param argv string[]
---@return boolean
local function has_max_time(argv)
  for i = 2, #argv do
    local a = argv[i]
    if a == "-m" or a == "--max-time" or a:match("^%-%-max%-time=") or a:match("^%-m%d") then
      return true
    end
  end
  return false
end

---@param argv     string[]
---@param cfg      CurloConfig
---@param captures CurloCapture[]|nil  optional capture directives to apply after response
---@param output_file string|nil       optional file path to write the formatted response body
---@param jq_filter  string|nil        optional jq filter to apply to the response body
---@param on_complete fun(ok:boolean)|nil
function M.run(argv, cfg, captures, output_file, jq_filter, on_complete)
  captures = captures or {}
  local cmd_str = argv_to_str(argv)
  local url, method = extract_request_info(argv)
  local modified_argv, header_tmp = inject_header_capture(argv)
  if cfg.max_time and cfg.max_time > 0 and not has_max_time(argv) then
    table.insert(modified_argv, 2, "--max-time")
    table.insert(modified_argv, 3, tostring(cfg.max_time))
  end

  M.cancel()
  local cancel_spinner = window.show_loading(cmd_str, cfg)
  local req = { cancelled = false }

  local function finish(ok)
    if on_complete then
      on_complete(ok)
    end
  end

  local function on_done(body, headers, stderr, exit_code)
    cancel_spinner()
    if exit_code ~= 0 then
      local msg = string.format("curl exited with code %d\n\n%s", exit_code, stderr)
      if body ~= "" then
        msg = msg .. "\n\n--- partial response ---\n" .. body
      end
      window.show_error(msg, cfg)
      finish(false)
      return
    end
    capture.apply_captures(captures, body)
    window.show_result(body, headers, cfg, { url = url, method = method }, output_file, jq_filter)
    finish(true)
  end

  local ok, handle = pcall(vim.system, modified_argv, { text = true }, function(result)
    vim.schedule(function()
      local hf = io.open(header_tmp, "r")
      local headers = ""
      if hf then
        headers = hf:read("*a")
        hf:close()
      end
      os.remove(header_tmp)
      if req.cancelled then
        return
      end
      if current == req then
        current = nil
      end
      on_done(result.stdout or "", headers, result.stderr or "", result.code)
    end)
  end)
  if not ok then
    cancel_spinner()
    os.remove(header_tmp)
    window.show_error("Failed to start curl: " .. tostring(handle), cfg)
    finish(false)
    return
  end
  req.handle = handle
  req.cancel_spinner = cancel_spinner
  current = req
end

---@return boolean cancelled  true if a request was in flight
function M.cancel()
  local req = current
  if not req then
    return false
  end
  current = nil
  req.cancelled = true
  req.cancel_spinner()
  pcall(req.handle.kill, req.handle, 15)
  return true
end

M._argv_to_str = argv_to_str
M._has_max_time = has_max_time
M._extract_request_info = extract_request_info

return M
