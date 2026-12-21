-- The flight master. When the game opens its flight map (TAXIMAP_OPENED), every destination is read from the
-- game's own taxi API (NumTaxiNodes, TaxiNodeGetType, TaxiGetNodeSlot for each hop of its route) and timed
-- (Core/Estimate.lua). Then, by default, our own window takes the game's place: the continent's world map (its
-- zones and their borders; the game's flat taxi map if that can't be had) with the game's node icons, each
-- reachable one marked with its time, and the way each flight really goes; beside it, a list of every
-- destination with its time, stops and cost, searchable and sortable. A click on either flies (TakeTaxiNode).
-- The game's window stays open under ours, see-through (it owns the flight master session: its closing ends it,
-- Escape closes it, and closing ours closes the session), so nothing of the game's is replaced or written into.
-- With the window off (`/jagfp window`), the game's own window is used and its node tooltips get the time.
local _, ns = ...
local T = {}
ns.Taxi = T

local MAP_H = 460               -- the map's height in our window; its width follows the map art's shape
local LIST_W = 340
local CONTINENT_MAPS = { [0] = 1415, [1] = 1414 }  -- instance -> its continent's world map (Eastern Kingdoms, Kalimdor)
local mapW, mapH = MAP_H, MAP_H
local ROW = 40
local ICONS = {
    CURRENT = "Interface\\TaxiFrame\\UI-Taxi-Icon-Green",
    REACHABLE = "Interface\\TaxiFrame\\UI-Taxi-Icon-White",
    DISTANT = "Interface\\TaxiFrame\\UI-Taxi-Icon-Nub",
    UNREACHABLE = "Interface\\TaxiFrame\\UI-Taxi-Icon-White",
}

local slots, currentSlot = {}, nil
local UseTaxiArt, RestoreGame      -- (further down; the window's OnHide needs RestoreGame)
local open = false
local frame, mapInset, mapFrame, mapCanvas, mapOverlay, mapArt, scrollBox, searchBox, footer, sortDropdown
local nodeButtons, lines = {}, {}
local gameFrame                 -- the game's own window we sit over, while open
local hoveredSlot
local jagHost, jagToggle        -- Just A Good Map in our window (JAGMap.Embed): the frame it fills, its checkbox
local embedded = false
local EMBED_W = 720             -- the map's width with Just A Good Map in it (our own map follows the art's shape)

-- ---- reading the flight master ----------------------------------------------------------------------------

function T.SlotInfo(slot) return slots[slot] end
function T.IsOpen() return open end
function T.CurrentID() return currentSlot and slots[currentSlot] and slots[currentSlot].id end
function T.Embedded() return embedded end

function T.SlotForNode(id)
    for slot, info in pairs(slots) do if info.id == id then return slot end end
end

-- A click on a flight point of Just A Good Map in our window: fly there if we can. True: the click was ours.
function T.FlyTo(id)
    local slot = T.SlotForNode(id)
    local info = slot and slots[slot]
    if info and info.type == "REACHABLE" then TakeTaxiNode(slot) end
    return true
end

local function SlotIDs()
    local ids = {}
    if not (C_TaxiMap and C_TaxiMap.GetAllTaxiNodes and GetTaxiMapID) then return ids end
    local okMap, mapID = pcall(GetTaxiMapID)
    mapID = okMap and ns.Clean(mapID)
    if not mapID then return ids end
    local ok, nodes = pcall(C_TaxiMap.GetAllTaxiNodes, mapID)
    if not ok or type(nodes) ~= "table" then return ids end
    for _, n in ipairs(nodes) do
        local slot, id = ns.Clean(n.slotIndex), ns.Clean(n.nodeID)
        if slot and id then ids[slot] = id end
    end
    return ids
end

