local M = {}

function M.signature()
  local names = {}
  for _, s in ipairs(hs.screen.allScreens()) do
    table.insert(names, s:name())
  end
  table.sort(names)
  return table.concat(names, "|")
end

function M.findByName(name)
  return hs.screen.find(name)
end

return M