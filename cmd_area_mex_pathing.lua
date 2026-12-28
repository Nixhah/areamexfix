local widget = widget ---@type Widget

-- Some games do not allow players' own widgets to control units. This one is then not loaded, and must not
-- take BAR's own area mex with it.
local unitControl = Spring.GetModOptions().allowunitcontrolwidgets
local isAllowed = unitControl ~= false and unitControl ~= 0 and unitControl ~= "0"

function widget:GetInfo()
	return {
		name = "Area Mex Pathing",
		desc = "Area mex that orders extractors by real path distance, for the earliest income. Replaces Area Mex.",
		author = "Hobo Joe, Google Frog, NTG, Chojin , Doo, Floris, Tarte, Baldric, eun-ice (Area Mex); Nixhah (path ordering)",
		date = "December 28, 2026",
		license = "GNU GPL, v2 or later",
		handler = true,
		layer = 1,
		enabled = true,
		control = true, -- gives orders, so it follows the game's rule on that
		replaces = isAllowed and "Area Mex" or nil,
	}
end

-- Based on BAR's luaui/Widgets/cmd_area_mex.lua at 901ff2549. The changes are the "Route planning" and
-- "Placement" sections and their calls in buildArea; the rest is kept as upstream has it, so that updates are easy to carry over.

local CMD_AREA_MEX = GameCMD.AREA_MEX

local spGetActiveCommand = Spring.GetActiveCommand
local spGetUnitCommands = Spring.GetUnitCommands
local spGetMapDrawMode = Spring.GetMapDrawMode
local spGetUnitPosition = Spring.GetUnitPosition
local spSendCommands = Spring.SendCommands
local taremove = table.remove

local toggledMetal, retoggleLos
local selectedMex
local wasActive = false
local selectedUnits = {} ---@type UnitID[]
local mexConstructors = {} ---@type table<UnitID, ResourceSpotConstructor?>
local mexBuildings
local metalSpots

local metalMap = false

local function setAreaMexType(uDefID)
	selectedMex = -uDefID
end

