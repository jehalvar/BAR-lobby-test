--//=============================================================================
--// Skin

local skin = {
  info = {
    name    = "Armada Blues",
    version = "0.8",
    author  = "Moose and BAR-lobby-test contributors",
    --depend = {"Evolved",},
  }
}

local palette = VFS.Include(LUA_DIRNAME .. "widgets/chobby/utilities/community_theme.lua", nil, VFS.RAW_FIRST).Colors
local white = {1, 1, 1, 1}
local selectedFill = {0.043, 0.153, 0.200, 1}
local defaultFill = palette.card
local mutedBorder = palette.edge
local entryBorder = {0.290, 0.439, 0.537, 1}
local quietText = palette.muted

local function inlineColor(color)
  return string.char(255, math.floor(color[1]*255), math.floor(color[2]*255), math.floor(color[3]*255))
end

local function isAccent(color)
  return color[1] == palette.accent[1] and color[2] == palette.accent[2] and color[3] == palette.accent[3]
end

local function fillRect(color, x, y, right, bottom)
  if color[4] <= 0 or right <= x or bottom <= y then return end
  gl.Color(color)
  gl.Rect(x, y, right, bottom)
end

local function fillShape(color, x, y, right, bottom, cut)
  if color[4] <= 0 or right <= x or bottom <= y then return end
  if cut <= 0 then
    fillRect(color, x, y, right, bottom)
    return
  end
  fillRect(color, x + cut, y, right - cut, bottom)
  fillRect(color, x, y + cut, x + cut, bottom)
  fillRect(color, right - cut, y, right, bottom - cut)
  gl.Color(color)
  gl.BeginEnd(GL.TRIANGLES, function()
    gl.Vertex(x + cut, y)
    gl.Vertex(x + cut, y + cut)
    gl.Vertex(x, y + cut)
    gl.Vertex(right - cut, bottom)
    gl.Vertex(right - cut, bottom - cut)
    gl.Vertex(right, bottom - cut)
  end)
end

local function flatFrame(width, height, fill, border, corner)
  local cut = math.max(0, math.min(corner or 0, math.floor(math.min(width, height) / 2)))
  gl.Texture(false)
  if cut > 0 then
    fillShape(fill, 0, 0, width, height, cut)
    if border[4] > 0 then
      gl.Color(border)
      gl.BeginEnd(GL.LINE_LOOP, function()
        gl.Vertex(cut, 0.5)
        gl.Vertex(width - 0.5, 0.5)
        gl.Vertex(width - 0.5, height - cut)
        gl.Vertex(width - cut, height - 0.5)
        gl.Vertex(0.5, height - 0.5)
        gl.Vertex(0.5, cut)
      end)
    end
    gl.Color(white)
    return
  end
  if border[4] > 0 then
    fillRect(border, 0, 0, width, math.min(1, height))
    fillRect(border, 0, height - 1, width, height)
    fillRect(border, 0, 1, math.min(1, width), height - 1)
    fillRect(border, width - 1, 1, width, height - 1)
    fillRect(fill, 1, 1, width - 1, height - 1)
  else
    fillRect(fill, 0, 0, width, height)
  end
  gl.Color(white)
end

local function controlFont(control)
  if not control.state.enabled and control.hasDisabledFont then
    return control.disabledFont
  end
  return control.font
end

local function drawFlatButton(control)
  local state = control.state
  local tint = control.backgroundColor
  local class = control.classname
  local primary = class == "action_button" and isAccent(tint) and not control.highlighted and not control.selected
  local colored = class == "ready_button" or class == "positive_button" or class == "negative_button"
  local border = colored and mixColors(mutedBorder, tint, 0.62) or mutedBorder
  local strength = 0.21
  local text = control.caption

  if not state.enabled then
    tint, border, strength = palette.canvas, mutedBorder, 0.41
    if text then text = inlineColor(quietText) .. text end
  elseif primary then
    border = state.focused and palette.warning or palette.accent
    strength = 1
    if state.pressed then
      tint = mixColors(tint, palette.canvas, 0.16)
    elseif state.hovered or state.focused then
      tint = mixColors(tint, palette.ink, 0.22)
    end
    if text then text = inlineColor(palette.onAccent or white) .. text end
  elseif not control.suppressButtonReaction then
    if state.pressed then
      tint = control.pressBackgroundColor or tint
      border = control.pressForegroundColor or palette.accent
      strength = 0.16
    elseif state.hovered or state.focused then
      tint, border, strength = control.focusColor, state.focused and palette.warning or (colored and tint or palette.accent), 0.17
    elseif control.selected == true or state.selected then
      tint, border, strength = selectedFill, palette.accent, 0.75
    end
  end

  -- Existing callers tint battle rows, ready buttons and other status controls.
  local fill = mixColors(defaultFill, tint, strength)
  fill[4] = control.backgroundColor[4]
  if fill[4] == 0 then border = {0, 0, 0, 0} end
  flatFrame(control.width, control.height, fill, border, 5)
  local font = controlFont(control)
  if text and control.caption ~= "" and font and not control.noFont then
    font:Print(text, control.width * 0.5 + (tonumber(control.captionHorAlign) or 0),
      math.floor(control.height * 0.5 - font.size * 0.35) + (tonumber(control.captionAlign) or 0), "center", "linecenter")
  end
