-- SPDX-License-Identifier: GPL-2.0-or-later
function widget:GetInfo()
    return {name = 'Multi-server browser', desc = 'Browse independent BAR lobby servers together',
        author = 'BAR-lobby-test contributors', license = 'GPL-2.0-or-later', layer = 0, enabled = true}
end

local PATH = LUA_DIRNAME .. 'widgets/chobby/multiserver/'
local Model = VFS.Include(PATH .. 'model.lua', nil, VFS.RAW_FIRST)
local Manager = VFS.Include(PATH .. 'session_manager.lua', nil, VFS.RAW_FIRST)
local Preview = VFS.Include(PATH .. 'preview.lua', nil, VFS.RAW_FIRST)
local manager, window, form, serverPanel, roomPanel, details, statusLabel, countLabel, connectionPanel
local savedProfiles, savedSnapshot, filter, selected, query, waitingOnly = {}, false, nil, nil, '', false
local preview, previewRecords, search, previewButton, addButton = false, nil, nil, nil, nil
local lastServers, lastRooms, lastDetails, lastConnection, lastConnectionLobby
local dirty, refresh, lastTimer = true, 0, Spring.GetTimer()
local MUTED, ACCENT = {0.64, 0.73, 0.79, 1}, {0.45, 0.85, 0.95, 1}
local open, render, profileForm

local function clean(value, limit)
    return tostring(value or ''):gsub('\255...', ''):gsub('[%c]', ' '):sub(1, limit or 200)
end
local function font(size, color)
    return WG.Chobby.Configuration:GetFont(size or 1, color and (color == MUTED and 'browser_muted' or 'browser_accent'), color and {color = color})
end
local function label(parent, text, x, y, width, height, color, size)
    return WG.Chili.TextBox:New{parent = parent, text = text, x = x, y = y, width = width,
        height = height or 24, autoHeight = false, objectOverrideFont = font(size, color),
        HitTest = function() return false end}
end
local function button(parent, caption, x, y, width, callback, options)
    options = options or {}
    options.parent, options.caption, options.x, options.y, options.width = parent, caption, x, y, width
    options.height = options.height or 36
    options.objectOverrideFont, options.OnClick = font(1), {callback}
    return WG.Chili.Button:New(options)
end
local function initialize()
    if manager then return true end
    if not (WG.Chobby and WG.Chobby.Configuration and WG.LibLobby and WG.LibLobby.CreateDiscoverySession) then return false end
    manager = Manager.New(Model, {
        createSession = WG.LibLobby.CreateDiscoverySession,
        changed = function() dirty = true end,
        inGame = function() return Spring.GetGameName() ~= '' end,
        activate = function(profile, credentials) WG.LoginWindowHandler.LoginToServer(profile, credentials) end,
        join = function(battleID)
            local battle = WG.LibLobby.lobby:GetBattle(battleID)
            if battle and not WG.Chobby.Configuration:IsValidEngineVersion(battle.engineVersion) then
                return nil, "This room needs another engine. Enable different-engine support in Chobby's settings."
            end
            if window then window:Dispose() end
            WG.Chobby.interfaceRoot.TryToJoinBattle(battleID)
            return true
        end,
    })
    if not savedSnapshot then
        for _, p in ipairs(VFS.Include(LUA_DIRNAME .. 'configs/multiserver_defaults.lua', nil, VFS.RAW_FIRST)) do manager:AddProfile(p) end
    end
    for _, p in ipairs(savedProfiles) do manager:AddProfile(p) end
    if not savedSnapshot then
        local config = WG.Chobby.Configuration
        manager:AddProfile({name = 'Launcher server', host = config:GetServerAddress(), port = config:GetServerPort()})
    end
    manager:AttachPrimary(WG.LibLobby.lobby)
    return true
end
local function closeForm()
    if form then form:Dispose() end