---Gets the position of the last command in a unit's queue, or nil if the queue is empty
---@param unitID UnitID
---@return number|nil x
---@return number|nil z
local function getLastQueuedPosition(unitID)
	local queue = spGetUnitCommands(unitID, -1)
	if queue and #queue > 0 then
		local lastCmd = queue[#queue]
		if lastCmd.params and #lastCmd.params >= 3 then
			return lastCmd.params[1], lastCmd.params[3]
		end
	end
	return nil, nil
end

---Finds all builders among selected units that can make the specified building, and gets their average position.
---When useQueueEnd is true, uses the position of the last queued command instead of the unit's current position.
---@param units table selected units
---@param constructorIds table<UnitID, ResourceSpotConstructor?> All mex constructors
---@param buildingId UnitDefID Specific mex that we want to build
---@param useQueueEnd boolean Whether to use the end-of-queue position (for shift-queuing)
---@return { x: number, z: number, unitID: UnitID? }?
local function getAvgPositionOfValidBuilders(units, constructorIds, buildingId, useQueueEnd)
	-- Add highest producing constructors to mainBuilders table + give guard orders to "inferior" constructors
	local builderCount = 0
	local builderID
	local tX, tZ = 0.0, 0.0
	for i = 1, #units do
		local id = units[i]
		local constructor = constructorIds[id]
		if constructor then
			-- iterate over constructor options to see if it can make the chosen extractor
			for _, buildable in pairs(constructor.building) do
				if -buildable == buildingId then -- assume that it's a valid extractor based on previous steps
					local x, z
					if useQueueEnd then
						x, z = getLastQueuedPosition(id)
					end
					if not x then
						local _
						x, _, z = spGetUnitPosition(id)
					end
					if x and z then
						tX, tZ = tX + x, tZ + z
						builderCount = builderCount + 1
						builderID = id
					end
				end
			end
		end
	end

	if builderCount == 0 then
		return
	end
	return { x = tX / builderCount, z = tZ / builderCount, unitID = builderCount == 1 and builderID or nil }
end

---Get all mex spots in an area
---@param x number
---@param z number
---@param radius number
---@return table Array of spots within the specified area
local function getSpotsInArea(x, z, radius)
	local validSpots = {}

	for i = 1, #metalSpots do
		local spot = metalSpots[i]
		local dist = math.distance2dSquared(x, z, spot.x, spot.z)
		if dist < radius * radius then
			validSpots[#validSpots + 1] = spot
		end
	end
	return validSpots
end

local function getAreaSpots(x, z, radius)
	local spots = getSpotsInArea(x, z, radius)
	if WG.skip_allied_upgrade then
		return WG.skip_allied_upgrade.filterOutAlliedSpots(spots, mexBuildings)
	end
	return spots
end

local function getSpotBuildOptions(spot, mex, facing, shift)
	if not (shift and WG.resource_spot_builder.SpotHasExtractorQueued(spot)) then
		return WG.resource_spot_builder.GetExtractorBuildOptions(spot, mex, facing)
	end
end

local function orderSpots(spots, start, mex, facing, shift)
	local pending, route = {}, {}
	for _, spot in ipairs(spots) do
		local positions, owner = getSpotBuildOptions(spot, mex, facing, shift)
		if positions and positions[1] then
			pending[#pending + 1] = {
				spot = spot,
				positions = positions,
				owner = owner,
				placement = math.getClosestPosition(spot.x, spot.z, positions),
				remaining = {},
			}
		end
	end

	local from = start
	while #pending > 0 do
		local bestIndex, bestScore = 1, math.huge
		for i, site in ipairs(pending) do
			local spot = site.spot
			local score = math.distance2dSquared(from.x, from.z, spot.x, spot.z) / spot.worth
			if score < bestScore then
				bestIndex, bestScore = i, score
			end
		end
		local site = taremove(pending, bestIndex)
		route[#route + 1] = site
		from = site.spot
	end
	return route
end

local function distance(a, b)
	return math.sqrt(math.distance2dSquared(a.x, a.z, b.x, b.z))
end

--------------------------------------------------------------------------------
-- Route planning
--
-- orderSpots above gives upstream's route: always the next spot with the least distance² / worth, in a
-- straight line. This part looks for the route that makes the extractors start earning soonest, using the
-- engine's own paths. A route's cost is the sum over its spots of worth * time finished.
--------------------------------------------------------------------------------

local EXACT_MAX_SITES = 9 -- up to here every order is considered; the work doubles with each spot
local MAX_PATH_QUERIES = 400
local PATH_BUDGET_MS = 40 -- a typical area needs 1 to 7 ms
local SEARCH_BUDGET_MS = 30 -- only reached with dozens of spots
local REACH_SLACK = 24 -- paths end on a coarse grid
local STOP_RANGE = 0.95 -- share of build range the builder ends up at; it checks a few times per second
local GATE = 200 -- how far from the ends of a path around an obstacle its direction is taken
local DETOUR = 1.05 -- longer than the straight line by this much counts as going around something

local function elapsedMs(timer)
	return Spring.DiffTimers(Spring.GetTimer(), timer, true)
end

---@return number radius that build range is measured to, as the engine does it
local function getMexRadius(mex)
	local radius = UnitDefs[mex].buildeeBuildRadius or -1
	if radius < 0 then
		local dimensions = Spring.GetUnitDefDimensions(mex)
		radius = dimensions and dimensions.radius or 0
	end
	return radius
end

---Selected builders that can make the extractor, grouped by unit type, largest group first.
---Each group starts from its builder nearest to the average position: that is somewhere a builder
---really is, while the average itself can be on a cliff or in the sea.
local function getBuilderGroups(start, mex, useQueueEnd)
	local groups, byDef, power = {}, {}, 0
	for i = 1, #selectedUnits do
		local id = selectedUnits[i]
		local constructor = mexConstructors[id]
		local canBuild = false
		for _, buildable in pairs(constructor and constructor.building or {}) do
			canBuild = canBuild or -buildable == mex
		end
		local defID = canBuild and Spring.GetUnitDefID(id)
		local def = defID and UnitDefs[defID]
		if def and def.speed > 0 then
			local x, z, _
			if useQueueEnd then
				x, z = getLastQueuedPosition(id)
			end
			if not x then
				x, _, z = spGetUnitPosition(id)
			end
			if x and z then
				local group = byDef[defID]
				if not group then
					group = { def = def, count = 0, nearest = math.huge }
					byDef[defID] = group
					groups[#groups + 1] = group
				end
				group.count = group.count + 1
				power = power + def.buildSpeed
				local pos = { x = x, z = z }
				local dist = distance(pos, start)
				if dist < group.nearest then
					group.pos, group.nearest = pos, dist
				end
			end
		end
	end
	table.sort(groups, function(a, b)
		if a.count ~= b.count then
			return a.count > b.count
		end
		return a.def.id < b.def.id
	end)
	return groups, power
end

---Asks the engine for a path. Unreachable goals give a path to the closest point it could get to.
---@return number? length up to the end of the path
---@return { x: number, z: number }? pathEnd
---@return table? points
local function requestPath(group, from, to)
	local moveDef = group.def.moveDef
	local path = Spring.RequestPath(
		moveDef.id,
		from.x,
		Spring.GetGroundHeight(from.x, from.z),
		from.z,
		to.x,
		Spring.GetGroundHeight(to.x, to.z),
		to.z,
		group.goalRadius
	)
	local points = path and path:GetPathWayPoints()
	if not points or #points == 0 then
		return
	end
	local length, last = 0, from
	for i = 1, #points do
		local point = { x = points[i][1], z = points[i][3] }
		length, last = length + distance(last, point), point
	end
	return length, last, points
end

---Placements on the spot that can be built from where the path ended.
local function placementsInRange(site, pathEnd, range)
	if distance(pathEnd, site.spot) <= range then
		return site.positions
	end
	local positions = {}
	for _, pos in ipairs(site.positions) do
		if distance(pathEnd, pos) <= range then
			positions[#positions + 1] = pos
		end
	end
	return positions
end

---Point at this distance along a path.
local function pointAlong(from, points, wanted)
	local walked, last = 0, from
	for i = 1, #points do
		local point = { x = points[i][1], z = points[i][3] }
		local step = distance(last, point)
		if walked + step >= wanted and step > 0 then
			local part = (wanted - walked) / step
			return { x = last.x + (point.x - last.x) * part, z = last.z + (point.z - last.z) * part }
		end
		walked, last = walked + step, point
	end
	return last
end

---For a leg that goes around something: the points where it leaves and arrives, and the way in between.
---Nil if it is about straight.
local function findGate(from, points, length, straight, rest)
	if length > 2.5 * GATE and length + rest > straight * DETOUR then
		return {
			out = pointAlong(from, points, GATE),
			into = pointAlong(from, points, length - GATE),
			between = length - 2 * GATE,
		}
	end
end

---Walks from one stop until the placement is in range.
---@return number walked
---@return { x: number, z: number } stop
local function walkTo(from, pos, range, gate)
	local walked = 0
	local dist = distance(from, pos)
	if dist <= range then
		return 0, from
	end
	if gate then
		walked = distance(from, gate.out) + gate.between
		from = gate.into
		dist = distance(from, pos)
		if dist <= range then
			return walked, from
		end
	end
	local part = (dist - range) / dist
	return walked + dist - range, { x = from.x + (pos.x - from.x) * part, z = from.z + (pos.z - from.z) * part }
end

---Splits off the sites that none of the builders can get to, and measures the way to the others.
---@return table[] reachable
---@return table[] unreachable
---@return table<table, number> approach path length to each reachable site, for the first group
local function checkReach(route, groups, budget, gates)
	local reachable, unreachable, approach = {}, {}, {}
	for _, site in ipairs(route) do
		local reached = false
		for i, group in ipairs(groups) do
			if not group.def.moveDef or not group.def.moveDef.id or not budget.take() then
				reached = true -- it flies, or there is no time left to find out
				break
			end
			local length, pathEnd, points = requestPath(group, group.pos, site.spot)
			if not length then
				reached = true -- no answer, for example as it is already in range
				break
			else
				local positions = placementsInRange(site, pathEnd, group.goalRadius + REACH_SLACK)
				if #positions > 0 then
					if i == 1 then
						local rest = distance(pathEnd, site.spot)
						approach[site] = length + rest
						gates.start[site] = findGate(group.pos, points, length, distance(group.pos, site.spot), rest)
					end
					if #positions < #site.positions then
						site.positions = positions
						site.placement = math.getClosestPosition(site.spot.x, site.spot.z, positions)
					end
					reached = true
					break
				end
			end
		end
		local list = reached and reachable or unreachable
		list[#list + 1] = site
	end
	return reachable, unreachable, approach
end

---Travel distances between sites; index 0 is the start. The shortest legs are asked for first, as they are
---the ones a good route uses. What the budget leaves out is estimated from the detours seen so far.
local function measureLegs(sites, group, approach, budget, gates)
	local legs, pairsByLength = { [0] = {} }, {}
	local straightSum, pathSum = 1, 1
	local function record(straight, length)
		straightSum, pathSum = straightSum + straight, pathSum + length
	end
	for i, site in ipairs(sites) do
		legs[i], gates[site] = {}, {}
		if approach[site] then
			legs[0][i] = approach[site]
			record(distance(group.pos, site.spot), approach[site])
		end
		for j = i + 1, #sites do
			pairsByLength[#pairsByLength + 1] = { i, j, distance(site.spot, sites[j].spot) }
		end
	end
	if group.def.moveDef and group.def.moveDef.id then
		table.sort(pairsByLength, function(a, b)
			return a[3] < b[3]
		end)
		for _, pair in ipairs(pairsByLength) do
			if not budget.take() then
				break
			end
			local siteA, siteB = sites[pair[1]], sites[pair[2]]
			local a, b = siteA.spot, siteB.spot
			local length, pathEnd, points = requestPath(group, a, b)
			if not length or distance(pathEnd, b) > group.goalRadius + REACH_SLACK then
				length, pathEnd, points = requestPath(group, b, a) -- an extractor on the first spot can block the way out
				a, b = b, a
				siteA, siteB = siteB, siteA
			end
			if length and distance(pathEnd, b) <= group.goalRadius + REACH_SLACK then
				local rest = distance(pathEnd, b)
				pair[4] = length + rest
				local gate = findGate(a, points, length, pair[3], rest)
				if gate then
					gates[siteA][siteB] = gate
					gates[siteB][siteA] = { out = gate.into, into = gate.out, between = gate.between }
				end
				record(pair[3], pair[4])
			end
		end
	end
	local detour = math.max(1, pathSum / straightSum)
	for i, site in ipairs(sites) do
		legs[0][i] = legs[0][i] or distance(group.pos, site.spot) * detour
	end
	for _, pair in ipairs(pairsByLength) do
		local length = pair[4] or pair[3] * detour
		legs[pair[1]][pair[2]], legs[pair[2]][pair[1]] = length, length
	end
	return legs
end

---Cost of visiting sites in this order: the sum of worth * time finished.
local function routeCost(order, legs, worth, speed, buildTime)
	local time, cost, from = 0, 0, 0
	for i = 1, #order do
		local to = order[i]
		time = time + legs[from][to] / speed + buildTime
		cost = cost + time * worth[to]
		from = to
	end
	return cost
end

---Best possible order, by working out the cheapest way to finish every subset of the sites from every site.
local function solveExact(count, legs, worth, speed, buildTime)
	local bit, total = {}, 2 ^ count - 1
	for i = 1, count do
		bit[i] = 2 ^ (i - 1)
	end
	local cost, nextSite = { [0] = {} }, {}
	for i = 0, count do
		cost[0][i] = 0
	end
	for set = 1, total do
		local members = {}
		local worthLeft = 0
		for i = 1, count do
			if math.floor(set / bit[i]) % 2 == 1 then
				members[#members + 1] = i
				worthLeft = worthLeft + worth[i]
			end
		end
		local setCost, setNext = {}, {}
		for from = 0, count do
			if from == 0 or math.floor(set / bit[from]) % 2 == 0 then
				local best, bestSite = math.huge, members[1]
				for _, to in ipairs(members) do
					-- everything still unbuilt waits for this leg
					local legCost = (legs[from][to] / speed + buildTime) * worthLeft
					local value = legCost + cost[set - bit[to]][to]
					if value < best then
						best, bestSite = value, to
					end
				end
				setCost[from], setNext[from] = best, bestSite
			end
		end
		cost[set], nextSite[set] = setCost, setNext
	end
	local order, set, from = {}, total, 0
	while set > 0 do
		local to = nextSite[set][from]
		order[#order + 1] = to
		set, from = set - bit[to], to
	end
	return order
end

---Greedy order on path distance, as a second starting point for the search.
local function greedyOrder(count, legs, worth)
	local order, used, from = {}, {}, 0
	for i = 1, count do
		local best, bestSite = math.huge, nil
		for to = 1, count do
			if not used[to] then
				local score = legs[from][to] * legs[from][to] / worth[to]
				if not bestSite or score < best then
					best, bestSite = score, to
				end
			end
		end
		order[i], used[bestSite], from = bestSite, true, bestSite
	end
	return order
end

---Moves runs of one to three sites elsewhere and reverses stretches, for as long as that helps.
local function improveOrder(order, evaluate, timer)
	local count, best = #order, evaluate(order)
	local improved = true
	while improved do
		improved = false
		for first = 1, count do
			if elapsedMs(timer) > SEARCH_BUDGET_MS then
				return order, best
			end
			for last = first + 1, count do
				local candidate = {}
				for i = 1, count do
					candidate[i] = (i >= first and i <= last) and order[first + last - i] or order[i]
				end
				local cost = evaluate(candidate)
				if cost < best * 0.99999 then
					order, best, improved = candidate, cost, true
				end
			end
			for length = 1, math.min(3, count - first) do
				local rest, run = {}, {}
				for i = 1, count do
					local list = (i >= first and i < first + length) and run or rest
					list[#list + 1] = order[i]
				end
				local bestCandidate
				for gap = 0, #rest do
					local candidate = {}
					for i = 1, gap do
						candidate[i] = rest[i]
					end
					for i = 1, length do
						candidate[gap + i] = run[i]
					end
					for i = gap + 1, #rest do
						candidate[length + i] = rest[i]
					end
					local cost = evaluate(candidate)
					if cost < best * 0.99999 then
						bestCandidate, best, improved = candidate, cost, true
					end
				end
				order = bestCandidate or order
			end
		end
	end
	return order, best
end

---Best order found, never worse than the one passed in (sites 1, 2, 3...).
---@param evaluate (fun(order: integer[]): number)? more precise cost than the legs give, to refine the order with
local function findOrder(count, legs, worth, speed, buildTime, evaluate)
	local isExact = not evaluate and count <= EXACT_MAX_SITES
	evaluate = evaluate or function(order)
		return routeCost(order, legs, worth, speed, buildTime)
	end
	local given = {}
	for i = 1, count do
		given[i] = i
	end
	local best, bestCost = given, evaluate(given)
	local start = count <= EXACT_MAX_SITES and solveExact(count, legs, worth, speed, buildTime)
		or greedyOrder(count, legs, worth)
	local candidates = { start }
	if not isExact then
		local timer = Spring.GetTimer()
		candidates[2] = improveOrder(evaluate(start) < bestCost and start or given, evaluate, timer)
	end
	for _, order in ipairs(candidates) do
		local cost = evaluate(order)
		if cost < bestCost * 0.99999 then -- on a tie, keep the order players know
			best, bestCost = order, cost
		end
	end
	return best, bestCost
end

local function newPathBudget()
	local queries, timer = 0, Spring.GetTimer()
	return {
		take = function()
			queries = queries + 1
			return queries <= MAX_PATH_QUERIES and elapsedMs(timer) <= PATH_BUDGET_MS
		end,
	}
end

---Builders for the area, with the range they can build the extractor from. Nil if there are none.
local function getBuilders(start, mex, shift)
	local groups, power = getBuilderGroups(start, mex, shift)
	if not groups[1] or power <= 0 then
		return
	end
	local mexRadius = getMexRadius(mex)
	for _, group in ipairs(groups) do
		group.range = group.def.buildDistance + mexRadius
		-- CBuilderCAI::MoveInBuildRange asks for a path that ends within 90% of build range
		group.goalRadius = 0.9 * group.range
	end
	return { groups = groups, main = groups[1], power = power }
end

---Reorders upstream's route for the earliest income. Sites no builder can get to go last.
local function planRoute(route, builders, mex)
	local main = builders.main
	local gates = { start = {} } -- by the site left and the site gone to
	local budget = newPathBudget()
	local sites, unreachable, approach = checkReach(route, builders.groups, budget, gates)
	if #sites == 0 then
		return route, gates
	end
	if #unreachable > 0 then
		Spring.Echo(
			string.format("Area Mex: your builders may not be able to reach %d of %d spots, queued last", #unreachable, #route)
		)
	end

	local planned = sites
	if #sites > 1 then
		local legs = measureLegs(sites, main, approach, budget, gates)
		local worth = {}
		for i, site in ipairs(sites) do
			worth[i] = site.spot.worth
		end
		local speed, buildTime = main.def.speed, UnitDefs[mex].buildTime / builders.power
		local range = main.range * STOP_RANGE
		-- The legs above run from center to center. This follows the builder from stop to stop instead, which
		-- makes a difference for spots that are not far apart compared to its build range.
		local function evaluate(order)
			local time, cost, stop, last = 0, 0, main.pos, gates.start
			for i = 1, #order do
				local site = sites[order[i]]
				local walked
				walked, stop = walkTo(stop, site.spot, range, last[site])
				time = time + walked / speed + buildTime
				cost, last = cost + time * site.spot.worth, gates[site]
			end
			return cost
		end
		local order = findOrder(#sites, legs, worth, speed, buildTime, evaluate)
		planned = {}
		for i, site in ipairs(order) do
			planned[i] = sites[site]
		end
	end
	for _, site in ipairs(unreachable) do
		planned[#planned + 1] = site
	end
	return planned, gates
end

--------------------------------------------------------------------------------
-- Placement on the spots
--
-- planPlacements below is upstream's: past the first extractor it assumes the builder walks to the middle of
-- each one. It really stops as soon as the extractor is in build range, and leaves for the next from there.
-- This part follows the builder from stop to stop, and picks placements that keep it close to its line.
--------------------------------------------------------------------------------

local DIRECTIONS = 24
local OFF_CENTER = 0.05 -- small cost per elmo off the spot's center, so placements only move for a reason

---Placements on the rim of a spot, one per direction, and the one nearest its center: those in between
---are never much better.
local function pickCandidates(site)
	if #site.positions <= DIRECTIONS then
		return site.positions
	end
	local furthest, candidates = {}, {}
	for _, pos in ipairs(site.positions) do
		local dx, dz = pos.x - site.spot.x, pos.z - site.spot.z
		local reach = dx * dx + dz * dz
		local direction = math.floor((math.atan2(dz, dx) / (2 * math.pi) + 0.5) * DIRECTIONS) % DIRECTIONS
		if not furthest[direction] or reach > furthest[direction].reach then
			furthest[direction] = { pos = pos, reach = reach }
		end
	end
	for direction = 0, DIRECTIONS - 1 do
		if furthest[direction] then
			candidates[#candidates + 1] = furthest[direction].pos
		end
	end
	candidates[#candidates + 1] = math.getClosestPosition(site.spot.x, site.spot.z, site.positions)
	return candidates
end

---Improves upstream's placements for the order they are in. Each leg counts for the worth still waiting on it.
---@return table[] commands
local function refinePlacements(route, commands, main, gatesBySite, mex, facing)
	local count = #route
	if count == 0 or #commands ~= count then
		return commands -- some spots had no room, keep what upstream made of it
	end
	local range = main.range * STOP_RANGE
	local gates = {}
	for i, site in ipairs(route) do
		local from = i == 1 and gatesBySite.start or gatesBySite[route[i - 1]]
		gates[i] = from and from[site]
	end
	local waiting = {}
	for i = count, 1, -1 do
		waiting[i] = (waiting[i + 1] or 0) + route[i].spot.worth
	end
	local function offCenter(i, pos)
		return distance(pos, route[i].spot) * OFF_CENTER * waiting[i]
	end
	local function routeWalk(placements)
		local cost, from = 0, main.pos
		for i = 1, count do
			local walked, stop = walkTo(from, placements[i], range, gates[i])
			cost = cost + walked * waiting[i] + offCenter(i, placements[i])
			from = stop
		end
		return cost
	end

	local given = {}
	for i, site in ipairs(route) do
		given[i] = site.placement
	end

	-- Cheapest way to have built up to each candidate, one spot at a time
	local states = { { cost = 0, stop = main.pos } }
	for i, site in ipairs(route) do
		local nextStates = {}
		for _, pos in ipairs(pickCandidates(site)) do
			local best
			for _, state in ipairs(states) do
				local walked, stop = walkTo(state.stop, pos, range, gates[i])
				local cost = state.cost + walked * waiting[i]
				if not best or cost < best.cost then
					best = { cost = cost, stop = stop, pos = pos, previous = state }
				end
			end
			best.cost = best.cost + offCenter(i, pos)
			nextStates[#nextStates + 1] = best
		end
		states = nextStates
	end
	local state = states[1]
	for _, other in ipairs(states) do
		if other.cost < state.cost then
			state = other
		end
	end
	local chosen = {}
	for i = count, 1, -1 do
		chosen[i], state = state.pos, state.previous
	end

	-- Neighboring spots can leave too little room for both: those keep, or go back to, upstream's placement,
	-- which has none overlapping. Repeated, as going back can get in the way of the next one.
	local def = UnitDefs[mex]
	local width, depth = def.xsize * Game.squareSize, def.zsize * Game.squareSize
	if facing % 2 == 1 then
		width, depth = depth, width
	end
	local function overlaps(a, b)
		return math.abs(a.x - b.x) < width and math.abs(a.z - b.z) < depth
	end
	local changed = true
	while changed do
		changed = false
		for i = 1, count do
			for j = i + 1, count do
				local reverted = chosen[i] == given[i] and chosen[j] == given[j]
				if not reverted and overlaps(chosen[i], chosen[j]) then
					chosen[i], chosen[j], changed = given[i], given[j], true
				end
			end
		end
	end

	if routeWalk(chosen) >= routeWalk(given) then
		return commands
	end
	for i, pos in ipairs(chosen) do
		local command = commands[i]
		command[2], command[3], command[4] = pos.x, pos.y, pos.z
	end
	return commands
end

--------------------------------------------------------------------------------
-- End of route and placement planning
--------------------------------------------------------------------------------

local function nearbyPlacements(route, site, count, width, depth)
	local neighbors = {}
	for i = 1, count do
		local other = route[i]
		local pos = other.placement
		if
			other ~= site
			and pos
			and math.abs(site.spot.x - pos.x) < Game.extractorRadius + width
			and math.abs(site.spot.z - pos.z) < Game.extractorRadius + depth
		then
			neighbors[#neighbors + 1] = pos
		end
	end
	return neighbors
end

local function overlapsPlacement(pos, neighbors, width, depth)
	for _, other in ipairs(neighbors) do
		if math.abs(pos.x - other.x) < width and math.abs(pos.z - other.z) < depth then
			return true
		end
	end
	return false
end

local function setRemainingDistances(site, following)
	local dx, dz = following.spot.x - site.spot.x, following.spot.z - site.spot.z
	local length = math.max(1, math.sqrt(dx * dx + dz * dz))
	local ux, uz = dx / length, dz / length
	-- Project onto the leg between spot centers to get a lower bound for each remaining route.
	local candidates = {}
	for k, pos in ipairs(following.positions) do
		local tail = following.remaining[k] or 0
		local projection = (pos.x - site.spot.x) * ux + (pos.z - site.spot.z) * uz
		candidates[k] = { pos = pos, tail = tail, bound = projection + tail }
	end
	table.sort(candidates, function(a, b)
		return a.bound < b.bound
	end)
	for j, pos in ipairs(site.positions) do
		local projection = (pos.x - site.spot.x) * ux + (pos.z - site.spot.z) * uz
		local best = math.huge
		for _, candidate in ipairs(candidates) do
			if candidate.bound - projection > best + 1e-7 then
				break
			end
			best = math.min(best, distance(pos, candidate.pos) + candidate.tail)
		end
		site.remaining[j] = best
	end
end

-- Estimate the first stop and departure on flat ground. The engine can start building
-- as soon as the builder is in range, leaving it short of the extractor's center.
local function firstPlacementCost(start, pos, following, range)
	local dist = distance(start, pos)
	local approach = math.max(0, dist - range)
	local stop = start
	if approach > 0 then
		local fraction = approach / dist
		stop = { x = start.x + (pos.x - start.x) * fraction, z = start.z + (pos.z - start.z) * fraction }
	end
	if not following then
		return approach, stop
	end
	local tail = math.huge
	for j, candidate in ipairs(following.positions) do
		tail = math.min(tail, math.max(0, distance(stop, candidate) - range) + (following.remaining[j] or 0))
	end
	return approach + tail, stop
end

---@param start { x: number, z: number, unitID: UnitID? }
---@param mex UnitDefID
local function planPlacements(route, start, mex, facing)
	local def = UnitDefs[mex]
	if not def then
		return {}
	end
	local builderDefID ---@type UnitDefID?
	if start.unitID then
		builderDefID = Spring.GetUnitDefID(start.unitID)
	end
	local builderDef = builderDefID and UnitDefs[builderDefID] ---@type { buildDistance: number }?
	local range = 0.0
	if builderDef then
		local radius = def.buildeeBuildRadius or -1
		if radius < 0 then
			local dimensions = Spring.GetUnitDefDimensions(mex)
			radius = dimensions and dimensions.radius or 0
		end
		range = builderDef.buildDistance + radius
	end

	-- Work backwards: each candidate stores the shortest remaining distance through the ordered spots.
	for i = #route - 1, range > 0 and 2 or 1, -1 do
		setRemainingDistances(route[i], route[i + 1])
	end
	local width, depth = def.xsize * Game.squareSize, def.zsize * Game.squareSize
	if facing % 2 == 1 then
		width, depth = depth, width
	end
	-- Reserve fixed placements before flexible ones, preserving route order within each group.
	local reservations = {}
	for _, site in ipairs(route) do
		if #site.positions == 1 then
			reservations[#reservations + 1] = site
		end
	end
	for _, site in ipairs(route) do
		if #site.positions > 1 then
			reservations[#reservations + 1] = site
		end
	end
	for i, site in ipairs(reservations) do
		local neighbors = nearbyPlacements(reservations, site, i - 1, width, depth)
		if overlapsPlacement(site.placement, neighbors, width, depth) then
			site.placement = nil
			local best = math.huge
			for _, pos in ipairs(site.positions) do
				local dist = distance(site.spot, pos)
				if dist < best and not overlapsPlacement(pos, neighbors, width, depth) then
					site.placement, best = pos, dist
				end
			end
		end
	end

	local commands, from = {}, start
	for i, site in ipairs(route) do
		local neighbors = nearbyPlacements(route, site, #route, width, depth)
		local best ---@type { x: number, y: number, z: number }?
		local bestCost = math.huge ---@type number
		local bestStop = nil
		for j, pos in ipairs(site.positions) do
			local cost, stop
			if i == 1 and range > 0 then
				cost, stop = firstPlacementCost(from, pos, route[2], range)
			else
				local approach = math.max(0, distance(from, pos) - (i == 2 and range or 0))
				cost = approach + (site.remaining[j] or 0)
			end
			if
				(cost < bestCost or (cost == bestCost and pos == site.placement))
				and not overlapsPlacement(pos, neighbors, width, depth)
			then
				best, bestCost, bestStop = pos, cost, stop
			end
		end
		site.placement = best
		if best then
			commands[#commands + 1] = { mex, best.x, best.y, best.z, facing, site.owner }
			from = bestStop or best
		end
	end
	return commands
end

local function getSelectedBuilderIDs()
	local builders = {}
	for i = 1, #selectedUnits do
		local unitID = selectedUnits[i]
		if mexConstructors[unitID] then
			builders[#builders + 1] = unitID
		end
	end
	return builders
end

---@return BuildingInfo[]
local function mapCommandsToBuildingInfos(cmds)
	local buildings = {}
	for i = 1, #cmds do
		local cmd = cmds[i]
		---@type BuildingInfo
		local buildingInfo = {}
		buildingInfo.unitDefID = cmd[1]
		buildingInfo.position = { cmd[2], cmd[3], cmd[4] }
		buildingInfo.facing = cmd[5]
		buildings[#buildings + 1] = buildingInfo
	end
	return buildings
end

local function buildArea(cmdX, cmdZ, cmdRadius, mex, shift)
	local start = getAvgPositionOfValidBuilders(selectedUnits, mexConstructors, mex, shift)
	if not start then
		return
	end
	local spots = getAreaSpots(cmdX, cmdZ, cmdRadius)

	local facing = Spring.GetBuildFacing() or 1
	local route = orderSpots(spots, start, mex, facing, shift)
	local builders = Spring.RequestPath and getBuilders(start, mex, shift)
	local gates
	if builders then
		route, gates = planRoute(route, builders, mex)
	end
	local sortedCmds = planPlacements(route, start, mex, facing)
	if builders then
		sortedCmds = refinePlacements(route, sortedCmds, builders.main, gates, mex, facing)
	end

	local isBuildSplitActive = WG.build_split and WG.build_split.isActive()
	if shift and isBuildSplitActive and #sortedCmds > 0 then
		WG.build_split.splitBuildings(getSelectedBuilderIDs(), mapCommandsToBuildingInfos(sortedCmds), { "shift" })
	else
		WG.resource_spot_builder.ApplyPreviewCmds(sortedCmds, mexConstructors, shift)
	end
end

function widget:Initialize()
	if not WG.resource_spot_builder or not WG.resource_spot_finder then
		Spring.Echo("Area Mex: the mex/geo resource spot API is missing, disabling")
		widgetHandler:RemoveWidget()
		return
	end

	metalSpots = WG.resource_spot_finder.metalSpotsList
	metalMap = WG.resource_spot_finder.isMetalMap
	mexBuildings = WG.resource_spot_builder.GetMexBuildings()
	mexConstructors = WG.resource_spot_builder.GetMexConstructors()

	WG.areamex = {}
	WG.areamex.setAreaMexType = setAreaMexType
	WG.areamex.findOrder = findOrder -- for tests
end

function widget:Shutdown()
	WG.areamex = nil
end

function widget:CommandNotify(id, params, options)
	if id ~= CMD_AREA_MEX then
		return
	end

	local cmdX, _, cmdZ, cmdRadius = params[1], params[2], params[3], params[4]
	if not cmdRadius or cmdRadius <= 0 then
		return true
	end

	-- the picked type can be left over from another selection that could build it
	local mex = selectedMex
	if not mex or not getAvgPositionOfValidBuilders(selectedUnits, mexConstructors, mex, false) then
		mex = WG.resource_spot_builder.GetBestExtractorFromBuilders(selectedUnits, mexConstructors, mexBuildings)
	end

	buildArea(cmdX, cmdZ, cmdRadius, mex, options.shift)

	-- with shift the command stays active, and the picked type with it
	if not options.shift then
		selectedMex = nil
		if WG.gridmenu then
			WG.gridmenu.clearCategory()
		end
	end
	return true
end

-- Adjust map view mode as needed
function widget:Update(dt)
	local _, cmd, _ = spGetActiveCommand()
	-- drop the picked mex type when the command is cancelled; only on leaving it, as the menus set the type
	-- before they activate the command
	local isActive = cmd == CMD_AREA_MEX
	if wasActive and not isActive then
		selectedMex = nil
	end
	wasActive = isActive

	if isActive then
		if spGetMapDrawMode() ~= "metal" then
			if Spring.GetMapDrawMode() == "los" then
				retoggleLos = true
			end
			spSendCommands("ShowMetalMap")
			toggledMetal = true
		end
	else
		if toggledMetal then
			spSendCommands("ShowStandard")
			if retoggleLos then
				Spring.SendCommands("togglelos")
				retoggleLos = nil
			end
			toggledMetal = false
		end
	end
end

function widget:SelectionChanged(sel)
	selectedUnits = sel
end

function widget:CommandsChanged()
	if not metalMap then
		if selectedUnits and #selectedUnits > 0 then
			local customCommands = widgetHandler.customCommands
			for i = 1, #selectedUnits do
				if WG.resource_spot_builder and WG.resource_spot_builder.GetMexConstructors()[selectedUnits[i]] then
					customCommands[#customCommands + 1] = {
						id = CMD_AREA_MEX,
						type = CMDTYPE.ICON_AREA,
						tooltip = "Define an area (with metal spots in it) to make metal extractors in",
						name = "Mex",
						cursor = "areamex",
						action = "areamex",
					}
					return
				end
			end
		end
	end
end
