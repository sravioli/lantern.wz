---@module "lantern.format"

local deps = require "lantern.deps"
local ribbon = deps.ribbon

local M = {}

---@param name? string
---@param atomic? boolean
---@return Ribbon
function M.layout(name, atomic)
  return ribbon:new(name or "Lantern", atomic)
end

return M
