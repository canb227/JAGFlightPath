-- The flight under way, and recording how long flights really take.
-- TakeTaxiNode (hooked, so it catches the game's own window too) names the slot; UI/Taxi.lua worked out that
-- slot's route when the flight master opened. The flight starts when UnitOnTaxi turns true and ends when it turns
-- false; its time is then added to JAGFlightPathDB.flights under its route ("2>4>12") and, for a direct
-- flight, that is also the hop's time. A flight cut short (early landing) or far off its estimate isn't recorded.
-- The flight is kept in JAGFlightPathCharDB.flight with the server time it left, so a /reload in the air resumes.
local _, ns = ...
local R = {}
ns.Recorder = R

local POLL = 0.2
local PENDING_FOR = 8           -- seconds after TakeTaxiNode to wait for the taxi to take us
local MAX_FLIGHTS_KEPT = 20     -- per route: a running average over this many

local pending                   -- { route, est, name, at }
local watcher = CreateFrame("Frame")
local elapsedSincePoll = 0

local function OnTaxi() return ns.Clean(UnitOnTaxi("player")) == true end

-- The flight under way: { route, est, name, start (GetTime), server (GetServerTime at start), early } or nil.
function R.Current() return R.flight end

local function Record(f, seconds)
    if not f.route or #f.route < 2 or f.early then return false end
    if f.est and (seconds < f.est * 0.4 or seconds > f.est * 2.5) then return false end
    local key = ns.Estimate.Key(f.route)
    local rec = ns.db.flights[key] or { n = 0, sum = 0 }
    if rec.n >= MAX_FLIGHTS_KEPT then rec.sum = rec.sum * (MAX_FLIGHTS_KEPT - 1) / rec.n rec.n = MAX_FLIGHTS_KEPT - 1 end
    rec.n, rec.sum, rec.last = rec.n + 1, rec.sum + seconds, seconds
    ns.db.flights[key] = rec
    ns.Estimate.Invalidate()
    return true
end

local function Begin(info, resumedServer)
    local now = GetTime()
    local f = { route = info.route, est = info.est, name = info.name, start = now, server = GetServerTime() }
    if resumedServer then
        f.server = resumedServer
        f.start = now - math.max(0, GetServerTime() - resumedServer)
        f.early = info.early
    end
    R.flight = f
    ns.char.flight = { route = f.route, est = f.est, name = f.name, server = f.server, early = f.early }
    if ns.HUD then ns.HUD.Start(f) end
end

local function Finish()
    local f = R.flight
    R.flight, ns.char.flight = nil, nil
    if ns.HUD then ns.HUD.Stop() end
    if not f then return end
    local seconds = GetTime() - f.start
    local saved = Record(f, seconds)
    ns.db.diag.lastFlight = { route = f.route and ns.Estimate.Key(f.route), est = f.est, took = seconds,
        recorded = saved, early = f.early }
    if saved and ns.Share then ns.Share.OnRecorded(ns.Estimate.Key(f.route)) end
    if f.est and saved and ns.db.chatReport then
        ns.Print("%s took %s (estimated %s).", f.name or "flight", ns.Clock(seconds), ns.Clock(f.est))
    end
end

local function Poll()
    local onTaxi = OnTaxi()
    if R.flight then
        if not onTaxi then Finish() end
    elseif onTaxi then
        if pending and GetTime() - pending.at <= PENDING_FOR then
            Begin(pending)
        else
            Begin({ name = nil })          -- a flight we didn't see start (a quest's flight): time only
        end
        pending = nil
    elseif pending and GetTime() - pending.at > PENDING_FOR then
        pending = nil
    end
    if not R.flight and not pending then watcher:Hide() end
end

watcher:Hide()
watcher:SetScript("OnUpdate", function(_, dt)
    elapsedSincePoll = elapsedSincePoll + dt
    if elapsedSincePoll < POLL then return end
    elapsedSincePoll = 0
    Poll()
end)

-- A flight was asked for at slot `slot` of the open flight master.
function R.OnTake(slot)
    local info = ns.Taxi and ns.Taxi.SlotInfo(slot)
    pending = { at = GetTime(), route = info and info.route, est = info and info.est,
        name = info and info.place or (info and info.name) }
    watcher:Show()
end

ns.Ready(function()
    hooksecurefunc("TakeTaxiNode", function(slot) R.OnTake(slot) end)
    if TaxiRequestEarlyLanding then
        hooksecurefunc("TaxiRequestEarlyLanding", function()
            if R.flight then R.flight.early = true end
            if ns.char.flight then ns.char.flight.early = true end
        end)
    end
    ns.On("PLAYER_ENTERING_WORLD", function()
        -- in the air after a /reload or a loading screen: carry on with the flight we had
        local saved = ns.char.flight
        if OnTaxi() and not R.flight then
            if saved and saved.server and GetServerTime() - saved.server < 3 * 3600 then
                Begin(saved, saved.server)
            else
                Begin({ name = nil })
            end
            watcher:Show()
        elseif not OnTaxi() then
            ns.char.flight = nil
        end
    end)
    ns.On("PLAYER_CONTROL_GAINED", function() if R.flight or pending then Poll() end end)
    ns.On("PLAYER_CONTROL_LOST", function() watcher:Show() end)
end)
