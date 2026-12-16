RollFor = RollFor or {}
local m = RollFor

if m.Wishlist then return end

local M = {}

local info = m.pretty_print
local hl = m.colors.hl

---@class Wishlist
---@field contains fun( item_id: number ): boolean
---@field add fun( item_id: number )
---@field remove fun( item_id: number )
---@field toggle fun( item_id: number )
---@field get_items fun(): { id: number, name: string }[]
---@field import fun()
---@field on_command fun( args: string ): boolean
---@field subscribe fun( callback: fun() )

--- Finds the item ids in item links, database urls (?item=123) or a list of numbers.
---@param text string
---@return number[]
function M.parse_item_ids( text )
  local result = {}

  for id in string.gmatch( text or "", "item[:=](%d+)" ) do
    table.insert( result, tonumber( id ) )
  end

  if m.getn( result ) == 0 then
    if string.find( text or "", "[^%d%s,;]" ) then return result end
    for id in string.gmatch( text or "", "(%d+)" ) do table.insert( result, tonumber( id ) ) end
  end

  return result
end

-- The saved variables of the addons with a wishlist. They're all loaded while the addon is enabled.
local wishlist_addons = {
  { name = "Atlas-CFM", variable = "AtlasCFMCharDB" },
  { name = "Atlas-TW", variable = "AtlasTWCharDB" },
  { name = "AtlasLoot", variable = "AtlasLootCharDB" }
}

--- Atlas-CFM and Atlas-TW save { id = 123, type = "item" }, AtlasLoot saves { 123, ... }.
--- The lists can also have spells and enchants, which can't be rolled for.
local function get_wishlisted_item_id( entry )
  if type( entry ) ~= "table" or entry.type and entry.type ~= "item" then return end

  local id = tonumber( entry.id or entry[ 1 ] )
  return id and id > 0 and id or nil
end

---@param api table
---@return { name: string, ids: number[] }[] -- Only the addons that are loaded.
function M.get_external_wishlists( api )
  local result = {}

  for _, addon in ipairs( wishlist_addons ) do
    local saved = api[ addon.variable ]

    if type( saved ) == "table" then
      local ids = {}

      for _, entry in pairs( type( saved.WishList ) == "table" and saved.WishList or {} ) do
        local id = get_wishlisted_item_id( entry )
        if id then table.insert( ids, id ) end
      end

      table.insert( result, { name = addon.name, ids = ids } )
    end
  end

  return result
end

---@param api table
---@param db table -- Saved per character.
function M.new( api, db )
  db.items = db.items or {}
  local callbacks = {}

  local function notify()
    for _, callback in ipairs( callbacks ) do callback() end
  end

  local function display_name( item_id )
    local quality = m.get_item_quality_and_texture( api, item_id )
    return quality and m.fetch_item_link( item_id, quality ) or hl( string.format( "item #%s", item_id ) )
  end

  local function contains( item_id )
    return db.items[ item_id ] and true or false
  end

  local function save( item_id )
    db.items[ item_id ] = api.GetItemInfo( item_id ) or true
  end

  local function add( item_id )
    if contains( item_id ) then return end
    save( item_id )
    info( string.format( "%s added to your wishlist.", display_name( item_id ) ) )
    notify()
  end

  local function remove( item_id )
    if not contains( item_id ) then return end
    db.items[ item_id ] = nil
    info( string.format( "%s removed from your wishlist.", display_name( item_id ) ) )
    notify()
  end

  local function toggle( item_id )
    if contains( item_id ) then remove( item_id ) else add( item_id ) end
  end

  local function get_items()
    local result = {}

    for id, saved_name in pairs( db.items ) do
      local name = api.GetItemInfo( id ) or type( saved_name ) == "string" and saved_name or string.format( "Item #%s", id )
      table.insert( result, { id = id, name = name } )
    end

    table.sort( result, function( a, b )
      if a.name == b.name then return a.id < b.id end
      return a.name < b.name
    end )

    return result
  end

  --- Adds the wishlists of other addons. Nothing is removed from either list.
  local function import()
    local lists = M.get_external_wishlists( api )

    if m.getn( lists ) == 0 then
      info( "No wishlist found. Enable Atlas-CFM, Atlas-TW or AtlasLoot to import from it." )
      return
    end

    for _, list in ipairs( lists ) do
      local added = 0

      for _, id in ipairs( list.ids ) do
        if not contains( id ) then
          save( id )
          added = added + 1
        end
      end

      info( string.format( "%s: %s of %s wishlist items added.", list.name, hl( added ), m.getn( list.ids ) ) )
    end

    notify()
  end

  --- Returns false if there was no item in the text.
  local function on_command( args )
    local ids = M.parse_item_ids( args )
    for _, id in ipairs( ids ) do toggle( id ) end

    return m.getn( ids ) > 0
  end

  local function subscribe( callback )
    table.insert( callbacks, callback )
  end

  ---@type Wishlist
  return {
    contains = contains,
    add = add,
    remove = remove,
    toggle = toggle,
    get_items = get_items,
    import = import,
    on_command = on_command,
    subscribe = subscribe
  }
end

--- Alt-click an item link in chat to add it to or remove it from the wishlist.
---@param api table
---@param wishlist Wishlist
---@param on_link_clicked fun( item_id: number ) -- For any other click.
function M.hook_chat_links( api, wishlist, on_link_clicked )
  local original = api.SetItemRef
  if not original then return end

  api.SetItemRef = function( link, text, button )
    local item_id = tonumber( string.match( link or "", "^item:(%d+)" ) or nil )

    if item_id and api.IsAltKeyDown() then
      wishlist.toggle( item_id )
      return
    end

    if item_id then on_link_clicked( item_id ) end

    return original( link, text, button )
  end
end

m.Wishlist = M
return M
