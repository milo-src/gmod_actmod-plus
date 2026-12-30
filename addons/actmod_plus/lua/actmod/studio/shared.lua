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

function S.Offset(shape, i, count, gap)
    local t = 2 * math.pi * (i - 1) / count
    local r = math.max(1, count / 6) * gap
    if shape == 'arc' then
        local angle = count == 1 and 0 or math.pi*((i-1)/(count-1)-.5)
        return Vector(-math.cos(angle),math.sin(angle),0)*math.max(1,(count-1)/math.pi)*gap
    end
    if shape == 'spiral' then
        local angle = (i-1)*2.39996323
        return Vector(math.cos(angle),math.sin(angle),0)*math.sqrt(i)*gap*.8
    end
    if shape == 'circle' then return Vector(math.cos(t), math.sin(t), 0) * r end
    if shape == 'heart' then
        local x = 13 * math.cos(t) - 5 * math.cos(2*t) - 2 * math.cos(3*t) - math.cos(4*t)
        return Vector(x / 16, math.sin(t)^3, 0) * r
    end
    if shape == 'star' then
        -- Walk the ten edges of a five-point star at any group size.
        local u = 10 * (i-1) / count
        local edge = math.floor(u)
        local f = u-edge
        local a, b = edge * math.pi/5, (edge+1) * math.pi/5
        local outer = edge%2 == 0
        local left, right = (1-f)*(outer and 1 or .48), f*(outer and .48 or 1)
        return Vector(math.cos(a)*left+math.cos(b)*right,math.sin(a)*left+math.sin(b)*right,0) * r
    end
    local width = shape == 'line' and count or math.ceil(math.sqrt(count))
    local row = math.floor((i - 1) / width)
    local col = (i - 1) % width - (math.min(width, count - width * row) - 1) / 2
    return Vector(-row-1, col + (shape == 'stagger' and row % 2 / 2 or 0), 0) * gap
end
