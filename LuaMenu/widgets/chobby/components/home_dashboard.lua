-- SPDX-License-Identifier: GPL-2.0-or-later
-- A native Chili landing page. Actions delegate to the existing lobby routes.
return function(theme, actions)
    local Chili, colors = WG.Chili, theme.Colors
    local function font(size, tint)
        return WG.Chobby.Configuration:GetFont(size, 'home_' .. (tint or 'ink'), {color = colors[tint or 'ink']})
    end
    local function text(parent, value, x, y, right, height, size, tint)
        return Chili.TextBox:New{parent = parent, text = value, x = x, y = y, right = right,
            height = height, autoHeight = false, objectOverrideFont = font(size or 1, tint),
            HitTest = function() return false end}
    end
    local window = Chili.Control:New{name = 'communityHome', x = 0, y = 0, right = 0, bottom = 0,
        padding = {0, 0, 0, 0}}
    local scroll = Chili.ScrollPanel:New{parent = window, x = 0, y = 0, right = 0, bottom = 0,
        padding = {0, 0, 0, 0}, horizontalScrollbar = false, borderThickness = 0}
    local content = Chili.Control:New{parent = scroll, x = 0, y = 0, width = '100%', height = 700,
        padding = {0, 0, 0, 0}}
    local hero = Chili.Panel:New{parent = content, x = 16, y = 16, right = 16, height = 272,
        padding = {0, 0, 0, 0}, drawcontrolv2 = true, DrawControl = theme.Surface('banner')}
    text(hero, 'HOME', 24, 23, 24, 24, 1, 'mint')
    text(hero, 'Play Beyond All Reason', 24, 59, 24, 83, 7)
    text(hero, 'Find a multiplayer room or start a singleplayer game.', 24, 149, 24, 50, 2, 'muted')
    local findGame = Chili.Button:New{parent = hero, x = 24, y = 216, width = 250, height = 40,
        caption = 'Browse all servers', objectOverrideFont = font(2),
        drawcontrolv2 = true, DrawControl = theme.Button('primary'),
        tooltip = 'Explore rooms across independent BAR servers.', OnClick = {actions.browse}}
    local currentServer = Chili.Button:New{parent = hero, x = 286, y = 216, width = 210, height = 40,
        caption = 'Current server', objectOverrideFont = font(2),
        drawcontrolv2 = true, DrawControl = theme.Button('secondary'),
        tooltip = 'Open the regular multiplayer room browser.',
        OnClick = {function() actions.openMain('multiplayer') end}}
    text(content, 'SINGLEPLAYER & REPLAYS', 20, 310, 20, 24, 1, 'accent')
    local entries = {
        {name = 'skirmish', title = 'Skirmish', description = 'Set up an AI battle and try your next strategy.'},
        {name = 'scenarios', title = 'Scenarios', description = 'Take on curated missions and challenges.'},
        {name = 'replays', title = 'Replays', description = 'Review a match or watch a new approach.'},
        {name = actions.helpRoute or 'help', title = 'Learn the game', description = 'Explore controls, guides and the basics.'},
    }
    local cards = {}
    for _, entry in ipairs(entries) do
        if actions.routes[entry.name] then
            local route = entry.name
            local card = Chili.Button:New{parent = content, x = 16, y = 390, width = 300, height = 108,
                caption = '', drawcontrolv2 = true, DrawControl = theme.Button('card'),
                padding = {0, 0, 0, 0}, OnClick = {function() actions.openMain(route) end}}
            text(card, entry.title, 18, 17, 18, 30, 3)
            text(card, entry.description, 18, 55, 18, 44, 1, 'muted')
            cards[#cards + 1] = card
        end
    end
    local function layout(_, width)
        width = tonumber(width) or tonumber(window.width) or 600
        local inner = math.max(260, width - 32)
        hero:SetPos(16, 16, inner, 272)
        local firstWidth = math.floor((inner - 60) * 0.53)
        findGame:SetPos(24, 216, firstWidth, 40)
        currentServer:SetPos(36 + firstWidth, 216, inner - 60 - firstWidth, 40)
        local columns = inner >= 660 and 2 or 1
        local cardWidth = (inner - (columns - 1) * 12) / columns
        for i, card in ipairs(cards) do
            card:SetPos(16 + ((i - 1) % columns) * (cardWidth + 12), 348 + math.floor((i - 1) / columns) * 120, cardWidth, 108)
        end
        content:SetPos(nil, nil, nil, 364 + math.ceil(#cards / columns) * 120)
    end
    window.OnResize = {layout}
    window.OnParent = {function() layout() end}
    layout()
    return window
end