end

local function setReadyTint(control, tint)
  control.backgroundColor = tint
  control.focusColor = tint
  control.borderColor = tint
  control:Invalidate()
end

local function drawEntrySurface(control)
  local state = control.state
  local border = state.focused and palette.warning or (state.hovered and control.focusColor or control.borderColor)
  flatFrame(control.width, control.height, control.backgroundColor, border)
end

local function drawFlatComboBox(control)
  drawFlatButton(control)
  local center = control.width - math.max(8, control.padding[3] / 2)
  local y = control.height / 2
  gl.Color(control.state.enabled and palette.ink or quietText)
  gl.BeginEnd(GL.TRIANGLES, function()
    gl.Vertex(center - 4, y - 2)
    gl.Vertex(center + 4, y - 2)
    gl.Vertex(center, y + 3)
  end)
  gl.Color(white)
end

local function drawFlatCheckbox(control)
  if control.round then
    DrawCheckbox(control)
    return
  end
  local size = control.boxsize
  local left = control.boxalign == "left"
  local x = left and 0 or control.width - size
  local y = (control.height - size) / 2
  local state = control.state
  local border = (state.focused or state.hovered) and palette.accent or quietText
  local fill = state.checked and (state.enabled and palette.accent or mutedBorder) or palette.card
  gl.Texture(false)
  fillRect(border, x, y, x + size, y + size)
  fillRect(fill, x + 1, y + 1, x + size - 1, y + size - 1)
  if state.checked then
    gl.Color(state.enabled and palette.onAccent or palette.ink)
    gl.BeginEnd(GL.LINE_STRIP, function()
      gl.Vertex(x + size * 0.23, y + size * 0.51)
      gl.Vertex(x + size * 0.43, y + size * 0.70)
      gl.Vertex(x + size * 0.76, y + size * 0.30)
    end)
  end
  gl.Color(white)
  local font = controlFont(control)
  if control.caption and font and not control.noFont then
    local text = state.enabled and control.caption or inlineColor(quietText) .. control.caption
    font:Print(text, left and size + 3 or 0, control.height * 0.5 - font.size * 0.35, nil, control.valign)
  end
end

local function drawFlatScrollPanel(control)
  gl.Texture(false)
  local size = control.scrollbarSize
  local client = control.clientArea
  local content = control.contentArea
  local width = control.width - (control._vscrollbar and size or 0)
  local height = control.height - (control._hscrollbar and size or 0)
  fillRect(control.backgroundColor, 0, 0, width, height)
  if control._vscrollbar and content[4] > 0 then
    local pos = math.floor(height * control.scrollPosY / content[4])
    local span = math.floor(height * client[4] / content[4])
    local tint = (control._vscrolling or control._vHovered) and palette.accent or quietText
    fillRect(selectedFill, width, 0, control.width, height)
    fillRect(tint, width + 3, pos, control.width - 3, math.min(height, pos + span))
  end
  if control._hscrollbar and content[3] > 0 then
    local pos = math.floor(width * control.scrollPosX / content[3])
    local span = math.floor(width * client[3] / content[3])
    local tint = (control._hscrolling or control._hHovered) and palette.accent or quietText
    fillRect(selectedFill, 0, height, width, control.height)
    fillRect(tint, pos, height + 3, math.min(width, pos + span), control.height - 3)
  end
  gl.Color(white)
end

local function drawFlatProgressbar(control)
  local x, y, width, height = 0, 0, control.width, control.height
  if not control.noSkin then flatFrame(width, height, control.backgroundColor, mutedBorder) end
  local pad = control.fillPadding
  if pad then
    x, y = pad[1], pad[2]
    width, height = width - x - pad[3], height - y - pad[4]
  end
  local range = control.max - control.min
  local fraction = range ~= 0 and math.max(0, math.min(1, (control.value - control.min) / range)) or 0
  local tint = mixColors(defaultFill, control.color or palette.accent, 0.48)
  gl.Texture(false)
  if control.orientation == "horizontal" then
    fillRect(tint, x, y, x + width * fraction, y + height)
  else
    fillRect(tint, x, y + height * (1 - fraction), x + width, y + height)
  end
  gl.Color(white)
  local font = controlFont(control)
  if control.caption and control.caption ~= "" and font and not control.noFont then
    font:Print(control.caption, x + width * 0.5,
      y + height * 0.5 - font.size * 0.35 + (control.fontOffset or 0), "center", "linecenter")
  end
