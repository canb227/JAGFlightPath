-- Sharing flight times with other players of the addon, over hidden addon messages (nothing shows in chat).
-- Every flight you record (Core/Recorder.lua) goes out to your guild and group at once; all of them go out, a few
-- to a message, a little after login and when you join a group. What we hear is kept in JAGFlightPathDB.shared
-- by route and by sender, and a route's shared time is the median of its senders' (Core/Estimate.lua uses it
-- where you haven't flown the route yourself). Only your own flights are sent, never ones you heard, so a bad
-- time can't spread past the people who heard it first; a time far off the route's length is dropped on arrival.
--   "T,<token>,<route>=<seconds>;<route>=<seconds>..."   route as in JAGFlightPathDB.flights ("2>4>12")
-- The token is random per session: the guild channel echoes our own messages back.
local _, ns = ...
local S = {}
ns.Share = S

local PREFIX = "JAGFP"
local CHUNK = 230               -- bytes of "<route>=<seconds>" pairs per message
local MAX_PAIRS = 40            -- more in one message than this: not ours, ignore it
local MAX_HOPS = 12
local MAX_SENDERS = 15          -- per route: past this, the oldest sender's time makes room
local SEND_GAP = 1.5            -- seconds between our messages (the game throttles bursts)
local LOGIN_DELAY = 25          -- after login, before sending all (the guild channel comes up late; JAGVersion goes first)
local ALL_EVERY = 600           -- at most one send-all per channel this often
local GROUP_DEBOUNCE = 5
local DEFAULT_SPEED = 30        -- yards per second: the sanity check uses the game's speed, not one we fitted

S.queue, S.lastAll = {}, {}
S.stats = { sent = 0, received = 0, kept = 0, dropped = 0, own = 0 }

do
    local t = {}
    for i = 1, 8 do t[i] = string.char(math.random(97, 122)) end
    S.token = table.concat(t)
end

local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) == true end

local function GroupChannel()
    if LE_PARTY_CATEGORY_INSTANCE and IsInGroup and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
    if IsInRaid and IsInRaid() then return "RAID" end
    if IsInGroup and IsInGroup() then return "PARTY" end
end

function S.Enabled() return ns.db and ns.db.share ~= false end