function T.Scan()
    wipe(slots)
    currentSlot = nil
    local n = ns.Clean(NumTaxiNodes()) or 0
    local ids = SlotIDs()
    local unresolved = 0
    for slot = 1, n do
        local kind = ns.Clean(TaxiNodeGetType(slot)) or "NONE"
        local name = ns.Clean(TaxiNodeName(slot))
        local id = ids[slot] or ns.Estimate.IDForName(name)
        if not id and kind ~= "NONE" then unresolved = unresolved + 1 end
        local x, y = TaxiNodePosition(slot)
        local place, zone = ns.SplitName(name)
        slots[slot] = { slot = slot, type = kind, name = name, place = place, zone = zone, id = id,
            tx = ns.Clean(x), ty = ns.Clean(y) }
        if kind == "CURRENT" then currentSlot = slot end
        if kind == "CURRENT" or kind == "REACHABLE" then ns.Known.Learn(id) end
    end
    for slot = 1, n do
        local s = slots[slot]
        if s.type == "REACHABLE" then
            s.cost = ns.Clean(TaxiNodeCost(slot))
            local hops = ns.Clean(GetNumRoutes(slot)) or 0
            local route, nodes = {}, {}
            for h = 1, hops do
                local src = ns.Clean(TaxiGetNodeSlot(slot, h, true))
                local dst = ns.Clean(TaxiGetNodeSlot(slot, h, false))
                if h == 1 then nodes[1] = src end
                nodes[#nodes + 1] = dst
            end
            for i, sl in ipairs(nodes) do
                route[i] = slots[sl] and slots[sl].id
                if not route[i] then route = nil break end
            end
            s.routeSlots, s.hops = nodes, hops
            if route and #route >= 2 then
                s.route = route
                s.est, s.source = ns.Estimate.Time(route)
                ns.db.routes[route[1] .. ">" .. route[#route]] = ns.Estimate.Key(route)
                for _, id in ipairs(route) do ns.Known.Learn(id) end
            end
        end
    end
    ns.db.diag.taxi = { nodes = n, unresolved = unresolved, current = currentSlot and slots[currentSlot].name,
        mapID = GetTaxiMapID and ns.Clean(select(2, pcall(GetTaxiMapID))) or nil }
end

-- "~1:23" for an estimate, "1:23" for a time you or other players have flown
function T.TimeText(est, source)
    if not est then return "|cff808080?|r" end
    if ns.Estimate.Exact(source) then return ns.Clock(est) end
    return "|cffc0c0c0~" .. ns.Clock(est) .. "|r"
end

-- ---- the window --------------------------------------------------------------------------------------------

local function Line(i)
    local l = lines[i]
    if l then return l end
    l = mapOverlay:CreateLine(nil, "ARTWORK")
    lines[i] = l
    return l
end

-- World position -> taxi map fraction: fitted (least squares, u and v each linear in world x and y) to where the
-- game puts this flight master's nodes on its map (TaxiNodePosition) and where they stand in the world (the
-- start of their flights, Data/Paths.lua). Needs three nodes of this continent that aren't in a line.
local fit
local function Solve3(m, r)
    local function det(a)
        return a[1][1] * (a[2][2] * a[3][3] - a[2][3] * a[3][2]) - a[1][2] * (a[2][1] * a[3][3] - a[2][3] * a[3][1])
            + a[1][3] * (a[2][1] * a[3][2] - a[2][2] * a[3][1])
    end
    local d = det(m)
    if math.abs(d) < 1e-9 then return nil end
    local out = {}
    for c = 1, 3 do
        local a = { { m[1][1], m[1][2], m[1][3] }, { m[2][1], m[2][2], m[2][3] }, { m[3][1], m[3][2], m[3][3] } }
        for row = 1, 3 do a[row][c] = r[row] end
        out[c] = det(a) / d
    end
    return out
end

local function FitMap()
    fit = nil
    local here = currentSlot and slots[currentSlot]
    local continent = here and here.id and ns.Nodes[here.id] and ns.Nodes[here.id][2]
    if not continent then return end
    local m = { { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 } }
    local ru, rv, n = { 0, 0, 0 }, { 0, 0, 0 }, 0
    local ox, oy                                    -- centred on the first node, for a well-conditioned sum
    for _, info in pairs(slots) do
        local node = info.id and ns.Nodes[info.id]
        if node and node[2] == continent and info.mx and info.my and info.type ~= "NONE" then
            ox, oy = ox or node[4], oy or node[5]
            local row = { (node[4] - ox) / 1000, (node[5] - oy) / 1000, 1 }
            for i = 1, 3 do
                for j = 1, 3 do m[i][j] = m[i][j] + row[i] * row[j] end
                ru[i] = ru[i] + row[i] * info.mx
                rv[i] = rv[i] + row[i] * info.my
            end
            n = n + 1
        end
    end
    if n < 3 then return end
    local a, b = Solve3(m, ru), Solve3(m, rv)
    if a and b then fit = { a = a, b = b, ox = ox, oy = oy, continent = continent } end
end

local function WorldToMap(wx, wy)
    local x, y = (wx - fit.ox) / 1000, (wy - fit.oy) / 1000
    return (fit.a[1] * x + fit.a[2] * y + fit.a[3]) * mapW, (fit.b[1] * x + fit.b[2] * y + fit.b[3]) * mapH
end

-- The way the route really flies, as lines on our map; or straight from node to node if we can't place it.
local ROUTE_COLOUR = { 1, 0.82, 0.1, 0.95 }
local OVERVIEW_COLOUR = { 1, 0.9, 0.6, 0.55 }
-- The lines on show, in map units ({ x1, y1, x2, y2 } each, y down), placed over the view by PlaceLines.
local segs, segCount = {}, 0

local function PlaceLines()
    local MV = ns.MapView
    for i = 1, segCount do
        local sg, l = segs[i], lines[i]
        local x1, y1 = MV.ToView(sg[1], sg[2])
        local x2, y2 = MV.ToView(sg[3], sg[4])
        l:ClearAllPoints()
        l:SetStartPoint("TOPLEFT", mapOverlay, x1, -y1)
        l:SetEndPoint("TOPLEFT", mapOverlay, x2, -y2)
    end
end

local function DrawRoute(slot)
    local count = 0
    local function Segment(x1, y1, x2, y2, colour, thickness)
        count = count + 1
        local l = Line(count)
        local sg = segs[count] or {}
        sg[1], sg[2], sg[3], sg[4] = x1, y1, x2, y2
        segs[count] = sg
        l:SetColorTexture(colour[1], colour[2], colour[3], colour[4])
        l:SetThickness(thickness)
        l:Show()
    end
    local function Trace(route, routeSlots, colour, thickness)
        local pts, continent = ns.Estimate.RouteLine(route)
        if pts and fit and continent == fit.continent then
            local px, py = WorldToMap(pts[1], pts[2])
            for k = 3, #pts - 1, 2 do
                local x, y = WorldToMap(pts[k], pts[k + 1])
                Segment(px, py, x, y, colour, thickness)
                px, py = x, y
            end
            return
        end
        for i = 1, #(routeSlots or {}) - 1 do
            local a, b = slots[routeSlots[i]], slots[routeSlots[i + 1]]
            if a and b and a.mx and b.mx then
                Segment(a.mx * mapW, a.my * mapH, b.mx * mapW, b.my * mapH, colour, thickness)
            end
        end
    end
    -- distant nodes only show while a route goes through them
    for s, b in pairs(nodeButtons) do
        if slots[s] and slots[s].type == "DISTANT" then b:Hide() end
    end
    local info = slot and slots[slot]
    if info and info.routeSlots then
        for _, s in ipairs(info.routeSlots) do if nodeButtons[s] then nodeButtons[s]:Show() end end
        Trace(info.route, info.routeSlots, ROUTE_COLOUR, 3)
    elseif currentSlot then
        for _, sInfo in pairs(slots) do
            if sInfo.type == "REACHABLE" and sInfo.hops == 1 then
                Trace(sInfo.route, sInfo.routeSlots, OVERVIEW_COLOUR, 2)
            end
        end
    end
    for i = count + 1, #lines do lines[i]:Hide() end
    segCount = count
    PlaceLines()
end

local function NodeTooltip(owner, info)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:AddLine(info.place or info.name or "?", 1, 0.82, 0)
    if info.zone then GameTooltip:AddLine(info.zone, 0.8, 0.8, 0.8) end
    if info.type == "CURRENT" then
        GameTooltip:AddLine(TAXINODEYOUAREHERE or "You are here.", 1, 1, 1, true)
    elseif info.type == "REACHABLE" then
        local stops = (info.hops or 1) - 1
        GameTooltip:AddDoubleLine("Flight time", T.TimeText(info.est, info.source), 1, 1, 1, 1, 1, 1)
        if stops > 0 then
            GameTooltip:AddDoubleLine("Stops", tostring(stops), 1, 1, 1, 1, 1, 1)
        end
        if info.cost and GetCoinTextureString then
            GameTooltip:AddDoubleLine("Cost", GetCoinTextureString(info.cost), 1, 1, 1, 1, 1, 1)
        end
        if info.source == "shared" then
            GameTooltip:AddLine("Flown by other players of the addon; yours once you've flown it.", 0.6, 0.6, 0.6, true)
        elseif info.source ~= "recorded" and info.est then
            GameTooltip:AddLine("Estimated from the route; learned once you or another player has flown it.", 0.6, 0.6, 0.6, true)
        end
    else
        GameTooltip:AddLine("You can't fly there from here yet.", 1, 0.3, 0.3, true)
    end
    GameTooltip:Show()
end

local function Fly(slot)
    local info = slots[slot]
    if info and info.type == "REACHABLE" then TakeTaxiNode(slot) end
end

local function SetHovered(slot)
    hoveredSlot = slot
    DrawRoute(slot)
    if embedded and ns.MapPins and ns.MapPins.ShowRouteTo then
        ns.MapPins.ShowRouteTo(slot and slots[slot] and slots[slot].id)
    end
    if scrollBox then
        scrollBox:ForEachFrame(function(row)
            if row.highlight then row.highlight:SetShown(row.slot == slot) end
        end)
    end
    for s, b in pairs(nodeButtons) do
        if b.glow then b.glow:SetShown(s == slot) end
    end
end

local function NodeButton(slot)
    local b = nodeButtons[slot]
    if b then return b end
    b = CreateFrame("Button", nil, mapOverlay)
    b:SetSize(16, 16)
    b:SetFrameLevel((mapOverlay:GetFrameLevel() or 0) + 5)
    b:RegisterForClicks("LeftButtonUp")
    -- presses go on to the map too, so a drag that starts on an icon still pans (and isn't a click)
    b:HookScript("OnMouseDown", function(_, button) ns.MapView.MouseDown(button) end)
    b:HookScript("OnMouseUp", function(_, button) ns.MapView.MouseUp(button) end)
    b:SetHighlightTexture("Interface\\TaxiFrame\\UI-Taxi-Icon-Highlight", "ADD")
    b.glow = b:CreateTexture(nil, "OVERLAY")
    b.glow:SetPoint("CENTER")
    b.glow:SetSize(32, 32)
    b.glow:SetTexture("Interface\\TaxiFrame\\UI-Taxi-Icon-Highlight")
    b.glow:SetBlendMode("ADD")
    b.glow:Hide()
    b.label = mapOverlay:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmallOutline")
    b.label:SetPoint("TOP", b, "BOTTOM", 0, 1)
    b:SetScript("OnEnter", function(self)
        local info = slots[self.slot]
        if not info then return end
        NodeTooltip(self, info)
        if info.type == "REACHABLE" then SetHovered(self.slot) end
    end)
    b:SetScript("OnLeave", function(self)
        if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
        SetHovered(nil)
    end)
    b:SetScript("OnClick", function(self) if not ns.MapView.WasDrag() then Fly(self.slot) end end)
    b.slot = slot
    nodeButtons[slot] = b
    return b
end

-- Icons (and their times) over the view, one size at every zoom, where their map points are now.
local function PlacePins()
    local MV = ns.MapView
    for slot, b in pairs(nodeButtons) do
        local info = slots[slot]
        if info and info.px then
            local x, y = MV.ToView(info.px, info.py)
            b:ClearAllPoints()
            b:SetPoint("CENTER", mapOverlay, "TOPLEFT", math.floor(x + 0.5), -math.floor(y + 0.5))
        end
    end
end

local function LayoutNodes()
    for _, b in pairs(nodeButtons) do b:Hide() b.label:Hide() end
    for slot, info in pairs(slots) do
        info.px, info.py = nil, nil
        if info.type ~= "NONE" and info.mx and info.my then
            local b = NodeButton(slot)
            info.px, info.py = info.mx * mapW, info.my * mapH
            b:SetNormalTexture(ICONS[info.type] or ICONS.REACHABLE)
            b:SetAlpha(info.type == "UNREACHABLE" and 0.5 or 1)
            b:SetShown(info.type ~= "DISTANT")
            if info.type == "REACHABLE" and ns.db.mapTimes ~= false then
                b.label:SetText(T.TimeText(info.est, info.source))
                b.label:Show()
            end
        end
    end
    PlacePins()
end

-- ---- the destination list ----------------------------------------------------------------------------------

local SORTS = {
    time = function(a, b)
        if (a.est ~= nil) ~= (b.est ~= nil) then return a.est ~= nil end
        if a.est and b.est and a.est ~= b.est then return a.est < b.est end
        return (a.place or "") < (b.place or "")
    end,
    name = function(a, b) return (a.place or "") < (b.place or "") end,
    zone = function(a, b)
        if (a.zone or "") ~= (b.zone or "") then return (a.zone or "") < (b.zone or "") end
        return (a.place or "") < (b.place or "")
    end,
}
local SORT_NAMES = { { "time", "Quickest first" }, { "name", "By name" }, { "zone", "By zone" } }

local function Matches(info, text)
    if text == "" then return true end
    local hay = ((info.name or "") .. " " .. (info.zone or "")):lower()
    return hay:find(text, 1, true) ~= nil
end

local function InitRow(row, info)
    if not row.made then
        row.made = true
        row:SetHeight(ROW)
        local hl = row:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        ns.SetArt(hl, "Options_List_Hover", "Interface\\QuestFrame\\UI-QuestTitleHighlight")
        hl:SetBlendMode("ADD")
        hl:SetAlpha(0.6)
        row.highlight = row:CreateTexture(nil, "BACKGROUND")
        row.highlight:SetAllPoints()
        ns.SetArt(row.highlight, "Options_List_Active", "Interface\\QuestFrame\\UI-QuestTitleHighlight")
        row.highlight:SetAlpha(0.35)
        row.highlight:Hide()
        row.name = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        row.name:SetPoint("TOPLEFT", 10, -5)
        row.name:SetPoint("RIGHT", -86, 0)
        row.name:SetJustifyH("LEFT")
        row.name:SetWordWrap(false)
        row.sub = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.sub:SetPoint("TOPLEFT", row.name, "BOTTOMLEFT", 0, -3)
        row.sub:SetPoint("RIGHT", -86, 0)
        row.sub:SetJustifyH("LEFT")
        row.sub:SetTextColor(0.7, 0.7, 0.7)
        row.sub:SetWordWrap(false)
        row.time = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightMedium")
        row.time:SetPoint("TOPRIGHT", -10, -4)
        row.time:SetJustifyH("RIGHT")
        row.cost = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.cost:SetPoint("TOPRIGHT", row.time, "BOTTOMRIGHT", 0, -2)
        row.cost:SetJustifyH("RIGHT")
        row:RegisterForClicks("LeftButtonUp")
        row:SetScript("OnClick", function(self) Fly(self.slot) end)
        row:SetScript("OnEnter", function(self)
            SetHovered(self.slot)
            local b = nodeButtons[self.slot]
            if b and slots[self.slot] then NodeTooltip(self, slots[self.slot]) end
        end)
        row:SetScript("OnLeave", function(self)
            if GameTooltip:GetOwner() == self then GameTooltip:Hide() end
            SetHovered(nil)
        end)
    end
    row.slot = info.slot
    row.name:SetText(info.place or info.name or "?")
    local stops = (info.hops or 1) - 1
    local sub = info.zone or ""
    if stops > 0 then sub = sub .. (sub ~= "" and "  |cff808080·|r  " or "") .. (stops == 1 and "1 stop" or stops .. " stops") end
    row.sub:SetText(sub)
    row.time:SetText(T.TimeText(info.est, info.source))
    row.cost:SetText(info.cost and GetCoinTextureString and GetCoinTextureString(info.cost) or "")
    row.highlight:SetShown(info.slot == hoveredSlot)
end

function T.RefreshList()
    if not scrollBox then return end
    local text = (searchBox and searchBox:GetText() or ""):lower()
    local list = {}
    for _, info in pairs(slots) do
        if info.type == "REACHABLE" and Matches(info, text) then list[#list + 1] = info end
    end
    table.sort(list, SORTS[ns.db.sort] or SORTS.time)
    scrollBox:SetDataProvider(CreateDataProvider(list), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition)
    local recorded, total = 0, 0
    for _, info in ipairs(list) do
        total = total + 1
        if ns.Estimate.Exact(info.source) then recorded = recorded + 1 end
    end
    if footer then
        footer:SetFormattedText("%d destinations  |cff808080·|r  %d flown before (exact), the rest |cffc0c0c0~estimated|r",
            total, recorded)
    end
end

local function Build()
    frame = CreateFrame("Frame", "JAGFlightPathFrame", UIParent, "PortraitFrameTemplate")
    frame:SetSize(mapW + 20 + LIST_W, MAP_H + 100)
    frame:SetToplevel(true)
    frame:EnableMouse(true)
    -- drag it anywhere by its title or border; /jagfp window reset puts it back where the game's goes
    frame:SetMovable(true)
    frame:SetClampedToScreen(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local left, top = self:GetLeft(), self:GetTop()
        if left and top then
            ns.db.windowPos = { left, top }
            self:ClearAllPoints()
            self:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
        end
    end)
    frame:Hide()
    tinsert(UISpecialFrames, "JAGFlightPathFrame")
    if frame.SetTitle then frame:SetTitle(FLIGHT_MAP or "Flight Map") end

    mapInset = CreateFrame("Frame", nil, frame, "InsetFrameTemplate")
    mapInset:SetPoint("TOPLEFT", 6, -64)
    mapInset:SetSize(mapW + 8, mapH + 8)
    -- zoom with the wheel, drag to pan, right-click to zoom out (UI/MapView.lua)
    mapFrame, mapCanvas, mapOverlay = ns.MapView.Create(mapInset, function()
        PlacePins()
        PlaceLines()
    end)
    mapFrame:SetPoint("TOPLEFT", 4, -4)
    mapArt = mapCanvas:CreateTexture(nil, "BACKGROUND")   -- the game's taxi map, if the continent's can't be had
    mapArt:SetAllPoints()

    -- Just A Good Map in place of ours, if it's installed (a checkbox over the map's top-left corner)
    jagHost = CreateFrame("Frame", nil, mapInset)
    jagHost:SetPoint("TOPLEFT", 4, -4)
    jagHost:SetPoint("BOTTOMRIGHT", -4, 4)
    jagToggle = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    jagToggle:SetSize(24, 24)
    jagToggle:SetPoint("BOTTOMLEFT", mapInset, "TOPLEFT", 0, 2)
    local label = jagToggle.Text or jagToggle.text
    if type(label) == "table" then
        label:SetFontObject("GameFontNormalSmall")
        label:SetText("Just A Good Map")
    end
    jagToggle:SetScript("OnClick", function(self)
        ns.db.jagmapInWindow = self:GetChecked() and true or false
        T.ApplyEmbed()
    end)
    jagToggle:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Just A Good Map")
        GameTooltip:AddLine("Show Just A Good Map here instead of the flight map: hover a flight point for its time, click it to fly.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    jagToggle:SetScript("OnLeave", function() GameTooltip:Hide() end)
    jagToggle:Hide()

    local listInset = CreateFrame("Frame", nil, frame, "InsetFrameTemplate")
    listInset:SetPoint("TOPLEFT", mapInset, "TOPRIGHT", 4, 0)
    listInset:SetPoint("BOTTOMRIGHT", -6, 28)

    searchBox = CreateFrame("EditBox", nil, frame, "SearchBoxTemplate")
    searchBox:SetSize(200, 20)
    searchBox:SetPoint("BOTTOMLEFT", listInset, "TOPLEFT", 8, 6)
    searchBox:HookScript("OnTextChanged", function() T.RefreshList() end)

    local okDrop, drop = pcall(CreateFrame, "DropdownButton", nil, frame, "WowStyle1DropdownTemplate")
    if okDrop and drop and drop.SetupMenu then
        sortDropdown = drop
        drop:SetWidth(140)
        drop:SetPoint("BOTTOMRIGHT", listInset, "TOPRIGHT", -4, 4)
        drop:SetupMenu(function(_, root)
            for _, s in ipairs(SORT_NAMES) do
                root:CreateRadio(s[2], function() return ns.db.sort == s[1] end,
                    function() ns.db.sort = s[1] T.RefreshList() end)
            end
        end)
    end

    scrollBox = CreateFrame("Frame", nil, listInset, "WowScrollBoxList")
    scrollBox:SetPoint("TOPLEFT", 4, -4)
    scrollBox:SetPoint("BOTTOMRIGHT", -22, 4)
    local scrollBar = CreateFrame("EventFrame", nil, listInset, "MinimalScrollBar")
    scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, -2)
    scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 2)
    local view = CreateScrollBoxListLinearView()
    view:SetElementExtent(ROW)
    view:SetElementInitializer("Button", InitRow)
    ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

    footer = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    footer:SetPoint("BOTTOMLEFT", 12, 9)
    footer:SetPoint("BOTTOMRIGHT", -12, 9)
    footer:SetJustifyH("LEFT")

    frame:SetScript("OnHide", function()
        SetHovered(nil)
        T.ApplyEmbed(true)
        RestoreGame(gameFrame)
        gameFrame = nil
        if open then
            open = false
            CloseTaxiMap()          -- our window was closed: so is the flight master
        end
    end)
end

-- ---- the map art -------------------------------------------------------------------------------------------
-- The continent's own world map (its zones and their borders, as the game's world map draws it), from its art
-- tiles (C_Map.GetMapArtLayers), with the nodes where the game puts them on that map (C_TaxiMap.GetAllTaxiNodes
-- for it, or from their world position). If that can't be had, the game's flat taxi map (SetTaxiMap).
local artTiles = {}

local function HideTiles() for _, t in ipairs(artTiles) do t:Hide() end end

UseTaxiArt = function()
    HideTiles()
    mapW, mapH = MAP_H, MAP_H
    mapArt:Show()
    pcall(SetTaxiMap, mapArt)
    for _, info in pairs(slots) do info.mx, info.my = info.tx, info.ty end
    T.artMap = nil
end

local function ContinentMap()
    local here = currentSlot and slots[currentSlot]
    local node = here and here.id and ns.Nodes[here.id]
    return node and CONTINENT_MAPS[node[2]], node and node[2]
end

-- Positions of this flight master's nodes on a world map: [slot] = u, v (from its top left).
local function NodesOn(uiMap, instance)
    local pos = {}
    if C_TaxiMap and C_TaxiMap.GetAllTaxiNodes then
        local ok, nodes = pcall(C_TaxiMap.GetAllTaxiNodes, uiMap)
        if ok and type(nodes) == "table" then
            for _, n in ipairs(nodes) do
                local slot = ns.Clean(n.slotIndex)
                local p = n.position
                local u, v
                if p and p.GetXY then u, v = p:GetXY() end
                u, v = ns.Clean(u), ns.Clean(v)
                if slot and u and v and (u ~= 0 or v ~= 0) then pos[slot] = { u, v } end
            end
        end
    end
    if C_Map.GetMapPosFromWorldPos and CreateVector2D then
        for slot, info in pairs(slots) do
            local node = info.id and ns.Nodes[info.id]
            if not pos[slot] and node and node[2] == instance then
                local ok, _, mp = pcall(C_Map.GetMapPosFromWorldPos, instance, CreateVector2D(node[4], node[5]), uiMap)
                if ok and mp then
                    local u, v = mp:GetXY()
                    u, v = ns.Clean(u), ns.Clean(v)
                    if u and v then pos[slot] = { u, v } end
                end
            end
        end
    end
    return pos
end

-- True if the continent's map is up.
function T.SetArt()
    local uiMap, instance = ContinentMap()
    if not (uiMap and C_Map and C_Map.GetMapArtLayers) then return false end
    local layers = C_Map.GetMapArtLayers(uiMap)
    if type(layers) ~= "table" or #layers == 0 then return false end
    local best, index
    for i, l in ipairs(layers) do
        if not best or l.layerWidth > best.layerWidth then best, index = l, i end
    end
    local fids = C_Map.GetMapArtLayerTextures(uiMap, index)
    if type(fids) ~= "table" or #fids == 0 then return false end
    local pos = NodesOn(uiMap, instance)
    if not (currentSlot and pos[currentSlot]) then return false end
    local LW, LH, TW, TH = best.layerWidth, best.layerHeight, best.tileWidth, best.tileHeight
    mapH = MAP_H
    mapW = math.floor(MAP_H * LW / LH + 0.5)
    local cols, rows = math.ceil(LW / TW), math.ceil(LH / TH)
    local k = 0
    for r = 0, rows - 1 do
        for c = 0, cols - 1 do
            local fid = fids[r * cols + c + 1]
            if fid then
                k = k + 1
                local t = artTiles[k]
                if not t then
                    t = mapCanvas:CreateTexture(nil, "BACKGROUND", nil, 1)
                    artTiles[k] = t
                end
                local pw, ph = math.min(TW, LW - c * TW), math.min(TH, LH - r * TH)
                t:SetTexture(fid)
                t:SetTexCoord(0, pw / TW, 0, ph / TH)
                t:ClearAllPoints()
                t:SetPoint("TOPLEFT", mapCanvas, "TOPLEFT", c * TW / LW * mapW, -r * TH / LH * mapH)
                t:SetSize(pw / LW * mapW, ph / LH * mapH)
                t:Show()
            end
        end
    end
    for i = k + 1, #artTiles do artTiles[i]:Hide() end
    mapArt:Hide()
    for slot, info in pairs(slots) do
        local p = pos[slot]
        info.mx, info.my = p and p[1], p and p[2]
    end
    T.artMap = uiMap
    return true
end

-- The game's window, while ours is up: see-through and deaf to the mouse (itself and every button on it), so
-- with ours moved off it, nothing invisible catches clicks. Put back as it was when ours goes.
local muted = {}
local function MuteGame(f)
    f:SetAlpha(0)
    local function Walk(frame)
        if frame.IsMouseEnabled and frame:IsMouseEnabled() then
            muted[#muted + 1] = frame
            frame:EnableMouse(false)
        end
        for _, child in ipairs({ frame:GetChildren() }) do Walk(child) end
    end
    Walk(f)
end
RestoreGame = function(f)
    if f then f:SetAlpha(1) end
    for _, frame in ipairs(muted) do frame:EnableMouse(true) end
    wipe(muted)
end

-- The game's own flight master window, if it's up (TaxiFrame, or the newer FlightMapFrame).
local function GameWindow()
    for _, name in ipairs({ "TaxiFrame", "FlightMapFrame" }) do
        local f = _G[name]
        if f and f.IsShown and f:IsShown() then return f end
    end
end

local function EmbedAPI()
    local api = JAGMap and JAGMap.Embed
    if api and api.apiVersion and api.apiVersion >= 1 then return api end
end

-- Our map, or Just A Good Map in its place (JAGMap.Embed), as the checkbox says. closing: give it back.
local function SizeFor(on)
    local w = on and EMBED_W or mapW
    mapInset:SetWidth(w + 8)
    frame:SetWidth(w + 20 + LIST_W)
end

-- Just A Good Map's flight points over its other markers (quests, entrances...) while it's in our window.
local function FlightPriority(on)
    local fp = JAGMap and JAGMap.FlightPins
    if fp and fp.SetPriority then pcall(fp.SetPriority, on) end
end

local function Lost()
    -- the game's map took it back (or Escape): ours again
    embedded = false
    FlightPriority(false)
    if frame and frame:IsShown() then
        SizeFor(false)
        mapFrame:Show()
        if jagToggle then jagToggle:SetChecked(false) end
    end
end

function T.ApplyEmbed(closing)
    local api = EmbedAPI()
    if jagToggle then
        jagToggle:SetShown(api ~= nil)
        jagToggle:SetChecked(api ~= nil and ns.db.jagmapInWindow ~= false)
    end
    local want = api ~= nil and not closing and open and ns.db.jagmapInWindow ~= false and frame and frame:IsShown()
    if want and not embedded then
        SizeFor(true)
        local ok, shown = pcall(api.Show, jagHost, Lost)
        if ok and shown then
            embedded = true
            FlightPriority(true)
            mapFrame:Hide()
        else
            SizeFor(false)
            if jagToggle then jagToggle:SetChecked(false) end
        end
    elseif not want and embedded then
        embedded = false
        FlightPriority(false)
        pcall(api.Hide)
        if not closing then
            SizeFor(false)
            mapFrame:Show()
        end
    end
    ns.db.diag.embedded = embedded
end

local function ShowWindow()
    if not open then return end
    if not frame then Build() end
    gameFrame = GameWindow()
    frame:ClearAllPoints()
    local pos = ns.db.windowPos
    if type(pos) == "table" and pos[1] and pos[2] then
        frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos[1], pos[2])     -- where you dragged it
    elseif gameFrame then
        frame:SetPoint("TOPLEFT", gameFrame, "TOPLEFT", 0, 0)                -- where the game puts its own
    else
        frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -116)
    end
    if gameFrame then
        frame:SetFrameStrata(gameFrame:GetFrameStrata())
        frame:SetFrameLevel((gameFrame:GetFrameLevel() or 0) + 50)
        MuteGame(gameFrame)
    end
    if frame.SetPortraitToUnit and UnitExists("npc") then
        pcall(frame.SetPortraitToUnit, frame, "npc")
    elseif frame.SetPortraitToAsset then
        frame:SetPortraitToAsset("Interface\\Icons\\Ability_Mount_Gryphon_01")
    end
    local here = currentSlot and slots[currentSlot]
    if frame.SetTitle then frame:SetTitle(here and (here.place or here.name) or FLIGHT_MAP or "Flight Map") end
    local okArt, onContinent = pcall(T.SetArt)
    if not okArt then ns.db.diag.artError = tostring(onContinent) onContinent = false end
    if not onContinent then UseTaxiArt() end
    frame:SetWidth(mapW + 20 + LIST_W)
    mapInset:SetSize(mapW + 8, mapH + 8)
    ns.MapView.SetMap(mapW, mapH)
    FitMap()
    LayoutNodes()
    DrawRoute(nil)
    if searchBox then searchBox:SetText("") end
    T.RefreshList()
    frame:Show()
    T.ApplyEmbed()
    ns.db.diag.window = { game = gameFrame and gameFrame:GetName() or "none", fitted = fit ~= nil,
        art = onContinent and T.artMap or "taxi" }
