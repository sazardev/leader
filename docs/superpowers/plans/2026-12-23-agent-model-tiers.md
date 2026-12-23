# Agent Model Tiers Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace the two hardcoded agent tiers (`main`, `light`) with a fixed set of named tiers, each with its own backend, model and effort, and offer the effort values a model really supports.

**Architecture:** `agent/state.lua` stores one generic entry per tier in `agent.json` (old flat keys migrate on read). `agent/selection.lua` owns the fixed tier list and resolves backend/model/effort per action; `agent/chooser.lua` and `gui/init.lua` only render that list. `agent/backends/opencode.lua` learns a model's effort values from `opencode debug config` (local, asynchronous, cached).

**Tech Stack:** Neovim Lua config; tests are plain Lua run by headless nvim through `scripts/test-agent.sh`.

**Spec:** `docs/superpowers/specs/2026-12-23-agent-model-tiers-design.md`

## Global Constraints

- English for code comments, docs and commits; Conventional Commits on the first line (the `.githooks/commit-msg` hook enforces `type(scope): subject`, max 72 chars).
- The `.githooks/pre-commit` hook regenerates `CHEATSHEET.md`, `docs/docs/index.html` and `docs/offline.html` and adds them to the commit: never hand-edit those files.
- Repo Lua style: 2 spaces, 120 columns, `require "x"` without parentheses.
- Every test run uses a throwaway state dir and the real config. In this PowerShell harness the one-liner is, with `<suite>` replaced by the file name:
  `$state = Join-Path $env:TEMP ("s-" + [guid]::NewGuid().ToString("N")); New-Item -ItemType Directory $state | Out-Null; $env:XDG_STATE_HOME = $state; $env:AGENT_TEST_ROOT = "C:\Users\salazaro\leader"; $env:NVIM_NO_LOCAL = "1"; $env:NVIM_LIGHT = "0"; nvim --headless -c "lua vim.defer_fn(function() local ok, e = pcall(dofile, 'C:/Users/salazaro/leader/scripts/<suite>.lua'); if not ok then print('ERROR: ' .. tostring(e)); vim.cmd('cquit 1') end end, 1200)" 2>&1; Remove-Item -Recurse -Force $state`
- `scripts/test-agent.lua` already has 7 failures on Windows before this work (wiring, DDD providers, compact). They are unrelated: judge a change by its own test lines and by "FAILURES" not growing.

## Review Focus

- An old `agent.json` with the flat keys (`backend`, `models`, `effort`, `light_backend`, `light_models`): the chosen models must survive and the file must be rewritten in the new shape, never lose a choice.
- A tier's saved backend that is no longer installed: resolution must fall back to the main backend instead of failing.
- `opencode debug config` missing, failing or answering garbage: the effort list must fall back to the static one, never error or block the editor.
- Picking a model for an auxiliary tier must never move the main backend.
- Choosing "default" effort must remove the saved value, not store an empty string.

---

### Task 1: State with one entry per tier

**Files:**
- Modify: `nvim/lua/agent/state.lua`
- Test: `scripts/test-agent-tiers.lua` (create; add it to the suite list in `scripts/test-agent.sh`)

**Interfaces:**
- Consumes: nothing.
- Produces: `state.use(path)` (`nil` = the default file), `state.tier(name) -> { backend: string?, models: table<string,string>, effort: string? }`, `state.set_tier_backend(name, backend)`, `state.set_tier_model(name, backend, model)`, `state.set_tier_effort(name, effort)`. `state.get`/`state.set` keep working for the other keys (`prompt_history`).

- [ ] **Step 1: Create the suite with the failing migration test**

`scripts/test-agent-tiers.lua`:

```lua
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

print(fails == 0 and "ALL OK" or ("FAILURES: " .. fails))
if fails > 0 then vim.cmd "cquit 1" end
```

Add `test-agent-tiers.lua` to the `for suite in ...` list in `scripts/test-agent.sh`.

- [ ] **Step 2: Run it to see it fail**

Run: the Global Constraints one-liner with `<suite>` = `test-agent-tiers`.
Expected: `ERROR: .../state.lua:...: attempt to call a nil value (field 'use')`.

- [ ] **Step 3: Implement it in `nvim/lua/agent/state.lua`**

Keep the header comment and `M.get`/`M.set`; add a settable path, the migration on read, the tier accessors and one `write()`:

