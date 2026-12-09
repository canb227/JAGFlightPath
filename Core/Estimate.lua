-- Flight times. A route is a list of node IDs (from, stops..., to). Its time is, best first:
--   1. the average of your recorded flights along exactly that route (JAGFlightPathDB.flights), else the
--      median of the times other players sent for it (JAGFlightPathDB.shared, Core/Share.lua);
--   2. the sum of its hops, each timed the same way, or its length along the
--      flight's own points (Data/Paths.lua) over the taxi's speed, plus any stops on the way.
-- The speed starts at the game's taxi speed (~430% of a 7 yd/s run) and is fitted to your recorded flights:
-- all their yards over all their seconds (shared ones too, where you haven't flown the route), which also folds
-- in take-off and landing.
local _, ns = ...
local E = {}
ns.Estimate = E

local DEFAULT_SPEED = 30        -- yards per second
local MIN_SAMPLES_YARDS = 1500  -- fit the speed once this much recorded flying is known

ns.NameToID = {}
for id, n in pairs(ns.Nodes) do
    -- two Booty Bays (one per faction): the name alone picks ours later (E.IDForName)
    local list = ns.NameToID[n[1]] or {}
    list[#list + 1] = id
    ns.NameToID[n[1]] = list
end

function E.IDForName(name)
    local list = name and ns.NameToID[name]
    if not list then return nil end
    for _, id in ipairs(list) do if ns.Known.ForUs(id) then return id end end
    return list[1]
end

function E.Key(route) return table.concat(route, ">") end

function E.Path(a, b)
    local from = ns.Paths[a]
    return from and from[b]
end

function E.RouteYards(route)
    local yards, stops = 0, 0
    for i = 1, #route - 1 do
        local p = E.Path(route[i], route[i + 1])
        if not p then return nil end
        yards, stops = yards + p[1], stops + p[3]
    end
    return yards, stops
end

local speed
function E.Speed()
    if speed then return speed end
    local yards, secs = 0, 0
    for key, rec in pairs(ns.db.flights) do
        local route = {}
        for id in key:gmatch("%d+") do route[#route + 1] = tonumber(id) end
        local y, stops = E.RouteYards(route)
        if y and rec.n and rec.n > 0 and rec.sum > 0 then
            yards, secs = yards + y * rec.n, secs + rec.sum - stops * rec.n
        end
    end
    for key in pairs(ns.db.shared or {}) do
        if not ns.db.flights[key] then
            local t = ns.Share and ns.Share.Enabled() and ns.Share.Time(key)
            local route = {}
            for id in key:gmatch("%d+") do route[#route + 1] = tonumber(id) end
            local y, stops = E.RouteYards(route)
            if y and t and t > stops then yards, secs = yards + y, secs + t - stops end
        end
    end
    speed = DEFAULT_SPEED
    if yards >= MIN_SAMPLES_YARDS and secs > 0 then
        speed = math.max(15, math.min(60, yards / secs))
    end
    return speed
end
function E.Invalidate() speed = nil end

-- A route's known time, and whose: "recorded" (yours) or "shared" (other players'); nil if neither.
local function Recorded(key)
    local rec = ns.db.flights[key]
    if rec and rec.n and rec.n > 0 then return rec.sum / rec.n, "recorded" end
    local t = ns.Share and ns.Share.Enabled() and ns.Share.Time(key)
    if t then return t, "shared" end
end

-- A time that's known, not worked out from the route's length.
function E.Exact(source) return source == "recorded" or source == "shared" end

-- Seconds for one hop.
function E.HopSeconds(a, b)
    local t = Recorded(a .. ">" .. b)
    if t then return t, true end
    local p = E.Path(a, b)
    if not p then return nil end
    return p[1] / E.Speed() + p[3], false
end

-- Seconds for a route, and where it came from: "recorded" (you flew just so before), "shared" (others did),
-- "estimate".
function E.Time(route)
    if not route or #route < 2 then return nil end
    local t, source = Recorded(E.Key(route))
    if t then return t, source end
    local total = 0
    for i = 1, #route - 1 do
        local s = E.HopSeconds(route[i], route[i + 1])
        if not s then return nil end
        total = total + s
    end
    return total, "estimate"
end

-- The route the game would fly from one known node to another: the one seen at a flight master if it still
-- only uses nodes we know, else the quickest through known nodes (Dijkstra on hop times).
function E.FindRoute(from, to)
    if not (from and to) or from == to then return nil end
    local seen = ns.db.routes[from .. ">" .. to]
    if seen then
        local route, ok = {}, true
        for id in seen:gmatch("%d+") do
            id = tonumber(id)
            route[#route + 1] = id
            if not ns.Known.Usable(id) then ok = false end
        end
        if ok and #route >= 2 then return route end
    end
    if not (ns.Known.Usable(from) and ns.Known.Usable(to)) then return nil end
    local dist, prev, done = { [from] = 0 }, {}, {}
    while true do
        local u, best = nil, math.huge
        for id, d in pairs(dist) do
            if not done[id] and d < best then u, best = id, d end
        end
        if not u or u == to then break end
        done[u] = true
        for v in pairs(ns.Paths[u] or {}) do
            if not done[v] and ns.Known.Usable(v) then
                local s = E.HopSeconds(u, v)
                if s and best + s < (dist[v] or math.huge) then dist[v], prev[v] = best + s, u end
            end
        end
    end
    if not dist[to] then return nil end
    local route, id = {}, to
    while id do
        table.insert(route, 1, id)
        id = prev[id]
    end
    return route
end

-- from, to (node IDs) -> seconds, route, source; nil if there's no known way.
function E.Estimate(from, to)
    local route = E.FindRoute(from, to)
    if not route then return nil end
    local t, source = E.Time(route)
    return t, route, source
end

-- Nearest known flight master to where you stand, on your continent (C_Map's world position).
function E.Nearest()
    if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetWorldPosFromMapPos) then return nil end
    local ok, mapID = pcall(C_Map.GetBestMapForUnit, "player")
    mapID = ok and ns.Clean(mapID)
    if not mapID then return nil end
    local ok2, pos = pcall(C_Map.GetPlayerMapPosition, mapID, "player")
    if not ok2 or not pos then return nil end
    local ok3, continent, world = pcall(C_Map.GetWorldPosFromMapPos, mapID, pos)
    if not ok3 or not world then return nil end
    continent = ns.Clean(continent)
    local x, y = world:GetXY()
    x, y = ns.Clean(x), ns.Clean(y)
    if not (continent and x and y) then return nil end
    local best, bestD
    for id, n in pairs(ns.Nodes) do
        if n[2] == continent and ns.Known.Usable(id) then
            local d = (n[4] - x) ^ 2 + (n[5] - y) ^ 2
            if not bestD or d < bestD then best, bestD = id, d end
        end
    end
    return best
end

-- The way a route really goes: its flights' own points (Data/Points.lua) one after another, as world x, y pairs,
-- and the continent (instance) they're on. nil when a hop has none.
function E.RouteLine(route)
    if not route or #route < 2 then return nil end
    local n = ns.Nodes[route[1]]
    local out = {}
    for i = 1, #route - 1 do
        local from = ns.PathPoints[route[i]]
        local pts = from and from[route[i + 1]]
        if not pts then return nil end
        local start = (#out > 0) and 3 or 1        -- a hop starts where the last one ended
        for k = start, #pts do out[#out + 1] = pts[k] end
    end
    return out, n and n[2]
end
