include("shared.lua")

local LAST_GESTURE_LAYER = 14

local function actModAvailable()
    return A_AM and A_AM.ActMod and isfunction(A_AM.ActMod.AA_AddModel)
end

local function sequenceName(ent, sequence)
    if not sequence or sequence < 0 then return nil end

    local name = ent:GetSequenceName(sequence)
    if not name or name == "" then return nil end
    return name
end

-- ActMod uses the player's model animation system. Mirroring both the main
-- sequence and gesture layers lets this work with full-body dances as well as
-- packs that use animation overlays, without calling private ActMod code.
function ENT:MirrorLeaderAnimation(leader)
    if self.LastMirrorModel ~= self:GetModel() then
        self.LastMirrorModel = self:GetModel()
        self.LastMainSequence = nil
        self.LastLayerSequences = {}
    end

    local sourceSequence = leader:GetSequence()
    local name = sequenceName(leader, sourceSequence)

    if name then
        local targetSequence = self:LookupSequence(name)
        if targetSequence and targetSequence >= 0 then
            if self.LastMainSequence ~= targetSequence then
                self:SetSequence(targetSequence)
                self.LastMainSequence = targetSequence
            end

            self:SetCycle(leader:GetCycle())
            self:SetPlaybackRate(leader:GetPlaybackRate())
        end
    end

    for layer = 0, LAST_GESTURE_LAYER do
        local sourceLayer = leader:GetLayerSequence(layer)
        local layerName = sequenceName(leader, sourceLayer)

        if layerName then
            local targetLayer = self:LookupSequence(layerName)
            if targetLayer and targetLayer >= 0 then
                if self.LastLayerSequences == nil then self.LastLayerSequences = {} end
                if self.LastLayerSequences[layer] ~= targetLayer then
                    self:SetLayerSequence(layer, targetLayer)
                    self.LastLayerSequences[layer] = targetLayer
                end

                self:SetLayerCycle(layer, leader:GetLayerCycle(layer))
                self:SetLayerWeight(layer, leader:GetLayerWeight(layer))
                self:SetLayerPlaybackRate(layer, leader:GetLayerPlaybackRate(layer))
            end
        elseif self.LastLayerSequences and self.LastLayerSequences[layer] then
            -- Do not leave an old gesture frozen on the partner after it ends.
            self:SetLayerWeight(layer, 0)
            self.LastLayerSequences[layer] = nil
        end
    end
end

-- ActMod creates held/stage props as clientside models on Player entities, then
-- draws them from PostPlayerDraw. A scripted entity never enters that hook, so
-- we create equivalent models for the partner and render them here instead.
function ENT:ClearActModProps()
    local hasProps = self.LastPropDance ~= nil
    if not hasProps then
        for index = 1, 4 do
            if IsValid(self["AAct_mdl" .. index]) then
                hasProps = true
                break
            end
        end
    end
    if not hasProps then return end

    if actModAvailable() and isfunction(A_AM.ActMod.RemoveCrMdl) then
        A_AM.ActMod:RemoveCrMdl(self, "*")
    else
        for index = 1, 4 do
            local field = "AAct_mdl" .. index
            if IsValid(self[field]) then self[field]:Remove() end
            self[field] = nil
            self["AAct_Tmdl" .. index] = nil
        end
    end

    if actModAvailable() and isfunction(A_AM.ActMod.AA_RemoveAdd) then
        A_AM.ActMod:AA_RemoveAdd(self, true)
    end

    self.LastPropDance = ""
end

function ENT:SyncActModProps(leader)
    local dance = ""
    if leader:GetNWBool("A_AM.ActMod.IsAct", false) then
        dance = leader:GetNWString("A_ActMod.TmpDir", "")
        if dance == "" then dance = leader:GetNWString("A_ActMod.Dir", "") end
    end

    if dance == self.LastPropDance then return end

    self:ClearActModProps()
    self.LastPropDance = dance
    if dance == "" or not actModAvailable() then return end

    -- AA_AddModel is ActMod's own prop factory. It supports non-player
    -- entities, but ActMod does not normally call it for scripted entities.
    local ok = pcall(A_AM.ActMod.AA_AddModel, A_AM.ActMod, self, dance)
    if not ok then self.LastPropDance = "" end
end

