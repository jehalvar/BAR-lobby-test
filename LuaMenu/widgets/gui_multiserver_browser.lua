-- SPDX-License-Identifier: GPL-2.0-or-later
function widget:GetInfo()
    return {name = 'Multi-server browser', desc = 'Browse independent BAR lobby servers together',
        author = 'BAR-lobby-test contributors', license = 'GPL-2.0-or-later', layer = 0, enabled = true}
end

local PATH = LUA_DIRNAME .. 'widgets/chobby/multiserver/'
local Model = VFS.Include(PATH .. 'model.lua', nil, VFS.RAW_FIRST)
local Manager = VFS.Include(PATH .. 'session_manager.lua', nil, VFS.RAW_FIRST)
local Preview = VFS.Include(PATH .. 'preview.lua', nil, VFS.RAW_FIRST)
local Theme = VFS.Include(LUA_DIRNAME .. 'widgets/chobby/utilities/community_theme.lua', nil, VFS.RAW_FIRST)
local C = Theme.Colors
local manager, window, form, serverPanel, roomPanel, details, statusLabel, countLabel, connectionPanel
local savedProfiles, savedSnapshot = {}, false
local filter, selected, query, waitingOnly = nil, nil, '', false
local preview, previewRecords, search, previewButton, addButton, waitingButton
local layout, roomCount, roomCards, selectedCard
local lastServers, lastRooms, lastDetails, lastConnection, lastConnectionLobby
local dirty, refresh, lastTimer = true, 0, Spring.GetTimer()
local MUTED, ACCENT = C.muted, C.mint
local open, render, profileForm

local function utf8Prefix(value, limit)
    local nextByte = value:byte(limit + 1)
    while nextByte and nextByte >= 128 and nextByte < 192 do
        limit = limit - 1
        nextByte = value:byte(limit + 1)
    end
    return value:sub(1, limit)
end
local function clean(value, limit)
    return utf8Prefix(tostring(value or ''):gsub('\255...', ''):gsub('[%c]', ' '), limit or 200)
end
local function font(size, color)
    local key = color == MUTED and 'muted' or color == ACCENT and 'mint' or color == C.warning and 'warning' or color == C.danger and 'danger' or 'ink'
    return WG.Chobby.Configuration:GetFont(size or 14, 'community_' .. key, {color = color or C.ink,
        font = (size or 14) >= 16 and 'fonts/Poppins-Medium.otf' or 'fonts/Poppins-Regular.otf'}, true)
end
local function fit(text, objectFont, width)
    if not objectFont.GetTextWidth or type(width) ~= 'number' or objectFont:GetTextWidth(text) <= width then return text end
    local low, high = 0, #text
    while low < high do
        local mid = math.floor((low + high + 1) / 2)
        if objectFont:GetTextWidth(utf8Prefix(text, mid) .. '...') <= width then low = mid else high = mid - 1 end
    end
    return utf8Prefix(text, low) .. '...'
end
local function label(parent, text, x, y, width, height, color, size)
    if size and size <= 3 then size = ({14, 19, 26})[size] end
    return WG.Chili.TextBox:New{parent = parent, text = text, x = x, y = y, width = width,
        height = height or 24, autoHeight = false, objectOverrideFont = font(size, color),
        noFont = false, HitTest = function() return false end}
end
local function line(parent, text, x, y, width, color, size)
    return label(parent, fit(text, font(size, color), width - 3), x, y, width, (size or 14) + 10, color, size)
end
local function surface(class, parent, style, bounds)
    bounds.parent, bounds.DrawControl, bounds.drawcontrolv2 = parent, bounds.DrawControl or Theme.Surface(style), true
    bounds.padding, bounds.margin = {0, 0, 0, 0}, {0, 0, 0, 0}
    bounds.noFont = true
    return WG.Chili[class]:New(bounds)