function S.Pump()
    S.pumping = nil
    local m = table.remove(S.queue, 1)
    if not m then return end
    if InCombatLockdown and InCombatLockdown() then
        table.insert(S.queue, 1, m)
        S.waitCombat = true                             -- PLAYER_REGEN_ENABLED starts the pump again
        return
    end
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, m.text, m.channel)
    local sent = ok and (result == nil or result == 0 or result == true)
    if sent then
        S.stats.sent = S.stats.sent + 1
    else
        m.tries = (m.tries or 0) + 1
        if m.tries < 3 then S.queue[#S.queue + 1] = m end
    end
    if #S.queue > 0 then
        S.pumping = true
        C_Timer.After(sent and SEND_GAP or 10, S.Pump)
    end
end

local function Pair(key, secs) return ("%s=%.1f"):format(key, secs) end

local function Send(channel, pairs_)
    if not channel or #pairs_ == 0 then return end
    local head = "T," .. S.token .. ","
    local body = ""
    for _, pair in ipairs(pairs_) do
        if body ~= "" and #body + 1 + #pair > CHUNK then
            S.queue[#S.queue + 1] = { channel = channel, text = head .. body }
            body = ""
        end
        body = body == "" and pair or (body .. ";" .. pair)
    end
    if body ~= "" then S.queue[#S.queue + 1] = { channel = channel, text = head .. body } end
    if not S.pumping then
        S.pumping = true
        C_Timer.After(0, S.Pump)
    end
end

-- Our own recorded flights, as "<route>=<seconds>" pairs.
function S.OwnPairs()
    local list = {}
    for key, rec in pairs(ns.db.flights) do
        if rec.n and rec.n > 0 and rec.sum and rec.sum > 0 then list[#list + 1] = Pair(key, rec.sum / rec.n) end
    end
    table.sort(list)
    return list
end

function S.SendAll(channel)
    if not channel or not S.Enabled() then return end
    local now = GetTime()
    if S.lastAll[channel] and now - S.lastAll[channel] < ALL_EVERY then return end
    S.lastAll[channel] = now
    Send(channel, S.OwnPairs())
end

-- A flight just recorded: its route's new average to the guild and the group.
function S.OnRecorded(key)
    if not S.Enabled() then return end
    local rec = ns.db.flights[key]
    if not (rec and rec.n and rec.n > 0) then return end
    local pair = { Pair(key, rec.sum / rec.n) }
    if IsInGuild and IsInGuild() then Send("GUILD", pair) end
    Send(GroupChannel(), pair)
end

-- A heard route and time, or nil if it isn't a real route or the time is far off its length.
function S.Check(key, secs)
    if #key > 80 then return nil end
    local route = {}
    for id in key:gmatch("[^>]+") do
        id = tonumber(id)
        if not id or not ns.Nodes[id] then return nil end
        route[#route + 1] = id
    end
    if #route < 2 or #route > MAX_HOPS + 1 or ns.Estimate.Key(route) ~= key then return nil end
    local yards, stops = ns.Estimate.RouteYards(route)
    if not yards then return nil end
    local est = yards / DEFAULT_SPEED + stops
    if not secs or secs ~= secs or secs < est * 0.4 or secs > est * 2.5 then return nil end
    return true
end

local function Keep(key, secs, sender)
    local list = ns.db.shared[key]
    if not list then
        list = {}
        ns.db.shared[key] = list
    end
    if not list[sender] then
        local n, oldest, oldestAt = 0, nil, math.huge
        for who, v in pairs(list) do
            n = n + 1
            if (v.at or 0) < oldestAt then oldest, oldestAt = who, v.at or 0 end
        end
        if n >= MAX_SENDERS and oldest then list[oldest] = nil end
    end
    list[sender] = { t = math.floor(secs * 10 + 0.5) / 10, at = time() }
    S.stats.kept = S.stats.kept + 1
end

-- (prefix, text, channel, sender) of CHAT_MSG_ADDON. A message that doesn't parse is dropped whole.
function S.OnMessage(prefix, text, channel, sender)
    if Secret(prefix) or Secret(text) or Secret(channel) or Secret(sender) then return end
    if prefix ~= PREFIX or not S.Enabled() then return end
    if channel ~= "GUILD" and channel ~= "PARTY" and channel ~= "RAID" and channel ~= "INSTANCE_CHAT" then return end
    if type(text) ~= "string" or #text > 255 or type(sender) ~= "string" or sender == "" then return end
    local token, body = text:match("^T,(%w+),(.+)$")
    if not token or #token > 16 then S.stats.dropped = S.stats.dropped + 1 return end
    if token == S.token then S.stats.own = S.stats.own + 1 return end
    local heard, n = {}, 0
    for pair in (body .. ";"):gmatch("([^;]*);") do
        local key, secs = pair:match("^([%d>]+)=(%d+%.?%d*)$")
        n = n + 1
        if not key or n > MAX_PAIRS then S.stats.dropped = S.stats.dropped + 1 return end
        heard[#heard + 1] = { key, tonumber(secs) }
    end
    S.stats.received = S.stats.received + 1
    local changed
    for _, h in ipairs(heard) do
        if S.Check(h[1], h[2]) then
            Keep(h[1], h[2], sender)
            changed = true
        else
            S.stats.dropped = S.stats.dropped + 1
        end
    end
    if changed then ns.Estimate.Invalidate() end
end

-- The median of a route's shared times, and how many players they came from; nil if none.
function S.Time(key)
    local list = ns.db.shared[key]
    if not list then return nil end
    local t = {}
    for _, v in pairs(list) do if type(v) == "table" and v.t then t[#t + 1] = v.t end end
    if #t == 0 then return nil end
    table.sort(t)
    local mid = math.floor((#t + 1) / 2)
    local m = (#t % 2 == 1) and t[mid] or (t[mid] + t[mid + 1]) / 2
    return m, #t
end

function S.Count()
    local routes = 0
    for _ in pairs(ns.db.shared) do routes = routes + 1 end
    return routes
end

ns.Ready(function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX) end
    ns.On("CHAT_MSG_ADDON", function(_, ...) S.OnMessage(...) end)
    ns.On("PLAYER_LOGIN", function()
        S.inGroup = GroupChannel() ~= nil
        C_Timer.After(LOGIN_DELAY + math.random() * 10, function()
            if IsInGuild and IsInGuild() then S.SendAll("GUILD") end
            S.SendAll(GroupChannel())
        end)
    end)
    local function Roster(event)
        local inGroup = GroupChannel() ~= nil
        local joined = inGroup and (event == "GROUP_JOINED" or not S.inGroup)
        S.inGroup = inGroup
        if joined and not S.groupTimer then
            S.groupTimer = true
            C_Timer.After(GROUP_DEBOUNCE + math.random() * 3, function()
                S.groupTimer = nil
                S.SendAll(GroupChannel())
            end)
        end
    end
    ns.On("GROUP_JOINED", Roster)
    ns.On("GROUP_ROSTER_UPDATE", Roster)
    ns.On("PLAYER_REGEN_ENABLED", function()
        if S.waitCombat then
            S.waitCombat = nil
            if not S.pumping then S.pumping = true C_Timer.After(SEND_GAP, S.Pump) end
        end
    end)
end)
