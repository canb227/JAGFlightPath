-- Slash commands: ns.Command(name, help, fn); name "" handles a bare "/jagflightpath". Unknown words list them.
local _, ns = ...

local commands, order = {}, {}

function ns.Command(name, help, fn)
    if not commands[name] then order[#order + 1] = name end
    commands[name] = { help = help, fn = fn }
end

SLASH_JAGFLIGHTPATH1 = "/jagflightpath"
SLASH_JAGFLIGHTPATH2 = "/jagfp"
SlashCmdList.JAGFLIGHTPATH = function(msg)
    local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
    local command = commands[(cmd or ""):lower()]
    if command then
        command.fn(rest)
        return
    end
    ns.Print("commands:")
    for _, name in ipairs(order) do
        if commands[name].help then
            print(ns.Format("  /jagfp%s - %s", name ~= "" and (" " .. name) or "", commands[name].help))
        end
    end
end