end
local function button(parent, caption, x, y, width, callback, options)
    options = options or {}
    options.parent, options.caption, options.x, options.y, options.width = parent, caption, x, y, width
    options.height = options.height or 36
    options.objectOverrideFont, options.OnClick = font(13), {function(control)
        if not control.state or control.state.enabled ~= false then callback() end
    end}
    options.noFont = caption == ''
    options.DrawControl = Theme.Button(options.style or (options.classname == 'action_button' and 'primary' or 'secondary'))
    options.classname = nil
    options.drawcontrolv2, options.padding = true, {0, 0, 0, 0}
    return WG.Chili.Button:New(options)
end
local function viewport()
    local sw, sh = Spring.GetWindowGeometry()
    local screen = WG.Chili.Screen0
    return math.floor(screen.width or sw), math.floor(screen.height or sh)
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
    local sw, sh = viewport()
    local width = math.min(550, sw - 28)
    local panel = surface('Window', WG.Chobby.lobbyInterfaceHolder, 'shell', {width = width,
        height = math.min(height, sh - 24), draggable = false, resizable = false, greedyHitTest = true})
    form = panel
    panel.OnDispose = {function() if form == panel then form = nil end end}
    WG.Chobby.PriorityPopup(panel, closeForm)
    local body = WG.Chili.ScrollPanel:New{parent = panel, x = 0, y = 0, right = 0, bottom = 0,
        padding = {0, 0, 0, 0}, horizontalScrollbar = false, OnDispose = {}}
    line(body, title, 18, 8, width - 48, nil, 18)
    return body
end
local function field(parent, caption, y, text, secret)
    label(parent, caption, 18, y, '90%', 22, MUTED)
    return WG.Chili.EditBox:New{parent = parent, x = 18, right = 18, y = y + 24, height = 36,
        text = text or '', passwordInput = secret or false, objectOverrideFont = font(14)}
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
        tooltip = state.path, objectOverrideFont = font(14)}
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
        caption = 'Browse only (requires custom game downloads)', checked = p.customContent or false, objectOverrideFont = font(14)}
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
local function roomState(battle)
    if battle.locked then return 'Locked', C.warning end
    if battle.isRunning then return 'In game', MUTED end
    if battle.passworded then return 'Password', C.warning end
    return 'Waiting', ACCENT
end

local function occupancy(parent, x, y, width, row)
    surface('Control', parent, 'empty', {x = x, y = y, width = width, height = 4,
        DrawControl = Theme.Occupancy(row.players / math.max(row.maxPlayers, 1))})
end

local function mapPreview(parent, name, x, y, width, height)
    -- Only read bundled thumbnails. Listing rooms must not trigger downloads.
    local stem = clean(name):gsub(' ', '_')
    if not stem:find('[\\/:]') then
        local path = LUA_DIRNAME .. 'configs/gameConfig/byar/minimapThumbnail/' .. stem .. '.png'
        if VFS.FileExists and VFS.FileExists(path) then
            WG.Chili.Image:New{parent = parent, file = path, x = x, y = y, width = width, height = height,
                keepAspect = true, crop = true, HitTest = function() return false end}
            return
        end
    end
    surface('Control', parent, 'empty', {x = x, y = y, width = width, height = height})
end

local function setCardSelection(key)
    local nextCard = roomCards[key]
    if selectedCard == nextCard then return end
    if selectedCard then selectedCard.communitySelected = false; selectedCard:Invalidate() end
    if nextCard then nextCard.communitySelected = true; nextCard:Invalidate() end
    selectedCard = nextCard
end

