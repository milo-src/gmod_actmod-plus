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
if not next(prefs) then prefs = read(path .. '.bak.txt') end
S.options = prefs
local function initTables()
    for _,k in ipairs({'folders','recent','volume','wheel','binds','troupes','cameras','aliases','scenes','hidden','pages','danceViews','scroll'}) do
        if not istable(prefs[k]) then prefs[k] = {} end
    end
    prefs.folders['Избранное'] = prefs.folders['Избранное'] or {}
end
local defaults = {useJoin=true,adaptive=true,fade=true,smoothVolume=true,returnCamera=true}
function S.Defaults()
    initTables()
    for k,v in pairs(defaults) do if prefs[k]==nil then prefs[k]=v end end
end
S.Defaults()
local dirty
local function flush()
    if not dirty then return end
    local data = util.TableToJSON(prefs)
    if data and #data <= 2000000 then
        local previous = file.Read(path,'DATA')
        if previous and previous ~= data and #previous <= 2000000 then
            local ok, settings = pcall(util.JSONToTable,previous)
            if ok and istable(settings) then file.Write(path .. '.bak.txt',previous) end
        end
        file.Write(path,data)
    end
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
-- Built-in Lua props live outside the declarative pack definitions.
local builtin = {
    epic_sax_guy=true,
    rock_guitar=true,
    amod_fortnite_glowstickdance=true,
    amod_fortnite_cheerleader=true,
    touchdown_dance=true,
    cowbell=true,
    make_it_rain_v2=true,
    guitar_walk=true,
    amod_fortnite_cerealbox=true,
    amod_fortnite_cyclone=true,
    amod_fortnite_intermission=true,
    amod_fortnite_thrive=true,
    amod_fortnite_indigoapple=true,
    amod_fortnite_adoration=true,
    amod_fortnite_snowfall=true,
    amod_fortnite_chickenleg=true,
    amod_fortnite_selenecobra=true,
    amod_fortnite_blazerveil=true,
    amod_fortnite_iconic=true,
    amod_fortnite_chairtime=true,
    amod_fortnite_hoist=true,
    amod_fortnite_abstractmirror=true,
    amod_fortnite_epicsaxguy=true,
    amod_am4_epicsaxguy=true,
    amod_fortnite_troops=true,
    amod_fortnite_handsup=true,
    amod_fortnite_marionette1=true
}
function S.HasProps(id,item)
    local data = item and item.TabInclusion
    return builtin[id] or data and data.Models and next(data.Models) ~= nil
end
function S.Duration(p,seq,item)
    if not seq or seq < 0 then return end
    local length = p:SequenceDuration(seq)
    if length and length > 0 then return length / S.Number(item and (item.G_Rate or item.Rate),0.05,10,1) end
