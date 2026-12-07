-- SPDX-License-Identifier: GPL-2.0-or-later
local Profile = VFS.Include(LUA_DIRNAME .. "widgets/chobby/components/player_profile_model.lua", nil, VFS.RAW_FIRST)
local json = VFS.Include("libs/json.lua", nil, VFS.RAW_FIRST)

local LOCAL_SCAN_LIMIT = 48
local MAX_FILE_BYTES = 512 * 1024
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
    local function font(size, tint)
        return configuration:GetFont(size, "field_guide_profile_" .. (tint or "ink"), {
            color = colors[tint or "ink"],
            font = size >= 18 and "fonts/Poppins-Medium.otf" or "fonts/Poppins-Regular.otf",
        }, true)
    end
    local function label(parent, caption, x, y, right, height, size, tint)
        return Chili.TextBox:New{parent = parent, text = caption, x = x, y = y, right = right, height = height,
            autoHeight = false, objectOverrideFont = font(size, tint), HitTest = function() return false end}
    end
    local function panel(parent, style, x, y, right, height)
        return Chili.Panel:New{parent = parent, x = x, y = y, right = right, height = height, noFont = true,
            padding = {0, 0, 0, 0}, drawcontrolv2 = true, DrawControl = theme.Surface(style)}
    end
    local function action(parent, caption, x, right, y, width, callback, style)
        return Chili.Button:New{parent = parent, x = x, right = right, y = y, width = width, height = 37,
            caption = caption, objectOverrideFont = font(12), drawcontrolv2 = true,
            DrawControl = theme.Button(style), OnClick = {callback}}
    end

    local view = Chili.Control:New{name = "communityPlayerProfile", x = 0, y = 0, right = 0, bottom = 0, noFont = true}
    local scroll = Chili.ScrollPanel:New{parent = view, x = 0, y = 0, right = 0, bottom = 0,
        padding = {0, 0, 0, 0}, horizontalScrollbar = false}
    local content = Chili.Control:New{parent = scroll, x = 14, y = 12, right = 14, height = 420, noFont = true,
        padding = {0, 0, 0, 0}}
    label(content, "Profile", 0, 5, 0, 49, 34)
    local profileCard = panel(content, "panel", 0, 61, 0, 110)
    local username = label(profileCard, "", 14, 8, 14, 29, 21)
    local endpoint = label(profileCard, "", 14, 39, 14, 23, 12, "muted")
    local stats = label(profileCard, "", 14, 70, 14, 28, 14)

    label(content, "Match history", 0, 190, 0, 31, 22)
    local controls = Chili.Control:New{parent = content, x = 0, y = 232, right = 0, height = 37, noFont = true}
    local lookup = Chili.EditBox:New{parent = content, x = 0, y = 278, right = 120, height = 34,
        text = "", hint = "Player name in a saved replay", objectOverrideFont = font(13),
        objectOverrideHintFont = font(13, "muted"), padding = {8, 4, 8, 4}}
    local instruction = label(content, "", 0, 325, 0, 54, 13, "muted")
    local history = Chili.Control:New{parent = content, x = 0, y = 389, right = 0, height = 40, noFont = true}

    local isOpen, activeAccount, scan, pending
    local tickGeneration = 0
    local source = "local"
    local localRows, officialRows = {}, {}
    local localNote, barNote = "", "Load your public matches by exact BAR username."
    local localButton, barButton, searchButton

    local function draw()
        if not isOpen then return end
        local signedIn = activeAccount ~= nil
        username:SetText(signedIn and activeAccount.name or "Signed out")
        endpoint:SetText(signedIn and ("Active account  /  " .. activeAccount.host .. ":" .. activeAccount.port)
            or "Sign in to a server to see your account details.")
        local level = activeAccount and activeAccount.level
        local skill = activeAccount and activeAccount.skill
        stats:SetText(signedIn and (
            "Rank level  " .. (level or "Unavailable") .. "     OpenSkill  " ..
            (skill and ("%.1f"):format(skill) or "Unavailable")
        ) or "You can look up a player name in local replays while signed out.")
        lookup:SetVisibility(not signedIn and source == "local")
        searchButton:SetVisibility(not signedIn and source == "local")

        localButton.communitySelected = source == "local"
        localButton:Invalidate()
        local canLoadBar = Profile.OfficialHistoryURL(activeAccount) and WG.DownloadHandler and WG.WrapperLoopback
        barButton.communitySelected = source == "bar"
        barButton:Invalidate()
        barButton:SetEnabled(canLoadBar ~= nil and pending == nil)
        local top = signedIn and 286 or 325
        local rows = source == "local" and localRows or officialRows
        local note = source == "local" and localNote or barNote
        local summary = note
        if #rows > 0 then
            local wins, losses = 0, 0
            for _, row in ipairs(rows) do
                if row.result == "Win" then wins = wins + 1 end
                if row.result == "Loss" then losses = losses + 1 end
            end
            summary = summary .. ("\n%d shown   /   %d wins   /   %d losses"):format(#rows, wins, losses)
        end
        instruction:SetText(summary)
        instruction:SetPos(nil, top, nil, nil)
        history:ClearChildren()
        history:SetPos(nil, top + 64, nil, math.max(1, #rows * 66))
        for i, row in ipairs(rows) do
            local card = panel(history, "card", 0, (i - 1) * 66, 0, 59)
            local onlineDetails = row.url and WG.BrowserHandler and WG.BrowserHandler.OpenUrl
            local localReplay = row.replayPath and row.engine and row.game ~= "" and WG.SteamCoopHandler
            local canView = onlineDetails or localReplay
            local right = canView and 174 or 82
            label(card, row.map, 12, 8, right, 25, 16)
            label(card, row.date .. "   /   " .. row.duration .. "   /   " .. row.players .. " players",
                12, 34, right, 20, 11, "muted")
            Chili.TextBox:New{parent = card, text = row.result, right = canView and 96 or 10, y = 16, width = 64,
                height = 24, autoHeight = false, objectOverrideFont = font(13, row.result == "Win" and "accent" or "muted")}
            if canView then
                action(card, onlineDetails and "Details" or "Watch", nil, 10, 10, 74, function()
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
        content:SetPos(nil, nil, nil, top + 77 + #rows * 66)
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
            localNote = "Saved replays matching this player name. Server identity is unknown. Dates in UTC."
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
    searchButton = action(content, "Search local", nil, 0, 277, 110, function()
        loadLocal(lookup.text)
    end, "primary")

    view.OnParentPost = {function()
        if isOpen then return end
        isOpen = true
        tickGeneration = tickGeneration + 1
        local generation = tickGeneration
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