end

local function drawFlatTrackbar(control)
  local left = control.hitpadding[1]
  local right = control.width - control.hitpadding[3]
  local y = math.floor(control.height / 2)
  local percent = control.max == control.min and 0 or control:_GetPercent()
  local thumb = left + (right - left) * percent
  local active = control.state.enabled and palette.accent or quietText
  gl.Texture(false)
  if not control.noDrawBar then
    fillRect(mutedBorder, left, y - 1, right, y + 1)
    fillRect(active, left, y - 1, thumb, y + 1)
  end
  local steps = control.step > 0 and math.abs(control.max - control.min) / control.step or 0
  if not control.noDrawStep and steps >= 2 and steps < 20 then
    local stepWidth = (right - left) / steps
    for step = 1, math.ceil(steps) - 1 do
      local x = math.floor(left + stepWidth * step)
      fillRect(entryBorder, x, y + 3, x + 1, y + 6)
    end
  end
  if not control.noDrawThumb then
    local halfHeight = math.max(1, math.min(7, y))
    local halfWidth = (control.state.hovered or control.state.focused) and 5 or 4
    fillRect(active, math.max(0, thumb - halfWidth), y - halfHeight,
      math.min(control.width, thumb + halfWidth), y + halfHeight)
  end
  gl.Color(white)
end

local function drawFlatWindow(control)
  local fill = control.backgroundColor
  if control.color then fill = mulColors(fill, control.color) end
  flatFrame(control.width, control.height, fill, control.borderColor, 8)
  if control.borderColor[4] > 0 then
    local width, height = control.width, control.height
    if width >= 40 and height >= 24 then
      fillRect(palette.accent, 8, 0, 22, 1)
      fillRect(entryBorder, width - 22, height - 1, width - 8, height)
      gl.Color(white)
    end
  end
  local font = controlFont(control)
  if control.caption and control.caption ~= "" and font and not control.noFont then
    font:Print(control.caption, control.width * 0.5, 9, "center")
  end
end

local function drawFlatPanel(control)
  flatFrame(control.width, control.height, control.backgroundColor, control.borderColor)
end

local function drawFlatTab(control)
  local state = control.state
  local fill = control.backgroundColor
  if state.pressed then
    fill = palette.canvas
  elseif state.selected then
    fill = selectedFill
  elseif state.hovered or state.focused then
    fill = mixColors(defaultFill, palette.accent, 0.12)
  end
  flatFrame(control.width, control.height, fill, state.focused and palette.warning or mutedBorder)
  if state.selected then
    fillRect(palette.accent, 1, math.max(1, control.height - 3), control.width - 1, control.height - 1)
    gl.Color(white)
  end
  local font = controlFont(control)
  if control.caption and control.caption ~= "" and font and not control.noFont then
    local x, y, width, height = unpack4(control.clientArea)
    font:DrawInBox(control.caption, x, y, width, height, "center", "center")
  end
end

local function drawFlatLine(control)
  gl.Texture(false)
  if control.style:find("^v") then
    local x = math.floor(control.width * 0.5)
    fillRect(control.borderColor, x, 0, x + 1, control.height)
  else
    local y = math.floor(control.height * 0.5)
    fillRect(control.borderColor, 0, y, control.width, y + 1)
  end
  gl.Color(white)
end

--//=============================================================================
--//

skin.general = {
  focusColor  = {0.15, 0.65, 1.0, 1.0},
  borderColor = {1.0, 1.0, 1.0, 1.0},

  font = {
    font    = "fonts/n019003l.pfb",
    color        = {1,1,1,1},
    outlineColor = {0.05,0.05,0.05,0.9},
    outline = false,
    shadow  = true,
    size    = 14,
  },

  --padding         = {5, 5, 5, 5}, --// padding: left, top, right, bottom
}

skin.party_wrapper = {
  BackgroundTileImage = ":cl:panel2_bg.png",
  bkgndtiles = {14,14,14,14},

  DrawControl = DrawBackgroundedControl
}

skin.button = {
  TileImageBK = ":cl:tech_button_small2_bk.png",
  TileImageFG = ":cl:tech_button_small2_fg.png",
  tiles = {22, 22, 22, 22}, --// tile widths: left,top,right,bottom
  padding = {10, 10, 10, 10},

  backgroundColor = {0.55, 0.55, 0.55, 0.935},
  focusColor  = {0.15, 0.65, 0.85, 0.9},
  borderColor = {1, 1, 1, 0.0},

  DrawControl = DrawButton,
}

