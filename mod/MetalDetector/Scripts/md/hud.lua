-- MetalDetector: the counter under the minimap. One small pill per metal species present: [icon] xN.
--
-- The minimap (W_FieldMiniMap_01_C, as read from the game files):
--   W_Field_C > SafeZone > ScaleBox > FullScreenCanvas (a 3840x2160 design, scaled to the screen)
--     > _minimap: 884x884, anchored to the bottom-left corner
--       > CanvasPanel_50 (root) > Image_0 (map base), MapFrame_1 (frame shadow), _minimap_root_canvas (map, frame ring)
--   All are 884x884 and centred; the ring texture's visible part ends 779 px down (105 px of empty space below it,
--   down to the screen's bottom edge).
-- The counter is added to that root CanvasPanel, centred in the strip between the ring and the screen edge. It then
-- moves, scales and hides together with the minimap (battles, menus, map screen: whenever the game hides it).
-- Sizes are in the HUD's 4K design units (half of that in pixels on a 1080p screen).
-- Map changes (teleport, doors) free the minimap and the counter inside it: no cached widget is touched before
-- alive() has proven it still sits in a live minimap (a call on a freed widget crashes the game natively; pcall
-- cannot catch that). UE4SS's IsValid is safe on freed objects (it looks the pointer up in its own object map).
-- Widgets: built like Mod Hub builds its menu: StaticConstructObject inside a WidgetTree,
-- never hit-testable (the counter never takes the mouse or the controller focus).
local scan = require("md.scan")

local M = {}

M.MINIMAP_CLASS = "W_FieldMiniMap_01_C"
M.DIR = "ue4ss/Mods/MetalDetector/"
M.MAP_SIZE = 884     -- the minimap widget and its frame images (design units)
M.RING_BOTTOM = 779  -- where the frame ring's visible part ends, from the top of the 884 frame
M.ICON = 64          -- icon size at 100 % (design units)
M.FONT = 34          -- count text size at 100 %
M.DESIGN_W, M.DESIGN_H = 3840, 2160 -- the field HUD's design size (its ScaleBox fits it to the screen)
-- Icons: the game's monster icons are 512 px with no mips, so drawn at ~32 px they look jagged. Each build draws them
-- into small render targets, halving the size per step (every step averages 2x2 texels), the last step at the icon's
-- size on the screen. Nothing is shipped; if a step fails, the game's icon is used as it is.
M.RT_FORMAT = 6      -- ETextureRenderTargetFormat::RTF_RGBA16f (linear: correct colours through every step)
M.RT_BLEND = 0       -- EBlendMode::BLEND_Opaque: copies colour and alpha into the render target

local COLLAPSED, HIT_TEST_INVISIBLE = 1, 3

local function log(f, ...) print(string.format("[MetalDetector] " .. f .. "\n", ...)) end

local function valid(o)
    if o == nil then return false end
    local ok, r = pcall(function() return o:IsValid() end)
    return ok and r == true
end

local function isTrue(f)
    local ok, v = pcall(f)
    return ok and v == true
end

local function nameOf(o)
    local ok, n = pcall(function() return o:GetFName():ToString() end)
    return ok and type(n) == "string" and n or "?"
end

local function classOf(o)
    local ok, n = pcall(function() return o:GetClass():GetFName():ToString() end)
    return ok and type(n) == "string" and n or "?"
end

-- UE4SS may hand out different Lua wrappers for one object: compare addresses
local function addr(o)
    if not valid(o) then return nil end
    local ok, a = pcall(function() return o:GetAddress() end)
    return ok and a or nil
end

local function same(a, b)
    local x, y = addr(a), addr(b)
    return x ~= nil and x == y
end

local function num(v)
    return type(v) == "number" and v or nil
end

local cache = {}
local function obj(path)
    if not valid(cache[path]) then
        local ok, o = pcall(StaticFindObject, path)
        cache[path] = (ok and valid(o)) and o or nil
    end
    return cache[path]
end

local function construct(className, tree)
    local c = obj("/Script/UMG." .. className)
    if not c then error("UMG class " .. className .. " not found") end
    local o = StaticConstructObject(c, tree)
    if not valid(o) then error("could not construct " .. className) end
    return o
end

-- ---------------------------------------------------------------- state

