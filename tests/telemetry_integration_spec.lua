-- Offline integration checks for the real analytics widget, recorder and LOGIN
-- protocol. Only an in-memory filesystem and simulated lobby sockets are used.
local checks, now, socketCreates = 0, 0, 0
local files, connections, sends, delayed, errors = {}, {}, {}, {}, {}
local failDiagnosticWrite, failMarkerWrite = false, false
local openedFiles = {}
local realOpen, realRemove, realDate = io.open, os.remove, os.date
local MARKER = 'local-telemetry.enabled'
local OFFICIAL, COMMUNITY = 'server4.beyondallreason.info', 'community.example'
local function check(condition, message)
    assert(condition, message); checks = checks + 1
end
local function isCapture(path) return path:match('^diagnostics/telemetry%-[%w%-]+%.jsonl$') end
io.open = function(path, mode)
    assert(path == MARKER or isCapture(path), 'Unexpected filesystem access: ' .. tostring(path))
    if mode == 'rb' and files[path] == nil then return nil end
    if mode == 'w' then files[path] = '' end
    if mode == 'ab' then files[path] = files[path] or '' end
    local file = {path = path, mode = mode}
    openedFiles[#openedFiles + 1] = file
    function file:write(value)
        assert(not self.closed, 'Write after close')
        if failDiagnosticWrite and isCapture(path) then error('simulated disk failure') end
        if failMarkerWrite and path == MARKER then error('simulated marker write failure') end
        files[path] = files[path] .. value
        return self
    end
    function file:close() self.closed = true; return true end
    return file
end
os.remove = function(path)
    assert(path == MARKER, 'Unexpected file removal')
    files[path] = nil
    return true
end
os.date = function(format)
    if format == '!%Y%m%dT%H%M%SZ' then return '20261204T120000Z' end
    return '2026-12-04T12:00:00Z'
end
Spring = {
    GetTimer = function() return now end, DiffTimers = function(a,b) return a-b end,
    GetConfigInt = function(name, default) return name == 'LuaSocketEnabled' and 1 or default end,
    GetGameName = function() return '' end, Echo = function() end,
    Log = function(_, level, ...)
        if level == 'error' then errors[#errors + 1] = table.concat({...}, ' ') end
    end,
    CreateDir = function(path) assert(path == 'diagnostics'); return true end,
    Utilities = {Base64Encode = function(value) return 'B64(' .. value .. ')' end},
}
LOG = {ERROR = 'error', WARNING = 'warning', NOTICE = 'notice', DEBUG = 'debug'}
Platform = {gpu = 'Fixture GPU', osFamily = 'Windows', osName = 'Fixture OS',
    hwConfig = 'Fixture CPU; 16 GB, fixture', glVersionShort = 'fixture', glRenderer = 'Fixture renderer',
    macAddrHash = 'MAC_FIXTURE_ABC', sysInfoHash = '0123456789abcdef0123456789abcdef'}
tracy = {stub = true, ZoneBeginN = function() end, ZoneEnd = function() end}
gl = {}
VFS = {
    RAW = 1, RAW_FIRST = 2, Include = function(path) return dofile(path) end,
    FileExists = function(path) return files[path] ~= nil end,
    GetLoadedArchives = function() return {'BYAR Chobby fixture-version'} end,
    GetFileAbsolutePath = function() return '/fixture-runtime/infolog.txt' end,
    CalculateHash = function(value) return 'HASH(' .. value .. ')' end,
    LoadFile = function() return nil end, DirList = function() return {} end,
}
Json = dofile('libs/json.lua')
socket = {tcp = function()
    socketCreates = socketCreates + 1
    return {
        settimeout = function() end,
        connect = function(self, host, port)
            self.host, self.port = host, port
            connections[#connections + 1] = {host = host, port = port}
            return nil, 'timeout'
        end,
        close = function(self) self.closed = true end,
        send = function(self, text)
            sends[#sends + 1] = {host = self.host, text = text}
            return #text
        end,
    }
end}
LUA_DIRNAME, LIB_LOBBY_DIRNAME = 'LuaMenu/', 'libs/liblobby/lobby/'
LCS = dofile('libs/lcs/LCS.lua')
local config = {lastFactionChoice = false, serverAddress = OFFICIAL, userName = 'OriginalFixture',
    GetServerAddress = function(self) return self.serverAddress end,
    SetConfigValue = function(self, key, value) self[key] = value end}
WG = {Chobby = {Configuration = config}, Delay = function(callback, seconds)
    delayed[#delayed + 1] = {callback = callback, seconds = seconds}
end}
local Interface = dofile(LIB_LOBBY_DIRNAME .. 'interface.lua')
local restrict = dofile('LuaMenu/widgets/chobby/multiserver/browser_session.lua')
local primary, localLobby = Interface(), Interface()
WG.LibLobby = {lobby = primary, localLobby = localLobby}
primary:AddListener('OnConnect', function() primary:Login(unpack(primary.loginData)) end)
widget = {}; dofile('LuaMenu/widgets/api_analytics.lua')
local analyticsWidget = widget
analyticsWidget:Initialize()
local function runDelayed()
    local queued = delayed; delayed = {}
    for _, task in ipairs(queued) do now = now + task.seconds; task.callback() end
end
runDelayed()
check(not WG.LocalDiagnostics.GetStatus().enabled and next(files) == nil,
    'Diagnostics starts disabled without creating local captures')
check(socketCreates == 0 and #connections == 0, 'Analytics initialization opens no telemetry socket')
assert(WG.LocalDiagnostics.Start())
local firstPath = WG.LocalDiagnostics.GetStatus().path
check(files[MARKER] and files[firstPath], 'Starting capture creates its local file and opt-in preference')
check(socketCreates == 0 and #sends == 0, 'Starting local capture performs no network operations')
local function records(path)
    local result = {}
    for line in (files[path or WG.LocalDiagnostics.GetStatus().path] or ''):gmatch('[^\n]+') do
        result[#result + 1] = Json.decode(line)
    end
    return result
end
local function findRecord(category, predicate, path)
    local all = records(path)
    for i = #all, 1, -1 do
        if all[i].category == category and (not predicate or predicate(all[i].data)) then return all[i].data end
    end
end
local function countEvent(event, path)
    local total = 0
    for _, record in ipairs(records(path)) do
        if record.data.event == event then total = total + 1 end
    end
    return total
end
local startup = findRecord('suppressed_telemetry', function(d) return d.event == 'hardware:macAddrHash' end)
check(startup and startup.payload == Platform.macAddrHash and startup.transmitted == false,
    'Startup captures actual hardware telemetry locally')
check(startup.destination.host == OFFICIAL and startup.destination.route == 'separate_telemetry_connection',
    'Disconnected analytics records the upstream telemetry destination')
local expectedConnections = 0
local function beginLogin(session, host, user, password)
    expectedConnections = expectedConnections + 1
    session:Connect(host, 8200, user, password)
    session:CommandReceived('TASSERVER 0.38 recoil-test 8201 0')
end
local function accepted(session, user)
    session:CommandReceived('ACCEPTED ' .. user)
    session:CommandReceived('ADDUSER HostFixture SE 1 Chobby')
    session:CommandReceived('ADDUSER ' .. user .. ' SE 2 Chobby')
    session:CommandReceived('LOGININFOEND')
end
beginLogin(primary, OFFICIAL, 'OfficialFixture', 'OFFICIAL_PASSWORD_SENTINEL')
accepted(primary, 'OfficialFixture')
local login = findRecord('login_attempt')
check(login and login.destination.host == OFFICIAL and login.username == 'OfficialFixture' and login.session.role == 'active',
    'Official primary login records its actual destination, username and role')
check(login.client:find('BAR-lobby-test/0.2', 1, true) and login.identifiers.macAddrHash == Platform.macAddrHash
    and login.identifiers.sysInfoHashPrefix == Platform.sysInfoHash:sub(1,16),
    'Login records the client identity and actual hardware-derived fields')
local officialHardware = findRecord('suppressed_telemetry', function(d)
    return d.event == 'hardware:sysInfoHash' and d.destination.route == 'active_lobby'
end)
check(officialHardware and officialHardware.destination.host == OFFICIAL,
    'Official primary hardware telemetry records its active-lobby destination')
check(countEvent('lobby:info') == 0, 'Official primary session does not invent a separate community roster report')
local background = restrict(Interface())
background:AddListener('OnConnect', function() background:Login(unpack(background.loginData)) end)
-- Manager denial handlers run before the diagnostic listener and can clean the
-- session immediately. Diagnostics must retain only its safe login context.
background:AddListener('OnDenied', function()
    background:Disconnect('Manager fixture cleanup')
    background.loginData, background._oldData, background.myUserName = nil, nil, nil
    background.host, background.port = nil, nil
end)
beginLogin(background, COMMUNITY, 'RejectedFixture', 'BACKGROUND_PASSWORD_SENTINEL')
background:CommandReceived('DENIED Fixture rejection BACKGROUND_PASSWORD_SENTINEL')
local denied = findRecord('login_status', function(d) return d.event == 'OnDenied' end)
check(denied and denied.session.host == COMMUNITY and denied.session.username == 'RejectedFixture'
    and denied.session.port == 8200
    and not denied.reason:find('BACKGROUND_PASSWORD_SENTINEL', 1, true),
    'Background login denial retains its endpoint and username after earlier cleanup and redacts credentials')
check(background.host == nil and background.port == nil and background.loginData == nil and background.myUserName == nil,
    'Denial context survives actual removal of the session identity and credentials')
background:Disconnect('Fixture disconnect')
local disconnected = findRecord('login_status', function(d) return d.event == 'OnDisconnected' end)
check(disconnected and disconnected.session.role == 'background' and disconnected.session.host == COMMUNITY,
    'Background disconnect records the relevant session before cleanup')
beginLogin(background, COMMUNITY, 'BackgroundFixture', 'BACKGROUND_RETRY_PASSWORD_SENTINEL')
accepted(background, 'BackgroundFixture')
local backgroundLogin = findRecord('login_attempt', function(d) return d.username == 'BackgroundFixture' end)
check(backgroundLogin and backgroundLogin.destination.host == COMMUNITY and backgroundLogin.session.role == 'background',
    'Background reconnect records its independent login and destination')
check(countEvent('lobby:info') == 0, 'Background login does not fabricate upstream roster telemetry')
primary:Disconnect('Switch fixture')
beginLogin(primary, COMMUNITY, 'CommunityFixture', 'COMMUNITY_PASSWORD_SENTINEL')
accepted(primary, 'CommunityFixture')
local communityHardware = findRecord('suppressed_telemetry', function(d) return d.event == 'hardware:macAddrHash' end)
check(communityHardware and communityHardware.destination.host == COMMUNITY
    and communityHardware.destination.route == 'active_lobby' and communityHardware.transmitted == false,
    'Community primary analytics names the community destination without sending')
local roster = findRecord('suppressed_telemetry', function(d) return d.event == 'lobby:info' end)
check(roster and roster.destination.host == OFFICIAL and roster.destination.route == 'separate_roster_report'
    and roster.payload.address == COMMUNITY and roster.payload.me == 'CommunityFixture'
    and roster.payload.count == 2 and roster.transmitted == false,
    'Suppressed community roster report records its official destination and contents')
primary.sessionToken, primary.scriptPassword = 'SESSION_TOKEN_SENTINEL', 'SCRIPT_PASSWORD_SENTINEL'
WG.Analytics.SendRepeatEvent('fixture:sensitive', {message = 'COMMUNITY_PASSWORD_SENTINEL SESSION_TOKEN_SENTINEL SCRIPT_PASSWORD_SENTINEL',
    nested = {password = 'UNRELATED_PASSWORD_SENTINEL', accessToken = 'UNRELATED_TOKEN_SENTINEL'}})
local crashBody = 'COMPRESSED_CRASH_BODY_SENTINEL'
WG.Analytics.SendCrashReportOneTimeEvent('fixture-infolog.txt', 'FixtureError', 'Fixture failure', crashBody, true,
    {engine = 'fixture-engine', game = 'fixture-game'})
local crash = findRecord('suppressed_crash_report')
check(crash and crash.bodyOmitted and crash.bodyBytes == #crashBody and crash.metadata.errortype == 'FixtureError',
    'Crash capture retains metadata and byte count while omitting its raw body')
for _, secret in ipairs({'OFFICIAL_PASSWORD_SENTINEL', 'BACKGROUND_PASSWORD_SENTINEL', 'BACKGROUND_RETRY_PASSWORD_SENTINEL',
    'COMMUNITY_PASSWORD_SENTINEL', 'SESSION_TOKEN_SENTINEL', 'SCRIPT_PASSWORD_SENTINEL',
    'UNRELATED_PASSWORD_SENTINEL', 'UNRELATED_TOKEN_SENTINEL', crashBody}) do
    assert(not files[firstPath]:find(secret, 1, true), 'Sensitive fixture leaked into local capture')
    assert(not files[firstPath]:find(VFS.CalculateHash(secret), 1, true), 'Password hash leaked into local capture')
end
check(true, 'All serialized records exclude password, hash, token and crash-body sentinels')
analyticsWidget:ActivateGame() -- queues a legitimate producer before capture stops
assert(WG.LocalDiagnostics.Stop())
local stoppedFile = files[firstPath]
runDelayed()
WG.Analytics.SendRepeatEvent('fixture:after_stop', {value = true})
background:_CallListeners('OnQueued')
check(files[firstPath] == stoppedFile and not WG.LocalDiagnostics.GetStatus().enabled and files[MARKER] == nil,
    'Stop blocks queued producers and session callbacks and clears future-start preference')
assert(WG.LocalDiagnostics.Start())
local secondPath = WG.LocalDiagnostics.GetStatus().path
check(secondPath ~= firstPath and findRecord('session_snapshot') and not findRecord('login_attempt'),
    'Restarting capture uses a new file and labels existing sessions as snapshots, not new logins')
failDiagnosticWrite = true
local beforeFailure = #sends
primary:Login('FailureFixture', 'IO_FAILURE_PASSWORD_SENTINEL')
check(#sends == beforeFailure + 1 and sends[#sends].text:find('LOGIN FailureFixture ', 1, true),
    'Diagnostic disk failure cannot prevent the real LOGIN command')
check(not WG.LocalDiagnostics.GetStatus().enabled and WG.LocalDiagnostics.GetStatus().error,
    'Diagnostic write failure stops capture and exposes a local error')
failDiagnosticWrite = false
local loginHook = WG.LocalDiagnostics.Login
WG.LocalDiagnostics.Login = function() error('simulated diagnostic hook failure') end
local beforeHookError = #sends
primary:Login('HookFailureFixture', 'HOOK_FAILURE_PASSWORD_SENTINEL')
check(#sends == beforeHookError + 1 and sends[#sends].text:find('LOGIN HookFailureFixture ', 1, true),
    'Unexpected diagnostic-hook exception cannot prevent the real LOGIN command')
WG.LocalDiagnostics.Login = loginHook
assert(WG.LocalDiagnostics.Stop())
check(socketCreates == expectedConnections and #connections == expectedConnections,
    'Only explicitly requested lobby connections created sockets throughout capture')
for _, send in ipairs(sends) do assert(not send.text:find('c.telemetry.', 1, true), 'Telemetry was sent to a socket') end
check(true, 'No analytics, roster or crash telemetry reached any simulated network socket')
analyticsWidget:Shutdown()
files[MARKER] = 'Local diagnostics opt-in fixture'
widget = {}; dofile('LuaMenu/widgets/api_analytics.lua')
analyticsWidget = widget
analyticsWidget:Initialize(); runDelayed()
check(WG.LocalDiagnostics.GetStatus().enabled and findRecord('capture_started')
    and findRecord('suppressed_telemetry', function(d) return d.event == 'hardware:macAddrHash' end),
    'A saved opt-in starts a fresh local capture with hardware events on the next launch')
local restoredHardware = findRecord('suppressed_telemetry', function(d) return d.event == 'hardware:macAddrHash' end)
check(primary:GetConnectionStatus() == 'connected' and restoredHardware.destination.host == COMMUNITY
    and restoredHardware.destination.route == 'active_lobby' and restoredHardware.session.username == primary.myUserName,
    'Initializing diagnostics after community login seeds the correct active telemetry destination')
check(socketCreates == expectedConnections and #connections == expectedConnections,
    'Restoring saved capture preference still opens no telemetry connection')
assert(WG.LocalDiagnostics.Stop())
failDiagnosticWrite = true
local started, startError = WG.LocalDiagnostics.Start()
check(not started and startError and not WG.LocalDiagnostics.GetStatus().enabled,
    'Start reports failure when its first diagnostic record cannot be written')
failDiagnosticWrite = false
assert(WG.LocalDiagnostics.Stop())
failMarkerWrite = true
local saved, saveError = WG.LocalDiagnostics.Start()
local lastMarker
for i = #openedFiles, 1, -1 do
    if openedFiles[i].path == MARKER then lastMarker = openedFiles[i]; break end
end
check(not saved and saveError and not WG.LocalDiagnostics.GetStatus().enabled,
    'A thrown preference write reports failure and stops local capture')
check(lastMarker and lastMarker.closed and files[MARKER] == nil,
    'A thrown preference write closes its handle and removes the newly created marker')
failMarkerWrite = false
check(#errors == 0, 'Real LibLobby and analytics event listeners ran without hidden errors')
analyticsWidget:Shutdown()
io.open, os.remove, os.date = realOpen, realRemove, realDate
print('PASS: ' .. checks .. ' local telemetry integration checks (real widget, recorder and LOGIN protocol)')
