-- ── What the Rust presets are filled with ────────────────────────────────────
-- Read from the project, never asked: the crate name and edition from Cargo.toml, its MSRV when it declares one, and
-- the binary (the crate's name). The pure parts take text and names, `collect` reads the disk.
local M = {}

---@param text string  Cargo.toml
---@return string?     the [package] name
function M.name(text)
  return text:match '%[package%][^%[]-\nname%s*=%s*"([^"]+)"'
end

---@param text string
---@return string?     the edition
function M.edition(text)
  return text:match 'edition%s*=%s*"(%d+)"'
end

---@param text string
---@return string?     rust-version
function M.msrv(text)
  return text:match 'rust%-version%s*=%s*"([^"]+)"'
end

---@param path string
---@return string?
local function read(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local text = f:read "*a"
  f:close()
  return text
end

---@class RustVars
---@field name string
---@field binary string
---@field edition string
---@field msrv string?

--- Everything the presets use, for the crate at `root`
---@param root string
---@return RustVars
function M.collect(root)
  local cargo = read(root .. "/Cargo.toml") or ""
  local name = M.name(cargo) or vim.fs.basename(root)
  return { name = name, binary = name, edition = M.edition(cargo) or "2021", msrv = M.msrv(cargo) }
end

--- Fills `{{name}}`. Returns the text and the placeholders nobody knew
---@param text string
---@param vars table<string, string>
---@return string text, string[] unknown
function M.render(text, vars)
  local unknown = {}
  local out = text:gsub("{{(%w+)}}", function(name)
    if vars[name] then
      return vars[name]
    end
    unknown[#unknown + 1] = name
    return nil
  end)
  return out, unknown
end

return M
