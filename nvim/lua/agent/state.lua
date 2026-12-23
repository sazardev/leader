-- ── Persistent agent state ───────────────────────────────────────────────────
-- Which backend/model/effort you left selected (stdpath("state")/agent.json), so
-- it survives across sessions. Key/value only; the policy lives in selection.lua.
-- One entry per tier (`tiers.<name> = { backend, models, effort }`); the old flat
-- keys (backend, models, light_backend, light_models, effort) are read once as
-- main/light and dropped on the next write.
local M = {}

local default_path = vim.fn.stdpath "state" .. "/agent.json"
local path = default_path

---@type table?
local cache

--- Points the store elsewhere (tests) and forgets what was cached; nil = the default file
---@param p string?
function M.use(p)
  path, cache = p or default_path, nil
end

---@return table
local function read()
  if cache then
    return cache
  end
  cache = {}
  local f = io.open(path, "r")
  if f then
    local ok, data = pcall(vim.json.decode, f:read "*a")
    f:close()
    if ok and type(data) == "table" then
      cache = data
    end
  end
  -- one entry per tier: the old flat keys are folded in once and dropped on the next write
  if cache.tiers == nil and (cache.backend or cache.models or cache.effort or cache.light_backend or cache.light_models) then
    cache.tiers = {}
    if cache.backend or cache.models or cache.effort then
      cache.tiers.main = { backend = cache.backend, models = cache.models, effort = cache.effort }
    end
    if cache.light_backend or cache.light_models then
      cache.tiers.light = { backend = cache.light_backend, models = cache.light_models }
    end
    cache.backend, cache.models, cache.effort, cache.light_backend, cache.light_models = nil, nil, nil, nil, nil
  end
  return cache
end

local function write()
  vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
  local f = io.open(path, "w")
  if f then
    f:write(vim.json.encode(cache))
    f:close()
  end
end

---@param key string
---@return any
function M.get(key)
  return read()[key]
end

---@param key string
---@param value any
function M.set(key, value)
  read()[key] = value
  write()
end

---@class AgentTierState
---@field backend string?
---@field models table<string, string>
---@field effort string?

--- { backend, models, effort } of a tier (empty tables when nothing was chosen)
---@param name string
---@return AgentTierState
function M.tier(name)
  local t = (read().tiers or {})[name] or {}
  return { backend = t.backend, models = t.models or {}, effort = t.effort }
end

--- The saved entry itself (a reference into the cache), created when missing
---@param name string
---@return table
local function entry(name)
  local data = read()
  data.tiers = data.tiers or {}
  data.tiers[name] = data.tiers[name] or {}
  return data.tiers[name]
end

---@param name string
---@param backend string?
function M.set_tier_backend(name, backend)
  entry(name).backend = backend
  write()
end

---@param name string
---@param backend string
---@param model string
function M.set_tier_model(name, backend, model)
  local t = entry(name)
  t.models = t.models or {}
  t.models[backend] = model
  write()
end

---@param name string
---@param effort string? nil = the model's own
function M.set_tier_effort(name, effort)
  entry(name).effort = effort
  write()
end

return M
