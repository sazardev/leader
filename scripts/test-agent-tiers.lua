-- Agent model tiers: state migration, selection and chooser. No network or model calls.
local fails = 0
local function print(...)
  io.stdout:write(table.concat(vim.tbl_map(tostring, { ... }), "\t"), "\n")
end
local function eq(name, got, want)
  if vim.deep_equal(got, want) then
    print("ok   " .. name)
  else
    fails = fails + 1
    print("FAIL " .. name .. "\n  got:  " .. vim.inspect(got) .. "\n  want: " .. vim.inspect(want))
  end
end

-- state: the old flat keys are read as tiers and the file is rewritten in the new shape
local state = require "agent.state"
local stmp = vim.fn.tempname() .. ".json"
state.use(stmp)
vim.fn.writefile({
  vim.json.encode {
    backend = "claude",
    models = { claude = "sonnet" },
    effort = "high",
    light_backend = "ollama",
    light_models = { ollama = "qwen2.5-coder:1.5b" },
    prompt_history = { docs = { "x" } },
  },
}, stmp)
eq("state: old keys folded into tiers", {
  state.tier("main").backend,
  state.tier("main").models.claude,
  state.tier("main").effort,
  state.tier("light").backend,
  state.tier("light").models.ollama,
}, { "claude", "sonnet", "high", "ollama", "qwen2.5-coder:1.5b" })
eq("state: the prompt history survives", state.get("prompt_history").docs, { "x" })
state.set_tier_effort("docs", "low")
local saved = vim.json.decode(table.concat(vim.fn.readfile(stmp), "\n"))
eq("state: written in the new shape", { saved.tiers.docs.effort, saved.backend, saved.effort }, { "low", nil, nil })
state.set_tier_effort("docs", nil) -- "default (the model's own)": the key is removed, never an empty string
saved = vim.json.decode(table.concat(vim.fn.readfile(stmp), "\n"))
eq("state: a nil effort removes the saved value", saved.tiers.docs.effort, nil)
state.use(nil)

-- selection: fixed tiers, each with its own backend, model and effort (fake backend and fake state)
local real_state, real_selection = package.loaded["agent.state"], package.loaded["agent.selection"]
local fake = {
  main = { backend = "fake", models = { fake = "m-main" }, effort = "high" },
  light = { backend = "fake2", models = { fake2 = "m-light" } },
  docs = { models = { fake = "m-docs" } },
}
package.loaded["agent.state"] = {
  get = function()
    return nil
  end,
  set = function() end,
  tier = function(name)
    return fake[name] or { models = {} }
  end,
  set_tier_backend = function(name, b)
    fake[name] = vim.tbl_extend("force", fake[name] or { models = {} }, { backend = b })
  end,
  set_tier_model = function(name, b, m)
    local t = fake[name] or { models = {} }
    t.models = t.models or {}
    t.models[b] = m
    fake[name] = t
  end,
  set_tier_effort = function(name, e)
    local t = fake[name] or { models = {} }
    t.effort = e
    fake[name] = t
  end,
}
package.loaded["agent.selection"] = nil
local selection = require "agent.selection"
local actions = require "agent.actions"
local backends_mod = require "agent.backends"
backends_mod.register("fake", { name = "fake", label = "Fake", available = function()
  return true
end, default_model = "fake-default" })
backends_mod.register("fake2", { name = "fake2", label = "Fake 2", available = function()
  return true
end, default_model = "fake2-default" })
local agent_settings = require("core.settings").agent
local real_order = agent_settings.order
agent_settings.order = { "fake", "fake2" }
local function pick(tier)
  return selection.current { name = "", tier = tier }