local function propNumber(params, key, fallback)
    local value = params[key]
    if isnumber(value) then return value end
    return fallback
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

    if attachmentType == 1 then
        local attachmentID = self:LookupAttachment(params["attm"])
        local attachment = attachmentID and self:GetAttachment(attachmentID)
        if not attachment then return end
        renderPos, renderAng = attachment.Pos, attachment.Ang
        renderPos = renderPos + renderAng:Forward() * forwardOffset + renderAng:Right() * rightOffset + renderAng:Up() * upOffset
        renderAng = renderAng + ang
    elseif attachmentType == 2 then
        local boneID = self:LookupBone(params["attm"])
        if not boneID then return end
        local bonePos, boneAng = self:GetBonePosition(boneID)
        renderPos, renderAng = LocalToWorld(pos, ang, bonePos or self:GetPos(), boneAng or self:GetAngles())
        renderPos = renderPos + renderAng:Forward() * forwardOffset + renderAng:Right() * rightOffset + renderAng:Up() * upOffset
    elseif attachmentType == 3 or attachmentType == 5 or attachmentType == 0 then
        local boneID
        if attachmentType == 0 then
            boneID = 0
        else
            boneID = self:LookupBone(params["attm"])
        end
        if boneID == nil then return end

        local bonePos, boneAng
        if attachmentType == 5 then
            local matrix = self:GetBoneMatrix(boneID)
            if matrix then
                bonePos, boneAng = matrix:GetTranslation(), matrix:GetAngles()
            end
        end
        if not bonePos then bonePos, boneAng = self:GetBonePosition(boneID) end
        if not bonePos or not boneAng then return end

        renderAng = Angle(boneAng.p, boneAng.y, boneAng.r)
        renderAng:RotateAroundAxis(renderAng:Forward(), pitch)
        renderAng:RotateAroundAxis(renderAng:Right(), yaw)
        renderAng:RotateAroundAxis(renderAng:Up(), roll)
        local scale = attachmentType == 3 and self:GetModelScale() or 1
        renderPos = bonePos + renderAng:Forward() * forwardOffset * scale + renderAng:Right() * rightOffset * scale + renderAng:Up() * upOffset * scale
    else
        renderAng = self:GetRenderAngles() + ang
        renderAng:RotateAroundAxis(renderAng:Forward(), pitch)
        renderAng:RotateAroundAxis(renderAng:Right(), yaw)
        renderAng:RotateAroundAxis(renderAng:Up(), roll)
        renderPos = self:GetPos() + pos + renderAng:Forward() * forwardOffset + renderAng:Right() * rightOffset + renderAng:Up() * upOffset
    end

    if not renderPos or not renderAng then return end

    local size = propNumber(params, "size", 1)
    model:SetPos(renderPos)
    model:SetAngles(renderAng)
    model:SetRenderOrigin(renderPos)
    model:SetRenderAngles(renderAng)
    model:SetModelScale(size * self:GetModelScale(), 0)
    model:SetupBones()

    if params["SColor"] then render.SetColorModulation(params["SColor"][1], params["SColor"][2], params["SColor"][3]) end
    if params["Blend"] then render.SetBlend(params["Blend"]) end
    if not model.tHide then model:DrawModel() end
    if params["SColor"] then render.SetColorModulation(1, 1, 1) end
    if params["Blend"] then render.SetBlend(1) end
    model:SetRenderOrigin()
    model:SetRenderAngles()
end

function ENT:DrawActModProps()
    for index = 1, 4 do
        self:DrawActModProp(self["AAct_mdl" .. index], self["AAct_Tmdl" .. index])
    end

    -- A few ActMod dances animate their props beyond simple bone attachment.
    -- Those optional scripts are called defensively so one custom pack cannot
    -- prevent the base character or other props from rendering.
    if self.LastPropDance and actModAvailable() and istable(A_AM.ActMod.AdScrptPDraw) then
        local script = A_AM.ActMod.AdScrptPDraw[self.LastPropDance]
        if isfunction(script) then
            pcall(script, self, self:GetCycle(), self.AAct_mdl1, self.AAct_mdl2, self.AAct_mdl3, self.AAct_mdl4)
        end
    end
end

function ENT:Think()
    local leader = self:GetDanceLeader()
    if IsValid(leader) then
        self:MirrorLeaderAnimation(leader)
        self:SyncActModProps(leader)
    else
        if self.LastPropDance and self.LastPropDance ~= "" then self:ClearActModProps() end
        self.LastMainSequence = nil
        self.LastLayerSequences = nil
        self.LastMirrorModel = nil
    end

    self:SetNextClientThink(CurTime())
    return true
end

function ENT:Draw()
    self:DrawModel()
    self:DrawActModProps()
end

function ENT:OnRemove()
    self:ClearActModProps()
end
