-- Flight times on Just A Good Map, when it's installed: through its JAGMap.FlightPins, click a flight point to
-- time flights from it (it grows and sits in a gold ring; clicking another moves the pick there, clicking it
-- again drops it), then hover another for the time from it and the way the flight really goes, drawn over
-- the map. With nothing picked, times are from the flight master you're at, or the nearest one to you.
local _, ns = ...
local M = {}
ns.MapPins = M

local PICKED_SCALE = 1.25
local ROUTE_COLOUR = { 1, 0.82, 0.1, 0.95 }

local FP                        -- JAGMap.FlightPins
local lines = {}
local routeWorld, routeInstance -- the route on show, world points { x1, y1, ... }
local routeNodes                -- ... or, where its points are unknown, its nodes (drawn pin to pin)

local function Line(i)
    local l = lines[i]
    if not l then
        l = FP.Layer():CreateLine(nil, "BACKGROUND")
        lines[i] = l
    end
    return l
end

local function HideRoute()
    routeWorld, routeNodes = nil, nil
    for _, l in ipairs(lines) do l:Hide() end
end

local function PlaceRoute()
    local n = 0
    local layer = FP.Layer()
    if routeWorld then
        local px, py = FP.WorldToLayer(routeInstance, routeWorld[1], routeWorld[2])
        for k = 3, #routeWorld - 1, 2 do
            local x, y = FP.WorldToLayer(routeInstance, routeWorld[k], routeWorld[k + 1])
            if not (px and x) then break end
            n = n + 1
            local l = Line(n)
            l:ClearAllPoints()
            l:SetColorTexture(ROUTE_COLOUR[1], ROUTE_COLOUR[2], ROUTE_COLOUR[3], ROUTE_COLOUR[4])
            l:SetThickness(3)
            l:SetStartPoint("TOPLEFT", layer, px, -py)
            l:SetEndPoint("TOPLEFT", layer, x, -y)
            l:Show()
            px, py = x, y
        end
    elseif routeNodes then
        for i = 1, #routeNodes - 1 do
            local a, b = FP.PinForNode(routeNodes[i]), FP.PinForNode(routeNodes[i + 1])
            if a and b and a:IsShown() and b:IsShown() then
                n = n + 1
                local l = Line(n)
                l:ClearAllPoints()
                l:SetColorTexture(ROUTE_COLOUR[1], ROUTE_COLOUR[2], ROUTE_COLOUR[3], ROUTE_COLOUR[4])
                l:SetThickness(3)
                l:SetStartPoint("CENTER", a)
                l:SetEndPoint("CENTER", b)
                l:Show()
            end
        end
    end
    for i = n + 1, #lines do lines[i]:Hide() end
end

local function ShowRoute(pin)
    HideRoute()
    local origin = JAGFlightPath.GetOrigin()
    if not origin or origin == pin.nodeID then return end
    local secs, route = ns.Estimate.Estimate(origin, pin.nodeID)
    if not secs then return end
    local pts, instance = ns.Estimate.RouteLine(route)
    if pts and #pts >= 4 then
        routeWorld, routeInstance = pts, instance
    else
        routeNodes = route
    end
    PlaceRoute()
end

-- For the flight master window with Just A Good Map in it (UI/Taxi.lua): the route to a node, from the origin.
function M.ShowRouteTo(nodeID)
    if not FP then return end
    if nodeID then ShowRoute({ nodeID = nodeID }) else HideRoute() end
end

-- The picked one: a little bigger, in a thin gold ring (the game's own "services-ring"; the other rings the client
-- has are heavier or tinted), behind the icon. Plain blending: no additive glow to blow it out.
local RING_NUDGE_X, RING_NUDGE_Y = 0.02, 0.06   -- of the icon's width: the ring moved left and down
local RINGS = { "services-ring", "plunderstorm-waypoint-ring", "worldquest-tracker-ring" }
local function Decorate(pin)
    if pin.jagfpRing then return end
    local ring = pin:CreateTexture(nil, "BACKGROUND", nil, -1)
    local icon = pin.icon or pin
    local w = icon:GetWidth() or 24
    if w <= 0 then w = 24 end
    -- centred on the boot as it looks, not on its square: the art's weight (the boot's sole) sits a little low and
    -- left in its icon, and in game it showed ~2 px under the ring's centre. Not snapped to the pixel grid on its
    -- own, so it doesn't land a pixel off the icon it rings.
    ring:SetPoint("CENTER", icon, "CENTER", -RING_NUDGE_X * w, -RING_NUDGE_Y * w)
    if ring.SetSnapToPixelGrid then ring:SetSnapToPixelGrid(false) ring:SetTexelSnappingBias(0) end
    ring:SetSize(w * 1.8, w * 1.8)
    for _, atlas in ipairs(RINGS) do
        if ns.HasAtlas(atlas) then ring:SetAtlas(atlas) break end
    end
    pin.jagfpRing = ring
end

function M.ShowPicked()
    if not FP then return end
    local picked = JAGFlightPath.GetPickedOrigin()
    for _, pin in ipairs(FP.Pins()) do
        local on = picked ~= nil and pin.nodeID == picked
        if on then
            Decorate(pin)
        end
        if pin.jagfpRing then pin.jagfpRing:SetShown(on) end
        if on or pin.extraScale then
            FP.SetPinScale(pin, on and PICKED_SCALE or nil)
            pin:SetFrameLevel((FP.Layer():GetFrameLevel() or 0) + (on and 10 or 1))   -- on top of its neighbours
        end
    end
end

local handler = { name = "JAGFlightPath" }

function handler.OnEnter(pin, tooltip)
    if not pin.nodeID or pin.undiscovered then return end
    JAGFlightPath.AddTooltipLines(tooltip, pin.nodeID)
    ShowRoute(pin)
end

function handler.OnLeave() HideRoute() end

function handler.OnClick(pin)
    if not (pin.nodeID and ns.Nodes[pin.nodeID]) then return false end
    if ns.Taxi.Embedded() then return ns.Taxi.FlyTo(pin.nodeID) end  -- in the flight master window: fly there
    JAGFlightPath.ToggleOrigin(pin.nodeID)       -- (its callback redraws the pick)
    if pin:IsMouseOver() and pin:GetScript("OnEnter") then pin:GetScript("OnEnter")(pin) end  -- tooltip from the new origin
    return true
end

function handler.OnScan() M.ShowPicked() end
function handler.OnViewChanged() PlaceRoute() end

ns.Ready(function()
    local api = JAGMap and JAGMap.FlightPins
    if not (api and api.apiVersion and api.apiVersion >= 1) then return end
    FP = api
    FP.RegisterHandler(handler)
    JAGFlightPath.RegisterCallback(M.ShowPicked)
    ns.db.diag.jagmap = true
end)
