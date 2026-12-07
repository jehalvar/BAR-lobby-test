-- Offline tests of the production Chili widget. The small control mock keeps
-- events, parent/child lifetime and enabled state, without requiring a renderer.
local checks, created, now, networkAttempts = 0, 0, 0, 0
local controls, confirmation, active, primary, joins = {}, nil, nil, nil, {}
local diagnosticsState, diagnosticsStarts, diagnosticsStops, diagnosticsError
local viewWidth, viewHeight = 1280, 800
-- Use Chobby's actual class system for sessions: plain Lua tables hide its
-- garbage-collection-sensitive __tostring behavior.
local LCS = dofile('libs/lcs/LCS.lua')
local TestLobby = LCS.class{}
local function check(condition, message)
    assert(condition, message); checks = checks + 1
end
local methods = {}
local function emit(control, event, ...)
    for _, callback in ipairs(control[event] or {}) do callback(control, ...) end
end
function methods:SetText(text) self.text = text; emit(self, 'OnTextModified') end
function methods:SetCaption(text) self.caption = text end
function methods:SetEnabled(value) self.enabled = value end
function methods:SetVisibility(value) self.visible = value end
function methods:BringToFront() end
function methods:UpdateLayout() end
function methods:Invalidate() end
function methods:SetPos(x, y, w, h) self.x, self.y, self.width, self.height = x, y, w, h end
function methods:SetScrollPos(_, y) self.scrollPosY = y end
function methods:Dispose()
    if self.disposed then return end
    self.disposed = true
    self:ClearChildren()
    emit(self, 'OnDispose')
    if self.parent then
        for i, child in ipairs(self.parent.children) do
            if child == self then table.remove(self.parent.children, i); break end
        end
    end
end
function methods:ClearChildren()
    local old = self.children; self.children = {}
    for _, child in ipairs(old) do child:Dispose() end
