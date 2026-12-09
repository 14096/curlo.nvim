local config = require("curlo.config")
local parser = require("curlo.parser")
local runner = require("curlo.runner")
local variables = require("curlo.variables")
local history = require("curlo.history")
local window = require("curlo.window")
local capture = require("curlo.capture")

local M = {}

---@param argv     string[]
---@param lines    string[]   full buffer lines (for @var extraction)
---@param captures CurloCapture[]  directives to apply after the response
---@param output_file string|nil   optional file path to write the response
---@param jq_filter string|nil     optional jq filter to apply to the response body
---@param on_complete fun(ok:boolean)|nil
---@param bufnr number  source buffer (used to locate the .env file)
local function resolve_and_run(argv, lines, captures, output_file, jq_filter, on_complete, bufnr)
  local file_vars = variables.extract_definitions(lines)
  local curl_path = vim.api.nvim_buf_get_name(bufnr)
  local env_vars = variables.load_env_file(curl_path)
  local function go(answers)
    local ctx = variables.build_context(file_vars, env_vars, answers)
    local resolved, unresolved = variables.resolve_argv(argv, ctx)

    if #unresolved > 0 then
      if config.values.abort_on_unresolved then
        vim.notify("[curlo] Aborted, unresolved variables: " .. table.concat(unresolved, ", "), vim.log.levels.ERROR)
        if on_complete then
          on_complete(false)
        end
        return
      end
      vim.notify("[curlo] Unresolved variables: " .. table.concat(unresolved, ", "), vim.log.levels.WARN)
    end

    runner.run(resolved, config.values, captures, output_file, jq_filter, on_complete)
  end

  local prompts = variables.find_prompts(argv)
  if #prompts == 0 then
    go(nil)
    return
  end
  variables.ask_prompts(prompts, function(answers)
    if not answers then
      vim.notify("[curlo] Request cancelled (prompt dismissed)", vim.log.levels.INFO)
      if on_complete then
        on_complete(false)
      end
      return
    end
    go(answers)
  end)
end

function M.run_curl_at_cursor()
  local bufnr = vim.api.nvim_get_current_buf()
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local cursor_row = vim.api.nvim_win_get_cursor(0)[1]

  local argv, output_file, jq_filter = parser.find_at_cursor(lines, cursor_row)
  if not argv then
    vim.notify("[curlo] No curl command found at cursor", vim.log.levels.WARN)
    return
  end

  local captures = capture.find_captures_at_cursor(lines, cursor_row)
  resolve_and_run(argv, lines, captures, output_file, jq_filter, nil, bufnr)
end

function M.run_all()
  local bufnr = vim.api.nvim_get_current_buf()
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local cmds = parser.extract_all(lines)
  if #cmds == 0 then
    vim.notify("[curlo] No curl commands found in buffer", vim.log.levels.WARN)
    return
  end
  local idx = 0
  local function next_cmd()
    idx = idx + 1
    local cmd = cmds[idx]
    if not cmd then
      return
    end
    local caps = capture.find_captures_at_cursor(lines, cmd.start_row or 1)
    resolve_and_run(cmd.argv, lines, caps, cmd.output_file, cmd.jq_filter, function(ok)
      if ok then
        next_cmd()
      else
        vim.notify("[curlo] Run all stopped: request failed", vim.log.levels.WARN)
      end
    end, bufnr)
  end
  next_cmd()
end

function M.cancel()
  if runner.cancel() then
    vim.notify("[curlo] Request cancelled", vim.log.levels.INFO)
  else
    vim.notify("[curlo] No request in flight", vim.log.levels.INFO)
  end
end

function M.open_history()
  local entries = history.all()
  if #entries == 0 then
    vim.notify("[curlo] No history yet", vim.log.levels.INFO)
    return
  end

  local items = {}
  for i = #entries, 1, -1 do
    local e = entries[i]
    local req = e.request or {}
    local method = (req.method and req.method ~= "") and (req.method .. " ") or "GET "
    local url = req.url or "(unknown)"
    local status = e.headers and (e.headers:match("^HTTP/[^\r\n]+") or "") or ""
    table.insert(items, {
      index = i,
      label = string.format("[%s]  %s%s  %s", e.timestamp or "??:??:??", method, url, status),
      entry = e,
    })
  end

  vim.ui.select(items, {
    prompt = "curlo history",
    format_item = function(item)
      return item.label
    end,
  }, function(choice)
    if not choice then
      return
    end
    history.jump(choice.index)
    window.open_entry(choice.entry, config.values)
  end)
