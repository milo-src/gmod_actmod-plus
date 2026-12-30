if not A_AM or not A_AM.ActMod or not A_AM.ActMod.SetChfg then return end
local mod = A_AM.ActMod
local S, clock = mod.Studio, mod.DanceClock
local H = S.handlers
local function message(p, text)
    if IsValid(p) then p:ChatPrint('[ActMod+] ' .. text) end
end
function S.Allowed(p, id)
    if GetConVarNumber('actmod_sv_enabled') == 0 or not S.ID(id) or not mod.GTabActO or not mod.GTabActO[id] or not p:Alive() or p:GetObserverMode() ~= 0 then return false end
    if mod:IsDanceBlacklisted(id) or mod:IsDanceBlacklisted(id .. '.png') then return false end
    return true
end

local function play(p, id)
    if not S.Allowed(p, id) then return message(p, 'Танец недоступен') end
    mod:AAStart(p, id)
end
H.stop = function(_, p)
    mod:A_ActMod_OffActing(p)
end

-- Editing the playhead takes over the current clip until reset, stop or a new dance.
-- This prevents an old repeat timer from changing the pose during a pause.
local function control(p, d)
    local state = p.ActModClock
    if not state or not p:A_ActMod_GetIsAct() then return end
    if d.mode == 'reset' then
        local id = p:GetNWString('A_ActMod.TmpDir', '')
        if S.Allowed(p, id) then play(p, id) end
        return
    end
    if not p.AMPManual then
        p.AMPManual = true
        p.ActModClockLeader = nil
        for _, prefix in ipairs({'AA_RLoop', 'AA_TEnd', 'AA_TReA', 'AA_TMov', 'AA_TSTr', 'ActModAnimLSW_|', 'ActModAnimSSW_|'}) do
            timer.Remove(prefix .. p:EntIndex())
        end
        p:SetNWInt('A_AM.ActTime', -2)
    end
    local phase = clock.Phase(state, CurTime())
    local rate = state.rate
    if d.mode == 'pause' then rate = 0
    elseif d.mode == 'step' then
        local info = p:GetSequenceInfo(state.seq)
        local frames = info and tonumber(info.lastframe)
        phase = phase + 1 / (frames and frames > 0 and frames or 30 * state.duration)
        rate = 0
    elseif d.mode == 'seek' then phase = S.Number(d.value, 0, state.duration) / state.duration
    elseif d.mode == 'speed' then rate = S.Number(d.value, 0.1, 3, 1)
    end
    phase = math.Clamp(phase, 0, 0.999999)
    p:SetNWInt('A_AM.ActRate', rate)
    p:SetPlaybackRate(rate)
    p:SetCycle(phase)
    clock.Seek(p, phase)
    clock.Track(p, state.name, state.seq, rate)
end
H.control = function(d, p)
    if not ({pause=true, step=true, seek=true, speed=true, reset=true})[d.mode] then return end
    if not game.SinglePlayer() or (p.AMPControl or 0) > CurTime() then return end
    if d.mode == 'speed' and (not isnumber(d.value) or d.value < 0.1 or d.value > 3) then return end
    p.AMPControl = CurTime() + (d.mode == 'reset' and 1 or 0.06)
    control(p, d)
end
hook.Add('ActMod_RunStopAct', 'AMP.ManualStop', function(p) p.AMPManual = nil end)
hook.Add('ActMod_sv_StartAniAct', 'AMP.ManualStart', function(p) p.AMPManual = nil end)


-- Keep only a short-lived timeline for reconnects on this map.
local recent = {}
function S.Disconnecting(p)
    local state = p.ActModClock
    if not state or state.manual or p:IsBot() or not p:Alive() or not (state.loop or state.period>0) then return end
    local id = state.token:match('^([^|]+)')
    local uid=p:SteamID64()
    if not uid or uid=='0' or not S.ID(id) or mod.GTabActCoop and mod.GTabActCoop[id] then return end
    local saved={id=id,state=state,expires=CurTime()+45}
    recent[uid]=saved
    timer.Simple(46,function() if recent[uid]==saved then recent[uid]=nil end end)
end
hook.Add('PlayerSpawn','AMP.Reconnect',function(p)
    local uid=p:SteamID64()
    local saved=recent[uid]
    if not saved then return end
    recent[uid]=nil
    timer.Simple(1,function()
        if not IsValid(p) or p:SteamID64()~=uid or saved.expires<=CurTime() or p:A_ActMod_GetIsAct()
            or p:InVehicle() or not S.Allowed(p,saved.id) or p:LookupSequence(saved.state.name)<0 then return end
        p.AMPResume=saved
        play(p,saved.id)
        timer.Simple(2,function() if IsValid(p) and p.AMPResume==saved then p.AMPResume=nil end end)
    end)
end)
