-- SPDX-License-Identifier: GPL-2.0-or-later
-- Restrict auxiliary sessions to discovery. They cannot launch games, execute
-- private-chat commands, or modify the active lobby's relationship/party state.
return function(session)
	local allowed = {
		TASSERVER = true, ACCEPTED = true, DENIED = true, LOGININFOEND = true,
		QUEUED = true, AGREEMENT = true, AGREEMENTEND = true, REDIRECT = true,
		PONG = true, SERVERMSG = true, ADDUSER = true, REMOVEUSER = true,
		CLIENTSTATUS = true, BATTLEOPENED = true, BATTLECLOSED = true,
		JOINEDBATTLE = true, LEFTBATTLE = true, UPDATEBATTLEINFO = true,
		["s.battle.update_lobby_title"] = true, ["s.battle.teams"] = true,
		["s.system.disconnect"] = true,
	}
	local receive = session._OnCommandReceived
	session._OnCommandReceived = function(self, command, arguments, id)
		if allowed[command] then return receive(self, command, arguments, id) end
	end
	-- Never use the reconnect loop with credentials after a background disconnect.
	session.Reconnect = function() end
	session.ConnectToBattle = function() end
	session.JoinBattle = function() end
	session._OnConnect = function(self)
		self.disconnectTime = nil
		self:_CallListeners("OnConnect")
	end
	return session
end
