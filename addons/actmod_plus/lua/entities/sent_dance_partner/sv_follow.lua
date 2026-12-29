-- Server owns movement. A formation is captured once per dance. Navigating
-- partners share one distance-sampled trail so turns don't cut across a queue.
local GAP, SAMPLE = 52, 8
local MAX_TURN_RATE = 135 -- degrees per second
local followers, groups = {}, {}
local step = Vector(0, 0, 18)
local mins, maxs = Vector(-13, -13, 0), Vector(13, 13, 52)
local pathBudget

local function stop(bot)
    bot.MotionLeader = nil
    bot.DanceHeading = nil
    bot.DanceTurnRate = nil
    bot.Waypoints = nil
    bot.NextRoute = nil
    if bot:GetExactActive() then bot:SetExactActive(false) end
end

-- Ease into and out of a turn, taking the short arc across +/-180 degrees.
local function turn(bot, heading, dt)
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
    followers[self] = self:GetFollowDance() or nil
end

-- A Lua refresh replaces the tick hook while the placed entities survive.
hook.Add("OnReloaded", "ActModPlus.DancePartner.RestoreFollow", function()
    for _, bot in ipairs(ents.FindByClass(DancePartner.EntityClass)) do
        if bot:GetFollowDance() and not followers[bot] then bot:UpdateFollowing() end
    end
end)

