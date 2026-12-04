-- SPDX-License-Identifier: GPL-2.0-or-later
function widget:GetInfo()
	return {name = "Multi-server browser", desc = "Browse independent BAR lobby servers together",
		author = "BAR-lobby-test contributors", license = "GPL-2.0-or-later", layer = 0, enabled = true}
end

local PATH = LUA_DIRNAME .. "widgets/chobby/multiserver/"
local Model = VFS.Include(PATH .. "model.lua", nil, VFS.RAW_FIRST)
local Manager = VFS.Include(PATH .. "session_manager.lua", nil, VFS.RAW_FIRST)
local manager, window, serverPanel, roomPanel, details, statusLabel, countLabel
local savedProfiles, filter, selected, query, waitingOnly = {}, nil, nil, "", false
local dirty, refresh = true, 0
local lastTimer = Spring.GetTimer()
local forms = {}

local function clean(text)
	-- Server strings must not inject Chili/Spring color escapes or line breaks.
	return tostring(text or ""):gsub("\255...", ""):gsub("[%c]", " "):sub(1, 200)
end

local function initialize()
	if manager then return true end
	if not (WG.Chobby and WG.Chobby.Configuration and WG.LibLobby and WG.LibLobby.CreateDiscoverySession) then return false end
	manager = Manager.New(Model, {
		createSession = WG.LibLobby.CreateDiscoverySession,
		changed = function() dirty = true end,
		inGame = function() return Spring.GetGameName() ~= "" end,
		activate = function(profile, credentials) WG.LoginWindowHandler.LoginToServer(profile, credentials) end,
		join = function(battleID)
			local battle = WG.LibLobby.lobby:GetBattle(battleID)
			if battle and not WG.Chobby.Configuration:IsValidEngineVersion(battle.engineVersion) then
				manager:Changed("That room uses another engine. Enable Chobby's different-engine support before joining.")
				return
			end
			if window then window:Dispose(); window = nil end
			WG.Chobby.interfaceRoot.TryToJoinBattle(battleID)
		end,
	})
	for _, profile in ipairs(VFS.Include(LUA_DIRNAME .. "configs/multiserver_defaults.lua", nil, VFS.RAW_FIRST)) do manager:AddProfile(profile) end
	for _, profile in ipairs(savedProfiles) do manager:AddProfile(profile) end
	local config = WG.Chobby.Configuration
	manager:AddProfile({name = "Launcher server", host = config:GetServerAddress(), port = config:GetServerPort()})
	manager:AttachPrimary(WG.LibLobby.lobby)
	return true
end

local function label(parent, text, x, y, width, height)
	return WG.Chili.TextBox:New{parent = parent, text = text, x = x, y = y, width = width,
		height = height or 24, objectOverrideFont = WG.Chobby.Configuration:GetFont(1)}
end

local function button(parent, caption, x, y, width, callback)
	return WG.Chili.Button:New{parent = parent, caption = caption, x = x, y = y, width = width, height = 34,
		objectOverrideFont = WG.Chobby.Configuration:GetFont(1), OnClick = {callback}}
end

