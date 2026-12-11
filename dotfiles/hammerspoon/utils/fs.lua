local M = {}

function M.mkdirIfMissing(path)
  if not hs.fs.attributes(path) then hs.fs.mkdir(path) end
end

function M.exists(path)
  return hs.fs.attributes(path) ~= nil
end

function M.listFiles(path, pattern)
  local files = {}
  for file in hs.fs.dir(path) do
    if not pattern or file:match(pattern) then
      table.insert(files, file)
    end
  end
  return files
end

function M.lastModified(path)
  local attrs = hs.fs.attributes(path)
  return attrs and attrs.modification or nil
end

function M.writeFile(path, contents)
  local f, err = io.open(path, "w")
  if not f then return false, err end
  f:write(contents)
  f:close()
  return true
end

function M.readJSON(path)
  local f = io.open(path, "r")
  if not f then return nil end
  local data = f:read("*a")
  f:close()
  return hs.json.decode(data)
end

function M.writeJSON(path, tbl, pretty)
  local ok, json = pcall(hs.json.encode, tbl, pretty)
  if not ok then return false, "encode failed" end
  return M.writeFile(path, json)
end

return M