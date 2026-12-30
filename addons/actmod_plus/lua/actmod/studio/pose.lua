if not A_AM or not A_AM.ActMod or not A_AM.ActMod.SetChfg then return end
local mod = A_AM.ActMod
local S = mod.Studio
local options = S.options

function S.Bone(ent, name)
    local side, part = name:match('Bip01_([LR])_(%w+)')
    if not side then return end
    local prefix = side == 'L' and 'Left' or 'Right'
    local long = prefix .. part
    return ent:LookupBone('mixamorig:' .. long) or ent:LookupBone('mixamorig_' .. long)
        or ent:LookupBone(long) or ent:LookupBone(part .. '.' .. side) or ent:LookupBone('Bip01 ' .. side .. ' ' .. part)
        or ent:LookupBone(part:lower() .. '.' .. side) or ent:LookupBone('J_Bip_' .. side .. '_' .. part)
        or ent:LookupBone('bip_'..part:lower()..'_'..side:lower())
end
function S.Grip(ent,bone)
    if not options.grip or not bone then return 1 end
    local len = ent:BoneLength(bone)
    if len and len>0 then return math.Clamp(len/11,.75,1.35) end
    local forearm=ent:GetBoneParent(bone)
    if forearm and forearm>=0 then
        local span=ent:BoneLength(forearm)
        if span and span>0 then return math.Clamp(span/12,.75,1.35) end
    end
    return 1
end

-- Conservative torso clearance for hand props only. Do not move
-- world props or items whose poses are controlled by an animation rig.
function S.Clearance(ent,pos)
    if not options.grip then return pos end
    local center=ent:WorldSpaceCenter()
    local height=ent:OBBMaxs().z-ent:OBBMins().z
    if math.abs(pos.z-center.z)>height*.28 then return pos end
    local delta=pos-center
    delta.z=0
    local distance=delta:Length()
    local radius=math.Clamp(height*.125,4,16)
    if distance>=radius or distance<.001 then return pos end
    return pos+delta*(math.min(4,radius-distance)/distance)
end