local function popup(title, height)
	local form = WG.Chili.Window:New{parent = WG.Chobby.lobbyInterfaceHolder, x = "25%", y = "15%", width = "50%",
		height = height, caption = title, classname = "main_window", draggable = true, resizable = false}
	forms[#forms + 1] = form
	return form
end

local function field(parent, caption, y, text, secret)
	label(parent, caption, 16, y, "90%")
	return WG.Chili.EditBox:New{parent = parent, x = 16, right = 16, y = y + 24, height = 34, text = text or "",
		passwordInput = secret or false, objectOverrideFont = WG.Chobby.Configuration:GetFont(1)}
end

local function connectForm(id)
	local r = manager.records[id]
	local form = popup("Connect: " .. clean(r.profile.name), 380)
	label(form, clean(id) .. "\nLegacy TCP connection (not TLS). Use this server's own account.", 16, 32, "90%", 54)
	local username = field(form, "Username", 100)
	local password = field(form, "Password (kept in memory for this session)", 170, "", true)
	local errorText = label(form, "", 16, 240, "90%", 45)
	button(form, "Connect", 16, 300, 140, function()
		local ok, err = manager:Connect(id, username.text, password.text)
		if ok then password:SetText(""); form:Dispose() else errorText:SetText(err) end
	end)
	button(form, "Cancel", 170, 300, 120, function() password:SetText(""); form:Dispose() end)
end

local function addServerForm()
	local form = popup("Add lobby server", 420)
	local name = field(form, "Display name", 32)
	local host = field(form, "Hostname or IPv4 address (not a website URL)", 105)
	local port = field(form, "Legacy TCP port", 178, "8200")
	local errorText = label(form, "TLS-only servers are not supported by this Chobby transport.", 16, 255, "90%", 50)
	button(form, "Add server", 16, 335, 140, function()
		local id, err = manager:AddProfile({name = name.text, host = host.text, port = port.text})
		if id then form:Dispose() else errorText:SetText(err) end
	end)
	button(form, "Cancel", 170, 335, 120, function() form:Dispose() end)
end

local function chooseRoom(row)
	selected = row.key
	dirty = true
end

local function joinRoom(row)
	local function join()
		local ok, err = manager:Join(row.serverID, row.battleID)
		if not ok then manager:Changed(err) end
	end
	if row.serverID ~= manager.activeID then
		WG.Chobby.ConfirmationPopup(join,
			"Switch active lobby to " .. clean(row.serverName) .. "?\n" .. clean(row.serverID)
			.. "\n\nYour account for that server will be used. The previous server stays available for browsing.",
			nil, 480, 300)
	else join() end
end

local function render()
	if not window then return end
	serverPanel:ClearChildren()
	button(serverPanel, (not filter and "> " or "") .. "All servers", 0, 0, "95%", function() filter = nil; dirty = true end)
	local y = 44
	for _, profile in ipairs(manager:Profiles()) do
		local id = profile.id
		local r = manager.records[id]
		button(serverPanel, (filter == id and "> " or "") .. clean(profile.name), 0, y, "95%", function() filter = id; dirty = true end)
		label(serverPanel, clean(r.status), 5, y + 38, "90%", 38)
		if r.lobby == manager.primary then
			label(serverPanel, "Active account: " .. clean(manager.primary:GetMyUserName()), 5, y + 78, "90%", 32)
		elseif r.lobby then
			button(serverPanel, "Disconnect", 0, y + 78, "95%", function()
				local ok, err = manager:Disconnect(id); if not ok then manager:Changed(err) end
			end)
		else button(serverPanel, "Connect account", 0, y + 78, "95%", function() connectForm(id) end) end
		y = y + 126
	end
	button(serverPanel, "+ Add server", 0, y, "95%", addServerForm)
	roomPanel:ClearChildren()
	local rows = Model.Rows(manager.records, filter, query, waitingOnly)
	countLabel:SetText(#rows .. " rooms across connected servers")
	local picked
	for index, row in ipairs(rows) do
		if row.key == selected then picked = row end
		local b = row.battle
		local caption = clean(row.serverName) .. " | " .. clean(b.title) .. "\n"
			.. row.players .. "/" .. row.maxPlayers .. " players | " .. clean(b.mapName)
			.. " | " .. (b.isRunning and "In progress" or "Waiting") .. (b.locked and " | Locked" or "")
		WG.Chili.Button:New{parent = roomPanel, x = 0, y = (index - 1) * 70, right = 12, height = 64,
			caption = caption, classname = row.key == selected and "action_button" or "option_button",
			objectOverrideFont = WG.Chobby.Configuration:GetFont(1),
			OnClick = {function() chooseRoom(row) end}}
	end
	if #rows == 0 then label(roomPanel, "No matching rooms. Connect a server or change your filters.", 8, 8, "90%", 60) end
	details:ClearChildren()
	if not picked then picked = rows[1]; selected = picked and picked.key end
	if picked then
		local row = picked
		label(details, clean(row.serverName) .. " - " .. clean(row.serverID) .. "\n" .. clean(row.battle.title)
			.. "\n" .. clean(row.battle.mapName) .. " | " .. clean(row.battle.gameName), 8, 8, "70%", 80)
		local join = button(details, row.battle.isRunning and "Join / spectate" or "Join room", "75%", 18, "23%", function() joinRoom(row) end)
		join:SetEnabled(not row.battle.locked and not manager.pending)
	end
	statusLabel:SetText(clean(manager.message))
end

local function open()
	if not initialize() then return end
	if window then window:BringToFront(); return end
	local Chili = WG.Chili
	window = Chili.Window:New{parent = WG.Chobby.lobbyInterfaceHolder, x = "3%", y = "4%", right = "3%", bottom = "4%",
		caption = "BAR community browser - development build", classname = "main_window", resizable = false, draggable = false,
		OnDispose = {function() window = nil end}}
	local close = Chili.Button:New{parent = window, right = 12, y = 8, width = 80, height = 32, caption = "Close",
		OnClick = {function() window:Dispose(); window = nil end}}
	countLabel = label(window, "", 16, 42, "70%")
	Chili.EditBox:New{parent = window, x = 250, y = 75, right = 170, height = 34, text = query, hint = "Search rooms, maps or servers",
		OnTextModified = {function(obj) query = obj.text; dirty = true end}}
	Chili.Checkbox:New{parent = window, right = 12, y = 75, width = 145, height = 34,
		caption = "Waiting only", checked = waitingOnly, OnChange = {function(_, value) waitingOnly = value; dirty = true end}}
	serverPanel = Chili.ScrollPanel:New{parent = window, x = 14, y = 75, width = 220, bottom = 65, horizontalScrollbar = false}
	roomPanel = Chili.ScrollPanel:New{parent = window, x = 250, y = 120, right = 12, bottom = 175, horizontalScrollbar = false}
	details = Chili.Control:New{parent = window, x = 250, right = 12, bottom = 65, height = 100}
	statusLabel = Chili.TextBox:New{parent = window, text = "", x = 16, right = 16, bottom = 10, height = 42,
		objectOverrideFont = WG.Chobby.Configuration:GetFont(1)}
	render()
end

function widget:Initialize()
	WG.MultiServerBrowser = {Open = open}
end

function widget:Update()
	-- LuaMenu's Update call-in does not supply the LuaUI delta-time argument.
	local timer = Spring.GetTimer()
	local dt = Spring.DiffTimers(timer, lastTimer)
	lastTimer = timer
	if not initialize() then return end
	manager:Update(dt)
	refresh = refresh + dt
	if window and (dirty or refresh > 1) then dirty, refresh = false, 0; render() end
end

function widget:GetConfigData()
	-- Only validated public endpoints are persisted. No usernames or passwords.
	return {profiles = manager and manager:Profiles() or savedProfiles}
end

function widget:SetConfigData(data)
	savedProfiles = type(data) == "table" and type(data.profiles) == "table" and data.profiles or {}
end

function widget:Shutdown()
	if manager then manager:Shutdown() end
	if window then window:Dispose() end
	for _, form in ipairs(forms) do if not form.disposed then form:Dispose() end end
	WG.MultiServerBrowser = nil
end