end

-- The game's own window, when ours is off: its node tooltips get the time.
local function HookGameTooltips()
    if T.hooked or not TaxiNodeOnButtonEnter then return end
    T.hooked = true
    hooksecurefunc("TaxiNodeOnButtonEnter", function(button)
        if ns.db.window or not open then return end
        local info = slots[button:GetID()]
        if info and info.type == "REACHABLE" then
            GameTooltip:AddDoubleLine("Flight time", T.TimeText(info.est, info.source), 1, 1, 1, 1, 1, 1)
            GameTooltip:Show()
        end
    end)
end

ns.Ready(function()
    ns.db.mapTimes = ns.db.mapTimes ~= false
    ns.On("TAXIMAP_OPENED", function(_, system)
        open = true
        local ok, err = pcall(T.Scan)
        if not ok then ns.Break("Flight times", err) end
        ns.db.diag.taxiSystem = ns.Clean(system)
        HookGameTooltips()
        if ns.db.window and not ns.broken.Window then
            C_Timer.After(0, function()     -- after the game has shown its own window
                local ok2, err2 = pcall(ShowWindow)
                if not ok2 then
                    ns.Break("Window", err2)
                    RestoreGame(gameFrame)
                    if frame then open = false frame:Hide() open = true end
                end
            end)
        end
    end)
    ns.On("TAXIMAP_CLOSED", function()
        open = false
        if frame and frame:IsShown() then frame:Hide() end
        T.ApplyEmbed(true)
        RestoreGame(gameFrame)
        gameFrame = nil
    end)
end)

function T.ResetPosition()
    ns.db.windowPos = nil
    if frame and frame:IsShown() then ShowWindow() end
end

function T.SetWindow(on)
    ns.db.window = on
    if not on and frame and frame:IsShown() then
        local wasOpen = open
        open = false                -- hide ours without ending the flight master session
        frame:Hide()
        open = wasOpen
    elseif on and open then
        ShowWindow()
    end
end
