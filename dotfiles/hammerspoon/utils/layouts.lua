----------------------------------------------------------
-- 💾 Layout Paths
----------------------------------------------------------
local fs = require("utils.fs")
local machine = require("utils.machine")

local M = {}

local root = hs.configdir .. "/layouts"

----------------------------------------------------------
-- Root
----------------------------------------------------------
function M.root()
  fs.mkdirIfMissing(root)
  return root
end

----------------------------------------------------------
-- Current profile path
----------------------------------------------------------
function M.path()
  local path = M.root() .. "/" .. machine.profile()
  fs.mkdirIfMissing(path)
  return path
end

----------------------------------------------------------
-- Layout file
----------------------------------------------------------
function M.file(name)
  return M.path() .. "/" .. name .. ".json"
end

----------------------------------------------------------
-- List layouts
----------------------------------------------------------
function M.list()
  return fs.listFiles(M.path(), "%.json$")
end

return M