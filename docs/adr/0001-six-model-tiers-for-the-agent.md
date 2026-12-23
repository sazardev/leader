# 0001. Six model tiers for the agent

## Status

Accepted · 2026-12-23

## Context

The inline agent had two tiers (`main`, `light`) hardcoded in `selection.lua` and one global effort
that only `main` ever used, so a model could not be given to docs, explain or ask separately. A first
implementation of more tiers was reviewed and found three real problems: the shared test doubles no
longer controlled the selection (they replaced only `state.get`/`state.set`, and 20 suites could reach
a real backend), `settings.light_backend` was silently ignored, and an auxiliary tier could resolve to
no model at all in a local-only setup (Ollama/OpenAI declare no `light_model` nor `default_model`).

## Decision

- Six fixed tiers - `main` (Code), `light` (Fast), `explain`, `docs`, `ask`, `helper` - each with its
  own backend, model and effort, saved in `agent.json` as `tiers.<name> = { backend, models, effort }`;
  `settings.agent.tiers` maps any action to one of them (the set is fixed in code, not created in the UI).
- The old flat state keys (`backend`, `models`, `effort`, `light_backend`, `light_models`) are read once
  as `main`/`light` and dropped on the next write; a nil effort removes the saved value instead of
  storing an empty string.
- A tier takes its backend from its own entry, then `settings.light_backend`, then the main backend,
  and its model from its own entry, then the light tier's pick, then `light_model`, then the main
  model, then the backend's default: a setup that had chosen one model for its local backend keeps
  working, and nothing auxiliary ever resolves to no model.
- `settings.light_backend` stays: retiring it would silently change every setup that uses it.
- The effort values offered are the model's own - `opencode debug config` gives
  `capabilities.reasoning.effort` per model (fetched once, asynchronously, with a static fallback) - and
  the effort is saved per tier, not globally.
- The shared test doubles implement the whole state API (`K.fake_state` in `scripts/agent-kit.lua`), so
  a suite never reads or writes the real `agent.json` nor reaches a real backend.

## Consequences

- Files created: `scripts/test-agent-tiers.lua`, `docs/superpowers/specs/2026-12-23-agent-model-tiers-design.md`, `docs/superpowers/plans/2026-12-23-agent-model-tiers.md`
- Files changed: `nvim/lua/agent/state.lua`, `nvim/lua/agent/selection.lua`, `nvim/lua/agent/chooser.lua`, `nvim/lua/agent/backends/opencode.lua`, `nvim/lua/gui/init.lua`, `nvim/lua/core/settings.lua`, `scripts/agent-kit.lua`
- The tiers are a fixed list: a new one is a line in `selection.TIERS` plus its actions, not a setting.
- Later changes follow these decisions; one that reverses a decision gets a new ADR that supersedes this one.