end
function S.Catalog()
    local ply = LocalPlayer()
    local model = ply:GetModel()
    if S.catalog and S.acts == mod.GTabActO then
        if S.model ~= model then
            -- A new player model changes availability, not names or sort order.
            for _, row in ipairs(S.catalog) do
                local seq = ply:LookupSequence(row.seq)
                row.ok = seq >= 0
                row.duration = S.Duration(ply,seq,mod.GTabActO[row.id])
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
            local index = ply:LookupSequence(seq)
            local ok = index >= 0
            local icon = mod:RIPng((item.ID_ACT or id) .. '.png')
            if icons[icon] == nil then icons[icon] = file.Exists('materials/' .. icon,'GAME') end
            local pack = S.extensions[id] and 'Дополнения' or item.NoStop == 63 and 'Жесты'
                or id:match('^amod_([^_]+)_') or 'GMod'
            rows[#rows+1] = {id=id, name=title, seq=seq, ok=ok, text=data.text,
                duration=S.Duration(ply,index,item), props=S.HasProps(id,item),
                moving=mod.GTabActWlk and mod.GTabActWlk[id] or item.MoveDir or item.MoveSpeed,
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
local keyboard = {}
local latin, russian = 'qwertyuiop[]asdfghjkl;\'zxcvbnm,.','йцукенгшщзхъфывапролджэячсмитьбю'
for i=1,#latin do
    local a,b = latin:sub(i,i),utf8.sub(russian,i,i)
    keyboard[a],keyboard[b] = b,a
end
local function words(str)
    local result = {}
    for c in str:gmatch(utf8.charpattern) do result[#result+1] = c end
    return result
end
-- Allow one inserted, missing, substituted or transposed letter.
local function close(a,b)
    if #a < 4 or math.abs(#a-#b)>1 then return false end
    if #a > #b then a,b=b,a end
    local i=1
    while i<=#a and a[i]==b[i] do i=i+1 end
    local j=i+1
    if #a < #b then j=i
    elseif a[i]==b[i+1] and a[i+1]==b[i] then j=i+2 end
    for k=j,#a do if a[k]~=b[k+#b-#a] then return false end end
    return true
end
local lastQuery, alt, first, second
function S.Matches(row, query)
    if query == '' or row.text:find(query,1,true) then return true end
    if lastQuery ~= query then
        lastQuery = query
        alt = query:gsub(utf8.charpattern,keyboard)
        first,second = words(query),words(alt)
    end
    if row.text:find(alt,1,true) then return true end
    local alias = prefs.aliases[row.id]
    if alias and alias ~= '' then
        if row.alias ~= alias then row.alias, row.aliasLower = alias, S.Lower(alias) end
        if row.aliasLower:find(query,1,true) or row.aliasLower:find(alt,1,true) then return true end
    end
    if #first >= 4 and #first <= 40 then
        if not row.words then
            row.words = {}
            for word in row.text:gmatch('[^%s_%-]+') do row.words[word] = words(word) end
        end
        for _,w in pairs(row.words) do if close(first,w) or close(second,w) then return true end end
    end
    return false
end
function S.Wheel(page)
    page = page or prefs.page or 1
    if page == 1 then return prefs.wheel end
    local key = 'page' .. page
    prefs.pages[key] = prefs.pages[key] or {}
    return prefs.pages[key]
end
function S.ChangePage(delta)
    prefs.page = ((prefs.page or 1)-1+delta)%5+1
    S.Save()
end
function S.Restore()
    local backup = read(path .. '.bak.txt')
    if not next(backup) then return chat.AddText('ActMod+  Нет резервной копии') end
    if IsValid(S.window) then S.window:Remove() end
    if S.EndScene then S.EndScene() end
    for k in pairs(prefs) do prefs[k]=nil end
    for k,v in pairs(backup) do prefs[k]=v end
    S.Defaults()
    S.Save()
    S.Open(5)
    chat.AddText('ActMod+  Настройки восстановлены')
end
function S.Dance(p)
    local id = p:GetNWString('A_ActMod.TmpDir','')
    return id ~= '' and id or p:GetNWString('A_ActMod.Dir','')
end
function S.Play(id)
    if not S.ID(id) or not mod.GTabActO[id] then return end
    if mod:IsDanceBlacklisted(id) or mod:IsDanceBlacklisted(id .. '.png') then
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


-- One model per browser, no act commands, world effects or playback timers.
function S.PreviewFrame(panel,ent)
    local clip = panel.AMPClip
    if not clip then return end
    if ent:GetSequence() ~= clip.seq then ent:ResetSequence(clip.seq) end
    local elapsed=RealTime()-clip.at
    local cycle=(clip.cycle+elapsed/clip.duration)%1
    ent:SetCycle(cycle)
    if clip.jobs then
        if clip.last and cycle<clip.last then
            S.LoadPreviewProps(ent,clip)
            if not clip.jobs then ent:InvalidateBoneCache() return end
        end
        clip.last=cycle
        for key,job in pairs(clip.jobs) do
            if RealTime()>=job.at then
                clip.jobs[key]=nil
                local ok,err=pcall(job.run)
                if not ok then ErrorNoHalt('[ActMod+] '..tostring(err)..'\n') end
            end
        end
    end
    ent:InvalidateBoneCache()
end

-- Keep timed accessories on this preview's own clock. Closing the
-- panel or replacing a clip discards pending changes immediately.
function S.LoadPreviewProps(ent,clip)
    mod:RemoveCrMdl(ent,'*')
    local jobs={}
    clip.jobs=jobs
    ent.AMPPreview={
        Exists=function(key) return jobs[key]~=nil end,
        Remove=function(key) jobs[key]=nil end,
        Create=function(key,delay,_,fn) jobs[key]={at=RealTime()+delay,run=fn} end
    }
    local ok,err=pcall(mod.AA_AddModel,mod,ent,clip.id,false)
    if not ok then ErrorNoHalt('[ActMod+] '..tostring(err)..'\n') end
    if not next(jobs) then clip.jobs=nil end
end
local function drawPreview(panel,ent)
    if not panel.AMPClip then return end
    ent=ent or panel:GetEntity()
    if not IsValid(ent) then return end
    local def = scripted_ents.GetStored('sent_dance_partner')
    if def and def.t.DrawActModProp then
        for i=1,4 do
            local model = ent['AAct_mdl'..i]
            if IsValid(model) and not model.tHide then
                def.t.DrawActModProp(ent,model,ent['AAct_Tmdl'..i])
            end
        end
    end
    if S.PreviewEffects then S.PreviewEffects(ent,panel.AMPClip.id) end
end

function S.Preview(panel,id,legacy)
    local player = LocalPlayer()
    local model = player:GetModel()
    local ent = panel:GetEntity()
    if not legacy and (not IsValid(ent) or ent:GetModel() ~= model) then
        if IsValid(ent) then mod:RemoveCrMdl(ent,'*') end
        panel:SetModel(model)
        ent = panel:GetEntity()
    end
    if not IsValid(ent) then return false end
    mod:RemoveCrMdl(ent,'*')
    panel.AMPClip = nil
    local seq = ent:LookupSequence(S.Sequence(id))
    if not seq or seq < 0 then return false end
    local item = mod.GTabActO[id]
    ent.AMPPreview = nil
    ent:SetSkin(player:GetSkin())
    for i=0,ent:GetNumBodyGroups()-1 do ent:SetBodygroup(i,player:GetBodygroup(i)) end
    ent.GetPlayerColor = function() return LocalPlayer():GetPlayerColor() end
    ent:ResetSequence(seq)
    ent:SetPlaybackRate(0)
    local cycle = S.Number(item and (item.G_Cycle or item.Cycle),0,1,0)
    ent:SetCycle(cycle)
    panel.AMPClip = {id=id,seq=seq,cycle=cycle,at=RealTime(),duration=S.Duration(ent,seq,item) or 1}
    panel.PostDrawModel = drawPreview
    if not legacy then
        panel.LayoutEntity = S.PreviewFrame
        local height = math.Clamp(player:OBBMaxs().z,20,180)
        panel:SetLookAt(Vector(0,0,height*.5))
        panel:SetCamPos(Vector(height*(panel.AMPZoom or 1.65),0,height*.58))
        panel:SetFOV(42)
        panel.OnRemove = function(self)
            local e = self:GetEntity()
            if IsValid(e) then mod:RemoveCrMdl(e,'*') e:Remove() end
        end
    end
    if S.HasProps(id,item) then S.LoadPreviewProps(ent,panel.AMPClip) end
    if S.WarmMusic and not legacy then S.WarmMusic(id) end
    return true
end

-- Check only files referenced by this act. A missing asset is reported once.
local checked = {}
function S.CheckAssets(id)
    local function verify(path)
        if not isstring(path) or checked[path] then return end
        checked[path]=true
        if not file.Exists(path,'GAME') then print('[ActMod+] '..id..'  Нет файла '..path) end
    end
    local sounds=mod.HaseTablSounds and mod.HaseTablSounds[id]
    if sounds then
        for slot=1,5,2 do
            local paths=sounds[slot]
            if istable(paths) then
                for _,v in ipairs(paths) do if isstring(v) then verify('sound/'..v) end end
            end
        end
    end
    local item=mod.GTabActO[id]
    local inclusion=item and item.TabInclusion
    for _,v in pairs(inclusion and inclusion.Models or {}) do verify(v.model) end
end
hook.Add('ActMod_cl_StartAniAct_A','AMP.Assets',function(p,id)
    if p==LocalPlayer() and S.ID(id) then S.CheckAssets(id) end
end)