skin.button_bulb = {
  TileImageBK = ":cl:extra/tech_button_small_bk.png",
  TileImageFG = ":cl:extra/tech_button_small_fg.png",
  tiles = {4, 4, 4, 4}, --// tile widths: left,top,right,bottom
  padding = {5, 5, 5, 5},
  backgroundColor = {0.5, 0.5, 0.5, 0.935},
  focusColor  = {0.6, 0.7, 0.9, 0.9},
  borderColor = {1,1,1,0},

  DrawControl = DrawButton,
}

skin.button_slimbulb = {
  TileImageBK = ":cl:extra/tech_button_action_bk.png",
  TileImageFG = ":cl:extra/tech_button_action_fg.png",
  tiles = {2, 2, 2, 2}, --// tile widths: left,top,right,bottom
  padding = {10, 10, 10, 10},

  backgroundColor = {0.45, 0.45, 0.45, 0.9},
  focusColor  = {0.70, 0.80, 0.80, 0.75},
  borderColor = {1,1,1,0},

  DrawControl = DrawButton,
}

skin.button_small = {
  TileImageBK = ":cl:tech_button_small2_bk.png",
  TileImageFG = ":cl:tech_button_small2_fg.png",
  tiles = {22, 22, 22, 22}, --// tile widths: left,top,right,bottom
  padding = {10, 10, 10, 10},

  backgroundColor = {0.55, 0.55, 0.55, 0.65},
  focusColor  = {0.15, 0.65, 0.85, 0.6},
  borderColor = {1, 1, 1, 0.0},

  DrawControl = DrawButton,
}

skin.action_button = {
  TileImageBK = ":cl:tech_button_dark_small_bk.png",
  TileImageFG = ":cl:tech_button_bright_small_alt_fg.png",
  tiles = {20, 20, 20, 20}, --// tile widths: left,top,right,bottom
  padding = {10, 10, 10, 10},

  backgroundColor = {0.45, 1.0, 0.55, 0.75},
  focusColor  = {0.1, 1.0, 0.1, 1.0},
  borderColor = {0.0, 1.0, 0.0, 0.67},

  DrawControl = DrawButton,
}

skin.ready_button = {
  TileImageBK = ":cl:tech_button_bright_small_bk_grey.png",
  TileImageFG = ":cl:tech_button_bright_small_fg.png",
  tiles = {40, 40, 40, 40},--// tile widths: left,top,right,bottom
  padding = {10, 10, 10, 10},
  StyleReady = function(self)
    setReadyTint(self, palette.mint)
  end,
  StyleUnready = function(self)
    setReadyTint(self, palette.warning)
  end,
  StyleOff = function(self)
    setReadyTint(self, palette.muted)
  end,

  DrawControl = DrawButton,
}

skin.option_button = {
  TileImageBK = ":cl:tech_button_dark_small_bk.png",
  TileImageFG = ":cl:tech_button_bright_small_alt_fg.png",
  tiles = {20, 20, 20, 20}, --// tile widths: left,top,right,bottom
  padding = {10, 10, 10, 10},

  backgroundColor = {0.65, 0.65, 0.65, 0.75},
  focusColor  = {0.05, 0.58, 1.0, 1.0},
  borderColor = {1.0, 1.0, 1.0, 0.0},

  DrawControl = DrawButton,
}

skin.playing_button = {
  clone = "option_button",
}

skin.link_button = {
  TileImageBK = ":cl:tech_button_bright_small_bk.png",
  TileImageFG = ":cl:tech_button_bright_small_fg.png",
  tiles = {20, 20, 20, 20}, --// tile widths: left,top,right,bottom: updated to match skin.action_button
  padding = {10, 10, 10, 10},

  backgroundColor = {0.75, 0.75, 0.75, 0.65},
  focusColor  = {0.15, 0.58, 0.90, 0.9},
  borderColor = {0.50, 0.50, 0.50, 0.15},

  DrawControl = DrawButton,
}

skin.button_simple = {
  TileImageBK = ":cl:tech_button_dark_small_bk.png",
  TileImageFG = ":cl:tech_button_dark_small_fg.png",
  tiles = {20, 20, 20, 20}, --// tile widths: left,top,right,bottom: updated to match skin.action_button
  padding = {10, 10, 10, 10},

  backgroundColor = {0.70, 0.70, 0.75, 0.65},
  focusColor  = {0.05, 0.58, 1.0, 0.80},
  borderColor = {0.40, 0.40, 0.50, 0.15},

  DrawControl = DrawButton,
}

