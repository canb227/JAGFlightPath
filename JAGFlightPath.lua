-- Just A Good Flight Path: slash commands and the addon compartment.
local _, ns = ...

local function OnOff(v) return v and "on" or "off" end

function JAGFlightPath_OnCompartmentClick()
    ns.Print("v%s. Flight master window %s, flight bar %s. /jagfp for commands.", ns.version,
        OnOff(ns.db.window), OnOff(ns.db.hud))
end

ns.Ready(function()
    ns.Command("window", "our flight master window on or off (off: the game's own, with times in its tooltips); /jagfp window reset puts it back where the game's goes", function(rest)
        if rest == "reset" then
            ns.Taxi.ResetPosition()
            ns.Print("flight master window back in its place.")
            return
        end
        ns.Taxi.SetWindow(not ns.db.window)
        ns.Print("flight master window %s.", OnOff(ns.db.window))
    end)
    ns.Command("land", "while flying: land at the next flight master on the way (the game's own early landing; works in a macro)", function()
        if not (UnitOnTaxi and ns.Clean(UnitOnTaxi("player"))) then
            ns.Print("you're not on a flight.")
            return
        end
        if not TaxiRequestEarlyLanding then
            ns.Print("this client can't land a flight early.")
            return
        end
        TaxiRequestEarlyLanding()
        ns.Print("landing at the next stop.")
        if ns.HUD then ns.HUD.Landing() end
    end)
    ns.Command("hud", "the time-left bar while flying on or off", function()
        ns.db.hud = not ns.db.hud
        if not ns.db.hud then ns.HUD.Stop() elseif ns.Recorder.Current() then ns.HUD.Start(ns.Recorder.Current()) end
        ns.Print("flight bar %s.", OnOff(ns.db.hud))
    end)
    ns.Command("move", "drag the flight bar somewhere else (/jagfp move reset puts it back)", function(rest)
        if rest == "reset" then
            ns.HUD.ResetPosition()
            ns.Print("flight bar back in its place.")
        else
            ns.HUD.ToggleMove()
        end
    end)
    ns.Command("maptimes", "times under the flight master map's icons on or off", function()
        ns.db.mapTimes = not ns.db.mapTimes
        ns.Print("times on the flight map %s.", OnOff(ns.db.mapTimes))
    end)
    ns.Command("report", "say in chat how long each flight took against its estimate", function()
        ns.db.chatReport = not ns.db.chatReport
        ns.Print("flight reports %s.", OnOff(ns.db.chatReport))
    end)
    ns.Command("stats", "what's been learned: flights recorded, the fitted speed, flight masters known", function()
        local routes, flights = 0, 0
        for _, rec in pairs(ns.db.flights) do routes, flights = routes + 1, flights + (rec.n or 0) end
        local known = 0
        for _ in pairs(ns.char.known) do known = known + 1 end
        ns.Print("%d flights over %d routes recorded; taxi speed %.1f yd/s; %d flight masters known to this character.",
            flights, routes, ns.Estimate.Speed(), known)
    end)
    ns.Command("forget", "forget every recorded flight time (estimates start over)", function(rest)
        if rest ~= "yes" then
            ns.Print("this forgets every recorded flight time. /jagfp forget yes to do it.")
            return
        end
        wipe(ns.db.flights)
        ns.Estimate.Invalidate()
        ns.Print("recorded flight times forgotten.")
    end)
    ns.Command("time", "/jagfp time <from> to <to>: how long a flight takes (names, as in the flight list)", function(rest)
        local a, b = (rest or ""):lower():match("^(.-)%s+to%s+(.+)$")
        local function Find(text)
            if not text or text == "" then return nil end
            for id, n in pairs(ns.Nodes) do
                if ns.Known.ForUs(id) and n[1]:lower():find(text, 1, true) then return id end
            end
        end
        local from, to = Find(a), Find(b)
        if not (from and to) then
            ns.Print("usage: /jagfp time crossroads to orgrimmar")
            return
        end
        local secs, route, source = ns.Estimate.Estimate(from, to)
        if not secs then
            ns.Print("no known flight from %s to %s.", ns.Nodes[from][1], ns.Nodes[to][1])
            return
        end
        local names = {}
        for i, id in ipairs(route) do names[i] = (ns.SplitName(ns.Nodes[id][1])) end
        ns.Print("%s: %s (%s)", table.concat(names, " > "), ns.Clock(secs),
            source == "recorded" and "flown before" or "estimated")
    end)
end)
