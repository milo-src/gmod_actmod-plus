include("shared.lua")

-- One reusable snapshot per leader. Never share a partner's mutable models,
-- offsets or layer IDs: different player models use different sequence IDs.
local function readSequence(leader, sequence)
    if sequence and sequence >= 0 then return leader:GetSequenceName(sequence) end
end

local function readProp(state, leader, slot)
    local source = leader["AAct_mdl" .. slot]
    local params = leader["AAct_Tmdl" .. slot]
    local valid = IsValid(source)
    local path = valid and source:GetModel() or (istable(params) and params.mdl)
    local changed = state.source ~= source or state.path ~= path
    state.source, state.params, state.path = source, params, path
    if not valid then return istable(params) end
    local material, skin, groups = source:GetMaterial(), source:GetSkin(), source:GetNumBodyGroups()
    changed = changed or state.material ~= material or state.skin ~= skin or state.groups ~= groups
    state.material, state.skin, state.groups = material, skin, groups
    for i = 0, groups - 1 do
        local value = source:GetBodygroup(i)
        if state[i] ~= value then state[i], changed = value, true end
    end
    if changed then state.revision = (state.revision or 0) + 1 end
    state.sequence, state.cycle, state.rate = source:GetSequence(), source:GetCycle(), source:GetPlaybackRate()
    return true
end

local function leaderPose(leader)
    local frame = FrameNumber()
    local pose = leader.ActModPlusMirrorPose
    if not pose then
        pose = {props = {{}, {}, {}, {}}}
        for slot = GESTURE_SLOT_ATTACK_AND_RELOAD, GESTURE_SLOT_CUSTOM do pose[slot] = {} end
        leader.ActModPlusMirrorPose = pose
    elseif pose.frame == frame then
        return pose
    end

    local seq = leader:GetSequence()
    pose.active = leader:GetNWBool("A_AM.ActMod.IsAct", false)
    pose.start = pose.active and leader:GetNWString("A_ActMod.OneStart1", "") or nil
    local state = pose.active and leader.ActModClock
    local clock = A_AM and A_AM.ActMod and A_AM.ActMod.DanceClock
    -- The engine can still report the previous sequence on the first frame
    -- of a transition. Read both the sequence and the cycle from one snapshot.
    pose.clock = nil
    if state and clock and (not state.start or state.start == pose.start)
        and (not state.model or state.model == leader:GetModel())
        and not (leader.ActMod_OPT_VR and leader.ActMod_OPT_VR.NoAni) then
        pose.clock = state
        pose.name = state.name or readSequence(leader, state.seq)
        pose.cycle, pose.rate = clock.Phase(state, CurTime()), state.rate
        pose.lastDanceSeq = state.seq
    else
        if not pose.active and pose.lastDanceSeq ~= seq then pose.lastDanceSeq = nil end
        if not pose.active and pose.lastDanceSeq == seq then
            pose.name, pose.cycle, pose.rate = nil, 0, 0
        else
            pose.name = readSequence(leader, seq)
            pose.cycle, pose.rate = leader:GetCycle(), leader:GetPlaybackRate()
        end
    end
    pose.hasLayers = false
    for slot = GESTURE_SLOT_ATTACK_AND_RELOAD, GESTURE_SLOT_CUSTOM do
        local layer = pose[slot]
        layer.weight = leader:IsValidLayer(slot) and leader:GetLayerWeight(slot) or 0
        if layer.weight > 0 then
            pose.hasLayers = true
            layer.name = readSequence(leader, leader:GetLayerSequence(slot))
            layer.cycle, layer.rate = leader:GetLayerCycle(slot), leader:GetLayerPlaybackRate(slot)
        end
    end

    if pose.active then
        pose.dance = leader:GetNWString("A_ActMod.TmpDir", "")
        if pose.dance == "" then pose.dance = leader:GetNWString("A_ActMod.Dir", "") end
        pose.hasProps = false
        for slot = 1, 4 do
            if readProp(pose.props[slot], leader, slot) then pose.hasProps = true end
        end
    elseif pose.hasProps then
        pose.props, pose.hasProps = {{}, {}, {}, {}}, false
    end
    pose.frame = frame
    return pose
end

local function matchSequence(partner, name)
    if not name or name == "" then return end
    local cached = partner.MirrorSequences[name]
    if cached then return cached end
    local target = partner:LookupSequence(name)
    if target and target >= 0 then
        partner.MirrorSequences[name] = target
        return target
    end
end

