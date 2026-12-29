if not A_AM or not A_AM.ActMod or not A_AM.ActMod.SetChfg then return end
local mod = A_AM.ActMod
local S = mod.Studio
local options = S.options
local class = 'sent_dance_partner'
local free, group, lastView
local function active(p)
    return IsValid(p) and p:Alive() and p:A_ActMod_GetIsAct()
end
function S.HideHUD()
    return options.hide and active(LocalPlayer()) and not IsValid(S.window)
end
hook.Add('HUDShouldDraw','AMP.Film',function()
    if S.HideHUD() then return false end
end)
function S.Camera()
    return {camera=options.camera or 'normal', zoom=options.zoom or 140, height=options.height or 24,
        angle=options.angle or 0, fov=options.fov or 75}
end
function S.SetCamera(preset)
    for k in pairs(S.Camera()) do options[k] = preset[k] end
    free, lastView = nil, nil
    S.Save()
end
function S.FreeMove(cmd)
    if options.camera ~= 'free' or not free or mod:IsVR(LocalPlayer()) then return end
    free.ang.p = math.Clamp(free.ang.p + cmd:GetMouseY()*0.02,-85,85)
    free.ang.y = free.ang.y - cmd:GetMouseX()*0.02
    cmd:ClearMovement()
    cmd:RemoveKey(IN_JUMP)
    cmd:RemoveKey(IN_DUCK)
    return true
end
local function key(a,b)
    return (input.IsKeyDown(a) and 1 or 0) - (input.IsKeyDown(b) and 1 or 0)
end
local function framing(p,center)
    if not group or group.at < CurTime() then
        local low, high = Vector(center), Vector(center)
        local function extend(e)
            local pos = e:WorldSpaceCenter()
            if pos:DistToSqr(center) < 600^2 then
                low.x, low.y, low.z = math.min(pos.x,low.x), math.min(pos.y,low.y), math.min(pos.z,low.z)
                high.x, high.y, high.z = math.max(pos.x,high.x), math.max(pos.y,high.y), math.max(pos.z,high.z)
            end
        end
        for _, b in ipairs(ents.FindByClass(class)) do
            if b:GetDanceLeader() == p or b:GetNWString('AMPDance','') ~= '' then extend(b) end
        end
        local dance = S.Dance(p)
        for _, other in player.Iterator() do
            if active(other) and not other:IsDormant() and S.Dance(other) == dance then extend(other) end
        end
        group = {at=CurTime()+0.2,center=(low+high)*0.5,radius=low:Distance(high)*0.5}
    end
    return group.center,group.radius
end
local autoDance, autoAngle
local cameraTrace = {mins=Vector(-4,-4,-4),maxs=Vector(4,4,4),mask=MASK_SOLID,output={}}
function S.View(p,origin,angles,fov)
    local mode = options.camera
    if not mode or mode == 'normal' then free,lastView=nil,nil return end
    local aim = p:WorldSpaceCenter()
    local distance, yaw = options.zoom or 140, angles.y + (options.angle or 0)
    local range = GetConVarNumber('actmod_sv_rangecam')
    if range < 10 then return end
    local target,view
    if mode == 'free' then
        free = free or {pos=origin,ang=Angle(angles.p,angles.y,0)}
        view = free.ang
        local v = vector_origin
        if not gui.IsGameUIVisible() and not vgui.CursorVisible() and not p:IsTyping() then
            v = view:Forward()*key(KEY_W,KEY_S) + view:Right()*key(KEY_D,KEY_A) + vector_up*key(KEY_SPACE,KEY_LCONTROL)
        end
        target = free.pos + v:GetNormalized()*math.min(FrameTime(),0.05)*200
    else
        free = nil
        if mode == 'group' then
            local center,r = framing(p,aim)
            aim, distance = center, math.max(distance,(r+42)/math.tan(math.rad((options.fov or fov)/2)))
        elseif mode == 'orbit' then yaw = yaw + CurTime()*18
        elseif mode == 'auto' then
            local state = p.ActModClock
            local t = state and mod.DanceClock.Phase(state,CurTime())*2*math.pi or 0
            distance = distance + 16*math.cos(t)
            local dance = S.Dance(p)
            if autoDance ~= dance then
                autoDance, autoAngle = dance, (tonumber(util.CRC(dance)) % 3 - 1)*40
            end
            yaw = yaw + autoAngle + 24*math.sin(t)
        end
        target = aim - Angle(0,yaw,0):Forward()*distance + vector_up*(options.height or 24)
        if lastView then target = LerpVector(1-math.exp(-10*FrameTime()),lastView,target) end
    end
    local delta = target - origin
    if delta:LengthSqr() > range*range then target = origin + delta:GetNormalized()*range end
    cameraTrace.start, cameraTrace.endpos, cameraTrace.filter = origin, target, p
    local hit = util.TraceHull(cameraTrace) or cameraTrace.output
    if hit.StartSolid then return end
    lastView = hit.HitPos
    if free then free.pos = lastView end
    return {origin=lastView, angles=view or (aim-lastView):Angle(),fov=options.fov or fov,drawviewer=true}
