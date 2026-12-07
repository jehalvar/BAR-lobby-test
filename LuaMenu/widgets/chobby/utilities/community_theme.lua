-- SPDX-License-Identifier: GPL-2.0-or-later
-- Shared native Chili presentation for the community client.
local Theme = {}

local function rgb(hex, alpha)
    local r = math.floor(hex / 65536) % 256
    local g = math.floor(hex / 256) % 256
    return {r / 255, g / 255, (hex % 256) / 255, alpha or 1}
end

local colors = {
    canvas = rgb(0x060A10),
    panel = rgb(0x0C141E),
    card = rgb(0x101B27),
    raised = rgb(0x152333),
    edge = rgb(0x2A4358),
    ink = rgb(0xE7F0F6),
    muted = rgb(0x93A9BA),
    accent = rgb(0x3CC6F4),
    accentHi = rgb(0x8FE3FB),
    onAccent = rgb(0x03141C),
    mint = rgb(0x7CE4B2),
    warning = rgb(0xFDC04C),
    danger = rgb(0xFF7869),
}
Theme.Colors = colors

function Theme.UTF8Prefix(value, limit)
    local nextByte = value:byte(limit + 1)
    while limit > 0 and nextByte and nextByte >= 128 and nextByte < 192 do
        limit = limit - 1
        nextByte = value:byte(limit + 1)
    end
    return value:sub(1, limit)
end

function Theme.FitText(text, objectFont, width)
    if not objectFont.GetTextWidth or type(width) ~= 'number' or objectFont:GetTextWidth(text) <= width then return text end
    local low, high = 0, #text
    while low < high do
        local mid = math.floor((low + high + 1) / 2)
        if objectFont:GetTextWidth(Theme.UTF8Prefix(text, mid) .. '...') <= width then low = mid else high = mid - 1 end
    end
    return Theme.UTF8Prefix(text, low) .. '...'
end

local raised = colors.raised
local selected = rgb(0x0C2938)
local selectedEdge = rgb(0x3B91AB)
local buttonHover = rgb(0x1B3546)
local buttonDown = rgb(0x0A1B27)
local disabledFill = rgb(0x111C27)
local disabledInk = rgb(0x8199AD)
local gridInk = rgb(0x132331, 0.64)
local cornerSteel = rgb(0x4A7089)
local mapWash = rgb(0x090F17, 0.68)
local transparent = rgb(0x090F17, 0)
local white = {1, 1, 1, 1}

local styles = {
    shell = {fill = colors.canvas, edge = colors.edge},
    panel = {fill = colors.panel, edge = colors.edge},
    featured = {fill = colors.panel, edge = selectedEdge},
    banner = {fill = colors.card, edge = colors.edge},
    card = {fill = colors.card, edge = colors.edge, hover = raised, pressed = buttonDown},
    selected = {fill = selected, edge = selectedEdge, hover = raised, pressed = buttonDown},
    secondary = {fill = raised, edge = cornerSteel, hover = buttonHover, pressed = buttonDown, cut = 7},
    primary = {fill = colors.accent, edge = colors.accentHi, hover = colors.accentHi, pressed = rgb(0x26A9D2), cut = 8},
    chip = {fill = buttonDown, edge = colors.edge, hover = buttonHover, pressed = raised, cut = 5},
    empty = {fill = colors.panel, edge = colors.edge},
}

local function rect(color, left, top, right, bottom)
    if right <= left or bottom <= top then return end
    gl.Color(color)
    gl.Rect(left, top, right, bottom)
end

local function grid(width, height)
    for x = 1, width - 1, 44 do rect(gridInk, x, 1, x + 1, height - 1) end
    for y = 1, height - 1, 44 do rect(gridInk, 1, y, width - 1, y + 1) end
end

local function cutRect(color, left, top, right, bottom, cut)
    if right <= left or bottom <= top then return end
    if cut <= 0 or right - left <= cut * 2 or bottom - top <= cut * 2 then
        rect(color, left, top, right, bottom)
        return
    end
    gl.Color(color)
    gl.BeginEnd(GL.TRIANGLE_FAN, function()
        gl.Vertex(left + cut, top)
        gl.Vertex(right, top)
        gl.Vertex(right, bottom - cut)
        gl.Vertex(right - cut, bottom)
        gl.Vertex(left, bottom)
        gl.Vertex(left, top + cut)
    end)
