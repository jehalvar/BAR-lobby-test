-- SPDX-License-Identifier: GPL-2.0-or-later
function GetInterfaceRoot()
    local external = {}
    local Theme = VFS.Include(LUA_DIRNAME .. 'widgets/chobby/utilities/community_theme.lua', nil, VFS.RAW_FIRST)
    local CreateDiscover = VFS.Include(LUA_DIRNAME .. 'widgets/chobby/components/home_dashboard.lua', nil, VFS.RAW_FIRST)
    local CreateProfile = VFS.Include(LUA_DIRNAME .. 'widgets/chobby/components/player_profile.lua', nil, VFS.RAW_FIRST)
    local colors = Theme.Colors
    local globalKeyListener, backgroundCloseListener
    local showTopBar = false
    local navMode = Configuration.panel_layout or 1
    local screenWidth, screenHeight = Spring.GetViewSizes()
    local activeSection, activeRoute
    local layout

    local displayFont = 'fonts/ChakraPetch-SemiBold.ttf'
    local dataFont = 'fonts/JetBrainsMono-Regular.ttf'
    local function shellFont(size, tint, face)
        return Configuration:GetFont(size, 'field_shell_' .. tint .. (face or ''), {color = colors[tint], font = face})
    end

    local function drawRect(tint, left, top, right, bottom)
        gl.Color(tint)
        gl.Rect(left, top, right, bottom)
    end

    -- Sample only the active transitions during Chili's normal draw pass. Navigation
    -- targets stay in place, and the same setting as the rest of the lobby stops motion.
    local function transitionValue(transition)
        if transition.started then
            local elapsed = Spring.DiffTimers(Spring.GetTimer(), transition.started)
            if Configuration.animate_lobby and elapsed < transition.seconds then
                local remaining = 1 - math.max(0, elapsed) / transition.seconds
                return transition.target + (transition.from - transition.target) * remaining^3
            end
            transition.started = nil
        end
        return transition.target
    end

    local function retarget(transition, target)
        if transition.target == target then return end
        transition.from = transitionValue(transition)
        transition.target = target
        transition.started = Configuration.animate_lobby and transition.from ~= nil and Spring.GetTimer() or nil
    end

    local function control(parent, name, style)
        local draw = type(style) == 'function' and style or style and Theme.Surface(style)
        return Control:New{
            parent = parent, name = name, x = 0, y = 0, width = 32, height = 32,
            padding = {0, 0, 0, 0}, drawcontrolv2 = draw and true or nil, DrawControl = draw,
        }
    end

    local function rootHolder(name, draw)
        return Control:New{
            parent = screen0, name = name, x = 0, y = 0, right = 0, bottom = 0,
            padding = {0, 0, 0, 0}, preserveChildrenOrder = true,
            drawcontrolv2 = draw and true or nil, DrawControl = draw,
        }
    end

    local ingameInterfaceHolder = rootHolder('ingameInterfaceHolder')
    ingameInterfaceHolder:Hide()
    local drawCanvas = Theme.Surface('shell')
    local lobbyInterfaceHolder = rootHolder('lobbyInterfaceHolder', function(obj)
        if not showTopBar then return drawCanvas(obj) end
        gl.Texture(false)
        gl.Color(colors.canvas[1], colors.canvas[2], colors.canvas[3], 0.96)
        gl.Rect(0, 0, obj.width, obj.height)
        gl.Color(1, 1, 1, 1)
    end)

    -- The in-game overlay and skybox boundaries retain Chobby's usual behaviour.
    local backgroundHolder = Background(nil, nil, nil, 'menuBackgroundBrightness')
    local ingameBackgroundHolder = Background(LUA_DIRNAME .. 'images/top-background.png', {0, 0, 0, 0.5}, nil, 'gameOverlayOpacity')
    ingameBackgroundHolder:Disable()

    local topBar = control(lobbyInterfaceHolder, 'holder_topBar', 'panel')
    topBar:Hide()
    local drawHeaderSurface = Theme.Surface('panel')
    local header = control(lobbyInterfaceHolder, 'fieldGuideHeader', function(obj)
        drawHeaderSurface(obj)
        local y = obj.height - 2
        drawRect(colors.accent, 0, y, 56, y + 2)
        gl.Color(colors.accent[1], colors.accent[2], colors.accent[3], 0.24)
        gl.Rect(56, y, 148, y + 2)
        gl.Color(1, 1, 1, 1)
    end)
    local statusWindow = control(header, 'holder_status')
    statusWindow:AddChild(WG.UserStatusPanel.GetControl())
    local subnav = control(lobbyInterfaceHolder, 'fieldGuideSubnavigation')
    local statusAndInvites = control(lobbyInterfaceHolder, 'holder_statusAndInvites')
    local statusAndInvitesPanel = GetControlPanelHandler(statusAndInvites)
    local content = control(lobbyInterfaceHolder, 'mainContent_window')
    local footer = control(lobbyInterfaceHolder, 'fieldGuideFooter', 'panel')
    local cachingLabel = Label:New{
        parent = footer, x = 16, y = 5, width = '50%', height = 23, name = 'cachingLabel',
        caption = 'Caching...', align = 'left', objectOverrideFont = shellFont(1, 'muted'),
    }
    local build = 'Development build'
    for _, name in ipairs(VFS.GetLoadedArchives()) do
        local packaged = name:match('BAR%-lobby%-test%s+([%da-fA-F]+)')
        if packaged then build = 'Build ' .. packaged; break end
    end
    Label:New{
        parent = footer, x = '42%', y = 5, right = 16, height = 23,
        caption = build .. '  /  Engine ' .. Configuration:GetTruncatedEngineVersion(),
        align = 'right', objectOverrideFont = shellFont(1, 'muted', dataFont),
    }

    local function button(parent, caption, callback, size, mode)
        return Button:New{
            parent = parent, x = 0, y = 0, width = 64, height = 34,
            caption = caption, padding = {0, 0, 0, 0}, drawcontrolv2 = true,
            DrawControl = Theme.Button(mode or 'secondary'), objectOverrideFont = shellFont(size or 2, 'ink'),
            OnClick = {callback},
        }
    end

    local function askToExit()
        ConfirmationPopup(function()
            Configuration:SetConfigValue('rejoinBattleID', nil)
            Spring.Quit()
        end, i18n('exit_lobby_confirm'), nil, 315, 200)
        return true
    end

    local exitButton = button(footer, i18n('exit'), askToExit, 1)
    local brand = button(header, 'BAR COMMUNITY', function() external.OpenFieldGuide() end, 3)
    local brandFont = shellFont(3, 'ink', displayFont)
    brand.DrawControl = function(obj)
        gl.Texture(false)
        local y = math.floor((obj.height - 16) / 2)
        drawRect(colors.accent, 0, y, 15, y + 2)
        drawRect(colors.accent, 0, y + 2, 2, y + 16)
        drawRect(colors.accent, 5, y + 9, 15, y + 11)
        drawRect(colors.accent, 5, y + 11, 7, y + 16)
        gl.Color(1, 1, 1, 1)
        brandFont:DrawInBox(obj.caption, 25, 0, obj.width - 25, obj.height, 'left', 'center')
    end
    brand.tooltip = 'Find a battle'

    local discover = CreateDiscover(Theme, function()
        local browser = WG.MultiServerBrowser
        if browser and browser.CreateView then return browser.CreateView() end
    end)
    local profile = CreateProfile(Theme)
    local chatWindows = ChatWindows()
    chatWindows:ReattachTabHolder()
    local battleList, joinBattle = WG.BattleListWindowHolder.GetControl()

    local playTabs = {{name = 'multiplayer', caption = 'Current server', control = battleList}}
    for _, entry in ipairs(Configuration.gameConfig.singleplayerConfig) do
        if not entry.devOnly or Configuration.devMode then playTabs[#playTabs+1] = entry end
    end
    playTabs[#playTabs+1] = {name = 'replays', control = WG.ReplayHandler.GetControl()}

    local socialTabs = {
        {name = 'chat', control = chatWindows.window},
        {name = 'friends', control = WG.FriendWindow.GetControl()},
        {name = 'parties', control = WG.PartyWindow.GetControl()},
    }
    local toolsTabs = {
        {name = 'settings', control = WG.SettingsWindow.GetControl()},
        {name = 'downloads', control = WG.DownloadWindow.GetControl()},
        {name = 'plugins', control = WG.PluginsWindow.GetControl()},
    }
    if not Configuration.gameConfig.disableCommunityWindow then
        toolsTabs[#toolsTabs+1] = {name = 'welcome', caption = 'News', control = WG.CommunityWindow.GetControl()}
    end
    for _, entry in ipairs(Configuration.gameConfig.helpSubmenuConfig) do toolsTabs[#toolsTabs+1] = entry end

    local sections = {
        {name = 'discover', caption = 'Discover'},
        {name = 'play', caption = 'Play'},
        {name = 'social', caption = 'Social'},
        {name = 'profile', caption = 'Profile'},
        {name = 'tools', caption = 'Tools'},
    }
    local routeGroups, handlers, tabsBySection, navButtons = {}, {}, {}, {}
    local activity, activityPriority = {}, {}
    local navLight = shellFont(2, 'accentHi', displayFont)
    local navInk = shellFont(2, 'ink', displayFont)
    local navMuted = shellFont(2, 'muted', displayFont)
    local navIndicator = {seconds = 0.19}
    local mainNav = control(header, 'fieldGuideNavigation', function(obj)
        local index = transitionValue(navIndicator)
        if index == nil then return end
        local slot = obj.width / #sections
        local left = math.floor(index * slot) + 10
        local right = left + math.max(0, math.floor(slot) - 26)
        local y = obj.height - 4
        gl.Texture(false)
        gl.Color(colors.accent[1], colors.accent[2], colors.accent[3], 0.15)
        gl.Rect(left - 2, y - 2, right + 2, y + 4)
        drawRect(colors.accent, left, y, right, y + 2)
        gl.Color(1, 1, 1, 1)
    end)

    local function drawNavButton(obj)
        local state = obj.state or {}
        local glow = obj.navActive and 0.15 or transitionValue(obj.navHover) * 0.10
        gl.Texture(false)
        if state.pressed then glow = 0.23 end
        if glow > 0 then
            gl.Color(colors.accent[1], colors.accent[2], colors.accent[3], glow)
            gl.Rect(0, 0, obj.width, obj.height)
        end
        if state.focused then
            local focus = colors.warning
            drawRect(focus, 0, 0, obj.width, 1)
            drawRect(focus, 0, obj.height - 1, obj.width, obj.height)
            drawRect(focus, 0, 0, 1, obj.height)
            drawRect(focus, obj.width - 1, 0, obj.width, obj.height)
        end
        gl.Color(1, 1, 1, 1)
        local font = obj.navActive and navLight or (state.hovered and navInk or navMuted)
        font:DrawInBox(obj.caption:upper(), 4, 0, obj.width - 8, obj.height, 'center', 'center')
    end

    local function refreshNav()
        for i, section in ipairs(sections) do
            local item = navButtons[i]
            local isActive = activeSection == section.name
            local count, priority = 0, 0
            for _, route in ipairs(tabsBySection[section.name] or {}) do
                count = count + (activity[route.name] or 0)
                priority = math.max(priority, activityPriority[route.name] or 0)
            end
            item.navActive = isActive
            if isActive then retarget(navIndicator, i - 1) end
            item:SetCaption(count > 0 and section.caption .. ' (' .. math.min(99, count) .. ')' or section.caption)
            item.tooltip = priority > 1 and 'New activity in ' .. section.caption or nil
            item:Invalidate()
        end
    end

    local strips = {}
    local function selectSection(section, route)
        activeSection, activeRoute = section, route
        for key, strip in pairs(strips) do strip:SetVisibility(key == section) end
        refreshNav()
        layout()
    end
    local function showPage(page, section, route)
        if content:GetChildByName(page.name) then
            if not page.visible then page:Show() end
            if not content.visible then content:Show() end
            return
        end
        selectSection(section, route)
        content:ClearChildren()
        content:AddChild(page)
        content:Show()
    end

    local function addGroup(section, tabs)
        tabsBySection[section] = tabs
        for _, entry in ipairs(tabs) do routeGroups[entry.name] = section end
        local strip = control(subnav, 'fieldGuide_' .. section)
        strips[section] = strip
        strip:Hide()
        handlers[section] = GetTabPanelHandler('fieldGuide_' .. section, {
            buttonWindow = strip, displayPanel = content, initialTabs = tabs,
            fontSizeScale = 1, navigationTheme = Theme, keepOpen = true,
            analyticsName = 'lobby:panel',
            onShowTab = function(route) selectSection(section, route) end,
        })
    end
    addGroup('play', playTabs)
    addGroup('social', socialTabs)
    addGroup('tools', toolsTabs)

    local function openRoute(route, checkEntry)
        local group = routeGroups[route]
        local handler = group and handlers[group]
        if not handler then return end
        if checkEntry then
            handler.ActivateTabByName(route)
        else
            handler.OpenTabByName(route)
        end
    end

    local function openSection(section)
        if section == 'discover' then
            showPage(discover, 'discover')
        elseif section == 'profile' then
            showPage(profile, 'profile', 'profile')
        else
            local first = tabsBySection[section] and tabsBySection[section][1]
            if activeSection == section and routeGroups[activeRoute] == section then
                openRoute(activeRoute)
            elseif first then
                openRoute(first.name)
            end
        end
    end

    for i, section in ipairs(sections) do
        local name = section.name
        navButtons[i] = Button:New{
            parent = mainNav, x = 0, y = 0, width = 64, height = 34, caption = section.caption,
            padding = {0, 0, 0, 0}, drawcontrolv2 = true, DrawControl = drawNavButton,
            objectOverrideFont = navMuted, navHover = {target = 0, seconds = 0.14},
            OnClick = {function() openSection(name) end},
            OnMouseOver = {function(obj) retarget(obj.navHover, 1) end},
            OnMouseOut = {function(obj) retarget(obj.navHover, 0) end},
        }
    end

    local battleStatusHolder = Control:New{name = 'battleTabHolder', padding = {0, 0, 0, 0}}
    local battleStatusHandler = GetTabPanelHandler('myBattlePanel', {
        buttonWindow = battleStatusHolder, displayPanel = content, initialTabs = {}, fontSizeScale = 2,
        tabControlOverride = {myBattle = WG.BattleStatusPanel.GetControl},
        analyticsName = 'lobby:battle',
        onShowTab = function(route) selectSection('play', route) end,
    })

    -- Widgets use this handle for social badges, chat focus and utility navigation.
    local utilities = {}
    local utilityOrder = {'welcome', 'chat', 'friends', 'parties', 'settings', 'downloads', 'plugins'}
    function utilities.SetActivity(name, count, priority)
        local group = routeGroups[name]
        if group ~= 'social' and group ~= 'tools' then return end
        activity[name] = math.max(0, tonumber(count) or 0)
        activityPriority[name] = activity[name] > 0 and (priority or 1) or 0
        handlers[group].SetActivity(name, count, priority)
        refreshNav()
    end
    function utilities.IsTabSelected(name)
        local group = routeGroups[name]
        return group and handlers[group].IsTabSelected(name)
    end
    function utilities.GetManagedControlByName(name)
        for _, group in ipairs({'social', 'tools'}) do
            local managed = handlers[group].GetManagedControlByName(name)
            if managed then
                for _, entry in ipairs(tabsBySection[group]) do
                    if entry.control and entry.control.name == name then
                        return managed, utilities.GetTabByName(entry.name)
                    end
                end
            end
        end
        return false
    end
    function utilities.GetTabByName(name)
        for i, route in ipairs(utilityOrder) do
            if route == name and routeGroups[route] then return i end
        end
    end
    utilities.OpenTabByName = openRoute
    function utilities.OpenTab(index) openRoute(utilityOrder[index]) end

    -- One content canvas at every width. Narrow windows put navigation on its own row.
    layout = function()
        local inset = screenWidth >= 1000 and 24 or 12
        local headerWidth = math.max(0, screenWidth - 2*inset)
        local wide = navMode ~= 2 and screenWidth >= (navMode == 3 and 1000 or 1080)
        local top = showTopBar and 44 or 0
        local headerHeight = wide and 80 or 117
        local pageTop = top + headerHeight
        local footerHeight = 34
        topBar:SetPos(0, 0, screenWidth, 44)
        header:SetPos(0, top, screenWidth, headerHeight)
        brand:SetPos(inset, 12, 208, 38)
        statusWindow:SetPos(screenWidth - inset - 350, 4, 350, 73)

        local navWidth = wide and math.min(720, screenWidth - 606) or headerWidth
        mainNav:SetPos(wide and 222 or inset, wide and 21 or 75, navWidth, 39)
        local step = navWidth / #sections
        for i, nav in ipairs(navButtons) do
            nav:SetPos(math.floor((i - 1)*step), 0, math.floor(step) - 6, 35)
        end

        local showSubnav = strips[activeSection] ~= nil
        local subHeight = showSubnav and 42 or 0
        subnav:SetVisibility(showSubnav)
        subnav:SetPos(inset, pageTop + 6, headerWidth, subHeight)
        for _, strip in pairs(strips) do
            strip:SetPos(0, 0, math.min(headerWidth, 850), 34)
        end
        pageTop = pageTop + subHeight + 8

        local inviteCount = statusAndInvitesPanel.GetControlCount()
        if inviteCount > 0 then
            local inviteHeight = inviteCount <= 2 and 79 or (math.ceil(inviteCount / 2) * 41 - 3)
            statusAndInvites:SetPos(inset, pageTop, headerWidth, inviteHeight)
            statusAndInvites:Show()
            pageTop = pageTop + inviteHeight + 8
        else
            statusAndInvites:Hide()
        end
        content:SetPos(inset, pageTop, headerWidth, math.max(1, screenHeight - pageTop - footerHeight - 8))
        footer:SetPos(0, screenHeight - footerHeight, screenWidth, footerHeight)
        exitButton:SetPos(inset, 3, 60, 28)
        cachingLabel:SetPos(inset + 74, 5)
    end
    statusAndInvitesPanel.SetUpdateFunction(layout)

    local function setMainVisible(visible)
        if lobbyInterfaceHolder.visible == visible then return end
        WG.SetGameInputBlock(visible)
        screen0:FocusControl()
        backgroundHolder:SetEnabled(visible and not showTopBar)
        ingameBackgroundHolder:SetEnabled(visible and showTopBar)
        lobbyInterfaceHolder:SetVisibility(visible)
        ingameInterfaceHolder:SetVisibility(not visible)
        if visible then lobbyInterfaceHolder:BringToFront() else ingameInterfaceHolder:BringToFront() end
        if WG.IngameInterface then WG.IngameInterface.SetLobbyOverlayActive(visible) end
    end
    local switchToMenu = Button:New{
        parent = ingameInterfaceHolder, name = 'switchToMenuButton',
        y = 2, right = 3, width = 108, height = 38,
        caption = 'Menu', objectOverrideFont = shellFont(2, 'ink'),
        OnClick = {function() setMainVisible(true) end},
    }
    Button:New{
        parent = topBar, name = 'switchToGameButton', y = 2, right = 3, width = 165, height = 38,
        caption = 'Return to Battle', objectOverrideFont = shellFont(2, 'ink'),
        OnClick = {function() setMainVisible(false) end},
    }
    Button:New{
        parent = topBar, name = 'leaveGameButton', y = 2, right = 171, width = 162, height = 38,
        caption = 'Leave Battle', objectOverrideFont = shellFont(2, 'ink'),
        OnClick = {function()
            ConfirmationPopup(function() Spring.Reload('') end, 'Are you sure you want to leave the battle?', nil, 315, 200)
        end},
    }

    function external.OpenFieldGuide() openSection('discover') end
    external.OpenHome = external.OpenFieldGuide
    function external.OpenProfile() openSection('profile') end
    function external.OpenMultiplayerTabByName(name)
        -- The login listener reopens "multiplayer" after authentication. Keep the
        -- user in the browser in that case, including during server handoff.
        if activeSection ~= 'discover' and activeSection ~= 'profile' then openRoute(name or 'multiplayer') end
    end
    function external.OpenSingleplayerTabByName(name) openRoute(name or 'skirmish', true) end
    function external.GetSingleplayerSubmenu() return handlers.play end
    external.GetMultiplayerSubmenu = external.GetSingleplayerSubmenu
    function external.OpenRightPanelTab(name) openRoute(name) end
    function external.OpenPrivateChat(userName)
        chatWindows:GetPrivateChatConsole(userName, true)
        openRoute('chat')
    end
    function external.GetChatWindow() return chatWindows end
    function external.GetRightPanelHandler() return utilities end
    function external.GetMainWindowHandler() return handlers.play end
    function external.GetBattleStatusWindowHandler() return battleStatusHandler end
    function external.GetStatusAndInvitesPanel() return statusAndInvitesPanel end
    function external.GetLobbyInterfaceHolder() return lobbyInterfaceHolder end
    function external.GetIngameInterfaceHolder() return ingameInterfaceHolder end
    function external.GetContentPlace() return content end
    function external.GetStatusWindow() return statusWindow end
    function external.GetBackgroundHolder() return backgroundHolder end
    function external.GetCachingLabel() return cachingLabel end
    function external.GetCachingImage() return nil end
    function external.GetDoublePanelMode() return false end
    function external.SetWideContentPlace() end

    function external.ViewResize(width, height)
        screenWidth, screenHeight = width, height
        layout()
    end
    function external.SetPanelDisplayMode(automatic, twoRows)
        navMode = automatic and 1 or (twoRows and 2 or 3)
        layout()
    end
    function external.SetIngame(ingame)
        showTopBar = ingame
        topBar:SetVisibility(ingame)
        setMainVisible(not ingame)
        lobbyInterfaceHolder:Invalidate()
        layout()
    end
    external.SetMainInterfaceVisible = setMainVisible
    function external.SetLobbyButtonEnabled(enabled) switchToMenu:SetVisibility(enabled) end
    function external.UpdateStatusAndInvitesHolderPosition() layout() end
    function external.SetBattleTabHolderVisible(visible, rank)
        local attached = statusAndInvitesPanel.GetChildByName(battleStatusHolder.name)
        if visible and not attached then
            statusAndInvitesPanel.AddControl(battleStatusHolder, rank or 0)
        elseif not visible and attached then
            statusAndInvitesPanel.RemoveControl(battleStatusHolder.name)
            if activeRoute == 'myBattle' then external.OpenFieldGuide() end
        end
    end
    function external.CleanMultiplayerState() WG.BattleRoomWindow.LeaveBattle(true) end
    function external.TryToJoinBattle(id)
        local battle = id and lobby:GetBattle(id)
        if battle and (Configuration.displayBadEngines2 or Configuration:IsValidEngineVersion(battle.engineVersion)) then
            return joinBattle(battle)
        end
    end
    function external.ResetForServer() chatWindows:ResetForServer() end
    function external.SetGlobalKeyListener(listener) globalKeyListener = listener end
    function external.SetBackgroundCloseListener(listener) backgroundCloseListener = listener end
    function external.KeyPressed(key, mods, isRepeat, label, unicode)
        if not lobbyInterfaceHolder.visible then return false end
        if globalKeyListener then return globalKeyListener(key, mods, isRepeat, label, unicode) end
        if showTopBar and not isRepeat and key == Spring.GetKeyCode('f11') then
            setMainVisible(false)
            return true
        end
        if activeRoute == 'chat' and key == Spring.GetKeyCode('tab') and mods and mods.ctrl then
            chatWindows:CycleTab(mods.shift and -1 or 1)
            return true
        end
        if not isRepeat and key == Spring.GetKeyCode('esc') then
            if showTopBar then
                setMainVisible(false)
            elseif backgroundCloseListener and backgroundCloseListener() then
                return true
            elseif activeSection ~= 'discover' then
                external.OpenFieldGuide()
            else
                askToExit()
            end
            return true
        end
        return false
    end

    Configuration:AddListener('OnConfigurationChange', function(_, key, value)
        if key == 'panel_layout' then
            navMode = value
            layout()
        elseif key == 'gameConfigName' or key == 'campaignConfigName' then
            WG.BattleRoomWindow.LeaveBattle(false, true)
        end
    end)

    function WG.CheckTotalHideInterface()
        if #(screen0.children or {}) > 3 or not ingameInterfaceHolder.visible then return false end
        return #(ingameInterfaceHolder.children or {}) == 0
    end

    external.OpenFieldGuide()
    return external
end

return GetInterfaceRoot
