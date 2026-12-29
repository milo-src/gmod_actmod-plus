include("shared.lua")

local function matchSequence(partner, leader, sequence)
    if not sequence or sequence < 0 then return end
    local name = leader:GetSequenceName(sequence)
    if not name or name == "" then return end

    local target = partner:LookupSequence(name)
    if target and target >= 0 then return target end
end

function ENT:ResetMirror()
    self:ClearActModProps()
    for slot in pairs(self.LastLayerSequences or {}) do
        if self:IsValidLayer(slot) then self:SetLayerWeight(slot, 0) end
    end
    self.LastLayerSequences = {}
    self.MirrorLeader = nil
    self.LastMirrorModel = self:GetModel()
    self.IdleSequence = self:LookupSequence("idle_all_01")
    if self.IdleSequence < 0 then self.IdleSequence = 0 end
    self:SetSequence(self.IdleSequence)
    self:SetCycle(0)
    self:SetPlaybackRate(0)
end

function ENT:MirrorLeaderAnimation(leader)
    local target = matchSequence(self, leader, leader:GetSequence())
    local sequence = target or self.IdleSequence
    if self:GetSequence() ~= sequence then self:SetSequence(sequence) end
    self:SetCycle(target and leader:GetCycle() or 0)
    self:SetPlaybackRate(target and leader:GetPlaybackRate() or 0)

    -- Only read active player gesture slots. Sequence IDs differ between models.
    for slot = GESTURE_SLOT_ATTACK_AND_RELOAD, GESTURE_SLOT_CUSTOM do
        local weight = leader:IsValidLayer(slot) and leader:GetLayerWeight(slot) or 0
        local layer = weight > 0 and matchSequence(self, leader, leader:GetLayerSequence(slot))
        if layer and self:IsValidLayer(slot) then
            if self.LastLayerSequences[slot] ~= layer or self:GetLayerSequence(slot) ~= layer then
                self:SetLayerSequence(slot, layer)
                self.LastLayerSequences[slot] = layer
            end
            self:SetLayerCycle(slot, leader:GetLayerCycle(slot))
            self:SetLayerWeight(slot, weight)
            self:SetLayerPlaybackRate(slot, leader:GetLayerPlaybackRate(slot))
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
local function syncProp(partner, leader, slot)
    local key = "AAct_mdl" .. slot
    local source, copy = leader[key], partner[key]
    local params = leader["AAct_Tmdl" .. slot]
    local path = IsValid(source) and source:GetModel() or (istable(params) and params.mdl)
    if not path then
        if copy then removeProp(partner, slot) end
        return
    end

    if not IsValid(copy) or copy.SourceProp ~= source or copy:GetModel() ~= path then
        removeProp(partner, slot)
        copy = ClientsideModel(path, RENDERGROUP_BOTH)
        if not IsValid(copy) then return end
        copy:SetNoDraw(true)
        copy.SourceProp = source
        partner[key] = copy
    end

    -- Keep mutable script state separate from the leader's tables.
    if not istable(params) then
        copy.SourceParams = nil
        partner["AAct_Tmdl" .. slot] = {TypAtta = -2}
    elseif copy.SourceParams ~= params then
        copy.SourceParams = params
        partner["AAct_Tmdl" .. slot] = table.Copy(params)
    end
    local offsets = partner["AAct_Tmdl" .. slot]
    if istable(params) then offsets.size, offsets.Blend = params.size, params.Blend end
    if not IsValid(source) then return end
    copy.tHide = source.tHide
    -- Even an invisible prop can be the animated skeleton for another prop.
    if copy:GetMaterial() ~= source:GetMaterial() then copy:SetMaterial(source:GetMaterial()) end
    if copy:GetSkin() ~= source:GetSkin() then copy:SetSkin(source:GetSkin()) end
    for group = 0, source:GetNumBodyGroups() - 1 do
        local value = source:GetBodygroup(group)
        if copy:GetBodygroup(group) ~= value then copy:SetBodygroup(group, value) end
    end
    if copy:GetSequence() ~= source:GetSequence() then copy:SetSequence(source:GetSequence()) end
    copy:SetCycle(source:GetCycle())
    copy:SetPlaybackRate(source:GetPlaybackRate())
end