local function drawServers(profiles, records, counts, total)
    local parts = {tostring(filter), tostring(preview), tostring(total)}
    for _, p in ipairs(profiles) do
        local r = records[p.id]
        parts[#parts+1] = table.concat({p.id, clean(p.name), clean(r.status), counts[p.id] or 0,
            tostring(r.ready), tostring(r.lobby == manager.primary), tostring(p.customContent)}, '\t')
    end
    local signature = table.concat(parts, '\0')
    if signature == lastServers then return end
    lastServers = signature

    local pos = serverPanel.scrollPosY or 0
    serverPanel:ClearChildren()
    local width = layout.serverWidth - 37
    local all = button(serverPanel, '', 0, 0, width, function() setFilter(nil) end,
        {height = 58, style = filter and 'card' or 'selected', tooltip = 'Show rooms across your connections'})
    line(all, 'All servers', 10, 7, width - 18, nil, 15)
    line(all, total .. (total == 1 and ' room' or ' rooms'), 10, 32, width - 18, MUTED, 12)
    for i, p in ipairs(profiles) do
        local id, r = p.id, records[p.id]
        local busy = r.lobby and (r.lobby ~= manager.primary or manager:PrimaryBusy(id))
        local state = preview and 'Sample' or (r.ready and (r.lobby == manager.primary and 'Active' or 'Browsing')
            or (busy and (r.lobby == manager.primary and 'Connecting' or clean(r.status)) or 'Offline'))
        local mark = r.ready and ACCENT or (busy and C.warning or C.edge)
        local card = button(serverPanel, '', 0, 67 + (i - 1) * 70, width, function() setFilter(id) end,
            {height = 62, style = filter == id and 'selected' or 'card', serverMark = mark,
                tooltip = clean(p.name) .. '\n' .. clean(id, 260) .. '\n' .. clean(r.status)})
        line(card, clean(p.name), 11, 8, width - 22, nil, 14)
        local secondary = p.customContent and 'Browse only' or (r.ready and (state .. '  /  ' .. (counts[id] or 0)) or state)
        line(card, secondary, 11, 34, width - 22, r.ready and ACCENT or MUTED, 12)
    end
    restoreScroll(serverPanel, pos)
end

local function drawConnection(record)
    local connectionLobby = record and record.lobby
    -- LCS session objects must be compared directly. Their __tostring can recurse after GC.
    local signature = table.concat({tostring(filter), tostring(preview), tostring(manager.pending ~= nil),
        manager.primary:GetConnectionStatus(), record and clean(record.profile.name) or '',
        record and clean(record.status) or '', tostring(record and record.ready)}, '\0')
    if signature == lastConnection and connectionLobby == lastConnectionLobby then return end
    lastConnection, lastConnectionLobby = signature, connectionLobby
    connectionPanel:ClearChildren()
    local width = layout.centerWidth
    local actionable = record and not preview
    local actionsWidth = 128
    local textWidth = width - (actionable and (actionsWidth + 34) or 28)
    local endpoint = record and clean(record.profile.id, 260) or 'Select a server to connect its account.'
    local title = line(connectionPanel, record and clean(record.profile.name) or 'All servers', 13, 10, textWidth, nil, 17)
    title.tooltip = record and clean(record.profile.name) or nil
    line(connectionPanel, endpoint, 13, 38, textWidth, MUTED, 12).tooltip = endpoint
    if not actionable then return end

    local id = filter
    local primary = manager:PrimaryBusy(id)
    local auxiliary = connectionLobby and connectionLobby ~= manager.primary
    local action = button(connectionPanel, primary and 'Active account' or (auxiliary and 'Disconnect' or 'Connect'),
        width - actionsWidth - 10, 8, actionsWidth, function()
            if auxiliary then
                local ok, err = manager:Disconnect(id)
                if not ok then manager:Changed(err) end
            else
                connectForm(id)
            end
        end, {style = not (primary or auxiliary) and 'primary' or 'secondary', height = 32,
            tooltip = primary and "Manage this account from Chobby's main login controls." or nil})
    action:SetEnabled(not primary and not manager.pending)
    if not primary and not auxiliary and not manager.pending then
        button(connectionPanel, 'Edit', width - actionsWidth - 10, 43, 61, function() profileForm(id) end, {height = 26})
        button(connectionPanel, 'Remove', width - 73, 43, 63, function() removeProfile(id) end, {height = 26})
    end
end

