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
local page, document, embedded
local savedProfiles, savedSnapshot = {}, false
local filter, selected, query, waitingOnly = nil, nil, '', false
local preview, previewRecords, search, previewButton, addButton, waitingButton
local layout, roomCount, roomCards, selectedCard
local roomLimit, requireSelection = 30, false
local lastServers, lastRooms, lastDetails, lastConnection, lastConnectionLobby
local featuredKey, featureReveal
local FEATURE_REVEAL_SECONDS = 0.20
local dirty, refresh, lastTimer = true, 0, Spring.GetTimer()
local MUTED, ACCENT = C.muted, C.accentHi
local open, render, profileForm

local function clean(value, limit)
    return Theme.UTF8Prefix(tostring(value or ''):gsub('\255...', ''):gsub('[%c]', ' '), limit or 200)
end
local fontFiles = {
    body = 'fonts/IBMPlexSans-Regular.ttf',
    display = 'fonts/ChakraPetch-SemiBold.ttf',
    mono = 'fonts/JetBrainsMono-Regular.ttf',
}
local colorKeys = {[MUTED] = 'muted', [ACCENT] = 'cyan', [C.mint] = 'mint', [C.warning] = 'amber', [C.danger] = 'danger'}
local function font(size, color, family)
    local rawSize = size or 14
    family = family or (rawSize >= 16 and 'display' or 'body')
    return WG.Chobby.Configuration:GetFont(rawSize, 'community_' .. family .. '_' .. (colorKeys[color] or 'ink'),
        {color = color or C.ink, font = fontFiles[family]}, true)
end
local function label(parent, text, x, y, width, height, color, size, family)
    if size and size <= 3 then size = ({14, 19, 26})[size] end
    return WG.Chili.TextBox:New{parent = parent, text = text, x = x, y = y, width = width,
        height = height or 24, autoHeight = false, objectOverrideFont = font(size, color, family),
        noFont = false, HitTest = function() return false end}
