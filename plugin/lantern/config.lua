---@module "lantern.config"

local deps = require "lantern.deps"
local tbl = deps.warp.table

---@class Lantern.Config
---@field log Lantern.LogConfig
---@field persistence Lantern.PersistenceConfig
---@field defaults Lantern.DefaultConfig
---@field default_font table
---@field color Lantern.ColorConfig
---@field validate boolean Set to `false` to skip option validation (and never load warden).
---@class Lantern.ConfigModule
local M = {}

---@class Lantern.LogConfig
---@field enabled boolean

---@class Lantern.PersistenceConfig
---@field enabled boolean
---@field path? string
---@field legacy_path? string
---@field reset_behavior "clear"|"persist"

---@class Lantern.ColorConfig
---@field opacity number
---@field set_tab_button? fun(config: table, scheme: table, ctx: Lantern.ColorContext)

---@class Lantern.DefaultConfig
---@field title string
---@field sort_by string
---@field fuzzy boolean
---@field description string
---@field fuzzy_description string
---@field alphabet string
---@field icons Lantern.Icons
---@field comp fun(sort_by: string): fun(a: Lantern.Choice, b: Lantern.Choice): boolean
---@field format_choices Lantern.FormatChoices
---@field format_description Lantern.FormatDescription

---@alias Lantern.FormatChoices fun(choices: table, ctx: Lantern.BuildContext): Lantern.Choice[]
---@alias Lantern.FormatDescription fun(desc: string, fuzzy: boolean, icons: Lantern.Icons): string

---@class Lantern.Icons
---@field lantern string
---@field fuzzy { ico: string, punct: string }
---@field exact { ico: string, punct: string }

local symbol = require("lantern.deps").symbol

local function default_comp(sort_by)
  return function(a, b)
    local a_label = tostring(a.label or "")
    local b_label = tostring(b.label or "")
    local a_is_reset = tostring(a.id):lower() == "reset"
      or a_label:lower():find("reset", 1, true) ~= nil
    local b_is_reset = tostring(b.id):lower() == "reset"
      or b_label:lower():find("reset", 1, true) ~= nil

    if a_is_reset ~= b_is_reset then
      return a_is_reset
    end

    return tostring(a[sort_by] or "") < tostring(b[sort_by] or "")
  end
end

local defaults = {
  validate = true,

  log = {
    enabled = true,
  },

  persistence = {
    enabled = true,
    path = nil,
    legacy_path = nil,
    reset_behavior = "clear",
  },

  -- Empty: a reset then drops the override, so the config file's font returns.
  default_font = {},

  color = {
    opacity = 1,
  },

  defaults = {
    title = "Light a wick",
    sort_by = "id",
    fuzzy = true,
    description = "Select a flame.",
    fuzzy_description = "Search",
    alphabet = "1234567890abcdefghilmnopqrstuvwxyz",

    icons = {
      lantern = symbol "Lantern.ico",
      fuzzy = {
        ico = symbol "Lantern.fuzzy.ico",
        punct = symbol("Lantern.fuzzy.punct", "❭"),
      },
      exact = {
        ico = symbol "Lantern.exact.ico",
        punct = symbol("Lantern.exact.punct", ":"),
      },
    },

    comp = default_comp,

    format_choices = function(internal_choices, _)
      local choices = {}
      for _, item in pairs(internal_choices) do
        choices[#choices + 1] = { id = item.choice.id, label = item.choice.label }
      end
      return choices
    end,

    format_description = function(desc, fuzzy, icons)
      local fmt = "%s %s%s "
      if fuzzy then
        return fmt:format(icons.fuzzy.ico, desc, icons.fuzzy.punct)
      end
      return fmt:format(icons.exact.ico, desc, icons.exact.punct)
    end,
  },
}

-- Validates user options only; the merge below still extends the defaults.
local function build_schema()
  local w = deps.warden()
  local function fn()
    return w.any():optional():refine(function(v)
      return type(v) == "function"
    end, "Expected function")
  end
  return w.object({
    validate = w.boolean():optional(),
    log = w.object({ enabled = w.boolean():optional() }):optional():unknown "warn",
    persistence = w.object({
      enabled = w.boolean():optional(),
      path = w.string():optional(),
      legacy_path = w.string():optional(),
      reset_behavior = w.enum({ "clear", "persist" }):optional(),
    })
      :optional()
      :unknown "warn",
    default_font = w.table():optional(),
    color = w.object({
      opacity = w.number():range(0, 1):optional(),
      set_tab_button = fn(),
    })
      :optional()
      :unknown "warn",
    defaults = w.object({
      title = w.string():optional(),
      sort_by = w.string():optional(),
      fuzzy = w.boolean():optional(),
      description = w.string():optional(),
      fuzzy_description = w.string():optional(),
      alphabet = w.string():optional(),
      icons = w.table():optional(),
      comp = fn(),
      format_choices = fn(),
      format_description = fn(),
    })
      :optional()
      :unknown "warn",
  }):unknown "warn"
end

local schema

---Log invalid fields and drop them so one typo never discards the rest.
---warden copies only the tables along a dropped path, so user-supplied values
---(fonts, callbacks) keep their identity.
---@param opts table
---@return table
local function sanitize(opts)
  if opts.validate == false then
    return opts
  end
  schema = schema or build_schema()
  local result = schema:safe_parse(opts, { drop_invalid = true })
  if #(result.dropped or {}) > 0 or #result.issues > 0 or #result.warnings > 0 then
    result:log()
  end
  -- An older warden without drop_invalid returns no `input`.
  return result.input or opts
end

local config = defaults

---Merge user configuration into Lantern defaults. Invalid options are logged
---and ignored.
---@param opts? table
---@return Lantern.Config
function M.setup(opts)
  if type(opts) ~= "table" then
    opts = {}
  end
  config = tbl.merge("force", tbl.deepcopy(defaults), sanitize(opts))
  return config
end

---Return the active Lantern configuration.
---@return Lantern.Config
function M.get()
  return config
end

---@return Lantern.Config
function M.defaults()
  return tbl.deepcopy(defaults)
end

return M
