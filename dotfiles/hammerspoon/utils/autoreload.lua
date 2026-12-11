----------------------------------------------------------
-- 🔁 AutoReload Utility
-- Watches config and utils/modules folders for changes
----------------------------------------------------------
-- Avoid recursive require loop
local ok, Notify = pcall(function() return require("utils.notify") end)
if not ok then
  -- fallback if Notify not ready
  Notify = { info = hs.alert.show }
end

local M = {}
local reloadTimer

local function reloadConfig(files)
  local shouldReload = false
  for _, file in ipairs(files) do
    if file:match("%.lua$") then
      shouldReload = true
      break
    end
  end
  if not shouldReload then return end

  if reloadTimer then reloadTimer:stop() end
  reloadTimer = hs.timer.doAfter(0.5, function()
    Notify.info("🔄 Reloading Hammerspoon…", 1.2)
    hs.printf("[HS] Auto-reload triggered at %s", os.date("%H:%M:%S"))
    hs.reload()
  end)
end

-- Keep watchers alive globally to prevent GC
M.watchers = {
  hs.pathwatcher.new(hs.configdir, reloadConfig),
  hs.pathwatcher.new(hs.configdir .. "/modules", reloadConfig),
  hs.pathwatcher.new(hs.configdir .. "/utils", reloadConfig),
}

for _, w in ipairs(M.watchers) do w:start() end

return M