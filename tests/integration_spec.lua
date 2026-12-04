-- Offline tests of the real configuration and chat integration methods.
local checks = 0
local function check(value, message)
	assert(value, message)
	checks = checks + 1
end
LCS = dofile("libs/lcs/LCS.lua")
local file = assert(io.open("LuaMenu/widgets/chobby/components/configuration.lua", "r"))
local source = file:read("*a")
file:close()
-- Omit only the renderer-dependent singleton construction.
assert(loadstring(source:gsub("Configuration = Configuration%(%)", "")))()
local originalChannels = {main = true, friends = true}
local config = setmetatable({serverAddress = "official.example", serverPort = 8200,
	userName = "Original", password = "original-secret", rememberPassword = true,
	autoLogin = true, wantAuthenticateWithSteam = true, steamLinkComplete = true,
	myAccountID = 123, firstLoginEver = true, lastStartedBattleID = 12,
	channels = originalChannels}, {__index = Configuration})
config:UseMultiServerSession({host = "community.example", port = 8200}, {user = "Community", password = "community-secret"})
check(config.myAccountID == false and config.steamLinkComplete == false, "Do not carry account ID or Steam linkage across endpoints")
config.myAccountID, config.steamLinkComplete, config.firstLoginEver, config.lastStartedBattleID = 456, false, false, 99
config.channels.community = true
config:UseMultiServerSession({host = "another.example", port = 8200}, {user = "Another", password = "another-secret"})
local saved = config:GetConfigData()
check(saved.myAccountID == 123 and saved.steamLinkComplete == true, "Persist the original account's identity after multiple handoffs")
check(saved.firstLoginEver == true and saved.lastStartedBattleID == 12, "Preserve original account metadata")
check(saved.userName == "Original" and saved.password == "original-secret", "Transient credentials never replace saved original credentials")
check(saved.channels == originalChannels and not saved.channels.community, "Channel preferences remain scoped to the original endpoint")

WG = {Chobby = {Configuration = config}}
-- Unique deterministic digest stand-in: this suite tests namespaces, not crypto.
VFS = {CalculateHash = function(value) return value end}
lobby = {host = "official.example", port = 8200, user = "Original", GetMyUserName = function(self) return self.user end}
dofile("LuaMenu/widgets/chobby/components/chat_windows.lua")
local chat = setmetatable({}, {__index = ChatWindows})
local officialLog = chat:GetLogChannelName("main")
lobby.host = "community.example"
check(chat:GetLogChannelName("main") ~= officialLog, "Same-named channels on different servers use different log files")
local communityLog = chat:GetLogChannelName("main")
lobby.user = "AnotherAccount"
check(chat:GetLogChannelName("main") ~= communityLog, "Different accounts on one server cannot load each other's private logs")
check(chat:GetLogChannelName("../private/messages"):match("^server_[0-9a-f]+$"), "Untrusted channel names cannot become filesystem paths")
local sameAccountMain = chat:GetLogChannelName("main")
check(sameAccountMain ~= chat:GetLogChannelName("Bob messages"), "Different conversations have different storage keys")

local removed, disposed, selected, activity = {}, {}, nil, nil
local frames = {}
for _, name in ipairs({"main", "Bob messages", "debug"}) do
	frames[name] = {Dispose = function() disposed[name] = true end}
end
chat.tabPanel = {
	GetTab = function(_, name) return frames[name] end,
	RemoveTab = function(_, name, updateSelection) removed[name] = updateSelection; frames[name] = nil end,
	tabBar = {Select = function(_, name) selected = name end},
}
chat.privateChatConsoles, chat.channelConsoles = {["Bob messages"] = {}}, {main = {}}
chat.userListPanels, chat.tabbars = {main = {}}, {main = {}}
chat.currentTab, chat.storedCurrentTab, chat.switchToTabOnJoin = "main", "main", "friends"
chat.totalNewMessages, chat.activeUnreadMessages = 3, 2
local input = "previous server command"
chat.debugConsole = {unreadMessages = 3, sentMessages = {"old command"}, sentMessageIndex = 2,
	ebInputText = {SetText = function(_, text) input = text end}, ClearHistory = function() end}
chat.joinWindow = {Dispose = function() disposed.joinWindow = true end}
chat.UpdateJoinPosition = function() end
interfaceRoot = {GetRightPanelHandler = function() return {SetActivity = function(name, count) activity = {name, count} end} end}
chat:ResetForServer()
check(disposed.main and disposed["Bob messages"], "Dispose detached conversation frames and unsent drafts")
check(removed.main == false and removed["Bob messages"] == false, "Do not schedule focus into old tabs during handoff")
check(disposed.joinWindow and not chat.joinWindow, "Dismiss a channel-join dialog from the previous server")
check(next(chat.privateChatConsoles) == nil and next(chat.channelConsoles) == nil, "Forget previous server's conversation models")
check(chat.totalNewMessages == 0 and chat.activeUnreadMessages == 0 and activity[2] == 0, "Reset unread counts and the navigation badge")
check(input == "" and #chat.debugConsole.sentMessages == 1 and chat.debugConsole.unreadMessages == 0, "Clear previous server's raw-command draft and history")
check(selected == "debug" and chat.tabbars.debug == chat.debugConsole, "Retain a usable debug tab after clearing server chats")

-- Exercise real cache lifecycle on a completely empty isolated runtime.
local cacheLogs, cacheRemoved = {}, false
Spring = {Echo = function(text) cacheLogs[#cacheLogs + 1] = text end,
	GetTimer = function() return 0 end, DiffTimers = function() return 0 end}
VFS = {RAW = 0, DirList = function() return {} end}
WG, widget = {}, {}
dofile("LuaMenu/widgets/api_rapid_pool_cache.lua")
widget:Shutdown()
check(cacheLogs[#cacheLogs]:find("0.00 MB/s", 1, true), "Cache shutdown before Update reports a finite speed")
widgetHandler = {RemoveWidget = function() cacheRemoved = true; widget:Shutdown() end}
widget:Initialize()
widget:Update()
check(cacheRemoved and cacheLogs[#cacheLogs]:find("0 files (0 KB, 0.00 MB/s)", 1, true), "An empty pool finishes without a divide-by-zero warning")
print("PASS: " .. checks .. " account/chat/cache integration checks")