end
local function line(parent, text, x, y, width, color, size, family)
    return label(parent, Theme.FitText(text, font(size, color, family), width - 3), x, y, width, (size or 14) + 10,
        color, size, family)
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
    options.objectOverrideFont, options.OnClick = font(14, nil, 'display'), {function(control)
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
            if window and not embedded then window:Dispose() end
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
    roomLimit, requireSelection = 30, false
end
local function setPreview(value)
    preview, selected, filter, dirty = value, nil, nil, true
    roomLimit, requireSelection = 30, false
    previewRecords = value and Preview(manager:Profiles()) or nil
    lastServers, lastRooms, lastDetails, lastConnection = nil, nil, nil, nil
end
local function roomIdentity(battle)
    local expected = {}
    for _, key in ipairs({'founder', 'ip', 'port', 'engineVersion', 'gameName'}) do expected[key] = battle[key] end
    return expected
end
local function joinRoom(row, expected)
    if preview then return end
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
    return 'Waiting', C.mint
end

local function occupancy(parent, x, y, width, row)
    surface('Control', parent, 'empty', {x = x, y = y, width = width, height = 4,
        DrawControl = Theme.Occupancy(row.players / math.max(row.maxPlayers, 1))})
end

local function bundledArt(name)
    -- Only read bundled art. Listing rooms must not trigger downloads.
    local stem = clean(name):gsub(' ', '_')
    if not VFS.FileExists or stem:find('[\\/:]') then return end
    local art = LUA_DIRNAME .. 'configs/gameConfig/byar/'
    local path = art .. 'minimapOverride/' .. stem .. '.jpg'
    if VFS.FileExists(path) then return path end
    path = art .. 'minimapThumbnail/' .. stem .. '.png'
    if VFS.FileExists(path) then return path end
end

local function mapPreview(parent, name, x, y, width, height, featured)
    local path = bundledArt(name)
    if path then
        WG.Chili.Image:New{parent = parent, file = path, x = x, y = y, width = width, height = height,
            keepAspect = false, crop = true, HitTest = function() return false end}
    else
        surface('Control', parent, 'banner', {x = x, y = y, width = width, height = height})
    end
    return surface('Control', parent, 'banner', {name = featured and 'community_feature_art' or nil,
        x = x, y = y, width = width, height = height, DrawControl = Theme.MapShade,
        HitTest = function() return false end})
end

local function advanceFeature(dt)
    if not featureReveal then return end
    local reveal = featureReveal
    local progress = WG.Chobby.Configuration.animate_lobby and math.min(1, reveal.revealProgress + dt / FEATURE_REVEAL_SECONDS) or 1
    reveal.revealProgress = progress
    reveal:Invalidate()
    if progress >= 1 then featureReveal = nil end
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

    local pos = serverPanel.scrollPosX or 0
    serverPanel:ClearChildren()
    local x = 0
    local function tab(title, state, id, tooltip)
        local titleFont = font(13)
        local textWidth = titleFont.GetTextWidth and titleFont:GetTextWidth(title) or #title * 8
        local width = math.min(200, math.max(108, textWidth + 26))
        local card = button(serverPanel, '', x, 0, width, function() setFilter(id) end,
            {name = 'community_server_' .. (id or 'all'), height = 42, style = filter == id and 'selected' or 'secondary', tooltip = tooltip})
        line(card, title, 10, 3, width - 18, nil, 13)
        line(card, state, 10, 22, width - 18, MUTED, 10, 'mono')
        x = x + width + 6
    end
    tab('All servers', total .. (total == 1 and ' room' or ' rooms'))
    for _, p in ipairs(profiles) do
        local id, r = p.id, records[p.id]
        local busy = r.lobby and (r.lobby ~= manager.primary or manager:PrimaryBusy(id))
        local state = preview and 'Sample' or (r.ready and (r.lobby == manager.primary and 'Active' or 'Browsing')
            or (busy and (r.lobby == manager.primary and 'Connecting' or clean(r.status)) or 'Offline'))
        local secondary = r.ready and (state .. '  /  ' .. (counts[id] or 0)) or state
        tab(clean(p.name), secondary, id, clean(id, 260) .. '\n' .. clean(r.status)
            .. (p.customContent and '\nBrowse only' or ''))
    end
    serverPanel:UpdateLayout()
    serverPanel:SetScrollPos(pos, nil, false, true)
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
    if not record or preview then return end

    local width = layout.width
    local id = filter
    local primary = manager:PrimaryBusy(id)
    local auxiliary = connectionLobby and connectionLobby ~= manager.primary
    local canEdit = not primary and not auxiliary and not manager.pending
    local reserved = canEdit and 261 or 137
    local name = clean(record.profile.name)
    local endpoint = clean(record.profile.id, 260)
    local title = line(connectionPanel, name, 12, 4, width - reserved - 22, nil, 15)
    title.tooltip = name .. '\n' .. endpoint
    line(connectionPanel, endpoint, 12, 26, width - reserved - 22, MUTED, 11)
    local action = button(connectionPanel, primary and 'Active account' or (auxiliary and 'Disconnect' or 'Connect'),
        width - reserved, 7, 126, function()
            if auxiliary then
                local ok, err = manager:Disconnect(id)
                if not ok then manager:Changed(err) end
            else
                connectForm(id)
            end
        end, {style = not (primary or auxiliary) and 'primary' or 'secondary', height = 32,
            tooltip = primary and "Manage this account from the main Account menu." or nil})
    action:SetEnabled(not primary and not manager.pending)
    if canEdit then
        button(connectionPanel, 'Edit', width - 129, 7, 53, function() profileForm(id) end, {height = 32})
        button(connectionPanel, 'Remove', width - 71, 7, 60, function() removeProfile(id) end, {height = 32})
    end
end

local function drawRooms(rows, connected)
    local parts = {tostring(preview), tostring(filter), query, tostring(waitingOnly), tostring(roomLimit), tostring(#rows)}
    local shown = math.min(roomLimit, #rows)
    for i = 1, shown do
        local row, b = rows[i], rows[i].battle
        parts[#parts+1] = table.concat({row.key, clean(row.serverName), clean(b.title), clean(b.mapName),
            row.players, row.maxPlayers, (roomState(b))}, '\t')
    end
    local signature = table.concat(parts, '\0')
    if signature == lastRooms then return end
    lastRooms = signature

    roomPanel:ClearChildren()
    roomCards, selectedCard = {}, nil
    local columnCount, gap = layout.columns, 12
    local width = math.floor((layout.width - (columnCount - 1) * gap) / columnCount)
    local imageHeight = layout.columns == 1 and 104 or 130
    local height = imageHeight + 98
    for i = 1, shown do
        local row, b = rows[i], rows[i].battle
        local x = ((i - 1) % columnCount) * (width + gap)
        local y = math.floor((i - 1) / columnCount) * (height + gap)
        local card = button(roomPanel, '', x, y, width, function()
            selected, requireSelection, dirty = row.key, false, true
            page:SetScrollPos(nil, 0, false, true)
        end, {name = 'community_room_' .. row.key, height = height, style = 'card',
            tooltip = clean(b.title) .. '\n' .. clean(b.mapName) .. '\n' .. clean(row.serverID)})
        roomCards[row.key] = card
        mapPreview(card, b.mapName, 6, 6, width - 12, imageHeight)
        line(card, clean(row.serverName), 13, imageHeight + 13, width - 26, ACCENT, 11, 'mono')
        line(card, clean(b.title), 13, imageHeight + 30, width - 26, nil, 19)
        local state, stateColor = roomState(b)
        line(card, row.players .. ' / ' .. row.maxPlayers .. ' players  /  ' .. state, 13, imageHeight + 58,
            width - 26, stateColor, 11, 'mono')
        occupancy(card, 13, imageHeight + 81, width - 26, row)
    end
    local gridHeight = math.ceil(shown / columnCount) * (height + gap)
    if shown < #rows then
        button(roomPanel, 'More rooms', 0, gridHeight, 136, function() roomLimit, dirty = roomLimit + 30, true end)
        gridHeight = gridHeight + 48
    elseif shown == 0 then
        label(roomPanel, connected == 0 and 'Connect to a server to see its rooms.' or 'No rooms match this view',
            0, 10, layout.width, 28, nil, 17)
        label(roomPanel, connected == 0 and 'Preview lets you browse sample rooms while signed out.'
            or 'Try another server, clear your search or turn off Waiting only.',
            0, 44, layout.width, 48, MUTED, 13)
        gridHeight = 100
    end
    layout.gridHeight = gridHeight
    roomPanel:SetPos(nil, nil, nil, gridHeight)
end

local function chooseServer()
    local primaryID = manager:PrimaryEndpointID()
    local profile = manager:Profiles()[1]
    if primaryID and manager.records[primaryID] then
        setFilter(primaryID)
    elseif profile then
        setFilter(profile.id)
    else
        profileForm()
        return
    end
    render()
    page:SetScrollPos(nil, layout.gridY - 95, false, true)
end

local function drawDetails(picked, records, connected, rows)
    local p = picked and records[picked.serverID].profile
    local b = picked and picked.battle
    local parts = {tostring(preview), tostring(manager.pending ~= nil), tostring(connected), tostring(#rows)}
    if b then
        parts[#parts+1] = table.concat({picked.key, clean(picked.serverName), clean(b.title), clean(b.mapName),
            clean(b.gameName), clean(b.founder), clean(b.ip), clean(b.port), clean(b.engineVersion),
            picked.players, picked.maxPlayers, (roomState(b)), tostring(b.passworded), tostring(p.customContent)}, '\t')
    end
    local signature = table.concat(parts, '\0')
    if signature == lastDetails then return end
    lastDetails = signature
    featureReveal = nil
    details:ClearChildren()
    local width, height = layout.width, layout.heroHeight
    local split = layout.split
    local artWidth = split and math.floor(width * 0.59) or width - 16
    local artHeight = split and height - 16 or 125
    local x = split and artWidth + 30 or 16
    local y = split and 21 or artHeight + 17
    local textWidth = width - x - 22
    local art = mapPreview(details, b and b.mapName or 'Supreme Isthmus v2.1', 8, 8, artWidth, artHeight, true)
    local key = b and picked.key or false
    if key ~= featuredKey and WG.Chobby.Configuration.animate_lobby then
        art.revealProgress, featureReveal = 0, art
    end
    featuredKey = key

    if not picked then
        local heading = connected == 0 and 'Your next game starts here' or 'Select a room to see its details'
        label(details, heading, x, y + 15, textWidth, 58, nil, split and 25 or 20)
        label(details, connected == 0 and 'Choose a server to see its live rooms.'
            or 'Pick a room from the gallery to see its map and status.', x, y + 79, textWidth, 35, MUTED, 13)
        if connected == 0 and not preview then
            button(details, 'Choose a server', x, height - 54, math.min(textWidth, 210), chooseServer, {height = 40, style = 'primary'})
        end
        return
    end

    local state, color = roomState(b)
    local reason = preview and 'Sample room' or (p.customContent and 'Browse only' or (b.locked and 'Room locked'
        or (manager.pending and 'Switching...' or nil)))
    local caption = reason or (b.isRunning and 'Join / spectate' or 'Join room')
    line(details, clean(picked.serverName), x, y, textWidth, ACCENT, 11, 'mono')
    local title = line(details, clean(b.title), x, y + 24, textWidth, nil, split and 30 or 22)
    title.tooltip = clean(b.title)
    line(details, clean(b.mapName), x, y + 68, textWidth, MUTED, 13)
    line(details, picked.players .. ' / ' .. picked.maxPlayers .. ' players  /  ' .. state,
        x, y + 92, textWidth, color, 11, 'mono')
    if split then occupancy(details, x, y + 120, textWidth, picked) end
    if b.passworded and split then
        line(details, 'Password required', x, y + 135, textWidth, C.warning, 11)
    end
    local identity = roomIdentity(b)
    local join = button(details, caption, x, height - 54, textWidth, function() joinRoom(picked, identity) end,
        {height = 40, style = 'primary', tooltip = b.passworded and 'Password required' or nil})
    join:SetEnabled(not reason)
end

render = function()
    if not layout or not window then return end
    local records = preview and previewRecords or manager.records
    local rows = Model.Rows(records, filter, query, waitingOnly)
    local allRows = filter == nil and query == '' and not waitingOnly and rows or Model.Rows(records)
    local counts, connected, picked = {}, 0, nil
    for _, r in pairs(records) do if r.ready then connected = connected + 1 end end
    for _, row in ipairs(allRows) do counts[row.serverID] = (counts[row.serverID] or 0) + 1 end
    for _, row in ipairs(rows) do if row.key == selected then picked = row; break end end
    if not picked and selected then
        selected, requireSelection = nil, true
    end
    if not picked and not requireSelection then picked = rows[1] end

    countLabel:SetText(preview and 'SAMPLE ROOMS  /  SIGNED-OUT PREVIEW' or
        ('%d servers connected  /  %d rooms available'):format(connected, #allRows))
    roomCount:SetText(('Rooms (%d)'):format(#rows))
    previewButton:SetCaption(preview and 'Exit preview' or 'Preview')
    waitingButton:SetCaption(waitingOnly and 'Waiting: on' or 'Waiting only')
    addButton:SetEnabled(not preview and not manager.pending)
    drawServers(manager:Profiles(), records, counts, #allRows)
    drawConnection(filter and records[filter])
    drawRooms(rows, connected)
    setCardSelection(picked and picked.key)
    drawDetails(picked, records, connected, rows)
    local connectionHeight = filter and not preview and 55 or 0
    local gridY = layout.gridY + connectionHeight
    connectionPanel:SetVisibility(connectionHeight > 0)
    if roomPanel.y ~= gridY then roomPanel:SetPos(nil, gridY) end
    local height = gridY + layout.gridHeight + 16
    if document.height ~= height then document:SetPos(nil, nil, nil, height) end
    statusLabel:SetText(preview and 'Sample rooms cannot be joined.' or clean(manager.message, 240))
end

local function buildLayout(sw, sh)
    local w = math.min(sw - 40, 1560)
    local x = math.floor((sw - w) / 2) - 5
    local split = w >= 660
    local heroHeight = split and 258 or 310
    local inlineFilters = w >= 1030
    local filtersY = heroHeight + 129
    local gridY = filtersY + (inlineFilters and 68 or 112)

    -- Keep the page in place if its host window is resized.
    local pos = page and page.scrollPosY or 0
    window:ClearChildren()
    layout = {sw = sw, sh = sh, width = w, split = split, heroHeight = heroHeight,
        gridY = gridY, columns = w >= 1020 and 3 or (w >= 590 and 2 or 1)}
    lastServers, lastRooms, lastDetails, lastConnection = nil, nil, nil, nil
    page = WG.Chili.ScrollPanel:New{parent = window, x = 0, y = 0, right = 0, bottom = 34,
        padding = {0, 0, 0, 0}, backgroundColor = {0, 0, 0, 0}, borderColor = {0, 0, 0, 0}, horizontalScrollbar = false}
    document = WG.Chili.Control:New{parent = page, x = x, y = 0, width = w, height = 560,
        padding = {0, 0, 0, 0}, noFont = true}

    local controlsWidth = embedded and 216 or 285
    local stackedHeader = w < 640
    local titleWidth = stackedHeader and w or w - controlsWidth - 10
    local buttonY = stackedHeader and 65 or 30
    local heroY = stackedHeader and 110 or 96
    local shift = heroY - 96
    gridY, filtersY = gridY + shift, filtersY + shift
    layout.gridY = gridY
    line(document, 'Find your next battle', 0, 8, titleWidth, nil, stackedHeader and 28 or 44)
    countLabel = label(document, '', 0, stackedHeader and 43 or 64, titleWidth, 23, ACCENT, 11, 'mono')
    local buttonsX = stackedHeader and 0 or w - controlsWidth
    button(document, 'Connection info', buttonsX, buttonY, 112, connectionInfo, {height = 32})
    previewButton = button(document, 'Preview', buttonsX + 119, buttonY, 94, function() setPreview(not preview) end, {height = 32})
    if not embedded then
        button(document, 'Close', buttonsX + 220, buttonY, 65, function() window:Dispose() end, {height = 32})
    end

    details = surface('Panel', document, 'featured', {x = 0, y = heroY, width = w, height = heroHeight})
    roomCount = label(document, '', 0, heroY + heroHeight + 6, w, 32, nil, 22)
    local serverWidth = w - (inlineFilters and 430 or 113)
    serverPanel = WG.Chili.ScrollPanel:New{parent = document, x = 0, y = filtersY + 9, width = serverWidth,
        height = 56, padding = {0, 0, 0, 0}, backgroundColor = {0, 0, 0, 0}, borderColor = {0, 0, 0, 0}, verticalScrollbar = false}
    addButton = button(document, '+ Add server', serverWidth + 5, filtersY + 9, 103,
        function() profileForm() end, {height = 41})

    local searchX, searchY = inlineFilters and w - 309 or 0, filtersY + (inlineFilters and 13 or 67)
    local searchWidth = inlineFilters and 146 or w - 162
    local function searchChanged(obj)
        if obj.text == query then return end
        query, roomLimit, requireSelection, dirty = obj.text, 30, false, true
    end
    search = WG.Chili.EditBox:New{parent = document, x = searchX, y = searchY, width = searchWidth, height = 33,
        text = query, hint = 'Search rooms', tooltip = 'Search by room, map or server', objectOverrideFont = font(13),
        objectOverrideHintFont = font(12, MUTED), OnTextModified = {searchChanged}}
    local controlsX = searchX + searchWidth + 5
    button(document, 'Clear', controlsX, searchY, 48, function() search:SetText(''); searchChanged(search) end, {height = 33})
    waitingButton = button(document, 'Waiting only', controlsX + 54, searchY, 101, function()
        waitingOnly, roomLimit, requireSelection, dirty = not waitingOnly, 30, false, true
    end, {height = 33})
    connectionPanel = surface('Control', document, 'panel', {x = 0, y = gridY, width = w, height = 46})
    roomPanel = WG.Chili.Control:New{parent = document, x = 0, y = gridY, width = w, height = 100,
        padding = {0, 0, 0, 0}, noFont = true}
    local bar = surface('Panel', window, 'panel', {x = 0, right = 0, bottom = 0, height = 34})
    statusLabel = label(bar, '', x + 3, 8, w, 22, MUTED, 12)

    render()
    restoreScroll(page, pos)
end

local function onDispose()
    closeForm()
    window, page, document, roomPanel, serverPanel, layout = nil, nil, nil, nil, nil, nil
    featuredKey, featureReveal = nil, nil
    embedded = false
end

local function createView()
    if not initialize() then return end
    if window and embedded then return window end
    if window then window:Dispose() end
    embedded = true
    window = surface('Control', nil, 'shell', {name = 'communityFieldGuide', x = 0, y = 0, right = 0, bottom = 0,
        OnDispose = {onDispose}, OnHide = {closeForm}})
    return window
end

open = function()
    if not initialize() then return end
    local root = WG.Chobby.interfaceRoot
    if root and root.OpenFieldGuide then root.OpenFieldGuide(); return end
    if window then window:BringToFront(); return end
    local sw, sh = viewport()
    local w, h = sw - 24, sh - 24
    window = surface('Window', WG.Chobby.lobbyInterfaceHolder, 'shell', {x = 12, y = 12, width = w, height = h,
        draggable = false, resizable = false, greedyHitTest = true, OnDispose = {onDispose}})
    buildLayout(w, h)
end

function widget:Initialize() WG.MultiServerBrowser = {Open = open, CreateView = createView} end
function widget:Update()
    local timer = Spring.GetTimer()
    local dt = Spring.DiffTimers(timer, lastTimer)
    lastTimer = timer
    if not initialize() then return end
    manager:Update(dt)
    refresh = refresh + dt
    if not window then return end
    local sw, sh
    if embedded then
        if not window.parent then return end
        sw, sh = window.width, window.height
    else
        sw, sh = viewport()
        sw, sh = sw - 24, sh - 24
        if window.width ~= sw or window.height ~= sh then window:SetPos(12, 12, sw, sh) end
    end
    if sw < 355 or sh < 160 then return end
    if not layout or sw ~= layout.sw or sh ~= layout.sh then
        buildLayout(sw, sh)
    elseif dirty or refresh > 1 then
        dirty, refresh = false, 0
        render()
    end
    advanceFeature(dt)
end
function widget:GetConfigData()
    if manager then return {version = 2, profiles = manager:Profiles()} end
    -- Chobby may save configuration before its lobby API is ready. Only mark an
    -- empty profile list as intentional if a complete snapshot was loaded.
    return {version = savedSnapshot and 2 or nil, profiles = savedProfiles}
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