local st = {
    host = nil,        -- the minimap widget the counter is in
    box = nil, slot = nil, entries = nil,
    size = 1.0, offset = 0,
    shown = nil, dumped = false, textureWarned = {}, iconInfo = {},
    lastWhy = nil,
}
M.state = st

-- ---------------------------------------------------------------- the minimap

-- the minimap's root CanvasPanel, or nil + why not
local function rootCanvas(mm)
    local okT, tree = pcall(function() return mm.WidgetTree end)
    if not (okT and valid(tree)) then return nil, "the minimap has no widget tree" end
    local okR, root = pcall(function() return tree.RootWidget end)
    if not (okR and valid(root)) then return nil, "the minimap has no root widget" end
    if classOf(root) ~= "CanvasPanel" then return nil, "the minimap's root is a " .. classOf(root) .. ", not a CanvasPanel" end
    return root, tree
end

-- the minimap widget to use: a visible one with a root canvas first; nil + why when there is none
function M.findMinimap()
    local ok, list = pcall(FindAllOf, M.MINIMAP_CLASS)
    if not ok or type(list) ~= "table" then return nil, "no minimap widget (" .. M.MINIMAP_CLASS .. ")" end
    local best, why = nil, "no minimap widget (" .. M.MINIMAP_CLASS .. ")"
    for _, w in ipairs(list) do
        if valid(w) and not nameOf(w):find("^Default__") then
            local root, err = rootCanvas(w)
            if root then
                if isTrue(function() return w:IsVisible() end) then return w end
                best = best or w
            else
                why = err
            end
        end
    end
    return best, best == nil and why or nil
end

