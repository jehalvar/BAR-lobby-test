-- SPDX-License-Identifier: GPL-2.0-or-later
-- Server identities are endpoints, never display names or bare battle IDs.
local Model = {}

function Model.Profile(input)
	if type(input) ~= "table" then return nil, "Invalid server profile" end
	local host = type(input.host) == "string" and input.host:lower():match("^%s*(.-)%s*$") or ""
	local port = tonumber(input.port)
	if #host == 0 or #host > 253 or not host:match("^[%w%.%-]+$") then
		return nil, "Enter a hostname or IPv4 address, without https:// or a path"
	end
	if not port or port % 1 ~= 0 or port < 1 or port > 65535 then return nil, "Invalid lobby port" end
	local name = type(input.name) == "string" and input.name or host
	name = name:gsub("[%c]", ""):sub(1, 60)
	if name == "" then name = host end
	return {id = host .. ":" .. port, host = host, port = port, name = name,
		customContent = input.customContent == true}
end

function Model.RoomKey(serverID, battleID)
	return serverID .. "/" .. tostring(battleID)
end

function Model.Rows(records, filter, query, waitingOnly)
	local rows = {}
	query = (query or ""):lower()
	for id, record in pairs(records) do
		if record.ready and (not filter or filter == id) then
			for battleID, battle in pairs(record.lobby:GetBattles()) do
				local text = (record.profile.name .. " " .. (battle.title or "") .. " " .. (battle.mapName or "")):lower()
				if (not waitingOnly or not battle.isRunning) and text:find(query, 1, true) then
					rows[#rows + 1] = {key = Model.RoomKey(id, battleID), serverID = id,
						serverName = record.profile.name, battleID = battleID, battle = battle,
						players = record.lobby:GetBattlePlayerCount(battleID),
						maxPlayers = record.lobby:GetBattleMaxPlayers(battleID)}
				end
			end
		end
	end
	table.sort(rows, function(a, b)
		if not not a.battle.isRunning ~= not not b.battle.isRunning then return not a.battle.isRunning end
		if a.players ~= b.players then return a.players > b.players end
		return a.key < b.key
	end)
	return rows
end

function Model.SameBattle(a, b)
	return a and b and a.founder == b.founder and a.ip == b.ip and a.port == b.port
		and a.engineVersion == b.engineVersion and a.gameName == b.gameName
end

return Model
