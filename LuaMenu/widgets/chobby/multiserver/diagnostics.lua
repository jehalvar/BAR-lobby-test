-- SPDX-License-Identifier: GPL-2.0-or-later
-- Opt-in, local-only diagnostic records. This module has no network operations.
local Recorder = {}
Recorder.__index = Recorder

local MAX_BYTES = 10 * 1024 * 1024
local MAX_DEPTH, MAX_VALUES, MAX_STRING = 8, 50000, 65536
local sequence = 0

local function close(file)
	local ok, result = pcall(function() return file:close() end)
	return ok and result ~= nil and result ~= false
end

local function sensitive(key)
	local name = key:lower():gsub("[^%a%d]", "")
	return name:find("password", 1, true) or name:find("token", 1, true)
		or name:find("authorization", 1, true) or name:find("cookie", 1, true)
		or name:find("secret", 1, true) or name:find("credential", 1, true)
		or name == "pass" or name == "passwd" or name == "pwd" or name == "apikey"
		or name == "logindata" or name == "raw" or name == "rawpayload"
		or name == "rawcommand" or name == "rawmessage" or name == "log"
		or name:sub(1, 3) == "raw" or name:sub(1, 10) == "compressed"
		or name == "rawlog" or name == "compressedlog" or name == "compressedlogs"
		or name == "infolog" or name == "fullinfolog" or name == "crashlog"
		or name == "logcontents" or name == "infologcontents" or name == "compressedpayload"
end

local function marker(secrets)
	local result = "[redacted]"
	for _, secret in ipairs(secrets) do
		if result:find(secret, 1, true) then return "" end
	end
	return result
end

