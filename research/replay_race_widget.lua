-- Research tool, not for players. Races the mex paths in cases.lua, taken from replays: the orders the
-- player gave, BAR's area mex and ours, for the same builder, start and spots. Built on race_widget.lua.
-- Checks the route search against brute force, then races BAR's own area
-- mex against ours: same map, same spawned builder, same circle, one after the other, timing every mex.
function widget:GetInfo()
	return { name = "Area Mex Replay Race", desc = "", author = "", date = "", license = "GPL", layer = 9999, enabled = true }
end

local MAX_FRAMES = 30 * 900
local out, thread, spots
local versions, testBuilders = {}, {}
local finished = {}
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
	env.finder = setmetatable({}, { __index = WG.resource_spot_finder })
	env.WG = setmetatable({ resource_spot_builder = builderApi, resource_spot_finder = env.finder }, { __index = WG })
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
			return isMex(def) or testBuilders[def.name]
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
local function run(which, builderName, start, params, expected, case)
	local unit = spawn(builderName, start)
	finished = {}
	local timer = Spring.GetTimer()
	local function give()
		if which == "player" then
			for i, o in ipairs(case.orders) do
				Spring.GiveOrderToUnit(unit, -UnitDefNames[case.mex].id, { o[1], Spring.GetGroundHeight(o[1], o[2]), o[2], o[3] }, i > 1 and { "shift" } or {})
			end
		else
			versions[which]:SelectionChanged({ unit })
			versions[which]:CommandNotify(GameCMD.AREA_MEX, params, { shift = false })
		end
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

local function main()
	wait(30)
	-- a slice of the cases can be picked, to spread them over several runs
	local cases, from, to = VFS.Include("LuaUI/Widgets/cases.lua")
	Spring.SendCommands("cheat 1", "globallos", "setmaxspeed 60", "setminspeed 60")
	wait(30)
	spots = WG.resource_spot_finder.metalSpotsList
	versions.upstream = load("LuaUI/Widgets/cmd_area_mex.lua", VFS.ZIP)
	versions.ours = load("LuaUI/Widgets/cmd_area_mex_pathing.lua", VFS.RAW)
	local everything = { Game.mapSizeX / 2, 0, Game.mapSizeZ / 2, Game.mapSizeX + Game.mapSizeZ }
	for number = from or 1, math.min(to or #cases, #cases) do
		local case = cases[number]
		local wanted, playerPlan, safe = {}, {}, isSafe(case)
		for i, o in ipairs(case.orders) do
			local spot = nearestSpot(o[1], o[2])
			wanted[i], playerPlan[i] = spots[spot], spot
			safe = safe and isSafe(spots[spot]) and dist(spots[spot], { x = o[1], z = o[2] }) < 200
		end
		if not safe then
			log("SKIPPED\t%d\t%s", number, case.game)
		else
			testBuilders[case.builder] = true
			for _, name in ipairs({ "upstream", "ours" }) do
				versions[name].finder.metalSpotsList = wanted
				versions[name]:Initialize()
			end
			finished = {}
			local start = { x = case.x, z = case.z }
			local unit = spawn(case.builder, start)
			local planA, planB = plan("upstream", { unit }, everything), plan("ours", { unit }, everything)
			cleanUp()
			local turns = ({ { "player", "upstream", "ours" }, { "ours", "player", "upstream" }, { "upstream", "ours", "player" } })[number % 3 + 1]
			local r = {}
			for _, which in ipairs(turns) do
				r[which] = run(which, case.builder, start, everything, #wanted, case)
			end
			local p, a, b = r.player, r.upstream, r.ours
			log("PATH\t%s\t%s\t%d\t%d\t%d\t%d\t%.0f\t%.0f\t%.0f\t%.1f\t%.1f\t%.1f\t%s\t%s\t%s", case.game, case.builder, #wanted, p.built, a.built, b.built, p.cost, a.cost, b.cost, p.last, a.last, b.last, table.concat(playerPlan, " "), planA, planB)
		end
	end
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
		out = assert(io.open("LuaUI/Config/replayrace.txt", "w"))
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
