-- Exercise the production shell without an engine or network session.
local checks = 0
local function check(condition, message)
    assert(condition, message)
    checks = checks + 1
end

local node = {}
local function emit(control, event)
    for _, action in ipairs(control[event] or {}) do action(control) end
end
function node:New(props)
    local parent = props.parent
    props.children, props._relativeBounds, props.visible, props.parent = {}, {}, true, nil
    props.font = props.objectOverrideFont or {size = 12}
    local child = setmetatable(props, {__index = self})
    if parent then parent:AddChild(child) end
    return child
end
function node:AddChild(child)
    if child.parent then child.parent:RemoveChild(child) end
    -- Chili sets parent between the two parent events.
    emit(child, 'OnParent')
    child.parent, child.visible = self, true
    emit(child, 'OnParentPost')
    self.children[#self.children+1] = child
end
function node:RemoveChild(child)
    for i, current in ipairs(self.children) do
        if child == current then table.remove(self.children, i); break end
    end
    child.parent = nil
    emit(child, 'OnOrphan')
end
function node:ClearChildren()
    while self.children[1] do self:RemoveChild(self.children[1]) end
end
function node:GetChildByName(name)
    for _, child in ipairs(self.children) do if child.name == name then return child end end
end
function node:IsEmpty() return #self.children == 0 end
function node:Dispose() if self.parent then self.parent:RemoveChild(self) end end
function node:SetCaption(caption) self.caption = caption end
function node:SetVisibility(visible) self.visible = visible end
function node:Show() self.visible = true end
function node:Hide() self.visible = false end
function node:SetPos(x, y, w, h)
    self.x, self.y, self.width, self.height = x or self.x, y or self.y, w or self.width, h or self.height
end
node.SetPosRelative = node.SetPos
function node:BringToFront() end
function node:FocusControl() end
function node:Invalidate() end

local pending, attempts, gateCalls, block, privateChat = {}, 0, 0, nil, nil
local now, rectangles, alpha = 0, {}, 1
LUA_DIRNAME = 'LuaMenu/'
Control, Label, Button = node, node, node
screen0 = node:New{}
Spring = {
    GetViewSizes = function() return 1440, 900 end,
    GetKeyCode = function(key) return key end,
    GetTimer = function() return now end,
    DiffTimers = function(later, earlier) return later - earlier end,
}
gl = {
    Texture = function() end,
    Color = function(r, _, _, a) alpha = type(r) == 'table' and r[4] or a end,
    Rect = function(left, top, right, bottom) rectangles[#rectangles+1] = {left, top, right, bottom, alpha} end,
}
function i18n(key) return key end
local function draw() end
local tint = {1, 1, 1, 1}
local theme = {
    Colors = {ink = tint, muted = tint, canvas = tint, accent = tint, accentHi = tint, warning = tint},
    Button = function() return draw end, Surface = function() return draw end,
}
VFS = {
    GetLoadedArchives = function() return {} end,
    Include = function(path)
        if path:match('community_theme%.lua$') then return theme end
        if path:match('player_profile%.lua$') then return function() return node:New{name = 'profile'} end end
        return dofile(path)
    end,
}
local function page(name) return {GetControl = function() return node:New{name = name} end} end
Configuration = {
    gameConfig = {
        singleplayerConfig = {{name = 'skirmish', control = node:New{name = 'skirmish'},
            entryCheck = function(open, ...) gateCalls = gateCalls + 1; return open(...) end}},
        helpSubmenuConfig = {{name = 'links', control = node:New{name = 'links'}}},
    },
    GetFont = function() return {size = 12, DrawInBox = draw} end,
    GetTruncatedEngineVersion = function() return 'test' end,
    AddListener = function() end,
    animate_lobby = true,
}
WG = {
    Chili = {Control = node, Button = node}, Chobby = {Configuration = Configuration},
    BattleListWindowHolder = page('battleList'), BattleStatusPanel = page('battleStatus'),
    UserStatusPanel = page('account'), FriendWindow = page('friends'), PartyWindow = page('parties'),
    SettingsWindow = page('settings'), DownloadWindow = page('downloads'), PluginsWindow = page('plugins'),
    CommunityWindow = page('news'), ReplayHandler = page('replays'),
    Analytics = {SendOnetimeEvent = function() end},
    SetGameInputBlock = function(value) block = value end,
    Delay = function(callback) pending[#pending+1] = callback end,
    MultiServerBrowser = {CreateView = function()
        attempts = attempts + 1
        if attempts > 1 then return node:New{name = 'browser'} end
    end},
}
function Background() return {Disable = function() end, SetEnabled = function() end} end
function ChatWindows()
    return {
        window = node:New{name = 'chat'}, ReattachTabHolder = function() end,
        GetPrivateChatConsole = function(_, name) privateChat = name end,
    }
end
ButtonUtilities = {
    SetFontSizeScale = function(button, scale) button.font = {size = scale} end,
    SetButtonSelected = function(button) button.selected = true; button.oldCaption, button.oldFont = button.caption, button.font end,
    SetButtonDeselected = function(button) button.selected = false end,
}

dofile(LUA_DIRNAME .. 'widgets/chobby/components/control_panel_handler.lua')
dofile(LUA_DIRNAME .. 'widgets/chobby/components/tab_panel_handler.lua')
local root = dofile(LUA_DIRNAME .. 'widgets/chobby/components/interface_root.lua')()
local content = root.GetContentPlace()
local discover = content:GetChildByName('fieldGuideDiscover')
check(discover and attempts == 1 and #pending == 1, 'Discover starts at boot and schedules a delayed browser mount')
pending[1]()
local browser = discover:GetChildByName('browser')
check(browser and attempts == 2, 'Delayed browser initializes inside Discover')

local header = root.GetLobbyInterfaceHolder():GetChildByName('fieldGuideHeader')
local nav = header:GetChildByName('fieldGuideNavigation')
local function open(index) emit(nav.children[index], 'OnClick') end
local function markerLeft()
    rectangles = {}
    nav:DrawControl()
    return rectangles[#rectangles][1]
end
local discoverMarker = markerLeft()
open(4)
check(content:GetChildByName('profile'), 'Profile is a primary navigation route')
check(markerLeft() == discoverMarker, 'The navigation indicator starts from the previous section')
now = 0.08
local movingMarker = markerLeft()
now = 0.20
local profileMarker = markerLeft()
check(movingMarker > discoverMarker and movingMarker < profileMarker, 'The active navigation indicator eases to Profile')
root.OpenMultiplayerTabByName('multiplayer')
check(content:GetChildByName('profile'), 'Finishing login preserves Profile')
open(1)
check(content:GetChildByName(discover.name) and discover:GetChildByName('browser') == browser and attempts == 2, 'Discover keeps its existing browser session')
now = 0.24
local markerBeforeSwitch = markerLeft()
open(4)
check(markerLeft() == markerBeforeSwitch, 'Changing destination mid-transition preserves visual continuity')
Configuration.animate_lobby = false
check(markerLeft() == profileMarker, 'Disabling lobby motion ends an active transition')
open(1)
check(markerLeft() == discoverMarker, 'Navigation moves immediately when lobby motion is disabled')

local function hoverOpacity(button)
    rectangles = {}
    button:DrawControl()
    return rectangles[1] and rectangles[1][5] or 0
end
Configuration.animate_lobby = true
local social = nav.children[3]
emit(social, 'OnMouseOver')
check(hoverOpacity(social) == 0, 'Hover glow starts from the current opacity')
now = 0.30
local entering = hoverOpacity(social)
emit(social, 'OnMouseOut')
now = 0.35
check(hoverOpacity(social) < entering and entering > 0, 'Leaving a tab reverses its hover glow')
now = 0.50
check(hoverOpacity(social) == 0, 'Hover glow disappears after the transition')

root.OpenSingleplayerTabByName('skirmish')
check(content:GetChildByName('skirmish') and gateCalls == 1, 'Skirmish uses its existing entry gate')
open(2)
check(content:GetChildByName('skirmish'), 'Selecting the current navigation group keeps the open view')
root.OpenPrivateChat('teammate')
check(content:GetChildByName('chat') and privateChat == 'teammate', 'Private chat opens Social at the correct view')
root.GetRightPanelHandler().SetActivity('downloads', 2)
check(nav.children[5].caption == 'Tools (2)', 'Download count reaches the Tools navigation label')
root.OpenRightPanelTab('links')
content:GetChildByName('links'):Hide()
root.OpenRightPanelTab('links')
check(content:GetChildByName('links').visible, 'A closed utility page can be reopened')

local wideNavY = nav.y
root.ViewResize(800, 700)
check(nav.y > wideNavY and content.width == 776, 'Narrow width puts main navigation on a dedicated row')
root.SetIngame(true)
check(block == false and root.GetIngameInterfaceHolder().visible, 'Entering a battle shows the in-game controls')
root.SetMainInterfaceVisible(true)
check(block == true and root.KeyPressed('f11', {}, false) and block == false, 'F11 returns focus to the battle')
print('PASS: Field Guide shell (' .. checks .. ' checks)')
