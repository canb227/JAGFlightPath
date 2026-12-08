-- Which flight masters this character knows (JAGFlightPathCharDB.known), so routes away from a flight master only
-- go through ones you could really fly through. Learned from the game's map (C_TaxiMap.GetTaxiNodesForMap tells
-- discovered from undiscovered) on entering the world and whenever a node is learned (TAXI_NODE_STATUS_CHANGED),
-- and from the flight master's own list (UI/Taxi.lua). Nodes are never forgotten.
local _, ns = ...
local K = {}
ns.Known = K

local FACTION_BIT = { Alliance = 1, Horde = 2 }

function K.FactionBit()
    local f = ns.Clean(UnitFactionGroup("player"))
    return FACTION_BIT[f] or 3
end

-- A node of our faction (or neutral) that exists (Data/Paths.lua).
function K.ForUs(id)
    local n = ns.Nodes[id]
    if not n then return false end
    local fb = K.FactionBit()
    return n[3] == 3 or fb == 3 or n[3] == fb
end

-- A node we can fly through: known, and ours. Before the first scan has found anything, every node of ours
-- counts, so estimates still work on a client that won't say.
function K.Usable(id)
    if not K.ForUs(id) then return false end
    if next(ns.char.known) == nil then return true end
    return ns.char.known[id] == true
end

function K.Learn(id)
    if id and ns.Nodes[id] and not ns.char.known[id] then
        ns.char.known[id] = true
        K.changed = true
    end
end

local function ScanMap(uiMap)
    local ok, nodes = pcall(C_TaxiMap.GetTaxiNodesForMap, uiMap)
    if not ok or type(nodes) ~= "table" then return 0 end
    for _, node in ipairs(nodes) do
        local id = ns.Clean(node.nodeID)
        if id and ns.Clean(node.isUndiscovered) == false then K.Learn(id) end
    end
    return #nodes
end

-- Each continent's map, or its zones' maps where the continent's lists none.
local function Continents()
    local list = {}
    if C_Map and C_Map.GetMapChildrenInfo and Enum and Enum.UIMapType then
        local ok, kids = pcall(C_Map.GetMapChildrenInfo, 947, Enum.UIMapType.Continent)
        if ok and type(kids) == "table" then
            for _, k in ipairs(kids) do list[#list + 1] = ns.Clean(k.mapID) end
        end
    end
    if #list == 0 then list = { 1414, 1415 } end   -- Kalimdor, Eastern Kingdoms
    return list
end

function K.Scan()
    if not (C_TaxiMap and C_TaxiMap.GetTaxiNodesForMap) then return end
    local before = 0
    for _ in pairs(ns.char.known) do before = before + 1 end
    for _, c in ipairs(Continents()) do
        if ScanMap(c) == 0 and C_Map.GetMapChildrenInfo then
            local ok, zones = pcall(C_Map.GetMapChildrenInfo, c, Enum.UIMapType.Zone)
            if ok and type(zones) == "table" then
                for _, z in ipairs(zones) do ScanMap(ns.Clean(z.mapID)) end
            end
        end
    end
    local after = 0
    for _ in pairs(ns.char.known) do after = after + 1 end
    ns.db.diag.known = { before = before, after = after }
end

ns.Ready(function()
    ns.On("PLAYER_ENTERING_WORLD", function() pcall(K.Scan) end)
    pcall(ns.On, "TAXI_NODE_STATUS_CHANGED", function() pcall(K.Scan) end)
end)
