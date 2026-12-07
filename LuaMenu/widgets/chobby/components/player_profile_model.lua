-- SPDX-License-Identifier: GPL-2.0-or-later
local Profile = {}

local OFFICIAL_HOST = "server4.beyondallreason.info"
local OFFICIAL_PORT = 8200
local MAX_NAME_LENGTH = 64

local function number(value)
    local result = tonumber(value)
    if result and result == result and math.abs(result) < math.huge then
        return result
    end
end

function Profile.Text(value, fallback)
    if type(value) ~= "string" then return fallback or "" end
    value = value:gsub("\255...", ""):gsub("[%c]", " ")
    if value == "" then return fallback or "" end
    local limit = 180
    while value:byte(limit + 1) and value:byte(limit + 1) >= 128 and value:byte(limit + 1) < 192 do
        limit = limit - 1
    end
    return value:sub(1, limit)
end

function Profile.PlayerName(value)
    if type(value) == "string" then
        local name = value:match("^%s*(.-)%s*$")
        if #name > 0 and #name <= MAX_NAME_LENGTH and not name:find("[%c%s]") then
            return name
        end
    end
end

function Profile.ActiveAccount(lobby)
    if not lobby or not lobby.loginInfoEndSent or lobby:GetConnectionStatus() ~= "connected" then return end
    local name = Profile.PlayerName(lobby:GetMyUserName())
    local host = type(lobby.host) == "string" and lobby.host:lower()
    local port = number(lobby.port)
    if not name or not host or not host:match("^[%w.-]+$") or not port then return end
    local user = lobby:GetUser(name) or {}
    local accountID = number(user.accountID)
    local level = number(user.level)
    local skill = number(user.skill)
    return {
        key = host .. ":" .. port .. "/" .. (accountID or "") .. "/" .. name,
        name = name,
        host = host,
        port = port,
        level = level and level > 0 and math.floor(level) or nil,
        skill = skill,
    }
end

function Profile.OfficialHistoryURL(account)
    if not account or account.host ~= OFFICIAL_HOST or account.port ~= OFFICIAL_PORT then return end
    local name = Profile.PlayerName(account.name)
    if not name then return end
    local encoded = name:gsub("([^A-Za-z0-9._~-])", function(ch)
        return ("%%%02X"):format(ch:byte())
    end)
    return "https://api.bar-rts.com/replays?page=1&limit=20&players=" .. encoded
end

function Profile.ReplayPath(path)
    if type(path) ~= "string" then return end
    path = path:gsub("\\", "/")
    if #path <= 300 and path:match("^demos/[^/:%c]+%.sdfz$") then return path end
end

local function duration(seconds)
    seconds = number(seconds)
    if not seconds or seconds <= 0 or seconds >= 10000000 then return "Duration unknown" end
    if seconds < 60 then return "< 1 min" end
    if seconds >= 3600 then
        return ("%d h %02d min"):format(math.floor(seconds / 3600), math.floor(seconds / 60) % 60)
    end
    return ("%d min"):format(math.floor(seconds / 60))
end

local function flag(value)
    return value == true or value == 1 or value == "1"
end

local function replayDate(path)
    local y, m, d, h, min = path:match("^demos/(%d%d%d%d)%-?(%d%d)%-?(%d%d)_(%d%d)%-?(%d%d)")
    if not y then return "Date unknown" end
    return ("%s-%s-%s %s:%s"):format(y, m, d, h, min)
end

function Profile.LocalEntry(path, game, map, players, seconds, winners, username)
    path = Profile.ReplayPath(path)
    username = Profile.PlayerName(username)
    if not path or not username or type(players) ~= "table" then return end
    local userTeam, humanCount = nil, 0
    for _, player in ipairs(players) do
        if type(player) == "table" and type(player.name) == "string" and not player.aiId
            and not player.shortName and not flag(player.isBot) and not flag(player.isSpectator) and not flag(player.spectator) then
            humanCount = humanCount + 1
            if player.name:lower() == username:lower() then
                userTeam = number(player.allyTeamId)
                if userTeam == nil then userTeam = false end
            end
        end
    end
    if userTeam == nil then return end
    local result = "Unknown"
    if type(winners) == "table" and userTeam ~= false then
        for _, team in ipairs(winners) do
            team = number(team)
            if team and team >= 0 then
                result = team == userTeam and "Win" or "Loss"
                if result == "Win" then break end
            end
        end
    end
    return {map = Profile.Text(map, "Unknown map"), game = Profile.Text(game), date = replayDate(path),
        duration = duration(seconds), result = result, players = humanCount, replayPath = path}
end

function Profile.OfficialEntries(payload, username)
    username = Profile.PlayerName(username)
    if not username or type(payload) ~= "table" or type(payload.data) ~= "table" then return end
    local rows, seen = {}, {}
    for i, match in ipairs(payload.data) do
        if i > 20 then break end
        local id = type(match) == "table" and match.id
        local teams = type(match) == "table" and match.AllyTeams
        if type(id) == "string" and #id == 32 and id:match("^[%x]+$") and not seen[id] and type(teams) == "table" then
            local playerTeam, humanCount, hasWinner = nil, 0, false
            for _, team in ipairs(teams) do
                if type(team) == "table" then
                    if team.winningTeam == true then hasWinner = true end
                    if type(team.Players) == "table" then
                        for _, player in ipairs(team.Players) do
                            if type(player) == "table" and type(player.name) == "string" then
                                humanCount = humanCount + 1
                                if player.name:lower() == username:lower() then playerTeam = team end
                            end
                        end
                    end
                end
            end
            if playerTeam then
                local date = type(match.startTime) == "string" and match.startTime:match("^(%d%d%d%d%-%d%d%-%d%dT%d%d:%d%d)")
                local map = type(match.Map) == "table" and match.Map.scriptName
                local result = hasWinner and type(playerTeam.winningTeam) == "boolean"
                    and (playerTeam.winningTeam and "Win" or "Loss") or "Unknown"
                rows[#rows + 1] = {
                    map = Profile.Text(map, "Unknown map"),
                    date = date and date:gsub("T", " ") or "Date unknown",
                    duration = duration((number(match.durationMs) or 0) / 1000),
                    result = result,
                    players = humanCount,
                    url = "https://bar-rts.com/replays/" .. id,
                }
                seen[id] = true
            end
        end
    end
    return rows
end

return Profile
