TOOL.Category = "ActMod+"
TOOL.Name = "Dance Partner"
TOOL.Command = nil
TOOL.ConfigName = ""

TOOL.ClientConVar = {
    model = "models/player/kleiner.mdl",
    yaw = "0",
    follow = "0",
    navigation = "0",
    party = "0"
}

if CLIENT then
    language.Add("tool.dance_partner.name", "Dance Partner")
    language.Add("tool.dance_partner.desc", "Создаёт и настраивает партнёра для синхронного танца")
    language.Add("tool.dance_partner.0", "ЛКМ: создать или настроить персонажа. E: подключить свободных. Shift+E: отключить своих.")
end

local function toolValues(tool)
    return tool:GetClientInfo("model"), tool:GetClientNumber("yaw", 0),
        tool:GetClientNumber("follow", 0) ~= 0, tool:GetClientNumber("navigation", 0) ~= 0,
        tool:GetClientNumber("party", 0) ~= 0
end

function TOOL:LeftClick(trace)
    if CLIENT then return true end
    if not trace.Hit then return false end

    local ply = self:GetOwner()
    local model, yaw, follow, navigation, party = toolValues(self)
    local ent = trace.Entity

    if IsValid(ent) and ent:GetClass() == DancePartner.EntityClass then
        local ok, reason = ent:ApplySettings(ply, model, yaw, follow, navigation, party)
        if not ok then ply:ChatPrint("Dance Partner: нельзя изменить персонажа (" .. reason .. ").") end
        return ok
    end

    if not util.IsValidModel(model) then
        ply:ChatPrint("Dance Partner: неверный путь к модели.")
        return false
    end

    local partner = ents.Create(DancePartner.EntityClass)
    if not IsValid(partner) then return false end

    partner:SetPos(trace.HitPos + trace.HitNormal * 2)
    partner:SetAngles(Angle(0, math.NormalizeAngle(yaw), 0))
    partner:SetCreator(ply)
    partner:Spawn()
    partner:Activate()

    local ok, reason = partner:ApplySettings(ply, model, yaw, follow, navigation, party)
    if not ok then
        partner:Remove()
        ply:ChatPrint("Dance Partner: не удалось создать персонажа (" .. reason .. ").")
        return false
    end

    undo.Create("Dance Partner")
        undo.AddEntity(partner)
        undo.SetPlayer(ply)
    undo.Finish()

    ply:AddCleanup("dance_partner", partner)
    return true
end

function TOOL.BuildCPanel(panel)
    panel:Button('Открыть ActMod+', 'actmod_studio')
    panel:Button('Добавить точку маршрута под прицелом', 'actmod_route_point')
    panel:Help("Создайте персонажа ЛКМ. По умолчанию это лысый Кляйнер. Введите путь к любой установленной player model и направление.")
    panel:TextEntry("Путь к модели", "dance_partner_model")
    panel:NumSlider("Поворот (yaw)", "dance_partner_yaw", -180, 180, 0)
    panel:CheckBox("Следовать за мной во время танца", "dance_partner_follow")
    panel:CheckBox("Использовать навигацию", "dance_partner_navigation")
    panel:CheckBox("Вечеринка - танцевать вразнобой", "dance_partner_party")
    panel:Help("Вечеринка заменяет следование и всегда использует навигацию. Партнёры сами выбирают направление и остаются рядом друг с другом на месте начала танца.")
    panel:Help("Без вечеринки и следования партнёр танцует на месте. При следовании с навигацией партнёры идут цепочкой. Без навигации они повторяют перемещения, сохраняя расстановку и проходя сквозь препятствия.")
    panel:Help("ЛКМ по существующему партнёру применяет настройки. Для точного повтора расставьте партнёров за собой перед началом танца.")
    panel:Help("Нажмите E на любом партнёре, чтобы подключить всех свободных, затем запустите танец ActMod. Shift+E отключает ваших партнёров.")
end
