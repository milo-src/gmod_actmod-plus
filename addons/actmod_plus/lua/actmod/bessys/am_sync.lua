if not A_AM or not A_AM.ActMod or not A_AM.ActMod.SetChfg then return end

-- One persistent snapshot per dancer, including the original OneStart1 identity.
-- Clients never advance the clock by counting rendered frames or packets.
local Clock = {}
A_AM.ActMod.DanceClock = Clock
local key = "ActModPlus.DanceClock"

function Clock.Phase(state, now)
    local elapsed = math.max(now - state.at, 0)
    local cycle = state.cycle
    -- Some dances have an intro and repeat only a section of the sequence.
    if state.period > 0 and now >= state.restart then
        elapsed = (now - state.restart) % state.period
        cycle = state.offset
    end
    cycle = cycle + elapsed * state.rate / state.duration
    if state.correction then
        local remaining = (state.untilTime-now)/.22
        if remaining > 0 then cycle=cycle+state.correction*math.min(remaining,1) end
    end
    if state.loop then return cycle % 1 end
    return math.Clamp(cycle, 0, 1)
end

function Clock.Apply(ply, state)
    if not state or ply:GetSequence() ~= state.seq then return end
    local target = Clock.Phase(state, CurTime())
    local drift = math.abs(ply:GetCycle() - target) * state.duration
    if CLIENT then state.drift = drift end
    -- Client writes run only immediately before drawing. The old 8 ms
    -- threshold could skip entire frames and then jump two frames at once.
    if drift > ((CLIENT or state.manual) and 0.00001 or 0.008) then
        ply:SetCycle(target)
        if CLIENT and ply.InvalidateBoneCache then ply:InvalidateBoneCache() end
    end
end

function Clock.Clear(ply)
    if SERVER then
        ply.ActModClockPending, ply.ActModClockLeader = nil, nil
        if ply.ActModClock then ply:SetNW2String(key, "") end
    end
    ply.ActModClock = nil
end

if SERVER then
    local revision = 0

    -- Keep compatibility with the original paired actions.
    function Clock.Join(ply, leader)
        local state = leader.ActModClock
        if state and leader ~= ply then
            ply.ActModClockLeader = {player = leader, token = state.token}
        end
    end

    local function joinedClock(ply, name)
        local link = ply.ActModClockLeader
        if not link then return end
        local state = IsValid(link.player) and link.player.ActModClock
        if not state or state.token ~= link.token then
            ply.ActModClockLeader = nil
        elseif state.name == name then
            return state
        end
    end

    -- Copy the active timeline once. No reference to another player survives
    -- an automatic join, so departures and stops cannot break the other clocks.
    function Clock.Shared(ply, id, name, rate)
        if not player or not player.Iterator or ply.AMPManual then return end
        local best
        for _, other in player.Iterator() do
            local state = other.ActModClock
            if other ~= ply and state and not state.manual and state.token:match('^([^|]+)') == id
                and (not name or (name == state.name and rate == state.rate))
                and (state.loop or state.period > 0 or Clock.Phase(state, CurTime()) < 1)
                and (not best or state.at < best.at) then best = state end
        end
        return best
    end

    -- Coalesce changes made in the same tick (e.g. cycle, direction and rate).
    function Clock.Seek(ply, cycle, first, period, offset)
        if not ply:IsPlayer() then return end
        local now = CurTime()
        ply.ActModClockPending = {
            at = now, cycle = cycle, restart = first and now + first or 0,
            period = period or 0, offset = offset or 0
        }
    end

    function Clock.Track(ply, name, seq, rate)
        local state, pending = ply.ActModClock, ply.ActModClockPending
        if ply.AMPManual and state and state.manual and not pending then rate = state.rate end
        local source = joinedClock(ply, name)
        local sourceRevision = source and source.revision
        if source then rate = source.rate end
        if not pending and state and state.sourceRevision == sourceRevision and state.seq == seq and state.name == name
            and state.rate == rate and state.model == ply:GetModel() then return state end

        local duration = ply:SequenceDuration(seq)
        if not duration or duration <= 0 then return end
        local start = ply:GetNWString("A_ActMod.OneStart1", "")
        local token = start:match("^([^|]+|[^|]+|)")
        if not token then return end
        local now = CurTime()
        local same = state and state.token == token and state.name == name
        local id = token:match('^([^|]+)')
        -- Paired walk/idle clips with the same timing share the intro and
        -- repeat window. A movement change only replaces the sequence.
        local variants = A_AM.ActMod.GTabActWlk and A_AM.ActMod.GTabActWlk[id]
        if not same and not pending and state and state.token == token and variants
            and math.abs(duration - state.duration) < 0.001
            and ((variants.walk == name and variants.static == state.name)
                or (variants.static == name and variants.walk == state.name)) then
            same = true
        end
        if not source and not same then
            source = Clock.Shared(ply, id, name, rate)
        end
        local resume = ply.AMPResume
        if resume then
            if not source and resume.id==id and resume.expires>now and resume.state.name==name
                and resume.state.rate==rate and math.abs(resume.state.duration-duration)<.001 then
                source=resume.state
            end
            ply.AMPResume=nil
        end
        local nextState = pending or {
            at = now, cycle = same and Clock.Phase(state, now) or (state and 0 or ply:GetCycle()),
            restart = same and state.restart or 0, period = same and state.period or 0,
            offset = same and state.offset or 0
        }
        -- A speed change midway through a repeat starts from the old phase.
        -- Apply the new speed only to the time remaining before the next reset.
        if not pending and nextState.period > 0 and now >= nextState.restart then
            nextState.restart = now + nextState.period - (now - nextState.restart) % nextState.period
        end
        if source then
            nextState.at, nextState.cycle, nextState.loop = source.at, source.cycle, source.loop
            nextState.restart, nextState.period, nextState.offset = source.restart, source.period, source.offset
            duration = source.duration
        else
            local info = ply:GetSequenceInfo(seq)
            nextState.loop = info and bit.band(info.flags or 0, 1) ~= 0 -- STUDIO_LOOPING
        end
        nextState.music = source and source.music or state and state.token == token and state.music
            or tonumber(token:match('|([^|]+)|')) or now
        nextState.variant = tonumber(start:match('|(%d+)$'))
        nextState.manual = ply.AMPManual == true
        if nextState.manual and rate ~= 0 then nextState.loop = true end
        revision = revision + 1
        nextState.revision, nextState.sourceRevision = revision, sourceRevision
        nextState.duration, nextState.rate = duration, rate
        nextState.token, nextState.name, nextState.seq = token, name, seq
        nextState.model = ply:GetModel()
        ply.ActModClock, ply.ActModClockPending = nextState, nil
        -- One write on a transition. A late observer receives the latest state
        -- even when the start event was long before they connected.
        ply:SetNW2String(key, token .. table.concat({
            nextState.at, nextState.cycle, rate, duration, nextState.loop and 1 or 0,
            nextState.restart, nextState.period, nextState.offset, name, nextState.manual and 1 or 0, nextState.music
        }, "|"))
        return nextState
    end
