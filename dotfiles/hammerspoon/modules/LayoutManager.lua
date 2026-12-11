----------------------------------------------------------
-- 💾 LayoutManager — Save/Load/Restore window layouts
----------------------------------------------------------
local Notify  = require("utils.notify")
local fs      = require("utils.fs")
local screens = require("utils.screens")
local dialogs = require("utils.dialogs")
local layouts = require("utils.layouts")
local machine = require("utils.machine")

local M = {}

local hyper = {"ctrl", "alt", "shift", "cmd"}

----------------------------------------------------------
-- Window identity, matching and asynchronous operations
----------------------------------------------------------
local busy = false
local crestBlankWindows = {} -- live identities only; never use a PID alone
local restoredBlankWindows = {} -- session cache; loading does not rewrite saved layouts
local WAIT = 8

local function pause(seconds)
  coroutine.yield(seconds)
end

local function waitFor(check, seconds)
  for _ = 1, math.ceil((seconds or WAIT) / 0.15) do
    local value = check()
    if value then return value end
    pause(0.15)
  end
  return check()
end

local function runJob(fn, finish)
  if busy then
    Notify.error("⚠️ A layout operation is already running")
    return
  end
  busy = true
  local co = coroutine.create(fn)
  local function step()
    local ok, result = coroutine.resume(co)
    if not ok or coroutine.status(co) == "dead" then
      busy = false
      local success, err = pcall(finish, ok, result)
      if not success then Notify.error(tostring(err)) end
    else
      hs.timer.doAfter(result or 0.1, step)
    end
  end
  hs.timer.doAfter(0.1, step)
end

