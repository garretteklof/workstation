----------------------------------------------------------
-- ☕️ Custom Caffeinate Module
-- 🖥 Rashard: Always awake by default, manual toggle
-- 💻 Rashan: Awake on AC, sleep allowed on battery
-- 🖥 Displays may sleep naturally
----------------------------------------------------------

local isLaptop = require("utils.machine").isLaptop()
local machine = hs.host.localizedName() or ""

local C = hs.caffeinate
local M = {}
local awake = false
local menubar = hs.menubar.new()

----------------------------------------------------------
-- 🔊 Optional sound on wake
----------------------------------------------------------
local soundPath = hs.configdir .. "/assets/sounds/NOSLEEP.aiff"

local function playWakeSound()
    if hs.fs.attributes(soundPath) then
        local snd = hs.sound.getByFile(soundPath)
        if snd then snd:play() end
    end
end

----------------------------------------------------------
-- 🔋 Power helpers
----------------------------------------------------------
local function onAC()
    return hs.battery.powerSource() == "AC Power"
end

----------------------------------------------------------
-- 🧠 Helpers
----------------------------------------------------------
local function updateIcon()
    menubar:setTitle(awake and "☕️" or "🥱")

    local status = awake
        and "Sleep prevention enabled"
        or "Sleep allowed"

    if isLaptop then
        status = status .. " | " .. (onAC() and "AC" or "Battery")
    end

    menubar:setTooltip(status)
end

local function setAwake(state, silent)
    -- Never allow sleep prevention on laptop battery
    if isLaptop and not onAC() then
        state = false
    end

    local changed = awake ~= state
    awake = state

    -- Prevent idle system sleep; displays may still sleep
    C.set("systemIdle", state)

    -- Stronger system sleep assertion on laptop while on AC
    -- Does not guarantee closed-lid operation
    if isLaptop then
        C.set("system", state)
    end

    updateIcon()

    if changed and not silent then
        if awake then playWakeSound() end

        hs.alert.show(
            awake and "☕️ Sleep prevention enabled"
            or "😴 Sleep allowed",
            1.2
        )
    end

    hs.printf(
        "[HS] ☕️ %s | AC=%s | awake=%s",
        machine, tostring(onAC()), tostring(awake)
    )
end

----------------------------------------------------------
-- 👆 Manual toggle
----------------------------------------------------------
menubar:setClickCallback(function()
    if isLaptop and not onAC() then
        hs.alert.show("🔋 Battery power — sleep prevention disabled")
        return
    end

    setAwake(not awake)
end)

----------------------------------------------------------
-- 🔋 Automatic AC/Battery switching
----------------------------------------------------------
if isLaptop then
    M.batteryWatcher = hs.battery.watcher.new(function()
        hs.printf("[HS] 🔋 Power source: %s", hs.battery.powerSource())
        setAwake(onAC())
    end)

    M.batteryWatcher:start()
end

----------------------------------------------------------
-- 💤 Reapply after wake/unlock
----------------------------------------------------------
M.sleepWatcher = hs.caffeinate.watcher.new(function(ev)
    if ev == hs.caffeinate.watcher.systemDidWake
        or ev == hs.caffeinate.watcher.screensDidUnlock then
        if isLaptop then
            setAwake(onAC(), true)
        else
            setAwake(awake, true)
        end
    end
end)

M.sleepWatcher:start()

----------------------------------------------------------
-- ⏱ Watchdog (once per minute)
----------------------------------------------------------
M.watchdog = hs.timer.doEvery(60, function()
    -- Laptop: battery state always takes priority
    if isLaptop and not onAC() then
        if awake or C.get("systemIdle") or C.get("system") then
            setAwake(false, true)
        end
        return
    end

    -- Restore missing assertions only when enabled
    if awake and (
            not C.get("systemIdle")
            or (isLaptop and not C.get("system"))
        ) then
        hs.printf("[HS] ☕️ Watchdog restoring wake assertions")
        setAwake(true, true)
    end
end)

----------------------------------------------------------
-- 🚀 Initialize
----------------------------------------------------------
setAwake(isLaptop and onAC() or not isLaptop, true)

hs.printf(
    "[HS] ☕️ Caffeinate loaded: %s | AC=%s | awake=%s",
    machine, tostring(onAC()), tostring(awake)
)

return M