function ENT:SyncActModProps(leader)
    local dance = leader:GetNWString("A_ActMod.TmpDir", "")
    if dance == "" then dance = leader:GetNWString("A_ActMod.Dir", "") end
    local start = leader:GetNWString("A_ActMod.OneStart1", "")
    local hasProps = false
    for slot = 1, 4 do
        if IsValid(leader["AAct_mdl" .. slot]) or istable(leader["AAct_Tmdl" .. slot]) then
            hasProps = true
            break
        end
    end
    if self.LastPropDance ~= dance or self.LastPropStart ~= start or (hasProps and self.FallbackProps) then
        self:ClearActModProps()
        self.LastPropDance = dance
        self.LastPropStart = start
        self.FallbackAt = CurTime() + 0.3
    end
    if hasProps then self.SeenLeaderProps = true end
    if self.SeenLeaderProps then
        for slot = 1, 4 do syncProp(self, leader, slot) end
        return
    end

    -- Some leaders never create a local model. Ask ActMod for its model
    -- definitions once, without replaying the player's sound/effect scripts.
    -- Never bring back a prop after the player deliberately removed it.
    local act = A_AM and A_AM.ActMod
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

function ENT:DrawActModProp(model, params)
    if not IsValid(model) or not istable(params) then return end

    local attachmentType = propNumber(params, "TypAtta", -1)
    local pos = params["pos"] or Vector()
    local ang = params["ang"] or Angle()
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
            renderAng = renderAng + ang
        end
    elseif attachmentType == 2 then
        local boneID = self:LookupBone(params["attm"])
        if boneID then
            local bonePos, boneAng = self:GetBonePosition(boneID)
            if bonePos and boneAng then
                renderPos, renderAng = LocalToWorld(pos, ang, bonePos, boneAng)
                renderPos = renderPos + renderAng:Forward() * forwardOffset + renderAng:Right() * rightOffset + renderAng:Up() * upOffset
            end
        end
    elseif attachmentType == 3 or attachmentType == 5 or attachmentType == 0 then
        local boneID
        if attachmentType == 0 then
            boneID = 0
        else
            boneID = self:LookupBone(params["attm"])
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
            renderPos = bonePos + renderAng:Forward() * forwardOffset * scale + renderAng:Right() * rightOffset * scale + renderAng:Up() * upOffset * scale
        end
    else
        local base = self:GetRenderAngles() or self:GetAngles()
        local axes = Angle(base.p, base.y, base.r)
        axes:RotateAroundAxis(axes:Forward(), pitch)
        axes:RotateAroundAxis(axes:Right(), yaw)
        axes:RotateAroundAxis(axes:Up(), roll)
        renderAng = base + ang
        renderPos = (self.DanceRenderPos or self:GetPos()) + pos + axes:Forward() * forwardOffset + axes:Right() * rightOffset + axes:Up() * upOffset
    end

    if not renderPos then renderPos, renderAng = self:RelativePropPose(model) end
    if not renderPos or not renderAng then return end

    local size = propNumber(params, "size", 1)
    model:SetPos(renderPos)
    model:SetAngles(renderAng)
    model:SetRenderOrigin(renderPos)
    model:SetRenderAngles(renderAng)
    model:SetModelScale(size * self:GetModelScale(), 0)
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
    for index = 1, 4 do
        self:DrawActModProp(self["AAct_mdl" .. index], self["AAct_Tmdl" .. index])
    end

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

function ENT:Think()
    local leader = self:GetDanceLeader()
    if not IsValid(leader) or not leader:IsPlayer() or not leader:Alive() or leader:IsDormant() then
        leader = nil
    end

    if self.MirrorLeader ~= leader or self.LastMirrorModel ~= self:GetModel() then
        self:ResetMirror()
        self.MirrorLeader = leader
    end
    if leader then
        self:MirrorLeaderAnimation(leader)
        if leader:GetNWBool("A_AM.ActMod.IsAct", false) then
            self:SyncActModProps(leader)
        elseif self.LastPropDance then
            self:ClearActModProps()
        end
    end

    self:SetNextClientThink(CurTime())
    return true
end

function ENT:Draw(flags)
    -- Eliminate the interpolation delay between the predicted player and a
    -- server entity in exact mode. The server still owns the collision box.
    if self:GetExactActive() and IsValid(self.MirrorLeader) then
        local pos, ang = self:FormationPose(self.MirrorLeader)
        self.DanceRenderPos = pos
        self:SetRenderOrigin(pos)
        self:SetRenderAngles(ang)
        self:InvalidateBoneCache()
    end
    self:DrawModel(flags)
    if self.LastPropDance then self:DrawActModProps() end
    if self.DanceRenderPos then
        self:SetRenderOrigin()
        self:SetRenderAngles()
        self.DanceRenderPos = nil
    end
end

function ENT:OnRemove()
    self:ClearActModProps()
end
