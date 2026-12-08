-- MetalDetector: counts the loaded wild metal monsters.
-- Field monsters are actors BP_M###_##_<Model>_C that own a FieldEnemyComponent. Going
-- through the components skips the player's own monsters and the menu models (BP_..._AnimModel), which have none.
local M = {}

-- in display order; class = the start of the field actor's class name, icon = the species' monster icon
M.SPECIES = {
    { id = "slime", name = "Metal Slime", class = "BP_M000_02_MetalSlime",
      icon = "/Game/2D/Texture/Icon/IconMonster/IconMons_M000_02_MetalSlime.IconMons_M000_02_MetalSlime" },
    { id = "liquid", name = "Liquid Metal Slime", class = "BP_M084_01_HagureMetal",
      icon = "/Game/2D/Texture/Icon/IconMonster/IconMons_M084_01_HagureMetal.IconMons_M084_01_HagureMetal" },
    { id = "king", name = "Metal King Slime", class = "BP_M011_01_MetalKing",
      icon = "/Game/2D/Texture/Icon/IconMonster/IconMons_M011_01_MetalKing.IconMons_M011_01_MetalKing" },
}

local function valid(o)
    if o == nil then return false end
    local ok, r = pcall(function() return o:IsValid() end)
    return ok and r == true
end

local function nameOf(o)
    local ok, n = pcall(function() return o:GetFName():ToString() end)
    return ok and type(n) == "string" and n or nil
end

-- which species an actor name belongs to (index into M.SPECIES), or nil
function M.speciesOf(name)
    if type(name) ~= "string" then return nil end
    for i, s in ipairs(M.SPECIES) do
        if name:sub(1, #s.class) == s.class then return i end
    end
    return nil
end

-- counts[i] = loaded field monsters of M.SPECIES[i]; second result = all field monsters seen
function M.count()
    local counts = {}
    for i = 1, #M.SPECIES do counts[i] = 0 end
    local ok, list = pcall(FindAllOf, "FieldEnemyComponent")
    if not ok or type(list) ~= "table" then return counts, 0 end
    local seen, total = {}, 0
    for _, c in ipairs(list) do
        if valid(c) then
            local okO, owner = pcall(function() return c:GetOwner() end)
            if okO and valid(owner) then
                local name = nameOf(owner)
                if name and not name:find("^Default__") and not seen[name] then
                    seen[name] = true -- one actor = one monster, even with two components
                    total = total + 1
                    local i = M.speciesOf(name)
                    if i then counts[i] = counts[i] + 1 end
                end
            end
        end
    end
    return counts, total
end

function M.describe(counts)
    local parts = {}
    for i, s in ipairs(M.SPECIES) do parts[#parts + 1] = string.format("%s %d", s.name, counts[i] or 0) end
    return table.concat(parts, ", ")
end

return M
