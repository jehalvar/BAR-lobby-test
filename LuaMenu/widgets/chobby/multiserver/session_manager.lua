-- SPDX-License-Identifier: GPL-2.0-or-later
-- UI/engine-independent session lifecycle. Only the primary session may join games.
local Manager = {}
Manager.__index = Manager

function Manager.New(model, hooks)
	return setmetatable({model = model, hooks = hooks, records = {}, credentials = {},
		time = 0, tasks = {}, primaryListeners = {}, message = "Connect a server to browse its rooms."}, Manager)
end

function Manager:Changed(message)
	if message then self.message = message end
	if self.hooks.changed then self.hooks.changed() end
end

function Manager:AddProfile(input)
	local p, err = self.model.Profile(input)
	if not p then return nil, err end
	if self.records[p.id] then return p.id end
	self.records[p.id] = {profile = p, status = "Disconnected", ready = false}
	self:Changed()
	return p.id
end

function Manager:Profiles()
	local result = {}
	for _, r in pairs(self.records) do result[#result + 1] = r.profile end
	table.sort(result, function(a, b) return a.name < b.name end)
	return result
end

function Manager:After(seconds, fn)
	self.tasks[#self.tasks + 1] = {at = self.time + seconds, fn = fn}
end

function Manager:AttachPrimary(primary)
	self.primary = primary
	local function listen(event, callback)
		primary:AddListener(event, callback)
		self.primaryListeners[#self.primaryListeners + 1] = {event, callback}
	end
	local function record()
		local p = self.model.Profile({host = primary.host, port = primary.port})
		return p and self.records[p.id]
	end
	listen("OnAccepted", function()
		local r = record()
		if not r then
			local id = self:AddProfile({host = primary.host, port = primary.port, name = primary.host})
			r = id and self.records[id]
		end
		if r then
			-- A normal Chobby login can supersede an auxiliary connection.
			if r.lobby and r.lobby ~= primary then self:StopAuxiliary(r) end
			r.lobby, r.status, r.ready = primary, "Loading rooms", false
			self.activeID = r.profile.id
			local login = primary.loginData
			if login and type(login[1]) == "string" and type(login[2]) == "string" then
				self.credentials[r.profile.id] = {user = login[1], password = login[2]}
			end
		end
		self:Changed()
	end)
	listen("OnLoginInfoEnd", function()
		local r = record()
		if r then r.ready, r.status = true, "Connected (active)" end
		local pending = self.pending
		if pending and r and pending.id == r.profile.id then
			self.pending = nil
			self:After(0, function()
				if self.activeID ~= pending.id or not r.ready then return end
				local battle = primary:GetBattle(pending.battleID)
				if self.model.SameBattle(pending.battle, battle) then
					self.hooks.join(pending.battleID)
					self:Changed("Joining on " .. r.profile.name)
				else self:Changed("That room closed or changed during the switch. Select a room again.") end
			end)
		end
		self:Changed()
	end)
	listen("OnDisconnected", function()
		local r = record()
		if r then r.ready, r.status = false, "Disconnected" end
		if self.pending and not self.switching then self.pending = nil end
		self:Changed()
	end)
	listen("OnDenied", function() self.pending = nil; self:Changed("Active-server login was refused. Use its login window to resolve this.") end)
	-- Bind an already logged-in session when the widget is loaded late.
	if primary:GetConnectionStatus() == "connected" then
		local id = self:AddProfile({host = primary.host, port = primary.port, name = primary.host})
		if id then
			local r = self.records[id]
			r.lobby, r.ready, r.status, self.activeID = primary, primary.loginInfoEndSent == true, "Connected (active)", id
			local login = primary.loginData
			if login and type(login[1]) == "string" and type(login[2]) == "string" then
				self.credentials[id] = {user = login[1], password = login[2]}
			end
		end
	end
end

function Manager:StopAuxiliary(r)
	local session = r.lobby
	if not session or session == self.primary then return end
	-- Invalidate callbacks before closing: Disconnect itself emits events.
	r.lobby, r.ready = nil, false
	session:Disconnect()
	session.loginData, session._oldData = nil, nil
end

function Manager:Connect(id, user, password)
	local r = self.records[id]
	if not r then return nil, "Unknown server" end
	if self.pending then return nil, "Wait for the current server switch" end
	if r.lobby == self.primary and self.primary:GetConnectionStatus() == "connected" then
		return nil, "This is the active server. Use Chobby's normal account controls."
	end
	if type(user) ~= "string" or #user == 0 or user:find("[%s%c]") or #user > 64 then
		return nil, "Enter a valid server username"
	end
	if type(password) ~= "string" or #password == 0 or password:find("[%c]") then return nil, "Enter a password" end
	if r.retryAt and self.time < r.retryAt then return nil, "Please wait a few seconds before reconnecting" end
	self.credentials[id] = {user = user, password = password}
	self:StopAuxiliary(r)
	local session = self.hooks.createSession()
	r.lobby, r.ready, r.status = session, false, "Connecting"
	r.started, r.retryAt = self.time, self.time + 5
	local function current() return not self.closed and r.lobby == session end
	local function stop(message)
		if not current() then return end
		self:StopAuxiliary(r)
		self.credentials[id] = nil
		r.status = message
		self:Changed(r.profile.name .. ": " .. message)
	end
	session:AddListener("OnConnect", function()
		if current() then session:Login(user, password, 3, nil, "BAR-lobby-test") end
	end)
	session:AddListener("OnAccepted", function()
		if current() then r.status = "Loading rooms"; self:Changed() end
	end)
	session:AddListener("OnLoginInfoEnd", function()
		if current() then r.ready, r.status = true, "Connected"; self:Changed() end
	end)
	session:AddListener("OnQueued", function()
		if current() then r.status, r.heartbeat = "Login queue", self.time + 30; self:Changed() end
	end)
	session:AddListener("OnDenied", function() stop("Login refused; check this server's account or restrictions") end)
	session:AddListener("OnDisconnected", function() stop("Disconnected; reconnect when ready") end)
	session:AddListener("OnRedirect", function() stop("Server requested a redirect; update its address explicitly") end)
	session:AddListener("OnAgreementEnd", function()
		stop("Agreement/verification required; sign in through the regular lobby first")
	end)
	session:AddListener("OnServerMSG", function(_, message)
		if current() then self:Changed(r.profile.name .. ": " .. tostring(message):sub(1, 500)) end
	end)
	session:Connect(r.profile.host, r.profile.port, user, password, 3, nil, "BAR-lobby-test")
	self:Changed()
	return true
end

function Manager:Disconnect(id)
	local r = self.records[id]
	if not r then return end
	if self.pending then return nil, "Wait for the current server switch" end
	if r.lobby == self.primary then return nil, "This is the active server. Use Chobby's normal logout controls." end
	self:StopAuxiliary(r)
	self.credentials[id], r.ready, r.status = nil, false, "Disconnected"
	self:Changed()
	return true
end

function Manager:Join(id, battleID)
	local r = self.records[id]
	if self.pending then return nil, "A server switch is already in progress" end
	if not r or not r.ready then return nil, "Reconnect that server first" end
	local battle = r.lobby:GetBattle(battleID)
	if not battle then return nil, "That room has closed" end
	if battle.locked then return nil, "That room is locked" end
	if r.profile.customContent then return nil, "This server needs its content-aware launcher. Browsing is supported; joining is not yet integrated." end
	if r.lobby == self.primary then self.hooks.join(battleID); return true end
	if self.hooks.inGame() then return nil, "Finish or leave your current game before switching servers" end
	if self.primary:GetMyBattleID() then return nil, "Leave your current room before switching servers" end
	if not self.credentials[id] then return nil, "Sign in to this server again" end
	local oldID, old = self.activeID, self.records[self.activeID]
	local oldCredentials = oldID and self.credentials[oldID]
	local pending = {id = id, battleID = battleID, battle = battle, deadline = self.time + 120}
	self.pending, self.switching = pending, true
	self:StopAuxiliary(r)
	self.primary:Disconnect()
	-- The stock reconnect loop retains the previous endpoint in _oldData.
	-- A slow target login must never reconnect that account to the old server.
	self.primary._oldData, self.primary.disconnectTime = nil, nil
	self.switching = false
	if old then old.lobby, old.ready, old.status = nil, false, "Reconnecting for browsing" end
	r.status = "Switching active server"
	self:Changed("Switching to " .. r.profile.name .. "...")
	-- Chobby's existing login flow also waits three seconds after a disconnect.
	self:After(3, function()
		if self.pending ~= pending then return end
		r.lobby, self.activeID = self.primary, id
		self.hooks.activate(r.profile, self.credentials[id])
	end)
	self:After(4, function()
		if old and oldID ~= self.activeID and oldCredentials and not old.lobby then
			-- Restore the old server only after the handoff; avoid two logins to one endpoint.
			local activePending = self.pending
			self.pending = nil
			self:Connect(oldID, oldCredentials.user, oldCredentials.password)
			self.pending = activePending
		end
	end)
	return true
end

function Manager:Update(dt)
	if self.closed then return end
	self.time = self.time + dt
	local tasks = self.tasks
	self.tasks = {}
	for _, task in ipairs(tasks) do
		if task.at <= self.time then task.fn() else self.tasks[#self.tasks + 1] = task end
	end
	for _, r in pairs(self.records) do
		local session = r.lobby
		if session and session ~= self.primary then
			session:Update()
			if r.lobby == session and not r.ready and self.time - r.started > 120 then
				self:StopAuxiliary(r); self.credentials[r.profile.id] = nil; r.status = "Login timed out"
				self:Changed()
			elseif r.lobby == session and r.heartbeat and self.time >= r.heartbeat and not r.ready then
				session:SendCustomCommand("c.auth.login_queue_heartbeat")
				r.heartbeat = self.time + 30
			end
		end
	end
	if self.pending and self.time >= self.pending.deadline then
		self.pending = nil
		self:Changed("Server switch timed out. Check the login window, then select a room again.")
	end
end

function Manager:Shutdown()
	self.closed = true
	for _, r in pairs(self.records) do self:StopAuxiliary(r) end
	for _, item in ipairs(self.primaryListeners) do self.primary:RemoveListener(item[1], item[2]) end
	self.credentials, self.tasks, self.pending = {}, {}, nil
end

return Manager