skin.negative_button = {
  TileImageBK = ":cl:tech_button_dark_small_bk.png",
  TileImageFG = ":cl:tech_button_bright_small_alt_fg.png",
  tiles = {20, 20, 20, 20}, --// tile widths: left,top,right,bottom: updated to match skin.action_button
  padding = {10, 10, 10, 10},

  backgroundColor = {1.0, 0.45, 0.55, 0.95},
  focusColor  = {1.0, 0.1, 0.1, 1.0},
  borderColor = {1.0, 0.0, 0.0, 0.67},

  DrawControl = DrawButton,
}

skin.positive_button = {
  TileImageBK = ":cl:tech_button_dark_small_bk.png",
  TileImageFG = ":cl:tech_button_bright_small_alt_fg.png",
  tiles = {20, 20, 20, 20}, --// tile widths: left,top,right,bottom
  padding = {10, 10, 10, 10},

  backgroundColor = {0.45, 1.0, 0.55, 0.75},
  focusColor  = {0.1, 1.0, 0.1, 1.0},
  borderColor = {0.0, 1.0, 0.0, 0.67},

  DrawControl = DrawButton,
}

skin.battle_default_button = { --Blue
  TileImageBK = ":cl:tech_button_dark_small_bk.png",
  TileImageFG = ":cl:tech_button_bright_small_alt_fg.png",
  tiles = {20, 20, 20, 20}, --// tile widths: left,top,right,bottom
  padding = {10, 10, 10, 10},

  backgroundColor = {0.20, 0.20, 0.2, 0.65},
  focusColor  = {0.05, 0.55, 1.0, 0.8}, -- color when focusd
  borderColor = {0.40, 0.40, 0.50, 0.15},

  DrawControl = DrawButton,
}

skin.favourite_check = {
  TileImageFG = ":cl:star_on.png",
  TileImageBK = ":cl:star_off.png",
  tiles = {0, 0, 0, 0}, --// tile widths: left,top,right,bottom
  boxsize     = 24,

  DrawControl = DrawCheckbox,
}

skin.combobox = {
	TileImageBK = ":cl:combobox_ctrl.png",
	TileImageFG = ":cl:combobox_ctrl_fg.png",
	TileImageArrow = ":cl:combobox_ctrl_arrow.png",
	tiles   = {22, 22, 48, 22},
	padding = {10, 10, 24, 10},

	backgroundColor = {1, 1, 1, 0.7},
	borderColor = {1,1,1,0},

	DrawControl = DrawComboBox,
}


skin.combobox_window = {
	clone     = "window";
	TileImage = ":cl:combobox_wnd.png";
	tiles     = {2, 2, 2, 2};
	padding   = {4, 3, 3, 4};
}


skin.combobox_scrollpanel = {
	clone       = "scrollpanel";
	borderColor = {1, 1, 1, 0};
	padding     = {0, 0, 0, 0};
}


skin.combobox_item = {
	clone       = "button_small";
  backgroundColor = {0, 0, 0, 0.25},
	borderColor = {1, 1, 1, 0};
}


skin.checkbox = {
  TileImageFG = ":cl:tech_checkbox_checked.png",
  TileImageBK = ":cl:tech_checkbox_unchecked.png",
  tiles       = {3,3,3,3},
  boxsize     = 13,

  DrawControl = DrawCheckbox,
}

skin.editbox = {
  hintFont = table.merge({color = {1,1,1,0.7}}, skin.general.font),

  backgroundColor = {0.1, 0.1, 0.1, 0},
  cursorColor     = {0.15, 0.65, 0.85, 0.8},

  focusColor  = {1, 1, 1, 1},
  borderColor = {0.6, 0.6, 0.6, 0.6},

  TileImageBK = ":cl:panel2_bg.png",
  TileImageFG = ":cl:editbox_border.png",
  tiles       = {2, 2, 2, 2},
  cursorFramerate = 1, -- Per second

  DrawControl = DrawEditBox,
}

skin.textbox = {
  hintFont = table.merge({color = {1,1,1,0.7}}, skin.general.font),

  TileImageBK = ":cl:panel2_bg.png",
  bkgndtiles = {14,14,14,14},

  TileImageFG = ":cl:panel2_border.png",
  tiles       = {2, 2, 2, 2},

  borderColor     = {0.0, 0.0, 0.0, 0.0},
  focusColor      = {0.0, 0.0, 0.0, 0.0},

  DrawControl = DrawEditBox,
}

skin.imagelistview = {
  imageFolder      = "folder.png",
  imageFolderUp    = "folder_up.png",

  --DrawControl = DrawBackground,

  colorBK          = {1,1,1,0.3},
  colorBK_selected = {0.15, 0.65, 0.85, 0.8},

  colorFG          = {0, 0, 0, 0},
  colorFG_selected = {2, 2, 2, 2},

  imageBK  = ":cl:node_selected_bw.png",
  imageFG  = ":cl:node_selected.png",
  tiles    = {9, 9, 9, 9},

  DrawItemBackground = DrawItemBkGnd,
}
--[[
skin.imagelistviewitem = {
  imageFG = ":cl:glassFG.png",
  imageBK = ":cl:glassBK.png",
  tiles = {17,15,17,20},

  padding = {12, 12, 12, 12},

  DrawSelectionItemBkGnd = DrawSelectionItemBkGnd,
}
--]]