end
eq("tier: main uses its backend, model and effort", {
  pick("main").backend,
  pick("main").model,
  pick("main").effort,
}, { "fake", "m-main", "high" })
eq("tier: light keeps its own backend and model, with no effort of its own", {
  pick("light").backend,
  pick("light").model,
  pick("light").effort,
}, { "fake2", "m-light", nil })
eq("tier: docs has its own model and falls back to the main backend", {
  pick("docs").backend,
  pick("docs").model,
}, { "fake", "m-docs" })
eq("tier: an action resolves through its tier", {
  selection.current(actions.get "implement").tier,
  selection.current(actions.get "implement").model,
}, { "main", "m-main" })
eq("tier: an unset tier falls back to the main model", selection.model_for("fake", "helper").model, "m-main")
selection.set_effort("low", "docs")
eq("tier: effort is per tier", { pick("docs").effort, pick("main").effort }, { "low", "high" })
selection.set("fake2", "picked", "helper")
eq("tier: picking a model saves that tier's backend and model", { fake.helper.backend, fake.helper.models.fake2 }, {
  "fake2",
  "picked",
})
eq("tier: picking an auxiliary model does not move the main backend", fake.main.backend, "fake")
agent_settings.tiers.review = "light"
eq("tier: settings.agent.tiers reassigns an action", selection.tier_of(actions.get "review"), "light")
agent_settings.tiers.review = nil
fake.light.backend = "not-installed"
eq("tier: a backend that is gone falls back to the main one", pick("light").backend, "fake")
fake.helper = { models = {} } -- nothing saved for it: the backend must come from the settings
agent_settings.light_backend = "fake2"
eq("tier: settings.light_backend is the backend of the auxiliary tiers", pick("helper").backend, "fake2")
agent_settings.light_backend = nil
-- a local-only setup: no light_model, the main model was the only one saved
fake.main.models.ollama = "qwen-local"
eq(
  "tier: an auxiliary tier falls back to the main model when there is no light one",
  selection.model_for("ollama", "helper").model,
  "qwen-local"
)
fake.light.models.ollama = "qwen-light"
eq("tier: the light tier's pick comes first", selection.model_for("ollama", "helper").model, "qwen-light")
eq("tier: explain, docs and ask have their own tiers", vim.tbl_map(function(n)
  return selection.tier_of(actions.get(n))
end, { "explain", "docs", "ask" }), { "explain", "docs", "ask" })
agent_settings.order = real_order
package.loaded["agent.state"], package.loaded["agent.selection"] = real_state, real_selection

-- chooser: one row per tier; after the model, the effort list of that model
do
  local real = {
    state = package.loaded["agent.state"],
    selection = package.loaded["agent.selection"],
    chooser = package.loaded["agent.chooser"],
    select = package.loaded["agent.ui.select"],
  }
  package.loaded["agent.state"] = {
    get = function()
      return nil
    end,
    set = function() end,
    tier = function(name)
      return name == "main" and { backend = "fake", models = { fake = "m-main" } } or { models = {} }
    end,
    set_tier_backend = function() end,
    set_tier_model = function() end,
    set_tier_effort = function() end,
  }
  package.loaded["agent.selection"], package.loaded["agent.chooser"] = nil, nil
  local backends_mod = require "agent.backends"
  backends_mod.register("fake", { name = "fake", label = "Fake", available = function()
    return true
  end, default_model = "fake-default", efforts = { "low", "high" }, models = function(cb)
    cb { { id = "m-main" } }
  end })
  local real_available = backends_mod.available
  backends_mod.available = function()
    return { backends_mod.get "fake" }
  end
  local calls = {}
  package.loaded["agent.ui.select"] = {
    pick = function(items, opts, on_choice)
      calls[#calls + 1] = { items = items, title = opts.title }
      on_choice(items[1])
    end,
  }
  local chooser = require "agent.chooser"
  chooser.menu()
  eq("chooser: a row per tier plus Setup", #calls[1].items, #require("agent.selection").TIERS + 1)
  eq("chooser: the first row is the Code tier", calls[1].items[1].label:find("Code", 1, true), 1)
  eq("chooser: after the model, its effort list", calls[3] ~= nil and calls[3].title:find("effort", 1, true) ~= nil, true)
  backends_mod.available = real_available
  package.loaded["agent.ui.select"] = real.select
  package.loaded["agent.state"], package.loaded["agent.selection"], package.loaded["agent.chooser"] =
    real.state, real.selection, real.chooser
end

print(fails == 0 and "ALL OK" or ("FAILURES: " .. fails))
vim.cmd(fails == 0 and "qa!" or "cquit 1")