local function redact(value, secrets, replacement)
	for _, secret in ipairs(secrets) do
		local parts, offset = {}, 1
		while true do
			local first, last = value:find(secret, offset, true)
			if not first then break end
			parts[#parts + 1] = value:sub(offset, first - 1)
			parts[#parts + 1] = replacement
			offset = last + 1
		end
		if offset > 1 then
			parts[#parts + 1] = value:sub(offset)
			value = table.concat(parts)
		end
	end
	-- Defense in depth for recognizable protocol/debug text. This is not a
	-- general scrubber for arbitrary logs; callers must omit raw log bodies.
	for _, command in ipairs({"LOGIN", "REGISTER"}) do
		value = value:gsub("(%f[%w]" .. command .. "%s+%S+%s+)(%S+)", function(prefix) return prefix .. replacement end)
	end
	value = value:gsub("([Aa][Uu][Tt][Hh][Oo][Rr][Ii][Zz][Aa][Tt][Ii][Oo][Nn]%s*:%s*)[^\r\n]+", function(prefix) return prefix .. replacement end)
	value = value:gsub("([Cc][Oo][Oo][Kk][Ii][Ee]%s*:%s*)[^\r\n]+", function(prefix) return prefix .. replacement end)
	value = value:gsub("%f[%w_%-]([%w_%-]+)([\"']?%s*[:=]%s*)([\"'])(.-)%3", function(key, separator, quote, content)
		return key .. separator .. quote .. (sensitive(key) and replacement or content) .. quote
	end)
	value = value:gsub("%f[%w_%-]([%w_%-]+)([\"']?%s*[:=]%s*)([^%s&,;]+)", function(key, separator, content)
		if content:sub(1, 1) == '"' or content:sub(1, 1) == "'" then return key .. separator .. content end
		return key .. separator .. (sensitive(key) and replacement or content)
	end)
	if #value > MAX_STRING then return value:sub(1, MAX_STRING) .. "[truncated]" end
	return value
end

local function sanitize(value, secrets, replacement, state, depth)
	state.count = state.count + 1
	if state.count > MAX_VALUES then return "[omitted: value limit]" end
	if depth > MAX_DEPTH then return "[omitted: depth limit]" end
	local kind = type(value)
	if kind == "string" then return redact(value, secrets, replacement) end
	if kind == "number" then
		if value ~= value or value == math.huge or value == -math.huge then return "[omitted: non-finite number]" end
		return value
	end
	if kind == "boolean" or kind == "nil" then return value end
	if kind ~= "table" then return "[omitted: unsupported type]" end
	if state.seen[value] then return "[omitted: cycle]" end
	state.seen[value] = true
	local result = {}
	for key, child in pairs(value) do
		if state.count >= MAX_VALUES then result.__truncated = true; break end
		state.count = state.count + 1
		if type(key) == "string" then
			local safeKey = redact(key, secrets, replacement)
			result[safeKey] = sensitive(key) and replacement or sanitize(child, secrets, replacement, state, depth + 1)
		elseif type(key) == "number" and key == key and key ~= math.huge and key ~= -math.huge then
			result[key] = sanitize(child, secrets, replacement, state, depth + 1)
		end
	end
	state.seen[value] = nil
	return result
end

function Recorder.New(options)
	options = type(options) == "table" and options or {}
	return setmetatable({
		encode = options.encode or (Json and Json.encode),
		open = options.open or (io and io.open),
		mkdir = options.mkdir or (Spring and Spring.CreateDir),
		date = options.date or (os and os.date),
		enabled = false, path = nil, count = 0, bytes = 0, error = nil, secrets = {},
	}, Recorder)
end

function Recorder:Fail(message)
	self.enabled, self.error, self.secrets = false, message, {}
	return nil, message
end

function Recorder:Start()
	if self.enabled then return true end
	if type(self.encode) ~= "function" then return self:Fail("Diagnostic JSON encoder is unavailable") end
	local ok, created = pcall(self.mkdir, "diagnostics")
	if not ok or created == false then return self:Fail("Unable to create the local diagnostics directory") end
	local dated, stamp = pcall(self.date, "!%Y%m%dT%H%M%SZ")
	if not dated or type(stamp) ~= "string" or not stamp:match("^%d%d%d%d%d%d%d%dT%d%d%d%d%d%dZ$") then
		return self:Fail("Unable to timestamp the diagnostic capture")
	end
	for _ = 1, 1000 do
		sequence = sequence + 1
		local path = "diagnostics/telemetry-" .. stamp .. "-" .. sequence .. ".jsonl"
		local opened, existing = pcall(self.open, path, "rb")
		if not opened then return self:Fail("Unable to check the diagnostic capture path") end
		if existing then
			if not close(existing) then return self:Fail("Unable to close the diagnostic capture file") end
		else
			local writable, file = pcall(self.open, path, "ab")
			if not writable or not file then return self:Fail("Unable to create the diagnostic capture file") end
			if not close(file) then return self:Fail("Unable to close the diagnostic capture file") end
			self.enabled, self.path, self.count, self.bytes, self.error = true, path, 0, 0, nil
			return true
		end
	end
	return self:Fail("Unable to find an unused diagnostic capture path")
end

function Recorder:Stop()
	self.enabled, self.secrets = false, {}
	return true
end

function Recorder:RememberSecret(value)
	if type(value) ~= "string" or value == "" then return false end
	for _, secret in ipairs(self.secrets) do if secret == value then return true end end
	self.secrets[#self.secrets + 1] = value
	-- Redact a complete longer secret before any shorter secret it contains.
	table.sort(self.secrets, function(a, b) return #a > #b end)
	return true
end

function Recorder:Record(kind, data)
	if not self.enabled then return false end
	local dated, timestamp = pcall(self.date, "!%Y-%m-%dT%H:%M:%SZ")
	if not dated or type(timestamp) ~= "string" then return self:Fail("Unable to timestamp the diagnostic event") end
	local safe, record = pcall(function()
		local replacement = marker(self.secrets)
		return {
			schema = 1,
			timestamp = timestamp,
			category = type(kind) == "string" and redact(kind, self.secrets, replacement) or "unknown",
			data = sanitize(data == nil and {} or data, self.secrets, replacement, {count = 0, seen = {}}, 1),
		}
	end)
	if not safe then return self:Fail("Unable to sanitize the diagnostic event") end
	local encoded, payload = pcall(self.encode, record)
	if not encoded or type(payload) ~= "string" then return self:Fail("Unable to encode the diagnostic event") end
	local line = payload .. "\n"
	if self.bytes + #line > MAX_BYTES then return self:Fail("Local diagnostic capture reached its 10 MiB limit") end
	local opened, file = pcall(self.open, self.path, "ab")
	if not opened or not file then return self:Fail("Unable to open the diagnostic capture file") end
	local written, result = pcall(function() return file:write(line) end)
	local closed = close(file)
	if not written or result == nil or result == false then return self:Fail("Unable to write the diagnostic capture file") end
	if not closed then return self:Fail("Unable to close the diagnostic capture file") end
	self.count, self.bytes = self.count + 1, self.bytes + #line
	return true
end

function Recorder:Status()
	return {enabled = self.enabled, path = self.path, count = self.count, bytes = self.bytes, error = self.error}
end

return Recorder
