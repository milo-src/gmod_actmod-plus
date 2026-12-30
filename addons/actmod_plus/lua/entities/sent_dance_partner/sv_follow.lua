-- Server owns movement. A formation is captured once per dance. Navigating
-- partners share one distance-sampled trail so turns don't cut across a queue.
local GAP, SAMPLE = 52, 8
local MAX_TURN_RATE = 135 -- degrees per second
local followers, groups, parties = {}, {}, {}
local step = Vector(0, 0, 18)
local drop = Vector(0, 0, 48)
local sides = {1, -1}
local mins, maxs = Vector(-13, -13, 0), Vector(13, 13, 52)
local pathBudget

local function stop(bot)
    bot.MotionLeader = nil
    bot.DanceHeading = nil
    bot.DanceTurnRate = nil
    bot.Waypoints = nil
    bot.NextRoute = nil
    bot.PartyGoal = nil
    bot.PartyDetour = nil
    bot.PartySidestep = nil
    bot.PartyRetarget = nil
    if bot:GetExactActive() then bot:SetExactActive(false) end
end

-- Ease into and out of a turn, taking the short arc across +/-180 degrees.
local function turn(bot, heading, dt)
    if bot.AMPLook then heading = (bot.AMPLook-bot:GetPos()):Angle().y end
    if heading then bot.DanceHeading = heading end
    if not bot.DanceHeading then return end
    local yaw = bot:GetAngles().y
    local errorAngle = math.AngleDifference(bot.DanceHeading, yaw)
    local targetRate = math.Clamp(errorAngle * 6, -MAX_TURN_RATE, MAX_TURN_RATE)
    local rate = bot.DanceTurnRate or 0
    rate = rate + (targetRate - rate) * (1 - math.exp(-15 * dt))
    local change = rate * dt
    if math.abs(errorAngle) < 0.02 or (change * errorAngle > 0 and math.abs(change) >= math.abs(errorAngle)) then
        change, rate = errorAngle, 0
    end
    bot.DanceTurnRate = rate
    if change ~= 0 then bot:SetAngles(Angle(0, yaw + change, 0)) end
end

function ENT:UpdateFollowing()
    stop(self)
    followers[self] = self:GetFollowDance() or self.AMPRoute or self.AMPLayout or self.AMPLook or nil
end

-- A Lua refresh replaces the tick hook while the placed entities survive.
hook.Add("OnReloaded", "ActModPlus.DancePartner.RestoreFollow", function()
    for _, bot in ipairs(ents.FindByClass(DancePartner.EntityClass)) do
        if (bot:GetFollowDance() or bot.AMPRoute) and not followers[bot] then bot:UpdateFollowing() end
    end
end)

-- Cache only shared edges. A bot pops its own list and always keeps its
-- own final goal. Recheck blocked areas before using a recent corridor.
local routes, routeCursor = {}, 1
local function reuseRoute(first, last, maxDrop, goal, now)
    for _, path in ipairs(routes) do
        if path.expires > now and path.first == first and path.last == last and path.drop == maxDrop then
            local points = {goal}
            for i, area in ipairs(path.areas) do
                if not IsValid(area) or area:IsBlocked() then
                    path.expires = 0
                    return
                end
                points[i + 1] = path.edges[i]
            end
            return points
        end
    end
end

