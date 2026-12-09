-- ── Which terminal to inherit from ─────────────────────────────────────────────
-- "terminal" theme: Alacritty by default, the Herdr App when running inside it.
local settings = require "core.settings"

local M = {}

local function alacritty()
  return require "appearance.alacritty"
end

local function herdr_app()
  return require "appearance.herdr_app"
end

function M.current()
  local source = settings.theme.terminal.source or "auto"
  if source == "alacritty" then
    return alacritty()
  end
  if source == "herdr-app" then
    return herdr_app()
  end
  -- auto
  if herdr_app().available() then
    return herdr_app()
  end
  return alacritty()
end

function M.label()
  if M.current() == herdr_app() then
    return "Herdr App"
  end
  return "Alacritty"
end

function M.source_id()
  return M.current().source_id()
end

function M.load()
  return M.current().load()
end

function M.signature()
  return M.current().signature()
end

function M.unchanged(sig)
  return M.current().unchanged(sig)
end

function M.prime(sig)
  return M.current().prime(sig)
end

function M.reset()
  return M.current().reset()
end

function M.is_stale()
  return M.current().is_stale()
end

function M.is_dark()
  local m = M.current()
  if type(m.is_dark) == "function" then
    return m.is_dark()
  end
  return true
end

return M