skin.panel = {
  TileImageBK = ":cl:tech_button.png",
  TileImageFG = ":cl:empty.png",
  tiles = {2, 2, 2, 2},

  DrawControl = DrawPanel,
}

skin.panel_light = {
  TileImageBK = ":cl:tech_overlaywindow.png",
  TileImageFG = ":cl:empty.png",
  tiles = {2, 2, 2, 2},

  backgroundColor = {0.4, 0.4, 0.4, 0.7},

  DrawControl = DrawPanel,
}

skin.overlay_panel = {
  TileImageBK = ":cl:tech_overlaywindow.png",
  TileImageFG = ":cl:empty.png",
  tiles = {2, 2, 2, 2},

  backgroundColor = {0.1, 0.1, 0.1, 0.7},

  DrawControl = DrawPanel,
}


skin.progressbar = {
  TileImageFG = ":cl:tech_progressbar_full.png",
  TileImageBK = ":cl:tech_progressbar_empty.png",
  tiles       = {10, 10, 10, 10},

  backgroundColor = {0,0,0,0.5},

  DrawControl = DrawProgressbar,
}

skin.scrollpanel = {
  BorderTileImage = ":cl:panel2_border.png",
  bordertiles = {2, 2, 2, 2},

  BackgroundTileImage = ":cl:panel2_bg.png",
  bkgndtiles = {14,14,14,14},

  TileImage = ":cl:tech_scrollbar.png",
  tiles     = {7,7,7,7},
  KnobTileImage = ":cl:tech_scrollbar_knob.png",
  KnobTiles     = {6,8,6,8},

  HTileImage = ":cl:tech_scrollbar.png",
  htiles     = {7,7,7,7},
  HKnobTileImage = ":cl:tech_scrollbar_knob.png",
  HKnobTiles     = {6,8,6,8},

  KnobColorSelected = {0.15, 0.65, 0.95, 1.0},

  padding = {5, 5, 5, 0},

  scrollbarSize = 14,
  DrawControl = DrawScrollPanel,
  DrawControlPostChildren = DrawScrollPanelBorder,
}

skin.scrollpanel_borderless = {
  BorderTileImage = ":cl:empty.png",
  bordertiles = {2, 2, 2, 2},

  BackgroundTileImage = ":cl:empty.png",
  bkgndtiles = {14,14,14,14},

  TileImage = ":cl:tech_scrollbar.png",
  tiles     = {7,7,7,7},
  KnobTileImage = ":cl:tech_scrollbar_knob.png",
  KnobTiles     = {6,8,6,8},

  HTileImage = ":cl:tech_scrollbar.png",
  htiles     = {7,7,7,7},
  HKnobTileImage = ":cl:tech_scrollbar_knob.png",
  HKnobTiles     = {6,8,6,8},

  KnobColorSelected = {0.15, 0.65, 0.95, 1.0},

  padding = {5, 5, 5, 0},

  scrollbarSize = 14,
  DrawControl = DrawScrollPanel,
  DrawControlPostChildren = function () end,
}

skin.trackbar = {
  TileImage = ":cn:trackbar.png",
  tiles     = {10, 14, 10, 14}, --// tile widths: left,top,right,bottom

  ThumbImage = ":cl:trackbar_thumb.png",
  StepImage  = ":cl:trackbar_step.png",

  hitpadding  = {4, 4, 5, 4},

  DrawControl = DrawTrackbar,
}

skin.treeview = {
  --ImageNode         = ":cl:node.png",
  ImageNodeSelected = ":cl:empty.png",
  tiles = {9, 9, 9, 9},

  ImageExpanded  = ":cl:treeview_node_expanded.png",
  ImageCollapsed = ":cl:treeview_node_collapsed.png",
  ImageHighlight = ":cl:treeview_node_collapsed_highlight.png",
  treeColor = {1,1,1,0.1},

  DrawNode = DrawTreeviewNode,
  DrawNodeTree = DrawTreeviewNodeTree,
}