end

---@param path string
---@param format "postman"|"openapi"|nil  autodetected when nil
function M.import(path, format)
  local importer = require("curlo.import")
  local lines, err, count = importer.import_file(path, format)
  if not lines then
    vim.notify("[curlo] Import failed: " .. err, vim.log.levels.ERROR)
    return
  end
  vim.cmd("new")
  local buf = vim.api.nvim_get_current_buf()
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
  vim.bo[buf].filetype = "curl"
  vim.notify(string.format("[curlo] Imported %d request(s); save the buffer with :w <name>.curl", count))
end

---@param path string|nil
---@param format "shell"|"postman"|nil  defaults to "shell"
function M.export(path, format)
  local written, err, count, warnings = require("curlo.export").export_buffer(vim.api.nvim_get_current_buf(), path, format)
  if not written then
    vim.notify("[curlo] Export failed: " .. err, vim.log.levels.ERROR)
    return
  end
  local msg = string.format("[curlo] Exported %d request(s) to %s", count, written)
  if warnings and #warnings > 0 then
    msg = msg .. "\n  - " .. table.concat(warnings, "\n  - ")
  end
  vim.notify(msg, #(warnings or {}) > 0 and vim.log.levels.WARN or vim.log.levels.INFO)
end

---@param user_config CurloConfig?
function M.setup(user_config)
  config.setup(user_config)

  local group = vim.api.nvim_create_augroup("curlo_nvim", { clear = true })

  vim.api.nvim_create_autocmd("FileType", {
    group = group,
    pattern = "curl",
    callback = function(ev)
      local buf = ev.buf
      local opts = vim.tbl_extend("force", config.values.keymap_opts, { buffer = buf })
      vim.keymap.set("n", config.values.keymap, M.run_curl_at_cursor, opts)
    end,
  })

  vim.api.nvim_create_user_command("CurloRun", M.run_curl_at_cursor, { desc = "Run the curl command under the cursor" })
  vim.api.nvim_create_user_command("CurloRunAll", M.run_all, { desc = "Run all curl commands in the current buffer" })
  vim.api.nvim_create_user_command(
    "CurloHistory",
    M.open_history,
    { desc = "Browse session history of curl responses" }
  )
  vim.api.nvim_create_user_command("CurloCancel", M.cancel, { desc = "Cancel the in-flight curl request" })
  vim.api.nvim_create_user_command("CurloImport", function(opts)
    local args = opts.fargs
    local format
    if args[1] == "postman" or args[1] == "openapi" then
      format = table.remove(args, 1)
    end
    if #args == 0 then
      vim.notify("[curlo] Usage: :CurloImport [postman|openapi] {file}", vim.log.levels.WARN)
      return
    end
    M.import(table.concat(args, " "), format)
  end, {
    nargs = "+",
    complete = "file",
    desc = "Import a Postman collection or OpenAPI spec into a new .curl buffer",
  })
  vim.api.nvim_create_user_command("CurloExport", function(opts)
    local args = opts.fargs
    local format
    if args[1] == "shell" or args[1] == "postman" then
      format = table.remove(args, 1)
    end
    M.export(#args > 0 and table.concat(args, " ") or nil, format)
  end, {
    nargs = "*",
    complete = function(arglead, cmdline)
      if #vim.split(cmdline, "%s+", { trimempty = true }) <= 2 and not cmdline:match("%s%S+%s") then
        local matches = vim.tbl_filter(function(f)
          return f:find("^" .. vim.pesc(arglead))
        end, require("curlo.export").formats)
        vim.list_extend(matches, vim.fn.getcompletion(arglead, "file"))
        return matches
      end
      return vim.fn.getcompletion(arglead, "file")
    end,
    desc = "Export the buffer's curl commands as a shell script or Postman collection",
  })
  vim.api.nvim_create_user_command("CurloReset", function()
    capture.clear_runtime()
    vim.notify("[curlo] Runtime variables cleared", vim.log.levels.INFO)
  end, { desc = "Clear all captured runtime variables" })
end

return M
