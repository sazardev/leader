-- ── Reading the Herdr App theme ───────────────────────────────────────────────
-- Inside the Herdr App, terminal panes are painted from the app's own theme
-- (~/.config/herdr-app/themes/*.json or the built-in presets graphite/ink/moss/paper),
-- NOT from Alacritty. This module exposes the same shape as appearance.alacritty
-- so the "terminal" theme can inherit from it.
local M = {}

local function read_json(path)
  local f = io.open(path, "r")
  if not f then
    return nil
  end
  local ok, data = pcall(vim.json.decode, f:read "*a")
  f:close()
  if not ok or type(data) ~= "table" then
    return nil
  end
  return data
end

local function stamp(path)
  local stat = vim.uv.fs_stat(path)
  return stat and ("%d.%d:%d"):format(stat.mtime.sec, stat.mtime.nsec, stat.size) or ""
end

local function normalize(value)
  if type(value) ~= "string" then
    return nil
  end
  local hex = value:match "^#?(%x%x%x%x%x%x)"
  return hex and "#" .. hex:lower() or nil
end

local function expand(path)
  return vim.fs.normalize(path)
end

function M.home()
  local env = vim.env.HERDR_APP_HOME
  if env and env ~= "" then
    return expand(env)
  end
  return expand "~/.config/herdr-app"
end

function M.available()
  if not (vim.env.HC_TERMINAL_SOCKET and vim.env.HC_TERMINAL_SOCKET ~= "") then
    return false
  end
  return vim.uv.fs_stat(M.home() .. "/settings.json") ~= nil
end

local function system_is_dark()
  if vim.fn.has("win32") == 1 or vim.fn.has("win64") == 1 then
    local out = vim.fn.system({ "reg", "query", "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize", "/v", "AppsUseLightTheme" })
    local val = tostring(out):match("AppsUseLightTheme%s+REG_DWORD%s+(0x%x+)")
    if val then
      local n = tonumber(val)
      if n then
        return n == 0
      end
    end
    return true
  end
  if vim.fn.has("unix") == 1 then
    local out = vim.fn.system({ "gsettings", "get", "org.gnome.desktop.interface", "color-scheme" })
    if tostring(out):find("prefer%-light") then
      return false
    end
    if tostring(out):find("prefer%-dark") then
      return true
    end
  end
  return true
end

function M.is_dark()
  local s = read_json(M.home() .. "/settings.json")
  local appearance = s and s.appearance
  if appearance == "light" then
    return false
  end
  if appearance == "dark" then
    return true
  end
  -- "system" or unset: follow the OS
  return system_is_dark()
end

-- Built-in presets, copied verbatim from herdr-app/src/settings.rs (Palette).
local PRESETS = {
  graphite = {
    background = 0x17191d,
    foreground = 0xd2d4d9,
    selection = 0x394454,
    ansi = { 0x45484f, 0xdc8c95, 0xa6bd91, 0xd8be87, 0x96b2d7, 0xb5a2ce, 0x8cbdc3, 0xd2d4d9, 0x818793, 0xf0a5ad, 0xbad5a2, 0xead2a1, 0xb0cbef, 0xcbb7e6, 0xa4d5db, 0xf0f0f2 },
  },
  ink = {
    background = 0x111720,
    foreground = 0xcdd6e4,
    selection = 0x344861,
    ansi = { 0x414b5a, 0xe58c9a, 0x89c5aa, 0xd9be82, 0x91b6ee, 0xb9a0e2, 0x85c4d0, 0xcdd6e4, 0x7f91a7, 0xf5a5b2, 0xa5dec3, 0xedd39c, 0xaccbfa, 0xd0b7f4, 0xa0dce5, 0xf0f5fc },
  },
  moss = {
    background = 0x151c19,
    foreground = 0xcdd7ce,
    selection = 0x354a40,
    ansi = { 0x435248, 0xdf978d, 0xa0c4a2, 0xd4bc8b, 0x99b9cd, 0xbba4c8, 0x8bbdb5, 0xcdd7ce, 0x82968a, 0xf1afa3, 0xb8dab9, 0xe9d2a5, 0xb1d0e2, 0xd1bddc, 0xa4d6ca, 0xeff5ee },
  },
  paper = {
    background = 0xffffff,
    foreground = 0x25272c,
    selection = 0xcfdcf5,
    ansi = { 0x25272c, 0xc62a2a, 0x1a7f37, 0x8f5d00, 0x1f62d0, 0x7a45c8, 0x0f6f74, 0x5f6068, 0x7b7e87, 0xd1242f, 0x1f883d, 0x9a6700, 0x0969da, 0x8250df, 0x1b7c83, 0x111214 },
  },
}

local function hex(n)
  return ("#%06x"):format(n)
end

local function to_palette(p, overrides)
  overrides = overrides or {}
  local bg = p.background
  if overrides.background then
    bg = tonumber((normalize(overrides.background) or ""):gsub("#", ""), 16) or bg
  end
  local fg = p.foreground
  if overrides.terminal_foreground then
    fg = tonumber((normalize(overrides.terminal_foreground) or ""):gsub("#", ""), 16) or fg
  end
  local selection = p.selection
  if overrides.selection then
    selection = tonumber((normalize(overrides.selection) or ""):gsub("#", ""), 16) or selection
  end
  local ansi = {}
  for i = 1, 16 do
    local v = p.ansi[i]
    local key = "ansi" .. (i - 1)
    if overrides[key] then
      local n = tonumber((normalize(overrides[key]) or ""):gsub("#", ""), 16)
      if n then
        v = n
      end
    end
    ansi[i] = hex(v)
  end
  return {
    background = hex(bg),
    foreground = hex(fg),
    selection = hex(selection),
    cursor = hex(p.cursor or fg),
    ansi = ansi,
  }
end

local function read_layout_name()
  local shared = read_json(M.home() .. "/shared.json")
  local name = shared and shared.layout
  if type(name) ~= "string" or name == "" then
    name = "main"
  end
  return name
end

local function theme_choice_name(choice, dark)
  if type(choice) == "string" then
    return choice
  end
  if type(choice) == "table" then
    if dark then
      return choice.dark or choice.light
    end
    return choice.light or choice.dark
  end
  return nil
end

function M.active_theme_name()
  local dark = M.is_dark()
  local layout_name = read_layout_name()
  local home = M.home()

  local state = read_json(home .. "/layouts/.state/" .. layout_name .. ".json")
  local name = state and theme_choice_name(state.theme, dark)
  if not name then
    local layout = read_json(home .. "/layouts/" .. layout_name .. ".json")
    name = layout and theme_choice_name(layout.theme, dark)
  end
  if not name then
    local settings = read_json(home .. "/settings.json")
    name = settings and theme_choice_name(settings.theme, dark)
  end
  if not name then
    name = dark and "graphite" or "paper"
  end
  return name
end

function M.resolve(name, overrides)
  local preset = PRESETS[name]
  local p
  if preset then
    p = {
      background = preset.background,
      foreground = preset.foreground,
      selection = preset.selection,
      cursor = nil,
      ansi = preset.ansi,
    }
  else
    local f = read_json(M.home() .. "/themes/" .. name .. ".json")
    if not f then
      error("herdr-app theme not found: " .. name)
    end
    local ansi = {}
    for i = 1, 16 do
      ansi[i] = tonumber((normalize(f.ansi[i]) or ""):gsub("#", ""), 16) or 0
    end
    p = {
      background = tonumber((normalize(f.background) or ""):gsub("#", ""), 16) or 0,
      foreground = tonumber((normalize(f.foreground) or ""):gsub("#", ""), 16) or 0,
      selection = tonumber((normalize(f.selection) or ""):gsub("#", ""), 16) or 0,
      cursor = f.cursor and tonumber((normalize(f.cursor) or ""):gsub("#", ""), 16) or nil,
      ansi = ansi,
    }
  end
  return to_palette(p, overrides)
end

local function layout_name()
  return read_layout_name()
end

local function config_files(name)
  local home = M.home()
  local ln = layout_name()
  local files = {}
  local function add(path)
    if vim.uv.fs_stat(path) then
      files[#files + 1] = { path = path, stamp = stamp(path) }
    end
  end
  add(home .. "/settings.json")
  add(home .. "/shared.json")
  add(home .. "/layouts/" .. ln .. ".json")
  add(home .. "/layouts/.state/" .. ln .. ".json")
  if not PRESETS[name] then
    add(home .. "/themes/" .. name .. ".json")
  end
  return files
end

local function build_overrides()
  local home = M.home()
  local ln = layout_name()
  local settings = read_json(home .. "/settings.json") or {}
  local layout = read_json(home .. "/layouts/" .. ln .. ".json") or {}
  local state = read_json(home .. "/layouts/.state/" .. ln .. ".json") or {}
  local colors = {}
  for k, v in pairs(settings.colors or {}) do
    colors[k] = v
  end
  for k, v in pairs(layout.colors or {}) do
    colors[k] = v
  end
  for k, v in pairs(state.colors or {}) do
    colors[k] = v
  end
  return colors
end

-- cache + compiled marker
local cache
local last_check

function M.files_of(signature)
  local files = {}
  for entry in signature:gmatch "[^|]+" do
    local path, recorded = entry:match "^(.*):(%-?%d+%.%d+:%d+)$"
    if not path then
      path, recorded = entry:match "^(.*):()$"
      recorded = ""
    end
    if path then
      files[#files + 1] = { path = path, stamp = recorded }
    end
  end
  return files
end

function M.unchanged(signature)
  local now = vim.uv.now()
  if last_check and last_check.signature == signature and now - last_check.at < 500 then
    return last_check.result
  end
  local result = true
  for _, f in ipairs(M.files_of(signature)) do
    if stamp(f.path) ~= f.stamp then
      result = false
      break
    end
  end
  if #M.files_of(signature) == 0 then
    result = false
  end
  last_check = { signature = signature, result = result, at = now }
  return result
end

function M.prime(signature)
  -- no-op beyond storing; watched files derived from signature
end

function M.reset()
  cache = nil
  last_check = nil
end

function M.load()
  if cache then
    return cache
  end
  local state_mod = require "appearance.state"
  local compiled = state_mod.read_compiled()
  if
    compiled.palette
    and compiled.signature
    and compiled.source == "herdr-app"
    and compiled.dark == M.is_dark()
    and M.unchanged(compiled.signature)
  then
    cache = {
      palette = compiled.palette,
      config = compiled.config,
      theme_file = compiled.theme_file,
      files = M.files_of(compiled.signature),
      signature = compiled.signature,
      source = "herdr-app",
      dark = compiled.dark,
    }
    return cache
  end

  local name = M.active_theme_name()
  local overrides = build_overrides()
  local palette = M.resolve(name, overrides)
  local files = config_files(name)
  local signature = table.concat(
    vim.tbl_map(function(f)
      return f.path .. ":" .. f.stamp
    end, files),
    "|"
  )
  local theme_file = nil
  if not PRESETS[name] then
    theme_file = M.home() .. "/themes/" .. name .. ".json"
  end
  cache = {
    palette = palette,
    config = M.home() .. "/settings.json",
    theme_file = theme_file,
    files = files,
    signature = signature,
    source = "herdr-app",
    dark = M.is_dark(),
  }
  return cache
end

function M.signature()
  M.reset()
  local loaded = M.load()
  return loaded and loaded.signature or nil
end

function M.is_stale()
  local files = cache and cache.files
  if not files then
    local compiled = require("appearance.state").read_compiled()
    if compiled and compiled.source == "herdr-app" then
      files = M.files_of(compiled.signature)
    end
  end
  if not files or #files == 0 then
    return false
  end
  for _, file in ipairs(files) do
    if stamp(file.path) ~= file.stamp then
      return true
    end
  end
  return false
end

function M.source_id()
  return "herdr-app"
end

return M