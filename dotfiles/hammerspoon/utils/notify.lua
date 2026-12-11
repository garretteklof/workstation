----------------------------------------------------------
-- 💬 Notify Utility
-- Clean, centered, slightly larger stock-style alerts
----------------------------------------------------------
local M = {}

local baseStyle = {
  textSize = 20,
  radius = 12,
  atScreenEdge = 0, -- centered
  fadeInDuration = 0.10,
  fadeOutDuration = 0.25,
  strokeWidth = 1.2,
  fillColor = { white = 0.10, alpha = 0.93 },
  strokeColor = { white = 1, alpha = 0.25 },
  textColor = { white = 1 },
  textFont = "SF Pro Display",
  textStyle = "semibold",
  padding = 24,
}

local function show(msg, duration, icon)
  local prefix = icon and (icon .. " ") or ""
  return hs.alert.show(prefix .. msg, baseStyle, hs.screen.mainScreen(), duration or 1.6)
end

function M.ok(msg, d)     return show(msg, d, "✅") end
function M.info(msg, d)   return show(msg, d, "💬") end
function M.warn(msg, d)   return show(msg, d, "⚠️") end
function M.error(msg, d)  return show(msg, d, "❌") end
function M.custom(msg, d, icon) return show(msg, d, icon) end

-- Optional console logging
local function timestamp() return os.date("%H:%M:%S") end
for k, fn in pairs(M) do
  if type(fn) == "function" and k ~= "custom" then
    local orig = fn
    M[k] = function(msg, d)
      hs.printf("[Notify %s %s] %s", timestamp(), k:upper(), msg)
      return orig(msg, d)
    end
  end
end

return M