local function standardWindows(appName)
  local app = hs.application.get(appName)
  local windows = {}
  if not app then return windows end
  for _, win in ipairs(app:allWindows() or {}) do
    if win:isStandard() and win:id() then
      windows[#windows + 1] = win
    end
  end
  return windows
end

local function identity(win)
  return { id = win:id(), pid = win:application():pid() }
end

local function sameWindow(win, saved)
  if not saved or not win or not win:id() then return false end
  local app = win:application()
  return app and win:id() == saved.id and app:pid() == saved.pid
end

local function windowKey(win)
  local who = identity(win)
  return tostring(who.pid) .. ":" .. tostring(who.id)
end

local function frameDistance(a, b)
  if not a or not b then return math.huge end
  return math.abs(a.x-b.x) + math.abs(a.y-b.y)
    + math.abs(a.w-b.w) + math.abs(a.h-b.h)
end

local function focusWindow(win)
  if win:isMinimized() then win:unminimize() end
  if sameWindow(hs.window.focusedWindow(), identity(win)) then return true end
  win:focus()
  return waitFor(function()
    local focused = hs.window.focusedWindow()
    return sameWindow(focused, identity(win))
  end, 2)
end

local function stroke(win, modifiers, key)
  -- Never send a browser shortcut to an unrelated foreground window.
  if not focusWindow(win) then error("Could not focus " .. win:application():name()) end
  hs.eventtap.keyStroke(modifiers, key, 50000, win:application())
end

local function validURL(url)
  return type(url) == "string"
    and url:match("^https?://[^%s]+$") ~= nil
end

local function trim(value)
  return (tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

----------------------------------------------------------
-- Crest: inspect the actual accessibility tree, not the
-- monitor, layout name, window count, or a configured tab count.
-- Identifiers come from Crest's native SwiftUI browser chrome.
-- The web page's own accessibility subtree is deliberately skipped.
----------------------------------------------------------
local function ax(element, attribute)
  if not element then return nil end
  local ok, value = pcall(function() return element:attributeValue(attribute) end)
  return ok and value or nil
end

local function axText(element, attribute)
  local value = ax(element, attribute)
  return type(value) == "string" and value or ""
end

local function axLabel(element)
  for _, attribute in ipairs({"AXTitle", "AXDescription", "AXLabel"}) do
    local value = axText(element, attribute)
    if value ~= "" then return value end
  end
  return ""
end

local function press(element)
  if not element then return false end
  local ok, result = pcall(function() return element:performAction("AXPress") end)
  return ok and not not result
end

local function isCrestAddressField(id)
  return id == "command-palette-field" or id == "start-page-command-palette-field"
    or id == "address-field" or id == "page-card-address"
end

local function inspectCrest(win)
  local state = {spaces={}, tabs={}, pageIDs={}, spaceButtons={}, addresses={}}
  local ok, root = pcall(function() return hs.axuielement.windowElement(win) end)
  if not ok or not root then return state end
  state.identifier = axText(root, "AXIdentifier")
  local title = win:title() or ""
  if title == "Private Browsing" then state.private = true end
  local n, seenTabs, seenSpaces = 0, {}, {}
  local function visit(element, depth)
    if depth > 24 or n >= 1800 then state.truncated = true; return end
    n = n + 1
    local role = axText(element, "AXRole")
    if role == "AXWebArea" or role == "AXMenu" or role == "AXMenuBar" then return end
    local id = axText(element, "AXIdentifier")
    local lowerID = id:lower()
    local label = axLabel(element)
    local value = axText(element, "AXValue")
    local lowValue = value:lower()

    if id == "space-switcher-picker" then state.picker = true end
    if id == "space-picker-next" or id == "space-picker-previous" then state.overflow = true end
    if role == "AXButton" or role == "AXRadioButton" then
      -- CrestSpaceIconPicker labels each button with the Space name and gives
      -- it the values Open Space / Private Space / Selected, Open Space.
      if lowValue == "open space" or lowValue == "private space"
        or lowValue == "selected, open space" or lowValue == "selected, private space" then
        if label ~= "" and not seenSpaces[label] then
          seenSpaces[label] = true
          state.spaces[#state.spaces+1] = label
          state.spaceButtons[label] = element
        end
        if lowValue:find("^selected,") then
          state.spaceName = label
          state.private = state.private or lowValue:find("private", 1, true) ~= nil
        end
      elseif lowerID:match("^tab%-%x[%x%-]+$")
        or lowValue:match("^loaded") or lowValue:match("^not loaded") then
        -- The pinned tiles use the same Loaded / Not loaded accessibility
        -- values as the ordinary rows; normal rows also have a stable UUID.
        local tabID = lowerID:match("^tab%-(%x[%x%-]+)$")
        local key = tabID or ("label:" .. label)
        if label ~= "" and not seenTabs[key] then
          seenTabs[key] = true
          local tab = {id=tabID, title=label, element=element}
          local position = ax(element, "AXPosition")
          if position then
            local ok, x, y = pcall(function() return position.x, position.y end)
            if ok and type(x)=="number" and type(y)=="number" then
              tab.x, tab.y = x, y
            end
          end
          state.tabs[#state.tabs+1] = tab
          if lowValue:find("active page", 1, true) then state.activeTab = tab end
        end
      end
    end

    local pageID = lowerID:match("^page%-card%-bar%-(%x[%x%-]+)$")
    if pageID then state.pageIDs[#state.pageIDs+1] = pageID end

    if id == "address-display" or id == "address-field"
      or id == "page-card-address-display" or id == "page-card-address" then
      local address = validURL(value) and value or label:match("^Address, (https?://[^%s]+)$")
      if validURL(address) then state.addresses[#state.addresses+1] = address end
    end
    if isCrestAddressField(id) and (role == "AXTextField" or role == "AXComboBox")
      and ax(element, "AXFocused") == true then state.paletteFocused = true end
    if id == "browser-address-copy-url" then state.copyButton = element end
    if id == "browser-sidebar-toggle" or id == "window-address-bar-sidebar-toggle"
      or id == "page-card-sidebar-toggle" then
      local action = (label .. " " .. axText(element, "AXHelp")):lower()
      -- Crest uses "Dock Sidebar" for both the collapsed and floating
      -- presentations, and "Hide Sidebar" when it is fixed beside the page.
      -- "Show Sidebar" is also recognized for older versions.
      if action:find("dock sidebar", 1, true) or action:find("show sidebar", 1, true) then
        state.dockSidebar = element
      end
      if action:find("hide sidebar", 1, true) then state.hideSidebar = element end
    end

    -- Never descend into website content. Tab and Space controls belong to
    -- the native chrome, which is outside their embedded web areas.
    for _, child in ipairs(ax(element, "AXChildren") or {}) do visit(child, depth+1) end
  end
  visit(root, 0)
  -- Accessibility traversal order need not be the sidebar's visual order.
  -- Sort by screen position when every tab row supplies one.
  local positioned = #state.tabs > 0
  for _, tab in ipairs(state.tabs) do
    if tab.x == nil or tab.y == nil then positioned=false; break end
  end
  if positioned then
    for i, tab in ipairs(state.tabs) do tab.axOrder=i end
    table.sort(state.tabs,function(a,b)
      if a.y ~= b.y then return a.y < b.y end
      if a.x ~= b.x then return a.x < b.x end
      return a.axOrder < b.axOrder
    end)
  end
  -- Do not infer the permanent preference from whether the sidebar is
  -- currently visible: a hover can temporarily show a collapsed sidebar.
  if state.hideSidebar and not state.dockSidebar then state.sidebar = "docked"
  elseif state.dockSidebar and not state.hideSidebar then state.sidebar = "collapsed" end
  if not state.activeTab and #state.pageIDs == 1 then
    for _, tab in ipairs(state.tabs) do
      if tab.id == state.pageIDs[1] then state.activeTab = tab; break end
    end
    if not state.activeTab then state.activeTab = {id=state.pageIDs[1]} end
  end
  if #state.addresses == 1 then state.url = state.addresses[1] end
  if #state.addresses > 1 then
    local first = state.addresses[1]
    local same = true
    for _, url in ipairs(state.addresses) do if url ~= first then same=false end end
    if same then state.url=first end
  end
  return state
end

-- Change only a positively identified sidebar state. No blind keyboard
-- toggles: a shortcut could target the page instead of the browser chrome.
local function setCrestSidebar(win, desired)
  if desired ~= "docked" and desired ~= "collapsed" then return true end
  local state = inspectCrest(win)
  if state.sidebar == desired then return true end
  if not state.sidebar or not focusWindow(win) then return false end
  state = inspectCrest(win)
  if state.sidebar == desired then return true end
  if not state.sidebar then return false end
  local control = desired == "docked" and state.dockSidebar or state.hideSidebar
  if not control or not press(control) then return false end
  return not not waitFor(function()
    return inspectCrest(win).sidebar == desired
  end, 2.5)
end

-- Expose a collapsed sidebar temporarily to read its Space/tab controls.
-- Save the original preference, not the temporary docked state, then restore it.
local function withSidebar(win, action)
  local state = inspectCrest(win)
  local originalSidebar = state.sidebar
  local attempted = #state.spaces == 0 and originalSidebar == "collapsed"
  if attempted then
    pcall(setCrestSidebar, win, "docked")
    pause(0.25)
    state = inspectCrest(win)
  end
  state.originalSidebar = originalSidebar
  local ok, result, extra = pcall(action, state)
  if attempted then
    local restored, success = pcall(setCrestSidebar, win, originalSidebar)
    if not restored or not success then
      Notify.error("⚠️ Could not restore Crest's temporary sidebar change")
    end
  end
  if not ok then error(result) end
  return result, extra
end

-- Crest's AppKit controller sets a UUID-based frame autosave name only on
-- normal browser windows. When the native AX window identifier is available,
-- a matching autosave key is additional positive evidence of a shared window.
local function persistedSharedWindow(win, state)
  local id = state.identifier
  if not id or not id:match("^%x%x%x%x%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x%x%x%x%-%x+$") then
    return false
  end
  local ok, plist = pcall(function()
    local bundle = win:application():bundleID()
    if not bundle or not bundle:match("^[%w%.%-]+$") then return nil end
    return hs.plist.read(os.getenv("HOME") .. "/Library/Preferences/" .. bundle .. ".plist")
  end)
  if not ok or type(plist) ~= "table" then return false end
  return plist["NSWindow Frame crest.window." .. id:upper()] ~= nil
    or plist["NSWindow Frame crest.window." .. id] ~= nil
    or plist["NSWindow Frame crest.chromium.window." .. id:upper()] ~= nil
end

-- Copy Page Link is only a fallback if Crest's native address field does
-- not expose a complete URL. Preserve the clipboard (all first-item formats).
local function currentURL(win, state)
  if validURL(state.url) then return state.url end
  if #hs.pasteboard.allContentTypes() > 1 then return nil end
  local saved = hs.pasteboard.readAllData()
  if type(saved) ~= "table" then return nil end
  local ok, url = pcall(function()
    if not focusWindow(win) then return nil end
    local revision = hs.pasteboard.changeCount()
    if not press(state.copyButton) then stroke(win, {"cmd","shift"}, "c") end
    return waitFor(function()
      if hs.pasteboard.changeCount() ~= revision then
        local value = trim(hs.pasteboard.getContents())
        if validURL(value) then return value end
      end
    end, 1.5)
  end)
  pcall(function()
    if next(saved) then hs.pasteboard.writeAllData(saved)
    else hs.pasteboard.clearContents() end
  end)
  return ok and url or nil
end

local function activeKey(win, state)
  local tab = state.activeTab
  if tab and tab.id then return "id:" .. tab.id end
  if state.url then return "url:" .. state.url .. "|" .. (tab and tab.title or win:title()) end
  if tab and tab.title then return "title:" .. tab.title end
end

local function readCrestWindows(windows, activate)
  local states, sharedNames, largest = {}, {}, 0
  for _, win in ipairs(windows) do
    if activate then pcall(focusWindow, win) end
    local ok, state = pcall(withSidebar, win, function(s) return s end)
    if not ok then state = inspectCrest(win) end
    states[windowKey(win)] = state
    if #state.spaces > 1 or state.overflow or persistedSharedWindow(win, state) then
      state.mode = "shared"
      largest = math.max(largest, #state.spaces)
      for _, name in ipairs(state.spaces) do sharedNames[name] = true end
    elseif crestBlankWindows[windowKey(win)] then
      state.mode = "blank"
    end
  end
  for _, state in pairs(states) do
    -- A temporary Blank Window has only its borrowed Space, while shared
    -- windows expose the full Space picker. Never assume one visible Space
    -- proves a window is blank when no normal roster is available.
    if not state.mode and #state.spaces == 1 and not state.truncated
      and largest > 1 and sharedNames[state.spaceName or state.spaces[1]] then
      state.mode = "blank"
    end
    state.mode = state.mode or "unknown"
  end
  return states
end

-- Walk the actual tab sequence until it wraps back to the original active
-- tab. No fixed tab count or website; stable tab IDs distinguish equal URLs.
-- Order using the initial sidebar rows when all are exposed.
local function captureBlank(win, initial)
  if not focusWindow(win) then return nil, "window could not be focused" end
  local original = activeKey(win, initial)
  if not original then
    if initial.spaceName and #initial.tabs == 0 and #initial.pageIDs == 0
      and #initial.addresses == 0 and not initial.truncated then
      return {}, nil -- an actual empty Blank Window
    end
    return nil, "active tab is not exposed"
  end
  local captured, seen, state = {}, {}, initial
  -- Use the native Next Tab command (wraps in sidebar order); the finite
  -- safety limit prevents an unresponsive browser trapping Hammerspoon.
  local completed, failure = false, nil
  local traversalOK, traversalError = pcall(function()
    for _ = 1, 100 do
      local key, url = activeKey(win, state), currentURL(win, state)
      if not key or not url then failure = "tab or URL not exposed"; break end
      if seen[key] then failure = "unexpected repeated tab"; break end
      seen[key] = true
      captured[#captured+1] = {id=state.activeTab and state.activeTab.id, key=key, url=url}
      stroke(win, {"cmd","alt"}, "down")
      pause(0.3)
      local nextState = waitFor(function()
        local candidate = inspectCrest(win)
        if activeKey(win,candidate) and activeKey(win,candidate) ~= key then return candidate end
      end, 1.3)
      if not nextState then
        if #captured == 1 and #initial.tabs == 1 then completed = true
        else failure = "Next Tab did not change the active tab" end
        break
      end
      state = nextState
      if activeKey(win, state) == original then completed = true; break end
    end
  end)
  if not traversalOK then completed=false;failure=tostring(traversalError) end
  -- Restore the original selection even when capture ends early.
  if activeKey(win, inspectCrest(win)) ~= original then
    for _, tab in ipairs(inspectCrest(win).tabs) do
      if initial.activeTab and initial.activeTab.id and tab.id == initial.activeTab.id then
        press(tab.element); pause(0.2); break
      end
    end
  end
  if not completed then return nil, failure or "tab traversal exceeded safety limit" end
  local indices = {}
  for i, tab in ipairs(initial.tabs) do if tab.id then indices[tab.id]=i end end
  local ordered = #initial.tabs == #captured
  if ordered then for _, tab in ipairs(captured) do if not indices[tab.id] then ordered=false end end end
  if ordered then table.sort(captured,function(a,b) return indices[a.id]<indices[b.id] end) end
  local urls, active = {}, 1
  for i, tab in ipairs(captured) do
    urls[i] = tab.url
    if tab.key == original then active=i end
  end
  return urls, active
end

local function previousCrestConfig(win, previous)
  for _, item in ipairs(previous or {}) do
    if item.app == "Crest" and sameWindow(win, item.window) then return item.crest end
  end
end

----------------------------------------------------------
-- Zed: optional project paths, opened through its native CLI.
-- When the user opts in to the documented title template below, the
-- absolute and worktree-relative file paths expose the actual project root.
-- No project guesses based on directory names, database schema or UI clicks.
-- window_title_format = ${projectName}${separator}${fileName} [LM:${remoteName}${remoteHost}|${filePath}|${relativePath}]
----------------------------------------------------------
local function zedDirectory(path)
  if type(path)~="string" or path=="" then return nil end
  if path:sub(1,2)=="~/" then path=(os.getenv("HOME") or "")..path:sub(2) end
  if path:sub(1,1)~="/" or path:find("%z") then return nil end
  path=path:gsub("/+$", "")
  if path=="" then path="/" end
  if hs.fs and hs.fs.attributes(path,"mode")=="directory" then return path end
end

local function currentZedProject(win)
  local full, relative=(win:title() or ""):match(" %[LM:|([^|%[%]]+)|([^|%[%]]+)%]$")
  if not full or full:sub(1,1)~="/" or relative:sub(1,1)=="/" then return nil end
  -- Only trust the worktree root if the two values agree exactly.
  local suffix="/"..relative
  if full:sub(-#suffix)~=suffix then return nil end
  local root=full:sub(1,#full-#suffix)
  return zedDirectory(root=="" and "/" or root)
end

local function previousZedProject(win, previous, windowCount)
  local singleton, count, titled, titleCount
  count,titleCount=0,0
  for _,old in ipairs(previous or {}) do
    if old.app=="Zed" then
      singleton=old;count=count+1
      if sameWindow(win,old.window) then return old.project end
      if old.title and old.title~="" and old.title==win:title() then
        titled=old;titleCount=titleCount+1
      end
    end
  end
  if titleCount==1 then return titled.project end
  -- Preserve a manually specified project for a layout containing only
  -- one Zed window, even if the application/window has been restarted.
  if count==1 and windowCount==1 then return singleton.project end
end

----------------------------------------------------------
-- Save current window layout (same workflow: name only)
----------------------------------------------------------
local function saveLayout(name)
  if busy then return end
  local original = hs.window.focusedWindow()
  if not name or name == "" then name = dialogs.prompt("Save Layout", "Enter layout name:") end
  if not name or name == "" then return end
  local path = layouts.file(name)
  local previous = fs.exists(path) and fs.readJSON(path) or {}
  local snapshot, crestWindows = {}, {}
  for _, win in ipairs(hs.window.visibleWindows()) do
    local app = win:application()
    if app and win:isStandard() and win:id() and app:name() ~= "Hammerspoon" then
      local f, screen = win:frame(), win:screen()
      snapshot[#snapshot+1] = {win=win, item={
        app=app:name(), screen=screen and screen:name() or "Unknown",
        title=win:title(), window=identity(win), frame={x=f.x,y=f.y,w=f.w,h=f.h}
      }}
      if app:name()=="Crest" then crestWindows[#crestWindows+1]=win end
    end
  end
  local zedCount=0
  for _,entry in ipairs(snapshot) do if entry.item.app=="Zed" then zedCount=zedCount+1 end end
  runJob(function()
    local states = readCrestWindows(crestWindows, true)
    local layout, warnings = {}, {}
    for _, entry in ipairs(snapshot) do
      local item, win = entry.item, entry.win
      if item.app=="Crest" then
        local state = states[windowKey(win)] or {}
        local old = previousCrestConfig(win, previous)
        local mode = state.mode or "unknown"
        if mode=="unknown" and old and old.mode=="blank" then mode="blank" end
        local config = {mode=mode, spaceName=state.spaceName,
          sidebar=state.originalSidebar or state.sidebar,
          windowIdentifier=state.identifier ~= "" and state.identifier or nil,
          tabID=state.activeTab and state.activeTab.id,
          tabTitle=state.activeTab and state.activeTab.title,
          url=state.url}
        if not state.private and not config.url then
          local ok, url=pcall(currentURL, win, state)
          if ok then config.url=url end
        end
        if state.private then
          config={mode="unknown", sidebar=config.sidebar}
          warnings[#warnings+1]="private/locked Crest window saved by geometry and sidebar only"
        elseif mode=="blank" then
          local ok, urls, active=pcall(withSidebar, win, function(current)
            return captureBlank(win,current)
          end)
          if ok and urls then
            config.urls, config.active = urls, active
            config.activeURL = active and urls[active] or nil
            crestBlankWindows[windowKey(win)] = true
          elseif old and old.mode=="blank" and old.urls then
            config.urls,config.active=old.urls,old.active
            config.activeURL=old.activeURL or (old.active and old.urls[old.active])
            config.spaceName=config.spaceName or old.spaceName
            config.space=old.space
            warnings[#warnings+1]="kept the last captured Blank Window tabs"
          else
            config.incomplete=true
            warnings[#warnings+1]="could not capture every Blank Window tab"
          end
        elseif mode=="unknown" then
          warnings[#warnings+1]="Crest window type could not be detected; saved its geometry and available active tab"
        end
        item.crest=config
      elseif item.app=="Zed" then
        item.project=currentZedProject(win) or previousZedProject(win,previous,zedCount)
      end
      layout[#layout+1]=item
    end
    local ok, err=fs.writeJSON(path,layout,true)
    if not ok then error("Save failed: "..tostring(err)) end
    restoredBlankWindows[path]=nil
    return {count=#layout,warnings=warnings}
  end,function(ok,result)
    if original then pcall(function() original:focus() end) end
    if not ok then Notify.error("⚠️ "..tostring(result)); return end
    Notify.ok(("💾 Saved layout “%s” (%d windows)"):format(name,result.count))
    if #result.warnings>0 then Notify.error("⚠️ "..table.concat(result.warnings,"; ")) end
  end)
end

-- Diagnostic (optional, no effect on windows): print only browser chrome
-- metadata, without traversing web-page content.
function M.inspectCrest()
  local out={}
  for _, win in ipairs(standardWindows("Crest")) do
    local s=inspectCrest(win)
    local tabs={}
    for _, tab in ipairs(s.tabs) do tabs[#tabs+1]={id=tab.id,title=tab.title} end
    out[#out+1]={id=win:id(),title=win:title(),space=s.spaceName,spaces=s.spaces,
      tabs=tabs,active=s.activeTab and s.activeTab.title,
      picker=s.picker,overflow=s.overflow,identifier=s.identifier,sidebar=s.sidebar}
  end
  print(hs.inspect(out))
  return out
end

----------------------------------------------------------
-- Safely delete overlay
----------------------------------------------------------
local function cleanupOverlay(overlay)
  if overlay then
    pcall(function()
      overlay:hide()
      overlay:delete()
    end)
  end
end

----------------------------------------------------------
-- Close visible windows for apps not in layout (as before)
----------------------------------------------------------
local function closeWindowsNotInLayout(allowedApps)
  for _, win in ipairs(hs.window.visibleWindows()) do
    local app = win:application()
    if win:isStandard() and app and app:name() ~= "Hammerspoon"
      and not allowedApps[app:name()] then
      pcall(function() win:close() end)
    end
  end
end

----------------------------------------------------------
-- Open / create a window for an app
----------------------------------------------------------
local function ensureWindowForApp(appName)
  if #standardWindows(appName) > 0 then return end
  hs.application.launchOrFocus(appName)
  local app = waitFor(function() return hs.application.get(appName) end)
  if not app then return end
  -- Let a freshly launched app create or restore its windows first.
  if waitFor(function() return standardWindows(appName)[1] end, 2) then return end
  if appName == "Arc" or appName == "Google Chrome" then
    hs.osascript.applescript(string.format([[
      tell application "%s"
        activate
        if (count of windows) < 1 then make new window
      end tell
    ]], appName))
  elseif appName == "Crest" then
    app:activate(true)
    hs.eventtap.keyStroke({"cmd"}, "n", 50000, app)
  elseif appName == "Code" or appName == "Visual Studio Code" then
    hs.osascript.applescript([[
      tell application "Visual Studio Code" to reopen
    ]])
  else
    pcall(function() app:activate(true) end)
    pcall(function() app:unhide() end)
    pcall(function() app:reopen() end)
  end
end

local function selectCrestSpace(win, config)
  if config.spaceName and config.spaceName ~= "" then
    return withSidebar(win, function(state)
      if state.spaceName == config.spaceName then return true end
      local button = state.spaceButtons[config.spaceName]
      if not button or not focusWindow(win) or not press(button) then
        return false
      end
      return not not waitFor(function()
        return inspectCrest(win).spaceName == config.spaceName
      end, 2)
    end)
  elseif tonumber(config.space) and tonumber(config.space) >= 1
      and tonumber(config.space) <= 9 then
    -- Read older layouts too; newly saved layouts use the actual Space name.
    stroke(win, {"ctrl"}, tostring(config.space))
    pause(0.35)
  end
  return true
end

local function createWindow(appName, blank, config)
  local windows = standardWindows(appName)
  local anchor
  for _, win in ipairs(windows) do
    if not crestBlankWindows[windowKey(win)] then anchor=win; break end
  end
  anchor = anchor or windows[1]
  if not anchor then return nil end
  -- A temporary shared window switches to the borrowed Space without
  -- changing any of the user's other windows' selected Spaces.
  local temporary
  if blank and config and (config.spaceName or config.space) then
    temporary=createWindow(appName, false)
    if not temporary then return nil end
    anchor=temporary
  end
  local before={}
  for _, win in ipairs(standardWindows(appName)) do before[windowKey(win)]=true end
  local ok, created=pcall(function()
    if not focusWindow(anchor) then error("could not focus window") end
    if blank and config and not selectCrestSpace(anchor, config) then
      error("could not select Crest Space "..tostring(config.spaceName))
    end
    stroke(anchor, blank and {"cmd","alt"} or {"cmd"}, "n")
    return waitFor(function()
      for _, win in ipairs(standardWindows(appName)) do
        if not before[windowKey(win)] then return win end
      end
    end)
  end)
  if temporary then pcall(function() temporary:close() end) end
  if not ok then error(created) end
  return created
end

local function placeWindow(win,item)
  if win:isMinimized() then win:unminimize() end
  local target=screens.findByName(item.screen)
  if target and win:screen()~=target then win:moveToScreen(target) end
  win:setFrame(item.frame,0)
end

local function zedCLI()
  local app=hs.application.get("Zed")
  local appPath=app and app.path and app:path()
  local home=os.getenv("HOME") or ""
  local paths={"/Applications/Zed.app/Contents/MacOS/cli", "/usr/local/bin/zed",
    "/opt/homebrew/bin/zed", home.."/.local/bin/zed"}
  if appPath then table.insert(paths,1,appPath.."/Contents/MacOS/cli") end
  for _,path in ipairs(paths) do
    if hs.fs.attributes(path,"mode")=="file" then return path end
  end
end

-- Direct argv, not a shell: spaces, quotes, emoji and other path characters
-- remain literal. A focused, existing window can be reused explicitly.
local function openZedProject(win, project)
  local path=zedDirectory(project)
  if not path then error("Zed project folder does not exist: "..tostring(project)) end
  if win and currentZedProject(win)==path then return win end
  local cli=zedCLI()
  if not cli then error("Zed CLI not found; install it from Zed's command palette") end
  if win and not focusWindow(win) then error("could not focus Zed window") end
  local before={}
  for _,existing in ipairs(standardWindows("Zed")) do before[windowKey(existing)]=true end
  local result
  local task=hs.task.new(cli,function(code,_,stderr) result={code=code,stderr=stderr} end,
    {win and "--reuse" or "--new",path})
  if not task or not task:start() then error("could not start Zed CLI") end
  if not waitFor(function() return result end,12) then
    error("Zed CLI did not finish")
  end
  if result.code~=0 then error("Zed CLI failed: "..trim(result.stderr)) end
  if win then
    -- The CLI handles replacing the project; do not simulate file dialogs
    -- or try to verify an unavailable accessibility project identifier.
    pause(0.4)
    return win
  end
  return waitFor(function()
    local candidates={}
    for _,candidate in ipairs(standardWindows("Zed")) do
      if not before[windowKey(candidate)] then
        if currentZedProject(candidate)==path then return candidate end
        candidates[#candidates+1]=candidate
      end
    end
    -- Zed may also restore other windows on startup. Prefer the new
    -- focused window rather than selecting an arbitrary window in that case.
    local focused=hs.window.focusedWindow()
    for _,candidate in ipairs(candidates) do
      if sameWindow(focused,identity(candidate)) then return candidate end
    end
    if #candidates==1 then return candidates[1] end
  end,WAIT)
end

local function paletteFocused(win)
  if not sameWindow(hs.window.focusedWindow(),identity(win)) then return false end
  local ok, appElement = pcall(function()
    return hs.axuielement.applicationElement(win:application())
  end)
  if ok and appElement then
    local field = ax(appElement,"AXFocusedUIElement")
    if field and isCrestAddressField(axText(field,"AXIdentifier")) then return true end
  end
  return inspectCrest(win).paletteFocused == true
end

local function openCrestURL(win, url, newTab)
  if not validURL(url) then error("invalid saved browser URL") end
  if not focusWindow(win) then error("could not focus Crest") end
  local before=inspectCrest(win)
  if newTab or not paletteFocused(win) then
    stroke(win, {"cmd"}, newTab and "t" or "l")
  end
  -- Do not type or press Return into a website if the browser command
  -- palette did not actually open (custom shortcuts, web app focus, etc.).
  if not waitFor(function() return paletteFocused(win) end,2) then
    error("Crest's address/command field did not receive focus")
  end
  hs.eventtap.keyStrokes(url, win:application())
  if not paletteFocused(win) then error("lost Crest address-field focus") end
  hs.eventtap.keyStroke({}, "return", 50000, win:application())
  pause(0.3)
  if not waitFor(function()
    local state=inspectCrest(win)
    return state.url==url or (validURL(state.url) and state.url~=before.url)
  end,3) then
    error("Crest did not expose the newly opened address")
  end
end

local function selectCrestTab(win, config)
  if not selectCrestSpace(win, config) then
    error("could not select Crest Space "..tostring(config.spaceName))
  end
  if config.tab and not config.tabID and not config.tabTitle then
    stroke(win, {"cmd"}, tostring(config.tab)); pause(0.35); return
  end
  if not config.tabID and not config.tabTitle and not config.url then return end

  local selected=withSidebar(win,function(state)
    if config.tabID and state.activeTab and state.activeTab.id==config.tabID then return true end
    if config.url and state.url==config.url then return true end
    local candidate, matches=nil,0
    for _, tab in ipairs(state.tabs) do
      if config.tabID and tab.id==config.tabID then candidate=tab; matches=1; break end
      if config.tabTitle and tab.title==config.tabTitle then candidate=tab; matches=matches+1 end
    end
    if matches==1 and candidate then
      if not focusWindow(win) then return false end
      if press(candidate.element) then
        pause(0.35)
        local now=inspectCrest(win)
        if candidate.id and now.activeTab and now.activeTab.id==candidate.id then return true end
        if config.url and now.url==config.url then return true end
        if not config.url and now.activeTab and now.activeTab.title==candidate.title then return true end
      end
    end
    return false
  end)
  -- If the saved tab was archived/deleted, open the address in a NEW tab.
  -- Do not replace an unrelated tab or alter the shared Space's other tabs.
  if not selected then
    if validURL(config.url) then openCrestURL(win,config.url,true)
    else error("saved Crest tab is no longer accessible") end
  end
end

-- Recreate missing Blank Windows in the captured visual tab order.
-- Leave the last opened tab selected; do not manipulate or verify selection
-- through Crest's unreliable native accessibility tab controls.
local function restoreBlankTabs(win, config)
  if config.incomplete then error("Blank Window snapshot was incomplete; resave with its tabs visible") end
  if type(config.urls)~="table" then error("saved Blank Window has no tab snapshot") end
  for _, url in ipairs(config.urls) do if not validURL(url) then error("invalid saved browser URL") end end
  for i, url in ipairs(config.urls) do openCrestURL(win,url,i>1) end
end

local function blankKey(item)
  local c,f=item.crest,item.frame
  return table.concat({item.screen,f.x,f.y,f.w,f.h,c.spaceName or c.space or "",
    c.active or "",table.concat(c.urls or {},"\n")},"|")
end

local function sameCrestIdentity(state,config)
  return state and config and state.identifier and state.identifier~=""
    and config.windowIdentifier and state.identifier==config.windowIdentifier
end

local function blankTabSet(win,config)
  if type(config.urls)~="table" then return false end
  local ok,urls=pcall(withSidebar,win,function(s)return captureBlank(win,s)end)
  if not ok or not urls or #urls~=#config.urls then return false end
  local counts={}
  for _,url in ipairs(config.urls) do counts[url]=(counts[url] or 0)+1 end
  for _,url in ipairs(urls) do counts[url]=(counts[url] or 0)-1 end
  for _,count in pairs(counts) do if count~=0 then return false end end
  return true
end

local function restoreApp(appName,items,issues,liveBlanks)
  local isCrest=appName=="Crest"
  local isZed=appName=="Zed"
  local hasZedProjects,allZedProjects=false,isZed
  if isZed then
    for _,item in ipairs(items) do
      if item.project then hasZedProjects=true else allZedProjects=false end
    end
  end
  -- With explicit project paths the CLI itself can launch Zed; avoid first
  -- opening an unrelated default project, particularly on a cold start.
  if not allZedProjects then
    ensureWindowForApp(appName)
    if not waitFor(function()return standardWindows(appName)[1]end) then
      issues[#issues+1]=appName..": no window";return
    end
  end
  local live=standardWindows(appName)
  local states=isCrest and readCrestWindows(live) or {}
  local used,assigned,freshBlank,freshZed={}, {}, {}, {}
  local function assign(i,win)
    assigned[i]=win
    used[windowKey(win)]=true
  end
  local function isBlank(item)
    return isCrest and item.crest and item.crest.mode=="blank"
  end
  local function knownBlank(win)
    local key=windowKey(win)
    return crestBlankWindows[key] or (states[key] and states[key].mode=="blank")
  end

  -- Reserve an exact Zed project match before matching window geometry/ID.
  if hasZedProjects then
    for i,item in ipairs(items) do
      local project=zedDirectory(item.project)
      if project then
        for _,win in ipairs(live) do
          if not used[windowKey(win)] and currentZedProject(win)==project then assign(i,win);break end
        end
      end
    end
  end
  -- Reserve identities across ALL rows before doing any fuzzy matching.
  for i,item in ipairs(items) do
    for _,win in ipairs(live) do
      local key=windowKey(win)
      local cached=isBlank(item) and liveBlanks[blankKey(item)] or nil
      if not assigned[i] and not used[key] and (sameWindow(win,item.window)
          or sameWindow(win,cached) or sameCrestIdentity(states[key],item.crest)) then
        assign(i,win)
        if isBlank(item) then crestBlankWindows[key]=true end
        break
      end
    end
  end
  -- Reuse independently created Blank Windows only after verifying their
  -- actual tab set; never consume an unrelated browser window by position.
  for i,item in ipairs(items) do
    if isBlank(item) and not assigned[i] then
      for _,win in ipairs(live) do
        local key=windowKey(win)
        local s=states[key]
        if not used[key] and knownBlank(win) and s
          and (not item.crest.spaceName or s.spaceName==item.crest.spaceName)
          and blankTabSet(win,item.crest) then
          assign(i,win);crestBlankWindows[key]=true;break
        end
      end
    end
  end
  -- Match all remaining normal windows by restored browser identity, active
  -- tab, Space and geometry, independent of monitor or enumeration order.
  for i,item in ipairs(items) do
    if not assigned[i] and not isBlank(item) then
      local best,bestScore=nil,nil
      for _,win in ipairs(standardWindows(appName)) do
        local key=windowKey(win)
        if not used[key] and (not isCrest or not knownBlank(win)) then
          local score=frameDistance(win:frame(),item.frame)
          local s,c=states[key],item.crest
          if item.title and item.title~="" and win:title()==item.title then score=score-100000 end
          if s and c then
            if c.spaceName and s.spaceName==c.spaceName then score=score-1000000 end
            if c.url and s.url==c.url then score=score-10000000 end
            if c.tabID and s.activeTab and s.activeTab.id==c.tabID then score=score-100000000 end
          end
          if not bestScore or score<bestScore then best,bestScore=win,score end
        end
      end
      if not best then
        if isZed and item.project then
          local ok,opened=pcall(openZedProject,nil,item.project)
          if ok and opened then best=opened;freshZed[i]=true
          else issues[#issues+1]="Zed: "..tostring(opened or "could not create project window") end
        else best=createWindow(appName,false) end
      end
      if best then assign(i,best)
      else issues[#issues+1]=appName..": could not create window "..i end
    end
  end
  -- Recreate only missing Blank Windows in their actual saved Space.
  for i,item in ipairs(items) do
    if isBlank(item) and not assigned[i] then
      local ok,win=pcall(createWindow,appName,true,item.crest)
      if ok and win then
        assign(i,win);freshBlank[i]=true;crestBlankWindows[windowKey(win)]=true
      else
        issues[#issues+1]="Crest: could not create Blank Window ("..tostring(win)..")"
      end
    end
  end
  for i,item in ipairs(items) do
    local win=assigned[i]
    if win then
      local ok,err=pcall(function()
        if isZed and item.project and not freshZed[i] then
          local projectOK,projectErr=pcall(openZedProject,win,item.project)
          if not projectOK then issues[#issues+1]="Zed: "..tostring(projectErr) end
        end
        -- Still restore geometry when the saved project cannot be opened.
        placeWindow(win,item)
        if isCrest then
          local config=item.crest or item
          if freshBlank[i] then restoreBlankTabs(win,config)
          elseif config.mode~="blank" then selectCrestTab(win,config) end
          -- Reused Blank Windows keep their current tab selection.
          if isBlank(item) then liveBlanks[blankKey(item)]=identity(win) end
        end
      end)
      if not ok then issues[#issues+1]=appName..": "..tostring(err) end
      -- Restore the sidebar even if the saved page or Space is unavailable.
      if isCrest then
        local config=item.crest or item
        if config.sidebar then
          local sidebarOK, restored=pcall(setCrestSidebar, win, config.sidebar)
          if not sidebarOK or not restored then
            issues[#issues+1]="Crest: could not restore saved sidebar preference"
          end
        end
      end
    end
  end
  -- Preserve the existing non-browser cleanup policy. Never close an
  -- unmatched Crest window, since Blank Windows cannot recover unsaved tabs.
  -- A project-enabled Zed layout must not close other open projects.
  if not isCrest and not hasZedProjects and #issues==0 then
    for _,win in ipairs(standardWindows(appName)) do
      if not used[windowKey(win)] then pcall(function()win:close()end) end
    end
  end
end

local function loadLayout(name)
  ----------------------------------------------------------
  -- 1️⃣ Show chooser if no name provided
  ----------------------------------------------------------
  if not name or name == "" then
    local choices = {}

    for _, file in ipairs(layouts.list()) do
      local base = file:gsub("%.json$", "")
      local path = layouts.file(base)

      local modified = os.date(
        "%b %d, %Y · %H:%M",
        fs.lastModified(path) or os.time()
      )

      local data = fs.readJSON(path)
      local count = data and #data or 0
      local appNames = {}

      if data then
        for _, item in ipairs(data) do
          appNames[item.app] = true
        end
      end

      local uniqueApps = 0
      for _ in pairs(appNames) do
        uniqueApps = uniqueApps + 1
      end

      ----------------------------------------------------------
      -- Dynamic emoji
      ----------------------------------------------------------
      local emoji

      if base:match("Plan") then
        emoji = "📓"
      elseif base:match("Dev") then
        emoji = "🚀"
      elseif base:match("Surf") then
        emoji = "🏄‍♀️"
      else
        emoji = "📄"
      end

      local subText = string.format(
        "%s %d apps, %d windows — 💾 %s",
        machine.icon(),
        uniqueApps,
        count,
        modified
      )

      table.insert(choices, {
        text = base,
        subText = count == 0 and "Not configured" or subText,
        emoji = emoji,
        value = base,
      })
    end

    table.sort(choices, function(a, b) return a.value < b.value end)
    dialogs.chooser("Load Layout", choices, function(choice)
      if not choice then return end

      local sel =
        choice.value
        or (
          type(choice.text) == "userdata"
          and choice.text.getString
          and choice.text:getString()
        )
        or choice.text

      if sel and sel ~= "" then
        hs.timer.doAfter(0.1, function()
          loadLayout(sel)
        end)
      end
    end)

    return
  end

  ----------------------------------------------------------
  -- 2️⃣ Read layout data
  ----------------------------------------------------------
  local path = layouts.file(name)

  if not fs.exists(path) then
    Notify.error("⚠️ Layout not found: " .. name)
    return
  end

  local data = fs.readJSON(path)

  if not data then
    Notify.error("⚠️ Failed to read layout: " .. name)
    return
  end

  if #data == 0 then
    Notify.error("Layout not configured")
    return
  end

  local allowedApps = {}

  for _, item in ipairs(data) do
    allowedApps[item.app] = true
  end

  ----------------------------------------------------------
  -- 3️⃣ Restore windows in app groups
  ----------------------------------------------------------
  if busy then return end
  local screen = hs.screen.mainScreen():fullFrame()
  local overlay = hs.drawing.rectangle(screen)
  overlay:setFillColor({white = 0, alpha = 0.15})
  overlay:setLevel(hs.drawing.windowLevels.overlay)
  overlay:setBehavior(hs.drawing.windowBehaviors.canJoinAllSpaces)
  overlay:show()
  local liveBlanks = restoredBlankWindows[path] or {}
  restoredBlankWindows[path] = liveBlanks

  runJob(function()
    closeWindowsNotInLayout(allowedApps)
    local groups, order, issues = {}, {}, {}
    for _, item in ipairs(data) do
      if not groups[item.app] then
        groups[item.app] = {}
        order[#order + 1] = item.app
      end
      groups[item.app][#groups[item.app] + 1] = item
    end
    for _, appName in ipairs(order) do
      local ok, err = pcall(restoreApp, appName, groups[appName], issues, liveBlanks)
      if not ok then issues[#issues + 1] = appName .. ": " .. tostring(err) end
    end
    return issues
  end, function(ok, issues)
    cleanupOverlay(overlay)
    if not ok then
      Notify.error("⚠️ Restore failed: " .. tostring(issues))
    elseif #issues > 0 then
      Notify.error("⚠️ Layout partially restored: " .. table.concat(issues, "; "))
    else
      Notify.ok(("%s Layout restored: %s"):format(machine.icon(), name))
    end
  end)
end

----------------------------------------------------------
-- Hotkeys
----------------------------------------------------------
hs.hotkey.bind(hyper, "S", saveLayout)
hs.hotkey.bind(hyper, "L", loadLayout)

Notify.info(
  string.format(
    "%s LayoutManager active (%s)",
    machine.icon(),
    machine.profile()
  ),
  1.2
)

----------------------------------------------------------
-- Exports
----------------------------------------------------------
M.save = saveLayout
M.load = loadLayout

return M