----------------------------------------------------------
-- 🖥️ Machine Utils
----------------------------------------------------------
local M = {}

local hostname = (hs.host.localizedName() or ""):lower()

----------------------------------------------------------
-- Machine profile
----------------------------------------------------------
function M.profile()
  if hostname:match("rashard") then
    return "desktop"
  elseif hostname:match("rashan") then
    return "laptop"
  end

  return "desktop"
end

----------------------------------------------------------
-- Convenience helpers
----------------------------------------------------------
function M.isDesktop()
  return M.profile() == "desktop"
end

function M.isLaptop()
  return M.profile() == "laptop"
end

----------------------------------------------------------
-- Emoji
----------------------------------------------------------
function M.icon()
  return M.isDesktop() and "🖥️" or "💻"
end

return M