end
local function popup(title, height)
    closeForm()
    local sw = Spring.GetWindowGeometry()
    local panel = WG.Chili.Window:New{parent = WG.Chobby.lobbyInterfaceHolder, width = math.min(540, sw - 40),
        height = height, caption = title, classname = 'main_window', draggable = false, resizable = false}
    form = panel
    panel.OnDispose = {function() if form == panel then form = nil end end}
    WG.Chobby.PriorityPopup(panel, closeForm)
    return panel
end
local function field(parent, caption, y, text, secret)
    label(parent, caption, 18, y, '90%', 22, MUTED)
    return WG.Chili.EditBox:New{parent = parent, x = 18, right = 18, y = y + 24, height = 36,
        text = text or '', passwordInput = secret or false, objectOverrideFont = font(1)}
end
local function tabFields(fields)
    for i, input in ipairs(fields) do
        input.OnKeyPress = {function(_, key, mods)
            if key ~= Spring.GetKeyCode('tab') then return end
            local nextIndex = ((i - 1 + (mods and mods.shift and -1 or 1)) % #fields) + 1
            WG.Chili.Screen0:FocusControl(fields[nextIndex])
            return true
        end}
    end
    WG.Chili.Screen0:FocusControl(fields[1])
end
local diagnosticsInfo
local function connectionInfo()
    local panel = popup('Connections and your data', 420)
    label(panel, 'Each server has its own account.', 18, 38, '90%', 30, ACCENT, 2)
    label(panel, 'Connecting sends your username, password hash, client version and hardware-derived identifiers to the selected server. Its operator can see your IP address.\n\nConnections use legacy TCP without TLS. Use a separate password for each community. Background passwords stay in memory for this session.\n\nOfficial-server approval is unconfirmed. Separate downloads may still contact BAR services; analytics and roster reporting are disabled in this fork.', 18, 85, '90%', 235)
    button(panel, 'Local diagnostics', 18, 345, '45%', function() diagnosticsInfo() end)
    button(panel, 'Got it', '52%', 345, '44%', closeForm)
end
diagnosticsInfo = function(message)
    local api = WG.LocalDiagnostics
    local available = api and type(api.GetStatus) == 'function' and type(api.Start) == 'function' and type(api.Stop) == 'function'
    local state = available and api.GetStatus() or {}
    local panel = popup('Local diagnostics', 540)
    label(panel, 'Saved on this computer. No telemetry uploads.', 18, 36, '90%', 50, ACCENT, 2)
    label(panel, 'Records login destinations, usernames and hardware identifiers, plus telemetry events that would otherwise be sent.\n\nPasswords, tokens and raw crash bodies are excluded. Normal login and downloads still use the network.', 18, 95, '90%', 125)
    label(panel, not available and 'Local diagnostics unavailable' or (state.enabled and 'Capturing locally' or 'Capture stopped'), 18, 225, '90%', 25, state.enabled and ACCENT or MUTED)
    label(panel, string.format('%d events  /  %.1f KB', tonumber(state.count) or 0, (tonumber(state.bytes) or 0) / 1024), 18, 254, '90%', 24, MUTED)
    label(panel, 'Log file (relative to the runtime folder)', 18, 285, '90%', 22, MUTED)
    WG.Chili.EditBox:New{parent = panel, x = 18, right = 18, y = 310, height = 36,
        text = state.path or 'Start capture to create a log file.', editable = false, selectable = true,
        tooltip = state.path, objectOverrideFont = font(1)}
    label(panel, clean(message or state.error or (available and 'Saved for future launches. Each capture stops at 10 MB. Files can contain usernames and player rosters.' or 'Reopen this panel after the diagnostics handler has loaded.'), 180), 18, 355, '90%', 60, MUTED)
    local toggle = button(panel, state.enabled and 'Stop capture' or 'Start local capture', 18, 424, '60%', function()
        local ok, err
        if state.enabled then ok, err = api.Stop() else ok, err = api.Start() end
        diagnosticsInfo(err)
    end, {classname = 'action_button'})
    toggle:SetEnabled(available == true)
    button(panel, 'Refresh', '66%', 424, '30%', function() diagnosticsInfo() end)
    button(panel, 'Back', 18, 473, '45%', connectionInfo)
    button(panel, 'Close', '52%', 473, '44%', closeForm)
end
local function connectForm(id)
    if preview then return end
    local r = manager.records[id]
    if not r then return end
    local panel = popup('Connect to ' .. clean(r.profile.name, 45), 450)
    label(panel, clean(id), 18, 35, '90%', 27, ACCENT)
    label(panel, "Use this server's own account. Login identifies this client as BAR-lobby-test. TCP is not encrypted.", 18, 68, '90%', 60, MUTED)
    local username = field(panel, 'Username', 140)
    local password = field(panel, 'Password - session only', 215, '', true)
    tabFields({username, password})
    panel.OnDispose[#panel.OnDispose + 1] = function() password:SetText('') end
    local errorText = label(panel, '', 18, 292, '90%', 60)
    button(panel, 'Connect', 18, 370, '45%', function()
        local ok, err = manager:Connect(id, username.text, password.text)
        if ok then closeForm() else errorText:SetText(clean(err)) end
    end, {classname = 'action_button'})
    button(panel, 'Cancel', '52%', 370, '44%', closeForm)
end
profileForm = function(id)
    if preview then return end
    local existing = id and manager.records[id]
    local p = existing and existing.profile or {}
    local panel = popup(id and 'Edit server' or 'Add a server', 480)
    local name = field(panel, 'Display name', 36, p.name)
    local host = field(panel, 'Hostname or IPv4 address', 111, p.host)
    local port = field(panel, 'Lobby port', 186, tostring(p.port or 8200))
    tabFields({name, host, port})
    local custom = WG.Chili.Checkbox:New{parent = panel, x = 18, y = 266, width = '90%', height = 30,
        caption = 'Browse only (requires custom game downloads)', checked = p.customContent or false, objectOverrideFont = font(1)}
    if p.customContent then custom:SetEnabled(false) end
    local errorText = label(panel, 'Enter a lobby address, not a website URL. TLS-only servers are unsupported.', 18, 307, '90%', 65, MUTED)
    button(panel, 'Save server', 18, 398, '45%', function()
        local input = {name = name.text, host = host.text, port = port.text, customContent = custom.checked}
        local newID, err
        if id then newID, err = manager:UpdateProfile(id, input) else
            local parsed; parsed, err = Model.Profile(input)
            if parsed and manager.records[parsed.id] then err = 'This address is already in your server list.'
            elseif parsed then newID, err = manager:AddProfile(input) end
        end
        if newID then filter, selected = newID, nil; closeForm(); dirty = true else errorText:SetText(clean(err)) end
    end, {classname = 'action_button'})
    button(panel, 'Cancel', '52%', 398, '44%', closeForm)
end
local function removeProfile(id)
    local r = manager.records[id]
    if not r then return end
    WG.Chobby.ConfirmationPopup(function()
        local ok, err = manager:RemoveProfile(id)
        if ok then filter, selected = nil, nil else manager:Changed(err) end
    end, 'Remove ' .. clean(r.profile.name) .. ' from your server list?\n\nThis only removes the saved address. It does not delete your server account.', nil, 480, 260)
end
local function setFilter(id)
    filter, selected, dirty = id, nil, true
end
local function setPreview(value)
    preview, selected, filter, dirty = value, nil, nil, true
    previewRecords = value and Preview(manager:Profiles()) or nil
    lastServers, lastRooms, lastDetails, lastConnection = nil, nil, nil, nil
end
local function joinRoom(row)
    if preview then return end
    local expected = {}
    for _, key in ipairs({'founder', 'ip', 'port', 'engineVersion', 'gameName'}) do expected[key] = row.battle[key] end
    local function join()
        local record = manager.records[row.serverID]
        local current = record and record.ready and record.lobby:GetBattle(row.battleID)
        if not Model.SameBattle(expected, current) then
            manager:Changed('That room closed or changed. Select a room again.')
            return
        end
        local ok, err = manager:Join(row.serverID, row.battleID)
        if not ok then manager:Changed(err) end
    end
    if row.serverID ~= manager.activeID then
        WG.Chobby.ConfirmationPopup(join, 'Switch active lobby to ' .. clean(row.serverName) .. '?\n' .. clean(row.serverID)
            .. '\n\nThis uses your account for that server. Leave your current room or game before switching.', nil, 480, 300)
    else join() end
end
local function restoreScroll(panel, pos)
    panel:UpdateLayout()
    panel:SetScrollPos(nil, pos, false, true)
end
render = function()
    if not window then return end
    local records = preview and previewRecords or manager.records
    local rows = Model.Rows(records, filter, query, waitingOnly)
    local allRows = Model.Rows(records)
    local counts, connected = {}, 0
    for _, r in pairs(records) do if r.ready then connected = connected + 1 end end
    for _, row in ipairs(allRows) do counts[row.serverID] = (counts[row.serverID] or 0) + 1 end
    countLabel:SetText(preview and 'SAMPLE PREVIEW  /  No new connections or playable rooms' or (#allRows .. ' rooms  /  ' .. connected .. ' connected servers'))
    previewButton:SetCaption(preview and 'Exit preview' or 'Preview')
    addButton:SetEnabled(not preview and not manager.pending)
    local serverParts = {tostring(filter), tostring(preview), tostring(manager.pending)}
    for _, p in ipairs(manager:Profiles()) do
        local r = records[p.id]
        serverParts[#serverParts + 1] = p.id .. clean(p.name) .. clean(r.status) .. tostring(counts[p.id]) .. tostring(r.lobby == manager.primary)
    end
    local serverSignature = table.concat(serverParts, '\0')
    if serverSignature ~= lastServers then
        lastServers = serverSignature
        local pos = serverPanel.scrollPosY or 0
        serverPanel:ClearChildren()
        button(serverPanel, 'All servers  /  ' .. #allRows .. ' rooms', 0, 0, '96%', function() setFilter(nil) end,
            {height = 42, classname = not filter and 'action_button' or 'option_button'})
        for i, p in ipairs(manager:Profiles()) do
            local id, r = p.id, records[p.id]
            local card = button(serverPanel, '', 0, 52 + (i - 1) * 90, '96%', function() setFilter(id) end,
                {height = 82, classname = filter == id and 'action_button' or 'option_button', tooltip = clean(id) .. '\n' .. clean(r.status)})
            label(card, clean(p.name, 26), 10, 7, '90%', 24)
            local busy = r.lobby and (r.lobby ~= manager.primary or manager:PrimaryBusy(id))
            local state = preview and 'Sample' or (r.ready and (r.lobby == manager.primary and 'Active' or 'Browsing') or (busy and 'Connecting' or 'Disconnected'))
            label(card, state .. (r.ready and ('  /  ' .. (counts[id] or 0) .. ' rooms') or ''), 10, 36, '90%', 20, r.ready and ACCENT or MUTED)
            if p.customContent then label(card, 'Browse only', 10, 58, '90%', 18, MUTED) end
        end
        restoreScroll(serverPanel, pos)
    end
    local r = filter and records[filter]
    local connectionLobby = r and r.lobby
    -- LCS session objects have a __tostring metamethod that can recurse after
    -- GC discards their registry metadata. Compare identity directly instead.
    local connSignature = tostring(filter) .. tostring(preview) .. tostring(manager.pending) .. manager.primary:GetConnectionStatus()
        .. (r and (r.profile.name .. r.status) or '')
    if connSignature ~= lastConnection or connectionLobby ~= lastConnectionLobby then
        lastConnection, lastConnectionLobby = connSignature, connectionLobby
        connectionPanel:ClearChildren()
        label(connectionPanel, r and clean(r.profile.name, 42) or 'All servers', 0, 0, '60%', 29, nil, 2)
        label(connectionPanel, r and clean(r.profile.id) or 'Select a server on the left to connect its account.', 0, 34, '65%', 24, MUTED)
        if r and not preview then
            local isPrimary = manager:PrimaryBusy(filter)
            local auxiliary = r.lobby and r.lobby ~= manager.primary
            local action = button(connectionPanel, isPrimary and 'Active account' or (auxiliary and 'Disconnect' or 'Connect'), '72%', 0, '27%', function()
                if auxiliary then local ok, err = manager:Disconnect(filter); if not ok then manager:Changed(err) end else connectForm(filter) end
            end, {classname = 'action_button'})
            action:SetEnabled(not isPrimary and not manager.pending)
            if not isPrimary and not auxiliary and not manager.pending then
                button(connectionPanel, 'Edit', '72%', 40, '13%', function() profileForm(filter) end, {height = 28})
                button(connectionPanel, 'Remove', '86%', 40, '13%', function() removeProfile(filter) end, {height = 28})
            end
        end
    end
    local roomParts = {tostring(preview), tostring(filter), query, tostring(waitingOnly), tostring(selected)}
    local picked
    for _, row in ipairs(rows) do
        if row.key == selected then picked = row end
        roomParts[#roomParts + 1] = row.key .. clean(row.battle.title) .. clean(row.battle.mapName) .. row.players .. '/' .. row.maxPlayers
            .. tostring(row.battle.isRunning) .. tostring(row.battle.locked) .. tostring(row.battle.passworded)
    end
    local roomSignature = table.concat(roomParts, '\0')
    if roomSignature ~= lastRooms then
        lastRooms = roomSignature
        local pos = roomPanel.scrollPosY or 0
        roomPanel:ClearChildren()
        for i, row in ipairs(rows) do
            local b = row.battle
            local card = button(roomPanel, '', 0, (i - 1) * 77, '98%', function() selected, dirty = row.key, true end,
                {height = 70, classname = selected == row.key and 'action_button' or 'option_button', tooltip = clean(b.title) .. '\n' .. clean(row.serverID)})
            label(card, clean(b.title, 64), 12, 8, '73%', 24)
            label(card, row.players .. ' / ' .. row.maxPlayers, '79%', 8, '19%', 24, ACCENT)
            label(card, clean(row.serverName, 25) .. '  /  ' .. clean(b.mapName, 35), 12, 39, '73%', 23, MUTED)
            local state = b.locked and 'Locked' or (b.isRunning and 'In game' or (b.passworded and 'Password' or 'Waiting'))
            label(card, state, '79%', 39, '19%', 23, MUTED)
        end
        if #rows == 0 then
            local heading = connected == 0 and 'Your next game starts here' or 'No rooms match this view'
            label(roomPanel, heading, 24, 30, '90%', 34, ACCENT, 2)
            label(roomPanel, connected == 0 and 'Select a server, then connect with its own account.\nConnect more than one to browse their rooms together.'
                or 'Try another server, clear your search or turn off Waiting only.\nAn empty server may simply have no rooms right now.', 24, 80, '90%', 80, MUTED)
        end
        restoreScroll(roomPanel, pos)
    end
    local detailSignature = roomSignature .. tostring(manager.pending) .. tostring(picked and picked.battle.gameName)
    if detailSignature ~= lastDetails then
        lastDetails = detailSignature
        details:ClearChildren()
        if picked then
            local b, p = picked.battle, records[picked.serverID].profile
            label(details, clean(b.title, 62), 12, 7, '70%', 25, nil, 2)
            label(details, clean(picked.serverName) .. '  /  ' .. clean(picked.serverID), 12, 40, '70%', 24, ACCENT)
            label(details, clean(b.mapName, 35) .. '  /  ' .. clean(b.gameName, 42), 12, 70, '70%', 24, MUTED)
            local reason = preview and 'Sample room' or (p.customContent and 'Browse only' or (b.locked and 'Room locked' or (manager.pending and 'Switching...' or nil)))
            local join = button(details, reason or (b.isRunning and 'Join / spectate' or 'Join room'), '75%', 20, '23%', function() joinRoom(picked) end, {height = 44, classname = 'action_button'})
            join:SetEnabled(not reason)
            label(details, p.customContent and 'Custom launcher required' or (preview and 'No server connection' or (b.passworded and 'Password required' or '')), '74%', 75, '25%', 42, MUTED)
        else
            label(details, 'Select a room to see its details', 16, 20, '90%', 30, nil, 2)
            label(details, 'The server name stays attached to every room.', 16, 60, '90%', 24, MUTED)
        end
    end
    statusLabel:SetText(preview and 'Preview uses local sample data. Existing connections, if any, are unchanged.' or clean(manager.message, 240))
end
open = function()
    if not initialize() then return end
    if window then window:BringToFront(); return end
    local Chili = WG.Chili
    lastServers, lastRooms, lastDetails, lastConnection = nil, nil, nil, nil
    window = Chili.Window:New{parent = WG.Chobby.lobbyInterfaceHolder, x = '2%', y = '3%', right = '2%', bottom = '3%',
        caption = '', classname = 'main_window', resizable = false, draggable = false,
        OnDispose = {function() closeForm(); window = nil end}}
    label(window, 'Find a game', 18, 14, '50%', 34, nil, 3)
    countLabel = label(window, '', 18, 53, '70%', 25, MUTED)
    button(window, 'Close', '89%', 14, '9%', function() window:Dispose() end)
    button(window, 'Connection info', '65%', 14, '14%', connectionInfo)
    previewButton = button(window, 'Preview', '80%', 14, '8%', function() setPreview(not preview) end)
    local left = '23%'
    serverPanel = Chili.ScrollPanel:New{parent = window, x = 16, y = 95, width = '20%', bottom = 115, horizontalScrollbar = false}
    addButton = button(window, '+ Add server', 16, nil, '20%', function() profileForm() end, {bottom = 65})
    connectionPanel = Chili.Control:New{parent = window, x = left, y = 95, right = 16, height = 73}
    search = Chili.EditBox:New{parent = window, x = left, y = 177, right = '24%', height = 36, text = query,
        hint = 'Search room, map or server', objectOverrideFont = font(1), OnTextModified = {function(obj) query, dirty = obj.text, true end}}
    button(window, 'Clear', '77%', 177, '6%', function() query = ''; search:SetText(''); dirty = true end)
    Chili.Checkbox:New{parent = window, x = '84%', y = 177, right = 10, height = 36, caption = 'Waiting only',
        checked = waitingOnly, objectOverrideFont = font(1), OnChange = {function(_, value) waitingOnly, dirty = value, true end}}
    roomPanel = Chili.ScrollPanel:New{parent = window, x = left, y = 225, right = 16, bottom = 205, horizontalScrollbar = false}
    details = Chili.Panel:New{parent = window, x = left, right = 16, bottom = 65, height = 128, padding = {6, 6, 6, 6}}
    statusLabel = Chili.TextBox:New{parent = window, text = '', x = 18, right = 18, bottom = 10, height = 42, autoHeight = false, objectOverrideFont = font(1, MUTED)}
    render()
end
function widget:Initialize() WG.MultiServerBrowser = {Open = open} end
function widget:Update()
    local timer = Spring.GetTimer()
    local dt = Spring.DiffTimers(timer, lastTimer)
    lastTimer = timer
    if not initialize() then return end
    manager:Update(dt)
    refresh = refresh + dt
    if window and (dirty or refresh > 1) then dirty, refresh = false, 0; render() end
end
function widget:GetConfigData()
    return {version = 2, profiles = manager and manager:Profiles() or savedProfiles}
end
function widget:SetConfigData(data)
    savedProfiles = type(data) == 'table' and type(data.profiles) == 'table' and data.profiles or {}
    savedSnapshot = type(data) == 'table' and data.version == 2
end
function widget:Shutdown()
    if manager then manager:Shutdown() end
    closeForm()
    if window then window:Dispose() end
    WG.MultiServerBrowser = nil
end
