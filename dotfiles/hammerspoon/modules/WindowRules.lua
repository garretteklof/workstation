----------------------------------------------------------
-- 🪟 WindowRules Module
-- Enforces global window behaviors
----------------------------------------------------------
local Notify = require("utils.notify")
local machine = require("utils.machine")

local M = {}

----------------------------------------------------------
-- Move a window to main screen and center
-- with optional size + visual compensation
----------------------------------------------------------
local function moveToMain(win, opts)
  if not (win and win:isStandard()) then return end

  local main = hs.screen.primaryScreen()
  if not main then return end

  opts = opts or {}

  local sf = main:frame()

  local factor = opts.factor or 0.4
  local w = sf.w * factor
  local h = sf.h * factor

  ----------------------------------------------------------
  -- Fine tuning
  ----------------------------------------------------------
  local xOffset = opts.x or 0
  local yOffset = opts.y or 0
  local heightBoost = opts.heightBoost or 0

  local x = sf.x + (sf.w - w) / 2 + xOffset
  local y = sf.y + (sf.h - (h + heightBoost)) / 2 + yOffset

  win:setFrame({
    x = x,
    y = y,
    w = w,
    h = h + heightBoost,
  })
end

----------------------------------------------------------
-- Per-app layout preferences
----------------------------------------------------------
local appLayouts = {
  ["System Settings"] = {
    factor = 0.42,
    x = 180,
    heightBoost = 100,
  },

  ["App Store"] = {
    factor = 0.32,
    x = 40,
    heightBoost = 260,
  },
}

----------------------------------------------------------
-- Finder:
-- Only compact/center Finder on desktop profile
----------------------------------------------------------
if machine.isDesktop() then
  appLayouts["Finder"] = {
    factor = 0.30,
  }
else
  hs.printf(
    "[HS] 🪟 Skipping Finder resize — laptop profile detected"
  )
end

----------------------------------------------------------
-- Subscribe window creation events
----------------------------------------------------------
for app, opts in pairs(appLayouts) do
  local filter = hs.window.filter.new(app)

  filter:subscribe(
    hs.window.filter.windowCreated,
    function(win)
      hs.timer.doAfter(0.25, function()
        moveToMain(win, opts)
      end)
    end
  )
end

----------------------------------------------------------
-- Notify + export
----------------------------------------------------------
Notify.info(
  string.format(
    "%s WindowRules active (%s)",
    machine.icon(),
    machine.profile()
  ),
  1.2
)

return M