else
    function Clock.Read(ply, start)
        local raw = ply:GetNW2String(key, "")
        local state = ply.ActModClock
        if state and state.raw == raw and state.start == start and state.model == ply:GetModel() then
            state.missing=nil
            return state
        end
        -- Keep the previous sample through a short gap in NW2 replication.
        if raw=='' and state and state.start==start and state.model==ply:GetModel() then
            state.missing=state.missing or CurTime()
            if CurTime()-state.missing<.6 then return state end
        end
        local prior=state
        ply.ActModClock = nil
        if raw == "" or start == "" then return end
        local token = raw:match("^([^|]+|[^|]+|)")
        if not token or start:sub(1, #token) ~= token then return end
        local f = string.Explode("|", raw)
        if not f[11] then return end
        local seq = ply:LookupSequence(f[11])
        if not seq or seq < 0 then return end
        state = {
            raw = raw, start = start, model = ply:GetModel(), seq = seq, name = f[11],
            at = tonumber(f[3]), cycle = tonumber(f[4]), rate = tonumber(f[5]),
            duration = tonumber(f[6]), loop = f[7] == "1", restart = tonumber(f[8]),
            period = tonumber(f[9]), offset = tonumber(f[10]), manual = f[12] == "1", music = tonumber(f[13])
        }
        if not state.at or not state.cycle or not state.rate or not state.duration or state.duration <= 0
            or not state.restart or not state.period or not state.offset then return end
        if prior and prior.start==start and not prior.manual and not state.manual and prior.name==state.name
            and prior.model==state.model and prior.rate==state.rate then
            local now=CurTime()
            local difference=Clock.Phase(prior,now)-Clock.Phase(state,now)
            if state.loop then difference=(difference+.5)%1-.5 end
            local drift=math.abs(difference)*state.duration
            if drift>.008 and drift<.1 then
                state.correction,state.untilTime=difference,now+.22
            end
        end
        ply.ActModClock = state
        return state
    end
end
