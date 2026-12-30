AddCSLuaFile("shared.lua")
AddCSLuaFile("cl_init.lua")
include("shared.lua")
include("sv_follow.lua")

function ENT:Initialize()
    self:SetModel(DancePartner.DefaultModel)

    self:PhysicsInit(SOLID_VPHYSICS)
    self:SetMoveType(MOVETYPE_VPHYSICS)
    self:SetSolid(SOLID_BBOX)
    self:SetUseType(SIMPLE_USE)
    self:SetCollisionGroup(COLLISION_GROUP_WEAPON)

    local phys = self:GetPhysicsObject()
    if IsValid(phys) then
        phys:EnableMotion(false)
        phys:Wake()
    end
end

-- Player gesture slots are reserved by the engine. A base_anim needs its own
-- overlays before the client can copy a gesture into the corresponding slot.
function ENT:PrepareGestureLayers()
    if self:GetSequenceCount() == 0 then return end
    local idle = self:LookupSequence("idle_all_01")
    if idle < 0 then idle = 0 end
    for slot = GESTURE_SLOT_ATTACK_AND_RELOAD, GESTURE_SLOT_CUSTOM do
        if not self:IsValidLayer(slot) then
            local layer = self:AddLayeredSequence(idle, slot)
            if not layer or layer < 0 then break end
            self:SetLayerPlaybackRate(layer, 0)
            self:SetLayerWeight(layer, 0)
        end
    end
end

-- Called by the toolgun. Keeping all validation on the server prevents clients
-- from forcing arbitrary invalid models onto entities owned by other players.
function ENT:ApplySettings(ply, model, yaw, follow, navigation, party)
    if not IsValid(ply) then return false, "invalid player" end

    model = string.Trim(model or "")
    yaw = math.NormalizeAngle(tonumber(yaw) or 0)

    if model == "" then model = DancePartner.DefaultModel end

    if not util.IsValidModel(model) then
        return false, "invalid model"
    end

    -- The normal sandbox tool restriction: non-admins may only edit their own
    -- partner, while admins can prepare stage characters for everyone.
    local owner = self:GetCreator()
    if IsValid(owner) and owner ~= ply and not ply:IsAdmin() then
        return false, "not owner"
    end

    self:SetNWEntity("AMPOwner",owner)
    self:SetModel(model)
    self:SetAngles(Angle(0, yaw, 0))
    -- Party steering is server-only. Clients receive the normal navigated pose.
    self.AMPRoute, self.AMPLayout = nil,nil
    self.PartyMode = party == true
    self:SetFollowDance(self.PartyMode or follow == true)
    self:SetUseNavigation(self.PartyMode or navigation == true)
    self:UpdateFollowing()
    if IsValid(self:GetDanceLeader()) then self:PrepareGestureLayers() end

    return true
end

function ENT:Use(activator)
    if not IsValid(activator) or not activator:IsPlayer() then return end
    if (self.NextUse or 0) > CurTime() then return end
    self.NextUse = CurTime() + 0.35

    -- Shift is +speed. Keep +walk working for existing binds.
    local unlink = activator:KeyDown(IN_SPEED) or activator:KeyDown(IN_WALK)
    local count = 0
    for _, partner in ipairs(ents.FindByClass(DancePartner.EntityClass)) do
        if IsValid(partner) then
            local leader = partner:GetDanceLeader()
            -- Do not take over another player's active troupe.
            if leader == activator or (not partner.AMPSolo and not unlink and not IsValid(leader)) then
                if not unlink then partner:PrepareGestureLayers() end
                partner:SetDanceLeader(unlink and NULL or activator)
                count = count + 1
            end
        end
    end

    if unlink then
        activator:ChatPrint("Dance Partner: отключено персонажей - " .. count .. ".")
    else
        activator:ChatPrint("Dance Partner: с вами синхронизировано персонажей - " .. count .. ". Используйте танец ActMod.")
    end
end
