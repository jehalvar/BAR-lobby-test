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

function Manager:PrimaryEndpointID()
	local p = self.primary and self.model.Profile({host = self.primary.host, port = self.primary.port})
	return p and p.id
end

function Manager:PrimaryBusy(id)
	if self:PrimaryEndpointID() ~= id then return false end
	local status = self.primary:GetConnectionStatus()
	return status == "connected" or status == "connecting" or status == "disconnected"
end

local function editable(self, id)
	if self.pending then return nil, "Wait for the current server switch" end
	local r = self.records[id]
	if not r then return nil, "Unknown server" end
	if self:PrimaryBusy(id) then return nil, "Disconnect the active account before changing this server" end
	if r.lobby and r.lobby ~= self.primary then return nil, "Disconnect this server before changing it" end
	return r
end

function Manager:RemoveProfile(id)
	local r, err = editable(self, id)
	if not r then return nil, err end
	self.records[id], self.credentials[id] = nil, nil
	if self.activeID == id then self.activeID = nil end
	self:Changed("Server removed")
	return true
end

function Manager:UpdateProfile(id, input)
	local r, err = editable(self, id)
	if not r then return nil, err end
	local p
	p, err = self.model.Profile(input)
	if not p then return nil, err end
	if p.id ~= id and self.records[p.id] then return nil, "That server endpoint is already listed" end
	-- Editing a label/address cannot silently enable an unsupported content source.
	p.customContent = p.customContent or r.profile.customContent
	self.records[id], self.credentials[id], self.credentials[p.id] = nil, nil, nil
	if self.activeID == id then self.activeID = nil end
	r.profile, r.lobby, r.ready, r.status = p, nil, false, "Disconnected"
	self.records[p.id] = r
	self:Changed("Server updated")
	return p.id
end

function Manager:CancelHandoff(message)
	local handoff = self.handoff
	if handoff then
		for _, id in ipairs({handoff.id, handoff.oldID}) do
			local r = self.records[id]
			if r and not r.lobby then r.ready, r.status = false, "Disconnected" end
		end
	end
	self.pending, self.handoff = nil, nil
	if message then self:Changed(message) end
end

function Manager:JoinActive(battleID)
	local ok, err = self.hooks.join(battleID)
	if ok == false or err then return nil, err or "Unable to join that room" end
	return true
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
			-- A manual login may choose another endpoint outside this manager.
			for _, previous in pairs(self.records) do
				if previous ~= r and previous.lobby == primary then
					previous.lobby, previous.ready, previous.status = nil, false, "Disconnected"
				end
			end
			if self.handoff and self.handoff.id ~= r.profile.id then self:CancelHandoff() end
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
			self:After(0, function()
				if self.pending ~= pending or self.activeID ~= pending.id or not r.ready then return end
				self.pending = nil
				local battle = primary:GetBattle(pending.battleID)
				if self.model.SameBattle(pending.battle, battle) then
					local ok, err = self:JoinActive(pending.battleID)
					self:Changed(ok and ("Joining on " .. r.profile.name) or err)
				else self:Changed("That room closed or changed during the switch. Select a room again.") end
			end)
		end
		self:Changed()
	end)
	listen("OnDisconnected", function()
		local r = record()
		if r then r.ready, r.status = false, "Disconnected" end
		if not self.switching then self:CancelHandoff() end
		self:Changed()
	end)
	listen("OnDenied", function()
		local r = record()
		if r then self.credentials[r.profile.id] = nil; r.ready = false end
		self:CancelHandoff("Active-server login was refused. Use its login window to resolve this.")
	end)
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
	session.loginData, session._oldData, session.listeners, session._listenerCache = nil, nil, {}, nil
end

function Manager:Connect(id, user, password)
	if self.closed then return nil, "The server browser has closed" end
	local r = self.records[id]
	if not r then return nil, "Unknown server" end
	if self.pending then return nil, "Wait for the current server switch" end
	if self:PrimaryBusy(id) then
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
	r.started, r.retryAt, r.heartbeat = self.time, self.time + 5, nil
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
	if self.closed then return nil, "The server browser has closed" end
	local r = self.records[id]
	if self.pending then return nil, "A server switch is already in progress" end
	if not r or not r.ready then return nil, "Reconnect that server first" end
	local battle = r.lobby:GetBattle(battleID)
	if not battle then return nil, "That room has closed" end
	if battle.locked then return nil, "That room is locked" end
	if r.profile.customContent then return nil, "This server needs its content-aware launcher. Browsing is supported; joining is not yet integrated." end
	if r.lobby == self.primary then return self:JoinActive(battleID) end
	if self.hooks.inGame() then return nil, "Finish or leave your current game before switching servers" end
	if self.primary:GetMyBattleID() then return nil, "Leave your current room before switching servers" end
	if not self.credentials[id] then return nil, "Sign in to this server again" end
	local oldID, old = self.activeID, self.records[self.activeID]
	local oldCredentials = oldID and self.credentials[oldID]
	self:CancelHandoff()
	local snapshot = {}
	for _, key in ipairs({"founder", "ip", "port", "engineVersion", "gameName"}) do snapshot[key] = battle[key] end
	local pending = {id = id, oldID = oldID, battleID = battleID, battle = snapshot, deadline = self.time + 120}
	self.pending, self.handoff, self.switching = pending, pending, true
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
		pending.activated = true
		r.lobby, self.activeID = self.primary, id
		self.hooks.activate(r.profile, self.credentials[id])
	end)
	self:After(4, function()
		if self.handoff == pending and pending.activated and old and self.records[oldID] == old
			and oldID ~= self.activeID and oldCredentials and not old.lobby then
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
	-- Expire before running scheduled actions (a suspended app may jump ahead).
	if self.pending and self.time >= self.pending.deadline then
		self:CancelHandoff("Server switch timed out. Check the login window, then select a room again.")
	end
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
end

function Manager:Shutdown()
	self.closed = true
	for _, r in pairs(self.records) do self:StopAuxiliary(r) end
	for _, item in ipairs(self.primaryListeners) do self.primary:RemoveListener(item[1], item[2]) end
	self.credentials, self.tasks, self.pending, self.handoff = {}, {}, nil, nil
end

return Manager
