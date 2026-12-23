# Agent model tiers and per-model effort

## Intent

The inline agent only knows two model tiers, `main` and `light`, and one global
effort that only `main` ever uses. The goal is a fixed, clearer set of tiers so
each family of actions can run on its own model (and its own effort), e.g. a
cheap model for explain, a precise one for docs, a big one for code.

## Goals

- A fixed set of named tiers, each with its own backend, model and effort.
- The effort offered is the one the chosen model really supports.
- The picker shows every tier in one place, clearly (model + effort per row).

## Non-goals

- Creating tiers from the UI: the set is fixed in code (the user chose "set fijo").
- Per-action models beyond what `settings.agent.tiers` already maps.
- The chat panel's own model picker (`agent.chat`) and the build kit's per-phase
  tiers keep working as they do; they simply may name any tier.

## Approaches

- **A · Fixed extra tiers** (`main`, `light`, `explain`, `docs`, `ask`, `helper`):
  an ordered list in `selection.lua`; state stored generically per tier. Small,
  predictable, one row per tier in the picker. **Picked.**
- **B · User-defined roles from the picker**: maximum flexibility, but more UI
  (create/rename/delete) and easy to end with a dozen half-configured roles.
- **C · One model per action**: the finest grain, but 30+ actions per backend is
  noise and the state grows without a structure.

## Design

### Tiers

`selection.TIERS` (ordered, each `{ id, label, hint }`):

| Tier | Label | Used by default |
|------|-------|-----------------|
| `main` | Code | every action that changes code (the default) |
| `light` | Fast | short/cheap actions with no better fit (lenses, commit, doctor…) |
| `explain` | Explain | `explain` |
| `docs` | Docs | `docs` |
| `ask` | Ask | `ask`, `ddd ask` |
| `helper` | Helper | mechanical generation (`next`, `mock`, `convert`, `handoff`) |

`settings.agent.tiers[action_name] = "<tier>"` keeps reassigning any action to
any of these names.

### Resolution (`selection.current`)

For an action: `tier = settings.agent.tiers[name] or action.tier or "main"`, then

- backend: the tier's own backend, else the main backend (as `light` does today);
- model: the tier's model for that backend; else `settings[backend].<tier>_model`
  (only `model`/`light_model` exist today); else the light model for the
  non-main tiers, the main one for `main`;
- effort: the tier's own effort. The old rule "light never inherits effort"
  disappears: effort is per tier now.

### State (`stdpath("state")/agent.json`)

Generic shape, one entry per tier:

```json
{ "tiers": { "main": { "backend": "claude", "models": { "claude": "sonnet" }, "effort": "high" },
             "docs": { "backend": "opencode", "models": { "opencode": "opencode-go/glm-5.3-flash" } } } }
```

Old keys (`backend`, `models`, `light_backend`, `light_models`, `effort`) are
folded into `tiers.main` / `tiers.light` on read and dropped on the next write.
API in `state.lua`: `tier(name)`, `set_tier_backend`, `set_tier_model`,
`set_tier_effort` (key/value stays the only persistence mechanism).

### Effort

The backend contract keeps `efforts` (a static list) and gains an optional
`efforts_for(model) -> string[]?`:

- `claude`: its static list (`low`, `medium`, `high`, `xhigh`, `max`).
- `opencode`: `opencode debug config` (local, no network, cached once per
  session) lists `providers.<p>.models.<m>.capabilities.reasoning.effort`
  (deepseek-v4.1-flash: `low`, `high`, `max`). Fallback when it cannot be read:
  `{ "low", "medium", "high", "max" }`.

The chooser, after picking a tier's model, offers that model's efforts plus
"default (the model's own)".

### UI

- `chooser.menu()`: one row per tier (`Code model  claude/sonnet · high`,
  `Docs model  opencode/… · –`), then Setup. Enter → model picker (every
  installed backend) → effort picker.
- `gui.agent_menu` drops its hardcoded Main/Light/Effort rows for the same
  generated list (`chooser.tier_items()`), so both menus stay identical.
- `chooser.effort()` becomes `chooser.effort(tier)`.

### Tests

`scripts/test-agent.lua` (tier resolution, fallbacks and old-state migration;
chooser rows; opencode `efforts_for` over a fake `debug config` output) and
`scripts/test-gui.lua` (the app menu lists every tier).

## What is left to the builder

Where exactly the migration runs (on `state.get`), the wording of the row hints,
and whether `helper`'s default mapping starts as `light` for every action it
owns today (it does unless the mapping table says otherwise).