```lua
local default_path = vim.fn.stdpath "state" .. "/agent.json"
local path = default_path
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

function M.set_tier_backend(name, backend)
  entry(name).backend = backend
  write()
end

function M.set_tier_model(name, backend, model)
  local t = entry(name)
  t.models = t.models or {}
  t.models[backend] = model
  write()
end

function M.set_tier_effort(name, effort)
  entry(name).effort = effort
  write()
end
```

`M.set` ends with `write()` instead of its own `io.open` block.

- [ ] **Step 4: Run it again**

Run: same one-liner.
Expected: the three `state:` lines `ok` and `ALL OK`.

- [ ] **Step 5: Commit**

```
git add nvim/lua/agent/state.lua scripts/test-agent-tiers.lua scripts/test-agent.sh
git commit -m "feat(agent): one state entry per model tier"
```

---

### Task 2: The fixed tiers and per-tier resolution

**Files:**
- Modify: `nvim/lua/agent/selection.lua`
- Modify only the `tier =` field of: `nvim/lua/agent/actions/docs.lua`, `explain.lua`, `ask.lua`, `next.lua`, `convert.lua`, `handoff.lua`, `nvim/lua/agent/ddd/actions/ask.lua`, `nvim/lua/agent/tests/actions/mock.lua`
- Test: `scripts/test-agent-tiers.lua`, `scripts/test-agent.lua`, `scripts/test-agent-tests.lua`

**Interfaces:**
- Consumes: Task 1's `state.tier`, `state.set_tier_backend`, `state.set_tier_model`, `state.set_tier_effort`.
- Produces: `selection.TIERS` = ordered `{ { id = "main", label = "Code", hint = "..." }, { id = "light", label = "Fast" }, { id = "explain", label = "Explain" }, { id = "docs", label = "Docs" }, { id = "ask", label = "Ask" }, { id = "helper", label = "Helper" } }`; `selection.tier_def(id) -> table?`; `selection.summary(tier) -> string` (`"claude/sonnet · high"`); `selection.current(action)` returns `{ backend, model, effort, tier = "<tier name>" }`; `selection.set(backend, model, tier?)`; `selection.set_effort(effort, tier?)`. `selection.model_for(backend, tier)` / `for_backend` keep their signatures.

- [ ] **Step 1: Write the failing selection tests**

Append to `scripts/test-agent-tiers.lua`, before the final `print`:

```lua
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
eq("tier: an unset tier uses the light model of that backend", selection.model_for("fake", "helper").model, "fake-default")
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
eq("tier: explain, docs and ask have their own tiers", vim.tbl_map(function(n)
  return selection.tier_of(actions.get(n))
end, { "explain", "docs", "ask" }), { "explain", "docs", "ask" })
agent_settings.order = real_order
package.loaded["agent.state"], package.loaded["agent.selection"] = real_state, real_selection
```

- [ ] **Step 2: Run it**

Run: the one-liner with `<suite>` = `test-agent-tiers`.
Expected: the `state:` lines pass, then `FAIL tier: docs has its own model...` and others.

- [ ] **Step 3: Implement it in `nvim/lua/agent/selection.lua`**

