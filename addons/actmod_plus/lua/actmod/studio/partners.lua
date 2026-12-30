if not A_AM or not A_AM.ActMod or not A_AM.ActMod.SetChfg then return end
local mod = A_AM.ActMod
local S = mod.Studio
local class = 'sent_dance_partner'

local function owned(p, b)
    return IsValid(b) and b:GetClass() == class and b:GetCreator() == p
        and (not IsValid(b:GetDanceLeader()) or b:GetDanceLeader() == p)
end
local function troupe(p)
    local out = {}
    for _, b in ipairs(ents.FindByClass(class)) do
        if owned(p, b) then out[#out + 1] = b end
    end
    table.sort(out, function(a,b) return a:EntIndex() < b:EntIndex() end)
    return out
end
local function ground(p, pos, ignore)
    local head = pos + Vector(0,0,24)
    if pos:DistToSqr(p:GetPos()) > 1200^2 or not util.IsInWorld(head) then return end
    if util.TraceLine({start=p:EyePos(), endpos=head, filter=ignore, mask=MASK_PLAYERSOLID}).Hit then return end
    local floor = util.TraceHull({start=head, endpos=pos - Vector(0,0,52),
        mins=Vector(-14,-14,0), maxs=Vector(14,14,68), mask=MASK_PLAYERSOLID, filter=ignore})
    if floor.Hit and not floor.StartSolid and floor.HitNormal.z > 0.7 then return floor.HitPos end
end
local function validModel(model)
    return isstring(model) and #model <= 180 and model:lower():match('^models/[%w _./%-]+%.mdl$')
        and not model:find('..',1,true) and util.IsValidModel(model)
end
local function appearance(b,p)
    b:SetModel(p:GetModel())
    b:SetSkin(p:GetSkin())
    b:SetColor(p:GetColor())
    b:SetNWVector('AMPColor',p:GetPlayerColor())
    for i=0,p:GetNumBodyGroups()-1 do b:SetBodygroup(i,p:GetBodygroup(i)) end
    b:PrepareGestureLayers()
end
local function create(p, pos, model, yaw)
    if not p.CheckLimit or not p:CheckLimit('sents') or hook.Run('PlayerSpawnSENT', p, class) == false then return end
    if model == '' then model = DancePartner.DefaultModel end
    if not validModel(model) then model = p:GetModel() end
    local b = ents.Create(class)
    if not IsValid(b) then return end
    b:SetCreator(p)
    b:SetPos(pos)
    b:Spawn()
    b:Activate()
    if not b:ApplySettings(p, model, yaw, p:GetInfoNum('dance_partner_follow', 0) == 1,
        p:GetInfoNum('dance_partner_navigation', 0) == 1, p:GetInfoNum('dance_partner_party', 0) == 1) then
        b:Remove()
        return
    end
    p:AddCleanup('dance_partner', b)
    hook.Run('PlayerSpawnedSENT', p, b)
    return b
end
local function assign(p, b, id, start)
    if id and id ~= '' and (not S.Allowed(p, id) or b:LookupSequence(S.Sequence(id)) < 0) then return false end
    b.AMPSolo = id and id ~= ''
    b:SetNWString('AMPDance', id or '')
    b:SetNWFloat('AMPStart', start)
    b:SetDanceLeader(id and id ~= '' and NULL or p)
    b:PrepareGestureLayers()
    b:UpdateFollowing()
    return true
end
local function save(p, bots)
    local list = {}
    local yaw = p:EyeAngles().y
    for i, b in ipairs(bots) do
        if i > 32 then break end
        local v = WorldToLocal(b:GetPos(), angle_zero, p:GetPos(), Angle(0,yaw,0))
        list[i] = {x=v.x, y=v.y, z=v.z, yaw=b:GetAngles().y-yaw, model=b:GetModel(),
            id=b:GetNWString('AMPDance',''), mirror=b:GetNWBool('AMPMirror'), delay=b:GetNWFloat('AMPDelay'), gap=b.AMPGap}
    end
    S.Send('troupe', {list=list}, p)
end

S.handlers.bots = function(d,p)
    if GetConVarNumber('actmod_sv_enabled') == 0 or not p:Alive() or p:GetObserverMode() ~= 0 or (p.AMPBots or 0) > CurTime() then return end
    local mode = d.mode
    local spawn = mode == 'spawn' or mode == 'restore'
    p.AMPBots = CurTime() + (spawn and 1 or 0.2)
    local bots = troupe(p)
    if not spawn and istable(d.selection) and next(d.selection) then
        local selected = {}
        for _,id in ipairs(d.selection) do if isnumber(id) then selected[id]=true end end
        for i=#bots,1,-1 do
            if not selected[bots[i]:EntIndex()] then table.remove(bots,i) end
        end
        if #bots == 0 then return p:ChatPrint('Обновите список партнёров') end
    end
    if mode=='appearance' or mode=='model' then
        local model = mode=='appearance' and p:GetModel() or p:GetInfo('dance_partner_model')
        if not validModel(model) then return p:ChatPrint('Выберите модель в инструменте Dance Partner') end
        for _,b in ipairs(bots) do
            if mode=='appearance' then appearance(b,p)
            else
                b:SetModel(model)
                b:SetSkin(0)
                b:SetColor(color_white)
                b:SetNWVector('AMPColor',Vector(1,1,1))
                b:PrepareGestureLayers()
            end
        end
        return
    end
    if mode=='look' or mode=='unlook' then
        local pos = mode=='look' and p:GetEyeTrace().HitPos or nil
        for _,b in ipairs(bots) do
            b.AMPLook = pos
            b:SetNWBool('AMPFacePoint',pos~=nil)
            if pos then b:SetNWVector('AMPPoint',pos) end
            b:UpdateFollowing()
        end
        return
    end
    if mode=='pairs' then
        if not S.Allowed(p,d.id) then return end
        local pair = mod.GTabActCoop and mod.GTabActCoop[d.id]
        local left,right = pair and pair.ani_pl2 or d.id,pair and pair.ani_pl1 or d.id
        if not S.Allowed(p,left) or not S.Allowed(p,right) then return p:ChatPrint('Эта пара недоступна') end
        local n,now = 0,CurTime()
        local ignore = ents.FindByClass(class)
        ignore[#ignore+1]=p
        for i=1,#bots-1,2 do
            local a,b = bots[i],bots[i+1]
            local angle = Angle(0,a:GetAngles().y,0)
            local forward = pair and tonumber(pair.Forward) or 0
            local rightward = pair and tonumber(pair.Right) or 0
            if forward==0 and rightward==0 then forward=S.Number(d.gap,32,160,52) end
            local offset = angle:Forward()*forward
            if rightward~=0 then offset=offset+angle:Right()*rightward end
            local dest = ground(p,a:GetPos()+offset,ignore)
            if dest and a:LookupSequence(S.Sequence(left))>=0 and b:LookupSequence(S.Sequence(right))>=0 then
                a.AMPRoute,b.AMPRoute,a.AMPLayout,b.AMPLayout = nil,nil,nil,nil
                a.AMPLook,b.AMPLook = nil,nil
                a:SetNWBool('AMPFacePoint',false) b:SetNWBool('AMPFacePoint',false)
                a:SetNWFloat('AMPDelay',0) b:SetNWFloat('AMPDelay',0)
                assign(p,a,left,now) assign(p,b,right,now)
                b:MoveToLayout(dest,angle.y+(pair and not pair.r180 and 0 or 180))
                n=n+1
            end
        end
        return p:ChatPrint('ActMod+  Создано пар '..n..' из '..math.floor(#bots/2))
    end
    if mode == 'save' then return save(p,bots) end
    if mode == 'clear' then p.AMPPoints = nil end
    if mode == 'point' then
        local tr = p:GetEyeTrace()
        p.AMPPoints = p.AMPPoints or {}
        if tr.Hit and tr.HitNormal.z >= 0.7 and #p.AMPPoints < 32 and p:GetPos():DistToSqr(tr.HitPos) < 1200^2 then
            table.insert(p.AMPPoints,tr.HitPos)
            p:ChatPrint('ActMod+  Точек маршрута ' .. #p.AMPPoints)
        end
        return
    end
    if mode == 'route' or mode == 'clear' then
        if mode == 'route' and (not p.AMPPoints or #p.AMPPoints < 2) then return p:ChatPrint('Добавьте минимум две точки') end
        for _, b in ipairs(bots) do
            b.AMPRoute = p.AMPPoints and {points=p.AMPPoints, index=1, trail={}, speed=S.Number(d.speed,5,90,35)}
            b:UpdateFollowing()
        end
        return
    end
    if mode == 'solo' then
        local b = p:GetEyeTrace().Entity
        if not owned(p,b) or not S.ID(d.id) or not assign(p,b,d.id,CurTime()) then
            p:ChatPrint('Наведитесь на своего партнёра и выберите совместимый танец')
        end
        return
    end
    if mode == 'random' then
        local choices = {}
        for id, item in pairs(mod.GTabActO) do
            if S.ID(id) and item.NoStop ~= 63 and S.Allowed(p,id) then choices[#choices+1] = id end
        end
        for _, b in ipairs(bots) do
            for _ = 1, math.min(20,#choices) do
                local index = math.random(#choices)
                if assign(p,b,choices[index],CurTime()) then
                    choices[index] = choices[#choices]
                    choices[#choices] = nil
                    break
                end
            end
        end
        return
    end
    if mode == 'link' or mode == 'all' then
        if mode == 'all' and not S.ID(d.id) then return end
        for _, b in ipairs(bots) do assign(p,b,mode == 'all' and d.id or nil,CurTime()) end
        return
    end
    if not spawn and mode ~= 'layout' and mode ~= 'style' then return end
    local list = mode == 'restore' and istable(d.list) and d.list
    if mode == 'restore' and not list then return end
    local n = spawn and math.min(32 - #bots, list and #list or math.floor(S.Number(d.count,1,32,4))) or #bots
    if n <= 0 then return p:ChatPrint('ActMod+  Проверьте число партнёров (от 1 до 32)') end
    local gap = S.Number(d.gap,32,160,60)
    local origin, yaw = p:GetPos(), Angle(0,p:EyeAngles().y,0)
    local ignore = ents.FindByClass(class)
    ignore[#ignore+1] = p
    local created, changed = {}, 0
    local models = d.models == true and table.GetKeys(player_manager.AllValidModels())
    for i=1,n do
        local spec = list and istable(list[i]) and list[i] or {}
        local b = not spawn and bots[i] or nil
        local offset = list and Vector(S.Number(spec.x,-1200,1200,0),S.Number(spec.y,-1200,1200,0),S.Number(spec.z,-300,300,0))
            or S.Offset(d.shape,i,n,gap)
        offset:Rotate(yaw)
        local pos = mode ~= 'style' and ground(p,origin + offset,ignore)
        local angle = yaw.y + S.Number(spec.yaw,-360,360,0)
        if pos and spawn then
            local model = models and #models > 0 and player_manager.TranslatePlayerModel(table.Random(models))
                or spec.model or p:GetInfo('dance_partner_model')
            b = create(p,pos,model,angle)
            if not IsValid(b) then break end
            created[#created+1], ignore[#ignore+1] = b,b
            if not assign(p,b,spec.id,CurTime()) then assign(p,b,nil,CurTime()) end
        elseif pos and b then
            b:MoveToLayout(pos,angle)
        end
        if b and (pos or mode == 'style') then
            changed = changed + 1
            if spawn and d.copy == true and not list then appearance(b,p) end
            b.AMPRadius = d.radius and S.Number(d.radius,64,480,160) or nil
            b.AMPGap = S.Number(spec.gap,32,160,gap)
            b:SetNWBool('AMPMirror',list and spec.mirror == true or not list and d.mirror == true)
            b:SetNWFloat('AMPDelay',S.Number(spec.delay,0,10,math.min(10,(i-1)*S.Number(d.wave,0,1,0))))
        end
    end
    if #created > 0 then
        undo.Create('Dance Partner')
        for _, b in ipairs(created) do undo.AddEntity(b) end
        undo.SetPlayer(p)
        undo.Finish()
    end
    if changed < n then p:ChatPrint('ActMod+  Размещено ' .. changed .. ' из ' .. n .. '. Проверьте место и лимиты сервера.') end
end
