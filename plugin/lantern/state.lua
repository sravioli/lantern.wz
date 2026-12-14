---@module "lantern.state"

local config = require "lantern.config"
local deps = require "lantern.deps"

local logger = deps.log.new "Lantern.State"
local path = deps.warp.path
local state = deps.memo.state

---@class Lantern.StateModule
local M = {}

local active_store
local active_store_path
local legacy_store
local legacy_store_path

---@param value any
---@param key string
---@return any
local function field(value, key)
  local kind = type(value)
  if kind ~= "table" and kind ~= "userdata" then
    return nil
  end

  local ok, result = pcall(function()
    return value[key]
  end)

  if ok then
    return result
  end

  return nil
end

---@param entry any
---@return table|nil
local function normalize_entry(entry)
  local id = field(entry, "id")
  if id == nil then
    return nil
  end

  local normalized = { id = id }
  local keys = { "label", "module", "wick", "adapter" }
  for i = 1, #keys do
    local key = keys[i]
    -- plain(): a GLOBAL proxy (e.g. the GPU adapter) is no config value.
    local value = deps.memo.cache.plain(field(entry, key))
    if value ~= nil then
      normalized[key] = value
    end
  end

  return normalized
end

---@param data table
---@return table
local function normalize_state(data)
  local normalized = {}
  for wick_name, entry in pairs(data) do
    normalized[wick_name] = normalize_entry(entry) or entry
  end
  return normalized
end

---@param filename string
---@return string
local function default_state_path(filename)
  -- Never wezterm.config_dir: WezTerm watches it, so each save would reload the config.
  return path.concat(deps.warp.filesystem.state_dir() or ".", filename)
end

local function active_path()
  local cfg = config.get()
  return cfg.persistence.path or default_state_path "lantern-state.json"
end

local function legacy_path()
  local cfg = config.get()
  return cfg.persistence.legacy_path or default_state_path "picker-state.json"
end

local dir_ready

---memo.state only opens the file, so create its folder the first time we
---write. A cheap check first: `mkdir` starts a process.
local function ensure_dir()
  local file = active_path()
  if dir_ready == file then
    return
  end
  dir_ready = file
  local dir = file:match "^(.*)[/\\][^/\\]*$"
  local fs = deps.warp.filesystem
  if dir and dir ~= "" and not fs.is_dir(dir) then
    local ok, err = fs.mkdir(dir)
    if not ok then
      logger:warn("unable to create %s: %s", dir, tostring(err))
    end
  end
end

---@param store_path string
---@return memo.state.Store
local function new_store(store_path)
  return state.new {
    path = store_path,
    auto_load = true,
    auto_save = true,
    async = false,
  }
end

---@return memo.state.Store
local function get_active_store()
  local store_path = active_path()
  if not active_store or active_store_path ~= store_path then
    active_store_path = store_path
    active_store = new_store(store_path)
  end
  return active_store
end

---@return memo.state.Store
local function get_legacy_store()
  local store_path = legacy_path()
  if not legacy_store or legacy_store_path ~= store_path then
    legacy_store_path = store_path
    legacy_store = new_store(store_path)
  end
  return legacy_store
end

local function migrate_legacy_entry(entry)
  local migrated = normalize_entry(entry)
  if not migrated then
    return entry
  end

  if type(migrated.module) == "string" then
    migrated.module = migrated.module:gsub("^picker%.assets%.", "lantern.flames.")
  end

  return migrated
end

local function migrate_legacy_state(legacy)
  local migrated = {}
  for wick_name, entry in pairs(legacy) do
    migrated[wick_name] = migrate_legacy_entry(entry)
  end
  return migrated
end

---@param opts? { reload: boolean }
local function ensure_loaded(opts)
  local store = get_active_store()
  if opts and opts.reload then
    store:load()
  end

  local data = store:restore()

  if next(data) ~= nil then
    return store
  end

  local legacy = get_legacy_store()
  if opts and opts.reload then
    legacy:load()
  end

  local legacy_data = legacy:restore()
  if next(legacy_data) == nil then
    return store
  end

  ensure_dir()
  local migrated = migrate_legacy_state(legacy_data)
  for wick_name, entry in pairs(migrated) do
    store:set(wick_name, entry)
  end
  -- memo does not report a failed write: keep the legacy file until the new one exists.
  local written = io.open(active_path(), "r")
  if not written then
    logger:warn("unable to write %s; legacy picker state kept", active_path())
    return store
  end
  written:close()
  -- Empty the legacy store so a later clear() is not undone by re-importing
  -- it; the original file is kept as `.migrated`.
  local legacy_file = legacy_path()
  os.rename(legacy_file, legacy_file .. ".migrated")
  legacy:clear()
  logger:info("migrated legacy picker state into %s", active_path())

  return store
end

---Persist current state to disk.
function M.flush()
  if not config.get().persistence.enabled then
    return
  end
  ensure_dir()

  get_active_store():save()
end

---@param wick_name string
---@param entry table
function M.save(wick_name, entry)
  if not config.get().persistence.enabled then
    return
  end
  ensure_dir()

  -- Reload first: another WezTerm process may have saved since this one read.
  -- Replace, not merge: a field the new choice lacks must not survive.
  ensure_loaded({ reload = true }):set(wick_name, entry, { replace = true })
end

---@param wick_name string
---@return table|nil
function M.get(wick_name)
  return ensure_loaded():get(wick_name)
end

---@param wick_name? string
function M.clear(wick_name)
  if not config.get().persistence.enabled then
    return
  end
  ensure_dir()

  local store = ensure_loaded { reload = true }
  if wick_name then
    store:delete(wick_name)
  else
    store:clear()
  end
end

---@param opts? { reload: boolean }
---@return table
function M.all(opts)
  return normalize_state(ensure_loaded(opts):restore())
end

---@return table
function M.reload()
  return M.all { reload = true }
end

---@return string
function M.path()
  return active_path()
end

---@return string
function M.legacy_path()
  return legacy_path()
end

function M._reset_for_tests()
  dir_ready = nil
  active_store = nil
  active_store_path = nil
  legacy_store = nil
  legacy_store_path = nil
end

return M