function ENT:ResetMirror()
    self:ClearActModProps()
    for slot in pairs(self.LastLayerSequences or {}) do
        if self:IsValidLayer(slot) then self:SetLayerWeight(slot, 0) end
    end
    self.LastLayerSequences = {}
    self.MirrorSequences = {}
    self.AMPSoloClip = nil
    self.PropBones = nil
    self.MirrorLeader = nil
    self.LastMirrorModel = self:GetModel()
    self.IdleSequence = self:LookupSequence("idle_all_01")
    if self.IdleSequence < 0 then self.IdleSequence = 0 end
    self:SetSequence(self.IdleSequence)
    self:SetCycle(0)
    self:SetPlaybackRate(0)
end

function ENT:MirrorLeaderAnimation(leader, pose, rendering)
    pose = pose or leaderPose(leader)
    local target = matchSequence(self, pose.name)
    local sequence = target or self.IdleSequence
    if self:GetSequence() ~= sequence then self:SetSequence(sequence) end
    self:SetCycle(target and pose.cycle or 0)
    -- A render-sampled cycle must not also advance during engine simulation.
    self:SetPlaybackRate(target and not (rendering and pose.clock) and pose.rate or 0)

    -- An empty frame still needs to clear gestures from the previous one.
    if pose.hasLayers == false and not next(self.LastLayerSequences) then return target ~= nil end
    -- Only read active player gesture slots. Sequence IDs differ between models.
    for slot = GESTURE_SLOT_ATTACK_AND_RELOAD, GESTURE_SLOT_CUSTOM do
        local gesture = pose[slot]
        local layer = gesture.weight > 0 and matchSequence(self, gesture.name)
        if layer and self:IsValidLayer(slot) then
            if self.LastLayerSequences[slot] ~= layer or self:GetLayerSequence(slot) ~= layer then
                self:SetLayerSequence(slot, layer)
                self.LastLayerSequences[slot] = layer
            end
            self:SetLayerCycle(slot, gesture.cycle)
            self:SetLayerWeight(slot, gesture.weight)
            self:SetLayerPlaybackRate(slot, gesture.rate)
        elseif self.LastLayerSequences[slot] then
            if self:IsValidLayer(slot) then self:SetLayerWeight(slot, 0) end
            self.LastLayerSequences[slot] = nil
        end
    end
    return target ~= nil
end

local function removeProp(partner, slot)
    local copy = partner["AAct_mdl" .. slot]
    if IsValid(copy) then copy:Remove() end
    partner["AAct_mdl" .. slot] = nil
    partner["AAct_Tmdl" .. slot] = nil
end

function ENT:ClearActModProps()
    for slot = 1, 4 do
        if self.FallbackProps then timer.Remove("A_AM.Mdl_" .. slot .. self:EntIndex()) end
        removeProp(self, slot)
    end
    self.FallbackProps = nil
    self.SeenLeaderProps = nil
    self.actmodstr = nil
    self.LastPropDance = nil
    self.LastPropStart = nil
    self.FailedDrawScript = nil
    self.actmod_cl_TmpDtEf = nil
end

-- ActMod already owns the timers, effects and prop state on the player.
-- Mirror the live client models, including late spawns and mid-dance removals.
local function syncProp(partner, state, slot, scripted)
    local key = "AAct_mdl" .. slot
    local source, copy = state.source, partner[key]
    local params, path = state.params, state.path
    if not path then
        if copy then removeProp(partner, slot) end
        return
    end

    if not IsValid(copy) or copy.SourceProp ~= source or copy:GetModel() ~= path then
        removeProp(partner, slot)
        copy = ClientsideModel(path, RENDERGROUP_OTHER)
        if not IsValid(copy) then return end
        copy:SetNoDraw(true)
        copy.SourceProp = source
        partner[key] = copy
    end

    -- Keep mutable script state separate from the leader's tables.
    if not istable(params) then
        if copy.SourceParams ~= false then
            copy.SourceParams = false
            partner["AAct_Tmdl" .. slot] = {TypAtta = -2}
        end
    elseif copy.SourceParams ~= params then
        copy.SourceParams = params
        partner["AAct_Tmdl" .. slot] = table.Copy(params)
    end
    local offsets = partner["AAct_Tmdl" .. slot]
    if istable(params) then offsets.size, offsets.Blend = params.size, params.Blend end
    if not IsValid(source) then return end
    copy.tHide = source.tHide
    -- Even an invisible prop can be the animated skeleton for another prop.
    -- Scripts may also change the partner's copy between frames.
    if scripted or copy.AppearanceRevision ~= state.revision then
        if copy:GetMaterial() ~= state.material then copy:SetMaterial(state.material) end
        if copy:GetSkin() ~= state.skin then copy:SetSkin(state.skin) end
        for group = 0, state.groups - 1 do
            if copy:GetBodygroup(group) ~= state[group] then copy:SetBodygroup(group, state[group]) end
        end
        copy.AppearanceRevision = state.revision
    end
    if copy:GetSequence() ~= state.sequence then copy:SetSequence(state.sequence) end
    copy:SetCycle(state.cycle)
    copy:SetPlaybackRate(state.rate)
