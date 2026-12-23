# Rust setup and new Rust projects: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give Rust a Go-style setup hub of its own (`rustsetup`, `<leader>rS`) and a new-project flow with templates, GPUI included, that leaves the project ready to run and debug.

**Architecture:** `rustsetup` is a self-contained Rust-owned module exactly like `gosetup`: a facade (`init.lua`) with `TOPICS`, plain-file presets (`presets/<topic>/<variant>.<ext>`), and vars read from the project. Rust leaves `langsetup`. A `new.lua` in the same module scaffolds a crate with `cargo new`, overlays a template and opens it.

**Tech Stack:** Neovim ≥ 0.11 Lua config, Lua tests run headless (`nvim -u NONE --headless`), plain-file presets, `cargo` for project creation, `gpui`/`gpui_platform` 0.3 for the GPUI template.

**Spec:** `docs/superpowers/specs/2026-12-23-rustsetup-design.md`

## Global Constraints

- One owner per language: Rust's setup entries come only from `rustsetup`; after this, nothing under `langsetup` mentions rust.
- Presets are plain files: line 1 `# description`, line 2 `# target: <path>`, then the body; `{{name}}` placeholders; an existing file is never overwritten.
- `rustsetup.maps()` descs follow the menu convention: 2+ words, first word the section (`setup rustfmt config`, `new project`).
- GPUI versions: `gpui = "0.3"`, `gpui_platform = { version = "0.3", features = ["font-kit", "wayland", "x11"] }` (crates.io, December 2026; the features are harmless on Windows and macOS, needed on Linux).
- Tests are hermetic (the `.sh` sources `scripts/hermetic.sh`) and never build gpui.
- `CHEATSHEET.md` is generated: run `scripts/gen-cheatsheet.sh` after changing the menu, never edit it by hand.

## Review Focus

- `:RustNew` from a NON-Rust buffer: it is a global command, registered once the Rust pack is on.
- A project name that already exists on disk: nothing is created, nothing is overwritten.
- Template files that `cargo new` also creates (`Cargo.toml`, `src/main.rs`): the template wins.
- Every old `<leader>rS` key still exists after the migration: nothing is silently lost.
- Windows paths: `C:\…`, `C:/…`, `~`, a bare name and a name with spaces.

---

### Task 1: `rustsetup` core, presets moved, menu rewired

**Files:**
- Create: `nvim/lua/rustsetup/presets/init.lua`
- Move: `nvim/lua/langsetup/presets/rust/*` → `nvim/lua/rustsetup/presets/*` (the topic folders keep their names: `ci clippy deny docker dockerignore editorconfig rustfmt toolchain`)
- Create: `nvim/lua/rustsetup/vars.lua`
- Create: `nvim/lua/rustsetup/init.lua`
- Modify: `nvim/lua/languages/actions/rust.lua` (line 93: `require("langsetup").maps "rust"` → `require("rustsetup").maps()`)
- Modify: `nvim/lua/langsetup/init.lua` (drop `"rust"` from `NAMES`)
- Delete: `nvim/lua/langsetup/langs/rust.lua`, `nvim/lua/langsetup/presets/rust/` (moved)
- Test: `scripts/test-rustsetup.lua`, `scripts/test-rustsetup.sh`
- Modify: `scripts/test.sh`

**Interfaces:**
- Produces: `rustsetup.TOPICS: SetupTopic[]`, `rustsetup.topic(id) -> SetupTopic?`, `rustsetup.root(dir?) -> string`, `rustsetup.state(root, topic, target) -> { kind: "absent"|"exists", path?: string }`, `rustsetup.render(root, variant, vars?) -> text, unknown[]`, `rustsetup.write(root, variant) -> path?, reason?`, `rustsetup.create(id, dir?)`, `rustsetup.pick(dir?)`, `rustsetup.maps() -> table[]`.
- Produces: `rustsetup.vars.name(text) -> string?`, `.edition(text) -> string?`, `.msrv(text) -> string?`, `.collect(root) -> { name: string, binary: string, edition: string, msrv: string? }`, `.render(text, vars) -> text, unknown[]`.
- Consumes: `tasks.picker.choose(items, opts, on_select)`, `utils.modal.checklist(items, opts, on_submit)`, `utils.project.file_dir()`.

- [ ] **Step 1: Write the failing test**