skin.window = {
  TileImage = ":c:tech_dragwindow.png",
  tiles = {2, 2, 2, 2}, --// tile widths: left,top,right,bottom
  padding = {13, 13, 13, 13},
  hitpadding = {4, 4, 4, 4},

  captionColor = {1, 1, 1, 0.45},

  backgroundColor = {0.1, 0.1, 0.1, 0.7},

  boxes = {
    resize = {-21, -21, -10, -10},
    drag = {0, 0, "100%", 10},
  },

  NCHitTest = NCHitTestWithPadding,
  NCMouseDown = WindowNCMouseDown,
  NCMouseDownPostChildren = WindowNCMouseDownPostChildren,
  noClickThrough = true,

  DrawControl = DrawWindow,
  DrawDragGrip = function() end,
  DrawResizeGrip = DrawResizeGrip,
}

skin.startbox_window = {
  TileImage = ":c:tech_startboxwindow.png",
  tiles = {2, 2, 2, 2}, --// tile widths: left,top,right,bottom
  padding = {4, 4, 4, 4},
  hitpadding = {4, 4, 4, 4},

  captionColor = {1, 1, 1, 0.9},

  backgroundColor = {0.1, 0.1, 0.1, 0.2},

  boxes = {
    resize = {-16, -16, -1, -1},
    drag = {0, 0, "100%", 10},
  },

  NCHitTest = NCHitTestWithPadding,
  NCMouseDown = WindowNCMouseDown,
  NCMouseDownPostChildren = WindowNCMouseDownPostChildren,
  noClickThrough = true,

  DrawControl = DrawWindow,
  DrawDragGrip = function() end,
  DrawResizeGrip = DrawResizeGrip,
}

skin.main_window = {
  TileImage = ":c:tech_mainwindow_cool.png",
  tiles = {64, 256, 64, 256}, --// tile widths: left,top,right,bottom
  padding = {16, 16, 16, 16},
  hitpadding = {4, 4, 4, 4},

  captionColor = {1, 1, 1, 0.45},
  backgroundColor = {0.1, 0.1, 0.1, 0.9},

  boxes = {
    resize = {-21, -21, -10, -10},
    drag = {0, 0, "100%", 10},
  },

  NCHitTest = NCHitTestWithPadding,
  NCMouseDown = WindowNCMouseDown,
  NCMouseDownPostChildren = WindowNCMouseDownPostChildren,
  noClickThrough = true,

  DrawControl = DrawWindow,
  DrawDragGrip = function() end,
  DrawResizeGrip = DrawResizeGrip,
}

skin.main_window_small = {
  TileImage = ":c:tech_mainwindow_cool_small.png",
  tiles = {76, 40, 76, 40}, --// tile widths: left,top,right,bottom
  padding = {13, 13, 13, 13},
  hitpadding = {4, 4, 4, 4},

  captionColor = {1, 1, 1, 0.45},
  backgroundColor = {0.1, 0.1, 0.1, 0.7},

  boxes = {
    resize = {-23, -19, -12, -8},
    drag = {0, 0, "100%", 10},
  },

  NCHitTest = NCHitTestWithPadding,
  NCMouseDown = WindowNCMouseDown,
  NCMouseDownPostChildren = WindowNCMouseDownPostChildren,
  noClickThrough = true,

  DrawControl = DrawWindow,
  DrawDragGrip = function() end,
  DrawResizeGrip = DrawResizeGrip,
}

--[[ skin.tech_mainwindow_very_small = {
  TileImage = ":c:tech_mainwindow_very_small.png",
  tiles = {40, 30, 38, 38}, --// tile widths: left,top,right,bottom
  padding = {10, 6, 10, 6},
  hitpadding = {4, 4, 4, 4},

  captionColor = {1, 1, 1, 0.45},
  backgroundColor = {0.1, 0.1, 0.1, 0.7},

  boxes = {
    resize = {-23, -19, -12, -8},
    drag = {0, 0, "100%", 10},
  },

  NCHitTest = NCHitTestWithPadding,
  NCMouseDown = WindowNCMouseDown,
  NCMouseDownPostChildren = WindowNCMouseDownPostChildren,
  noClickThrough = true,

  DrawControl = DrawWindow,
  DrawDragGrip = function() end,
  DrawResizeGrip = DrawResizeGrip,
} ]]

skin.overlay_window = {
  TileImage = ":c:tech_overlaywindow.png",
  tiles = {2, 2, 2, 2}, --// tile widths: left,top,right,bottom
  padding = {13, 13, 13, 13},
  hitpadding = {4, 4, 4, 4},

  captionColor = {1, 1, 1, 0.45},

  backgroundColor = {0.1, 0.1, 0.1, 0.7},

  boxes = {
    resize = {-21, -21, -10, -10},
    drag = {0, 0, "100%", 10},
  },

  NCHitTest = NCHitTestWithPadding,
  NCMouseDown = WindowNCMouseDown,
  NCMouseDownPostChildren = WindowNCMouseDownPostChildren,

  DrawControl = DrawWindow,
  DrawDragGrip = function() end,
  DrawResizeGrip = DrawResizeGrip,
}

