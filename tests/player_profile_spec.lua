local Player = dofile("LuaMenu/widgets/chobby/components/player_profile_model.lua")
local function account(host, port, ready)
    return {
        loginInfoEndSent = ready, host = host, port = port,
        GetConnectionStatus = function() return "connected" end,
        GetMyUserName = function() return "An[Alias]" end,
        GetUser = function() return {accountID = 12, level = 4, skill = "17.3"} end,
    }
end

local official = Player.ActiveAccount(account("server4.beyondallreason.info", 8200, true))
assert(official and official.level == 4 and official.skill == 17.3)
assert(Player.OfficialHistoryURL(official) == "https://api.bar-rts.com/replays?page=1&limit=20&players=An%5BAlias%5D")
assert(not Player.ActiveAccount(account("server4.beyondallreason.info", 8200, false)))
assert(not Player.OfficialHistoryURL(Player.ActiveAccount(account("server4.beyondallreason.info", 8222, true))))
assert(not Player.OfficialHistoryURL(Player.ActiveAccount(account("solargang.example", 8200, true))))
assert(not Player.OfficialHistoryURL(Player.ActiveAccount(account("server4.beyondallreason.info.example", 8200, true))))

local path = "demos\\20261204_153407_Example.sdfz"
local players = {{name = "An[Alias]", allyTeamId = 0, isSpectator = 0}, {name = "Rival", allyTeamId = 1},
    {name = "Spectator", isSpectator = 1}, {name = "Barbarian", aiId = 1, allyTeamId = 1}}
local localWin = Player.LocalEntry(path, "BAR", "\255\255\128\064Ridge", players, 356, {0}, "an[alias]")
assert(localWin and localWin.map == "Ridge" and localWin.players == 2 and localWin.result == "Win")
assert(localWin.duration == "5 min" and localWin.date == "2026-12-04 15:34")
assert(not Player.LocalEntry(path, "BAR", "Ridge", players, 356, {0}, "Spectator"))
assert(not Player.LocalEntry("demos/../test.sdfz", "BAR", "Ridge", players, 356, {0}, "An[Alias]"))
assert(not Player.LocalEntry("other/file.sdfz", "BAR", "Ridge", players, 356, {0}, "An[Alias]"))
local unresolved = Player.LocalEntry(path, "BAR", "Ridge", players, 0, {}, "An[Alias]")
assert(unresolved and unresolved.result == "Unknown" and unresolved.duration == "Duration unknown")

