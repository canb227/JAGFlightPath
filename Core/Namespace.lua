-- Namespace, printing and secret-safe helpers. Loaded first; everything else hangs off `ns`.
local addonName, ns = ...

ns.name = addonName
local GetMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
ns.version = GetMeta(addonName, "Version") or "dev"
if ns.version:find("^@") then ns.version = "dev" end  -- unpackaged checkout: the packager fills @project-version@

local issecret = issecretvalue
function ns.IsSecret(v)
    return issecret ~= nil and issecret(v) == true
end

-- A value we may compare and do sums with: nil if the client handed us a secret.
function ns.Clean(v)
    if v ~= nil and not ns.IsSecret(v) then return v end
end

-- string.format that never throws: secrets become "<secret>", non-numbers go through tostring.
function ns.Format(fmt, ...)
    local n = select("#", ...)
    if n == 0 then return fmt end
    local args = { ... }
    for i = 1, n do
        local v = args[i]
        if ns.IsSecret(v) then args[i] = "<secret>"
        elseif type(v) ~= "number" then args[i] = tostring(v) end
    end
    local ok, s = pcall(string.format, fmt, unpack(args, 1, n))
    if ok then return s end
    return fmt .. " [format error: " .. tostring(s) .. "]"
end

function ns.HasAtlas(name)
    return name ~= nil and C_Texture ~= nil and C_Texture.GetAtlasInfo(name) ~= nil
end

-- A texture from the game's atlas if this client has it, else a file.
function ns.SetArt(tex, atlas, file, useAtlasSize)
    if ns.HasAtlas(atlas) then tex:SetAtlas(atlas, useAtlasSize) elseif file then tex:SetTexture(file) end
end

local PREFIX = "|cff66ccffJAGFlightPath|r: "
function ns.Print(fmt, ...)
    print(PREFIX .. ns.Format(fmt, ...))
end

-- 83 -> "1:23", 3700 -> "1:01:40"
function ns.Clock(seconds)
    if not seconds then return "?" end
    seconds = math.max(0, math.floor(seconds + 0.5))
    local h, m, s = math.floor(seconds / 3600), math.floor(seconds / 60) % 60, seconds % 60
    if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
    return string.format("%d:%02d", m, s)
end

-- "Crossroads, The Barrens" -> "Crossroads", "The Barrens"
function ns.SplitName(name)
    if type(name) ~= "string" then return "?", nil end
    local place, zone = name:match("^(.-),%s*(.+)$")
    if place then return place, zone end
    return name, nil
end

-- Turns a feature off for the session after its first error, with one line in chat and a note in the
-- SavedVariables, instead of an error every frame.
ns.broken = {}
function ns.Break(feature, err)
    if ns.broken[feature] then return end
    ns.broken[feature] = tostring(err)
    ns.Print("%s turned off for this session: %s", feature, err)
    if ns.db then
        ns.db.diag.errors = ns.db.diag.errors or {}
        ns.db.diag.errors[feature] = tostring(err)
    end
end
