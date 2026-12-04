-- Offline tests of the real local recorder, using JSON4Lua and in-memory files.
local checks = 0
local function check(condition, message)
	assert(condition, message); checks = checks + 1
end
local Json = dofile("libs/json.lua")
local Recorder = dofile("LuaMenu/widgets/chobby/multiserver/diagnostics.lua")
local function fixture()
	local env = {files = {}, calls = {opens = 0, writes = 0, closes = 0, mkdirs = 0}, faults = {}}
	local options = {
		encode = Json.encode,
		date = function(format)
			if env.faults.date then error("secret exception text") end
			return format == "!%Y%m%dT%H%M%SZ" and "20261204T210000Z" or "2026-12-04T21:00:00Z"
		end,
		mkdir = function(path)
			env.calls.mkdirs = env.calls.mkdirs + 1
			check(path == "diagnostics", "Recorder creates only its fixed relative directory")
			if env.faults.mkdir then error("secret exception text") end
			return true
		end,
		open = function(path, mode)
			env.calls.opens = env.calls.opens + 1
			if env.faults.openThrow then error("secret exception text") end
			if env.faults.open then return nil, "secret exception text" end
			if mode == "rb" and not env.files[path] then return nil, "not found" end
			if mode == "ab" then env.files[path] = env.files[path] or "" end
			local file = {}
			function file:write(value)
				env.calls.writes = env.calls.writes + 1
				if env.faults.writeThrow then error("secret exception text") end
				if env.faults.write then return nil, "secret exception text" end
				env.files[path] = env.files[path] .. value
				return self
			end
			function file:close()
				env.calls.closes = env.calls.closes + 1
				if env.faults.closeThrow then error("secret exception text") end
				if env.faults.close then return nil, "secret exception text" end
				return true
			end
			return file
		end,
	}
	env.options = options
	env.recorder = Recorder.New(options)
	return env
end
local function lastRecord(env)
	local last
	for line in env.files[env.recorder:Status().path]:gmatch("[^\n]+") do last = line end
	return Json.decode(last)
end
local function failedSafely(env, operation, label)
	local called, result, err = pcall(operation)
	check(called and result == nil and type(err) == "string", label .. " returns a safe error")
	check(not env.recorder:Status().enabled and env.recorder:Status().error == err, label .. " disables capture")
	check(not err:find("secret exception text", 1, true), label .. " does not expose underlying error text")
end