-- Keep the search local: the engine's global nav open list may be in use by
-- unrelated NPCs. Only search when the straight walk to a trail point is blocked.
local function route(start, goal)
    local first = navmesh.GetNearestNavArea(start, false, 128, true)
    local last = navmesh.GetNearestNavArea(goal, false, 128, true)
    if not IsValid(first) or not IsValid(last) or first:GetID() == last:GetID() then return end

    local firstID, lastID = first:GetID(), last:GetID()
    local areas, open, costs = {[firstID] = first}, {[firstID] = 0}, {[firstID] = 0}
    local parents, closed = {}, {}
    for _ = 1, 180 do
        local id, best = nil, math.huge
        for candidate, score in pairs(open) do
            if score < best then id, best = candidate, score end
        end
        if not id then return end
        local current = areas[id]
        if id == lastID then
            local points = {goal}
            while id ~= firstID do
                local previous = areas[parents[id]]
                -- Aim for the shared edge, not the middle of a large room.
                local edge = current:GetClosestPointOnArea(previous:GetCenter())
                local other = previous:GetClosestPointOnArea(edge)
                points[#points + 1] = (edge + other) * 0.5
                id, current = parents[id], previous
            end
            return points
        end
        open[id], closed[id] = nil, true
        for _, area in ipairs(current:GetAdjacentAreas()) do
            local nextID = area:GetID()
            if not closed[nextID] and not area:IsBlocked() then
                local height = current:ComputeAdjacentConnectionHeightChange(area)
                if height <= 18 and height >= -48 then
                    local center = area:GetCenter()
                    local cost = costs[id] + current:GetCenter():Distance(center)
                    if not costs[nextID] or cost < costs[nextID] then
                        areas[nextID], parents[nextID], costs[nextID] = area, id, cost
                        open[nextID] = cost + center:Distance(last:GetCenter())
                    end
                end
            end
        end
    end
end

local function trace(group, start, finish)
    return util.TraceHull({
        start = start, endpos = finish, mins = mins, maxs = maxs,
        mask = MASK_PLAYERSOLID, filter = group.ignore
    })
end

local function clear(group, start, finish)
    local hit = trace(group, start + step, finish + step)
    return not hit.StartSolid and not hit.Hit
end

local function waypoint(group, bot, pos, goal, cursor, now)
    if clear(group, pos, goal) then
        bot.Waypoints = nil
        return goal
    end
    -- If a late dancer cannot see around the corner, walk to a visible
    -- earlier point on the same trail. This also works without a navmesh.
    for i = cursor, math.max(1, cursor - 32), -2 do
        local point = group.trail[i]
        if pos:DistToSqr(point) > 10 * 10 and clear(group, pos, point) then
            return point
        end
    end
    if pathBudget > 0 and now >= (bot.NextRoute or 0) and navmesh.IsLoaded() then
        pathBudget = pathBudget - 1
        bot.NextRoute = now + 0.8
        bot.Waypoints = route(pos, goal)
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

local function walk(group, pos, delta)
    local dest = pos + delta
    if not clear(group, pos, dest) then return end
    local floor = trace(group, dest + step, dest - Vector(0, 0, 48))
    if floor.Hit and not floor.StartSolid and floor.HitNormal.z >= 0.7 then
        return floor.HitPos
    end
end

local function advance(group, bot, goal, cursor, index, now)
    if group.stride <= 0 then return end
    local pos = bot:GetPos()
    if pos:DistToSqr(goal) < 0.05 * 0.05 then return end
    local delta = waypoint(group, bot, pos, goal, cursor, now) - pos
    delta.z = 0
    local distance = delta:Length()
    if distance < 0.05 then return end

    local direction = delta / distance
    local stride = math.min(distance, group.stride)
    -- Give the dancers nearer the front priority in narrow passages.
    for i = 0, index - 1 do
        local ahead = i == 0 and group.leader or group.bots[i]
        local gap = ahead:GetPos() - pos
        if math.abs(gap.z) < 60 then
            gap.z = 0
            -- Check separation after the proposed step. A rectangular stop
            -- zone makes every follower pause unnecessarily on a 90° turn.
            if gap:Dot(direction) > 0 and (gap - direction * stride):LengthSqr() < 34 * 34 then
                if distance < GAP then return end
                local side = Vector(-direction.y, direction.x, 0)
                if side:Dot(gap) > 0 then side = -side end
                if not clear(group, pos, pos + side * 24) then return end
                direction = side
            end
        end
    end

    local dest = walk(group, pos, direction * stride)
    if not dest then
        -- Also works on maps with no .nav file and around temporary props.
        local side = Vector(-direction.y, direction.x, 0)
        for _, sign in ipairs({1, -1}) do
            local detour = side * sign
            if clear(group, pos, pos + detour * 22) then
                dest = walk(group, pos, detour * stride)
                if dest then break end
            end
        end
    end
    if not dest then return end
    bot:SetPos(dest)
    return (dest - pos):Angle().y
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
    -- Never bank unused movement or sprint to close a gap. Respect both
    -- ActMod's current pace and the distance actually covered against walls.
    group.stride = math.min(leader:GetVelocity():Length2D() * dt, (pos - group.lastPos):Length2D())
    group.lastPos = pos
    if pos:DistToSqr(trail[#trail]) >= SAMPLE * SAMPLE then trail[#trail + 1] = pos end
    local cursor, head, remaining = #trail, pos, 0
    for i, bot in ipairs(bots) do
        remaining = remaining + GAP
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
        local heading = advance(group, bot, goal, cursor, i, now)
        turn(bot, heading, dt)
    end
    if cursor > 48 then
        local recent = {}
        for i = cursor - 32, #trail do recent[#recent + 1] = trail[i] end
        group.trail = recent
    end
end

local function exact(bot, leader, dt)
    local yaw = leader:EyeAngles().y
    if not bot:GetExactActive() then
        bot:SetFormationOffset(bot:GetPos() - leader:GetPos())
        bot:SetFormationYaw(math.AngleDifference(bot:GetAngles().y, yaw))
        bot:SetExactActive(true)
    end
    bot:SetPos(bot:FormationPosition(leader))
    turn(bot, yaw + bot:GetFormationYaw(), dt)
end

hook.Add("Tick", "ActModPlus.DancePartner.Follow", function()
    if not next(followers) and not next(groups) then return end
    local now, dt = CurTime(), engine.TickInterval()
    pathBudget = 2
    for bot in pairs(followers) do
        if not IsValid(bot) then
            followers[bot] = nil
        else
            local leader = bot:GetDanceLeader()
            if not IsValid(leader) or not leader:IsPlayer() or not leader:Alive()
                or not leader:GetNWBool("A_AM.ActMod.IsAct", false) then
                if bot.MotionLeader then stop(bot) end
            else
                if bot.MotionLeader ~= leader then
                    stop(bot)
                    bot.MotionLeader = leader
                    if bot:GetUseNavigation() then
                        local group = groups[leader] or {leader = leader, bots = {}, trail = {}, members = {}}
                        groups[leader] = group
                        if not group.members[bot] then
                            group.members[bot] = true
                            group.bots[#group.bots + 1] = bot
                            group.changed = true
                        end
                    end
                end
                if not bot:GetUseNavigation() then exact(bot, leader, dt) end
            end
        end
    end

    for leader, group in pairs(groups) do
        for i = #group.bots, 1, -1 do
            local bot = group.bots[i]
            if not IsValid(bot) or bot.MotionLeader ~= leader or not bot:GetUseNavigation() then
                group.members[bot] = nil
                table.remove(group.bots, i)
                group.changed = true
            end
        end
        if #group.bots == 0 then
            groups[leader] = nil
        else
            if group.changed then
                local origin = leader:GetPos()
                table.sort(group.bots, function(a, b)
                    local da, db = a:GetPos():DistToSqr(origin), b:GetPos():DistToSqr(origin)
                    if da == db then return a:EntIndex() < b:EntIndex() end
                    return da < db
                end)
                group.ignore = {leader, unpack(group.bots)}
                group.changed = false
            end
            updateGroup(group, now, dt)
        end
    end
end)