skin.line = {
  TileImage = ":cl:tech_line.png",
  tiles = {0, 0, 0, 0},
  TileImageV = ":cl:tech_line_vert.png",
  tilesV = {0, 0, 0, 0},
  borderColor = {0.4, 0.4, 0.4, 1},
  DrawControl = DrawLine,
}

skin.lineStandOut = {
  TileImage = ":cl:tech_line.png",
  tiles = {0, 0, 0, 0},
  TileImageV = ":cl:tech_line_vert.png",
  tilesV = {0, 0, 0, 0},
  borderColor = {1, 0.2, 0.2, 1},
  DrawControl = DrawLine,
}

skin.tabbar = {
  padding = {3, 1, 1, 0},
}

skin.tabbaritem = {
  -- yes these are reverted, but also a lie (see images), only one is used
  TileImageFG = ":cl:tech_tabbaritem_bk.png",
  TileImageBK = ":cl:tech_tabbaritem_bk.png",
  tiles = {12, 12, 12, 12}, --// tile widths: left,top,right,bottom
  padding = {1, 1, 1, 2},
  -- since it's color multiplication, it's easier to control white color (1, 1, 1) than black color (0, 0, 0) to get desired results
  backgroundColor = {0.3, 0.3, 0.3, 0.5},
  -- actually kill this anyway
  borderColor     = {0, 0, 0, 0},
  focusColor      = {0.5, 0.5, 0.5, 1.0},

  DrawControl = DrawTabBarItem,
}


skin.control = skin.general

-- Keep the original metrics and native text editing while drawing the new surfaces.
skin.general.focusColor = palette.accent
skin.general.borderColor = palette.edge
skin.general.font.font = "fonts/IBMPlexSans-Regular.ttf"
skin.general.font.color = palette.ink
skin.general.font.shadow = false

for _, class in ipairs({"button", "button_small", "option_button", "link_button", "button_simple", "battle_default_button", "combobox_item"}) do
  skin[class].backgroundColor = defaultFill
  skin[class].focusColor = palette.accent
  skin[class].DrawControl = drawFlatButton
end

for _, class in ipairs({"action_button", "positive_button", "negative_button", "ready_button"}) do
  local tint = class == "negative_button" and palette.danger or (class == "action_button" and palette.accent or palette.mint)
  skin[class].backgroundColor = tint
  skin[class].focusColor = tint
  skin[class].DrawControl = drawFlatButton
end

for _, class in ipairs({"window", "main_window", "main_window_small", "overlay_window", "combobox_window"}) do
  skin[class].backgroundColor = palette.panel
  skin[class].borderColor = palette.edge
  skin[class].captionColor = nil
  skin[class].DrawControl = drawFlatWindow
end

for _, class in ipairs({"panel", "panel_light", "overlay_panel", "party_wrapper"}) do
  skin[class].backgroundColor = class == "panel_light" and defaultFill or palette.panel
  skin[class].borderColor = mutedBorder
  skin[class].DrawControl = drawFlatPanel
end

skin.editbox.backgroundColor = palette.card
skin.editbox.focusColor = palette.accent
skin.editbox.borderColor = entryBorder
skin.editbox.cursorColor = palette.accent
skin.editbox.selectionColor = {0.235, 0.776, 0.957, 0.30}
skin.editbox.DrawEntrySurface = drawEntrySurface
skin.textbox.DrawEntrySurface = drawEntrySurface
for _, class in ipairs({"editbox", "textbox"}) do
  skin[class].hintFont.font = skin.general.font.font
  skin[class].hintFont.color = palette.muted
  skin[class].hintFont.shadow = false
end

skin.combobox.backgroundColor = defaultFill
skin.combobox.focusColor = palette.accent
skin.combobox.DrawControl = drawFlatComboBox
skin.checkbox.DrawControl = drawFlatCheckbox
for _, class in ipairs({"scrollpanel", "scrollpanel_borderless", "combobox_scrollpanel"}) do
  skin[class].backgroundColor = {0, 0, 0, 0}
  skin[class].DrawControl = drawFlatScrollPanel
  skin[class].DrawControlPostChildren = function() end
end
skin.progressbar.color = palette.accent
skin.progressbar.backgroundColor = selectedFill
skin.progressbar.DrawControl = drawFlatProgressbar
skin.trackbar.DrawControl = drawFlatTrackbar
skin.imagelistview.colorBK_selected = selectedFill
skin.line.DrawControl = drawFlatLine
skin.line.borderColor = mutedBorder
skin.lineStandOut.DrawControl = drawFlatLine
skin.lineStandOut.borderColor = palette.danger
skin.tabbaritem.backgroundColor = palette.panel
skin.tabbaritem.DrawControl = drawFlatTab

--//=============================================================================
--//

return skin
