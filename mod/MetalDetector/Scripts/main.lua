--[[
Metal Detector (beep... beep... BEEP): shows under the field minimap how many wild Metal Slimes, Liquid Metal Slimes and Metal King Slimes
are loaded right now (one small icon + count per species present; nothing when there are none).
Needs Mod Hub (its options are in the Mod Hub menu, default key F4).

  md/scan.lua   counts the loaded field monsters of the three species (every 30 frames)
  md/hud.lua    the counter, inside the minimap widget (under the ring)
]]

for _, dir in ipairs({ "ue4ss/Mods/MetalDetector/Scripts/", "Mods/MetalDetector/Scripts/",
    "ue4ss/Mods/ModHub/Scripts/", "Mods/ModHub/Scripts/" }) do -- relative: Lua can't open the full-width "４" path
    package.path = dir .. "?.lua;" .. package.path
end

local VERSION = "1.0.0"
local function log(f, ...) print(string.format("[MetalDetector] " .. f .. "\n", ...)) end

local okHub, hub = pcall(require, "modhub.client")
if not okHub then
    log("v%s: Mod Hub is not installed. Metal Detector needs it (its options are in the Mod Hub menu): nothing shown.",
        VERSION)
    return
end

local scan = require("md.scan")
local hud = require("md.hud")

hub.register{
    protocol = 1, id = "MetalDetector", name = "Metal Detector", version = VERSION,
    onlineSafe = true, -- a display only: keeps running online if Mod Hub's "Pause visual mods too" is off
    description = "Beep beep: shows how many metal slimes are around, under the minimap.",
    tabs = { "Display" },
    options = {
        { id = "size", tab = "Display", label = "Size", kind = "list", values = { 0.75, 1.0, 1.25, 1.5 }, default = 1.0,
          fmt = { "pct", scale = 100 },
          help = "Size of the icons and numbers under the minimap." },
        { id = "offset", tab = "Display", label = "Vertical offset", kind = "range", min = -400, max = 20, step = 4,
          default = 0, fmt = { "signed" },
          help = "Moves the display up (-) or down (+) from its place under the minimap ring (HUD units: 2 = 1 pixel at 1080p)." },
    },
    presets = { { name = "Default", values = {} } },
}
log("v%s loaded: scanning for Metal Slimes, Liquid Metal Slimes and Metal King Slimes (options in the Mod Hub menu)", VERSION)

hub.onApply(function(values, active, _, first)
    hud.configure(hub.get("size"), hub.get("offset"))
    if first then
        log("settings from Mod Hub: size %s, offset %s, mod %s", tostring(hub.get("size")), tostring(hub.get("offset")),
            active and "active" or "OFF")
    end
end)

local frame, lastCounts, lastErr = 0, nil, nil

LoopInGameThreadAfterFrames(1, function()
    hub.tick()
    frame = frame + 1
    if frame % 30 ~= 0 then return false end
    local ok, err = pcall(function()
        local counts = scan.count()
        local text = scan.describe(counts)
        if text ~= lastCounts then
            lastCounts = text
            log("loaded metals: %s", text)
        end
        hud.update(counts, hub.isActive())
    end)
    if not ok and tostring(err) ~= lastErr then -- once per new error, not every half second
        lastErr = tostring(err)
        log("update failed: %s", lastErr)
    end
    return false
end)
