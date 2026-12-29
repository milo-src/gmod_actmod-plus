if not A_AM or not A_AM.ActMod or not A_AM.ActMod.SetChfg then return end
local mod = A_AM.ActMod
local S = mod.Studio
local root = 'actmod_plus/'
file.CreateDir('actmod_plus')
local path = root .. 'settings_' .. util.CRC(game.SinglePlayer() and 'local' or game.GetIPAddress()) .. '.json'
local function read(name)
    local data = file.Read(name,'DATA')
    if not data or #data > 2000000 then return {} end
    local ok, obj = pcall(util.JSONToTable,data)
    return ok and istable(obj) and obj or {}
end
local prefs = read(path)
S.options = prefs
for _,k in ipairs({'folders','recent','volume','wheel','binds','troupes','cameras','aliases','scenes'}) do
    if not istable(prefs[k]) then prefs[k] = {} end
end
prefs.folders['Избранное'] = prefs.folders['Избранное'] or {}
local dirty
local function flush()
    if not dirty then return end
    local data = util.TableToJSON(prefs)
    if data then file.Write(path,data) end
    dirty = nil
end
function S.Save()
    dirty = true
    timer.Create('AMP.Store',0.35,1,flush)
end
hook.Add('ShutDown','AMP.Store',flush)

local terms = {
    dance='танец танцевать пляска', conga='конга', waltz='вальс', twist='твист', wave='привет махать',
    bow='поклон', laugh='смех смеяться', cry='плач слёзы', love='любовь', heart='сердце',
    walk='идти ходьба', run='бег', jump='прыжок', robot='робот', sit='сидеть', sleep='спать сон',
    hug='обнять объятия', guitar='гитара', party='вечеринка', hand='рука', clap='хлопать аплодисменты',
    spin='кружиться', cheer='радость', agree='да согласие', disagree='нет отказ', point='указать',
    salute='честь салют', pose='поза', cat='кот кошка', dog='собака', fortnite='фортнайт', pubg='пабг',
    default='обычный стандартный', shuffle='шаффл', moon='луна лунная', kick='удар', music='музыка',
    macarena='макарена', gangnam='гангнам', floss='флосс', ['break']='брейк', car='машина', livesey='ливси'
}
function S.Name(id)
    local entry = S.extensions[id]
    return entry and (entry.ru or entry.name) or mod:ReNameAct(id)
end
local lower = {['Ё']='ё'}
for code=1040,1071 do lower[utf8.char(code)] = utf8.char(code+32) end
function S.Lower(str)
    return (string.lower(str):gsub(utf8.charpattern, lower))
end
function S.SearchText(id, title)
    local text = S.Lower(id .. ' ' .. title)
    local parts = {text, (text:gsub('_',' '))}
    for term, ru in pairs(terms) do
        if text:find(term,1,true) then parts[#parts+1] = ru end
    end
    return table.concat(parts,' ')
end
function S.Catalog()
    local ply = LocalPlayer()
    local model = ply:GetModel()
    if S.catalog and S.acts == mod.GTabActO then
        if S.model ~= model then
            -- A new player model changes availability, not names or sort order.
            for _, row in ipairs(S.catalog) do
                row.ok = ply:LookupSequence(row.seq) >= 0
            end
            S.model = model
        end
        return S.catalog
    end
    local cacheName = root .. 'search.json'
    local old, cache = read(cacheName), {}
    local rows, icons, changed = {}, {}, false
    for id, item in pairs(mod.GTabActO or {}) do
        if S.ID(id) and istable(item) and id ~= 'reference' and id ~= 'ragdoll' then
            local title = S.Name(id)
            local data = old[id]
            if not istable(data) or data.title ~= title or not isstring(data.text) then
                data = {title=title,text=S.SearchText(id,title)}
                changed = true
            end
            cache[id] = data
            local seq = S.Sequence(id)
            local ok = ply:LookupSequence(seq) >= 0
            local icon = mod:RIPng((item.ID_ACT or id) .. '.png')
            if icons[icon] == nil then icons[icon] = file.Exists('materials/' .. icon,'GAME') end
            local pack = S.extensions[id] and 'Дополнения' or item.NoStop == 63 and 'Жесты'
                or id:match('^amod_([^_]+)_') or 'GMod'
            rows[#rows+1] = {id=id, name=title, seq=seq, ok=ok, text=data.text,
                pack=pack, icon=icons[icon] and icon or nil}
        end
    end
    table.sort(rows,function(a,b) return a.name < b.name end)
    if not changed then
        for id in pairs(old) do
            if not cache[id] then changed = true break end
        end
    end
    if changed and #rows > 0 then file.Write(cacheName,util.TableToJSON(cache)) end
    S.catalog, S.model, S.acts = rows, model, mod.GTabActO
    return rows
end
function S.Matches(row, query)
    if query == '' or row.text:find(query,1,true) then return true end
    local alias = prefs.aliases[row.id]
    if not alias or alias == '' then return false end
    if row.alias ~= alias then row.alias, row.aliasLower = alias, S.Lower(alias) end
    return row.aliasLower:find(query,1,true) ~= nil
end
function S.Dance(p)
    local id = p:GetNWString('A_ActMod.TmpDir','')
    return id ~= '' and id or p:GetNWString('A_ActMod.Dir','')
end
function S.Play(id)
    if not S.ID(id) or not mod.GTabActO[id] then return end
    if mod:IsDanceBlacklisted(id) or GetConVarNumber('actmod_sv_avs') > 0 and mod:LokTabData(LocalPlayer(),mod.ActLck,id) then
        return chat.AddText('ActMod+  Этот танец недоступен')
    end
    if GetConVarNumber('actmod_sv_enabled') == 0 or hook.Call('ActMod_CantSCAct',nil,LocalPlayer(),id) == true then return end
    local config = string.format('%d %d %d %d',GetConVarNumber('actmod_cl_sound'),GetConVarNumber('actmod_cl_effects'),
        GetConVarNumber('actmod_cl_loop'),GetConVarNumber('actmod_cl_asyn'))
    mod:CStart_cl(id,config)
end
hook.Add('ActMod_cl_StartAniAct_A','AMP.Recent',function(p,id)
    if p ~= LocalPlayer() or not S.ID(id) or prefs.recent[1] == id then return end
    table.RemoveByValue(prefs.recent,id)
    table.insert(prefs.recent,1,id)
    prefs.recent[21] = nil
    S.Save()
end)
S.handlers.troupe = function(data)
    if not S.saving or not istable(data.list) then return end
    if #data.list > 0 then
        prefs.troupes[S.saving] = data.list
        S.Save()
        chat.AddText('ActMod+  Сохранено партнёров ' .. #data.list)
    else chat.AddText('ActMod+  Сначала создайте партнёров') end
    S.saving = nil
end
concommand.Add('actmod_route_point',function() S.Send('bots',{mode='point'}) end)
