---@module "lantern.flames.font-sizes.font-sizes"

---@class Lantern.Flame
local M = {}

local config = require "lantern.config"

M.glow = function()
  local sizes = {}
  for i = 8, 30 do
    sizes[#sizes + 1] = { label = ("%2dpt"):format(i), id = tostring(i) }
  end
  -- Its own id: the default size as id would replace that size's entry.
  sizes[#sizes + 1] = { id = "reset", label = "Reset" }

  return sizes
end

M.ignite = function(Config, opts)
  -- Reset with no configured size drops the override: the config file's size returns.
  Config.font_size = tonumber(opts.choice.id) or config.get().default_font.font_size
end

return M
