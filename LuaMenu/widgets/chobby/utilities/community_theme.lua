-- SPDX-License-Identifier: GPL-2.0-or-later
-- Shared native Chili presentation for the community client.
local Theme = {}

local colors = {
    canvas = {0.961, 0.941, 0.906, 1},
    panel = {0.978, 0.959, 0.927, 1},
    card = {0.992, 0.979, 0.949, 1},
    edge = {0.758, 0.724, 0.654, 1},
    ink = {0.129, 0.122, 0.114, 1},
    muted = {0.341, 0.326, 0.284, 1},
    accent = {0.659, 0.220, 0.047, 1},
    onAccent = {1, 0.978, 0.938, 1},
    mint = {0.250, 0.355, 0.236, 1},
    warning = {0.541, 0.341, 0.083, 1},
    danger = {0.620, 0.164, 0.132, 1},
}
Theme.Colors = colors

local raised = {0.920, 0.905, 0.858, 1}
local selected = {0.848, 0.851, 0.777, 1}
local selectedEdge = {0.486, 0.522, 0.402, 1}
local buttonHover = {0.879, 0.872, 0.813, 1}
local buttonDown = {0.835, 0.813, 0.745, 1}
local disabledFill = {0.881, 0.858, 0.811, 1}
local disabledInk = {0.353, 0.324, 0.273, 1}
local bannerFill = {0.879, 0.896, 0.827, 1}
local topoContour = {0.290, 0.405, 0.262, 0.17}
local white = {1, 1, 1, 1}

local styles = {
    shell = {fill = colors.canvas, edge = colors.edge},
    panel = {fill = colors.panel, edge = colors.edge},
    banner = {fill = bannerFill, edge = selectedEdge},
    card = {fill = colors.card, edge = colors.edge, hover = raised, pressed = buttonDown},
    selected = {fill = selected, edge = selectedEdge, hover = raised, pressed = buttonDown},
    secondary = {fill = raised, edge = colors.edge, hover = buttonHover, pressed = buttonDown},
    primary = {fill = colors.accent, edge = colors.accent, hover = {0.555, 0.174, 0.031, 1}, pressed = {0.448, 0.137, 0.026, 1}},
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

local function drawTopography(width, height)
    if width < 220 or height < 44 then return end
    local left, top, right, bottom = width * 0.54, 8, width - 12, height - 8
    local x, y = (left + right) * 0.5, (top + bottom) * 0.5
    local radiusX, radiusY = (right - left) * 0.41, (bottom - top) * 0.40
    gl.Color(topoContour)
    for index = 1, 5 do
        local scale = index / 5
        gl.BeginEnd(GL.LINE_LOOP, drawContour, x, y, radiusX * scale, radiusY * scale, index)
    end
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
        drawTopography(width, height)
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

local primaryText = fontColor(colors.onAccent)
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
