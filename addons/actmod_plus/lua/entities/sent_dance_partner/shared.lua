ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "Dance Partner"
ENT.Author = "Dance Partner"
ENT.Category = "Dance Partner"
ENT.Spawnable = true
ENT.AdminOnly = false
-- base_anim also calls Draw during the translucent pass with RENDERGROUP_BOTH.
ENT.RenderGroup = RENDERGROUP_OPAQUE

function ENT:SetupDataTables()
    self:NetworkVar("Entity", 0, "DanceLeader")
    self:NetworkVar("Bool", 0, "FollowDance")
    self:NetworkVar("Bool", 1, "UseNavigation")
    self:NetworkVar("Bool", 2, "ExactActive")
    self:NetworkVar("Vector", 0, "FormationOffset")
    self:NetworkVar("Float", 0, "FormationYaw")
end

function ENT:FormationPosition(leader, origin)
    -- A world-space offset gives every dancer the same translation even
    -- when the leader turns in place far away from the back row.
    return (origin or leader:GetPos()) + self:GetFormationOffset()
end
