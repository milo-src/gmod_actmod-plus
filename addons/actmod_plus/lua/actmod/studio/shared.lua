if not A_AM or not A_AM.ActMod or not A_AM.ActMod.SetChfg then return end
local mod = A_AM.ActMod
local S = {channel = 'ActModPlus.Studio', extensions = {}, handlers = {}}
mod.Studio = S

function S.Number(value, lo, hi, fallback)
    local n = tonumber(value)
    if not n or n ~= n then return fallback or lo end
    return math.Clamp(n, lo, hi)
end

function S.ID(id)
    return isstring(id) and #id <= 96 and id:match('^[%w_%.%-]+$') and id or nil
end

function S.Sequence(id)
    local item = mod.GTabActO and mod.GTabActO[id]
    return item and isstring(item.RNAnim) and item.RNAnim or id
end

-- Shared pack API. Packs register existing model sequences, never executable network data.
function S.Register(id, entry)
    if not S.ID(id) or not istable(entry) or not S.ID(entry.sequence) then return false end
    S.extensions[id] = entry
    return true
end

function S.Refresh()
    local acts = mod.GTabActO
    if not acts then return end
    for id, old in pairs(S.loaded or {}) do
        if acts[id] == old then acts[id] = nil end
    end
    S.loaded = {}
    for id, item in pairs(S.extensions) do
        if not acts[id] then
            local spec = {RNAnim = item.sequence, RNAnim_RDuration = true,
                Rate = S.Number(item.rate, 0.1, 3, 1), NoStop = item.loop and 3 or nil}
            S.loaded[id], acts[id] = spec, spec
        end
    end
    S.catalog = nil
end

function S.Packs()
    for _, name in ipairs(file.Find('actmod_plus/packs/*.lua', 'LUA') or {}) do
        local path = 'actmod_plus/packs/' .. name
        if SERVER then AddCSLuaFile(path) end
        local ok, entries = pcall(include, path)
        if ok and istable(entries) then
            for id, item in pairs(entries) do S.Register(id, item) end
        elseif not ok then
            ErrorNoHalt('[ActMod+] ' .. tostring(entries) .. '\n')
        end
    end
    hook.Run('ActModPlusRegister', S)
    S.Refresh()
end

function S.Send(action, data, target)
    local json = util.TableToJSON(data or {})
    if not json or #json > 38000 then return false end
    net.Start(S.channel)
    net.WriteString(action)
    net.WriteString(json)
    if SERVER then net.Send(target) else net.SendToServer() end
    return true
end

if SERVER then util.AddNetworkString(S.channel) end
net.Receive(S.channel, function(bits, ply)
    if bits > 305000 then return end
    local name = net.ReadString()
    local fn = S.handlers[name]
    if not fn then return end
    if SERVER then
        local now = SysTime()
        if not IsValid(ply) or (ply.AMPNext or 0) > now then return end
        ply.AMPNext = now + 0.045
    end
    local ok, data = pcall(util.JSONToTable, net.ReadString())
    if ok and istable(data) then fn(data, ply) end
end)

S.Packs()