end

local function brackets(width, height, leading, trailing)
    rect(leading, 0, 0, 18, 2)
    rect(leading, 0, 0, 2, 18)
    rect(trailing, width - 18, height - 2, width, height)
    rect(trailing, width - 2, height - 18, width, height)
end

local function drawSurface(control, style, interactive)
    local width, height = control.width, control.height
    if style == 'card' and control.communitySelected then style = 'selected' end
    local palette = styles[style]
    local state = control.state or {}
    local disabled = state.enabled == false
    local fill, border = palette.fill, palette.edge

    if interactive and disabled then
        fill, border = disabledFill, colors.edge
    elseif interactive then
        if state.pressed and palette.pressed then
            fill = palette.pressed
        elseif state.hovered and palette.hover and style ~= 'selected' then
            fill = palette.hover
        end
        if state.focused then
            border = colors.warning
        elseif state.hovered and style ~= 'primary' then
            border = selectedEdge
        end
    end

    gl.Texture(false)
    local cut = palette.cut or 0
    cutRect(border, 0, 0, width, height, cut)
    cutRect(fill, 1, 1, width - 1, height - 1, cut > 0 and cut - 1 or 0)
    if style == 'shell' or style == 'banner' then
        grid(width, height)
    end
    if style == 'featured' or style == 'selected' or (style == 'card' and (state.hovered or state.focused)) then
        brackets(width, height, state.focused and colors.warning or colors.accent, cornerSteel)
    end
    gl.Color(white)
end

-- Pass the returned callback as DrawControl with Chili's drawcontrolv2 = true.
function Theme.Surface(style)
    assert(styles[style], 'Unknown community lobby surface: ' .. tostring(style))
    return function(control)
        drawSurface(control, style, false)
    end
end

local function fontColor(color)
    -- Chobby fonts accept Spring's inline RGB color codes. Keep the cached
    -- font object unchanged because other controls may use the same font.
    return string.char(255, math.floor(color[1] * 255), math.floor(color[2] * 255), math.floor(color[3] * 255))
end

local primaryText = fontColor(colors.onAccent)
local secondaryText = fontColor(colors.ink)
local disabledText = fontColor(disabledInk)

local function fadeMap(width, height)
    gl.Color(transparent)
    gl.Vertex(0, height * 0.50)
    gl.Vertex(width, height * 0.50)
    gl.Color(mapWash)
    gl.Vertex(width, height)
    gl.Vertex(0, height)
end

function Theme.MapShade(control)
    local width, height = control.width, control.height
    local progress = control.revealProgress or 1
    gl.Texture(false)
    gl.BeginEnd(GL.QUADS, fadeMap, width, height)
    if progress < 1 then
        local remaining = 1 - progress
        rect({0.024, 0.039, 0.063, 0.64 * remaining * remaining}, 0, 0, width, height)
        rect({0.235, 0.776, 0.957, 0.77 * remaining}, 0, height - 2,
            width * (1 - remaining * remaining * remaining), height)
    end
    gl.Color(white)
end

function Theme.Button(style)
    assert(styles[style], 'Unknown community lobby button: ' .. tostring(style))
    return function(control)
        drawSurface(control, style, true)
        if not control.font or not control.caption or control.caption == '' then return end
        local disabled = control.state and control.state.enabled == false
        local tint = disabled and disabledText or (style == 'primary' and primaryText or secondaryText)
        control.font:DrawInBox(tint .. control.caption, 8, 0, math.max(0, control.width - 16), control.height,
            control.captionAlign or 'center', 'center')
    end
end

function Theme.Occupancy(ratio)
    local value = tonumber(ratio) or 0
    if value ~= value then value = 0 end
    local fraction = math.max(0, math.min(1, value))
    return function(control)
        gl.Texture(false)
        rect(raised, 0, 0, control.width, control.height)
        rect(colors.accent, 0, 0, control.width * fraction, control.height)
        gl.Color(white)
    end
end

return Theme