end

local glow = Material('sprites/light_glow02_add')
local floorMat = Material('models/debug/debugwhite')
local tiles, floorOrigin
local tileTrace = {mask=MASK_SOLID_BRUSHONLY,output={}}
local above, below = Vector(0,0,16), Vector(0,0,28)
local palette = {}
local function floorTiles(p)
    local pos = p:GetPos()
    if floorOrigin and pos:DistToSqr(floorOrigin) < 48^2 then return end
    floorOrigin, tiles = pos, {}
    for x=-3,3 do
        for y=-3,3 do
            local mid = pos + Vector(x*35,y*35,0)
            tileTrace.start, tileTrace.endpos = mid+above, mid-below
            local tr = util.TraceLine(tileTrace) or tileTrace.output
            if tr.Hit and tr.HitNormal.z > 0.9 then
                tiles[#tiles+1] = {pos=tr.HitPos+tr.HitNormal*0.6, normal=tr.HitNormal, offset=(x+y)*25}
            end
        end
    end
end
hook.Add('PostDrawTranslucentRenderables','AMP.Stage',function(depth,sky)
    if depth or sky or not (options.light or options.floor or options.spark) then return end
    local p = LocalPlayer()
    if not active(p) or GetConVarNumber('actmod_sv_enabled_addef') == 0 then return end
    local t = CurTime()
    local hue = ((options.hue or 175) + t*24) % 360
    local color = (options.light or options.spark) and HSVToColor(hue,0.65,1)
    if options.light then
        local light = DynamicLight(p:EntIndex()+18000)
        if light then
            light.pos, light.r, light.g, light.b = p:WorldSpaceCenter()+vector_up*60,color.r,color.g,color.b
            light.brightness, light.decay, light.size, light.dietime = 1.4,500,280,t+0.12
        end
    end
    if options.floor then
        floorTiles(p)
        render.SetMaterial(floorMat)
        -- All tiles on a diagonal have the same tint.
        for key in pairs(palette) do palette[key] = nil end
        for _, tile in ipairs(tiles) do
            local tint = palette[tile.offset]
            if not tint then
                tint = HSVToColor((hue+tile.offset)%360,0.74,0.65)
                palette[tile.offset] = tint
            end
            render.DrawQuadEasy(tile.pos,tile.normal,32,32,tint,0)
        end
    end
    if options.spark then
        render.SetMaterial(glow)
        local origin = p:GetPos()
        for i=1,16 do
            local a = t + i*math.pi/8
            render.DrawSprite(origin+Vector(56*math.cos(a),56*math.sin(a),40+32*math.sin(a*3+t)),10,10,color)
        end
    end
end)

-- Camera and scenery only. A scene never starts or changes an emote.
function S.Cue(at)
    local cue = S.Camera()
    cue.at, cue.light, cue.spark, cue.floor, cue.hue = at, options.light, options.spark, options.floor, options.hue
    return cue
end
local function apply(cue)
    options.light,options.spark,options.floor,options.hue = cue.light,cue.spark,cue.floor,cue.hue
    S.SetCamera(cue)
end
function S.EndScene()
    if S.scene then apply(S.scene.before) S.scene=nil end
end
function S.StartScene(list)
    S.EndScene()
    if not list or #list == 0 then return end
    S.scene = {start=CurTime(), i=1, list=table.Copy(list), before=S.Cue(0)}
end
hook.Add('Think','AMP.Scene',function()
    local scene = S.scene
    if not scene then return end
    local t = CurTime()-scene.start
    local cue = scene.list[scene.i]
    if cue and t >= cue.at then
        apply(cue)
        scene.i = scene.i + 1
    elseif not cue and t > scene.list[#scene.list].at + 3 then S.EndScene() end
end)
hook.Add('ActMod_RunStopAct_b','AMP.Camera',function(p)
    if p == LocalPlayer() then
        lastView, free, group, tiles, floorOrigin = nil,nil,nil,nil,nil
        S.EndScene()
    end
end)

local bench
function S.EndTest()
    if not bench then return end
    for _, ent in ipairs(bench.models) do if IsValid(ent) then ent:Remove() end end
    local dt = math.max(0.01,SysTime()-bench.start)
    chat.AddText(string.format('ActMod+  Моделей %d, средний FPS %.1f',#bench.models,bench.frames/dt))
    bench = nil
end
function S.Test(id)
    if bench then S.EndTest() return end
    local p = LocalPlayer()
    if not id or p:LookupSequence(S.Sequence(id)) < 0 then return chat.AddText('Сначала выберите доступный танец') end
    local dir = Angle(0,p:EyeAngles().y,0)
    bench = {models={},start=SysTime(),frames=0}
    for i=0,99 do
        local e = ClientsideModel(p:GetModel())
        if not IsValid(e) then break end
        e:SetPos(p:GetPos()+dir:Forward()*(160+math.floor(i/10)*50)+dir:Right()*(i%10-4.5)*50)
        e:SetAngles(Angle(0,dir.y+180,0))
        e:ResetSequence(e:LookupSequence(S.Sequence(id)))
        e:SetPlaybackRate(0)
        e:DrawShadow(false)
        bench.models[#bench.models+1] = e
    end
    bench.start = SysTime()
end
hook.Add('Think','AMP.Test',function()
    if not bench then return end
    local elapsed = SysTime()-bench.start
    if elapsed > 10 then S.EndTest() return end
    bench.frames = bench.frames + 1
    for _, e in ipairs(bench.models) do
        if IsValid(e) then e:SetCycle((elapsed/math.max(e:SequenceDuration(),0.01))%1) end
    end
end)
hook.Add('ShutDown','AMP.Test',S.EndTest)
hook.Add('PreCleanupMap','AMP.Test',S.EndTest)

local function label(text,x,y)
    draw.SimpleTextOutlined(text,'DermaDefaultBold',x,y,color_white,TEXT_ALIGN_CENTER,TEXT_ALIGN_CENTER,1,color_black)
end
hook.Add('HUDPaint','AMP.Info',function()
    if S.HideHUD() then return end
    if options.names then
        for _, p in player.Iterator() do
            if active(p) and not p:IsDormant() and p:GetPos():DistToSqr(EyePos()) < 700^2 then
                local point = p:EyePos()+vector_up*18
                local at = point:ToScreen()
                if at.visible and not util.TraceLine({start=EyePos(),endpos=point,mask=MASK_SOLID_BRUSHONLY}).Hit then
                    label(S.Name(S.Dance(p)),at.x,at.y)
                end
            end
        end
    end
    if options.monitor or bench then
        local state = LocalPlayer().ActModClock
        local info = state and string.format('Сдвиг %.1f мс', (state.drift or 0)*1000) or 'Нет танца'
        label(string.format('ActMod+    %d FPS    %s    Lua %.1f МБ',1/math.max(RealFrameTime(),0.001),info,collectgarbage('count')/1024),ScrW()/2,40)
    end
end)
