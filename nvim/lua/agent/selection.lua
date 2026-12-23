-- ── Which backend and model are used ─────────────────────────────────────────
-- Priority: what was picked with <leader>am (state) > settings.agent > autodetection.
-- The backends know nothing about this: they receive the already-resolved model in the request.
-- Six fixed tiers, each with its own backend, model and effort; `settings.agent.tiers` maps any
-- action to one of them.
local settings = require("core.settings").agent
local backends = require "agent.backends"
local state = require "agent.state"

local M = {}

---@class AgentTier
---@field id string
---@field label string
---@field hint string

--- The fixed tiers, in the order the pickers show them
---@type AgentTier[]
M.TIERS = {
  { id = "main", label = "Code", hint = "actions that change code (the default)" },
  { id = "light", label = "Fast", hint = "short, cheap answers with no better fit" },
  { id = "explain", label = "Explain", hint = "explain" },
  { id = "docs", label = "Docs", hint = "documentation and comments" },
  { id = "ask", label = "Ask", hint = "questions about the code" },
  { id = "helper", label = "Helper", hint = "mechanical generation (tests, next edit, convert)" },
}

---@param id string
---@return AgentTier?
function M.tier_def(id)
  for _, t in ipairs(M.TIERS) do
    if t.id == id then
      return t
    end
  end
end

---@class AgentSelection
---@field backend string
---@field model string?
---@field effort string?
---@field tier string?

---@return string?
local function backend_name()
  local wanted = state.tier("main").backend
  if wanted and backends.is_available(wanted) then
    return wanted
  end
  if settings.backend ~= "auto" and backends.is_available(settings.backend) then
    return settings.backend
  end
  return backends.first_available(settings.order)
end

--- Backend of a tier: its own when it is still available, else the configured light backend for the
--- auxiliary tiers, else the main one
---@param tier string
---@return string?
local function tier_backend(tier)
  local own = state.tier(tier).backend
  if own and backends.is_available(own) then
    return own
  end
  if tier ~= "main" and settings.light_backend and backends.is_available(settings.light_backend) then
    return settings.light_backend
  end
  return backend_name()
end

--- Model of a tier on a backend: what was picked, else the configured one. Main uses `model`; the
--- light tier and every auxiliary one use the light model (its pick first), then the main one.
---@param tier string
---@param backend string
---@return string?
local function tier_model(tier, backend)
  local own = state.tier(tier).models[backend]
  if own then
    return own
  end
  local s = settings[backend] or {}
  local default = backends.get(backend).default_model
  if tier == "main" then
    return s.model or default
  end
  return state.tier("light").models[backend]
    or s.light_model
    or state.tier("main").models[backend]
    or s.model
    or default
end

--- The tier of an action: from the action itself, unless `settings.agent.tiers` reassigns it
---@param action table?
---@return string
function M.tier_of(action)
  if not action then
    return "main"
  end
  return settings.tiers[action.name] or action.tier or "main"
end

--- Selection for an action: its tier decides backend, model and effort.
--- Auxiliary tiers do not inherit the main one's effort: each has its own.
---@param action table?
---@return AgentSelection?
function M.current(action)
  local tier = M.tier_of(action)
  local backend = tier_backend(tier)
  if not backend then
    return nil
  end
  return {
    backend = backend,
    model = tier_model(tier, backend),
    effort = state.tier(tier).effort,
    tier = tier,
  }
end

--- Selection for a specific backend's tier model (the model the user chose for that backend, else its
--- default), without checking that the backend is installed (pure enough to test).
---@param backend string
---@param tier string?
---@return AgentSelection
function M.model_for(backend, tier)
  tier = tier or "main"
  return {
    backend = backend,
    model = tier_model(tier, backend),
    effort = state.tier(tier).effort,
    tier = tier,
  }
end

--- Selection for a specific backend's tier model. nil when the backend is not installed: the caller
--- keeps the main selection.
---@param backend string
---@param tier string?
---@return AgentSelection?
function M.for_backend(backend, tier)
  if not backends.is_available(backend) then
    return nil
  end
  return M.model_for(backend, tier)
end

---@param sel AgentSelection
---@return string
function M.label(sel)
  return sel.backend .. "/" .. (sel.model or "default")
end

--- "backend/model · effort" of a tier, for the menus
---@param tier string
---@return string
function M.summary(tier)
  local sel = M.current { name = "", tier = tier }
  if not sel then
    return "none"
  end
  return M.label(sel) .. (sel.effort and (" · " .. sel.effort) or "")
end

---@param backend string
---@param model string
---@param tier string? default "main"
function M.set(backend, model, tier)
  tier = tier or "main"
  -- picking an auxiliary model does NOT change the main backend
  state.set_tier_backend(tier, backend)
  state.set_tier_model(tier, backend, model)
end

---@param effort string? nil = the model's default
---@param tier string? default "main"
function M.set_effort(effort, tier)
  state.set_tier_effort(tier or "main", effort)
end

return M
