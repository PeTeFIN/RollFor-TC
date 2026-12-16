RollFor = RollFor or {}
local m = RollFor

if m.WishlistPopup then return end

---@type OptionsGuiElements
local e = m.OptionsGuiElements
local blue = m.colors.blue

---@class WishlistPopup
---@field show fun()
---@field hide fun()
---@field toggle fun()

local M = m.Module.new( "WishlistPopup" )

local ROW_HEIGHT = 20
local UNKNOWN_TEXTURE = "Interface\\Icons\\INV_Misc_QuestionMark"
local center_point = { point = "CENTER", relative_point = "CENTER", x = 0, y = 100 }

---@param popup_builder PopupBuilder
---@param item_inspector ItemInspector
---@param wishlist Wishlist
---@param db table
function M.new( popup_builder, item_inspector, wishlist, db )
  local popup
  local rows = {}
  local requested = {}
  local requesting = false

  local function on_drag_stop()
    if not popup then return end

    if m.is_frame_out_of_bounds( popup ) then
      popup:position( db.point or center_point )
      return
    end

    local anchor = popup:get_anchor_point()
    db.point = { point = anchor.point, relative_point = anchor.relative_point, x = anchor.x, y = anchor.y }
  end

  local function create_row( parent, index )
    local row = m.api.CreateFrame( "Button", nil, parent )
    row:SetHeight( ROW_HEIGHT )
    row:SetWidth( 240 )
    row:SetPoint( "TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * ROW_HEIGHT )

    row.icon = row:CreateTexture( nil, "ARTWORK" )
    row.icon:SetWidth( 16 )
    row.icon:SetHeight( 16 )
    row.icon:SetPoint( "LEFT", 2, 0 )

    row.text = row:CreateFontString( nil, "ARTWORK", "GameFontNormalSmall" )
    row.text:SetPoint( "LEFT", row.icon, "RIGHT", 6, 0 )
    row.text:SetWidth( 190 )
    row.text:SetHeight( ROW_HEIGHT )
    row.text:SetJustifyH( "LEFT" )

    row.remove = m.GuiElements.tiny_button( row, "X", "Remove from wishlist" )
    row.remove:SetPoint( "RIGHT", -4, 0 )
    row.remove:SetScript( "OnClick", function()
      m.api.GameTooltip:Hide()
      wishlist.remove( row.item_id )
    end )

    row:SetScript( "OnEnter", function()
      m.api.GameTooltip:SetOwner( row, "ANCHOR_RIGHT" )
      m.set_game_tooltip_with_item_id( row.item_id )
      m.api.GameTooltip:Show()
    end )

    row:SetScript( "OnLeave", function() m.api.GameTooltip:Hide() end )

    return row
  end

  local refresh

  --- Asks the server once for each item the game doesn't know yet, one at a time, because an imported list can be long.
  local function request( item_id )
    if requesting or requested[ item_id ] then return end
    requested[ item_id ] = true
    requesting = true

    item_inspector.with_item( item_id, function()
      requesting = false
      refresh()
    end )
  end

  refresh = function()
    if not popup or not popup:IsVisible() then return end

    local items = wishlist.get_items()
    local count = m.getn( items )

    for i, item in ipairs( items ) do
      local row = rows[ i ] or create_row( popup.content, i )
      rows[ i ] = row
      row.item_id = item.id

      local quality, texture = m.get_item_quality_and_texture( m.api, item.id )
      row.icon:SetTexture( texture or UNKNOWN_TEXTURE )
      row.text:SetText( quality and m.colorize_item_by_quality( item.name, quality ) or item.name )
      row:Show()

      if not quality then request( item.id ) end
    end

    for i = count + 1, m.getn( rows ) do rows[ i ]:Hide() end

    if count == 0 then popup.empty:Show() else popup.empty:Hide() end

    popup.scroll:UpdateScrollChildRect()
    popup.scroll:scroll( 0 )
  end

  local function create_popup()
    local frame = popup_builder
        :name( "RollForWishlistFrame" )
        :width( 280 )
        :height( 350 )
        :point( db.point or center_point )
        :bg_file( "Interface/Buttons/WHITE8x8" )
        :sound()
        :movable()
        :on_drag_stop( on_drag_stop )
        :esc()
        :self_centered_anchor()
        :build()

    if not m.classic then
      frame:backdrop_color( 0, 0, 0, .85 )
      frame:border_color( .2, .2, .2, 1 )
    end

    m.GuiElements.titlebar( frame, blue( "RollFor Wishlist" ) )

    local label = frame:CreateFontString( nil, "ARTWORK", "GameFontNormalSmall" )
    label:SetPoint( "TOPLEFT", 14, -36 )
    label:SetTextColor( 1, 1, 1 )
    label:SetText( "Add item IDs:" )

    local input = m.api.CreateFrame( "EditBox", nil, frame )
    e.create_backdrop( input, nil, true )
    input:SetTextInsets( 5, 5, 5, 5 )
    input:SetWidth( 110 )
    input:SetHeight( 18 )
    input:SetPoint( "LEFT", label, "RIGHT", 8, 0 )
    input:SetFontObject( "GameFontNormal" )
    input:SetAutoFocus( false )
    input:SetScript( "OnEscapePressed", function() input:ClearFocus() end )

    local function add_input()
      for _, id in ipairs( m.Wishlist.parse_item_ids( input:GetText() ) ) do wishlist.add( id ) end
      input:SetText( "" )
      input:ClearFocus()
    end

    input:SetScript( "OnEnterPressed", add_input )

    local add_button = m.GuiElements.tiny_button( frame, "+", "Add to wishlist", "#40E640" )
    add_button:SetPoint( "LEFT", input, "RIGHT", 6, 0 )
    add_button:SetScript( "OnClick", add_input )

    local hint = frame:CreateFontString( nil, "ARTWORK", "GameFontNormalSmall" )
    hint:SetPoint( "BOTTOM", 0, 40 )
    hint:SetTextColor( .6, .6, .6 )
    hint:SetText( "Alt-click an item link in chat or type\n/rfwl <item link> to add or remove it." )

    frame.scroll = e.create_scroll_frame( frame )
    frame.scroll:SetPoint( "TOPLEFT", 14, -60 )
    frame.scroll:SetPoint( "BOTTOMRIGHT", -14, 72 )

    local import_button = m.api.CreateFrame( "Button", nil, frame, "UIPanelButtonTemplate" )
    import_button:SetWidth( 150 )
    import_button:SetHeight( 20 )
    import_button:SetPoint( "BOTTOM", 0, 14 )
    import_button:SetText( "Import from Atlas" )
    import_button:SetScript( "OnClick", wishlist.import )
    frame.content = e.create_scroll_child( frame.scroll )

    frame.empty = frame:CreateFontString( nil, "ARTWORK", "GameFontNormalSmall" )
    frame.empty:SetPoint( "CENTER", 0, 0 )
    frame.empty:SetTextColor( .6, .6, .6 )
    frame.empty:SetText( "Your wishlist is empty." )

    return frame
  end

  local function show()
    if not popup then popup = create_popup() end
    popup:Show()
    refresh()
  end

  local function hide()
    if popup then popup:Hide() end
  end

  local function toggle()
    if popup and popup:IsVisible() then hide() else show() end
  end

  wishlist.subscribe( refresh )

  ---@type WishlistPopup
  return {
    show = show,
    hide = hide,
    toggle = toggle
  }
end

m.WishlistPopup = M
return M
