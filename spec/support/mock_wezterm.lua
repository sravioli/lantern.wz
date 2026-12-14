---Minimal WezTerm mock for Lantern unit tests.

local M = {}

M.GLOBAL = {}
M.config_dir = "C:\\wezterm"
M.home_dir = "C:\\Users\\Test"
M.target_triple = "x86_64-pc-windows-msvc"
M._events = {}
M._logs = { info = {}, warn = {}, error = {} }
M._read_dirs = {}
M._read_dir_calls = {}
M._globs = {}
M._glob_calls = {}
M._mkdirs = {}

M.nerdfonts = {
  cod_search = "search",
  cod_search_fuzzy = "fuzzy",
  md_flashlight = "lantern",
  ple_lower_left_triangle = "<",
  ple_upper_right_triangle = ">",
}

M.action = {
  Nop = { type = "Nop" },
  EmitEvent = function(name)
    return { type = "EmitEvent", name = name }
  end,
  InputSelector = function(args)
    return { type = "InputSelector", args = args }
  end,
}

function M.action_callback(fn)
  return { type = "action_callback", fn = fn }
end

function M.on(name, fn)
  M._events[name] = fn
end

function M.format(parts)
  local out = {}
  for i = 1, #parts do
    if parts[i].Text then
      out[#out + 1] = parts[i].Text
    end
  end
  return table.concat(out)
end

function M.column_width(text)
  return #tostring(text)
end

local function normalize_path(path)
  return tostring(path):gsub("\\", "/")
end

function M._set_read_dir(path, entries)
  M._read_dirs[normalize_path(path)] = entries
end

function M.read_dir(path)
  local key = normalize_path(path)
  M._read_dir_calls[key] = (M._read_dir_calls[key] or 0) + 1
  return M._read_dirs[key] or {}
end

function M._set_glob(pattern, entries)
  M._globs[normalize_path(pattern)] = entries
end

function M.glob(pattern)
  local key = normalize_path(pattern)
  M._glob_calls[key] = (M._glob_calls[key] or 0) + 1
  return M._globs[key] or {}
end

function M.log_info(message)
  M._logs.info[#M._logs.info + 1] = message
end

function M.log_warn(message)
  M._logs.warn[#M._logs.warn + 1] = message
end

function M.log_error(message)
  M._logs.error[#M._logs.error + 1] = message
end

M.gui = {
  enumerate_gpus = function()
    return {
      {
        backend = "Dx12",
        device_type = "DiscreteGpu",
        name = "Discrete",
        vendor = 1000,
      },
      {
        backend = "Dx12",
        device_type = "IntegratedGpu",
        name = "Integrated",
        vendor = 2000,
      },
    }
  end,
}

function M.font_with_fallback(spec)
  return { type = "font_with_fallback", spec = spec }
end

function M.font(family, opts)
  return { type = "font", family = family, opts = opts }
end

local function json_escape(value)
  return tostring(value):gsub("\\", "\\\\"):gsub('"', '\\"')
end

local function encode(value)
  if type(value) == "string" then
    return '"' .. json_escape(value) .. '"'
  end
  if type(value) == "number" or type(value) == "boolean" then
    return tostring(value)
  end
  if type(value) == "table" then
    local parts = {}
    for key, item in pairs(value) do
      parts[#parts + 1] = encode(tostring(key)) .. ":" .. encode(item)
    end
    return "{" .. table.concat(parts, ",") .. "}"
  end
  return "null"
end

local function decode_object(content)
  local pos = 1
  local parse
  local function skip_space()
    while content:sub(pos, pos):match "%s" do
      pos = pos + 1
    end
  end
  parse = function()
    skip_space()
    local char = content:sub(pos, pos)
    if char == "{" then
      pos = pos + 1
      local result = {}
      skip_space()
      while content:sub(pos, pos) ~= "}" do
        local key = parse()
        skip_space()
        assert(content:sub(pos, pos) == ":", "expected JSON colon")
        pos = pos + 1
        result[key] = parse()
        skip_space()
        if content:sub(pos, pos) ~= "," then
          break
        end
        pos = pos + 1
      end
      assert(content:sub(pos, pos) == "}", "expected JSON object end")
      pos = pos + 1
      return result
    end
    if char == '"' then
      pos = pos + 1
      local parts = {}
      while content:sub(pos, pos) ~= '"' do
        local value = content:sub(pos, pos)
        assert(value ~= "", "unterminated JSON string")
        if value == "\\" then
          pos = pos + 1
          value = content:sub(pos, pos)
        end
        parts[#parts + 1] = value
        pos = pos + 1
      end
      pos = pos + 1
      return table.concat(parts)
    end
    local token = content:sub(pos):match "^[^,%s}]+"
    assert(token, "expected JSON value")
    pos = pos + #token
    if token == "true" then
      return true
    elseif token == "false" then
      return false
    elseif token == "null" then
      return nil
    end
    return assert(tonumber(token), "unsupported JSON value")
  end
  return parse()
end

M.serde = {
  json_encode = encode,
  json_decode = decode_object,
}

local function shallow_copy(value)
  if type(value) ~= "table" then
    return value
  end

  local copy = {}
  for key, item in pairs(value) do
    copy[key] = item
  end
  return copy
end

local function deep_copy(value)
  if type(value) ~= "table" then
    return value
  end

  local copy = {}
  for key, item in pairs(value) do
    copy[key] = deep_copy(item)
  end
  return copy
end

local function is_list(value)
  return type(value) == "table" and value[1] ~= nil
end

local function deep_merge(dst, src)
  if type(src) ~= "table" then
    return dst
  end

  for key, value in pairs(src) do
    if type(value) == "table" and type(dst[key]) == "table" and not is_list(value) then
      deep_merge(dst[key], value)
    else
      dst[key] = value
    end
  end

  return dst
end

local mock_log = {}
local MockLogger = {}
MockLogger.__index = MockLogger

function mock_log.new(tag)
  return setmetatable({ tag = tag or "Log" }, MockLogger)
end

function mock_log.setup() end

function MockLogger:log(level, message, ...)
  local level_name = tostring(level):lower()
  local sink = level_name == "error" and "error" or level_name == "warn" and "warn" or "info"
  local ok, formatted = pcall(string.format, message, ...)
  M._logs[sink][#M._logs[sink] + 1] = ("[%s] %s"):format(self.tag, ok and formatted or message)
end

function MockLogger:debug(message, ...)
  self:log("info", message, ...)
end

function MockLogger:info(message, ...)
  self:log("info", message, ...)
end

function MockLogger:warn(message, ...)
  self:log("warn", message, ...)
end

function MockLogger:error(message, ...)
  self:log("error", message, ...)
end

local mock_cache = {}

function mock_cache.plain(value)
  if type(value) ~= "table" then
    return value
  end
  local out = {}
  for k, v in pairs(value) do
    out[k] = mock_cache.plain(v)
  end
  return out
end

function mock_cache.namespace(name)
  local prefix = name .. ":"
  return {
    get = function(key)
      M.GLOBAL.__memo_cache = M.GLOBAL.__memo_cache or {}
      return M.GLOBAL.__memo_cache[prefix .. tostring(key)]
    end,
    set = function(key, value, opts)
      M.GLOBAL.__memo_cache = M.GLOBAL.__memo_cache or {}
      local cache_key = prefix .. tostring(key)
      if M.GLOBAL.__memo_cache[cache_key] == nil or opts and opts.force then
        M.GLOBAL.__memo_cache[cache_key] = value
      end
      return M.GLOBAL.__memo_cache[cache_key]
    end,
    delete = function(key)
      M.GLOBAL.__memo_cache = M.GLOBAL.__memo_cache or {}
      M.GLOBAL.__memo_cache[prefix .. tostring(key)] = nil
    end,
    compute = function(key, fn, ...)
      M.GLOBAL.__memo_cache = M.GLOBAL.__memo_cache or {}
      local cache_key = prefix .. tostring(key)
      if M.GLOBAL.__memo_cache[cache_key] == nil then
        M.GLOBAL.__memo_cache[cache_key] = fn(...)
      end
      return M.GLOBAL.__memo_cache[cache_key]
    end,
  }
end

local MockStore = {}
MockStore.__index = MockStore

local function store_slot(store_path)
  local key = "__memo_state_" .. tostring(store_path):gsub("[^%w_%-%.]", "_")
  M.GLOBAL[key] = M.GLOBAL[key] or { loaded = false, data = {} }
  return M.GLOBAL[key]
end

local function ensure_store_loaded(store)
  if not store._slot.loaded then
    store:load()
  end
end

function MockStore:get(key)
  ensure_store_loaded(self)
  return self._slot.data[key]
end

-- Like memo.state: a table is merged into the stored one unless `replace`.
function MockStore:set(key, value, opts)
  ensure_store_loaded(self)
  local current = self._slot.data[key]
  if type(value) == "table" and type(current) == "table" and not (opts and opts.replace) then
    local merged = deep_copy(current)
    for k, v in pairs(value) do
      merged[k] = deep_copy(v)
    end
    value = merged
  end
  self._slot.data[key] = deep_copy(value)
  self:save()
end

function MockStore:delete(key)
  ensure_store_loaded(self)
  self._slot.data[key] = nil
  self:save()
end

function MockStore:clear()
  ensure_store_loaded(self)
  for key in pairs(self._slot.data) do
    self._slot.data[key] = nil
  end
  self:save()
end

function MockStore:load()
  self._slot.loaded = true
  -- Like memo.state: a missing or empty file loads empty.
  local fh = io.open(self._path, "r")
  if not fh then
    self._slot.data = {}
    return
  end

  local content = fh:read "*a"
  fh:close()
  if not content or content == "" then
    self._slot.data = {}
    return
  end

  self._slot.data = M.serde.json_decode(content)
end

function MockStore:save()
  local fh = io.open(self._path, "w")
  if not fh then
    return
  end

  fh:write(M.serde.json_encode(self._slot.data))
  fh:close()
end

function MockStore:restore()
  ensure_store_loaded(self)
  return shallow_copy(self._slot.data)
end

local mock_memo = {
  cache = mock_cache,
  state = {
    new = function(opts)
      return setmetatable({ _path = opts.path, _slot = store_slot(opts.path) }, MockStore)
    end,
  },
}

local mock_ribbon = {}
local MockRibbon = {}
MockRibbon.__index = MockRibbon

local function new_ribbon(name, atomic)
  return setmetatable({
    name = "Ribbon" .. (name and " > " .. name or ""),
    atomic = atomic,
    parts = {},
  }, MockRibbon)
end

function mock_ribbon.new(self_or_name, name_or_atomic, atomic)
  if self_or_name == mock_ribbon then
    return new_ribbon(name_or_atomic, atomic)
  end

  return new_ribbon(self_or_name, name_or_atomic)
end

function mock_ribbon.setup()
  return {}
end

function MockRibbon:append(background, foreground, text, attributes)
  self.parts[#self.parts + 1] = { Background = { Color = background or "none" } }
  self.parts[#self.parts + 1] = { Foreground = { Color = foreground or "none" } }

  if attributes then
    local attr_list = type(attributes) == "table" and attributes or { attributes }
    for i = 1, #attr_list do
      self.parts[#self.parts + 1] = { Attribute = attr_list[i] }
    end
  end

  self.parts[#self.parts + 1] = { Text = text or "" }
  return self
end

function MockRibbon:format()
  return M.format(self.parts)
end

local mock_warp = {
  filesystem = {
    platform = function()
      return { os = "windows", is_win = true, is_linux = false, is_mac = false }
    end,
    is_dir = function(path)
      local fh = io.open(path .. "/.", "r")
      if fh then
        fh:close()
        return true
      end
      return false
    end,
    state_dir = function()
      return "C:/Users/mock/AppData/Local/wezterm"
    end,
    mkdir = function(path)
      M._mkdirs[#M._mkdirs + 1] = path
      return os.execute(("mkdir -p %q"):format(path)) == true
    end,
  },
  list = {
    extend = function(dst, src)
      for i = 1, #src do
        dst[#dst + 1] = src[i]
      end
      return dst
    end,
  },
  path = {
    separator = "\\",
    concat = function(...)
      return table.concat({ ... }, "\\")
    end,
    normalize = normalize_path,
  },
  string = {
    starts_with = function(value, prefix)
      return value:sub(1, #prefix) == prefix
    end,
    width = function(text)
      return M.column_width(text)
    end,
  },
  table = {
    copy = shallow_copy,
    deepcopy = deep_copy,
    merge = function(_, dst, ...)
      for i = 1, select("#", ...) do
        deep_merge(dst, select(i, ...))
      end
      return dst
    end,
  },
}

-- selene: allow(incorrect_standard_library_use)
package.path = "../warden.wz/plugin/?.lua;../warden.wz/plugin/?/init.lua;" .. package.path

-- Sigil symbols, using the same strings as the nerdfonts mock above.
mock_warp.log = mock_log
mock_warp.ribbon = mock_ribbon

local sigil_symbols = {
  Lantern = {
    ico = M.nerdfonts.md_flashlight,
    fuzzy = { ico = M.nerdfonts.cod_search_fuzzy, punct = "❭" },
    exact = { ico = M.nerdfonts.cod_search, punct = ":" },
  },
  Sep = {
    tb = {
      left = M.nerdfonts.ple_upper_right_triangle,
      right = M.nerdfonts.ple_lower_left_triangle,
    },
  },
}

local mock_sigil = {
  symbol = function(path)
    local current = sigil_symbols
    for part in path:gmatch "[^.]+" do
      if type(current) ~= "table" then
        return nil
      end
      current = current[part]
    end
    return current
  end,
}

M.plugin = {
  list = function()
    return {
      { url = "https://github.com/sravioli/lantern.wz", plugin_dir = "C:\\lantern.wz" },
    }
  end,
  require = function(url)
    if url:find("memo.wz", 1, true) then
      return mock_memo
    end
    if url:find("warp.wz", 1, true) then
      return mock_warp
    end
    if url:find("sigil.wz", 1, true) then
      return mock_sigil
    end
    if url:find("warden.wz", 1, true) then
      -- Real sibling checkout, so specs exercise actual validation.
      return require "warden.api"
    end
    error("unknown plugin " .. tostring(url))
  end,
}

function M._reset()
  M.GLOBAL = {}
  M._events = {}
  M._logs = { info = {}, warn = {}, error = {} }
  M._mkdirs = {}
  M._read_dirs = {}
  M._read_dir_calls = {}
  M._globs = {}
  M._glob_calls = {}
end

package.loaded["wezterm"] = M

return M
