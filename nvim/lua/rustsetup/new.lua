-- ── A new Rust project (<leader>rSn, :RustNew) ──────────────────────────────
-- Pick a template, say the name or path, and it runs `cargo new`, writes the template's files over it, enters the
-- project and opens its entry file. Templates are plain files in templates/<id>/ with {{name}} placeholders.
local log = require "utils.log"
local project = require "utils.project"
local vars = require "rustsetup.vars"

local M = {}

---@class RustTemplate
---@field id string
---@field label string
---@field desc string

---@type RustTemplate[]
M.TEMPLATES = {
  { id = "bin", label = "binary", desc = "src/main.rs, run with cargo run" },
  { id = "lib", label = "library", desc = "src/lib.rs with a unit test" },
  { id = "gpui", label = "GPUI app", desc = "a desktop window with gpui 0.3" },
}

---@return string
local function templates_dir()
  return vim.fs.dirname(debug.getinfo(1, "S").source:sub(2)) .. "/templates"
end

--- Where the project goes (pure): ~ expands, an absolute path (also C:\ or /) is used as it is, a path with
--- separators is relative to `cwd`, a bare name goes under `cwd`; nil for nothing typed.
---@param cwd string
---@param text string
---@return string?
function M.target(cwd, text)
  text = vim.trim(text or "")
  if text == "" then
    return nil
  end
  if text:sub(1, 1) == "~" then
    text = vim.fn.expand "~" .. text:sub(2)
  end
  text = text:gsub("\\", "/"):gsub("/+$", "")
  if text:match "^%a:/" or text:match "^/" then
    return text
  end
  if text:find "/" then
    return (cwd .. "/" .. text):gsub("/+$", "")
  end
  return cwd .. "/" .. text
end

---@param template string
---@param target string
---@return string[]
function M.cargo_args(template, target)
  return { "cargo", "new", template == "lib" and "--lib" or "--bin", target }
end

--- The file opened after creating: what the template leaves you editing.
---@param template string
---@return string
function M.entry(template)
  return template == "lib" and "src/lib.rs" or "src/main.rs"
end

--- The files a template writes over the new crate, rendered: { rel, body }[], sorted by rel.
---@param template string
---@param v table<string, string>
---@return { rel: string, body: string }[]
function M.files(template, v)
  local dir = templates_dir() .. "/" .. template
  if vim.uv.fs_stat(dir) == nil then
    return {}
  end
  local out = {}
  for rel, kind in vim.fs.dir(dir, { depth = math.huge }) do
    if kind == "file" then
      local f = io.open(dir .. "/" .. rel, "r")
      if f then
        local text = f:read "*a"
        f:close()
        out[#out + 1] = { rel = (rel:gsub("\\", "/")), body = (vars.render(text, v)) }
      end
    end
  end
  table.sort(out, function(a, b)
    return a.rel < b.rel
  end)
  return out
end

--- Renders each template into the cache so the picker previews it, and says which file to show per template
---@return table<string, string>
local function previews()
  local base = vim.fn.stdpath "cache" .. "/rustsetup-new"
  local out = {}
  for _, t in ipairs(M.TEMPLATES) do
    for _, f in ipairs(M.files(t.id, { name = "app", edition = "2024" })) do
      local path = ("%s/%s/%s"):format(base, t.id, f.rel)
      vim.fn.mkdir(vim.fs.dirname(path), "p")
      local fh = io.open(path, "w")
      if fh then
        fh:write(f.body)
        fh:close()
      end
      if not out[t.id] and f.rel:match "%.rs$" then
        out[t.id] = path
      end
    end
  end
  return out
end

--- The line of cargo's output worth showing: its error, else the first line with content
---@param res { code: integer, stdout?: string, stderr?: string }
---@return string?
function M.error_line(res)
  local out = (res.stderr or "") .. "\n" .. (res.stdout or "")
  return out:match "error:[^\n]*" or out:match "[^\n%s][^\n]*"
end

--- Runs cargo (synchronously on purpose: `cargo new` takes a moment and never builds); the seam tests replace
---@param argv string[]
---@return { code: integer, stdout?: string, stderr?: string }
function M.spawn(argv)
  if vim.fn.executable(argv[1]) ~= 1 then
    return { code = 127, stderr = argv[1] .. " is not installed" }
  end
  return vim.system(argv, { text = true }):wait()
end

--- Creates `target` (cargo new + the template's files) and opens it.
---@param template string
---@param target string?
function M.make(template, target)
  if not target then
    return
  end
  if vim.uv.fs_stat(target) then
    return log.warn("Rust: it already exists: " .. vim.fn.fnamemodify(target, ":~"))
  end
  vim.fn.mkdir(vim.fs.dirname(target), "p")
  local res = M.spawn(M.cargo_args(template, target))
  if res.code ~= 0 then
    return log.warn("Rust: cargo new failed: " .. (M.error_line(res) or ("exit " .. res.code)))
  end
  local cargo = project.read(target .. "/Cargo.toml") or ""
  local v = {
    name = vars.name(cargo) or vim.fs.basename(target),
    edition = vars.edition(cargo) or "2024",
  }
  for _, f in ipairs(M.files(template, v)) do
    local path = target .. "/" .. f.rel
    vim.fn.mkdir(vim.fs.dirname(path), "p")
    local fh = assert(io.open(path, "w"))
    fh:write(f.body)
    fh:close()
  end
  vim.cmd.cd(vim.fn.fnameescape(target))
  vim.cmd.edit(vim.fn.fnameescape(target .. "/" .. M.entry(template)))
  local what = template == "lib" and "" or ", <leader>rr runs it and <leader>rD debugs it"
  log.info(("Rust: created %s%s. <leader>rS sets it up"):format(vim.fn.fnamemodify(target, ":~"), what))
end

--- The flow: pick a template, ask the name or path, create it
---@param opts? { dir?: string }
function M.create(opts)
  opts = opts or {}
  local cwd = opts.dir or vim.fn.getcwd()
  local modal = require "utils.modal"
  local shown = previews()
  require("tasks.picker").choose(vim.tbl_map(function(t)
    return { label = t.label, desc = t.desc, path = shown[t.id], value = t }
  end, M.TEMPLATES), { title = "New Rust project", preview = true }, function(t)
    modal.input({
      { { "Name or path of the project", modal.hl.muted } },
      { { "It goes in ", modal.hl.muted }, { vim.fn.fnamemodify(cwd, ":~"), modal.hl.folder } },
    }, { title = "New Rust project · " .. t.label, confirm = "Create" }, function(text)
      M.make(t.id, M.target(cwd, text))
    end)
  end)
end

return M
