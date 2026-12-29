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
end
