-- SPDX-License-Identifier: GPL-2.0-or-later
local Profile = VFS.Include(LUA_DIRNAME .. "widgets/chobby/components/player_profile_model.lua", nil, VFS.RAW_FIRST)
local json = VFS.Include("libs/json.lua", nil, VFS.RAW_FIRST)

local LOCAL_SCAN_LIMIT = 48
local MAX_FILE_BYTES = 512 * 1024
local ROW_HEIGHT = 62
local ROW_GAP = 7
local displayFont = "fonts/ChakraPetch-SemiBold.ttf"
local dataFont = "fonts/JetBrainsMono-Regular.ttf"
local requestSerial = 0

local function decodeFile(path)
    local file = io.open(path, "rb")
    if not file then return end
    local body = file:read(MAX_FILE_BYTES + 1)
    file:close()
    if not body or #body > MAX_FILE_BYTES then return end
    local ok, response = pcall(json.decode, body)
    if ok and type(response) == "table" then return response end
end

local function getAccount()
    return Profile.ActiveAccount(WG.LibLobby and WG.LibLobby.lobby)
end

return function(theme)
    local Chili = WG.Chili
    local configuration = WG.Chobby.Configuration
    local colors = theme.Colors
    local function font(size, tint, face)
        tint = tint or "ink"
        return configuration:GetFont(size, "player_profile_" .. tint .. (face or ""), {
            color = colors[tint], font = face,
        }, true)
    end
    local function label(parent, caption, x, y, right, height, size, tint, face, align)
        return Chili.TextBox:New{parent = parent, text = caption, x = x, y = y, right = right, height = height,
            autoHeight = false, multiline = align ~= "center", align = align,
            objectOverrideFont = font(size, tint, face), HitTest = function() return false end}
    end
    local function panel(parent, style, x, y, right, height, width)
        return Chili.Panel:New{parent = parent, x = x, y = y, right = right, height = height, width = width, noFont = true,
            padding = {0, 0, 0, 0}, drawcontrolv2 = true, DrawControl = theme.Surface(style)}
    end
    local function action(parent, caption, x, right, y, width, callback, style)
        return Chili.Button:New{parent = parent, x = x, right = right, y = y, width = width, height = 37,
            caption = caption, objectOverrideFont = font(14, nil, displayFont), drawcontrolv2 = true,
            DrawControl = theme.Button(style), OnClick = {callback}}
    end
    local function layoutLabel(object, text)
        if object.font and object.width and object.width > 12 then
            text = theme.FitText(text, object.font, object.width - 3)
        end
        object:SetText(text)
    end

    local view = Chili.Control:New{name = "communityPlayerProfile", x = 0, y = 0, right = 0, bottom = 0, noFont = true}
    local scroll = Chili.ScrollPanel:New{parent = view, x = 0, y = 0, right = 0, bottom = 0,
        padding = {0, 0, 0, 0}, horizontalScrollbar = false}
    local content = Chili.Control:New{name = "communityProfileContent", parent = scroll, x = 24, y = 17, right = 24,
        height = 420, noFont = true, padding = {0, 0, 0, 0}}
    label(content, "Profile", 0, 0, 0, 47, 36, nil, displayFont)
    local profileCard = panel(content, "featured", 0, 58, 0, 141)
    local avatar = panel(profileCard, "chip", 18, 30, nil, 58, 58)
    local initial = label(avatar, "", 0, 10, 0, 35, 29, "accent", displayFont, "center")
    local identity = Chili.Control:New{parent = profileCard, x = 91, y = 17, width = 430, height = 111,
        noFont = true, padding = {0, 0, 0, 0}}
    label(identity, "SERVER ACCOUNT", 0, 1, 0, 18, 11, "accent", dataFont)
    local username = label(identity, "", 0, 23, 0, 37, 27, nil, displayFont)
    local endpoint = label(identity, "", 0, 60, 0, 38, 13, "muted")

    local function metric(title)
        local tile = panel(profileCard, "card", 0, 18, nil, 103, 140)
        label(tile, title, 13, 12, 10, 20, 11, "muted", dataFont)
        return tile, label(tile, "", 13, 43, 10, 40, 27, "ink", dataFont)
    end
    local levelTile, rankValue = metric("RANK LEVEL")
    local skillTile, skillValue = metric("OPENSKILL")

    local heading = label(content, "Match history", 0, 0, 0, 35, 25, nil, displayFont)
    local controls = Chili.Control:New{parent = content, x = 0, y = 0, right = 0, height = 37, noFont = true}
    local lookup = Chili.EditBox:New{parent = content, x = 0, y = 0, right = 136, height = 37,
        text = "", hint = "Player name in a saved replay", objectOverrideFont = font(13),
        objectOverrideHintFont = font(13, "muted"), padding = {8, 4, 8, 4}}
    local sourceCard = panel(content, "panel", 0, 0, 0, 72)
    local sourceTag = label(sourceCard, "", 13, 10, 13, 19, 11, "accent", dataFont)
    local instruction = label(sourceCard, "", 13, 32, 13, 37, 13, "muted")
    local recordCount = label(content, "", 0, 0, 0, 21, 11, "muted", dataFont)
    local history = Chili.Control:New{parent = content, x = 0, y = 0, right = 0, height = 1, noFont = true}

    local isOpen, activeAccount, scan, pending
    local tickGeneration = 0
    local source = "local"
    local localRows, officialRows = {}, {}
    local localNote, barNote = "", "Load your public matches by exact BAR username."
    local localButton, barButton, searchButton
    local historyY, contentWidth = 222, 960

    local function updateHistoryLayout(numRows, showSearch)
        local sourceY = historyY + (showSearch and 134 or 86)
        local rowsY = sourceY + 110
        sourceCard:SetPos(nil, sourceY)
        recordCount:SetPos(nil, sourceY + 84)
        recordCount:SetVisibility(numRows > 0)
        history:SetPos(nil, rowsY, nil, math.max(1, numRows * (ROW_HEIGHT + ROW_GAP)))
        content:SetPos(nil, nil, nil, numRows == 0 and sourceY + 92 or rowsY + numRows * (ROW_HEIGHT + ROW_GAP) + 10)
    end

    local function layout(width)
        local inset, gap = 18, 9
        local compact = width < 670
        local metricWidth = compact and math.floor((width - 2 * inset - gap) / 2) or math.min(165, math.floor(width * 0.19))
        local metricHeight = compact and 74 or 103
        local metricsX = compact and inset or (width - 2 * metricWidth - inset - gap)
        local metricsY = compact and 113 or 19
        local valueY = compact and 35 or 43
        profileCard:SetPos(nil, nil, nil, compact and 204 or 141)
        identity:SetPos(nil, nil, (compact and width or metricsX) - 109)
        levelTile:SetPos(metricsX, metricsY, metricWidth, metricHeight)
        skillTile:SetPos(metricsX + metricWidth + gap, metricsY, metricWidth, metricHeight)
        rankValue:SetPos(nil, valueY)
        skillValue:SetPos(nil, valueY)
        historyY = compact and 280 or 220
        heading:SetPos(nil, historyY)
        controls:SetPos(nil, historyY + 39)
        lookup:SetPos(nil, historyY + 86)
        searchButton:SetPos(nil, historyY + 86)
    end

    local function draw()
        if not isOpen then return end
        local signedIn = activeAccount ~= nil
        local officialURL = Profile.OfficialHistoryURL(activeAccount)
        local usernameText = signedIn and activeAccount.name or "Signed out"
        initial:SetText(signedIn and (activeAccount.name:match("[%a%d]") or "?"):upper() or "-")
        layoutLabel(username, usernameText)
        identity.tooltip = signedIn and usernameText or nil
        endpoint:SetText(signedIn and ((officialURL and "Official BAR  /  " or "Community server  /  ") ..
            activeAccount.host .. ":" .. activeAccount.port) or "Sign in to see your account details and rank.")
        local level = activeAccount and activeAccount.level
        local skill = activeAccount and activeAccount.skill
        rankValue:SetText(level and tostring(level) or "N/A")
        skillValue:SetText(skill and ("%.1f"):format(skill) or "N/A")
        local showSearch = not signedIn and source == "local"
        lookup:SetVisibility(showSearch)
        searchButton:SetVisibility(showSearch)

        localButton.communitySelected = source == "local"
        localButton:Invalidate()
        local canLoadBar = officialURL and WG.DownloadHandler and WG.WrapperLoopback
        barButton.communitySelected = source == "bar"
        barButton:Invalidate()
        barButton:SetEnabled(not not canLoadBar and pending == nil)
        local rows = source == "local" and localRows or officialRows
        local note = source == "local" and localNote or barNote
        sourceTag:SetText(source == "local" and "SAVED ON THIS DEVICE" or "BAR LIVE SERVICES")
        instruction:SetText(note)
        updateHistoryLayout(#rows, showSearch)
        if #rows > 0 then
            local wins, losses = 0, 0
            for _, row in ipairs(rows) do
                if row.result == "Win" then wins = wins + 1 end
                if row.result == "Loss" then losses = losses + 1 end
            end
            local unknown = #rows - wins - losses
            local summary = ("SHOWN %d  /  WINS %d  /  LOSSES %d"):format(#rows, wins, losses)
            if unknown > 0 then summary = summary .. ("  /  UNKNOWN %d"):format(unknown) end
            recordCount:SetText(summary)
        end
        history:ClearChildren()
        for i, row in ipairs(rows) do
            local card = panel(history, "card", 0, (i - 1) * (ROW_HEIGHT + ROW_GAP), 0, ROW_HEIGHT)
            local onlineDetails = row.url and WG.BrowserHandler and WG.BrowserHandler.OpenUrl
            local localReplay = row.replayPath and row.engine and row.game ~= "" and WG.SteamCoopHandler
            local canView = onlineDetails or localReplay
            local resultPanel = panel(card, "chip", nil, 16, canView and 103 or 12, 29, 74)
            local resultTint = row.result == "Win" and "accent" or row.result == "Loss" and "danger" or "muted"
            label(resultPanel, row.result, 0, 6, 0, 22, 12, resultTint, dataFont, "center")
            local right = canView and 190 or 100
            local mapName = label(card, row.map, 13, 6, right, 27, 18, nil, displayFont)
            layoutLabel(mapName, row.map)
            card.tooltip = row.map
            label(card, row.date .. "  /  " .. row.duration .. "  /  " .. row.players .. " players",
                13, 34, right, 26, 11, "muted", dataFont)
            if canView then
                action(card, onlineDetails and "Details" or "Watch", nil, 12, 12, 80, function()
                    if onlineDetails then
                        WG.BrowserHandler.OpenUrl(row.url)
                    elseif VFS.FileExists(row.replayPath, VFS.RAW_ONLY) then
                        local offEngine = not configuration:IsValidEngineVersion(row.engine)
                        WG.SteamCoopHandler.AttemptGameStart("replay", row.game, row.map, nil, nil, row.replayPath, offEngine and row.engine)
                    else
                        WG.Chobby.InformationPopup("This replay has been removed.", {width = 345, height = 175})
                    end
                end, "secondary")
            end
        end
    end

    local function sameIdentity()
        local current = getAccount()
        return (current and current.key) == (activeAccount and activeAccount.key)
    end

    local function addLocal(state, path, engine, game, map, players, seconds, winners)
        local row = Profile.LocalEntry(path, game, map, players, seconds, winners, state.name)
        if row then
            row.engine = type(engine) == "string" and engine or nil
            localRows[#localRows + 1] = row
        end
    end

    local readNext
    local function onReplay(path, engine, game, map, players, seconds, winners)
        local state = scan
        if not state or not state.waiting or not isOpen or not sameIdentity() or Profile.ReplayPath(path) ~= state.waiting then return end
        addLocal(state, path, engine, game, map, players, seconds, winners)
        state.waiting = nil
        WG.Delay(function() readNext(state) end, 0)
    end

    readNext = function(state)
        if scan ~= state or not isOpen or not sameIdentity() then return end
        while state.index <= #state.paths and state.index <= LOCAL_SCAN_LIMIT do
            local path = state.paths[state.index]
            state.index = state.index + 1
            local cached = decodeFile(path .. ".cache")
            if cached and Profile.ReplayPath(cached.relativePath) == path and cached.replayCacheVersion == 2 then
                addLocal(state, path, cached.engine, cached.game, cached.map, cached.players, cached.gameTime, cached.winningAllyTeamIds)
            elseif WG.WrapperLoopback and WG.WrapperLoopback.ReadReplayInfo then
                state.waiting = path
                WG.WrapperLoopback.ReadReplayInfo(path)
                WG.Delay(function()
                    if scan == state and state.waiting == path then
                        state.waiting = nil
                        readNext(state)
                    end
                end, 1)
                return
            end
        end
        scan = nil
        if #localRows > 0 then
            localNote = "Saved replays matching this player name. Server identity is unknown."
        elseif #state.paths == 0 then
            localNote = "There are no saved replays in this installation yet."
        elseif not WG.WrapperLoopback then
            localNote = "No matching cached replays. Use the launcher to read saved replays."
        else
            localNote = "No matches for this player in the recent saved replays."
        end
        draw()
    end

    local function loadLocal(name)
        source, scan, localRows = "local", nil, {}
        name = Profile.PlayerName(name)
        if not name then
            localNote = "Enter a player name to search local replays."
            draw()
            return
        end
        local paths = {}
        for _, namePath in ipairs(VFS.DirList("demos", "*.sdfz", VFS.RAW_ONLY) or {}) do
            local path = Profile.ReplayPath(namePath)
            if path then paths[#paths + 1] = path end
        end
        table.sort(paths, function(a, b) return a > b end)
        localNote = "Checking saved replays..."
        scan = {paths = paths, index = 1, name = name}
        draw()
        readNext(scan)
    end

    local function refreshAccount()
        local account = getAccount()
        if (account and account.key) ~= (activeAccount and activeAccount.key) then
            activeAccount = account
            officialRows, barNote = {}, "Load your public matches by exact BAR username."
            lookup:SetText("")
            loadLocal(account and account.name)
        elseif account and (account.skill ~= activeAccount.skill or account.level ~= activeAccount.level) then
            activeAccount = account
            draw()
        end
    end

    local function loadOfficial()
        refreshAccount()
        local url = Profile.OfficialHistoryURL(activeAccount)
        local download = WG.DownloadHandler
        if not url or not download or not WG.WrapperLoopback or pending then return end
        requestSerial = requestSerial + 1
        local request = {
            account = activeAccount.key,
            username = activeAccount.name,
            path = ("cache/community-match-history-%d-%d.json"):format(os.time(), requestSerial),
        }
        source, pending, officialRows = "bar", request, {}
        barNote = "Loading public matches from BAR..."
        draw()

        local function settle(message, data)
            download.RemoveListener("DownloadFinished", request.finished)
            download.RemoveListener("DownloadFailed", request.failed)
            if pending == request then pending = nil end
            local current = getAccount()
            if not current or current.key ~= request.account or not isOpen then
                draw()
                return
            end
            officialRows = data or {}
            barNote = message
            draw()
        end
        request.finished = function(_, _, name, kind)
            if name ~= request.path or kind ~= "resource" then return end
            local payload = decodeFile(request.path)
            os.remove(request.path)
            local rows = Profile.OfficialEntries(payload, request.username)
            if not rows then
                settle("BAR returned a response that could not be read.")
            elseif #rows == 0 then
                settle("No recent public BAR matches matched this username.")
            else
                settle("Recent public matches from BAR Live Services. Dates in UTC.", rows)
            end
        end
        request.failed = function(_, _, _, name, kind)
            if name == request.path and kind == "resource" then
                settle("Could not load public BAR matches. Try again.")
            end
        end
        download.AddListener("DownloadFinished", request.finished)
        download.AddListener("DownloadFailed", request.failed)
        -- Use a fresh path since the launcher deliberately skips cached resources.
        os.remove(request.path)
        download.QueueDownload(request.path, "resource", 1, configuration.downloadRetryCount or 0, {
            url = url, destination = request.path, extract = false, hidden = true,
        })
    end

    localButton = action(controls, "Local replays", 0, nil, 0, 110, function()
        refreshAccount()
        if source == "bar" then source = "local"; draw(); return end
        loadLocal(activeAccount and activeAccount.name or lookup.text)
    end, "card")
    barButton = action(controls, "Load BAR history", 120, nil, 0, 146, loadOfficial, "card")
    barButton.tooltip = "For the active Official BAR account. Sends that username to BAR Live Services to look up public replays."
    local function searchLocal()
        loadLocal(lookup.text)
    end
    searchButton = action(content, "Search local", nil, 0, 0, 126, searchLocal, "primary")
    lookup.OnKeyPress = {function(_, key)
        if key == Spring.GetKeyCode("enter") or key == Spring.GetKeyCode("numpad_enter") then
            searchLocal()
        end
    end}
    content.OnResize = {function(_, width)
        if width < 280 or width == contentWidth then return end
        contentWidth = width
        layout(contentWidth)
        draw()
    end}

    view.OnParentPost = {function()
        if isOpen then return end
        isOpen = true
        tickGeneration = tickGeneration + 1
        local generation = tickGeneration
        if content.width and content.width >= 280 then contentWidth = content.width end
        layout(contentWidth)
        activeAccount = getAccount()
        if WG.ReplayHandler then WG.ReplayHandler.AddInfoListener(onReplay) end
        loadLocal(activeAccount and activeAccount.name or lookup.text)
        local function tick()
            if not isOpen or generation ~= tickGeneration then return end
            refreshAccount()
            WG.Delay(tick, 1)
        end
        WG.Delay(tick, 1)
    end}

    local function close()
        isOpen, scan, activeAccount = false, nil, nil
        officialRows, barNote = {}, "Load your public matches by exact BAR username."
        if WG.ReplayHandler then WG.ReplayHandler.RemoveInfoListener(onReplay) end
    end
    view.OnOrphan = {close}
    view.OnDispose = {close}
    return view
end