-- children of a panel (Border, SizeBox, CanvasPanel, ... are all panels)
local function children(w)
    local out = {}
    local okN, n = pcall(function() return w:GetChildrenCount() end)
    if not okN or type(n) ~= "number" then return out end
    for i = 0, n - 1 do
        local okC, c = pcall(function() return w:GetChildAt(i) end)
        if okC and valid(c) then out[#out + 1] = c end
    end
    return out
end

-- a CanvasPanelSlot's layout (nil if the widget is not in a canvas)
local function canvasSlot(w)
    local okS, s = pcall(function() return w.Slot end)
    if not (okS and valid(s)) then return nil end
    local info = {}
    local ok = pcall(function()
        local a = s:GetAnchors()
        info.minX, info.minY = num(a.Minimum.X), num(a.Minimum.Y)
        info.maxX, info.maxY = num(a.Maximum.X), num(a.Maximum.Y)
        local o = s:GetOffsets()
        info.l, info.t, info.r, info.b = num(o.Left), num(o.Top), num(o.Right), num(o.Bottom)
        local al = s:GetAlignment()
        info.ax, info.ay = num(al.X) or 0, num(al.Y) or 0
    end)
    if not ok or not (info.minX and info.minY and info.maxX and info.maxY and info.l and info.t and info.r and info.b) then
        return nil
    end
    return info
end

local function visibilityOf(w)
    local ok, v = pcall(function() return w:GetVisibility() end)
    return ok and num(v) or nil
end

-- one-time dump of the minimap's widget tree to minimap_tree.txt (diagnostics), once the counter is in it
local function dumpTree(mm)
    local lines = { "# MetalDetector: widget tree of " .. M.MINIMAP_CLASS .. " (" .. os.date("%Y-%m-%d %H:%M:%S") .. ")" }
    local count = 0
    local function walk(w, depth)
        count = count + 1
        if count > 200 or depth > 8 then return end
        local s = canvasSlot(w)
        local slotText = s and string.format("  canvas anchors (%.2f,%.2f)-(%.2f,%.2f) offsets L%.0f T%.0f R%.0f B%.0f align (%.2f,%.2f)",
            s.minX, s.minY, s.maxX, s.maxY, s.l, s.t, s.r, s.b, s.ax, s.ay) or ""
        lines[#lines + 1] = string.format("%s%s %s vis=%s%s", string.rep("  ", depth), classOf(w), nameOf(w),
            tostring(visibilityOf(w)), slotText)
        local kids = children(w)
        if #kids == 0 then
            local okT, tree = pcall(function() return w.WidgetTree end)
            local okR, root = pcall(function() return tree.RootWidget end)
            if okT and okR and valid(root) then walk(root, depth + 1) end -- a user widget inside
        end
        for _, c in ipairs(kids) do walk(c, depth + 1) end
    end
    walk(mm, 0)
    local f = io.open(M.DIR .. "minimap_tree.txt", "w")
    if f then
        f:write(table.concat(lines, "\n"), "\n")
        f:close()
    end
end

-- ---------------------------------------------------------------- the counter box

-- the HUD's scale on this screen (pixels per design unit), from the viewport size; ctx: any live object of the world
local function hudScale(ctx)
    local wll = obj("/Script/UMG.Default__WidgetLayoutLibrary")
    if wll then
        local ok, v = pcall(function() return wll:GetViewportSize(ctx) end)
        if ok and type(v) == "table" and num(v.X) and num(v.Y) and v.X > 0 and v.Y > 0 then
            return math.min(v.X / M.DESIGN_W, v.Y / M.DESIGN_H), v.X, v.Y
        end
    end
    return 0.5 -- 1080p
end

-- the sizes to draw, from a src-px texture down to an icon of px pixels: halve while the half is still at least px,
-- then one last draw to px itself. Empty: no smoothing needed (the icon is shown at least as big as the texture).
function M.chain(src, px)
    local sizes, size = {}, math.floor(src)
    while size // 2 >= px - 0.5 and size // 2 >= 8 do
        size = size // 2 -- whole numbers: the render target's size is an int32
        sizes[#sizes + 1] = size
    end
    local final = math.max(8, math.floor(px + 0.5))
    if final < size then sizes[#sizes + 1] = final end
    return sizes
end

-- the game's icon texture of species i, or nil
local function gameIcon(i)
    local s = scan.SPECIES[i]
    local okF, tex = pcall(StaticFindObject, s.icon)
    if okF and valid(tex) then return tex end
    local ok, t = pcall(LoadAsset, s.icon)
    return (ok and valid(t)) and t or nil
end

-- draws src into a new size x size render target (outer: ctx, freed with it); errors on any failure
local function drawInto(krl, ctx, src, size)
    local rt = krl:CreateRenderTarget2D(ctx, size, size, M.RT_FORMAT, { R = 0.0, G = 0.0, B = 0.0, A = 0.0 }, false, false)
    if not valid(rt) then error("CreateRenderTarget2D failed (" .. size .. " px)", 0) end
    local canvasOut, sizeOut, context = {}, {}, {}
    krl:BeginDrawCanvasToRenderTarget(ctx, rt, canvasOut, sizeOut, context)
    local canvas = canvasOut.Canvas
    if not valid(canvas) then error("BeginDrawCanvasToRenderTarget gave no canvas", 0) end
    canvas:K2_DrawTexture(src, { X = 0.0, Y = 0.0 }, { X = size, Y = size }, { X = 0.0, Y = 0.0 }, { X = 1.0, Y = 1.0 },
        { R = 1.0, G = 1.0, B = 1.0, A = 1.0 }, M.RT_BLEND, 0.0, { X = 0.5, Y = 0.5 })
    krl:EndDrawCanvasToRenderTarget(ctx, context)
    return rt
end

-- the game's icon scaled down to px pixels in render targets: texture, description; nil, why on failure
local function smoothed(src, ctx, px)
    local okS, w = pcall(function() return src:Blueprint_GetSizeX() end)
    local srcSize = (okS and num(w) and w > 0) and w or 512
    local sizes = M.chain(srcSize, px)
    if #sizes == 0 then return src, string.format("game icon (%d px, shown at %.0f px: no smoothing needed)", srcSize, px) end
    local krl = obj("/Script/Engine.Default__KismetRenderingLibrary")
    if not krl then return nil, "KismetRenderingLibrary not found" end
    local cur = src
    for _, size in ipairs(sizes) do
        local ok, rt = pcall(drawInto, krl, ctx, cur, size)
        if not ok then return nil, tostring(rt) end
        cur = rt
    end
    return cur, string.format("smoothed in game %d -> %s px", srcSize, table.concat(sizes, " -> "))
end

-- the icon of species i (px: its size on the screen): smoothed, else the game's own, else nil.
-- Made again for every build (never cached: textures can be freed after a map change).
local function texture(i, ctx, px)
    local s = scan.SPECIES[i]
    local src = gameIcon(i)
    if not src then
        if not st.textureWarned[i] then
            st.textureWarned[i] = true
            log("icon of %s not found (%s): its count is shown with a short name", s.name, s.icon)
        end
        return nil
    end
    local tex, info = smoothed(src, ctx, px)
    if not tex then tex, info = src, "game icon (smoothing failed: " .. tostring(info) .. ")" end
    if st.iconInfo[i] ~= info then
        st.iconInfo[i] = info
        log("icon of %s: %s", s.name, info)
    end
    return tex
end

local SHORT = { "MS", "LMS", "MKS" }

local function styleText(tb, size)
    pcall(function()
        local f = tb.Font
        f.Size = size
        pcall(function()
            f.OutlineSettings.OutlineSize = math.max(1, math.floor(size / 12 + 0.5))
            f.OutlineSettings.OutlineColor = { R = 0.0, G = 0.0, B = 0.0, A = 0.85 }
        end)
        tb:SetFont(f)
    end)
    pcall(function() tb:SetColorAndOpacity({ SpecifiedColor = { R = 1.0, G = 1.0, B = 1.0, A = 1.0 }, ColorUseRule = 0 }) end)
    pcall(function() tb:SetShadowOffset({ X = 2.0, Y = 2.0 }) end)
    pcall(function() tb:SetShadowColorAndOpacity({ R = 0.0, G = 0.0, B = 0.0, A = 0.6 }) end)
end

-- a pill: a dark translucent rounded border
local function pill(tree, k)
    local bd = construct("Border", tree)
    pcall(function()
        bd.Background.DrawAs = 4                     -- ESlateBrushDrawType::RoundedBox
        bd.Background.OutlineSettings.RoundingType = 1 -- ESlateBrushRoundingType::HalfHeightRadius (round ends)
    end)
    pcall(function() bd:SetBrushColor({ R = 0.02, G = 0.03, B = 0.06, A = 0.62 }) end)
    pcall(function() bd:SetPadding({ Left = 8 * k, Top = 2 * k, Right = 22 * k, Bottom = 2 * k }) end)
    return bd
end

local function vcenter(slot) pcall(function() slot:SetVerticalAlignment(2) end) return slot end
local function pad(slot, l, t, r, b) pcall(function() slot:SetPadding({ Left = l, Top = t, Right = r, Bottom = b }) end) return slot end

-- HorizontalBox > per species: Border (pill) > HorizontalBox > [ SizeBox > Image | short name, TextBlock ]
local function buildBox(tree, k, ctx)
    local scale = hudScale(ctx)
    local px = M.ICON * k * scale -- the icon's size on the screen
    local box = construct("HorizontalBox", tree)
    local entries = {}
    for i, s in ipairs(scan.SPECIES) do
        local bd = pill(tree, k)
        local row = construct("HorizontalBox", tree)
        bd:SetContent(row)
        local tex = texture(i, ctx, px)
        if tex then
            local img = construct("Image", tree)
            pcall(function() img:SetBrushResourceObject(tex) end) -- a Texture2D or a render target
            local sb = construct("SizeBox", tree)
            sb:SetWidthOverride(M.ICON * k)
            sb:SetHeightOverride(M.ICON * k)
            sb:SetContent(img)
            vcenter(row:AddChildToHorizontalBox(sb))
        else
            local tag = construct("TextBlock", tree)
            pcall(function() tag:SetText(FText(SHORT[i])) end)
            styleText(tag, math.floor(M.FONT * 0.8 * k + 0.5))
            vcenter(pad(row:AddChildToHorizontalBox(tag), 8 * k, 0, 0, 0))
        end
        local tb = construct("TextBlock", tree)
        styleText(tb, math.floor(M.FONT * k + 0.5))
        vcenter(pad(row:AddChildToHorizontalBox(tb), 6 * k, 0, 0, 0))
        pad(box:AddChildToHorizontalBox(bd), i > 1 and 10 * k or 0, 0, 0, 0)
        pcall(function() bd:SetVisibility(COLLAPSED) end)
        entries[i] = { border = bd, text = tb, count = nil, shown = false, species = s.id }
    end
    pcall(function() box:SetVisibility(COLLAPSED) end)
    return box, entries
end

-- ---------------------------------------------------------------- placing

-- centred under the ring: anchored to the minimap's centre, in the middle of the strip below the ring
function M.position()
    local half = M.MAP_SIZE / 2
    return 0.0, (M.RING_BOTTOM + M.MAP_SIZE) / 2 - half + st.offset
end

local function applyPlace()
    if not st.slot then return end
    local x, y = M.position()
    pcall(function() st.slot:SetAnchors({ Minimum = { X = 0.5, Y = 0.5 }, Maximum = { X = 0.5, Y = 0.5 } }) end)
    pcall(function() st.slot:SetAlignment({ X = 0.5, Y = 0.5 }) end)
    pcall(function() st.slot:SetAutoSize(true) end)
    pcall(function() st.slot:SetPosition({ X = x, Y = y }) end)
    pcall(function() st.slot:SetZOrder(100) end)
end

local function attach(mm)
    local root, tree = rootCanvas(mm)
    if not root then return false, tree end
    local box, entries = buildBox(tree, st.size, mm)
    local slot = root:AddChildToCanvas(box)
    if not valid(slot) then return false, "AddChildToCanvas failed" end
    st.host, st.box, st.slot, st.entries = mm, box, slot, entries
    applyPlace()
    local x, y = M.position()
    log("counter placed in the minimap '%s' (centre %+.0f, %+.0f; size %.0f%%)", nameOf(mm), x, y, st.size * 100)
    if not st.dumped then
        st.dumped = true
        pcall(dumpTree, mm)
    end
    return true
end

-- the counter still sits in a live minimap: both valid and our box is one of the live root canvas's children
-- (a freed widget is never a live panel's child, even when its address was reused)
local function alive()
    if not (st.box and valid(st.host) and valid(st.box)) then return false end
    local root = rootCanvas(st.host)
    if not root then return false end
    local a = addr(st.box)
    for _, c in ipairs(children(root)) do
        if addr(c) == a then return true end
    end
    return false
end
M.alive = alive

-- drop the references without touching the widgets (they may be freed)
local function forget()
    st.host, st.box, st.slot, st.entries, st.shown = nil, nil, nil, nil, nil
end

local function remove()
    if alive() then pcall(function() st.box:RemoveFromParent() end) end
    forget()
end
M.remove = remove

-- (re)build when needed: keeps the current minimap while it lives, moves to a new one (map change)
local function ensure()
    local mm, why = M.findMinimap()
    if st.box and not alive() then forget() end -- map change: the old minimap and the counter are gone
    if st.box and (mm == nil or same(mm, st.host)) then return end
    if not mm then
        if why ~= st.lastWhy then
            st.lastWhy = why
            log("nothing shown: %s", tostring(why))
        end
        return
    end
    remove()
    local ok, a, b = pcall(attach, mm)
    if not (ok and a) then
        local err = tostring(ok and b or a)
        if err ~= st.lastWhy then
            st.lastWhy = err
            log("counter could not be added to the minimap: %s", err)
        end
        remove()
        return
    end
    st.lastWhy = nil
end

-- ---------------------------------------------------------------- update (every 30 frames)

local function setShown(on)
    if st.shown == on then return end
    st.shown = on
    pcall(function() st.box:SetVisibility(on and HIT_TEST_INVISIBLE or COLLAPSED) end)
end

-- counts: per species (scan.count); active: the mod is on in Mod Hub
function M.update(counts, active)
    local total = 0
    for i = 1, #scan.SPECIES do total = total + (counts[i] or 0) end
    if total == 0 or not active then
        if st.box then
            if alive() then setShown(false) else forget() end
        end
        return
    end
    ensure()
    if not (st.box and st.entries) then return end
    for i, e in ipairs(st.entries) do
        local n = counts[i] or 0
        if n ~= e.count then
            e.count = n
            pcall(function() e.text:SetText(FText("×" .. n)) end)
        end
        local on = n > 0
        if on ~= e.shown then
            e.shown = on
            pcall(function() e.border:SetVisibility(on and HIT_TEST_INVISIBLE or COLLAPSED) end)
        end
    end
    setShown(true) -- hidden with the minimap by the game (inherited visibility)
end

-- options from Mod Hub: size (factor), offset (design units down). A new size rebuilds the box.
function M.configure(size, offset)
    size, offset = tonumber(size) or 1.0, tonumber(offset) or 0
    local rebuild = math.abs(size - st.size) > 1e-6
    st.size, st.offset = size, offset
    if rebuild then
        remove()
    elseif alive() then
        applyPlace()
    else
        forget()
    end
end

return M