local data = {{
    id = "15fb166bbe474c5b210af9114c314137",
    startTime = "2026-12-07T18:29:41Z",
    durationMs = 2620034,
    Map = {scriptName = "Ridge"},
    AllyTeams = {
        {winningTeam = false, Players = {{name = "An[Alias]"}}},
        {winningTeam = true, Players = {{name = "Rival"}}},
    },
}}
assert(Player.OfficialEntries({}, "An[Alias]") == nil)
assert(#Player.OfficialEntries({data = data}, "SomeoneElse") == 0)
local result = Player.OfficialEntries({data = data}, "An[Alias]")[1]
assert(result and result.result == "Loss" and result.date == "2026-12-07 18:29" and result.duration == "43 min")
assert(result.url == "https://bar-rts.com/replays/15fb166bbe474c5b210af9114c314137" and result.players == 2)
data[1].AllyTeams[2].winningTeam = false
assert(Player.OfficialEntries({data = data}, "An[Alias]")[1].result == "Unknown")
data[1].id = "../../elsewhere"
assert(#Player.OfficialEntries({data = data}, "An[Alias]") == 0)

-- Exercise real view callbacks without starting the game or reaching a server.
local controls, timers, replayRequests, downloads = {}, {}, {}, {}
local onReplay, downloadListeners, cleaned = nil, {}, {}
local chili = {}
for _, class in ipairs({"Control", "ScrollPanel", "Panel", "TextBox", "Button", "EditBox"}) do
    chili[class] = {New = function(_, props)
        function props:SetText(text) self.text = text end
        function props:SetVisibility(visible) self.visible = visible end
        function props:SetEnabled(enabled) self.enabled = enabled end
        function props:Invalidate() end
        function props:SetPos(x, y, width, height)
            self.x, self.y = x or self.x, y or self.y
            self.width, self.height = width or self.width, height or self.height
        end
        function props:ClearChildren() end
        controls[#controls + 1] = props
        return props
    end}
end
local function control(key, value)
    for i = #controls, 1, -1 do if controls[i][key] == value then return controls[i] end end
end
local function runDelay(seconds)
    for i, timer in ipairs(timers) do
        if timer[2] == seconds then
            table.remove(timers, i)
            timer[1]()
            return
        end
    end
    error("Expected scheduled callback at " .. seconds)
end

LUA_DIRNAME = "LuaMenu/"
VFS = {Include = function(file) return dofile(file) end, DirList = function() return {path} end}
WG = {
    Chili = chili,
    Chobby = {Configuration = {GetFont = function() return {} end}},
    Delay = function(callback, seconds) timers[#timers + 1] = {callback, seconds} end,
    LibLobby = {},
    ReplayHandler = {
        AddInfoListener = function(listener) onReplay = listener end,
        RemoveInfoListener = function(listener) if onReplay == listener then onReplay = nil end end,
    },
    WrapperLoopback = {ReadReplayInfo = function(file) replayRequests[#replayRequests + 1] = file end},
    DownloadHandler = {
        AddListener = function(event, listener) downloadListeners[event] = listener end,
        RemoveListener = function(event, listener)
            if downloadListeners[event] == listener then downloadListeners[event] = nil end
        end,
        QueueDownload = function(name, kind, _, _, resource)
            downloads[#downloads + 1] = {name = name, kind = kind, resource = resource}
        end,
    },
}
local originalOpen, originalRemove = io.open, os.remove
io.open = function() return nil end
os.remove = function(file) cleaned[file] = true end
local theme = dofile("LuaMenu/widgets/chobby/utilities/community_theme.lua")
local view = dofile("LuaMenu/widgets/chobby/components/player_profile.lua")(theme)
view.OnParentPost[1]()
assert(control("text", "Signed out") and not control("caption", "Load BAR history").enabled and #downloads == 0)
assert(control("text", "SAVED ON THIS DEVICE") and control("text", "RANK LEVEL") and control("text", "OPENSKILL"))
local content = control("name", "communityProfileContent")
local rankTile = control("text", "RANK LEVEL").parent
assert(rankTile.y == 19)
content.OnResize[1](content, 540)
assert(rankTile.y == 113 and rankTile.width < 260)
content.OnResize[1](content, 1100)
assert(rankTile.y == 19 and rankTile.width == 165)
control("hint", "Player name in a saved replay"):SetText("An[Alias]")
control("caption", "Search local").OnClick[1]()
assert(replayRequests[1] == "demos/20261204_153407_Example.sdfz")
onReplay(replayRequests[1], "recoil", "BAR", "Ridge", players, 356, {0})
runDelay(0)
assert(control("text", "Ridge") and control("text", "Win"))
assert(control("text", "SHOWN 1  /  WINS 1  /  LOSSES 0").visible)
view.OnOrphan[1]()
assert(onReplay == nil)

WG.LibLobby.lobby = account("server4.beyondallreason.info", 8200, true)
view.OnParentPost[1]()
assert(control("caption", "Load BAR history").enabled and #downloads == 0)
assert(control("text", "4") and control("text", "17.3"))
control("caption", "Load BAR history").OnClick[1]()
local request = downloads[1]
assert(#downloads == 1 and request.kind == "resource" and request.resource.extract == false)
assert(request.resource.url == Player.OfficialHistoryURL(official) and request.name == request.resource.destination)
assert(not control("caption", "Load BAR history").enabled)
assert(control("text", "BAR LIVE SERVICES"))
WG.LibLobby.lobby = account("solargang.example", 8200, true)
request = downloads[1]
downloadListeners.DownloadFinished(nil, 5, request.name, "resource")
assert(cleaned[request.name] and not downloadListeners.DownloadFinished and #downloads == 1)
control("caption", "Load BAR history").OnClick[1]()
assert(#downloads == 1 and not control("caption", "Load BAR history").enabled)
view.OnOrphan[1]()
io.open, os.remove = originalOpen, originalRemove
print("PASS: profile data parsing, local replay view and account-scoped BAR history")
