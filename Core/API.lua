-- The public API, for Just A Good Map (and anyone else): the global JAGFlightPath. JAGMap uses it, only when
-- this addon is loaded, to time flights between the flight points on its map: click one to fly from it, hover
-- another for the time.
--   JAGFlightPath.Estimate(fromID, toID) -> seconds, route (node IDs), source ("recorded" or "estimate"); or nil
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
