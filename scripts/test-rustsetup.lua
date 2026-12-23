-- Tests of the Rust project setup (nvim/lua/rustsetup): presets, vars, rendering, never overwriting, the flows and the
-- menu. Hermetic: temp projects, no network or tokens.
--   XDG_STATE_HOME=$(mktemp -d) nvim -u NONE --headless -c "luafile scripts/test-rustsetup.lua"
local root = vim.env.AGENT_TEST_ROOT or vim.fn.getcwd()
vim.opt.rtp:prepend(root .. "/nvim")
package.path = root .. "/nvim/lua/?.lua;" .. root .. "/nvim/lua/?/init.lua;" .. package.path

local fails, total = 0, 0
local function eq(name, got, want)
  total = total + 1
  if not vim.deep_equal(got, want) then
    fails = fails + 1
    print("FAIL " .. name)
    print("  got:  " .. vim.inspect(got))
    print("  want: " .. vim.inspect(want))
  end
end
local function ok(name, cond)
  eq(name, cond and true or false, true)
end

local notes = {}
package.loaded["utils.log"] = {
  info = function(m)
    notes[#notes + 1] = "info: " .. m
  end,
  warn = function(m)
    notes[#notes + 1] = "warn: " .. m
  end,
  error = function(m)
    notes[#notes + 1] = "error: " .. m
  end,
}

local presets = require "rustsetup.presets"
local vars = require "rustsetup.vars"
local setup = require "rustsetup"

local base = vim.fn.tempname()
local function write(path, text)
  vim.fn.mkdir(vim.fs.dirname(path), "p")
  local f = assert(io.open(path, "w"))
  f:write(text or "")
  f:close()
end
local function read(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local text = f:read "*a"
  f:close()
  return text
end
local function project(name, files)
  local dir = base .. "/" .. name
  vim.fn.mkdir(dir, "p")
  for rel, text in pairs(files or {}) do
    write(dir .. "/" .. rel, text)
  end
  return dir
end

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
eq("collect", vars.collect(cargo), { name = "notes", binary = "notes", edition = "2024", msrv = "1.80" })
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
local hooks = presets.variants "hooks"
ok("hooks: a lefthook preset", hooks[1] ~= nil and (hooks[1].body or ""):find("cargo fmt --all -- --check", 1, true) ~= nil)
ok("hooks: clippy before a commit", hooks[1] ~= nil and (hooks[1].body or ""):find("cargo clippy --all-targets -- -D warnings", 1, true) ~= nil)
local bacon = presets.variants "bacon"
ok("bacon: clippy is the default job", bacon[1] ~= nil and (bacon[1].body or ""):find('default_job = "clippy"', 1, true) ~= nil)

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
eq("root: the crate around the file", vim.fs.normalize(setup.root(member .. "/src")), vim.fs.normalize(member))
eq("state: exists", setup.state(member, setup.topic "rustfmt", "rustfmt.toml").kind, "exists")
eq(
  "state: an alternative name counts",
  setup.state(project("alt", { [".rustfmt.toml"] = "" }), setup.topic "rustfmt", "rustfmt.toml").kind,
  "exists"
)
eq("state: absent", setup.state(project("none", {}), setup.topic "rustfmt", "rustfmt.toml").kind, "absent")

-- ── the flows (stubbed picker) ─────────────────────────────────────────────
local picker = require "tasks.picker"
local modal = require "utils.modal"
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
ok(
  "create: the choice is written and opened",
  read(app .. "/Dockerfile") ~= nil and vim.fs.normalize(vim.api.nvim_buf_get_name(0)) == vim.fs.normalize(app .. "/Dockerfile")
)
local one = project("one", { ["Cargo.toml"] = '[package]\nname = "x"\n' })
chosen = nil
setup.create("editorconfig", one)
ok("create: a single variant is written straight away", chosen == nil and read(one .. "/.editorconfig") ~= nil)

local real_checklist = modal.checklist
local list
modal.checklist = function(items, opts, on_submit)
  list = { items = items, opts = opts, submit = on_submit }
end
local many = project("many", { ["Cargo.toml"] = '[package]\nname = "x"\n', ["rustfmt.toml"] = "max_width = 90\n" })
setup.pick(many)
ok("pick: says what already exists", list.items[1].desc:find("already there: rustfmt.toml", 1, true) ~= nil)
list.submit { 1 }
eq("pick: leaves what exists alone", read(many .. "/rustfmt.toml"), "max_width = 90\n")
modal.checklist = real_checklist
picker.choose = real_choose

-- ── new project ─────────────────────────────────────────────────────────────
local new = require "rustsetup.new"
eq("target: a bare name", new.target("/p", "app"), "/p/app")
eq("target: a relative path", new.target("/p", "rust/app"), "/p/rust/app")
eq("target: absolute", new.target("/p", "/tmp/app"), "/tmp/app")
eq("target: a Windows drive", new.target("/p", "C:\\x\\app"), "C:/x/app")
eq("target: home", vim.fs.normalize(new.target("/p", "~/app") or ""), vim.fs.normalize(vim.fn.expand "~" .. "/app"))
eq("target: a name with spaces is kept", new.target("/p", "my app"), "/p/my app")
eq("target: empty", new.target("/p", ""), nil)
eq("cargo args: a binary", new.cargo_args("bin", "/p/app"), { "cargo", "new", "--bin", "/p/app" })
eq("cargo args: a library", new.cargo_args("lib", "/p/app"), { "cargo", "new", "--lib", "/p/app" })
eq("entry: a binary", new.entry "bin", "src/main.rs")
eq("entry: a library", new.entry "lib", "src/lib.rs")

local real_choose_new, real_input = picker.choose, modal.input
local picked, asked
picker.choose = function(items, opts, cb)
  picked = { items = items, opts = opts, cb = cb }
end
modal.input = function(lines, opts, cb)
  asked = { lines = lines, opts = opts, cb = cb }
end
local where = project("new", {})
new.create { dir = where }
eq("new: lists the templates", vim.tbl_map(function(i)
  return i.label
end, picked.items), { "binary", "library", "GPUI app" })
notes = {}
asked = nil
picked.cb(picked.items[1].value)
ok("new: asks where", asked and asked.opts.confirm == "Create")
vim.fn.mkdir(where .. "/taken", "p")
asked.cb "taken"
ok("new: an existing folder is refused", vim.iter(notes):any(function(m)
  return m:find("already exists", 1, true)
end))
if vim.fn.executable "cargo" == 1 then
  local old = vim.fn.getcwd()
  asked.cb "demo-app"
  ok("new: the crate exists", vim.uv.fs_stat(where .. "/demo-app/Cargo.toml") ~= nil)
  ok(
    "new: and is opened at its main.rs",
    vim.fs.normalize(vim.api.nvim_buf_get_name(0)) == vim.fs.normalize(where .. "/demo-app/src/main.rs")
  )
  eq("new: the editor moved into it", vim.fs.normalize(vim.fn.getcwd()), vim.fs.normalize(where .. "/demo-app"))
  vim.cmd.cd(vim.fn.fnameescape(old))
else
  print "skip: cargo is not installed (nothing scaffolded)"
end
-- ── cargo failures are reported, not thrown ──────────────────────────────
local real_spawn = new.spawn
new.spawn = function()
  return {
    code = 101,
    stderr = "Creating binary (application) `my app` package\nerror: invalid character ` ` in package name: `my app`\n",
  }
end
notes = {}
local old3 = vim.fn.getcwd()
new.make("bin", where .. "/bad-app")
vim.cmd.cd(vim.fn.fnameescape(old3))
ok("new: a cargo failure says the error, not the progress line", vim.iter(notes):any(function(m)
  return m:find("invalid character", 1, true) ~= nil
end))
new.spawn = real_spawn
eq(
  "cargo error: the error line",
  new.error_line {
    code = 101,
    stderr = "   Creating binary (application) `my app` package\nerror: invalid character ` ` in package name: `my app`\n",
  },
  "error: invalid character ` ` in package name: `my app`"
)
eq("cargo error: falls back to the first line", new.error_line { code = 101, stdout = "\nboom\n" }, "boom")
eq("cargo error: nothing said", new.error_line { code = 2 }, nil)

-- ── the GPUI template ──────────────────────────────────────────────────────
local gpui = new.files("gpui", { name = "app", edition = "2024" })
local by = {}
for _, f in ipairs(gpui) do
  by[f.rel] = f.body
end
ok("gpui: a Cargo.toml, a main.rs and a README", by["Cargo.toml"] and by["src/main.rs"] and by["README.md"])
ok("gpui: gpui 0.3", (by["Cargo.toml"] or ""):find('gpui = "0.3"', 1, true) ~= nil)
ok(
  "gpui: the platform crate with the Linux features",
  (by["Cargo.toml"] or ""):find('features = [ "font-kit", "wayland", "x11" ]', 1, true) ~= nil
)
ok("gpui: the crate is named", (by["Cargo.toml"] or ""):find('name = "app"', 1, true) ~= nil)
ok(
  "gpui: a window in main.rs",
  (by["src/main.rs"] or ""):find("open_window", 1, true) ~= nil
    and (by["src/main.rs"] or ""):find("impl Render", 1, true) ~= nil
)
if picked.items[3] and vim.fn.executable "cargo" == 1 then
  ok(
    "gpui: offered with main.rs as its preview",
    picked.items[3].label == "GPUI app" and (picked.items[3].path or ""):match "main%.rs$"
  )
  picked.cb(picked.items[3].value)
  local old2 = vim.fn.getcwd()
  asked.cb "gpui-app"
  ok(
    "gpui: cargo's Cargo.toml is replaced",
    (read(where .. "/gpui-app/Cargo.toml") or ""):find('gpui = "0.3"', 1, true) ~= nil
  )
  ok("gpui: main.rs is the window", (read(where .. "/gpui-app/src/main.rs") or ""):find("open_window", 1, true) ~= nil)
  vim.cmd.cd(vim.fn.fnameescape(old2))
end
picker.choose, modal.input = real_choose_new, real_input
vim.cmd "enew"
require "languages.rust"
eq(":RustNew is a global command", vim.fn.exists ":RustNew", 2)

-- ── the menu ────────────────────────────────────────────────────────────────
local rust = require "languages.rust"eq("menu: its filetypes", rust.filetypes, { "rust" })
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
eq("menu: the setup keys", setup_keys, { "Sf", "St", "Sl", "Sy", "Sd", "Si", "Sc", "Se", "Sb", "Sh", "Sn", "Sp", "Sm", "Sg" })

vim.fn.delete(base, "rf")
print(fails == 0 and ("ALL OK (" .. total .. " checks)") or ("FAILURES: " .. fails .. " of " .. total))
vim.cmd(fails == 0 and "qa!" or "cquit 1")
