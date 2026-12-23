-- ── Pick backend, model and effort ───────────────────────────────────────────
-- A single fuzzy list with ALL the models of all installed backends
-- ("Claude haiku", "OpenCode opencode-go/qwen3.8-flash"...): picking one also switches
-- the backend. One entry per tier (selection.TIERS): main, light, explain, docs, ask, helper,
-- each with its own model and effort. It is remembered across sessions (agent/state).
local backends = require "agent.backends"
local log = require "utils.log"
local select = require "agent.ui.select"
local selection = require "agent.selection"

local M = {}

--- With no backend available: instead of a bare error, offer the setup (detects Ollama, LM Studio...)
function M.none()
  log.error "Agent: no backend available (`claude`, `opencode`, a local Ollama...). Opening setup"
  require("agent.setup").open()
end

---@param tier string? which tier (default: the main one)
function M.model(tier)
  tier = tier or "main"
  local available = backends.available()
  if #available == 0 then
    return M.none()
  end

  local current = selection.current { name = "", tier = tier }
  local groups, pending, shown = {}, #available, false

  -- opencode takes a while to list its models the first time: warn if it makes you wait
  vim.defer_fn(function()
    if pending > 0 and not shown then
      log.info "Agent: listing models…"
    end
  end, 300)

  for i, backend in ipairs(available) do
    backend.models(function(models)
      groups[i] = vim.tbl_map(function(m)
        return {
          backend = backend.name,
          model = m.id,
          label = ("%-9s %s"):format(backend.label, m.label or m.id),
          current = current ~= nil and current.backend == backend.name and current.model == m.id,
        }
      end, models)
      pending = pending - 1
      if pending == 0 then
        shown = true
        local items = {}
        for _, group in pairs(groups) do
          vim.list_extend(items, group)
        end
        select.pick(
          items,
          { title = ("Agent · %s model"):format(selection.tier_def(tier).label) },
          function(choice)
            selection.set(choice.backend, choice.model, tier)
            log.info(("Agent: %s model %s"):format(tier, choice.backend .. "/" .. choice.model))
            -- the effort belongs to the model: right after choosing it
            M.effort(tier)
          end
        )
      end
    end)
  end
end

---@param tier string? which tier (default: the main one)
function M.effort(tier)
  tier = tier or "main"
  local current = selection.current { name = "", tier = tier }
  if not current then
    return M.none()
  end
  local backend = backends.get(current.backend)
  local list = (backend.efforts_for and backend.efforts_for(current.model)) or backend.efforts
  if not list then
    return log.info(("Agent: %s has no effort levels"):format(backend.label))
  end

  local items = { { label = "default (the model's own)", value = nil, current = current.effort == nil } }
  for _, level in ipairs(list) do
    items[#items + 1] = { label = level, value = level, current = current.effort == level }
  end
  select.pick(items, { title = "Agent · effort (" .. backend.label .. ")" }, function(choice)
    selection.set_effort(choice.value, tier)
    log.info(("Agent: %s effort %s"):format(tier, choice.value or "default"))
  end)
end

--- A single entry point for what rarely changes: one row per tier, then setup
function M.menu()
  if not selection.current() then
    return M.none()
  end
  local items = {}
  for _, t in ipairs(selection.TIERS) do
    items[#items + 1] = {
      label = ("%-8s %s"):format(t.label, selection.summary(t.id)),
      run = function()
        M.model(t.id)
      end,
    }
  end
  items[#items + 1] = { label = "Setup   backends, local models…", run = require("agent.setup").open }
  select.pick(items, { title = "Agent · models and effort" }, function(choice)
    choice.run()
  end)
end

return M
