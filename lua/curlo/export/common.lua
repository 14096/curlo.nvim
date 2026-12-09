local M = {}

---@class CurloDefinition
---@field name  string  lowercased name
---@field orig  string  name as written
---@field value string

---@param lines string[]
---@return CurloDefinition[] definitions in file order
function M.definitions(lines)
  local defs = {}
  for _, line in ipairs(lines) do
    local name, value = line:match("^%s*@([%w_][%w_%-.]*) *= *(.-)%s*$")
    if name then
      defs[#defs + 1] = { name = name:lower(), orig = name, value = value }
    end
  end
  return defs
end

return M
