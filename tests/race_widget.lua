-- In-engine test, not for players. Checks the route search against brute force, then races BAR's own area
-- mex against ours: same map, same spawned builder, same circle, one after the other, timing every mex.
function widget:GetInfo()
	return { name = "Area Mex Race", desc = "", author = "", date = "", license = "GPL", layer = 9999, enabled = true }
end

local RACES, MAX_FRAMES, MAX_SECONDS = 12, 30 * 600, 100
local MIN_SPOTS, MAX_SPOTS = 3, 9
local RADII = { 600, 900, 1300, 1800 }
local out, thread, spots
local versions = {}
local TEST_BUILDERS = { armck = true, armcv = true, armca = true, armack = true, armch = true, armbeaver = true, armcs = true }
local finished = {}
local seed = 7

local function random(n) -- products must stay below 2^24, engine Lua numbers are 32-bit floats
	seed = (seed * 171) % 30269
	return seed % n + 1
end

local function log(...)
	out:write(string.format(...), "\n")
	out:flush()
end

local function wait(frames)
	for _ = 1, frames do
		coroutine.yield()
	end
end

-- Orders and cheats arrive a network round trip later, which is many frames at high speed.
-- Much above 80x the server runs ahead of the client and orders wait behind the backlog for seconds.
local function waitUntil(check, seconds)
	local timer = Spring.GetTimer()
	while not check() do
		if Spring.DiffTimers(Spring.GetTimer(), timer, true) > (seconds or 3) * 1000 then
			return false
		end
		coroutine.yield()
	end
	return true
end

local function dist(a, b)
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

---The idle enemy commander shoots builders that come close.
local function isSafe(spot)
	for _, id in ipairs(Spring.GetUnitsInCylinder(spot.x, spot.z, 700)) do
		local team = Spring.GetUnitTeam(id)
		if team ~= Spring.GetMyTeamID() and team ~= Spring.GetGaiaTeamID() then
			return false
		end
	end
	return true
end

