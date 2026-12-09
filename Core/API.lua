-- The public API, the global JAGFlightPath, for anyone who wants flight times. (Just A Good Map's flight points
-- are done from this side, UI/MapPins.lua, through JAGMap's own JAGMap.FlightPins.)
--   JAGFlightPath.Estimate(fromID, toID) -> seconds, route (node IDs), source ("recorded": yours, "shared": other players', or "estimate"); or nil
--   JAGFlightPath.GetOrigin() -> node ID: the one picked on the map, else the nearest known one to you
--   JAGFlightPath.GetPickedOrigin() -> node ID or nil (only one picked by hand)
--   JAGFlightPath.ToggleOrigin(nodeID)  pick a node to time from, or clear it when it's already picked
--   JAGFlightPath.AddTooltipLines(tooltip, nodeID)  the time from the origin to nodeID, for a pin's tooltip
--   JAGFlightPath.RegisterCallback(fn)  fn() runs when the picked origin changes
--   JAGFlightPath.RouteLine(route) -> { x1, y1, x2, y2, ... } world coordinates the flight really follows, and
--       its continent (instance map ID); nil if unknown
local _, ns = ...

local API = { version = ns.version, apiVersion = 1 }
JAGFlightPath = API

local picked
local callbacks = {}

local function Changed()
    local onError = geterrorhandler()
    for _, fn in ipairs(callbacks) do xpcall(fn, onError) end
end

function API.Estimate(from, to)
    if not ns.db then return nil end
    return ns.Estimate.Estimate(from, to)
end

function API.GetPickedOrigin() return picked end

function API.GetOrigin()
    if ns.Taxi.Embedded() and ns.Taxi.CurrentID() then return ns.Taxi.CurrentID(), false end  -- at a flight master
    if picked then return picked, true end
    if ns.Taxi.IsOpen() and ns.Taxi.CurrentID() then return ns.Taxi.CurrentID(), false end
    return ns.db and ns.Estimate.Nearest() or nil, false
end

function API.ToggleOrigin(id)
    if not (id and ns.Nodes[id]) then return end
    if picked == id then picked = nil else picked = id end
    Changed()
end

function API.ClearOrigin()
    if picked then picked = nil Changed() end
end

function API.RouteLine(route) return ns.Estimate.RouteLine(route) end

function API.RegisterCallback(fn) callbacks[#callbacks + 1] = fn end

function API.NodeName(id)
    local n = ns.Nodes[id]
    return n and n[1]
end

function API.AddTooltipLines(tooltip, id)
    if not (ns.db and id and ns.Nodes[id]) then return end
    local origin, byHand = API.GetOrigin()
    if not ns.Known.ForUs(id) then return end
    if ns.Taxi.Embedded() then
        -- Just A Good Map in the flight master window: times from here, and a click flies
        local slot = ns.Taxi.SlotForNode(id)
        local info = slot and ns.Taxi.SlotInfo(slot)
        if not info then return end
        if info.type == "CURRENT" then tooltip:AddLine("You are here.", 0.4, 1, 0.4) return end
        if info.type ~= "REACHABLE" then tooltip:AddLine("You can't fly there from here yet.", 1, 0.3, 0.3, true) return end
        local text = ns.Taxi.TimeText(info.est, info.source)
        local stops = info.route and #info.route - 2 or 0
        if stops > 0 then text = text .. (stops == 1 and "  (1 stop)" or ("  (" .. stops .. " stops)")) end
        tooltip:AddDoubleLine("Flight time", text, 0.4, 0.8, 1, 1, 1, 1)
        if info.cost and GetCoinTextureString then
            tooltip:AddDoubleLine("Cost", GetCoinTextureString(info.cost), 0.4, 0.8, 1, 1, 1, 1)
        end
        tooltip:AddLine("Click to fly here.", 0.6, 0.6, 0.6, true)
        return
    end
    if origin == id then
        if byHand then
            tooltip:AddLine("Timing flights from here. Click again to stop.", 0.4, 0.8, 1, true)
        else
            tooltip:AddLine("Click to time flights from here.", 0.6, 0.6, 0.6, true)
        end
        return
    end
    local fromName = origin and ns.SplitName(ns.Nodes[origin][1])
    if not origin then
        tooltip:AddLine("Click to time flights from here.", 0.6, 0.6, 0.6, true)
        return
    end
    local secs, route, source = ns.Estimate.Estimate(origin, id)
    if secs then
        local stops = #route - 2
        local text = ns.Taxi.TimeText(secs, source)
        if stops > 0 then text = text .. (stops == 1 and "  (1 stop)" or ("  (" .. stops .. " stops)")) end
        tooltip:AddDoubleLine("Flight from " .. fromName, text, 0.4, 0.8, 1, 1, 1, 1)
    else
        tooltip:AddLine("No known flight from " .. fromName .. ".", 0.6, 0.6, 0.6, true)
    end
    tooltip:AddLine(byHand and "Click to time flights from here instead." or "Click to time flights from here.",
        0.6, 0.6, 0.6, true)
end
