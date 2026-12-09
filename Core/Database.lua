-- SavedVariables: JAGFlightPathDB (account) and JAGFlightPathCharDB (character), with defaults and a version.
-- ns.Ready(fn) runs fn once the tables exist (at our ADDON_LOADED), or at once if they already do.
local addonName, ns = ...

local DB_VERSION = 1
local DEFAULTS = {
    dbVersion = DB_VERSION,
    window = true,      -- our flight master window in place of the game's (UI/Taxi.lua); off: the game's, with times
    hud = true,         -- the time-left bar while flying (UI/HUD.lua)
    hudPos = nil,       -- { point, x, y } once moved
    sort = "time",      -- the destination list: "time", "name" or "zone"
    flights = {},       -- recorded flights: ["2>4>12"] = { n = count, sum = seconds, last = seconds }
    shared = {},        -- times other players sent (Core/Share.lua): ["2>4>12"] = { [sender] = { t = seconds, at = time() } }
    share = true,       -- send our times and take others' (Core/Share.lua)
    routes = {},        -- routes seen at a flight master: ["2>12"] = "2>4>12"
    diag = {},          -- what the client told us, for reading back after a session
}

local readyCallbacks = {}
function ns.Ready(fn)
    if ns.db then fn() else readyCallbacks[#readyCallbacks + 1] = fn end
end

local function DeepCopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, val in pairs(v) do out[k] = DeepCopy(val) end
    return out
end

ns.On("ADDON_LOADED", function(_, name)
    if name ~= addonName then return end
    local db = type(JAGFlightPathDB) == "table" and JAGFlightPathDB or {}
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = DeepCopy(v) end
    end
    db.dbVersion = DB_VERSION
    JAGFlightPathDB, ns.db = db, db
    -- Per character: flight masters this character knows ([node ID] = true; Core/Known.lua), and the flight
    -- under way (Core/Recorder.lua), so a /reload in the air keeps its timer.
    local char = type(JAGFlightPathCharDB) == "table" and JAGFlightPathCharDB or {}
    char.known = type(char.known) == "table" and char.known or {}
    JAGFlightPathCharDB, ns.char = char, char

    local onError = geterrorhandler()
    for _, fn in ipairs(readyCallbacks) do xpcall(fn, onError) end
    readyCallbacks = {}
end)
