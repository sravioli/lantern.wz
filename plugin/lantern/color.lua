---@module "lantern.color"

local config = require "lantern.config"
local deps = require "lantern.deps"
local logger = deps.log.new "Lantern"
local ribbon = deps.ribbon

---@class Lantern.ColorModule
local M = {}

---@class Lantern.ColorContext
---@field name? string

local function apply_text_style(style)
  return style.intensity
    or (style.italic and "Italic")
    or (style.strikethrough and "Strikethrough")
    or (style.underline ~= nil and style.underline ~= "None" and style.underline)
end

local function fallback_set_tab_button(cfg, scheme)
  cfg.tab_bar_style = cfg.tab_bar_style or {}

  local symbol = require("lantern.deps").symbol
  local right = symbol "Sep.tb.right"
  local left = symbol "Sep.tb.left"

  local states = { "new_tab", "new_tab_hover" }
  for i = 1, #states do
    local state = states[i]
    local style = scheme.tab_bar[state]
    local attr = apply_text_style(style)
    local tab = ribbon:new "LanternTabButton"

    tab:append(style.bg_color, scheme.tab_bar.background, right, attr)
    tab:append(style.bg_color, style.fg_color, " + ", attr)
    tab:append(style.bg_color, scheme.tab_bar.background, left, attr)

    cfg.tab_bar_style[state] = tab:format()
  end
end

---Set the tab button style from a Lantern colorscheme.
---@param cfg table
---@param scheme table
---@param name? string
function M.set_tab_button(cfg, scheme, name)
  local formatter = config.get().color.set_tab_button
  if type(formatter) == "function" then
    local ok, err = pcall(formatter, cfg, scheme, { name = name })
    if ok then
      return
    end

    if config.get().log.enabled then
      logger:warn("color tab button formatter failed: %s", tostring(err))
    end
  end

  fallback_set_tab_button(cfg, scheme)
end

---True when no background layer is an image or gradient, so a scheme may
---replace the background.
---@param layers any
---@return boolean
local function only_color_layers(layers)
  if type(layers) ~= "table" then
    return true
  end
  for _, layer in ipairs(layers) do
    local source = type(layer) == "table" and layer.source
    if type(source) ~= "table" or source.Color == nil then
      return false
    end
  end
  return true
end

---Apply a colorscheme to a WezTerm config override table. The background
---layer is set only when the current background has no image or gradient.
---@param cfg table
---@param scheme table
---@param name string
---@param window? table Window whose effective background is checked when `cfg` has none.
function M.apply_scheme(cfg, scheme, name, window)
  local opacity = config.get().color.opacity or 1

  cfg.color_scheme = name
  cfg.color_schemes = cfg.color_schemes or {}
  cfg.color_schemes[name] = scheme
  cfg.char_select_bg_color = scheme.brights[6]
  cfg.char_select_fg_color = scheme.background
  cfg.command_palette_bg_color = scheme.brights[6]
  cfg.command_palette_fg_color = scheme.background
  local current = cfg.background
  if current == nil and window and window.effective_config then
    current = window:effective_config().background
  end
  if only_color_layers(current) then
    cfg.background = {
      {
        source = { Color = scheme.background },
        width = "100%",
        height = "100%",
        opacity = opacity,
      },
    }
  end
  M.set_tab_button(cfg, scheme, name)

  -- The fancy tab bar reads neither its titlebar nor its tab colors from the
  -- scheme, only from window_frame and colors.tab_bar.
  local tab_bar = scheme.tab_bar
  if tab_bar then
    local bar = tab_bar.background or scheme.background
    local inactive = tab_bar.inactive_tab or {}
    local frame = cfg.window_frame or {}
    frame.active_titlebar_bg = bar
    frame.inactive_titlebar_bg = bar
    frame.active_titlebar_fg = scheme.foreground
    frame.inactive_titlebar_fg = inactive.fg_color or scheme.foreground
    frame.active_titlebar_border_bottom = bar
    frame.inactive_titlebar_border_bottom = bar
    cfg.window_frame = frame
    cfg.colors = cfg.colors or {}
    cfg.colors.tab_bar = tab_bar
  end
end

---Load a built-in colorscheme flame and return its scheme table.
---@param name string
---@return table|nil
function M.scheme(name)
  local ok, flame = pcall(require, "lantern.flames.colorschemes." .. name)
  if ok and flame and flame.scheme then
    return flame.scheme
  end
  return nil
end

return M