end

function ENT:SyncActModProps(leader, pose)
    pose = pose or leaderPose(leader)
    local dance, start, hasProps = pose.dance, pose.start, pose.hasProps
    if self.LastPropDance ~= dance or self.LastPropStart ~= start or (hasProps and self.FallbackProps) then
        self:ClearActModProps()
        self.LastPropDance = dance
        self.LastPropStart = start
        self.FallbackAt = CurTime() + 0.3
    end
    if hasProps then self.SeenLeaderProps = true end
    if self.SeenLeaderProps then
        local scripts = A_AM and A_AM.ActMod and A_AM.ActMod.AdScrptPDraw
        local scripted = scripts and scripts[dance]
        for slot = 1, 4 do
            local state = pose.props[slot]
            if state.path or self['AAct_mdl' .. slot] then syncProp(self, state, slot, scripted) end
        end
        return
    end

    -- Some leaders never create a local model. Ask ActMod for its model
    -- definitions once, without replaying the player's sound/effect scripts.
    -- Never bring back a prop after the player deliberately removed it.
    local act = A_AM and A_AM.ActMod
    if self.FallbackProps and act and act.RepairProps then act:RepairProps(self) end
    if dance == "" or self.FallbackProps or CurTime() < self.FallbackAt
        or not act or not isfunction(act.AA_AddModel) or not isfunction(act.AddCrMdl) then return end
    for slot = 1, 4 do
        if timer.Exists("A_AM.Mdl_" .. slot .. leader:EntIndex()) then return end
    end
    self.FallbackProps = true
    local ok, err = pcall(act.AA_AddModel, act, self, dance, true)
    if not ok then
        ErrorNoHalt("[ActMod+] " .. dance .. " props: " .. tostring(err) .. "\n")
    end
end

local function propNumber(params, key, fallback)
    local value = params[key]
    if isnumber(value) then return value end
    return fallback
end

-- For non-ValveBiped rigs or script-positioned props, transfer the final
-- transform relative to the dancer instead of dropping the prop.
function ENT:RelativePropPose(model)
    local source, leader = model.SourceProp, self.MirrorLeader
    if not IsValid(source) or not IsValid(leader) then return end
    local pos, ang = WorldToLocal(source:GetPos(), source:GetAngles(),
        leader:GetPos(), Angle(0, leader:EyeAngles().y, 0))
    return LocalToWorld(pos, ang, self.DanceRenderPos or self:GetPos(), self:GetRenderAngles() or self:GetAngles())
end

-- ResetMirror clears successful lookups when the partner changes model.
local function propBone(partner, name)
    if not name then return end
    local bones = partner.PropBones
    if not bones then
        bones = {}
        partner.PropBones = bones
    end
    local id = bones[name]
    if id == nil then
        id = partner:LookupBone(name)
        local studio = A_AM and A_AM.ActMod and A_AM.ActMod.Studio
        if not id and studio and studio.Bone then id = studio.Bone(partner,name) end
        if id and id >= 0 then bones[name] = id end
    end
    return id
end

