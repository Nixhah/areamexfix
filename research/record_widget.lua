-- Research tool, for replays: writes down every order given to builders that can make extractors.
function widget:GetInfo()
	return { name = "Builder Order Recorder", desc = "", author = "", date = "", license = "GPL", layer = 9999, enabled = true }
end
local LAST_FRAME = 30 * 60 * 10 -- expansion happens early
local out, builds = nil, {}
for id, def in pairs(UnitDefs) do
	for _, option in ipairs(def.buildOptions or {}) do
		if UnitDefs[option].extractsMetal > 0 and def.speed > 0 then
			builds[id] = true
		end
	end
end

function widget:Initialize()
	out = assert(io.open("LuaUI/Config/orders.txt", "w"))
	out:write("MAP\t", Game.mapName, "\n")
	Spring.SendCommands("setmaxspeed 60", "setminspeed 60", "specfullview 3")
end

function widget:UnitCommand(unitID, unitDefID, team, cmdID, params, options)
	if not out or not builds[unitDefID] then
		return
	end
	local x, _, z = Spring.GetUnitPosition(unitID)
	local queue = Spring.GetUnitCommands(unitID, -1) or {}
	local endX, endZ = x, z
	for _, cmd in ipairs(queue) do
		if #cmd.params >= 3 then
			endX, endZ = cmd.params[1], cmd.params[3]
		end
	end
	local name = cmdID < 0 and UnitDefs[-cmdID] and UnitDefs[-cmdID].name or tostring(cmdID)
	out:write(string.format("O\t%d\t%d\t%s\t%d\t%s\t%s\t%.0f\t%.0f\t%d\t%.0f\t%.0f\t%s\n", Spring.GetGameFrame(), unitID, UnitDefs[unitDefID].name, team, name, options.shift and "shift" or "-", x or -1, z or -1, #queue, endX or -1, endZ or -1, table.concat(params, " ")))
end

function widget:GameFrame(frame)
	if frame >= LAST_FRAME then
		widget:GameOver()
	end
end

function widget:GameOver()
	if out then
		out:write("END\t", Spring.GetGameFrame(), "\n")
		out:close()
		out = nil
		Spring.SendCommands("quitforce")
	end
end
