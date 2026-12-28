-- Research probe, not the widget. Samples area mex commands on the loaded map, writes the engine's path
-- length between every pair of spots each one needs, then quits. One area per frame: asking for every
-- pair on a 375-spot map in one frame hangs the engine, and paths are only freed by garbage collection.
function widget:GetInfo()
	return { name = "Area Mex Probe", desc = "", author = "", date = "", license = "GPL", layer = 9999, enabled = true }
end

local AREAS, MIN_SPOTS, MAX_SPOTS = 40, 3, 9
local RADII = { 600, 900, 1300, 1800 }
local out, spots, units
local areas, tries = 0, 0
local seed = 1

-- Own generator, so runs repeat. Engine Lua numbers are 32-bit floats: products must stay below 2^24.
local function random(n)
	seed = (seed * 171) % 30269
	return seed % n + 1
end

local function dist(a, b)
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

local function path(unit, a, b)
	local p = Spring.RequestPath(unit.move, a.x, Spring.GetGroundHeight(a.x, a.z), a.z, b.x, Spring.GetGroundHeight(b.x, b.z), b.z, unit.goal)
	local points = p and p:GetPathWayPoints()
	if not points or #points == 0 then
		return -1, -1
	end
	local length, last = 0, a
	for _, q in ipairs(points) do
		local point = { x = q[1], z = q[3] }
		length, last = length + dist(last, point), point
	end
	return length, dist(last, b)
end

local function sample()
	local center, radius = spots[random(#spots)], RADII[random(#RADII)]
	local inside, near = {}, {}
	for i, s in ipairs(spots) do
		local d = dist(s, center)
		if d < radius then
			inside[#inside + 1] = i
		elseif d < 2.5 * radius then
			near[#near + 1] = i
		end
	end
	if #inside < MIN_SPOTS or #inside > MAX_SPOTS or #near == 0 then
		return
	end
	local start = near[random(#near)] -- as if the builder had just finished a mex nearby
	areas = areas + 1
	for _, unit in ipairs(units) do
		local lines, n = {}, 0
		local timer = Spring.GetTimer()
		for _, i in ipairs({ start, unpack(inside) }) do
			for _, j in ipairs(inside) do
				if i ~= j then
					n = n + 1
					local length, miss = path(unit, spots[i], spots[j])
					lines[n] = string.format("P\t%d\t%d\t%.1f\t%.1f\n", i, j, length, miss)
				end
			end
		end
		local ms = Spring.DiffTimers(Spring.GetTimer(), timer, true)
		out:write("AREA\t", unit.name, "\t", start, "\t", #inside, "\t", n, "\t", ms, "\n", table.concat(lines))
	end
end

local function setup()
	spots = WG.resource_spot_finder.metalSpotsList or {}
	out = assert(io.open("LuaUI/Config/probe.txt", "w"))
	out:write("MAP\t", Game.mapName, "\t", #spots, "\n")
	for i, s in ipairs(spots) do
		out:write(string.format("SPOT\t%d\t%.0f\t%.0f\t%.3f\n", i, s.x, s.z, s.worth))
	end
	local mex = UnitDefNames.armmex
	local radius = mex.buildeeBuildRadius or -1
	if radius < 0 then
		radius = Spring.GetUnitDefDimensions(mex.id).radius
	end
	units = {}
	for i, name in ipairs({ "armck", "armcv" }) do
		local def = UnitDefNames[name]
		-- CBuilderCAI::MoveInBuildRange asks for a path ending within 90% of build range
		units[i] = { name = name, move = def.moveDef.id, goal = 0.9 * (def.buildDistance + radius) }
		out:write(string.format("UNIT\t%s\t%.1f\t%.1f\t%.1f\t%.1f\n", name, units[i].goal, def.speed, def.buildSpeed, mex.buildTime))
	end
end

function widget:GameFrame(frame)
	if frame < 30 then
		return
	end
	if not out then
		setup()
	end
	tries = tries + 1
	if areas < AREAS and tries < 1500 and #spots > 0 then
		sample()
		return
	end
	out:write("END\n")
	out:close()
	widgetHandler:RemoveWidget()
	Spring.SendCommands("quitforce")
end