-- Keep the search local: the engine's global nav open list may be in use by
-- unrelated NPCs. Only search when the straight walk to a trail point is blocked.
local function route(start, goal, maxDrop, now)
    local first = navmesh.GetNearestNavArea(start, false, 128, true)
    local last = navmesh.GetNearestNavArea(goal, false, 128, true)
    if not IsValid(first) or not IsValid(last) then return end
    local firstID, lastID = first:GetID(), last:GetID()
    if firstID == lastID then return end
    local shared = now and reuseRoute(first, last, maxDrop, goal, now)
    if shared then return shared end

    local lastCenter = last:GetCenter()
    local areas, costs = {[firstID] = first}, {[firstID] = 0}
    local parents, closed = {}, {}
    local open = {[firstID] = 0}
    for _ = 1, 180 do
        local id, best = nil, math.huge
        for candidate, score in pairs(open) do
            if score < best then id, best = candidate, score end
        end
        if not id then return end
        local current = areas[id]
        if id == lastID then
            local path = now and {first=first, last=last, drop=maxDrop, expires=now + 0.25, areas={}, edges={}}
            local points = {goal}
            while id ~= firstID do
                local previous = areas[parents[id]]
                -- Aim for the shared edge, not the middle of a large room.
                local edge = current:GetClosestPointOnArea(previous:GetCenter())
                local other = previous:GetClosestPointOnArea(edge)
                local portal = (edge + other) * 0.5
                if path then path.areas[#points], path.edges[#points] = current, portal end
                points[#points + 1] = portal
                id, current = parents[id], previous
            end
            if path then
                routes[routeCursor] = path
                routeCursor = routeCursor % 16 + 1
            end
            return points
        end
        open[id], closed[id] = nil, true
        local currentCenter = current:GetCenter()
        for _, area in ipairs(current:GetAdjacentAreas()) do
            local nextID = area:GetID()
            if not closed[nextID] and not area:IsBlocked() then
                local height = current:ComputeAdjacentConnectionHeightChange(area)
                if height <= 18 and height >= -maxDrop then
                    local center = area:GetCenter()
                    local cost = costs[id] + currentCenter:Distance(center)
                    if not costs[nextID] or cost < costs[nextID] then
                        areas[nextID], parents[nextID], costs[nextID] = area, id, cost
                        open[nextID] = cost + center:Distance(lastCenter)
                    end
                end
            end
        end
    end
end

-- Traces run sequentially. Consume each result before the next query of
-- the same type, so the whole group can reuse its input and output tables.
local function trace(group, start, finish)
    local query = group.hullTrace
    query.start, query.endpos = start, finish
    return util.TraceHull(query) or query.output
end

local function clear(group, start, finish)
    local hit = trace(group, start + step, finish + step)
    return not hit.StartSolid and not hit.Hit
end

local function waypoint(group, bot, pos, goal, cursor, now)
    if clear(group, pos, goal) then
        bot.Waypoints = nil
        return goal, goal.z == pos.z
    end
    -- If a late dancer cannot see around the corner, walk to a visible
    -- earlier point on the same trail. This also works without a navmesh.
    for i = cursor, math.max(1, cursor - 32), -2 do
        local point = group.trail[i]
        if pos:DistToSqr(point) > 10 * 10 and clear(group, pos, point) then
            return point, point.z == pos.z
        end
    end
    if pathBudget > 0 and now >= (bot.NextRoute or 0) and navmesh.IsLoaded() then
        pathBudget = pathBudget - 1
        bot.NextRoute = now + 0.8
        -- A single bot cannot request a second path before this cache expires.
        local share = group.bots and #group.bots > 1
        bot.Waypoints = route(pos, goal, group.party and 18 or 48, share and now)
    end
    local points = bot.Waypoints
    if points then
        while #points > 0 and pos:DistToSqr(points[#points]) < 12 * 12 do
            points[#points] = nil
        end
        if #points > 0 then return points[#points] end
    end
    return goal
end

local function floorAt(group, dest)
    local floor = trace(group, dest + step, dest - drop)
    if floor.Hit and not floor.StartSolid and floor.HitNormal.z >= 0.7 then
        return floor.HitPos
    end
end

-- A clear horizontal sweep covers any shorter step on the same line.
-- Still probe the actual footfall on every tick, including near ledges.
local function walk(group, pos, delta, swept)
    local dest = pos + delta
    if swept or clear(group, pos, dest) then return floorAt(group, dest) end
end

local function advance(group, bot, goal, cursor, now)
    if group.stride <= 0 then return end
    local pos = bot:GetPos()
    if pos:DistToSqr(goal) < 0.05 * 0.05 then return end
    local target, swept = waypoint(group, bot, pos, goal, cursor, now)
    local delta = target - pos
    delta.z = 0
    local distance = delta:Length()
    if distance < 0.05 then return end

    local direction = delta / distance
    local stride = math.min(distance, group.stride)
    local dest = walk(group, pos, direction * stride, swept)
    if not dest then
        -- Also works on maps with no .nav file and around temporary props.
        local side = Vector(-direction.y, direction.x, 0)
        for _, sign in ipairs(sides) do
            local detour = side * sign
            local diagonal = (direction + detour) * 0.70710678
            dest = walk(group, pos, diagonal * stride)
            if dest then break end
            if clear(group, pos, pos + detour * 22) then
                dest = walk(group, pos, detour * stride, stride <= 22)
                if dest then break end
            end
        end
    end
    if not dest then return end
    if group.points and (math.abs(dest.z - pos.z) > 18 or not group.safe(group, dest)) then return end
    bot:SetPos(dest)
    return (dest - pos):Angle().y
end

local function movementStride(group, pos, dt)
    -- Do not bank unused movement or sprint to close a gap.
    local distance = group.lastPos and (pos - group.lastPos):Length2D() or 0
    group.lastPos = pos
    return math.min(group.leader:GetVelocity():Length2D() * dt, distance)
end

local function updateGroup(group, now, dt)
    local leader, bots, trail = group.leader, group.bots, group.trail
    local pos = leader:GetPos()
    if not trail[1] or pos:DistToSqr(trail[#trail]) > 512 * 512 then
        trail = {pos}
        group.trail = trail
        group.lastPos = pos
        group.initialForward = Angle(0, leader:EyeAngles().y, 0):Forward()
    end
    group.stride = movementStride(group, pos, dt)
    if pos:DistToSqr(trail[#trail]) >= SAMPLE * SAMPLE then trail[#trail + 1] = pos end
    if group.stride <= 0 then
        for _, bot in ipairs(bots) do turn(bot, nil, dt) end
        return
    end
    local cursor, head, remaining = #trail, pos, 0
    for i, bot in ipairs(bots) do
        remaining = remaining + (bot.AMPGap or GAP)
        while cursor > 0 do
            local length = head:Distance(trail[cursor])
            if length > remaining then break end
            remaining = remaining - length
            head, cursor = trail[cursor], cursor - 1
        end
        local goal
        if cursor > 0 then
            goal = head + (trail[cursor] - head):GetNormalized() * remaining
        else
            goal = head - group.initialForward * remaining
            local wall = trace(group, head + step, goal + step)
            if wall.Hit then goal = wall.HitPos - step end
        end
        local heading = advance(group, bot, goal, cursor, now)
        if heading or bot:GetPos():DistToSqr(goal)<16^2 then
            bot.AMPStalled=nil
        elseif not bot.AMPStalled then bot.AMPStalled=now
        elseif now-bot.AMPStalled>0.8 then
            bot.Waypoints,bot.NextRoute,bot.AMPStalled=nil,nil,now
            -- Try a nearby safe step before retrying the path.
            local dir = (goal-bot:GetPos()):Angle():Right()
            for _,sign in ipairs(sides) do
                local dest=walk(group,bot:GetPos(),dir*(sign*group.stride))
                if dest and math.abs(dest.z-bot:GetPos().z)<=18 then bot:SetPos(dest) break end
            end
        end
        turn(bot, heading, dt)
    end
    if cursor > 48 then
        local recent = {}
        for i = cursor - 32, #trail do recent[#recent + 1] = trail[i] end
        group.trail = recent
    end
end

-- A wide hull can still touch an edge when its centre is already over air.
-- Probe the floor independently at the next footfall and one body radius ahead.
local function supported(group, pos)
    local query = group.lineTrace
    query.start, query.endpos = pos + step, pos - step
    local floor = util.TraceLine(query) or query.output
    if floor.Hit and not floor.StartSolid and floor.HitNormal.z >= 0.7 then
        return floor.HitPos
    end
end

local function partyGoal(group, pos)
    for _ = 1, 6 do
        local dir = Angle(0, math.Rand(-180, 180), 0):Forward()
        local goal = group.center + dir * (group.radius * math.Rand(0.35, 0.92))
        if navmesh.IsLoaded() then
            local area = navmesh.GetNearestNavArea(goal, false, 64, true)
            goal = IsValid(area) and not area:IsBlocked() and area:GetClosestPointOnArea(goal)
        end
        if goal and (goal - pos):Length2D() > 42 and (goal - group.center):Length2D() <= group.radius then
            local floor = supported(group, goal)
            if floor and clear(group, floor, floor) then return floor end
        end
    end
end

-- Only terrain, solid obstacles and the dance floor boundary affect a step.
local function partyStep(group, pos, radius, yaw, stride, lookAhead)
    local dir = Angle(0, yaw, 0):Forward()
    local offset = dir * stride
    local dest = pos + offset
    local ahead = dest + dir * 14
    if (ahead - group.center):Length2D() > radius then return end
    -- Test the full turning distance first. A blocked turn can still
    -- leave room for the current step, so check the short path then.
    local farClear
    if lookAhead then farClear = clear(group, pos, dest + lookAhead) end
    if not farClear and not clear(group, pos, ahead) then return end
    if not supported(group, dest) or not supported(group, ahead) then return end

    local floor = floorAt(group, dest)
    if not floor or math.abs(floor.z - pos.z) > 18 then return end
    if floor.z == dest.z then return floor, farClear end
    return floor
end

local detours = {105, -105, 75, -75, 135, -135, 165, -165, 45, -45, 15, -15}
local sidesteps = {45, -45, 75, -75, 105, -105, 135, -135, 165, -165, 15, -15}

local function steerParty(group, bot, stride, now, dt)
    local pos = bot:GetPos()
    local goal = bot.PartyGoal
    if now >= (bot.PartyRetarget or 0) or (goal and (goal - pos):Length2D() < 22) then
        goal = partyGoal(group, pos)
        bot.PartyGoal = goal
        bot.PartyDetour = nil
        bot.PartySidestep = nil
        bot.PartyRetarget = now + (goal and math.Rand(2.4, 4.8) or 0.5)
        bot.Waypoints = nil
    end

    local angles = bot:GetAngles()
    local yaw = angles.y
    local heading = bot.PartyDetour or yaw
    if goal then
        local delta = waypoint(group, bot, pos, goal, 0, now) - pos
        if delta:Length2D() > 1 then
            heading = delta:Angle().y
        else
            bot.PartyRetarget = 0
        end
    end

    -- Start turning one turning radius before the boundary. Keep walking
    -- along the current heading while the body rotates into the new path.
    if stride > 0 then
        local radius = math.max(group.radius, (pos - group.center):Length2D())
        local travelYaw = bot.PartySidestep and heading or yaw
        local lookAhead
        if not bot.PartyDetour then
            local reach = 14 + math.min(48, stride / (dt * math.rad(MAX_TURN_RATE)))
            lookAhead = angles:Forward() * reach
        end
        local straight = travelYaw == yaw and angles.p == 0
        local floor, farClear = partyStep(group, pos, radius, travelYaw, stride, straight and lookAhead)
        local avoid = not floor
        if floor and lookAhead then
            local ahead = floor + lookAhead
            -- A change in elevation or direction requires a separate sweep.
            if farClear == nil then farClear = clear(group, pos, ahead) end
            avoid = (ahead - group.center):Length2D() > radius or not farClear or not supported(group, ahead)
        end
        if avoid then
            local sign = math.AngleDifference(heading, travelYaw) < 0 and -1 or 1
            for _, angle in ipairs(floor and detours or sidesteps) do
                local candidate = travelYaw + sign * angle
                local alternate = partyStep(group, pos, radius, candidate, stride)
                if alternate then
                    -- Keep a forced sidestep until the body catches up. Trying
                    -- the old heading every tick can bounce us against a wall.
                    bot.PartySidestep = not floor
                    floor = floor or alternate
                    heading = candidate
                    bot.PartyDetour = heading
                    bot.PartyGoal = nil
                    bot.PartyRetarget = now + 1
                    break
                end
            end
        end
        if floor then bot:SetPos(floor) end
    end
    turn(bot, heading, dt)
end

local function updateParty(group, now, dt)
    -- Anchor the floor once per dance. Recentring on every tick lets a crowd drift.
    if not group.center then
        local sum = Vector()
        for _, bot in ipairs(group.bots) do sum = sum + bot:GetPos() end
        group.center = sum / #group.bots
    end
    local radius = math.Clamp(56 * math.sqrt(#group.bots), 112, 184)
    local stride = movementStride(group, group.leader:GetPos(), dt)
    for _, bot in ipairs(group.bots) do
        group.radius = bot.AMPRadius or radius
        steerParty(group, bot, stride, now, dt)
    end
end

local function exact(bot, leader, dt, state)
    if not state.pos then
        state.pos, state.yaw = leader:GetPos(), leader:EyeAngles().y
    end
    local yaw = state.yaw
    if not bot:GetExactActive() then
        bot:SetFormationOffset(bot:GetPos() - state.pos)
        bot:SetFormationYaw(math.AngleDifference(bot:GetAngles().y, yaw))
        bot:SetExactActive(true)
    end
    bot:SetPos(bot:FormationPosition(leader, state.pos))
    turn(bot, yaw + bot:GetFormationYaw(), dt)
end

-- SetPos moves the frozen entities directly. Ignore all Dance Partners in
-- movement traces too, even across different leaders and movement modes.
local dancerRevision = 0
local function dancersChanged(ent)
    if DancePartner and ent:GetClass() == DancePartner.EntityClass then dancerRevision = dancerRevision + 1 end
end
hook.Add("OnEntityCreated", "ActModPlus.DancePartner.TraceFilter", dancersChanged)
hook.Add("EntityRemoved", "ActModPlus.DancePartner.TraceFilter", dancersChanged)

function ENT:MoveToLayout(dest,yaw)
    self.AMPLayout = {points={dest},index=1,trail={},speed=90,yaw=yaw,expires=CurTime()+20}
    self:UpdateFollowing()
end

local function followRoute(bot, now, dt)
    local group = bot.AMPLayout or bot.AMPRoute
    local leader = bot:GetDanceLeader()
    if not bot.AMPLayout and not bot.AMPSolo and (not IsValid(leader) or not leader:GetNWBool('A_AM.ActMod.IsAct',false)) then return end
    if group.revision ~= dancerRevision then
        local ignore = ents.FindByClass(DancePartner.EntityClass)
        ignore[#ignore+1] = bot:GetCreator()
        group.hullTrace = {mins=mins,maxs=maxs,mask=MASK_PLAYERSOLID,filter=ignore,output={}}
        group.lineTrace = {mask=MASK_PLAYERSOLID,filter=ignore,output={}}
        group.revision, group.safe, group.party = dancerRevision, supported, true
    end
    local dest = group.points[group.index]
    local pos = bot:GetPos()
    if group == bot.AMPLayout and (now > group.expires or pos:DistToSqr(dest)<2^2) then
        turn(bot,group.yaw,dt)
        if bot.AMPLook or now > group.expires or math.abs(math.AngleDifference(group.yaw,bot:GetAngles().y))<1 then
            bot.AMPLayout=nil
            bot:UpdateFollowing()
        end
        return
    end
    if not group.probe or pos:DistToSqr(group.probe)>8^2 then
        group.probe,group.retry = pos,now+1.25
    elseif now > group.retry then
        group.retry,bot.Waypoints,bot.NextRoute = now+1.25,nil,nil
        if not bot.AMPLayout then group.index = group.index % #group.points + 1 end
    end
    if not bot.AMPLayout and pos:DistToSqr(dest) < 14^2 then
        group.index = group.index % #group.points + 1
        dest, bot.Waypoints = group.points[group.index], nil
    end
    group.stride = dt * group.speed
    turn(bot, advance(group, bot, dest, 0, now), dt)
end

local function updateGroups(list, now, dt)
    for leader, group in pairs(list) do
        for i = #group.bots, 1, -1 do
            local bot = group.bots[i]
            if not IsValid(bot) or bot.MotionLeader ~= leader or not bot:GetUseNavigation()
                or (bot.PartyMode == true) ~= group.party then
                group.members[bot] = nil
                table.remove(group.bots, i)
                group.changed = true
            end
        end
        if #group.bots == 0 then
            list[leader] = nil
        else
            if group.changed then
                local origin = leader:GetPos()
                table.sort(group.bots, function(a, b)
                    local da, db = a:GetPos():DistToSqr(origin), b:GetPos():DistToSqr(origin)
                    if da == db then return a:EntIndex() < b:EntIndex() end
                    return da < db
                end)
                group.changed = false
            end
            if group.revision ~= dancerRevision then
                local ignore = ents.FindByClass(DancePartner.EntityClass)
                ignore[#ignore + 1] = leader
                group.hullTrace = {mins = mins, maxs = maxs, mask = MASK_PLAYERSOLID, filter = ignore, output = {}}
                group.lineTrace = {mask = MASK_PLAYERSOLID, filter = ignore, output = {}}
                group.revision = dancerRevision
            end
            if group.party then updateParty(group, now, dt) else updateGroup(group, now, dt) end
        end
    end
end

-- All partners sample the same player once per server tick.
local samples = setmetatable({}, {__mode='k'})
local tickID = 0
local function sampleLeader(leader)
    if not IsValid(leader) then return end
    local state = samples[leader]
    if not state then
        state = {}
        samples[leader] = state
    end
    if state.tick ~= tickID then
        state.tick, state.pos = tickID, nil
        state.active = leader:IsPlayer() and leader:Alive() and leader:GetNWBool("A_AM.ActMod.IsAct", false)
    end
    return state.active and state
end

local function releasePartner(_,b)
    if not IsValid(b) or not b.AMPHeld then return end
    b.AMPHeld=nil
    local phys=b:GetPhysicsObject()
    if IsValid(phys) then phys:EnableMotion(false) end
    b:UpdateFollowing()
end

hook.Add("Tick", "ActModPlus.DancePartner.Follow", function()
    if not next(followers) and not next(groups) and not next(parties) then return end
    local now, dt = CurTime(), engine.TickInterval()
    tickID = tickID + 1
    pathBudget = 2
    for bot in pairs(followers) do
        if not IsValid(bot) then
            followers[bot] = nil
        elseif bot.AMPHeld then
            if not IsValid(bot.AMPHeld) then releasePartner(nil,bot) end
            if bot.MotionLeader then stop(bot) end
        elseif bot.AMPLayout or bot.AMPRoute then
            followRoute(bot, now, dt)
        else
            local leader = bot:GetDanceLeader()
            local state = sampleLeader(leader)
            if not state or not bot:GetFollowDance() then
                if bot.MotionLeader then stop(bot) end
                if bot.AMPLook then turn(bot,nil,dt) end
            else
                if bot.MotionLeader ~= leader then
                    stop(bot)
                    bot.MotionLeader = leader
                    if bot:GetUseNavigation() then
                        local list = bot.PartyMode and parties or groups
                        local group = list[leader] or {
                            leader = leader, party = bot.PartyMode == true, bots = {}, trail = {}, members = {}
                        }
                        list[leader] = group
                        if not group.members[bot] then
                            group.members[bot] = true
                            group.bots[#group.bots + 1] = bot
                            group.changed = true
                        end
                    end
                end
                if not bot:GetUseNavigation() then exact(bot, leader, dt, state) end
            end
        end
    end

    updateGroups(groups, now, dt)
    updateGroups(parties, now, dt)
end)

-- Leave ownership and pickup permission to Sandbox. Only suspend motion
-- after a successful grab, without stopping animation or unbinding the bot.
hook.Add('OnPhysgunPickup','AMP.Hold',function(p,b)
    if not IsValid(b) or b:GetClass()~=DancePartner.EntityClass then return end
    b.AMPHeld,b.AMPLayout=p,nil
    stop(b)
end)
hook.Add('PhysgunDrop','AMP.Hold',releasePartner)