Create `scripts/test-rustsetup.lua` with the Go test's harness (`eq`/`ok`, a stubbed `utils.log` into `notes`, `write`/`read`/`project` helpers) and these sections:

```lua
local presets = require "rustsetup.presets"
local vars = require "rustsetup.vars"
local setup = require "rustsetup"

-- ── vars (pure) ─────────────────────────────────────────────────────────────
eq("name", vars.name '[package]\nname = "notes"\n', "notes")
eq("name: after another table", vars.name '[workspace]\nmembers = []\n\n[package]\nname = "notes"\n', "notes")
eq("name: none", vars.name "[package]\nversion = '0.1.0'\n", nil)
eq("edition", vars.edition '[package]\nedition = "2024"\n', "2024")
eq("edition: none", vars.edition "[package]\n", nil)
eq("msrv", vars.msrv '[package]\nrust-version = "1.80"\n', "1.80")
eq("msrv: none", vars.msrv "[package]\n", nil)
eq("render", vars.render("{{a}} {{a}}", { a = "x" }), "x x")
eq(
  "render: an unknown stays and is reported",
  { vars.render("{{a}} {{nope}}", { a = "1" }) },
  { "1 {{nope}}", { "nope" } }
)

-- ── collect (disk) ─────────────────────────────────────────────────────────
local cargo = project("cargo", { ["Cargo.toml"] = '[package]\nname = "notes"\nedition = "2024"\nrust-version = "1.80"\n' })
eq("collect", vars.collect cargo, { name = "notes", binary = "notes", edition = "2024", msrv = "1.80" })
local bare = project("bare-crate", {})
eq("collect: nothing to read still gives usable values", (function()
  local v = vars.collect(bare)
  return { v.name, v.binary, v.edition, v.msrv }
end)(), { "bare-crate", "bare-crate", "2021", nil })

-- ── preset files ────────────────────────────────────────────────────────────
for _, topic in ipairs(setup.TOPICS) do
  local list = presets.variants(topic.folder)
  ok(topic.id .. ": has presets", #list > 0)
  local names, targets = {}, {}
  for _, v in ipairs(list) do
    names[v.name], targets[v.target] = true, true
    ok(topic.id .. "/" .. v.name .. ": describes itself", #v.desc > 8)
    ok(topic.id .. "/" .. v.name .. ": the target line is not written", not v.body:find("# target:", 1, true))
    ok(topic.id .. "/" .. v.name .. ": the description is the first line", vim.startswith(v.body, "# " .. v.desc))
    local _, unknown = vars.render(v.body, { name = "n", binary = "b", edition = "2021", msrv = "1.80" })
    eq(topic.id .. "/" .. v.name .. ": only known placeholders", unknown, {})
  end
  ok(topic.id .. ": the default variant exists", names[topic.default])
  eq(topic.id .. ": one target for all its variants", vim.tbl_count(targets), 1)
end
local keys = {}
for _, t in ipairs(setup.TOPICS) do
  ok("topic key " .. t.key .. " is single and unique", #t.key == 1 and not keys[t.key])
  keys[t.key] = true
end
eq("parse: needs a target", presets.parse("x", "# desc\nbody\n"), nil)
eq("parse: needs a description", presets.parse("x", "\n# target: a\nbody\n"), nil)
eq("parse: variant name drops the extension only", presets.variants("docker")[1].name, "debian")

-- ── writing ─────────────────────────────────────────────────────────────────
for _, topic in ipairs(setup.TOPICS) do
  for _, v in ipairs(presets.variants(topic.folder)) do
    local dir = project("w-" .. topic.id .. "-" .. v.name, { ["Cargo.toml"] = '[package]\nname = "notes"\nedition = "2024"\n' })
    local path, why = setup.write(dir, v)
    ok(topic.id .. "/" .. v.name .. ": written (" .. tostring(why) .. ")", path == dir .. "/" .. v.target)
    ok(topic.id .. "/" .. v.name .. ": nothing left to fill", not (read(dir .. "/" .. v.target) or ""):find "{{%w+}}")
    eq(topic.id .. "/" .. v.name .. ": never overwrites", { setup.write(dir, v) }, { nil, v.target .. " is already there" })
  end
end
local docker_dir = project("docker-text", { ["Cargo.toml"] = '[package]\nname = "notes"\nedition = "2024"\n' })
setup.write(docker_dir, presets.variants("docker")[1])
ok("docker: names the binary from Cargo.toml", (read(docker_dir .. "/Dockerfile") or ""):find("/app/target/release/notes", 1, true))

-- ── root and state ─────────────────────────────────────────────────────────
local member = project("member", { ["Cargo.toml"] = '[package]\nname = "member"\n', ["rustfmt.toml"] = "", ["src/main.rs"] = "" })
eq("root: the crate around the file", setup.root(member .. "/src"), member)
eq("state: exists", setup.state(member, setup.topic "rustfmt", "rustfmt.toml").kind, "exists")
eq("state: an alternative name counts", setup.state(project("alt", { [".rustfmt.toml"] = "" }), setup.topic "rustfmt", "rustfmt.toml").kind, "exists")
eq("state: absent", setup.state(project("none", {}), setup.topic "rustfmt", "rustfmt.toml").kind, "absent")

-- ── the flows (stubbed picker) ─────────────────────────────────────────────
local picker = require "tasks.picker"
local real_choose = picker.choose
local chosen
picker.choose = function(items, opts, cb)
  chosen = { items = items, opts = opts, cb = cb }
end
local app = project("flow", { ["Cargo.toml"] = '[package]\nname = "notes"\nedition = "2024"\n' })
setup.create("docker", app)
ok("create: two variants ask which", chosen and #chosen.items == 2)
ok("create: nothing is written before choosing", read(app .. "/Dockerfile") == nil)
chosen.cb(chosen.items[1].value)
ok("create: the choice is written and opened", read(app .. "/Dockerfile") ~= nil and vim.api.nvim_buf_get_name(0) == app .. "/Dockerfile")
local one = project("one", { ["Cargo.toml"] = '[package]\nname = "x"\n' })
chosen = nil
setup.create("editorconfig", one)
ok("create: a single variant is written straight away", chosen == nil and read(one .. "/.editorconfig") ~= nil)
local real_checklist = require("utils.modal").checklist
local list
require("utils.modal").checklist = function(items, opts, on_submit)
  list = { items = items, opts = opts, submit = on_submit }
end
local many = project("many", { ["Cargo.toml"] = '[package]\nname = "x"\n', ["rustfmt.toml"] = "max_width = 90\n" })
setup.pick(many)
ok("pick: says what already exists", list.items[1].desc:find("already there: rustfmt.toml", 1, true) ~= nil)
list.submit { 1 }
eq("pick: leaves what exists alone", read(many .. "/rustfmt.toml"), "max_width = 90\n")
require("utils.modal").checklist = real_checklist
picker.choose = real_choose

-- ── the menu ────────────────────────────────────────────────────────────────
local rust = require "languages.rust"
eq("menu: its filetypes", rust.filetypes, { "rust" })
local seen = {}
for _, m in ipairs(rust.menu.maps) do
  ok("menu: key " .. m[1] .. " is unique", not seen[m[1]])
  seen[m[1]] = true
end
local setup_keys = {}
for _, m in ipairs(rust.menu.maps) do
  if m[1]:sub(1, 1) == "S" then
    setup_keys[#setup_keys + 1] = m[1]
  end
end
eq("menu: the setup keys", setup_keys, { "Sf", "St", "Sl", "Sy", "Sd", "Si", "Sc", "Se", "Sp", "Sm", "Sg" })
```

