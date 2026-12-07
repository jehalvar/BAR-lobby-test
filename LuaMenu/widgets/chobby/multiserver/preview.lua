-- SPDX-License-Identifier: GPL-2.0-or-later
-- Local fixtures only. No sockets, credentials, or join actions.
return function(profiles)
    local records = {}
    local maps = {'Supreme Isthmus v2.1', 'Supreme Strait v1.41', 'Throne V8', 'All That Glitters v3.0'}
    local titles = {'Relaxed team game - all welcome', 'Duel practice', 'Evening team battle', 'Learn together - newcomers welcome'}
    for i, p in ipairs(profiles) do
        local battles = {}
        if not p.customContent then
            for n = 1, 2 do
                local index = ((i + n - 2) % #maps) + 1
                battles[n] = {title = titles[index], mapName = maps[index], gameName = 'BAR (sample)',
                    engineVersion = 'Sample engine', founder = 'Sample host', users = {},
                    isRunning = index == 3, locked = index == 2, passworded = index == 4,
                    samplePlayers = index * 2, maxPlayers = 16}
            end
        end
        records[p.id] = {profile = p, ready = true, status = 'Sample data', lobby = {
            GetBattles = function() return battles end,
            GetBattlePlayerCount = function(_, id) return battles[id].samplePlayers end,
            GetBattleMaxPlayers = function(_, id) return battles[id].maxPlayers end,
        }}
    end
    return records
end