local function drawRooms(rows, connected)
    local parts = {tostring(preview), tostring(filter), query, tostring(waitingOnly)}
    for _, row in ipairs(rows) do
        local b = row.battle
        parts[#parts+1] = table.concat({row.key, clean(row.serverName), clean(b.title), clean(b.mapName),
            row.players, row.maxPlayers, (roomState(b))}, '\t')
    end
    local signature = table.concat(parts, '\0')
    if signature == lastRooms then return end
    lastRooms = signature

    local pos = roomPanel.scrollPosY or 0
    roomPanel:ClearChildren()
    roomCards, selectedCard = {}, nil
    local width = layout.centerWidth - 38
    for i, row in ipairs(rows) do
        local b = row.battle
        local card = button(roomPanel, '', 0, (i - 1) * 76, width, function()
            selected, dirty = row.key, true
        end, {name = 'community_room_' .. row.key, height = 68, style = 'card',
            tooltip = clean(b.title) .. '\n' .. clean(b.mapName) .. '\n' .. clean(row.serverID)})
        roomCards[row.key] = card
        local showMap = width >= 294
        if showMap then mapPreview(card, b.mapName, 10, 10, 48, 48) end
        local start = showMap and 68 or 12
        local textWidth = width - start - 100
        line(card, clean(b.title), start, 11, textWidth, nil, 15)
        line(card, clean(row.serverName) .. '  /  ' .. clean(b.mapName), start, 38, textWidth, MUTED, 12)
        local state, stateColor = roomState(b)
        line(card, row.players .. ' / ' .. row.maxPlayers .. ' players', width - 92, 11, 84, MUTED, 11)
        line(card, state, width - 92, 35, 84, stateColor, 12)
        occupancy(card, width - 92, 55, 74, row)
    end
    if #rows == 0 then
        local blank = surface('Panel', roomPanel, 'empty', {x = 0, y = 0, width = width, height = 134})
        local heading = connected == 0 and 'Your next game starts here' or 'No rooms match this view'
        label(blank, heading, 12, 14, width - 24, 54, ACCENT, 18)
        label(blank, connected == 0 and 'Choose a server and connect, or open Preview to look around.'
            or 'Try another server, clear your search or turn off Waiting only.', 12, 74, width - 24, 55, MUTED, 13)
    end
    restoreScroll(roomPanel, pos)
end

local function drawDetails(picked, records)
    local p = picked and records[picked.serverID].profile
    local b = picked and picked.battle
    local parts = {tostring(preview), tostring(manager.pending ~= nil)}
    if b then
        parts[#parts+1] = table.concat({picked.key, clean(picked.serverName), clean(b.title), clean(b.mapName),
            clean(b.gameName), clean(b.founder), clean(b.ip), clean(b.port), clean(b.engineVersion),
            picked.players, picked.maxPlayers, (roomState(b)), tostring(b.passworded), tostring(p.customContent)}, '\t')
    end
    local signature = table.concat(parts, '\0')
    if signature == lastDetails then return end
    lastDetails = signature
    details:ClearChildren()
    local width = layout.detailsWidth

    if not picked then
        label(details, 'Select a room to see its details', 14, layout.wide and 44 or 31, width - 28, 62, MUTED, 15)
        return
    end

    local state, color = roomState(b)
    local reason = preview and 'Sample room' or (p.customContent and 'Browse only' or (b.locked and 'Room locked'
        or (manager.pending and 'Switching...' or nil)))
    local caption = reason or (b.isRunning and 'Join / spectate' or 'Join room')
    local x, y, buttonWidth = width - 132, 43, 120
    if layout.wide then
        mapPreview(details, b.mapName, 14, 43, width - 28, 143)
        line(details, clean(b.title), 14, 201, width - 28, nil, 17)
        line(details, clean(b.mapName), 14, 233, width - 28, MUTED, 13)
        line(details, state .. '  /  ' .. picked.players .. ' of ' .. picked.maxPlayers .. ' players', 14, 265, width - 28, color, 13)
        occupancy(details, 14, 293, width - 28, picked)
        line(details, 'SERVER', 14, 320, width - 28, MUTED, 11)
        line(details, clean(picked.serverName), 14, 339, width - 28, ACCENT, 14)
        line(details, clean(b.gameName), 14, 366, width - 28, MUTED, 12)
        local note = p.customContent and 'Custom launcher required' or (b.passworded and 'Password required' or '')
        line(details, note, 14, layout.detailsHeight - 80, width - 28, C.warning, 12)
        x, y, buttonWidth = 14, layout.detailsHeight - 53, width - 28
    else
        local textWidth = width - 154
        line(details, clean(b.title), 14, 31, textWidth, nil, 14)
        line(details, clean(picked.serverName) .. '  /  ' .. clean(b.mapName), 14, 57, textWidth, MUTED, 12)
        line(details, state .. '  /  ' .. picked.players .. ' of ' .. picked.maxPlayers .. ' players', 14, 77, textWidth, color, 11)
    end
    local join = button(details, caption, x, y, buttonWidth, function() joinRoom(picked) end,
        {height = 38, style = 'primary', tooltip = b.passworded and 'Password required' or nil})
    join:SetEnabled(not reason)