end
local Chili = {Screen0 = {FocusControl = function(self, node) self.focus = node end}}
for _, kind in ipairs({'Button', 'TextBox', 'Window', 'EditBox', 'Checkbox', 'ScrollPanel', 'Control', 'Panel'}) do
    Chili[kind] = {New = function(_, props)
        props.kind, props.children = kind, {}
        if props.enabled == nil then props.enabled = true end
        setmetatable(props, {__index = methods})
        if props.parent then table.insert(props.parent.children, props) end
        controls[#controls + 1] = props; created = created + 1
        return props
    end}
end
local function find(predicate)
    for i = #controls, 1, -1 do
        local c = controls[i]
        if not c.disposed and predicate(c) then return c end
    end
end
local function textNode(text) return find(function(c) return c.text == text end) end
local function caption(text) return find(function(c) return c.kind == 'Button' and c.caption == text end) end
local function card(text, prefix)
    return find(function(c)
        if c.kind ~= 'Button' or (prefix and (not c.name or c.name:sub(1, #prefix) ~= prefix)) then return false end
        for _, child in ipairs(c.children) do if child.text == text then return true end end
    end)
end
local function serverCard(text) return card(text, 'community_server_') end
local function click(control)
    assert(control and not control.disposed, 'Expected a live control')
    if not control.enabled then return false end
    emit(control, 'OnClick'); return true
end
local function tick(seconds)
    now = now + (seconds or 1.1); active:Update()
end
local function network()
    networkAttempts = networkAttempts + 1
    error('UI test attempted a real-session operation')
end
Spring = {
    GetTimer = function() return now end, DiffTimers = function(a,b) return a-b end,
    GetGameName = function() return '' end, GetWindowGeometry = function() return viewWidth, viewHeight end,
    GetKeyCode = function(key) return key == 'tab' and 9 or 0 end,
}
VFS = {Include = function(path) return dofile(path) end}
LUA_DIRNAME = 'LuaMenu/'
local function boot(config)
    controls, confirmation = {}, nil
    diagnosticsState, diagnosticsStarts, diagnosticsStops, diagnosticsError = {enabled = false, count = 0, bytes = 0}, 0, 0, nil
    primary = TestLobby()
    primary.status, primary.battles, primary.listeners = 'offline', {}, {}
    primary.host, primary.port = 'server4.beyondallreason.info', 8200
    function primary:AddListener(event, callback)
        self.listeners[event] = self.listeners[event] or {}; table.insert(self.listeners[event], callback)
    end
    function primary:RemoveListener(event, callback)
        for i, candidate in ipairs(self.listeners[event] or {}) do
            if callback == candidate then table.remove(self.listeners[event], i); return end
        end
    end
    function primary:Emit(event)
        for _, callback in ipairs(self.listeners[event] or {}) do callback() end
    end
    function primary:GetConnectionStatus() return self.status end
    function primary:GetBattles() return self.battles end
    function primary:GetBattle(id) return self.battles[id] end
    function primary:GetBattlePlayerCount(id) return self.battles[id].players end
    function primary:GetBattleMaxPlayers(id) return self.battles[id].maxPlayers end
    function primary:GetMyBattleID() return nil end
    primary.Disconnect = network
    WG = {
        Chili = Chili,
        Chobby = {
            lobbyInterfaceHolder = {children = {}},
            Configuration = {GetFont = function() return {} end, IsValidEngineVersion = function() return true end,
                GetServerAddress = function() return 'server4.beyondallreason.info' end,
                GetServerPort = function() return 8200 end},
            PriorityPopup = function(panel) return panel end,
            ConfirmationPopup = function(callback) confirmation = callback end,
            interfaceRoot = {TryToJoinBattle = function(id) joins[#joins + 1] = id end},
        },
        LibLobby = {lobby = primary, CreateDiscoverySession = network},
        LoginWindowHandler = {LoginToServer = network},
        LocalDiagnostics = {
            GetStatus = function() return diagnosticsState end,
            Start = function()
                diagnosticsStarts = diagnosticsStarts + 1
                if diagnosticsError then return nil, diagnosticsError end
                diagnosticsState.enabled, diagnosticsState.path = true, 'diagnostics/telemetry-test.jsonl'
                return true
            end,
            Stop = function()
                diagnosticsStops = diagnosticsStops + 1
                diagnosticsState.enabled = false
                return true
            end,
        },
    }
    widget = {}; dofile('LuaMenu/widgets/gui_multiserver_browser.lua'); active = widget
    if config then active:SetConfigData(config) end
    if not config then
        check(active:GetConfigData().version == nil, 'An early configuration save cannot suppress first-launch server presets')
    end
    active:Initialize(); WG.MultiServerBrowser.Open(); tick()
end
boot()
check(#active:GetConfigData().profiles == 4, 'Fresh browser includes four server presets')
check(textNode('Your next game starts here'), 'Disconnected state explains how to start browsing')
check(networkAttempts == 0, 'Opening the browser makes no server connections')
local initialControls = created
tick(); tick()
check(created == initialControls, 'Unchanged refresh preserves existing controls')
click(caption('Connection info')); click(caption('Local diagnostics'))
check(textNode('Capture stopped') and diagnosticsStarts == 0, 'Inspecting diagnostics does not enable capture')
check(textNode('Saved on this computer. No telemetry uploads.'), 'Diagnostics clearly describes local-only capture')
click(caption('Start local capture'))
check(diagnosticsStarts == 1 and textNode('Capturing locally') and caption('Stop capture'), 'Explicit capture opt-in updates status and action')
check(find(function(c) return c.kind == 'EditBox' and c.text == 'diagnostics/telemetry-test.jsonl' and c.editable == false and c.selectable end), 'Diagnostic log path is selectable without being editable')
diagnosticsState.count, diagnosticsState.bytes = 3, 2048
click(caption('Refresh'))
check(textNode('3 events  /  2.0 KB'), 'Refresh displays the current diagnostic counters')
click(caption('Stop capture'))
check(diagnosticsStops == 1 and textNode('Capture stopped'), 'Stop capture updates status without a login action')
local stopDiagnostics = WG.LocalDiagnostics.Stop
WG.LocalDiagnostics.Stop = function()
    diagnosticsState.enabled = false
    diagnosticsState.error = 'Capture stopped; could not clear the next-launch setting'
end
click(caption('Start local capture')); click(caption('Stop capture'))
check(textNode('Capture stopped') and textNode(diagnosticsState.error), 'Stopping displays a saved-setting error even when capture has stopped')
WG.LocalDiagnostics.Stop, diagnosticsState.error = stopDiagnostics, nil
diagnosticsError = 'Cannot open local diagnostic file'
click(caption('Start local capture'))
check(textNode(diagnosticsError) and textNode('Capture stopped'), 'Capture failures remain visible in the diagnostic panel')
local diagnosticsAPI = WG.LocalDiagnostics
WG.LocalDiagnostics = nil
click(caption('Refresh'))
check(textNode('Local diagnostics unavailable') and not caption('Start local capture').enabled, 'Missing diagnostic handler disables capture controls')
WG.LocalDiagnostics = diagnosticsAPI
click(caption('Back')); click(caption('Got it'))
check(networkAttempts == 0, 'Diagnostic controls never connect or log in to a server')
click(serverCard('SolarGang BAR Server')); tick()
check(caption('Connect') and caption('Edit') and caption('Remove'), 'Selected disconnected server exposes account and profile actions')
click(caption('Edit'))
local nameField = find(function(c) return c.kind == 'EditBox' and c.text == 'SolarGang BAR Server' end)
nameField:SetText('My community')
click(caption('Save server')); tick()
check(textNode('My community'), 'Edited server name appears in the browser')
local header = find(function(c) return c.text == 'My community' and c.parent.kind == 'Control' end)
check(header, 'Edited server name updates the connection header')
click(caption('Remove'))
check(confirmation ~= nil, 'Removing a server requires the explicit UI confirmation')
confirmation(); tick()
local persisted = active:GetConfigData()
check(#persisted.profiles == 3 and persisted.version == 2, 'Removing a server is persisted as a complete profile snapshot')
active:Shutdown(); boot(persisted)
check(not serverCard('SolarGang BAR Server') and #active:GetConfigData().profiles == 3, 'Removed preset stays removed after restart')
active:Shutdown(); boot({version = 2, profiles = {}})
check(#active:GetConfigData().profiles == 0, 'An intentionally empty server list stays empty')
active:Shutdown(); boot()

WG.Chobby.Configuration.animate_lobby = true
click(caption('Preview')); tick(0.05)
check(caption('Exit preview'), 'Preview can be toggled off')
check(textNode('SAMPLE ROOMS  /  SIGNED-OUT PREVIEW'), 'Preview visibly identifies all data as sample data')
local featured = find(function(c) return c.name == 'community_feature_art' end)
check(featured and featured.revealProgress > 0 and featured.revealProgress < 1, 'New featured map reveals over a short interval')
tick(0.25)
check(featured.revealProgress == 1, 'Featured map animation stops once the art is visible')
check(networkAttempts == 0, 'Sample preview creates no live sessions')
WG.Chobby.Configuration.animate_lobby = false
click(serverCard('SolarGang BAR Server')); tick(0.03)
featured = find(function(c) return c.name == 'community_feature_art' end)
check(featured and not featured.revealProgress, 'With Lobby animations off the replacement map is immediately visible')
check(not caption('Connect') and not caption('Edit'), 'Preview does not offer account or profile mutation controls')
local roomCard = find(function(c)
    return c.kind == 'Button' and c.name and c.name:find('community_room_server.solargang.bar', 1, true)
end)
check(roomCard, 'Selected server filter shows sample rooms from that server')
click(roomCard); tick()
check(not roomCard.disposed and roomCard.communitySelected, 'Selecting a room keeps the list control and highlights it')
local sampleJoin = caption('Sample room')
check(sampleJoin and not sampleJoin.enabled, 'Sample room details cannot join a game')
check(not click(sampleJoin) and #joins == 0 and networkAttempts == 0, 'Sample room action cannot invoke join or login')
viewWidth, viewHeight = 800, 600
tick()
check(caption('Sample room') and not caption('Sample room').enabled, 'Compact layout preserves the selected room and its disabled join')
viewWidth, viewHeight = 1280, 800
tick()
click(caption('Waiting only')); tick()
check(caption('Waiting: on'), 'Waiting filter indicates when it is on')
click(caption('Waiting: on')); tick()
local search = find(function(c) return c.kind == 'EditBox' and c.hint == 'Search rooms' end)
search:SetText('no-such-room-zzzz'); tick()
check(textNode('No rooms match this view'), 'Search empty state explains how to adjust filters')
click(caption('Clear')); tick()
check(search.text == '', 'Clear resets the room search')
click(caption('Exit preview')); tick()
check(not caption('Sample room') and networkAttempts == 0, 'Leaving preview clears its selection without connecting')

-- Populate the primary record using normal events, without sockets or passwords.
primary.status, primary.loginInfoEndSent = 'connected', true
primary:Emit('OnAccepted')
primary.battles[42] = {title = 'Live fixture room', mapName = 'Test map', gameName = 'BAR test',
    founder = 'FirstHost', ip = '127.0.0.1', port = 8452, engineVersion = 'test', players = 5, maxPlayers = 8}
primary:Emit('OnLoginInfoEnd'); tick()
collectgarbage('collect')
click(serverCard('Official BAR')); tick()
check(caption('Active account'), 'Connected server renders after real LCS session metadata is garbage-collected')
click(caption('Close'))
WG.MultiServerBrowser.Open(); tick()
check(caption('Active account'), 'Browser reopens while already logged in after garbage collection')
click(card('Live fixture room')); tick()
check(caption('Join room') and caption('Join room').enabled, 'Live unlocked room can be selected for joining')
local oldJoin = caption('Join room')
primary.battles[42] = nil
click(oldJoin); tick()
check(#joins == 0 and not caption('Join room'), 'Closed room cannot be joined through a stale control')
check(textNode('Select a room to see its details'), 'Disappearing selection does not silently select a different room')
primary.battles[42] = {title = 'Live fixture room', mapName = 'Test map', gameName = 'BAR test',
    founder = 'FirstHost', ip = '127.0.0.1', port = 8452, engineVersion = 'test', players = 5, maxPlayers = 8}
tick(); click(card('Live fixture room')); tick()
oldJoin = caption('Join room')
primary.battles[42] = {title = 'Replacement room', mapName = 'Test map', gameName = 'BAR test',
    founder = 'DifferentHost', ip = '127.0.0.2', port = 8452, engineVersion = 'test', players = 1, maxPlayers = 8}
click(oldJoin); tick()
check(#joins == 0, 'Reused room ID cannot join a different host through a stale control')
primary.status = 'offline'
primary:Emit('OnDisconnected'); tick()
click(serverCard('Official BAR')); tick()
check(caption('Connect') and caption('Connect').enabled, 'Logged-out primary can connect again through the browser')
check(caption('Edit') and caption('Remove'), 'Logged-out primary profile can be managed')
check(networkAttempts == 0, 'All browser interactions completed without network operations')
active:Shutdown()

boot()
click(caption('Close'))
local view = WG.MultiServerBrowser.CreateView()
local opened = 0
WG.Chobby.interfaceRoot.OpenFieldGuide = function() opened = opened + 1 end
view.parent = WG.Chobby.lobbyInterfaceHolder
view.width, view.height = 1200, 710
tick()
check(textNode('Find your next battle') and not caption('Close'), 'The shared view builds inside the client without overlay controls')
check(WG.MultiServerBrowser.CreateView() == view, 'Embedding the gallery reuses one view')
WG.MultiServerBrowser.Open()
check(opened == 1, 'Existing browse buttons navigate to the embedded Field Guide')
click(caption('Choose a server')); tick()
check(caption('Connect') and networkAttempts == 0, 'Choosing a server reveals its account action without signing in')
click(caption('Preview')); tick()
local gallery = {}
for _, c in ipairs(controls) do
    if not c.disposed and c.name and c.name:find('^community_room_') then gallery[#gallery + 1] = c end
end
check(#gallery > 3 and gallery[1].y == gallery[3].y and gallery[1].x < gallery[3].x and gallery[4].y > gallery[1].y,
    'Field Guide uses three room cards across at desktop width')
active:Shutdown()
print('PASS: ' .. checks .. ' browser UI checks (production widget, mock Chili controls)')