local function testSearch()
	local function cost(order, legs, worth)
		local time, sum, from = 0, 0, 0
		for _, to in ipairs(order) do
			time = time + legs[from][to] / 36 + 20
			sum, from = sum + time * worth[to], to
		end
		return sum
	end
	local function bruteForce(n, legs, worth)
		local best = math.huge
		local function permute(order, used)
			if #order == n then
				best = math.min(best, cost(order, legs, worth))
				return
			end
			for i = 1, n do
				if not used[i] then
					used[i], order[#order + 1] = true, i
					permute(order, used)
					used[i], order[#order] = nil, nil
				end
			end
		end
		permute({}, {})
		return best
	end
	local function case(n)
		local points, legs, worth = {}, {}, {}
		for i = 0, n do
			points[i], worth[i], legs[i] = { x = random(3000), z = random(3000) }, random(4), {}
		end
		for i = 0, n do
			for j = 1, n do
				legs[i][j] = dist(points[i], points[j]) * (1 + ((i + j) % 3) / 4)
			end
		end
		return legs, worth
	end
	local function isPermutation(order, n)
		local seen = {}
		for _, i in ipairs(order) do
			seen[i] = true
		end
		for i = 1, n do
			if not seen[i] then
				return false
			end
		end
		return #order == n
	end
	local bad = 0
	for k = 1, 60 do
		local n = 2 + k % 5
		local legs, worth = case(n)
		local order = versions.ours.findOrder(n, legs, worth, 36, 20)
		if not isPermutation(order, n) or cost(order, legs, worth) > bruteForce(n, legs, worth) * 1.0001 then
			bad = bad + 1
		end
	end
	log("SEARCH\texact matches brute force\t%d of 60", 60 - bad)
	for _, n in ipairs({ 9, 12, 20, 40, 100 }) do
		local legs, worth = case(n)
		local given = {}
		for i = 1, n do
			given[i] = i
		end
		local timer = Spring.GetTimer()
		local order = versions.ours.findOrder(n, legs, worth, 36, 20)
		local ms = Spring.DiffTimers(Spring.GetTimer(), timer, true)
		log("SEARCH\tn=%d\tvalid=%s\tcost vs given %.2f\t%d ms", n, tostring(isPermutation(order, n)), cost(order, legs, worth) / cost(given, legs, worth), ms)
	end
end

---Loads an area mex widget into its own environment, to call it directly. (Orders given from Lua do not
---go through CommandNotify, so this is how both versions are driven.)
local function load(path, mode, centered)
	local env = {}
	env.widget = env
	env.widgetHandler = { customCommands = {}, RemoveWidget = function() end }
	local builderApi = setmetatable({
		ApplyPreviewCmds = function(cmds, ...)
			env.lastCmds = cmds
			if not env.dryRun then
				WG.resource_spot_builder.ApplyPreviewCmds(cmds, ...)
			end
		end,
		GetExtractorBuildOptions = function(spot, ...)
			local positions, owner = WG.resource_spot_builder.GetExtractorBuildOptions(spot, ...)
			if centered and positions and positions[1] then
				positions = { math.getClosestPosition(spot.x, spot.z, positions) }
			end
			return positions, owner
		end,
	}, { __index = WG.resource_spot_builder })
	env.WG = setmetatable({ resource_spot_builder = builderApi }, { __index = WG })
	setmetatable(env, { __index = getfenv(1) })
	VFS.Include(path, env, mode)
	env:Initialize()
	return env
end

local function myUnits(filter)
	local list = {}
	for _, id in ipairs(Spring.GetTeamUnits(Spring.GetMyTeamID())) do
		if filter(UnitDefs[Spring.GetUnitDefID(id)]) then
			list[#list + 1] = id
		end
	end
	return list
end

local function isMex(def)
	return def.extractsMetal > 0
end

local function hasOrders(unit) -- GetUnitCommandCount was seen returning 0 with orders in the queue
	return #(Spring.GetUnitCommands(unit, 1) or {}) > 0
end

local function nearestSpot(x, z)
	local best, bestDist = 1, math.huge
	for i, spot in ipairs(spots) do
		local d = dist({ x = x, z = z }, spot)
		if d < bestDist then
			best, bestDist = i, d
		end
	end
	return best
end

local function spawn(builderName, start)
	local function isBuilder(def)
		return def.name == builderName
	end
	Spring.SendCommands(string.format("give 1 %s %d @%d,%d,%d", builderName, Spring.GetMyTeamID(), start.x, Spring.GetGroundHeight(start.x, start.z), start.z))
	waitUntil(function()
		return myUnits(isBuilder)[1]
	end)
	local unit = myUnits(isBuilder)[1] or error("no builder")
	Spring.SelectUnitArray({ unit })
	wait(10)
	return unit
end

---Order of spots a version would visit, without giving the orders.
local function plan(which, units, params, shift)
	local version = versions[which]
	version.dryRun, version.lastCmds = true, {}
	version:SelectionChanged(units)
	version:CommandNotify(GameCMD.AREA_MEX, params, { shift = shift or false })
	version.dryRun = false
	local order = {}
	for i, cmd in ipairs(version.lastCmds) do
		order[i] = nearestSpot(cmd[2], cmd[4])
	end
	return table.concat(order, " "), order
end

local function cleanUp()
	local function leftovers()
		return myUnits(function(def)
			return isMex(def) or TEST_BUILDERS[def.name]
		end)
	end
	-- By order, as repeated "remove" cheats were lost.
	for _, id in ipairs(leftovers()) do
		Spring.GiveOrderToUnit(id, CMD.SELFD, {}, {})
	end
	if not waitUntil(function()
		return #leftovers() == 0
	end, 15) then
		error("cleanup failed")
	end
	wait(10)
	-- Builders reclaim what is in the way first, so a wreck costs the next run up to 20 seconds
	Spring.SendCommands("luarules clearwrecks")
	local function countWrecks()
		local count = 0
		for _, id in ipairs(Spring.GetAllFeatures()) do
			local category = FeatureDefs[Spring.GetFeatureDefID(id)].customParams.category
			count = count + ((category == "corpses" or category == "heaps") and 1 or 0)
		end
		return count
	end
	if not waitUntil(function()
		return countWrecks() == 0
	end) then
		log("WARNING\t%d wrecks left behind", countWrecks())
	end
end

---@return table result cost is the sum of worth * seconds until finished
local function run(which, builderName, start, params, expected)
	local unit = spawn(builderName, start)
	finished = {}
	local timer = Spring.GetTimer()
	local function give()
		versions[which]:SelectionChanged({ unit })
		versions[which]:CommandNotify(GameCMD.AREA_MEX, params, { shift = false })
	end
	give()
	local ms = Spring.DiffTimers(Spring.GetTimer(), timer, true)
	local function arrived()
		return hasOrders(unit)
	end
	if not waitUntil(arrived) then
		give() -- orders are lost now and then
		waitUntil(arrived)
	end
	local begin = Spring.GetGameFrame()
	if not hasOrders(unit) then
		log("WARNING\tno orders arrived")
		cleanUp()
		return { cost = 0, last = 0, built = 0, ms = 0, where = "none" }
	end
	while #finished < expected and Spring.GetGameFrame() - begin < MAX_FRAMES do
		wait(5)
		if not hasOrders(unit) then
			wait(30)
			break
		end
	end
	local cost, last = 0, 0
	for _, f in ipairs(finished) do
		last = (f.frame - begin) / 30
		cost = cost + spots[nearestSpot(f.x, f.z)].worth * last
	end
	local where = Spring.ValidUnitID(unit) and string.format("%d,%d", (Spring.GetUnitPosition(unit)), (select(3, Spring.GetUnitPosition(unit)))) or "dead"
	cleanUp()
	return { cost = cost, last = last, built = #finished, ms = ms, where = where }
end

---Situations the races do not cover: both versions must order the same set of spots.
local function testSituations()
	local function check(name, units, params, shift)
		local timer = Spring.GetTimer()
		local _, theirs = plan("upstream", units, params, shift)
		local middle = Spring.GetTimer()
		local _, ours = plan("ours", units, params, shift)
		local last = Spring.GetTimer()
		-- mexes spawned off the build grid cannot be upgraded by either version, so compare with BAR's count
		local cmds, illegal, overlapping = versions.ours.lastCmds, 0, 0
		for _, a in ipairs(versions.upstream.lastCmds) do
			illegal = illegal - (Spring.TestBuildOrder(a[1], a[2], a[3], a[4], a[5]) == 0 and 1 or 0)
		end
		for i, a in ipairs(cmds) do
			if Spring.TestBuildOrder(a[1], a[2], a[3], a[4], a[5]) == 0 then
				illegal = illegal + 1
			end
			local def = UnitDefs[a[1]]
			for j = i + 1, #cmds do
				if math.abs(a[2] - cmds[j][2]) < def.xsize * 8 and math.abs(a[4] - cmds[j][4]) < def.zsize * 8 then
					overlapping = overlapping + 1
				end
			end
		end
		if illegal > 0 or overlapping > 0 then
			log("ERROR\t%s: %d more illegal and %d overlapping placements", name, illegal, overlapping)
		end
		-- ours leaves out what cannot be reached, and gives several kinds of builders their own orders directly
		local known, extra = {}, 0
		for _, spot in ipairs(theirs) do
			known[spot] = true
		end
		for _, spot in ipairs(ours) do
			extra = extra + (known[spot] and 0 or 1)
		end
		local queues = {}
		if #units > 1 then
			waitUntil(function()
				return hasOrders(units[1]) or hasOrders(units[2])
			end)
			for i, id in ipairs(units) do
				queues[i] = UnitDefs[Spring.GetUnitDefID(id)].name .. " " .. #(Spring.GetUnitCommands(id, -1) or {})
				Spring.GiveOrderToUnit(id, CMD.STOP, {}, {})
			end
			wait(30)
		end
		log("CASE\t%s\t%s\t%d of BAR's %d spots\t%s\tms %d vs %d", name, extra == 0 and "ok" or "OTHER SPOTS", #ours, #theirs, table.concat(queues, ", "), Spring.DiffTimers(middle, timer, true), Spring.DiffTimers(last, middle, true))
	end
	local center = spots[random(#spots)]
	local area = { center.x, 0, center.z, 1500 }
	local everything = { Game.mapSizeX / 2, 0, Game.mapSizeZ / 2, Game.mapSizeX + Game.mapSizeZ }
	local home = spots[random(#spots)]
	local bot = spawn("armck", home)
	check("bot", { bot }, area)
	check("whole map", { bot }, everything)
	check("empty area", { bot }, { 0, 0, 0, 1 })
	local far = spots[random(#spots)]
	Spring.GiveOrderToUnit(bot, CMD.MOVE, { far.x, 0, far.z }, {})
	waitUntil(function()
		return hasOrders(bot)
	end)
	check("after a queued move", { bot }, area, true)
	local vehicle, plane = spawn("armcv", spots[random(#spots)]), spawn("armca", home)
	check("bot and vehicle", { bot, vehicle }, area)
	check("plane", { plane }, area)
	check("bot, vehicle and plane", { bot, vehicle, plane }, area)
	-- every other kind of constructor, on land and in the water, for the whole map
	for _, name in ipairs({ "armcv", "armch", "armbeaver", "armcs" }) do
		local dry, wet = home, nil
		for _, spot in ipairs(spots) do
			if Spring.GetGroundHeight(spot.x, spot.z) < -20 then
				wet = wet or spot
			end
		end
		if name ~= "armcs" or wet then
			check(name, { spawn(name, name == "armcs" and wet or dry) }, everything)
		end
	end
	-- half of the area already has basic extractors to upgrade
	local advanced, given = spawn("armack", home), 0
	for i, spot in ipairs(spots) do
		if i % 2 == 0 and dist(spot, center) < area[4] then
			given = given + 1
			Spring.SendCommands(string.format("give 1 armmex %d @%d,%d,%d", Spring.GetMyTeamID(), spot.x, spot.y or 0, spot.z))
			waitUntil(function()
				return #myUnits(isMex) >= given
			end)
		end
	end
	check(string.format("advanced bot, %d upgrades", #myUnits(isMex)), { advanced }, area)
	cleanUp()
end

local function main()
	wait(30)
	Spring.SendCommands("cheat 1", "globallos", "setmaxspeed 60", "setminspeed 60")
	wait(30)
	spots = WG.resource_spot_finder.metalSpotsList
	versions.upstream = load("LuaUI/Widgets/cmd_area_mex.lua", VFS.ZIP)
	-- as area mex was before it chose placements, until December 2026
	versions.centered = load("LuaUI/Widgets/cmd_area_mex.lua", VFS.ZIP, true)
	versions.ours = load("LuaUI/Widgets/cmd_area_mex_pathing.lua", VFS.RAW)
	testSearch()
	testSituations()
	local races, sameOrder, planned, tries = 0, 0, 0, 0
	local timer = Spring.GetTimer()
	while races < RACES and tries < 400 and Spring.DiffTimers(Spring.GetTimer(), timer, true) < MAX_SECONDS * 1000 do
		tries = tries + 1
		local center, radius = spots[random(#spots)], RADII[random(#RADII)]
		local inside, near, safe = 0, {}, true
		for _, s in ipairs(spots) do
			local d = dist(s, center)
			if d < radius then
				inside = inside + 1
				safe = safe and isSafe(s)
			elseif d < 2 * radius and isSafe(s) then
				near[#near + 1] = s
			end
		end
		if safe and inside >= MIN_SPOTS and inside <= MAX_SPOTS and #near > 0 then
			local start = near[random(#near)]
			local builder = tries % 2 == 0 and "armck" or "armcv"
			local params = { center.x, Spring.GetGroundHeight(center.x, center.z), center.z, radius }
			finished = {}
			local unit = spawn(builder, start)
			local planA, planB = plan("upstream", { unit }, params), plan("ours", { unit }, params)
			cleanUp()
			planned = planned + 1
			-- with the same order, only the placements differ
			if planA ~= "" then
				races = races + 1
				sameOrder = sameOrder + (planA == planB and 1 or 0)
				local result = {}
				local turns = ({ { "upstream", "ours", "centered" }, { "ours", "centered", "upstream" }, { "centered", "upstream", "ours" } })[races % 3 + 1]
				for _, which in ipairs(turns) do
					result[which] = run(which, builder, start, params, inside)
				end
				local a, b, c = result.upstream, result.ours, result.centered
				log("RACE\t%s\t%d\t%s\t%d\t%d\t%.0f\t%.0f\t%.1f\t%.1f\t%d\t%d\t%s\t%s\t%s\t%s\t%d\t%.0f\t%.1f", builder, inside, planA == planB and "same" or "differs", a.built, b.built, a.cost, b.cost, a.last, b.last, a.ms, b.ms, planA, planB, a.where, b.where, c.built, c.cost, c.last)
			end
		end
	end
	log("PLANNED\t%d areas, %d raced, %d of those in the same order", planned, races, sameOrder)
	log("END")
	out:close()
	Spring.SendCommands("quitforce")
end

function widget:UnitFinished(unitID, unitDefID, unitTeam)
	if unitTeam == Spring.GetMyTeamID() and isMex(UnitDefs[unitDefID]) then
		local x, _, z = Spring.GetUnitPosition(unitID)
		finished[#finished + 1] = { x = x, z = z, frame = Spring.GetGameFrame() }
	end
end

function widget:GameFrame()
	if not out then
		out = assert(io.open("LuaUI/Config/race.txt", "w"))
		thread = coroutine.create(main)
	end
	if coroutine.status(thread) == "suspended" then
		local ok, err = coroutine.resume(thread)
		if not ok then
			log("ERROR\t%s", tostring(err))
			Spring.SendCommands("quitforce")
		end
	end
end
