-- Offline integration checks using Chobby's real Spring-protocol parser.
local checks = 0
local function check(condition, message)
	assert(condition, message)
	checks = checks + 1
end
local now, logs = 0, {}
Spring = {
	GetTimer = function() return now end, DiffTimers = function(a, b) return a - b end,
	GetConfigInt = function() return 1 end, GetGameName = function() return "" end,
	Echo = function() end, Log = function(_, level, ...)
		if level == "error" then logs[#logs + 1] = table.concat({...}, " ") end
	end,
}
LOG = {ERROR = "error", WARNING = "warning", NOTICE = "notice", DEBUG = "debug"}
Platform, tracy, Json = {}, {stub = true}, {}
WG = {Chobby = {Configuration = {lastFactionChoice = false}}, Delay = function() end}
VFS = {
	Include = function(path) return dofile(path) end,
	FileExists = function() return false end, GetLoadedArchives = function() return {} end,
	CalculateHash = function(value) return "HASH(" .. value .. ")" end,
}
socket = {tcp = function()
	return {settimeout = function() end, connect = function() return nil, "timeout" end,
		close = function(self) self.closed = true end,
		send = function(self, text) self.sent = (self.sent or "") .. text; return #text end}
end}
LCS = dofile("libs/lcs/LCS.lua")
LIB_LOBBY_DIRNAME = "libs/liblobby/lobby/"
local Interface = dofile(LIB_LOBBY_DIRNAME .. "interface.lua")
local Model = dofile("LuaMenu/widgets/chobby/multiserver/model.lua")
local Manager = dofile("LuaMenu/widgets/chobby/multiserver/session_manager.lua")
local restrict = dofile("LuaMenu/widgets/chobby/multiserver/browser_session.lua")
local sessions, joined, activations = {}, {}, {}
local primary = Interface()
primary.Update = function() end
primary:AddListener("OnConnect", function()
	primary:Login(unpack(primary.loginData))
end)
local playing = false
local manager = Manager.New(Model, {
	createSession = function()
		local s = restrict(Interface())
		s.Update = function() end
		sessions[#sessions + 1] = s
		return s
	end,
	activate = function(profile, credentials)
		activations[#activations + 1] = {profile = profile, user = credentials.user}
		primary:Connect(profile.host, profile.port, credentials.user, credentials.password)
	end,
	join = function(id) joined[#joined + 1] = id end,
	inGame = function() return playing end,
})
local official = assert(manager:AddProfile({name = "Official", host = "official.example", port = 8200}))
local community = assert(manager:AddProfile({name = "Community", host = "community.example", port = 8200}))
local modded = assert(manager:AddProfile({name = "Modded", host = "modded.example", port = 8200, customContent = true}))
check(not Model.Profile({host = "https://bad.example/path", port = 8200}), "Website URLs must not become lobby hosts")
check(not Model.Profile({host = "x.example", port = 8200.5}), "Reject non-integer ports")
check(not Model.Profile({host = "x.example", port = 65536}), "Reject ports out of range")
check(manager:AddProfile({host = " COMMUNITY.EXAMPLE ", port = 8200}) == community, "Canonical endpoint deduplication")
check(Model.RoomKey(official, 1) ~= Model.RoomKey(community, 1), "Room IDs must be namespaced")
manager:AttachPrimary(primary)

local function receive(s, line) s:CommandReceived(line) end
local function populate(s, user, title, founder)
	founder = founder or "Host"
	receive(s, "TASSERVER 0.38 recoil-test 8201 0")
	receive(s, "ACCEPTED " .. user)
	receive(s, "ADDUSER " .. founder .. " SE 1 Chobby")
	receive(s, "ADDUSER " .. user .. " SE 2 Chobby")
	receive(s, "BATTLEOPENED 7 0 0 " .. founder .. " 127.0.0.1 8452 8 0 0 0 spring\trecoil-test\tMap A\t" .. title .. "\tBAR test")
	receive(s, "JOINEDBATTLE 7 " .. user)
	receive(s, "UPDATEBATTLEINFO 7 1 0 0 Map A")
	receive(s, "LOGININFOEND")
end

primary:Connect("official.example", 8200, "OfficialUser", "official-secret")
populate(primary, "OfficialUser", "Official game")
check(manager.records[official].ready, "Adopt the active primary connection")
check(not manager:Connect(official, "Other", "secret"), "Never double-login the active endpoint")
check(not manager:Connect(community, "name\nLOGIN", "secret"), "Reject protocol injection in usernames")
assert(manager:Connect(community, "CommunityUser", "community-secret"))
local background = manager.records[community].lobby
populate(background, "CommunityUser", "Community game")
check(background.client.sent:find("CommunityUser", 1, true), "Community login uses its own username")
check(not background.client.sent:find("official-secret", 1, true), "Official credentials never sent to community")
check(background.client.sent:find("BAR-lobby-test/0.1", 1, true), "Identify custom client honestly")
local rows = Model.Rows(manager.records)
check(#rows == 2, "Same-numbered rooms survive aggregation")
check(#Model.Rows(manager.records, community, "community") == 1, "Server and text filters work together")
receive(background, "CLIENTSTATUS Host 1")
check(#Model.Rows(manager.records, nil, "", true) == 1, "Running rooms excluded by waiting filter")
receive(background, "CLIENTSTATUS Host 0")
local launched = false
background:AddListener("OnJoinBattle", function() launched = true end)
receive(background, "JOINBATTLE 7 0")
check(not launched and not background:GetMyBattleID(), "Discovery session cannot be force-joined")
check(primary:GetMyUserName() == "OfficialUser", "Background messages do not change primary identity")

playing = true
check(not manager:Join(community, 7), "Block handoff during a game")
playing = false
primary.myBattleID = 88
check(not manager:Join(community, 7), "Require leaving the current room before switching")
primary.myBattleID = nil
assert(manager:Join(community, 7))
check(not primary._oldData and not primary.disconnectTime, "Handoff cannot fall back to the old endpoint's reconnect credentials")
check(not background.client and not background._oldData, "Close and erase discovery login before promotion")
check(not manager:Join(community, 7), "No concurrent handoffs")
manager:Update(2)
check(#activations == 0, "Respect disconnect-to-login delay")
manager:Update(1)
check(#activations == 1 and activations[1].user == "CommunityUser", "Handoff selects target credentials")
populate(primary, "CommunityUser", "Community game")
manager:Update(0)
check(joined[1] == 7 and manager.activeID == community, "Join only after target login snapshot")
manager:Update(1)
check(manager.records[official].lobby ~= primary, "Old primary becomes a separate discovery session")
populate(manager.records[official].lobby, "OfficialUser", "Official game")
check(#Model.Rows(manager.records) == 2, "Both listings available after handoff")

-- A room ID reused for a different host during login must not be joined.
assert(manager:Join(official, 7))
manager:Update(3)
populate(primary, "OfficialUser", "Replacement", "DifferentHost")
manager:Update(0)
check(#joined == 1, "Do not join a reused battle ID after reconnect")
check(manager.message:find("changed", 1, true), "Explain stale-room handoff")
manager:Update(1)
local aux = manager.records[community].lobby
populate(aux, "CommunityUser", "Community game")
receive(aux, "BATTLECLOSED 7")
check(#Model.Rows(manager.records, community) == 0, "Closed rooms disappear")
receive(aux, "REDIRECT attacker.example")
check(not aux.client and manager.credentials[community] == nil, "Redirect never forwards credentials")
check(manager.records[community].status:find("redirect", 1, true), "Redirect is visible to the user")
manager:Update(5)
assert(manager:Connect(community, "CommunityUser", "community-secret"))
aux = manager.records[community].lobby
receive(aux, "DENIED bad password")
check(not aux.client and not manager.records[community].ready, "Denied login removes stale rooms")
check(manager.credentials[community] == nil, "Rejected password is discarded")
manager:Update(5)
assert(manager:Connect(community, "CommunityUser", "community-secret"))
aux = manager.records[community].lobby
receive(aux, "AGREEMENT Please accept")
receive(aux, "AGREEMENTEND")
check(not aux.client and manager.records[community].status:find("Agreement"), "Never auto-accept server agreements")
manager:Update(5)
assert(manager:Connect(community, "CommunityUser", "community-secret"))
aux = manager.records[community].lobby
receive(aux, "QUEUED")
manager:Update(30)
check(aux.client.sent:find("c.auth.login_queue_heartbeat", 1, true), "Keep queued login alive")
manager:Update(91)
check(not aux.client and manager.credentials[community] == nil, "Bound login timeout clears credentials")
assert(manager:Connect(modded, "ModUser", "mod-secret"))
populate(manager.records[modded].lobby, "ModUser", "Mod game")
check(not manager:Join(modded, 7), "Do not launch custom content with official download configuration")
local exported = manager:Profiles()
for _, p in ipairs(exported) do check(not p.password and not p.user, "Persist only public profile fields") end
manager:Shutdown()
check(next(manager.credentials) == nil and #manager.tasks == 0, "Shutdown clears pending actions and credentials")

-- Exercise real Configuration methods without constructing the renderer/fonts.
local configFile = assert(io.open("LuaMenu/widgets/chobby/components/configuration.lua", "r"))
local configSource = configFile:read("*a")
configFile:close()
-- The final line constructs a GUI singleton; retain the production methods.
configSource = configSource:gsub("Configuration = Configuration%(%)", "")
assert(loadstring(configSource))()
local config = setmetatable({serverAddress = "official.example", serverPort = 8200,
	userName = "Original", password = "original-secret", rememberPassword = true, autoLogin = true,
	wantAuthenticateWithSteam = true}, {__index = Configuration})
config:UseMultiServerSession({host = "community.example", port = 8200}, {user = "CommunityUser", password = "community-secret"})
local persisted = config:GetConfigData()
check(config:GetServerAddress() == "community.example", "Active-session endpoint overrides launcher's default")
check(persisted.serverAddress == "official.example" and persisted.password == "original-secret", "Handoff does not overwrite saved original account")
check(not config.rememberPassword and not config.autoLogin, "New account is session-only")
config.rejoinBattleID = 7
check(config:GetConfigData().rejoinBattleID == nil, "Do not save a foreign server's rejoin room ID")
-- The real LuaMenu widget handler calls Update without a delta-time argument.
-- Load the production widget and run its initialization/update/shutdown path.
widget, LUA_DIRNAME = {}, "LuaMenu/"
WG.Chobby = {Configuration = config}
WG.LibLobby = {lobby = primary, CreateDiscoverySession = function() return restrict(Interface()) end}
dofile("LuaMenu/widgets/gui_multiserver_browser.lua")
widget:Initialize()
now = now + 0.1
widget:Update()
check(#widget:GetConfigData().profiles >= 4, "Native menu Update without dt initializes configured servers")
widget:Shutdown()
check(#logs == 0, "No parser errors: " .. table.concat(logs, "; "))
print("PASS: " .. checks .. " multi-server checks (real Chobby protocol parser)")
