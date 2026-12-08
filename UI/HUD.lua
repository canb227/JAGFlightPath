-- The time-left bar while flying: the game's own timer-bar look (Blizzard_MirrorTimer's breath/fatigue bar:
-- ui-castingbar-* atlases), under the screen's top middle where those bars sit. The bar fills as the flight goes;
-- under it, where you're going and the time left. `/jagfp move` shows it to drag somewhere else.
local _, ns = ...
local H = {}
ns.HUD = H

local frame, bar, place, left
local flight, moving

local function Build()
    frame = CreateFrame("Frame", "JAGFlightPathHUD", UIParent)
    frame:SetSize(206, 34)
    frame:SetFrameStrata("MEDIUM")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:Hide()

    bar = CreateFrame("StatusBar", nil, frame)
    bar:SetSize(195, 13)
    bar:SetPoint("TOP", 0, -2)
    if ns.HasAtlas("ui-castingbar-filling-standard") then
        bar:SetStatusBarTexture("ui-castingbar-filling-standard")
        local tex = bar:GetStatusBarTexture()
        if tex and tex.SetAtlas then tex:SetAtlas("ui-castingbar-filling-standard") end
    else
        bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
        bar:SetStatusBarColor(0.3, 0.6, 1)
    end
    bar:SetMinMaxValues(0, 1)

    local box = frame:CreateTexture(nil, "BACKGROUND", nil, 0)
    box:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0)
    box:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 0, -16)
    ns.SetArt(box, "ui-castingbar-textbox")
    if not ns.HasAtlas("ui-castingbar-textbox") then box:SetColorTexture(0, 0, 0, 0.5) end

    local bg = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    bg:SetPoint("TOPLEFT", bar, "TOPLEFT", -1, 1)
    bg:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 1, -1)
    ns.SetArt(bg, "ui-castingbar-background")
    if not ns.HasAtlas("ui-castingbar-background") then bg:SetColorTexture(0, 0, 0, 0.6) end

    local border = bar:CreateTexture(nil, "OVERLAY")
    border:SetPoint("TOPLEFT", bar, "TOPLEFT", -2, 2)
    border:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 2, -2)
    ns.SetArt(border, "ui-castingbar-frame")

    place = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    place:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 4, -2)
    place:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", -44, -2)
    place:SetJustifyH("LEFT")
    place:SetWordWrap(false)
    left = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    left:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", -4, -2)
    left:SetJustifyH("RIGHT")

    frame:SetScript("OnMouseDown", function(self) if moving then self:StartMoving() end end)
    frame:SetScript("OnMouseUp", function(self)
        self:StopMovingOrSizing()
        if moving then
            local cx, cy = self:GetCenter()
            local ux, uy = UIParent:GetCenter()
            local top = UIParent:GetTop()
            ns.db.hudPos = { cx - ux, self:GetTop() - top }
            H.Place()
        end
    end)
    H.Place()
end

function H.Place()
    frame:ClearAllPoints()
    local pos = ns.db.hudPos
    if type(pos) == "table" and pos[1] and pos[2] then
        frame:SetPoint("TOP", UIParent, "TOP", pos[1], pos[2])
    else
        frame:SetPoint("TOP", UIParent, "TOP", 0, -150)   -- under the game's breath/fatigue bars
    end
end

local function Refresh()
    if moving and not flight then
        place:SetText("Crossroads")
        left:SetText("1:23")
        bar:SetValue(0.6)
        return
    end
    if not flight then return end
    local elapsed = GetTime() - flight.start
    if flight.name then place:SetText(flight.name) else place:SetText(TAXI or "In flight") end
    if flight.est and flight.est > 0 then
        local remaining = flight.est - elapsed
        bar:SetValue(math.min(1, elapsed / flight.est))
        if flight.early then left:SetText("Next stop")
        elseif remaining > 0 then left:SetText(ns.Clock(remaining)) else left:SetText("Landing") end
    else
        bar:SetValue(0)
        left:SetText(ns.Clock(elapsed))
    end
end

local sinceRefresh = 0
local function OnUpdate(_, dt)
    sinceRefresh = sinceRefresh + dt
    if sinceRefresh < 0.1 then return end
    sinceRefresh = 0
    Refresh()
end

function H.Start(f)
    flight = f
    if not ns.db.hud then return end
    if not frame then Build() end
    frame:SetScript("OnUpdate", OnUpdate)
    Refresh()
    frame:Show()
end

function H.Stop()
    flight = nil
    if frame and not moving then
        frame:SetScript("OnUpdate", nil)
        frame:Hide()
    end
end

-- `/jagfp land`: the flight now stops at the next flight master, so its time left no longer holds.
function H.Landing()
    if flight then flight.early = true Refresh() end
end

-- `/jagfp move`: show the bar to drag; again to lock it.
function H.ToggleMove()
    if not frame then Build() end
    moving = not moving
    frame:EnableMouse(moving)
    if moving then
        Refresh()
        frame:Show()
        ns.Print("drag the flight bar where you want it, then /jagfp move again to lock it (/jagfp move reset puts it back).")
    else
        if not flight then frame:Hide() end
        ns.Print("flight bar locked.")
    end
end

function H.ResetPosition()
    ns.db.hudPos = nil
    if frame then H.Place() end
end
