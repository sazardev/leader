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
vim.cmd(fails == 0 and "qa!" or "cquit 1")
