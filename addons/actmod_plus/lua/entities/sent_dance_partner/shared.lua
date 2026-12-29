ENT.Type = "anim"
ENT.Base = "base_anim"
ENT.PrintName = "Dance Partner"
ENT.Author = "Dance Partner"
ENT.Category = "Dance Partner"
ENT.Spawnable = true
ENT.AdminOnly = false
ENT.RenderGroup = RENDERGROUP_BOTH

function ENT:SetupDataTables()
    self:NetworkVar("Entity", 0, "DanceLeader")
end
