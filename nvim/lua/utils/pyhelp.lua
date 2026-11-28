-- ── Python documentation on K ───────────────────────────────────────────────
-- basedpyright's hover on numpy/pandas only reports the stub's type (e.g.
-- `exp: _UFunc_Nin1_Nout1[...]`): the stubs carry no docstrings. Ask the project's
-- interpreter for the real one with inspect.getdoc and show it in a float.
local M = {}

local py = require "utils.python"

local SCRIPT = [[
import importlib, inspect, sys
name = sys.argv[1]
parts = name.split(".")
try:
    obj = importlib.import_module(parts[0])
    for part in parts[1:]:
        obj = getattr(obj, part)
except Exception as error:
    print("No documentation for " + name + ": " + str(error))
    raise SystemExit(0)
print("## " + name)
try:
    print("`" + str(inspect.signature(obj)) + "`")
except Exception:
    pass
print(inspect.getdoc(obj) or "No docstring available")
]]

--- The dotted symbol under the cursor: `exp` → `np.exp`, `head` → `obj.head`
---@return string?
function M.symbol()
  local line = vim.api.nvim_get_current_line()
  local word = vim.fn.expand "<cword>"
  if word == "" then
    return nil
  end
  local at = vim.fn.col "." - 1
  local from, to = line:find(word, 1, true)
  while from and to and at >= to do
    from, to = line:find(word, to + 1, true)
  end
  if not from then
    return word
  end
  local symbol, rest = word, line:sub(1, from - 1)
  while true do
    local qualifier = rest:match("([%w_]+)%.$")
    if not qualifier then
      break
    end
    symbol = qualifier .. "." .. symbol
    rest = rest:sub(1, #rest - #qualifier - 1)
  end
  return symbol
end

local ALIASES = { np = "numpy", pd = "pandas", plt = "matplotlib.pyplot", sns = "seaborn", sp = "scipy" }

--- The module a dotted symbol starts from, resolving the aliases imported in this buffer
---@param symbol string
---@return string, boolean? -- module path and whether it came from an import/alias
function M.module(symbol)
  local alias = symbol:match "^([^%.]+)"
  for _, line in ipairs(vim.api.nvim_buf_get_lines(0, 0, -1, false)) do
    local mod, as = line:match "^%s*import%s+([%w_%.]+)%s+as%s+([%w_]+)"
    if as == alias then
      return mod, true
    end
    local origin, name, renamed = line:match "^%s*from%s+([%w_%.]+)%s+import%s+([%w_]+)%s+as%s+([%w_]+)"
    if renamed == alias then
      return origin .. "." .. name, true
    end
    local source, imported = line:match "^%s*from%s+([%w_%.]+)%s+import%s+([%w_]+)%s*$"
    if imported == alias then
      return source .. "." .. imported, true
    end
  end
  return ALIASES[alias] or alias, ALIASES[alias] ~= nil
end

--- The same symbol with the real module name: `np.exp` → `numpy.exp`
---@param symbol string
---@return string
function M.resolved(symbol)
  local module = M.module(symbol)
  local attrs = symbol:match "^[^%.]+%.(.+)$"
  return attrs and (module .. "." .. attrs) or module
end

local state = { win = nil, buf = nil, full = false }

local function geometry(full, width, height)
  if full then
    return {
      relative = "editor",
      width = vim.o.columns - 2,
      height = vim.o.lines - 4,
      row = 1,
      col = 1,
      border = "rounded",
      zindex = 60,
    }
  end
  return {
    relative = "editor",
    width = width,
    height = height,
    row = math.max(0, math.floor((vim.o.lines - height) / 2)),
    col = math.max(0, math.floor((vim.o.columns - width) / 2)),
    border = "rounded",
    zindex = 60,
  }
end

local function close()
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_win_close(state.win, true)
  end
  state.win, state.buf = nil, nil
end

--- Show the documentation in its own window: `f` full screen, `y` copy all, `q` close
---@param lines string[]
---@param symbol string
function M.open(lines, symbol)
  close()
  local buf = vim.api.nvim_create_buf(false, true)
  local content = vim.list_extend(vim.deepcopy(lines), {
    "",
    "──────────────────────────────",
    "q close · f full screen · y copy all · " .. symbol,
  })
  vim.api.nvim_buf_set_lines(buf, 0, -1, false, content)
  vim.bo[buf].filetype = "markdown"
  vim.bo[buf].buftype = "nofile"
  vim.bo[buf].bufhidden = "wipe"
  vim.bo[buf].modifiable = false
  local width = math.min(vim.o.columns - 8, 100)
  local height = math.min(vim.o.lines - 8, math.max(8, #content + 1))
  state.full = false
  state.win = vim.api.nvim_open_win(buf, true, geometry(false, width, height))
  state.buf = buf
  vim.wo[state.win].wrap = true
  vim.wo[state.win].spell = false
  vim.wo[state.win].number = false
  vim.wo[state.win].relativenumber = false
  vim.wo[state.win].signcolumn = "no"
  vim.wo[state.win].foldcolumn = "0"

  vim.keymap.set("n", "q", close, { buffer = buf, desc = "Close Python docs" })
  vim.keymap.set("n", "<Esc>", close, { buffer = buf, desc = "Close Python docs" })
  vim.keymap.set("n", "f", function()
    state.full = not state.full
    vim.api.nvim_win_set_config(state.win, geometry(state.full, width, height))
  end, { buffer = buf, desc = "Toggle full screen docs" })
  local function copy_all()
    vim.fn.setreg("+", table.concat(content, "\n"))
    vim.notify("Python docs copied to clipboard (" .. symbol .. ")")
  end
  vim.keymap.set("n", "y", copy_all, { buffer = buf, desc = "Copy all documentation" })
  vim.keymap.set("n", "<C-c>", copy_all, { buffer = buf, desc = "Copy all documentation" })
end

--- Prose only: no code examples, no fenced blocks, no duplicated signature
---@param text string
---@return string
function M.clean(text)
  local out, examples, fence = {}, false, false
  for _, raw in ipairs(vim.split(text, "\n", { plain = true })) do
    local line = raw:gsub("&nbsp;", " "):gsub("%s+$", "")
    local stripped = vim.trim(line)
    if stripped:lower():match "^examples?$" then
      examples = true
    end
    if not examples then
      if stripped:sub(1, 3) == "```" then
        fence = not fence
      elseif not fence
        and not stripped:match "^>>>"
        and not stripped:match "^%.%.%."
        and not stripped:match "^`"
        and not stripped:match("^[%w_%.]+%(.+%)$")
        and not stripped:match("^%-+$") then
        out[#out + 1] = line
      end
    end
  end
  while #out > 0 and vim.trim(out[#out]) == "" do
    table.remove(out)
  end
  return table.concat(out, "\n")
end

--- Plain text out of an LSP hover result (MarkupContent, MarkedString[] or string)
---@param contents any
---@return string?
function M.hover_text(contents)
  if type(contents) == "string" then
    return contents
  end
  if type(contents) ~= "table" then
    return nil
  end
  if type(contents.value) == "string" then
    return contents.value
  end
  local parts = {}
  for _, item in ipairs(contents) do
    if type(item) == "string" then
      parts[#parts + 1] = item
    elseif type(item.value) == "string" then
      parts[#parts + 1] = item.value
    end
  end
  return #parts > 0 and table.concat(parts, "\n") or nil
end

--- The LSP hover at the cursor (basedpyright resolves methods on local variables)
---@return string?
function M.lsp_doc()
  local bufnr = vim.api.nvim_get_current_buf()
  local row, col = unpack(vim.api.nvim_win_get_cursor(0))
  local params = {
    textDocument = { uri = vim.uri_from_bufnr(bufnr) },
    position = { line = row - 1, character = col },
  }
  local ok, responses = pcall(vim.lsp.buf_request_sync, bufnr, "textDocument/hover", params, 3000)
  if not ok or not responses then
    return nil
  end
  for _, response in pairs(responses) do
    local text = M.hover_text(response.result and response.result.contents)
    if text and text ~= "" then
      return text
    end
  end
end

--- Resolve the docstring of the symbol under the cursor in a float
function M.show()
  local symbol = M.symbol()
  if not symbol then
    return require("utils.log").info "Python: no symbol under the cursor"
  end
  local module, imported = M.module(symbol)
  if not imported then
    -- a local variable: basedpyright knows its type and may have the method's docstring
    local doc = M.lsp_doc()
    if doc and doc ~= "" then
      return M.open(vim.split(M.clean(doc), "\n", { plain = true }), symbol)
    end
    if not symbol:find "%." then
      return vim.lsp.buf.hover()
    end
  end
  local exe = py.venv_python(py.root()) or vim.fn.exepath "python3" or vim.fn.exepath "python"
  if not exe or exe == "" then
    return require("utils.log").warn "Python: no interpreter found"
  end
  vim.system({ exe, "-c", SCRIPT, module == symbol and symbol or M.resolved(symbol) }, { text = true }, function(result)
    local text = (result.stdout or "") .. (result.stderr or "")
    if text == "" then
      text = "No documentation found for " .. symbol
    elseif text:find "No documentation for" and not imported then
      text = text .. "\nLocal variable? Use `gK` for the LSP hover."
    end
    vim.schedule(function()
      M.open(vim.split(M.clean(text), "\n", { plain = true }), symbol)
    end)
  end)
end

return M