end

render = function()
    if not window then return end
    local records = preview and previewRecords or manager.records
    local rows = Model.Rows(records, filter, query, waitingOnly)
    local allRows = filter == nil and query == '' and not waitingOnly and rows or Model.Rows(records)
    local counts, connected, picked = {}, 0, nil
    for _, r in pairs(records) do if r.ready then connected = connected + 1 end end
    for _, row in ipairs(allRows) do counts[row.serverID] = (counts[row.serverID] or 0) + 1 end
    for _, row in ipairs(rows) do if row.key == selected then picked = row; break end end
    if not picked then selected = nil end

    countLabel:SetText(preview and 'SAMPLE PREVIEW  /  Explore with sample rooms' or
        ('%d servers connected  /  %d rooms available'):format(connected, #allRows))
    roomCount:SetText(('ROOMS  /  %d'):format(#rows))
    previewButton:SetCaption(preview and 'Exit preview' or 'Preview')
    waitingButton:SetCaption(waitingOnly and 'Waiting: on' or 'Waiting only')
    addButton:SetEnabled(not preview and not manager.pending)
    drawServers(manager:Profiles(), records, counts, #allRows)
    drawConnection(filter and records[filter])
    drawRooms(rows, connected)
    setCardSelection(selected)
    drawDetails(picked, records)
    statusLabel:SetText(preview and 'Sample rooms cannot be joined.' or clean(manager.message, 240))
end

local function buildLayout(sw, sh)
    local margin = sh < 690 and 8 or 18
    local w, h = math.min(sw - 2 * margin, 1560), math.min(sh - 2 * margin, 970)
    local wide = w >= 1120 and h >= 658
    local short = h < 550
    local header = short and 63 or (h < 645 and 126 or 150)
    local bodyHeight = h - header - 38
    local serverWidth = math.min(232, math.max(136, math.floor(w * 0.19)))
    local detailsWidth = wide and math.min(300, math.floor(w * 0.23)) or w - serverWidth - 44
    local centerWidth = w - serverWidth - 44 - (wide and detailsWidth + 12 or 0)
    local detailsHeight = wide and bodyHeight or 104
    local browserHeight = bodyHeight - (wide and 0 or detailsHeight + 10)
    layout = {sw = sw, sh = sh, centerWidth = centerWidth, detailsWidth = detailsWidth,
        detailsHeight = detailsHeight, serverWidth = serverWidth, wide = wide}

    local cx = 16 + serverWidth + 12
    local posX, posY = math.floor((sw - w) / 2), math.floor((sh - h) / 2)
    local roomPos, serverPos = roomPanel and roomPanel.scrollPosY or 0, serverPanel and serverPanel.scrollPosY or 0
    if window then
        window:ClearChildren()
        window:SetPos(posX, posY, w, h)
    else
        window = surface('Window', WG.Chobby.lobbyInterfaceHolder, 'shell', {x = posX, y = posY, width = w, height = h,
            draggable = false, resizable = false, greedyHitTest = true,
            OnDispose = {function() closeForm(); window, roomPanel, serverPanel = nil, nil, nil end}})
    end
    lastServers, lastRooms, lastDetails, lastConnection = nil, nil, nil, nil

    line(window, short and 'Find a game' or 'BAR Community Lobby', 17, short and 8 or 15, w - 338, nil, 19)
    button(window, 'Connection info', w - 320, 10, 124, connectionInfo, {height = 34})
    previewButton = button(window, 'Preview', w - 185, 10, 95, function() setPreview(not preview) end, {height = 34})
    button(window, 'Close', w - 80, 10, 63, function() window:Dispose() end, {height = 34})
    if short then
        countLabel = label(window, '', 17, 32, w - 338, 23, ACCENT, 12)
    else
        local intro = surface('Panel', window, 'banner', {x = 16, y = 54, width = w - 32, height = header - 64})
        line(intro, 'Find a game', 16, 5, w - 70, nil, 25)
        countLabel = label(intro, '', 16, 38, w - 68, 23, ACCENT, 12)
    end

    local rail = surface('Panel', window, 'panel', {x = 16, y = header, width = serverWidth, height = bodyHeight})
    line(rail, 'SERVERS', 11, 9, serverWidth - 22, MUTED, 11)
    serverPanel = WG.Chili.ScrollPanel:New{parent = rail, x = 10, y = 33, right = 8, bottom = 55,
        padding = {0, 0, 0, 0}, horizontalScrollbar = false}
    addButton = button(rail, '+ Add server', 10, bodyHeight - 43, serverWidth - 20, function() profileForm() end, {height = 32})

    connectionPanel = surface('Control', window, 'panel', {x = cx, y = header, width = centerWidth, height = 78})
    local list = surface('Panel', window, 'panel',
        {x = cx, y = header + 89, width = centerWidth, height = browserHeight - 89})
    roomCount = label(list, '', 13, 9, centerWidth - 26, 22, MUTED, 11)
    search = WG.Chili.EditBox:New{parent = list, x = 11, y = 32, width = centerWidth - 184, height = 34, text = query,
        hint = 'Search room, map or server', objectOverrideFont = font(13),
        OnTextModified = {function(obj) query, dirty = obj.text, true end}}
    button(list, 'Clear', centerWidth - 166, 32, 54, function() query = ''; search:SetText(''); dirty = true end, {height = 34})
    waitingButton = button(list, 'Waiting only', centerWidth - 105, 32, 94, function() waitingOnly, dirty = not waitingOnly, true end, {height = 34})
    roomPanel = WG.Chili.ScrollPanel:New{parent = list, x = 10, y = 76, right = 9, bottom = 9,
        padding = {0, 0, 0, 0}, horizontalScrollbar = false}

    local dx = wide and cx + centerWidth + 12 or cx
    local dy = wide and header or header + browserHeight + 10
    local inspector = surface('Panel', window, 'panel', {x = dx, y = dy, width = detailsWidth, height = detailsHeight})
    line(inspector, 'ROOM DETAILS', 14, 9, detailsWidth - 28, MUTED, 11)
    details = WG.Chili.Control:New{parent = inspector, x = 0, y = 0, width = detailsWidth, height = detailsHeight,
        padding = {0, 0, 0, 0}, noFont = true}
    statusLabel = label(window, '', 18, h - 28, w - 36, 24, MUTED, 12)

    render()
    restoreScroll(serverPanel, serverPos)
    restoreScroll(roomPanel, roomPos)
end

open = function()
    if not initialize() then return end
    if window then window:BringToFront(); return end
    buildLayout(viewport())
end
function widget:Initialize() WG.MultiServerBrowser = {Open = open} end
function widget:Update()
    local timer = Spring.GetTimer()
    local dt = Spring.DiffTimers(timer, lastTimer)
    lastTimer = timer
    if not initialize() then return end
    manager:Update(dt)
    refresh = refresh + dt
    if not window then return end
    local sw, sh = viewport()
    if sw ~= layout.sw or sh ~= layout.sh then
        buildLayout(sw, sh)
    elseif dirty or refresh > 1 then
        dirty, refresh = false, 0
        render()
    end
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