function ENT:DrawActModProp(model, params)
    if not IsValid(model) or not istable(params) then return end

    local attachmentType = propNumber(params, "TypAtta", -1)
    local pos, ang = params.pos, params.ang
    local forwardOffset = propNumber(params, "pos_fo", 0)
    local rightOffset = propNumber(params, "pos_ri", 0)
    local upOffset = propNumber(params, "pos_up", 0)
    local pitch = propNumber(params, "ang_p", 0)
    local yaw = propNumber(params, "ang_y", 0)
    local roll = propNumber(params, "ang_r", 0)
    local renderPos, renderAng

    if attachmentType == -2 then
        -- Chair Time and Indigo Apple drive slot 2 from a hidden prop in slot 1.
        local rig = self.AAct_mdl1
        if IsValid(rig) and rig ~= model then
            local bone = rig:LookupBone("attack")
            local matrix = bone and rig:GetBoneMatrix(bone)
            if matrix then renderPos, renderAng = matrix:GetTranslation(), matrix:GetAngles() end
        end
    elseif attachmentType == 1 then
        local attachmentID = self:LookupAttachment(params["attm"])
        local attachment = attachmentID and attachmentID > 0 and self:GetAttachment(attachmentID)
        if attachment then
            renderPos, renderAng = attachment.Pos, attachment.Ang
            renderPos = renderPos + renderAng:Forward() * forwardOffset + renderAng:Right() * rightOffset + renderAng:Up() * upOffset
            renderAng = renderAng + (ang or Angle())
        end
    elseif attachmentType == 2 then
        local boneID = propBone(self, params.attm)
        if boneID then
            local bonePos, boneAng = self:GetBonePosition(boneID)
            if bonePos and boneAng then
                renderPos, renderAng = LocalToWorld(pos or Vector(), ang or Angle(), bonePos, boneAng)
                renderPos = renderPos + renderAng:Forward() * forwardOffset + renderAng:Right() * rightOffset + renderAng:Up() * upOffset
            end
        end
    elseif attachmentType == 3 or attachmentType == 5 or attachmentType == 0 then
        local boneID
        if attachmentType == 0 then
            boneID = 0
        else
            boneID = propBone(self, params.attm)
        end
        local bonePos, boneAng
        if boneID and attachmentType == 5 then
            local matrix = self:GetBoneMatrix(boneID)
            if matrix then
                bonePos, boneAng = matrix:GetTranslation(), matrix:GetAngles()
            end
        end
        if boneID and not bonePos then bonePos, boneAng = self:GetBonePosition(boneID) end
        if bonePos and boneAng then
            renderAng = Angle(boneAng.p, boneAng.y, boneAng.r)
            renderAng:RotateAroundAxis(renderAng:Forward(), pitch)
            renderAng:RotateAroundAxis(renderAng:Right(), yaw)
            renderAng:RotateAroundAxis(renderAng:Up(), roll)
            local scale = attachmentType == 3 and self:GetModelScale() or 1
            local studio = A_AM and A_AM.ActMod and A_AM.ActMod.Studio
            if studio and studio.Grip and isstring(params.attm) and params.attm:find('Hand',1,true) then
                scale = scale * studio.Grip(self,boneID)
            end
            renderPos = bonePos + renderAng:Forward() * forwardOffset * scale + renderAng:Right() * rightOffset * scale + renderAng:Up() * upOffset * scale
        end
    else
        local base = self:GetRenderAngles() or self:GetAngles()
        local axes = Angle(base.p, base.y, base.r)
        axes:RotateAroundAxis(axes:Forward(), pitch)
        axes:RotateAroundAxis(axes:Right(), yaw)
        axes:RotateAroundAxis(axes:Up(), roll)
        renderAng = base + (ang or Angle())
        renderPos = (self.DanceRenderPos or self:GetPos()) + (pos or Vector()) + axes:Forward() * forwardOffset + axes:Right() * rightOffset + axes:Up() * upOffset
    end

    if not renderPos and self.RelativePropPose then renderPos, renderAng = self:RelativePropPose(model) end
    if not renderPos or not renderAng then return end

    local studio = A_AM and A_AM.ActMod and A_AM.ActMod.Studio
    if studio and studio.Clearance and attachmentType==3 and isstring(params.attm) and params.attm:find('Hand',1,true) then
        renderPos=studio.Clearance(self,renderPos)
    end
    if studio and studio.ReflectProp and self:GetNWBool('AMPMirror',false) then
        renderPos,renderAng = studio.ReflectProp(self,renderPos,renderAng)
    end
    local size = propNumber(params, "size", 1)
    model:SetPos(renderPos)
    model:SetAngles(renderAng)
    model:SetRenderOrigin(renderPos)
    model:SetRenderAngles(renderAng)
    local scale = size * self:GetModelScale()
    if math.abs(model:GetModelScale() - scale) > 0.000001 then model:SetModelScale(scale, 0) end
    model:SetupBones()

    local r, g, b, blend
    if params.SColor then
        r, g, b = render.GetColorModulation()
        render.SetColorModulation(params.SColor[1], params.SColor[2], params.SColor[3])
    end
    if params.Blend then
        blend = render.GetBlend()
        render.SetBlend(params.Blend)
    end
    if not model.tHide then model:DrawModel() end
    if r then render.SetColorModulation(r, g, b) end
    if blend then render.SetBlend(blend) end
    model:SetRenderOrigin()
    model:SetRenderAngles()
