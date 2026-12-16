RollFor = RollFor or {}
local m = RollFor

if m.ItemTestPopup then return end

---@type OptionsGuiElements
local e = m.OptionsGuiElements
local getn = m.getn
local blue, grey, white, hl = m.colors.blue, m.colors.grey, m.colors.white, m.colors.hl

---@class ItemTestPopup
---@field toggle fun()
---@field on_command fun( args: string )
---@field on_link_clicked fun( item_id: number )

local M = m.Module.new( "ItemTestPopup" )

local ROW_HEIGHT = 30
local CLASS_WIDTH = 70
local SPEC_WIDTH = 125
local UNKNOWN_TEXTURE = "Interface\\Icons\\INV_Misc_QuestionMark"
local center_point = { point = "CENTER", relative_point = "CENTER", x = 0, y = 50 }

---@param popup_builder PopupBuilder
---@param item_inspector ItemInspector
---@param client Client
---@param db table
function M.new( popup_builder, item_inspector, client, db )
  local popup
  local item_ids = {}
  local current = 0
  local filter = "Default"

  local function on_drag_stop()
    if not popup then return end

    if m.is_frame_out_of_bounds( popup ) then
      popup:position( db.point or center_point )
      return
    end

    local anchor = popup:get_anchor_point()
    db.point = { point = anchor.point, relative_point = anchor.relative_point, x = anchor.x, y = anchor.y }
  end

  local function text( parent, x, y, width )
    local result = parent:CreateFontString( nil, "ARTWORK", "GameFontNormalSmall" )
    result:SetPoint( "TOPLEFT", x, y )
    result:SetWidth( width )
    result:SetJustifyH( "LEFT" )
    result:SetTextColor( 1, 1, 1 )
    return result
  end

  ---@param item ItemInfo?
  local function show_item( item )
    local id = item_ids[ current ]
    local quality, texture = m.get_item_quality_and_texture( m.api, id )

    popup.icon:SetTexture( texture or UNKNOWN_TEXTURE )
    popup.item_name:SetText( item and m.colorize_item_by_quality( item.name, quality or 1 ) or grey( string.format( "Item #%s", id ) ) )
    popup.item = item

    if not item then
      popup.item_role:SetText( "The game doesn't know this item yet." )
    elseif item.is_class_book then
      popup.item_role:SetText( string.format( "%s book, other classes can only roll OS", hl( table.concat( item.classes, ", " ) ) ) )
    elseif item.profession then
      popup.item_role:SetText( string.format( "%s recipe, others also need the profession", hl( item.profession ) ) )
    else
      popup.item_role:SetText( string.format( "Counts as: %s", hl( item.role ) ) )
    end

    local _, my_class_token = m.api.UnitClass( "player" )

    for i, class in ipairs( m.PlayerRole.classes ) do
      for j, spec in ipairs( class.specs ) do
        popup.cells[ i ][ j ]:SetText( item and m.ItemTest.describe( m.ItemTest.evaluate( item, class, spec, filter, my_class_token ) ) or "" )
      end
    end
  end

  local function refresh()
    if not popup or not popup:IsVisible() then return end
    popup.page:SetText( string.format( "%s/%s", current, getn( item_ids ) ) )

    if current == 0 then
      popup.item = nil
      popup.icon:SetTexture( UNKNOWN_TEXTURE )
      popup.item_name:SetText( "Click an item link in chat to test it." )
      popup.item_role:SetText( string.format( "Or type %s", hl( "/rftest <item links>" ) ) )
      return
    end

    local id = item_ids[ current ]
    show_item( item_inspector.inspect( id ) )

    if not popup.item then
      item_inspector.with_item( id, function( item )
        if item and item_ids[ current ] == id then show_item( item ) end
      end )
    end
  end

  local function turn_page( step )
    local count = getn( item_ids )
    if count == 0 then return end

    current = current + step
    if current < 1 then current = count end
    if current > count then current = 1 end
    refresh()
  end

  local function test_popup()
    local item = popup.item
    if not item then return end

    local quality, texture = m.get_item_quality_and_texture( m.api, item.id )

    client.test( {
      id = item.id,
      name = item.name,
      link = m.fetch_item_link( item.id, quality ),
      quality = quality,
      texture = texture,
      classes = item.classes
    } )
  end

  local function create_popup()
    local frame = popup_builder
        :name( "RollForItemTestFrame" )
        :width( CLASS_WIDTH + 3 * SPEC_WIDTH + 28 )
        :height( getn( m.PlayerRole.classes ) * ROW_HEIGHT + 124 )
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

    m.GuiElements.titlebar( frame, blue( "RollFor Item Test" ) )

    local icon = m.api.CreateFrame( "Button", nil, frame )
    icon:SetWidth( 28 )
    icon:SetHeight( 28 )
    icon:SetPoint( "TOPLEFT", 14, -34 )
    frame.icon = icon:CreateTexture( nil, "ARTWORK" )
    frame.icon:SetAllPoints( icon )

    icon:SetScript( "OnEnter", function()
      if current == 0 then return end
      m.api.GameTooltip:SetOwner( icon, "ANCHOR_RIGHT" )
      m.set_game_tooltip_with_item_id( item_ids[ current ] )
      m.api.GameTooltip:Show()
    end )
    icon:SetScript( "OnLeave", function() m.api.GameTooltip:Hide() end )

    frame.item_name = text( frame, 50, -36, 280 )
    frame.item_role = text( frame, 50, -50, 280 )

    local next_button = m.GuiElements.tiny_button( frame, ">", "Next item", "#209FF9" )
    next_button:SetPoint( "TOPRIGHT", -14, -38 )
    next_button:SetScript( "OnClick", function() turn_page( 1 ) end )

    frame.page = frame:CreateFontString( nil, "ARTWORK", "GameFontNormalSmall" )
    frame.page:SetPoint( "RIGHT", next_button, "LEFT", -6, 0 )
    frame.page:SetTextColor( 1, 1, 1 )

    local previous_button = m.GuiElements.tiny_button( frame, "<", "Previous item", "#209FF9" )
    previous_button:SetPoint( "RIGHT", frame.page, "LEFT", -6, 0 )
    previous_button:SetScript( "OnClick", function() turn_page( -1 ) end )

    local _, my_class_token = m.api.UnitClass( "player" )
    frame.cells = {}

    for i, class in ipairs( m.PlayerRole.classes ) do
      local y = -72 - (i - 1) * ROW_HEIGHT
      local name = text( frame, 14, y, CLASS_WIDTH )
      name:SetText( m.colorize_player_by_class( class.name, class.name ) .. (class.token == my_class_token and " *" or "") )
      frame.cells[ i ] = {}

      for j, spec in ipairs( class.specs ) do
        local x = 14 + CLASS_WIDTH + (j - 1) * SPEC_WIDTH
        text( frame, x, y, SPEC_WIDTH ):SetText( white( spec.name ) )
        frame.cells[ i ][ j ] = text( frame, x, y - 12, SPEC_WIDTH )
      end
    end

    local label = frame:CreateFontString( nil, "ARTWORK", "GameFontNormalSmall" )
    label:SetPoint( "BOTTOMLEFT", 14, 18 )
    label:SetTextColor( 1, 1, 1 )
    label:SetText( "Filter:" )

    frame.filter = e.dropdown_input( frame, {
      { text = "Default", value = "Default" },
      { text = "Melee",   value = "Melee" },
      { text = "Caster",  value = "Caster" },
      { text = "Hybrid",  value = "Hybrid" }
    }, filter, function( value, label_text )
      filter = value
      frame.filter.label:SetText( label_text )
      refresh()
    end )
    frame.filter:SetPoint( "LEFT", label, "RIGHT", 8, 0 )

    local test_button = m.api.CreateFrame( "Button", nil, frame, "UIPanelButtonTemplate" )
    test_button:SetWidth( 150 )
    test_button:SetHeight( 20 )
    test_button:SetPoint( "BOTTOMRIGHT", -14, 14 )
    test_button:SetText( "Show my roll window" )
    test_button:SetScript( "OnClick", test_popup )

    return frame
  end

  local function show()
    if not popup then popup = create_popup() end
    popup:Show()
    refresh()
  end

  local function add( ids )
    for _, id in ipairs( ids ) do
      local existing

      for i, item_id in ipairs( item_ids ) do
        if item_id == id then existing = i end
      end

      if not existing then table.insert( item_ids, id ) end
      current = existing or getn( item_ids )
    end
  end

  local function toggle()
    if popup and popup:IsVisible() then popup:Hide() else show() end
  end

  local function on_command( args )
    local ids = m.Wishlist.parse_item_ids( args )

    if getn( ids ) == 0 then
      toggle()
      return
    end

    add( ids )
    show()
  end

  --- While the window is open, clicking an item link in chat tests that item.
  local function on_link_clicked( item_id )
    if not popup or not popup:IsVisible() then return end
    add( { item_id } )
    refresh()
  end

  ---@type ItemTestPopup
  return {
    toggle = toggle,
    on_command = on_command,
    on_link_clicked = on_link_clicked
  }
end

m.ItemTestPopup = M
return M
