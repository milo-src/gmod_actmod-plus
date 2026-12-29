-- Dance Partner mirrors a linked player, in place or in motion.
-- ActMod Plus includes the client animations and ActMod in the same addon.

DancePartner = DancePartner or {}
DancePartner.DefaultModel = "models/player/kleiner.mdl"
DancePartner.EntityClass = "sent_dance_partner"

if SERVER then
    AddCSLuaFile("autorun/dance_partner.lua")
end
