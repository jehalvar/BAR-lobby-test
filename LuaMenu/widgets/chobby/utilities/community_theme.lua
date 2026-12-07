-- SPDX-License-Identifier: GPL-2.0-or-later
-- Shared native Chili presentation for the community client.
local Theme = {}

local colors = {
    canvas = {0.037, 0.057, 0.083, 1},
    panel = {0.059, 0.086, 0.121, 1},
    card = {0.077, 0.114, 0.157, 1},
    edge = {0.176, 0.251, 0.307, 1},
    ink = {0.937, 0.964, 0.983, 1},
    muted = {0.674, 0.750, 0.816, 1},
    accent = {0.413, 0.900, 0.722, 1},
    mint = {0.592, 0.978, 0.827, 1},
    warning = {1, 0.779, 0.444, 1},
    danger = {1, 0.596, 0.604, 1},
}
Theme.Colors = colors

local raised = {0.106, 0.162, 0.205, 1}
local selected = {0.105, 0.207, 0.213, 1}
local selectedEdge = {0.250, 0.471, 0.433, 1}
local buttonHover = {0.138, 0.206, 0.245, 1}
local buttonDown = {0.079, 0.136, 0.171, 1}
local disabledFill = {0.095, 0.132, 0.166, 1}
local disabledInk = {0.564, 0.647, 0.708, 1}
local bannerFill = {0.072, 0.154, 0.185, 1}
local radarGrid = {0.35, 0.58, 0.59, 0.17}
local radarContour = {0.33, 0.81, 0.68, 0.20}
local radarPoint = {0.48, 0.90, 0.74, 0.50}
local white = {1, 1, 1, 1}

local styles = {
    shell = {fill = colors.canvas, edge = colors.edge},
    panel = {fill = colors.panel, edge = colors.edge},
    banner = {fill = bannerFill, edge = selectedEdge},
    card = {fill = colors.card, edge = colors.edge, hover = raised, pressed = buttonDown},
    selected = {fill = selected, edge = selectedEdge, hover = raised, pressed = buttonDown},
    secondary = {fill = raised, edge = colors.edge, hover = buttonHover, pressed = buttonDown},
    primary = {fill = colors.accent, edge = colors.accent, hover = colors.mint, pressed = {0.340, 0.805, 0.638, 1}},
    chip = {fill = buttonDown, edge = colors.edge, hover = buttonHover, pressed = raised},
    empty = {fill = colors.panel, edge = colors.edge},
}

local function rect(color, left, top, right, bottom)
    if right <= left or bottom <= top then return end
    gl.Color(color)
    gl.Rect(left, top, right, bottom)
end

local function drawContour(x, y, radiusX, radiusY, index)
    for step = 0, 47 do
        local angle = step * (math.pi / 24)
        local wobble = 1 + 0.065 * math.sin(angle * 3 + index * 0.7) + 0.042 * math.cos(angle * 5 + index)
        gl.Vertex(x + radiusX * math.cos(angle) * wobble, y + radiusY * math.sin(angle) * wobble)
    end
end

local function drawRadar(width, height)
    if width < 220 or height < 44 then return end
    local left, top, right, bottom = width * 0.54, 8, width - 12, height - 8
    local x, y = (left + right) * 0.5, (top + bottom) * 0.5
    for gridX = left, right, 24 do
        rect(radarGrid, gridX, top, math.min(gridX + 1, right), bottom)
    end
    for gridY = top, bottom, 16 do
        rect(radarGrid, left, gridY, right, math.min(gridY + 1, bottom))
    end
    local radiusX, radiusY = (right - left) * 0.41, (bottom - top) * 0.40
    gl.Color(radarContour)
    for index = 1, 5 do
        local scale = index / 5
        gl.BeginEnd(GL.LINE_LOOP, drawContour, x, y, radiusX * scale, radiusY * scale, index)
    end
    rect(radarPoint, x - 5, y, x + 6, y + 1)
    rect(radarPoint, x, y - 5, x + 1, y + 6)
    local blipX, blipY = x + radiusX * 0.53, y - radiusY * 0.37
    rect(radarPoint, blipX - 1, blipY - 1, blipX + 2, blipY + 2)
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
            border = colors.mint
        elseif state.hovered and style ~= 'primary' then
            border = selectedEdge
        end
    end

    gl.Texture(false)
    rect(border, 0, 0, width, height)
    rect(fill, 1, 1, width - 1, height - 1)
    if style == 'banner' then
        drawRadar(width, height)
    elseif style == 'card' or style == 'selected' then
        local mark = control.serverMark or (style == 'selected' and colors.accent)
        if mark then rect(mark, 1, 5, 4, height - 5) end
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

local primaryText = fontColor(colors.canvas)
local secondaryText = fontColor(colors.ink)
local disabledText = fontColor(disabledInk)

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
        rect(colors.mint, 0, 0, control.width * fraction, control.height)
        gl.Color(white)
    end
end

return Theme
