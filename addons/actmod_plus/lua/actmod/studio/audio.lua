if not A_AM or not A_AM.ActMod or not A_AM.ActMod.SetChfg then return end
local mod = A_AM.ActMod
local S = mod.Studio
local sources, tracks, failed = {}, {}, {}
local nextMix = 0
function S.VolumeKey(p)
    return 'p' .. (p:IsBot() and p:Nick() or p:SteamID64())
end
function S.Gain(p,slot)
    local level = (slot=='2' or slot=='3') and (S.options.effectsVolume or 100) or (S.options.musicVolume or 100)
    return S.Number(S.options.volume[S.VolumeKey(p)],0,100,100)*level/10000
end
function S.StopMusic(p,slot)
    if not p or slot~='1' and slot~='*' then return end
    local source=sources[p]
    local item=source and tracks[source.path]
    if item and item.playing and S.options.fade then item.fade=CurTime() end
    sources[p]=nil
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
local warm, generation
local function releaseWarm()
    generation=nil
    if warm and IsValid(warm.channel) then warm.channel:Stop() end
    warm=nil
end
-- Debounce disk reads while the pointer crosses cards. The first frame
-- of the model preview never waits for the audio decoder.
function S.WarmMusic(id)
    local def=mod.HaseTablSounds and mod.HaseTablSounds[id]
    local path=def and not def[2] and not def[3] and not def.ts and istable(def[1]) and def[1][1]
    if not isstring(path) or S.options.native or GetConVarNumber('actmod_cl_sound')==0 then return end
    path=path:lower()
    if not path:match('^actmod/[%w%._/ %-]+%.mp3$') or failed[path] or tracks[path] or warm and warm.path==path then return end
    timer.Create('AMP.Warm',.15,1,function()
        if tracks[path] then return end
        timer.Remove('AMP.WarmExpiry')
        releaseWarm()
        local request={}
        generation=request
        sound.PlayFile('sound/'..path,'noblock noplay',function(ch)
            if not IsValid(ch) then return end
            if generation~=request or tracks[path] or ch:GetLength()<=0 then ch:Stop() return end
            warm={path=path,channel=ch,length=ch:GetLength()}
            timer.Create('AMP.WarmExpiry',15,1,releaseWarm)
        end)
    end)
end
local function open(path,spatial)
    if not spatial and warm and warm.path==path and IsValid(warm.channel) then
        tracks[path],warm=warm,nil
        timer.Remove('AMP.WarmExpiry')
        return
    end
    local item = {spatial=spatial}
    tracks[path] = item
    local flags=spatial and '3d mono noblock noplay' or 'noblock noplay'
    sound.PlayFile('sound/' .. path,flags,function(ch)
        if tracks[path] ~= item then
            if IsValid(ch) then ch:Stop() end
            return
        end
        if not IsValid(ch) or ch:GetLength() <= 0 then
            if IsValid(ch) then ch:Stop() end
            if spatial then open(path,false) return end
            tracks[path],failed[path] = nil,true
            for p,source in pairs(sources) do
                if source.path == path then
                    sources[p] = nil
                    if IsValid(p) and p:GetNWString('A_ActMod.OneStart1','') == source.token then source.fallback() end
                end
            end
            return
        end
        if spatial then ch:Set3DFadeDistance(1500,2000) end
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
            S.StopMusic(p,'*')
        elseif enabled and not p:IsDormant() then
            local cap, attenuation
            if listener == p then
                cap, attenuation = GetConVarNumber('actmod_cl_soundlevel'), 1
            else
                otherCap = otherCap or math.min(GetConVarNumber('actmod_cl_soundlevelother'),GetConVarNumber('actmod_sv_soundlevel'))
                listenerPos = listenerPos or listener:GetPos()
                cap, attenuation = otherCap, math.Clamp(1 - p:GetPos():Distance(listenerPos)/1100,0,1)^2
            end
            if S.options.walls and listener~=p and attenuation>0 then
                if now >= (source.probe or 0) then
                    source.probe=now+.25
                    source.obstructed=util.TraceLine({start=listener:EyePos(),endpos=p:WorldSpaceCenter(),mask=MASK_SOLID_BRUSHONLY}).Hit
                end
                if source.obstructed then attenuation=attenuation*.38 end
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
    for path,pick in pairs(best) do
        if not tracks[path] then open(path,S.options.spatial and pick.p~=listener) end
    end
    for path,item in pairs(tracks) do
        local pick, ch = best[path],item.channel
        if not pick then
            if item.fade and enabled and IsValid(ch) and now-item.fade<.24 then
                ch:SetVolume((item.volume or 0)*math.max(0,1-(now-item.fade)/.24))
                item.fading=true
            else dispose(path,item) end
        elseif IsValid(ch) then
            if item.fading then item.volume=nil end
            item.fade,item.fading=nil,nil
            if item.spatial then ch:SetPos(pick.p==listener and EyePos() or pick.p:WorldSpaceCenter()) end
            local loop=pick.loop and true or false
            if item.loop~=loop and ch.EnableLooping then ch:EnableLooping(loop) item.loop=loop end
            local pos, rate = playback(item, pick, listener, now)
            if pick.loop and pos >= 0 then pos = pos % item.length end
            if rate <= 0 or pos < 0 or pos >= item.length then
                if item.playing then ch:Pause() item.playing = false end
            else
                timeScale = timeScale or mod:GetFinalTimeScale()
                local volume = math.Clamp(pick.gain,0,1)
                if item.volume and S.options.smoothVolume then
                    volume=math.Approach(item.volume,volume,.14)
                end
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
hook.Add('ActMod_RunStopAct_b','AMP.Music',function(p) S.StopMusic(p,'*') end)
function S.ClearMusic()
    timer.Remove('AMP.Warm')
    timer.Remove('AMP.WarmExpiry')
    releaseWarm()
    for path,item in pairs(tracks) do dispose(path,item) end
    sources = {}
end
hook.Add('ShutDown','AMP.Music', S.ClearMusic)
