-- SPDX-License-Identifier: GPL-2.0-or-later
-- The browser owns its session state. The Discover page owns the browser control.
return function(theme, createView)
    local Chili = WG.Chili
    local host = Chili.Control:New{
        name = 'fieldGuideDiscover', x = 0, y = 0, right = 0, bottom = 0,
        padding = {0, 0, 0, 0},
    }
    local browser, waiting, scheduled
    local retries = 0
    local function mount()
        if browser or host.disposed or not host.parent then return end
        browser = createView()
        if browser then
            if waiting then waiting:Dispose(); waiting = nil end
            host:AddChild(browser)
            return
        end
        if not waiting then
            waiting = Chili.Button:New{
                parent = host, x = 24, y = 22, width = 250, height = 40,
                caption = 'Load the room browser', drawcontrolv2 = true, DrawControl = theme.Button('primary'),
                objectOverrideFont = WG.Chobby.Configuration:GetFont(2),
                OnClick = {function() retries = 0; mount() end},
            }
        end
        if not scheduled and retries < 20 and WG.Delay then
            retries = retries + 1
            scheduled = true
            WG.Delay(function()
                scheduled = false
                mount()
            end, 0.1)
        end
    end
    host.OnParentPost = {mount}
    return host
end
