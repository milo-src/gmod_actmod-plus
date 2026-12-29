if not A_AM or not A_AM.ActMod or not A_AM.ActMod.SetChfg then return end
local mod = A_AM.ActMod
local S = mod.Studio
local sources, tracks, failed = {}, {}, {}
local nextMix = 0
function S.VolumeKey(p)
    return 'p' .. (p:IsBot() and p:Nick() or p:SteamID64())
end
function S.Gain(p)
    return S.Number(S.options.volume[S.VolumeKey(p)],0,100,100)/100
end
function S.StopMusic(p,slot)
    if p and (slot == '1' or slot == '*') then sources[p] = nil end
end

-- Only the original primary music slot is seekable. Leave script sounds,
-- secondary effects, previews and multi-part intros on ActMod's own mixer.
function S.Music(p,path,slot,level,enabled,loop,fallback)
    if not p:IsPlayer() or slot ~= '1' or not isstring(path) or not path:lower():match('^actmod/[%w%._/ %-]+%.mp3$')
        or failed[path:lower()] or S.options.native or not p:A_ActMod_GetIsAct() then return end
    path = path:lower()
    local id = S.Dance(p)
    local def = mod.HaseTablSounds and mod.HaseTablSounds[id]
    if not def or def[2] or def[3] or def.ts then return end
    if enabled ~= '1' and enabled ~= '1f' and not ((enabled == '0' or enabled == '0f') and (p:A_ActModSound() or p:IsBot())) then return end
    local token = p:GetNWString('A_ActMod.OneStart1','')
    local state = p.ActModClock
    local start = tonumber(token:match('^[^|]+|([^|]+)'))
    local epoch = state and state.music or start
    if not epoch then return end
    nextMix = 0
    sources[p] = {p=p, path=path, token=token, level=level, epoch=epoch, start=start, fallback=fallback,
        loop=loop == '0' or p.ALoopSOund or (mod.GTabActO[id] or {}).NoStop ~= nil or p:A_ActModLoop() == 1}
    return true
end
local function dispose(path,item)
    tracks[path] = nil
    if IsValid(item.channel) then item.channel:Stop() end
end
local function open(path)
    local item = {}
    tracks[path] = item
    sound.PlayFile('sound/' .. path,'noblock noplay',function(ch)
        if tracks[path] ~= item then
            if IsValid(ch) then ch:Stop() end
            return
        end
        if not IsValid(ch) or ch:GetLength() <= 0 then
            if IsValid(ch) then ch:Stop() end
            tracks[path],failed[path] = nil,true
            for p,source in pairs(sources) do
                if source.path == path then
                    sources[p] = nil
                    if IsValid(p) and p:GetNWString('A_ActMod.OneStart1','') == source.token then source.fallback() end
                end
            end
            return
        end
        item.channel, item.length = ch, ch:GetLength()
        nextMix = 0
    end)
end

local function playback(item, source, listener, now)
    local start = source.start
    source.start = nil -- Reopening after mute must resume the current beat.
    local state = source.p.ActModClock
    local epoch = state and state.music or source.epoch
    if state and state.manual then
        item.intro = nil
        item.epoch = epoch
        return mod.DanceClock.Phase(state,now)*state.duration, state.rate
    end

    local elapsed = now - epoch
    if item.epoch ~= epoch then
        item.epoch, item.intro = epoch, nil
        -- A shared clock predates our own start token. Never rewind it, or
        -- a track heard for the first time after entering audible range.
        if source.p == listener and start and math.abs(epoch - start) < 0.001
            and elapsed >= 0 and elapsed <= 1.5 then
            item.intro = now
            item.rate = 1 + math.min(elapsed / 10, 0.02)
        end
    end
    -- Keep the drift check on the same timeline as the channel while the
    -- intro catches up. A one-off seek to zero would skip on the next mix.
    if item.intro then
        local pos = (now - item.intro) * item.rate
        if pos < elapsed then return pos, item.rate end
        item.intro = nil
    end
    return elapsed, 1
end
hook.Add('Think','AMP.Music',function()
    if not next(sources) and not next(tracks) then return end
    local now = CurTime()
    if now < nextMix then return end
    nextMix = now + 0.075
    local listener = LocalPlayer()
    if not IsValid(listener) then return end
    local best = {}
    local enabled = GetConVarNumber('actmod_sv_enabled_addso') > 0
    local otherCap, listenerPos, timeScale
    for p, source in pairs(sources) do
        if not IsValid(p) or not p:A_ActMod_GetIsAct() or p:GetNWString('A_ActMod.OneStart1','') ~= source.token then
            sources[p] = nil
        elseif enabled and not p:IsDormant() then
            local cap, attenuation
            if listener == p then
                cap, attenuation = GetConVarNumber('actmod_cl_soundlevel'), 1
            else
                otherCap = otherCap or math.min(GetConVarNumber('actmod_cl_soundlevelother'),GetConVarNumber('actmod_sv_soundlevel'))
                listenerPos = listenerPos or listener:GetPos()
                cap, attenuation = otherCap, math.Clamp(1 - p:GetPos():Distance(listenerPos)/1100,0,1)^2
            end
            local gain = math.min(cap,source.level) * S.Gain(p) / 100 * attenuation
            local opt = mod.OptSFPly and mod.OptSFPly[p:SteamID64()]
            if opt and opt.noSound then gain = 0 end
            local path = source.path
            if gain <= 0 then
                source.start = nil
            elseif not best[path] or best[path].gain < gain or (best[path].gain == gain and p == listener) then
                source.gain = gain
                best[path] = source
            end
        else
            source.start = nil
        end
    end
    for path in pairs(best) do if not tracks[path] then open(path) end end
    for path,item in pairs(tracks) do
        local pick, ch = best[path],item.channel
        if not pick then dispose(path,item)
        elseif IsValid(ch) then
            local pos, rate = playback(item, pick, listener, now)
            if pick.loop and pos >= 0 then pos = pos % item.length end
            if rate <= 0 or pos < 0 or pos >= item.length then
                if item.playing then ch:Pause() item.playing = false end
            else
                timeScale = timeScale or mod:GetFinalTimeScale()
                local volume = math.Clamp(pick.gain,0,1)
                local speed = math.Clamp(rate*timeScale,0.05,4)
                if volume ~= item.volume then
                    ch:SetVolume(volume)
                    item.volume = volume
                end
                if speed ~= item.speed then
                    ch:SetPlaybackRate(speed)
                    item.speed = speed
                end
                local current = ch:GetTime() or 0
                if current ~= pos and (item.intro == now or not item.playing or math.abs(current-pos) > 0.12) then
                    ch:SetTime(pos)
                end
                if not item.playing or ch:GetState() == GMOD_CHANNEL_STOPPED then ch:Play() item.playing = true end
            end
        end
    end
end)
hook.Add('ActMod_RunStopAct_b','AMP.Music',function(p) sources[p] = nil end)
function S.ClearMusic()
    for path,item in pairs(tracks) do dispose(path,item) end
    sources = {}
end
hook.Add('ShutDown','AMP.Music', S.ClearMusic)
