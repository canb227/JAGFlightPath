-- A zoomable, pannable map view for the flight master window, with Just A Good Map's feel: the wheel zooms
-- smoothly at the cursor, dragging pans and flings on with inertia, right-click zooms out. Map units are the map's
-- own pixels at zoom 1 (the whole map in view); the view never leaves the map.
--   canvas: scaled with the zoom, for the map art (its children are laid out in map units)
--   overlay: unscaled, for icons, labels and lines that stay one size; place them with ToView
local _, ns = ...
local MV = {}
ns.MapView = MV

local ZOOM_STEP = 1.3
local MAX_ZOOM = 6
local ZOOM_RATE = 14            -- per second: how fast the zoom eases to its target
local FRICTION = 5              -- per second, inertia decay after a drag
local CLICK_SLOP = 4            -- pixels a press may move and still count as a click

local viewport, canvas, overlay
local mapW, mapH = 1, 1
local cx, cy, zoom, target = 0.5, 0.5, 1, 1
local anchor                    -- { ax, ay map point, sx, sy view point } kept under the cursor while zooming
local drag, vx, vy = nil, 0, 0
local dragged                   -- the last press moved far enough to be a pan, not a click
local onChange

local function Cursor()
    local x, y = GetCursorPosition()
    local s = viewport:GetEffectiveScale()
    return x / s - viewport:GetLeft(), viewport:GetTop() - y / s
end

local function Clamp()
    zoom = math.max(1, math.min(MAX_ZOOM, zoom))
    local hw, hh = mapW / (2 * zoom), mapH / (2 * zoom)
    cx = math.max(hw, math.min(mapW - hw, cx))
    cy = math.max(hh, math.min(mapH - hh, cy))
end

local function Apply()
    canvas:SetScale(zoom)
    canvas:ClearAllPoints()
    -- (offsets are in the canvas's own, scaled, units)
    canvas:SetPoint("TOPLEFT", viewport, "TOPLEFT", (mapW / 2) / zoom - cx, -((mapH / 2) / zoom - cy))
    if onChange then onChange() end
end

-- Map point -> offsets from the viewport's top left (x right, y down).
function MV.ToView(mx, my)
    return (mx - cx) * zoom + mapW / 2, (my - cy) * zoom + mapH / 2
end

function MV.Zoom() return zoom end
function MV.WasDrag() return dragged end

function MV.ZoomBy(factor, sx, sy)
    if not sx then sx, sy = mapW / 2, mapH / 2 end
    local ax, ay = cx + (sx - mapW / 2) / zoom, cy + (sy - mapH / 2) / zoom
    target = math.max(1, math.min(MAX_ZOOM, target * factor))
    anchor = { ax = ax, ay = ay, sx = sx, sy = sy }
    vx, vy = 0, 0
    viewport:SetScript("OnUpdate", MV.OnUpdate)
end

function MV.OnUpdate(_, dt)
    local changed = false
    if drag then
        local x, y = Cursor()
        local dx, dy = x - drag.x, y - drag.y
        if math.abs(x - drag.sx) + math.abs(y - drag.sy) >= CLICK_SLOP then dragged = true end
        if dx ~= 0 or dy ~= 0 then
            cx, cy = cx - dx / zoom, cy - dy / zoom
            drag.moved = GetTime()
            changed = true
        end
        if dt > 0 then
            local k = math.min(1, dt * 20)
            vx, vy = vx + (dx / dt - vx) * k, vy + (dy / dt - vy) * k
        end
        drag.x, drag.y = x, y
    elseif vx ~= 0 or vy ~= 0 then
        cx, cy = cx - vx * dt / zoom, cy - vy * dt / zoom
        local f = math.exp(-FRICTION * dt)
        vx, vy = vx * f, vy * f
        if vx * vx + vy * vy < 400 then vx, vy = 0, 0 end
        changed = true
    end
    if zoom ~= target then
        local lz, lt = math.log(zoom), math.log(target)
        local nl = lz + (lt - lz) * (1 - math.exp(-ZOOM_RATE * dt))
        zoom = math.abs(lt - nl) < 0.001 and target or math.exp(nl)
        if anchor then
            cx, cy = anchor.ax - (anchor.sx - mapW / 2) / zoom, anchor.ay - (anchor.sy - mapH / 2) / zoom
        end
        changed = true
    else
        anchor = nil
    end
    if changed then
        Clamp()
        Apply()
    end
    if not drag and vx == 0 and vy == 0 and zoom == target then viewport:SetScript("OnUpdate", nil) end
end

-- Presses, also passed on from the icons over the map, so a drag that starts on one still pans.
function MV.MouseDown(button)
    if button ~= "LeftButton" then return end
    local x, y = Cursor()
    drag = { x = x, y = y, sx = x, sy = y, moved = GetTime() }
    dragged, vx, vy = false, 0, 0
    viewport:SetScript("OnUpdate", MV.OnUpdate)
end

function MV.MouseUp(button)
    if button == "LeftButton" and drag then
        if GetTime() - drag.moved > 0.08 then vx, vy = 0, 0 end   -- held still before letting go: no fling
        drag = nil
    elseif button == "RightButton" then
        MV.ZoomBy(1 / (ZOOM_STEP * ZOOM_STEP), Cursor())
    end
end

function MV.Create(parent, changed)
    onChange = changed
    viewport = CreateFrame("Frame", nil, parent)
    viewport:SetClipsChildren(true)
    viewport:EnableMouse(true)
    viewport:EnableMouseWheel(true)
    canvas = CreateFrame("Frame", nil, viewport)
    overlay = CreateFrame("Frame", nil, viewport)
    overlay:SetAllPoints(viewport)
    overlay:SetFrameLevel((viewport:GetFrameLevel() or 0) + 5)
    viewport:SetScript("OnMouseWheel", function(_, delta) MV.ZoomBy(ZOOM_STEP ^ delta, Cursor()) end)
    viewport:SetScript("OnMouseDown", function(_, button) MV.MouseDown(button) end)
    viewport:SetScript("OnMouseUp", function(_, button) MV.MouseUp(button) end)
    viewport:SetScript("OnHide", function() drag, vx, vy = nil, 0, 0 viewport:SetScript("OnUpdate", nil) end)
    return viewport, canvas, overlay
end

-- New map size (its pixels at zoom 1, also the view's size); the view starts whole.
function MV.SetMap(w, h)
    mapW, mapH = w, h
    viewport:SetSize(w, h)
    canvas:SetSize(w, h)
    cx, cy, zoom, target, anchor, drag, vx, vy = w / 2, h / 2, 1, 1, nil, nil, 0, 0
    Apply()
end