end

function ENT:DrawActModProps()
    if self.AAct_mdl1 then self:DrawActModProp(self.AAct_mdl1, self.AAct_Tmdl1) end
    if self.AAct_mdl2 then self:DrawActModProp(self.AAct_mdl2, self.AAct_Tmdl2) end
    if self.AAct_mdl3 then self:DrawActModProp(self.AAct_mdl3, self.AAct_Tmdl3) end
    if self.AAct_mdl4 then self:DrawActModProp(self.AAct_mdl4, self.AAct_Tmdl4) end

    local scripts = A_AM and A_AM.ActMod and A_AM.ActMod.AdScrptPDraw
    local script = scripts and scripts[self.LastPropDance]
    if isfunction(script) and self.FailedDrawScript ~= script then
        local ok, err = pcall(script, self, self:GetCycle(), self.AAct_mdl1, self.AAct_mdl2, self.AAct_mdl3, self.AAct_mdl4)
        if not ok then
            self.FailedDrawScript = script
            ErrorNoHalt("[ActMod+] Dance Partner: " .. tostring(err) .. "\n")
        end
    end
end

function ENT:UpdateDancePose(rendering)
    local studio = A_AM and A_AM.ActMod and A_AM.ActMod.Studio
    local solo = studio and studio.Partner and self:GetNWString('AMPDance','') or nil
    local leader = self:GetDanceLeader()
    if not IsValid(leader) or not leader:IsPlayer() or not leader:Alive() or leader:IsDormant() then
        leader = nil
    end

    if solo and solo ~= '' then leader = nil end
    if self.AMPSolo ~= solo or not self.MirrorSequences or self.MirrorLeader ~= leader or self.LastMirrorModel ~= self:GetModel() then
        self:ResetMirror()
        self.MirrorLeader = leader
        self.AMPSolo = solo
    end
    local pose
    if leader then
        pose = leaderPose(leader)
        self:MirrorLeaderAnimation(leader, pose, rendering)
        if pose.active then
            self:SyncActModProps(leader, pose)
        elseif self.LastPropDance then
            self:ClearActModProps()
        end
    end

    if studio and studio.Partner then studio.Partner(self,leader,pose,rendering) end
end

function ENT:Think()
    -- Draw owns visible poses. A slow cleanup pass must never cap animation FPS.
    if self:IsDormant() then
        if self.LastPropDance then self:ClearActModProps() end
        self.MirrorSequences, self.AMPLastDraw, self.AMPSoloClip = nil, nil, nil
        local studio = A_AM and A_AM.ActMod and A_AM.ActMod.Studio
        if studio and studio.ClearPose and (self.AMPRig or self.AMPFace) then studio.ClearPose(self) end
    elseif not self.AMPLastDraw or RealTime() - self.AMPLastDraw > 0.35 then
        self:UpdateDancePose(false)
    end
    self:SetNextClientThink(CurTime() + 0.2)
    return true
end

function ENT:GetPlayerColor()
    return self:GetNWVector('AMPColor',Vector(1,1,1))
end

function ENT:Draw(flags)
    local studio = A_AM and A_AM.ActMod and A_AM.ActMod.Studio
    if studio and studio.options and studio.options.hideOthers and self:GetNWEntity('AMPOwner')~=LocalPlayer()
        and self:GetDanceLeader()~=LocalPlayer() then return end
    local frame = FrameNumber()
    local refresh = self.AMPDrawFrame ~= frame
    if refresh then
        self.AMPDrawFrame = frame
        self.AMPLastDraw = RealTime()
        self:UpdateDancePose(true)
    end
    -- Eliminate the interpolation delay between the predicted player and a
    -- server entity in exact mode. The server still owns the collision box.
    if self:GetExactActive() and IsValid(self.MirrorLeader) then
        local pos = self:FormationPosition(self.MirrorLeader)
        self.DanceRenderPos = pos
        self:SetRenderOrigin(pos)
    end
    if refresh or self.DanceRenderPos then self:InvalidateBoneCache() end
    if studio and studio.DrawPartner then
        studio.DrawPartner(self,flags)
    else
        self:DrawModel(flags)
    end
    if self.LastPropDance then self:DrawActModProps() end
    if self.DanceRenderPos then
        self:SetRenderOrigin()
        self.DanceRenderPos = nil
    end
end

function ENT:OnRemove()
    local studio = A_AM and A_AM.ActMod and A_AM.ActMod.Studio
    if studio and studio.ClearPose then studio.ClearPose(self) end
    self:ClearActModProps()
end
