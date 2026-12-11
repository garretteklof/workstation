----------------------------------------------------------
-- 🚀 Hammerspoon Launcher (Modular, Clean, Reliable)
----------------------------------------------------------

-- Extend Lua search path for modules + utils
package.path = table.concat({
  hs.configdir .. "/?.lua",
  hs.configdir .. "/?/init.lua",
  hs.configdir .. "/modules/?.lua",
  hs.configdir .. "/modules/?/init.lua",
  hs.configdir .. "/utils/?.lua",
  hs.configdir .. "/utils/?/init.lua",
  package.path,
}, ";")

----------------------------------------------------------
-- 💬 Load Notify + AutoReload early
----------------------------------------------------------
local Notify = require("utils.notify")
local AutoReload = require("utils.autoreload")

----------------------------------------------------------
-- 🧱 Load Modules (WindowRules + LayoutManager)
----------------------------------------------------------
local ok, err = pcall(function()
  require("WindowRules")
  require("LayoutManager")
    require("Caffeinate")
end)

if not ok then
  Notify.error("💥 Module load failed:\n" .. tostring(err), 4)
else
  Notify.ok("🪄 Hammerspoon ready!", 1.6)
end

----------------------------------------------------------
-- ⌨️ Global Hotkeys
----------------------------------------------------------
local hyper = {"ctrl", "alt", "shift", "cmd"}

-- Manual reload hotkey
hs.hotkey.bind(hyper, "H", function()
  hs.reload()
end)

hs.printf("[HS] Loaded at %s", os.date("%H:%M:%S"))