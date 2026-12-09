-- Tests of the terminal-theme providers (nvim/lua/appearance): Herdr App resolution and source selection.
-- Hermetic: a throwaway state directory and temp homes; no plugins, no network.
--   XDG_STATE_HOME=$(mktemp -d) nvim -u NONE --headless -c "luafile scripts/test-appearance.lua"
local root = vim.env.AGENT_TEST_ROOT or vim.fn.getcwd()
vim.opt.rtp:prepend(root .. "/nvim")
package.path = root .. "/nvim/lua/?.lua;" .. root .. "/nvim/lua/?/init.lua;" .. package.path
vim.g.base46_cache = vim.fn.stdpath("data") .. "/base46/"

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

local function tmpdir()
  local d = vim.fn.tempname()
  vim.fn.mkdir(d, "p")
  return d
end

local function write(path, text)
  vim.fn.mkdir(vim.fn.fnamemodify(path, ":h"), "p")
  local f = io.open(path, "w")
  f:write(text)
  f:close()
end

local function reset_marker()
  pcall(vim.fn.delete, vim.g.base46_cache .. "appearance.json")
end

-- ── 1. Herdr App preset resolution ──────────────────────────────────────────
local herdr = require "appearance.herdr_app"
local home = tmpdir()
vim.env.HERDR_APP_HOME = home
vim.env.HC_TERMINAL_SOCKET = "test-socket"
write(home .. "/settings.json", '{"appearance":"dark"}')
write(home .. "/shared.json", '{"layout":"main"}')
write(home .. "/layouts/main.json", '{"theme":"graphite"}')

reset_marker()
local loaded = herdr.load()
ok("herdr: load succeeds", loaded ~= nil)
eq("herdr: graphite background", loaded.palette.background, "#17191d")
eq("herdr: graphite foreground", loaded.palette.foreground, "#d2d4d9")
eq("herdr: 16 ansi", #loaded.palette.ansi, 16)
eq("herdr: source id", herdr.source_id(), "herdr-app")

-- ── 2. active theme name precedence: .state overrides layout ─────────────────
write(home .. "/layouts/.state/main.json", '{"theme":"ink"}')
package.loaded["appearance.herdr_app"] = nil
herdr = require "appearance.herdr_app"
reset_marker()
eq("herdr: state override wins", herdr.active_theme_name(), "ink")
vim.fn.delete(home .. "/layouts/.state/main.json", "rf")

-- ── 3. theme file + colors overrides ────────────────────────────────────────
local home2 = tmpdir()
vim.env.HERDR_APP_HOME = home2
write(home2 .. "/settings.json", '{"appearance":"dark","colors":{"background":"#000000","ansi0":"#111111"}}')
write(home2 .. "/shared.json", '{"layout":"main"}')
write(home2 .. "/layouts/main.json", '{"theme":"mytheme","colors":{"ansi1":"#222222"}}')
write(home2 .. "/themes/mytheme.json", '{"background":"#abcdef","foreground":"#123456","selection":"#654321","ansi":["#aaaaaa","#bbbbbb","#cccccc","#dddddd","#eeeeee","#ffffff","#123456","#654321","#999999","#888888","#777777","#666666","#555555","#444444","#333333","#222222"]}')

package.loaded["appearance.herdr_app"] = nil
herdr = require "appearance.herdr_app"
reset_marker()
local loaded2 = herdr.load()
eq("herdr: theme file background overridden by settings", loaded2.palette.background, "#000000")
eq("herdr: ansi0 from settings override", loaded2.palette.ansi[1], "#111111")
eq("herdr: ansi1 from layout override", loaded2.palette.ansi[2], "#222222")
eq("herdr: foreground from file", loaded2.palette.foreground, "#123456")

-- ── 4. available() gating ────────────────────────────────────────────────────
vim.env.HC_TERMINAL_SOCKET = ""
package.loaded["appearance.herdr_app"] = nil
herdr = require "appearance.herdr_app"
ok("herdr: unavailable without HC socket", not herdr.available())
vim.env.HC_TERMINAL_SOCKET = "test-socket"
vim.env.HERDR_APP_HOME = home2
ok("herdr: available with HC socket + settings", herdr.available())

-- ── 5. source selection ──────────────────────────────────────────────────────
vim.env.HERDR_APP_HOME = home
vim.env.HC_TERMINAL_SOCKET = "test-socket"
package.loaded["appearance.herdr_app"] = nil
package.loaded["appearance.source"] = nil
local source = require "appearance.source"
ok("source: picks herdr-app when available (auto)", source.label() == "Herdr App")

-- force alacritty
vim.env.HC_TERMINAL_SOCKET = ""
local settings = require "core.settings"
settings.theme.terminal.source = "alacritty"
package.loaded["appearance.source"] = nil
source = require "appearance.source"
ok("source: forced alacritty", source.label() == "Alacritty")

settings.theme.terminal.source = "auto"
vim.env.HC_TERMINAL_SOCKET = "test-socket"

-- ── 6. {light,dark} theme choice ─────────────────────────────────────────────
local home3 = tmpdir()
vim.env.HERDR_APP_HOME = home3
write(home3 .. "/settings.json", '{"appearance":"dark"}')
write(home3 .. "/shared.json", '{"layout":"main"}')
write(home3 .. "/layouts/main.json", '{"theme":{"light":"paper","dark":"moss"}}')
package.loaded["appearance.herdr_app"] = nil
herdr = require "appearance.herdr_app"
reset_marker()
eq("herdr: dark half chosen", herdr.active_theme_name(), "moss")

vim.env.HERDR_APP_HOME = home
vim.env.HC_TERMINAL_SOCKET = "test-socket"

print(("ALL OK (%d checks)"):format(total - fails))
if fails > 0 then
  print("FAILURES: " .. fails)
end