End it with the Go test's closing (`vim.fn.delete(base, "rf")`, `ALL OK` / `FAILURES`, `qa!` / `cquit 1`).

- [ ] **Step 2: Add the runner and register it, then run it to see it fail**

Create `scripts/test-rustsetup.sh` as `scripts/test-gosetup.sh` with `test-rustsetup` in its names and comment. Register in `scripts/test.sh` right after the Go setup line:

```sh
run "Rust project setup" "$ROOT/scripts/test-rustsetup.sh"
```

Run: `scripts/test-rustsetup.sh`
Expected: FAIL (`module 'rustsetup' not found`).

- [ ] **Step 3: Move the presets**

```bash
git mv nvim/lua/langsetup/presets/rust nvim/lua/rustsetup/presets
```

- [ ] **Step 4: Create `nvim/lua/rustsetup/presets/init.lua`**

Same contract as `nvim/lua/gosetup/presets/init.lua` (copy it, changing only the header's `Go` for `Rust` and the placeholders line to `{{name}}` `{{binary}}` `{{edition}}` `{{msrv}}`): `M.dir()`, `M.parse(name, text, path) -> SetupVariant?`, `M.variants(folder, dir?) -> SetupVariant[]`, with the `SetupVariant` class exactly as Go's (`name`, `desc`, `target`, `body`, `path`).

- [ ] **Step 5: Create `nvim/lua/rustsetup/vars.lua`**

```lua
-- ── What the Rust presets are filled with ────────────────────────────────────
-- Read from the project, never asked: the crate name and edition from Cargo.toml, its MSRV when it declares one.
-- The pure parts take text, `collect` reads the disk.
local M = {}

---@param text string
---@return string?           the [package] name
function M.name(text) ... end

---@param text string
---@return string?           the edition
function M.edition(text) ... end

---@param text string
---@return string?           rust-version
function M.msrv(text) ... end

---@param root string
---@return { name: string, binary: string, edition: string, msrv: string? }
function M.collect(root) ... end

---@param text string
---@param vars table<string, string>
---@return string text, string[] unknown
function M.render(text, vars) ... end
```

Behaviour the tests pin: `name` matches `[package]`'s `name = "…"` (the pattern already used by the old `langsetup/langs/rust.lua`), falls back to the folder's basename in `collect`; `binary` is `name`; `edition` falls back to `"2021"`; `msrv` is nil when absent; `render` fills `{{word}}` and reports the unknown ones, leaving them in the text.

- [ ] **Step 6: Create `nvim/lua/rustsetup/init.lua`**

The gosetup facade for Rust: same functions (`topic`, `root`, `state`, `render`, `write`, `create`, `pick`, `maps`), with:

```lua
---@type SetupTopic[]
M.TOPICS = {
  { id = "rustfmt", key = "f", label = "rustfmt config", folder = "rustfmt", default = "standard", core = true, alts = { ".rustfmt.toml" } },
  { id = "toolchain", key = "t", label = "rust-toolchain", folder = "toolchain", default = "stable", core = true },
  { id = "clippy", key = "l", label = "clippy config", folder = "clippy", default = "standard", alts = { ".clippy.toml" } },
  { id = "deny", key = "y", label = "cargo-deny (licenses, advisories)", folder = "deny", default = "standard" },
  { id = "docker", key = "d", label = "Dockerfile", folder = "docker", default = "debian", alts = { "dockerfile", "Dockerfile.prod" } },
  { id = "dockerignore", key = "i", label = ".dockerignore", folder = "dockerignore", default = "rust" },
  { id = "ci", key = "c", label = "GitHub Actions CI", folder = "ci", default = "github", alts = { ".github/workflows/ci.yaml" } },
  { id = "editorconfig", key = "e", label = ".editorconfig", folder = "editorconfig", default = "rust", core = true },
}
```

`root(dir)` = folder of the nearest `Cargo.toml` upward, else the git root, else `dir`. `state` checks the first variant's target plus `alts`. `write` never overwrites. `create` opens an existing file, else writes the only variant or asks with the previewed variants (`stdpath("cache")/rustsetup-preview`). `pick` is the checklist. `maps()` = one entry per topic (`"S" .. topic.key`, `"setup " .. topic.label`), then `Sp` `"setup several files"`, `Sm` `"setup Makefile"` (`require("tasks").create()`), `Sg` `"setup gitignore"` (`require("gitignore").open()`).

There is no `misnamed` handling: no Rust tool has a config name that looks right and is ignored.

Hints, kept for the topics that have one: `deny` → `cargo install cargo-deny, then \`cargo deny check\``; `docker` → `docker build -t <binary> .`.

- [ ] **Step 7: Rewire the menu and retire Rust from `langsetup`**

In `nvim/lua/languages/actions/rust.lua` replace `require("langsetup").maps "rust"` with `require("rustsetup").maps()`.
In `nvim/lua/langsetup/init.lua` delete the `"rust",` line of `NAMES`.
Delete `nvim/lua/langsetup/langs/rust.lua` (`git rm`).

- [ ] **Step 8: Run the tests**

Run: `scripts/test-rustsetup.sh` → `ALL OK (N checks)`
Run: `scripts/test-langs.sh` and `scripts/test-startup.sh` → both pass
Run: `scripts/gen-cheatsheet.sh` (the menu keys changed) and `scripts/gen-cheatsheet.sh --check`

- [ ] **Step 9: Commit**

```bash
git add nvim/lua/rustsetup nvim/lua/langsetup nvim/lua/languages/actions/rust.lua scripts/test-rustsetup.lua scripts/test-rustsetup.sh scripts/test.sh CHEATSHEET.md
git commit -m "feat(rust): a Rust-owned setup module, like Go's"
```

---

### Task 2: `bacon` and `hooks` topics

**Files:**
- Create: `nvim/lua/rustsetup/presets/bacon/standard.toml`, `nvim/lua/rustsetup/presets/hooks/lefthook.yml`
- Modify: `nvim/lua/rustsetup/init.lua` (two `TOPICS` rows, their hints)
- Test: `scripts/test-rustsetup.lua`

**Interfaces:**
- Consumes: `rustsetup.TOPICS`, `SetupTopic` with `id`, `key`, `label`, `folder`, `default`, `core?`, `alts?` (Task 1).
- Produces: `<leader>rSb` (`bacon`) and `<leader>rSh` (`hooks`) entries; the preset loop of Task 1 covers them automatically.

- [ ] **Step 1: Write the failing test**

In `scripts/test-rustsetup.lua`, extend the expected menu list and add:

```lua
eq("menu: the setup keys", setup_keys, { "Sf", "St", "Sl", "Sy", "Sd", "Si", "Sc", "Se", "Sb", "Sh", "Sp", "Sm", "Sg" })
local hook = project("hook", { ["Cargo.toml"] = '[package]\nname = "x"\n' })
setup.write(hook, presets.variants("hooks")[1])
ok("hooks: fmt and clippy before a commit", (read(hook .. "/lefthook.yml") or ""):find("cargo fmt --all -- --check", 1, true) and (read(hook .. "/lefthook.yml") or ""):find("cargo clippy --all-targets -- -D warnings", 1, true))
local bacon = project("bacon", { ["Cargo.toml"] = '[package]\nname = "x"\n' })
setup.write(bacon, presets.variants("bacon")[1])
ok("bacon: clippy is the default job", (read(bacon .. "/bacon.toml") or ""):find('default_job = "clippy"', 1, true))
```

- [ ] **Step 2: Run it to see it fail**

Run: `scripts/test-rustsetup.sh`
Expected: FAIL (`bacon: has presets` / a missing `Sb` in the list).

- [ ] **Step 3: Add the presets and topics**

`nvim/lua/rustsetup/presets/bacon/standard.toml`:

```toml
# bacon: the Rust hot reloader (cargo install bacon), clippy first, tests on demand
# target: bacon.toml
default_job = "clippy"

[jobs.clippy]
command = ["cargo", "clippy", "--all-targets", "--color", "always"]

[jobs.test]
command = ["cargo", "test", "--color", "always"]
```

`nvim/lua/rustsetup/presets/hooks/lefthook.yml`:

```yaml
# lefthook: formatting and lints before a commit (lefthook install once)
# target: lefthook.yml
pre-commit:
  parallel: true
  commands:
    fmt:
      run: cargo fmt --all -- --check
    clippy:
      run: cargo clippy --all-targets -- -D warnings
```

In `TOPICS`, after `editorconfig`:

```lua
{ id = "bacon", key = "b", label = "bacon hot reload", folder = "bacon", default = "standard" },
{ id = "hooks", key = "h", label = "git hooks (lefthook)", folder = "hooks", default = "lefthook" },
```

Hints: `bacon` → `cargo install bacon, then \`bacon\`` when bacon is not executable; `hooks` → `run \`lefthook install\` once to activate the hooks` (and how to install lefthook when it is missing).

- [ ] **Step 4: Run the tests**

Run: `scripts/test-rustsetup.sh` → `ALL OK`

- [ ] **Step 5: Commit**

```bash
git add nvim/lua/rustsetup scripts/test-rustsetup.lua
git commit -m "feat(rust): bacon and lefthook presets"
```

---

### Task 3: the new-project flow, `:RustNew`, `<leader>rSn`

**Files:**
- Create: `nvim/lua/rustsetup/new.lua`
- Modify: `nvim/lua/rustsetup/init.lua` (`Sn` entry in `maps()`)
- Modify: `nvim/lua/languages/actions/rust.lua` (the `:RustNew` command)
- Test: `scripts/test-rustsetup.lua`

**Interfaces:**
- Produces: `rustsetup.new.TEMPLATES` = `{ { id = "bin", label = "binary", desc = "src/main.rs, run with cargo run" }, { id = "lib", label = "library", desc = "src/lib.rs with a unit test" } }` (Task 4 appends `gpui`).
- Produces: `rustsetup.new.target(cwd, text) -> string?`, `rustsetup.new.cargo_args(template, target) -> string[]`, `rustsetup.new.files(template, vars) -> { rel: string, body: string }[]`, `rustsetup.new.entry(template) -> string`, `rustsetup.new.create(opts?)` with `opts = { dir?: string }`.
- Consumes: `tasks.picker.choose`, `utils.modal.input(lines, opts, on_submit)`, `rustsetup.vars.render` (Task 1).

- [ ] **Step 1: Write the failing test**

Add to `scripts/test-rustsetup.lua`:

```lua
-- ── new project ─────────────────────────────────────────────────────────────
local new = require "rustsetup.new"
eq("target: a bare name", new.target("/p", "app"), "/p/app")
eq("target: a relative path", new.target("/p", "rust/app"), "/p/rust/app")
eq("target: absolute", new.target("/p", "/tmp/app"), "/tmp/app")
eq("target: a Windows drive", new.target("/p", "C:\\x\\app"), "C:/x/app")
eq("target: home", new.target("/p", "~/app"), vim.fn.expand "~" .. "/app")
eq("target: a name with spaces is kept", new.target("/p", "my app"), "/p/my app")
eq("target: empty", new.target("/p", ""), nil)
eq("cargo args: a binary", new.cargo_args("bin", "/p/app"), { "cargo", "new", "--bin", "/p/app" })
eq("cargo args: a library", new.cargo_args("lib", "/p/app"), { "cargo", "new", "--lib", "/p/app" })
eq("entry: a binary", new.entry "bin", "src/main.rs")
eq("entry: a library", new.entry "lib", "src/lib.rs")

local real_choose, real_input = picker.choose, require("utils.modal").input
local picked, asked
picker.choose = function(items, opts, cb)
  picked = { items = items, cb = cb }
end
require("utils.modal").input = function(lines, opts, cb)
  asked = { lines = lines, opts = opts, cb = cb }
end
local where = project("new", {})
new.create { dir = where }
eq("new: lists the templates", vim.tbl_map(function(i) return i.label end, picked.items), { "binary", "library" })
notes = {}
asked = nil
picked.cb(picked.items[1].value)
ok("new: asks where", asked and asked.opts.confirm == "Create")
vim.fn.mkdir(where .. "/taken", "p")
asked.cb "taken"
ok("new: an existing folder is refused", vim.iter(notes):any(function(m) return m:find("already exists", 1, true) end))
-- the real cargo, when installed: a crate with cargo's files
if vim.fn.executable "cargo" == 1 then
  local old = vim.fn.getcwd()
  asked.cb "demo-app"
  ok("new: the crate exists", vim.uv.fs_stat(where .. "/demo-app/Cargo.toml") ~= nil)
  ok("new: and is opened at its main.rs", vim.fs.normalize(vim.api.nvim_buf_get_name(0)) == vim.fs.normalize(where .. "/demo-app/src/main.rs"))
  eq("new: the editor moved into it", vim.fs.normalize(vim.fn.getcwd()), vim.fs.normalize(where .. "/demo-app"))
  vim.cmd.cd(vim.fn.fnameescape(old))
else
  print "skip: cargo is not installed (nothing scaffolded)"
end
require("utils.modal").input, picker.choose = real_input, real_choose
```

- [ ] **Step 2: Run it to see it fail**

Run: `scripts/test-rustsetup.sh`
Expected: FAIL (`module 'rustsetup.new' not found`).

- [ ] **Step 3: Implement `nvim/lua/rustsetup/new.lua`**

```lua
-- ── A new Rust project (<leader>rSn, :RustNew) ──────────────────────────────
-- Pick a template, say the name or path, and it runs `cargo new`, writes the template's files over it, enters the
-- project and opens its entry file. The templates are plain files in templates/<id>/ with {{name}} placeholders.
local log = require "utils.log"
local vars = require "rustsetup.vars"

local M = {}

---@class RustTemplate
---@field id string
---@field label string
---@field desc string

---@type RustTemplate[]
M.TEMPLATES = { ... }

--- Where the project goes (pure): ~ expands, an absolute path (also C:\ or /) is used as it is, a path with
--- separators is relative to `cwd`, a bare name goes under `cwd`; nil for nothing typed.
---@param cwd string
---@param text string
---@return string?
function M.target(cwd, text) ... end

---@param template string
---@param target string
---@return string[]
function M.cargo_args(template, target) ... end

--- The file opened after creating: what the template leaves you editing.
---@param template string
---@return string
function M.entry(template) ... end

--- The files a template writes over the new crate, rendered: { rel, body }[], sorted by rel.
---@param template string
---@param v table<string, string>
---@return { rel: string, body: string }[]
function M.files(template, v) ... end

---@param opts? { dir?: string }
function M.create(opts) ... end

return M
```

`create`: `cwd = opts.dir or vim.fn.getcwd()`, template picker (`path` = a rendered preview for templates that have files), then `modal.input` with the intro line showing the folder and confirm `Create`; `target(cur)` nil or existing (`vim.uv.fs_stat`) → `log.warn "Rust: it already exists: …"`; else `vim.fn.mkdir(vim.fs.dirname(t), "p")`, `vim.system(M.cargo_args(id, t), { text = true }):wait()` (synchronous on purpose: `cargo new` takes a moment and never builds), its non-zero exit → `log.warn` with its stderr; then write `files()` (mkdir parents, overwrite on purpose), `vim.cmd.cd`, `vim.cmd.edit` of the entry, `log.info` with `<leader>rr` (run) and `<leader>rD` (debug).

- [ ] **Step 4: Wire it**

`rustsetup.maps()`: add `{ "Sn", "new project", function() require("rustsetup.new").create() end }` before `Sp`.

`nvim/lua/languages/actions/rust.lua`, next to the maps:

```lua
vim.api.nvim_create_user_command("RustNew", function()
  require("rustsetup.new").create()
end, { desc = "New Rust project from a template" })
```

- [ ] **Step 5: Add the "works from anywhere" test**

In `scripts/test-rustsetup.lua`: `vim.cmd "enew"` (not a Rust buffer), `require "languages.rust"`, `eq(":RustNew is a global command", vim.fn.exists ":RustNew", 2)`.

- [ ] **Step 6: Run the tests**

Run: `scripts/test-rustsetup.sh` → `ALL OK`

- [ ] **Step 7: Commit**

```bash
git add nvim/lua/rustsetup nvim/lua/languages/actions/rust.lua scripts/test-rustsetup.lua
git commit -m "feat(rust): new project from a template, :RustNew"
```

---

### Task 4: the GPUI template and the docs

**Files:**
- Create: `nvim/lua/rustsetup/templates/gpui/Cargo.toml`, `nvim/lua/rustsetup/templates/gpui/src/main.rs`, `nvim/lua/rustsetup/templates/gpui/README.md`
- Modify: `nvim/lua/rustsetup/new.lua` (`TEMPLATES` entry)
- Modify: `docs/cheatsheets/rust.md`
- Modify: `AGENTS.md` (the Rust line of "Per language" points at `rustsetup/`)
- Test: `scripts/test-rustsetup.lua`

**Interfaces:**
- Consumes: `rustsetup.new.files`, `.create`, `.entry`, `.TEMPLATES` (Task 3), `rustsetup.vars.collect` (Task 1).
- Produces: the `gpui` template id, a binary crate.

- [ ] **Step 1: Write the failing test**

```lua
-- ── the GPUI template ──────────────────────────────────────────────────────
local gpui = new.files("gpui", { name = "app", edition = "2024" })
local by = {}
for _, f in ipairs(gpui) do
  by[f.rel] = f.body
end
ok("gpui: a Cargo.toml, a main.rs and a README", by["Cargo.toml"] and by["src/main.rs"] and by["README.md"])
ok("gpui: gpui 0.3", (by["Cargo.toml"] or ""):find('gpui = "0.3"', 1, true))
ok("gpui: the platform crate with the Linux features", (by["Cargo.toml"] or ""):find('features = [ "font-kit", "wayland", "x11" ]', 1, true))
ok("gpui: the crate is named", (by["Cargo.toml"] or ""):find('name = "app"', 1, true))
ok("gpui: a window in main.rs", (by["src/main.rs"] or ""):find("open_window", 1, true) and (by["src/main.rs"] or ""):find("impl Render", 1, true))
```

In the `new.create` flow test (before the line that restores `picker.choose` and `modal.input`), add the GPUI run: the picker now lists three, `picked.items[3].path` ends in `main.rs`, and (cargo installed) picking it leaves `Cargo.toml` with gpui and `src/main.rs` with `open_window` (the template wins over what cargo wrote).

- [ ] **Step 2: Run it to see it fail**

Run: `scripts/test-rustsetup.sh`
Expected: FAIL (`gpui: a Cargo.toml…`).

- [ ] **Step 3: Write the template**

`templates/gpui/Cargo.toml`:

```toml
[package]
name = "{{name}}"
version = "0.1.0"
edition = "{{edition}}"

[dependencies]
gpui = "0.3"
gpui_platform = { version = "0.3", features = [ "font-kit", "wayland", "x11" ] }
```

`templates/gpui/src/main.rs` (the official quick start of gpui.rs, unchanged):

```rust
use gpui::{
    App, AppContext, Bounds, Context, IntoElement, ParentElement, QuitMode, Render, SharedString,
    Styled, TaskExt, Window, WindowBounds, WindowOptions, div, px, rgb, size,
};
use gpui_platform::application;

struct HelloWorld {
    text: SharedString,
}

impl Render for HelloWorld {
    fn render(&mut self, _window: &mut Window, _cx: &mut Context<Self>) -> impl IntoElement {
        div()
            .size_full()
            .flex()
            .justify_center()
            .items_center()
            .bg(rgb(0x505050))
            .border_1()
            .border_color(rgb(0x0000ff))
            .text_xl()
            .text_color(rgb(0xffffff))
            .child(format!("Hello, {}!", self.text))
    }
}

fn main() {
    application()
        .with_quit_mode(QuitMode::LastWindowClosed)
        .run(|cx: &mut App| {
            let bounds = Bounds::centered(None, size(px(500.0), px(500.0)), cx);
            cx.open_window(
                WindowOptions {
                    window_bounds: Some(WindowBounds::Windowed(bounds)),
                    ..Default::default()
                },
                |_, cx| {
                    cx.new(|_| HelloWorld {
                        text: "World".into(),
                    })
                },
            )
            .detach_and_log_err(cx);
            cx.activate(true);
        });
}
```

`templates/gpui/README.md`:

```markdown
# {{name}}

A desktop app with [GPUI](https://gpui.rs), Zed's UI framework.

`cargo run` opens the window. On Windows it needs the MSVC C++ build tools and the Windows SDK (Visual Studio's
"Desktop development with C++"); on Linux, the system libraries GPUI lists in its installation guide.
```

- [ ] **Step 4: Offer it in the picker**

In `new.TEMPLATES`: `{ id = "gpui", label = "GPUI app", desc = "a desktop window with gpui 0.3" }`. In the picker item, set `path` to the rendered `src/main.rs` preview (rendered into `stdpath("cache")/rustsetup-preview`), so the window's code is what you see before choosing.

- [ ] **Step 5: Run the tests**

Run: `scripts/test-rustsetup.sh` → `ALL OK`

- [ ] **Step 6: Update the docs**

`docs/cheatsheets/rust.md`: the Setup bullet lists the topics by name (rustfmt, rust-toolchain, clippy, cargo-deny, Dockerfile + .dockerignore, CI, .editorconfig, bacon, lefthook hooks), says they live in `rustsetup` like Go's, and adds `Sn` / `:RustNew` (templates: binary, library, GPUI app; it runs `cargo new`, enters the project and opens its entry file, then `<leader>rr` runs it and `<leader>rD` debugs it). No key tables.
`AGENTS.md`: in the Rust part of "Per language", add that its setup and new-project flow live in `lua/rustsetup/` (the Rust counterpart of `gosetup`).

- [ ] **Step 7: The whole check**

Run: `scripts/test-rustsetup.sh`, `scripts/test-langs.sh`, `scripts/gen-cheatsheet.sh --check`, `scripts/gen-docs.sh --check`
Expected: all pass.

- [ ] **Step 8: Commit**

```bash
git add nvim/lua/rustsetup docs/cheatsheets/rust.md AGENTS.md scripts/test-rustsetup.lua
git commit -m "feat(rust): a GPUI app template"
```