- Add `M.TIERS` and `M.tier_def(id)` as in Interfaces (labels Code/Fast/Explain/Docs/Ask/Helper, one-line hints from the design doc's table).
- `backend_name()` reads `state.tier("main").backend` instead of `state.get "backend"`.
- Private helpers:
  - `tier_backend(tier)`: the tier's saved backend when `backends.is_available(it)`, else `backend_name()`.
  - `tier_model(tier, backend)`: `state.tier(tier).models[backend]`, else for `main` `settings[backend].model or backends.get(backend).default_model`, else `settings[backend].light_model or settings[backend].model or backends.get(backend).default_model` (the light tier and every auxiliary one).
- `M.current(action)`: `tier = M.tier_of(action)`, `backend = tier_backend(tier)`, returns `{ backend, model = tier_model(tier, backend), effort = state.tier(tier).effort, tier = tier }`.
- `M.model_for(backend, tier)`: the same three fields for a named backend.
- `M.set(backend, model, tier)`: `tier = tier or "main"`, `state.set_tier_backend(tier, backend)`, `state.set_tier_model(tier, backend, model)`.
- `M.set_effort(effort, tier)`: `state.set_tier_effort(tier or "main", effort)`.
- `M.summary(tier)`: `"none"` without a selection, else `M.label(sel)` plus `" · " .. effort` when there is one.

- [ ] **Step 4: Move the actions to their tiers**

Only the `tier =` line (and its comment) of each: `actions/docs.lua` → `"docs"`, `actions/explain.lua` → `"explain"`, `actions/ask.lua` → `"ask"`, `ddd/actions/ask.lua` → `"ask"`, `actions/next.lua` → `"helper"`, `actions/convert.lua` → `"helper"`, `actions/handoff.lua` → `"helper"`, `tests/actions/mock.lua` → `"helper"`.

- [ ] **Step 5: Update the tests the change moves**

- `scripts/test-agent.lua`: delete the whole "models per tier" block, from `-- models per tier. Hermetic:` through the `eq(...)` whose expected list is `{ "main", "main", "main", "main", "main" }` (it is covered by `test-agent-tiers.lua` now).
- `scripts/test-agent-tests.lua:379-383`: the mock test expects `"helper"` instead of `"light"` and its name says "the helper tier".
- Nothing in `scripts/test-agent-backends.lua` changes: `apply` still sets `main` and `light`.

- [ ] **Step 6: Run the affected suites**

Run: the one-liner with `<suite>` = `test-agent-tiers`, then `test-agent`, then `test-agent-tests`.
Expected: `test-agent-tiers` `ALL OK`; `test-agent` keeps its 7 pre-existing failures and no new ones; `test-agent-tests` passes.

- [ ] **Step 7: Commit**

```
git add nvim/lua/agent/selection.lua nvim/lua/agent/actions nvim/lua/agent/ddd/actions/ask.lua nvim/lua/agent/tests/actions/mock.lua scripts/test-agent-tiers.lua scripts/test-agent.lua scripts/test-agent-tests.lua
git commit -m "feat(agent): fixed model tiers with their own backend, model and effort"
```

---

### Task 3: The effort values a model really supports

**Files:**
- Modify: `nvim/lua/agent/backends/opencode.lua`
- Test: `scripts/test-agent.lua`

**Interfaces:**
- Consumes: nothing from the other tasks.
- Produces: `opencode.efforts` (static fallback `{ "low", "medium", "high", "max" }`) and `opencode.efforts_for(model) -> string[]?`, filled from `opencode debug config` (`providers.<p>.models.<m>.capabilities.reasoning.effort`), fetched once per session and never awaited.

- [ ] **Step 1: Write the failing test**

In `scripts/test-agent.lua`, after the "opencode models" test:

```lua
-- opencode: the effort values come from `opencode debug config` (per model), not from a guess
do
  local real_system = vim.system
  local asked = 0
  vim.system = function(cmd, opts, on_exit)
    if cmd[1] == "opencode" and cmd[2] == "debug" then
      asked = asked + 1
      on_exit {
        code = 0,
        stdout = vim.json.encode {
          {
            type = "document",
            info = {
              providers = {
                ["opencode-go"] = {
                  models = {
                    ["deepseek-v4.1-flash"] = {
                      capabilities = { reasoning = { supported = true, effort = { "low", "high", "max" } } },
                    },
                  },
                },
              },
            },
          },
        },
      }
      return { kill = function() end }
    end
    return real_system(cmd, opts, on_exit)
  end
  oc.efforts_for "opencode-go/deepseek-v4.1-flash"
  vim.wait(2000, function()
    return oc.efforts_for("opencode-go/deepseek-v4.1-flash") ~= nil
  end)
  local got = oc.efforts_for "opencode-go/deepseek-v4.1-flash"
  vim.system = real_system
  eq("opencode efforts: the model's own variants, asked once", {
    got,
    asked,
    oc.efforts_for "x/y",
  }, { { "low", "high", "max" }, 1, nil })
  eq("opencode efforts: a static fallback while the catalogue is unknown", oc.efforts, {
    "low",
    "medium",
    "high",
    "max",
  })
  eq("opencode efforts: garbage from the CLI is no model at all", oc.effort_map "not json", {})
end
```

- [ ] **Step 2: Run it**

Run: the one-liner with `<suite>` = `test-agent`.
Expected: `FAIL opencode efforts: ...` (a Lua error such as `attempt to call a nil value (field 'efforts_for')` is also a correct failure).

- [ ] **Step 3: Implement it in `nvim/lua/agent/backends/opencode.lua`**

```lua
M.efforts = { "low", "medium", "high", "max" } -- until the catalogue answers (see efforts_for)

local efforts_by_model ---@type table<string, string[]>?
local efforts_pending = false

-- `opencode debug config` (~0.8 s) lists, per provider model, capabilities.reasoning.effort:
-- the variants that model accepts (`#low`, `#max`…). Fetched once with the model list, never awaited.
local function fetch_efforts()
  if efforts_by_model or efforts_pending then
    return
  end
  efforts_pending = true
  vim.system({ "opencode", "debug", "config" }, { text = true, stdin = "", timeout = 10000 }, function(out)
    vim.schedule(function()
      efforts_pending = false
      local map = {}
      local ok, docs = pcall(vim.json.decode, out.stdout or "")
      if ok and type(docs) == "table" then
        for _, doc in ipairs(docs) do
          local providers = (doc.info or {}).providers
          for pname, p in pairs(type(providers) == "table" and providers or {}) do
            for mname, m in pairs(type(p.models) == "table" and p.models or {}) do
              local values = ((m.capabilities or {}).reasoning or {}).effort
              if type(values) == "table" and #values > 0 then
                map[pname .. "/" .. mname] = values
              end
            end
          end
        end
      end
      efforts_by_model = map
    end)
  end)
end

--- Variants a model accepts, from the catalogue; nil while unknown or for a model without any
---@param model string?
---@return string[]?
function M.efforts_for(model)
  fetch_efforts()
  return model and efforts_by_model and efforts_by_model[model] or nil
end
```

The catalogue text → map step is pure and exported so the garbage path is testable:

```lua
--- `opencode debug config` output (JSON text) → model id → effort values. {} when it is not readable.
---@param text string?
---@return table<string, string[]>
function M.effort_map(text)
  local map = {}
  local ok, docs = pcall(vim.json.decode, text or "")
  if not (ok and type(docs) == "table") then
    return map
  end
  for _, doc in ipairs(docs) do
    local providers = (doc.info or {}).providers
    for pname, p in pairs(type(providers) == "table" and providers or {}) do
      for mname, m in pairs(type(p.models) == "table" and p.models or {}) do
        local values = ((m.capabilities or {}).reasoning or {}).effort
        if type(values) == "table" and #values > 0 then
          map[pname .. "/" .. mname] = values
        end
      end
    end
  end
  return map
end
```

and `fetch_efforts`' callback ends with `efforts_by_model = M.effort_map(out.stdout)`.

Call `fetch_efforts()` at the start of `all_models` so it runs with the model list.

- [ ] **Step 4: Run it again**

Run: the one-liner with `<suite>` = `test-agent`.
Expected: `ok opencode efforts: the model's own variants, asked once`; the pre-existing failures are the same list.

- [ ] **Step 5: Commit**

```
git add nvim/lua/agent/backends/opencode.lua scripts/test-agent.lua
git commit -m "feat(agent): offer the effort values a model supports"
```

---

### Task 4: The chooser shows one row per tier

**Files:**
- Modify: `nvim/lua/agent/chooser.lua`
- Test: `scripts/test-agent-tiers.lua`

**Interfaces:**
- Consumes: `selection.TIERS`, `selection.tier_def`, `selection.summary`, `selection.current`, `selection.set`, `selection.set_effort`, backend `efforts`/`efforts_for`.
- Produces: `chooser.model(tier)`, `chooser.effort(tier)`, `chooser.menu()` (`tier` optional, default `"main"`).

- [ ] **Step 1: Write the failing test**

Append to `scripts/test-agent-tiers.lua`, before the final `print`:

```lua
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
```

- [ ] **Step 2: Run it**

Run: the one-liner with `<suite>` = `test-agent-tiers`.
Expected: `FAIL chooser: a row per tier plus Setup` (the menu has 3 rows today: Main, Light, Setup).

- [ ] **Step 3: Implement it in `nvim/lua/agent/chooser.lua`**

- `M.model(tier)`: `tier = tier or "main"`; current = `selection.current { name = "", tier = tier }`; title `("Agent · %s model"):format(selection.tier_def(tier).label)`; after `selection.set(choice.backend, choice.model, tier)` and the log, call `M.effort(tier)` (it says so itself when the backend has no levels).
- `M.effort(tier)`: `tier = tier or "main"`; current = `selection.current { name = "", tier = tier }`; backend = `backends.get(current.backend)`; `list = (backend.efforts_for and backend.efforts_for(current.model)) or backend.efforts`; without a list `log.info(("Agent: %s has no effort levels"):format(backend.label))` and return; items = `{ label = "default (the model's own)", value = nil, current = current.effort == nil }` plus each level; on choice `selection.set_effort(choice.value, tier)` and log `("Agent: %s effort %s"):format(tier, choice.value or "default")`.
- `M.menu()`: without a selection `M.none()`; items = one per `selection.TIERS`: `{ label = ("%-8s %s"):format(t.label, selection.summary(t.id)), run = function() M.model(t.id) end }`; then `{ label = "Setup   backends, local models…", run = require("agent.setup").open }`; opened with `select.pick(items, { title = "Agent · models and effort" }, function(choice) choice.run() end)`.

- [ ] **Step 4: Run it again**

Run: the one-liner with `<suite>` = `test-agent-tiers`.
Expected: `ALL OK`.

- [ ] **Step 5: Commit**

```
git add nvim/lua/agent/chooser.lua scripts/test-agent-tiers.lua
git commit -m "feat(agent): pick a model and effort per tier"
```

---

### Task 5: The app menu lists the same tiers

**Files:**
- Modify: `nvim/lua/gui/init.lua` (`M.agent_menu`, around line 1008)
- Test: `scripts/test-gui.lua`

**Interfaces:**
- Consumes: `selection.TIERS`, `selection.summary`, `chooser.model(tier)`.
- Produces: nothing new; the menu rows.

- [ ] **Step 1: Write the failing test**

In `scripts/test-gui.lua`, after the `am` checks (around line 231):

```lua
check(
  "the agent menu has one model row per tier",
  vim.iter(require("agent.selection").TIERS):all(function(t)
    return vim.iter(am):any(function(it)
      return it.label == t.label .. " model…"
    end)
  end),
  am
)
```

- [ ] **Step 2: Run it**

Run: the one-liner with `<suite>` = `test-gui`.
Expected: `FAIL the agent menu has one model row per tier`.

- [ ] **Step 3: Implement it in `nvim/lua/gui/init.lua`**

In `M.agent_menu`: delete the `can_effort` block and the "Main model…", "Light model…" and "Reasoning effort…" items; keep "Model & Effort…" and insert right after it:

```lua
for _, t in ipairs(selection.TIERS) do
  items[#items + 1] = {
    label = t.label .. " model…",
    detail = selection.summary(t.id),
    run = function()
      require("agent.chooser").model(t.id)
    end,
  }
end
```

- [ ] **Step 4: Run it again**

Run: the one-liner with `<suite>` = `test-gui`.
Expected: `ALL OK` (or the same result the suite had before plus the new `ok` line).

- [ ] **Step 5: Commit**

```
git add nvim/lua/gui/init.lua scripts/test-gui.lua
git commit -m "feat(gui): one model entry per tier in the agent menu"
```

---

### Task 6: Documentation and the final check

**Files:**
- Modify: `AGENTS.md` (the "Two models per backend (tiers `main`/`light`…)" sentence of the Inline agent paragraph)
- Modify: `docs/cheatsheets/agent.md` ("Models per tier" section, around line 235)
- Modify: `nvim/lua/core/settings.lua` (the `tiers = {}` comment)

- [ ] **Step 1: Update the three texts**

- `AGENTS.md`: the tiers are now `main` (Code), `light` (Fast), `explain`, `docs`, `ask` and `helper`, one backend/model/effort each, saved per tier in `agent.json`; `settings.agent.tiers` reassigns any action; the effort values come from the backend (`opencode debug config` for opencode, the static list for Claude).
- `docs/cheatsheets/agent.md`: rewrite "Models per tier" with a table of the six tiers (what each is for), say that `<leader>am` lists every tier with its model and effort, that the effort offered is the model's own, and that `agent = { tiers = { review = "light" } }` in `local.lua` reassigns actions. Remove the "light actions do not inherit effort" rule.
- `core/settings.lua`: `tiers = {}, -- action name -> tier ("main", "light", "explain", "docs", "ask", "helper")`.

- [ ] **Step 2: Run the suites this change can touch**

Run: the one-liner for `test-agent-tiers`, `test-agent`, `test-agent-tests`, `test-gui`.
Expected: `test-agent-tiers` `ALL OK`; `test-agent` only its 7 pre-existing failures; the others pass.

- [ ] **Step 3: Check the working tree**

Run: `git status --short`
Expected: only the three edited files.

- [ ] **Step 4: Commit**

```
git add AGENTS.md docs/cheatsheets/agent.md nvim/lua/core/settings.lua
git commit -m "docs(agent): the model tiers and their effort"
```