-- Cache bone indices per model. Never rebuild a skeleton in its own callback.
local function rig(ent)
    local bones = {model=ent:GetModel(), feet={}, heads={}, planted={}, accessories={}, previous={}, indices={}}
    for i=0,ent:GetBoneCount()-1 do
        local name = string.lower(ent:GetBoneName(i) or '')
        if name ~= '__invalidbone__' then
            local foot = name:find('foot',1,true) or name:find('toe',1,true)
            local cloth = name:find('hair',1,true) or name:find('skirt',1,true) or name:find('coat',1,true)
            if foot then bones.feet[i] = true end
            if name:find('head',1,true) or name:find('neck',1,true) then bones.heads[i]=true end
            if cloth then bones.accessories[i] = true end
            if foot or cloth or name:find('bip01',1,true) or name:find('mixamorig',1,true) then
                bones.indices[#bones.indices+1] = i
            end
        end
    end
    return bones
end
local function adjust(ent)
    local b = ent.AMPRig
    if not b or b.model ~= ent:GetModel() then return end
    local now,origin = CurTime(),ent:GetPos()
    local blend = b.from and math.Clamp((now-b.start)/(b.exiting and .23 or .16),0,1) or 1
    if blend >= 1 then b.from = nil end
    for _, i in ipairs(b.indices) do
        -- Without blending only the enabled corrections need bone matrices.
        local needed = options.blend or (b.from and b.from[i])
            or (options.feet and b.feet[i]) or (options.cloth and b.accessories[i] and b.sway)
        local m = needed and ent:GetBoneMatrix(i)
        if m then
            local pos, ang = m:GetTranslation(), m:GetAngles()
            local changed
            if b.from and b.from[i] then
                pos = LerpVector(blend,origin+b.from[i].pos,pos)
                local amount = blend
                if b.exiting and b.heads[i] then amount=blend*blend*(3-2*blend) end
                ang = LerpAngle(amount,b.from[i].ang,ang)
                changed = true
            end
            if options.feet and b.feet[i] and not b.exiting and pos.z-origin.z < 10 then
                local hit = util.TraceLine({start=pos+vector_up*9,endpos=pos-vector_up*16,mask=MASK_SOLID_BRUSHONLY})
                if hit.Hit and hit.HitNormal.z > 0.6 then
                    pos.z = pos.z + math.Clamp(hit.HitPos.z-origin.z,-3,4)
                    if options.plant then
                        local floor = hit.HitPos.z
                        pos.z=math.max(floor+.35,pos.z)
                        local pin=b.planted[i]
                        if pos.z-floor>6 then b.planted[i]=nil
                        elseif not pin or pos:DistToSqr(pin)>3^2 then
                            b.planted[i]=Vector(pos.x,pos.y,pos.z)
                        else
                            pos.x,pos.y=pin.x,pin.y
                        end
                    end
                    changed = true
                else b.planted[i]=nil end
            elseif b.feet[i] then b.planted[i]=nil end
            if options.cloth and b.accessories[i] and b.sway then
                pos = pos + b.sway
                changed = true
            end
            if options.blend then
                -- A sequence change hands the previous table to b.from.
                local sample = b.previous[i] or {}
                sample.pos, sample.ang = pos-origin, ang
                b.previous[i] = sample
            end
            if changed then
                m:SetTranslation(pos)
                m:SetAngles(ang)
                ent:SetBoneMatrix(i,m)
            end
        end
    end
end
function S.ClearPose(ent)
    local b = ent.AMPRig
    if b and b.callback then ent:RemoveCallback('BuildBonePositions',b.callback) end
    ent.AMPRig = nil
    if ent.AMPFace then
        for i in pairs(ent.AMPFace.weights) do if i < ent:GetFlexNum() then ent:SetFlexWeight(i,0) end end
        ent.AMPFace = nil
    end
end
function S.Pose(ent)
    if not (options.blend or options.feet or options.cloth) or options.low or ent:GetPos():DistToSqr(EyePos()) > 550^2 then
        if ent.AMPRig then S.ClearPose(ent) end
        return
    end
    local b = ent.AMPRig
    if not b or b.model ~= ent:GetModel() then
        S.ClearPose(ent)
        b = rig(ent)
        b.callback = ent:AddCallback('BuildBonePositions',adjust)
        ent.AMPRig = b
    end
    if b.frame == FrameNumber() then return end
    b.frame = FrameNumber()
    local seq = ent:GetSequence()
    if b.exiting then b.exiting=nil end
    if options.blend and b.seq and b.seq ~= seq then
        b.from,b.previous,b.start = b.previous,{},CurTime()
        b.planted={}
    end
    b.seq = seq
    if options.cloth then
        local pos,dt = ent:GetPos(),math.Clamp(FrameTime(),0.001,0.04)
        local velocity = (pos-(b.pos or pos))/dt
        local a = (b.velocity or velocity)-velocity
        local d = (b.sway or vector_origin) + a:GetNormalized()*math.min(1.2,a:Length()*0.01)
        b.sway = d:GetNormalized()*math.min(2,d:Length())*math.exp(-8*dt)
        b.velocity,b.pos = velocity,pos
    end
end
function S.FinishPose(ent)
    local b=ent.AMPRig
    if not b or not options.blend or not next(b.previous) or b.model~=ent:GetModel()
        or ent:IsPlayer() and not ent:Alive() then return S.ClearPose(ent) end
    if not b.exiting then
        b.from,b.previous,b.start,b.exiting=b.previous,{},CurTime(),true
        b.sway=nil
        timer.Simple(.25,function()
            if IsValid(ent) and ent.AMPRig==b and b.exiting and CurTime()-b.start>=.23 then S.ClearPose(ent) end
        end)
    elseif CurTime()-b.start>.24 then S.ClearPose(ent) end
end
hook.Add('PrePlayerDraw','AMP.Pose',function(p)
    if p.ActModClock and p:Alive() then S.Pose(p) elseif p.AMPRig then S.FinishPose(p) end
end)
hook.Add('ActMod_RunStopAct_b','AMP.Pose', S.FinishPose)

-- Partners using the same player pose share flex reads for this frame.
-- Different partner models can request different subsets of flex IDs.
local function flexWeight(p,pose,j)
    if not p or j < 0 then return 0 end
    if not pose.flexWeights then
        pose.flexWeights, pose.flexFrames = {}, {}
    end
    if pose.flexFrames[j] ~= pose.frame then
        pose.flexWeights[j] = p:GetFlexWeight(j) or 0
        pose.flexFrames[j] = pose.frame
    end
    return pose.flexWeights[j]
end

local function face(bot,p,pose)
    if bot:GetNWBool('AMPFacePoint',false) then bot:SetEyeTarget(bot:GetNWVector('AMPPoint')) end
    if not options.face or options.low or bot:GetPos():DistToSqr(EyePos()) > 550^2 then
        if bot.AMPFace then S.ClearPose(bot) end
        return
    end
    local f = bot.AMPFace
    local model = p and p:GetModel() or ''
    if not f or f.source ~= model or f.model ~= bot:GetModel() then
        f = {source=model,model=bot:GetModel(),weights={}}
        bot.AMPFace = f
        for i=0,bot:GetFlexNum()-1 do
            local name = bot:GetFlexName(i)
            local other = p and p:GetFlexIDByName(name)
            if other and other >= 0 then f.weights[i] = other end
            if name == 'blink' then f.blink=i f.weights[i]=other or -1 end
        end
    end
    if (f.next or 0) > CurTime() then return end
    f.next = CurTime()+0.033
    local phase = CurTime() % 3.8
    for i,j in pairs(f.weights) do
        local weight = flexWeight(p,pose,j)
        if i == f.blink then weight = math.max(weight,1-math.abs(phase-0.09)/0.09) end
        bot:SetFlexWeight(i,weight)
    end
    if not bot:GetNWBool('AMPFacePoint',false) then
        bot:SetEyeTarget(bot:WorldSpaceCenter()+vector_up*24+bot:GetForward()*100+bot:GetRight()*(math.sin(CurTime())*8))
    end
end

function S.Partner(bot,leader,pose,rendering)
    local solo = bot.AMPSolo or ''
    local lag = bot:GetNWFloat('AMPDelay',0)
    if solo ~= '' then
        local name = S.Sequence(solo)
        local clip = bot.AMPSoloClip
        if not clip or clip.name ~= name or clip.dance ~= solo then
            local seq = bot:LookupSequence(name)
            if seq < 0 then return end
            clip = {seq=seq, name=name, dance=solo, hasProps=false}
        end
        if bot:GetSequence() ~= clip.seq then bot:SetSequence(clip.seq) end
        if not clip.duration then
            local duration = bot:SequenceDuration(clip.seq)
            if duration > 0 then
                clip.duration = duration
                bot.AMPSoloClip = clip
            end
        end
        clip.start = bot:GetNWFloat('AMPStart',0)
        local item = mod.GTabActO[solo]
        local rate = S.Number(item and item.Rate,0.1,3,1)
        bot:SetCycle((math.max(0,CurTime()-clip.start-lag)*rate/math.max(clip.duration or 0,0.01))%1)
        bot:SetPlaybackRate(0)
        bot:SyncActModProps(bot,clip)
        if rendering ~= false then face(bot,nil) end
    elseif pose and pose.active then
        if lag > 0 and pose.clock then
            bot:SetCycle(mod.DanceClock.Phase(pose.clock,CurTime()-lag))
        end
        if rendering ~= false then face(bot,leader,pose) end
    elseif bot.AMPFace or bot.AMPRig then S.FinishPose(bot) end
end

local reflection = Matrix()
reflection:Scale(Vector(1,-1,1))
function S.DrawPartner(bot,flags)
    if bot.LastPropDance then S.Pose(bot) end
    if not bot:GetNWBool('AMPMirror',false) then return bot:DrawModel(flags) end
    bot:EnableMatrix('RenderMultiply',reflection)
    render.CullMode(MATERIAL_CULLMODE_CW)
    bot:DrawModel(flags)
    render.CullMode(MATERIAL_CULLMODE_CCW)
    bot:DisableMatrix('RenderMultiply')
end
function S.ReflectProp(bot,pos,ang)
    local center,axis = bot.DanceRenderPos or bot:GetPos(),bot:GetAngles()
    local relative,rot = WorldToLocal(pos,ang,center,axis)
    relative.y, rot.y, rot.r = -relative.y,-rot.y,-rot.r
    return LocalToWorld(relative,rot,center,axis)
end