local e = fixture()
check(not e.recorder:Status().enabled and e.calls.opens == 0, "Recorder is opt-in and does not create files on construction")
check(e.recorder:Record("ignored", {user = "Nobody"}) == false and e.calls.opens == 0, "Disabled record does no file I/O")
e.files["diagnostics/telemetry-20261204T210000Z-1.jsonl"] = "previous capture\n"
check(e.recorder:Start(), "Capture starts")
local firstPath = e.recorder:Status().path
check(firstPath == "diagnostics/telemetry-20261204T210000Z-2.jsonl", "Existing capture is skipped")
check(e.files["diagnostics/telemetry-20261204T210000Z-1.jsonl"] == "previous capture\n", "Existing capture is preserved")
local opened = e.calls.opens
check(e.recorder:Start() and e.calls.opens == opened, "Starting an active capture is idempotent")
check(e.recorder:Record("login", {username = "CommunityUser", host = "community.example", hardwareHash = "hardware-id"}), "A record is appended")
local entry = lastRecord(e)
check(entry.schema == 1 and entry.timestamp == "2026-12-04T21:00:00Z" and entry.category == "login", "JSONL envelope identifies schema, time and category")
check(entry.data.username == "CommunityUser" and entry.data.hardwareHash == "hardware-id", "Diagnostic username and hardware identifiers remain visible")
check(e.recorder:Status().count == 1 and e.recorder:Status().bytes == #e.files[firstPath], "Successful writes update record and byte counters")

local rawSecret, hashSecret, tokenSecret = "raw+secret.[%]", "HASH(raw+secret.[%])", "session-secret-token"
e.recorder:RememberSecret(rawSecret)
e.recorder:RememberSecret(hashSecret)
e.recorder:RememberSecret(tokenSecret)
check(not e.recorder:RememberSecret(42) and not e.recorder:RememberSecret(""), "Non-string and empty secrets are ignored")
check(e.recorder:Record("event-" .. rawSecret, {
	password = "unremembered-password", passwordHash = "unremembered-hash",
	token = "unremembered-token", session_token = "unremembered-session",
	Authorization = "Bearer unseen-auth", cookie = "unseen-cookie",
	loginData = {"User", "hidden-array-password"}, raw = "hidden-wire-command",
	compressedLog = "hidden-archive", raw_log_contents = "hidden-log-contents",
	nested = {Password = "nested-password", text = "before " .. hashSecret .. " after " .. tokenSecret},
	["key-" .. rawSecret] = "value-" .. rawSecret,
}), "Sensitive data is sanitized before serialization")
local contents = e.files[firstPath]
for _, secret in ipairs({rawSecret, hashSecret, tokenSecret, "unremembered-password", "unremembered-hash", "unremembered-token",
	"unremembered-session", "unseen-auth", "unseen-cookie", "hidden-array-password", "hidden-wire-command",
	"hidden-archive", "hidden-log-contents", "nested-password"}) do
	check(not contents:find(secret, 1, true), "Sensitive sentinel is absent: " .. secret)
end
entry = lastRecord(e)
check(entry.data.nested.text == "before [redacted] after [redacted]", "Plain-string redaction handles punctuation and longest secrets first")
check(entry.category == "event-[redacted]" and entry.data["key-[redacted]"] == "[redacted]", "Remembered secrets are removed from categories and keys")
check(e.recorder:Record("text", {message = 'LOGIN Player wire-password 0 * client\nREGISTER Player register-password email\n'
	.. 'password="quoted password" token=bare-token&username=Player\nAuthorization: Bearer auth-header-token\nCookie: session=cookie-token\n'
	.. '{"sessionToken":"json-token","username":"Player"}'}), "Recognizable credential text is sanitized")
entry = lastRecord(e)
for _, secret in ipairs({"wire-password", "register-password", "quoted password", "bare-token", "auth-header-token", "cookie-token", "json-token"}) do
	check(not entry.data.message:find(secret, 1, true), "Recognizable credential text is absent: " .. secret)
end

local roster = {}
for i = 1, 2000 do roster[i] = "Player" .. i end
check(e.recorder:Record("roster", {users = roster}), "Large rosters can be recorded")
entry = lastRecord(e)
check(#entry.data.users == 2000 and entry.data.users[2000] == "Player2000", "Roster arrays retain order and all entries")
local cyclic = {}; cyclic.self = cyclic
local deep, nested = {}, {}; deep.next = nested
for _ = 1, 12 do nested.next = {}; nested = nested.next end
check(e.recorder:Record("bounded", {cycle = cyclic, deep = deep, nan = 0 / 0, infinity = math.huge,
	callback = function() end, text = string.rep("x", 70000)}), "Cycles, excessive depth, long strings and unsupported values are bounded")
entry = lastRecord(e)
check(entry.data.cycle.self == "[omitted: cycle]" and entry.data.nan == "[omitted: non-finite number]", "Unsafe values become explicit omission markers")
check(#entry.data.text == 65536 + #"[truncated]", "Long strings have a fixed size bound")
check(e.files[firstPath]:find("[omitted: depth limit]", 1, true), "Excessive nesting is omitted")
local many = {}; for i = 1, 51000 do many["password" .. i] = "secret" end
check(e.recorder:Record("many", many) and lastRecord(e).data.__truncated, "Sensitive-only tables also obey the value limit")

local before = e.recorder:Status()
e.recorder:Stop()
local after = e.recorder:Status()
check(not after.enabled and after.path == before.path and after.count == before.count and after.bytes == before.bytes, "Stopping retains useful capture status")
check(e.recorder:Record("late callback", {}) == false and #e.files[firstPath] == before.bytes, "Late callbacks cannot append after stopping")
check(e.recorder:Start() and e.recorder:Status().path ~= firstPath, "Restart creates a separate capture")
check(e.recorder:Record("next", {text = rawSecret}) and lastRecord(e).data.text == rawSecret, "Stopping clears remembered secrets")

for _, fault in ipairs({"mkdir", "openThrow", "open", "closeThrow", "close", "date"}) do
	local f = fixture(); f.faults[fault] = true
	failedSafely(f, function() return f.recorder:Start() end, "Start " .. fault .. " failure")
end
for _, fault in ipairs({"openThrow", "open", "writeThrow", "write", "closeThrow", "close", "date"}) do
	local f = fixture(); assert(f.recorder:Start()); f.faults[fault] = true
	local oldCloses = f.calls.closes
	failedSafely(f, function() return f.recorder:Record("test", {}) end, "Record " .. fault .. " failure")
	if fault == "write" or fault == "writeThrow" then check(f.calls.closes == oldCloses + 1, "Failed writes still close their file") end
end
local badEncoder = fixture()
badEncoder.recorder.encode = function() error("secret exception text") end
assert(badEncoder.recorder:Start())
failedSafely(badEncoder, function() return badEncoder.recorder:Record("test", {}) end, "Encoder exception")
local invalidEncoder = fixture()
invalidEncoder.recorder.encode = function() return {} end
assert(invalidEncoder.recorder:Start())
failedSafely(invalidEncoder, function() return invalidEncoder.recorder:Record("test", {}) end, "Invalid encoder result")
local badDate = fixture()
badDate.recorder.date = function() return "../../outside" end
failedSafely(badDate, function() return badDate.recorder:Start() end, "Invalid filename timestamp")

local capped = fixture()
assert(capped.recorder:Start())
local chunk = string.rep("x", 65536)
while capped.recorder:Record("large", {value = chunk}) do end
check(not capped.recorder:Status().enabled and capped.recorder:Status().error:find("10 MiB", 1, true), "Capture stops at its size cap")
check(capped.recorder:Status().bytes <= 10 * 1024 * 1024 and #capped.files[capped.recorder:Status().path] == capped.recorder:Status().bytes, "Size cap never writes beyond 10 MiB")
check(capped.recorder:Status().count > 100, "Cap test exercises accumulated real JSON records")

local defaults = fixture()
local oldJson, oldSpring, oldIO, oldOS = _G.Json, _G.Spring, _G.io, _G.os
_G.Json, _G.Spring = Json, {CreateDir = defaults.options.mkdir}
_G.io, _G.os = {open = defaults.options.open}, {date = defaults.options.date}
local defaultRecorder = Recorder.New()
check(not defaultRecorder:Status().enabled and defaultRecorder:Start(), "Default dependencies support opt-in capture")
check(defaultRecorder:Record("default", {username = "Example"}), "Default JSON encoder and I/O functions write records")
local defaultEntry = Json.decode(defaults.files[defaultRecorder:Status().path])
check(defaultEntry.data.username == "Example", "Default encoder creates valid JSON")
defaultRecorder:Stop()
_G.Json, _G.Spring, _G.io, _G.os = oldJson, oldSpring, oldIO, oldOS
print("PASS: " .. checks .. " local diagnostic recorder checks")
