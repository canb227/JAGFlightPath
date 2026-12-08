-- Flight times on Just A Good Map, when it's installed: through its JAGMap.FlightPins, click a flight point to
-- time flights from it (it grows, lights up and is ringed; clicking another moves the pick there, clicking it
-- again drops it), then hover another for the time from it and the way the flight really goes, drawn over
-- the map. With nothing picked, times are from the flight master you're at, or the nearest one to you.
local _, ns = ...
local M = {}
ns.MapPins = M

local PICKED_SCALE = 1.4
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

-- The picked one: bigger, lit (its icon again, added on top) and ringed (the game's taxi map glow).
local function Decorate(pin)
    if pin.jagfpRing then return end
    pin.jagfpRing = pin:CreateTexture(nil, "OVERLAY")
    pin.jagfpRing:SetPoint("CENTER")
    pin.jagfpRing:SetSize((pin:GetWidth() or 24) * 1.7, (pin:GetHeight() or 24) * 1.7)
    pin.jagfpRing:SetTexture("Interface\\TaxiFrame\\UI-Taxi-Icon-Highlight")
    pin.jagfpRing:SetBlendMode("ADD")
    pin.jagfpGlow = pin:CreateTexture(nil, "ARTWORK", nil, 1)
    pin.jagfpGlow:SetAllPoints(pin.icon or pin)
    pin.jagfpGlow:SetBlendMode("ADD")
    pin.jagfpGlow:SetAlpha(0.6)
end

function M.ShowPicked()
    if not FP then return end
    local picked = JAGFlightPath.GetPickedOrigin()
    for _, pin in ipairs(FP.Pins()) do
        local on = picked ~= nil and pin.nodeID == picked
        if on then
            Decorate(pin)
            local atlas = pin.icon and pin.icon.GetAtlas and pin.icon:GetAtlas()
            if atlas then pin.jagfpGlow:SetAtlas(atlas) elseif pin.icon then pin.jagfpGlow:SetTexture(pin.icon:GetTexture()) end
        end
        if pin.jagfpRing then
            pin.jagfpRing:SetShown(on)
            pin.jagfpGlow:SetShown(on)
        end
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
