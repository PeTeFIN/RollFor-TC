RollFor = RollFor or {}
local m = RollFor

if m.ItemInspector then return end

local M = {}

local getn = m.getn
local RETRY_INTERVAL = 0.2
local MAX_RETRIES = 10

---@class ItemInfo
---@field id number
---@field name string
---@field usable boolean
---@field has_look boolean
---@field equip_loc string?
---@field sub_type string?
---@field classes PlayerClass[]?
---@field profession string? -- Only for recipes.
---@field is_class_book boolean?
---@field role ItemRole

---@class ItemInspector
---@field inspect fun( item_id: number ): ItemInfo?
---@field with_item fun( item_id: number, callback: fun( info: ItemInfo? ) )

---@param api table
---@param ace_timer AceTimer
---@param tooltip_reader TooltipReader
function M.new( api, ace_timer, tooltip_reader )
  --- Returns nil if the game doesn't know the item yet.
  local function inspect( item_id )
    local name = api.GetItemInfo( item_id )
    if not name then return end

    local lines = tooltip_reader.get_item_lines( item_id )
    if getn( lines ) == 0 then return end

    if m.get_item_type( api, item_id ) == "Recipe" then
      local recipe_lines = m.ItemClassifier.get_recipe_lines( lines )
      local profession = m.ItemClassifier.get_profession( recipe_lines )

      -- Books that teach a class spell are recipes too, but they have a class instead of a profession.
      local book_classes = not profession and m.ItemClassifier.get_classes( lines ) or nil

      if profession or book_classes then
        -- A red requirement is fine here, because the skill or level can still be raised.
        local is_known = m.ItemClassifier.is_known( lines, api.ITEM_SPELL_KNOWN or "Already known" )

        ---@type ItemInfo
        return {
          id = item_id,
          name = name,
          usable = not is_known and (not profession or m.Professions.has( api, profession )),
          has_look = false,
          classes = book_classes or m.ItemClassifier.get_classes( recipe_lines ),
          profession = profession,
          is_class_book = book_classes and true or false,
          role = m.ItemClassifier.Role.Neutral
        }
      end
    end

    local equip_loc = m.get_item_equip_loc( api, item_id )

    ---@type ItemInfo
    return {
      id = item_id,
      name = name,
      usable = m.ItemClassifier.is_usable( lines ),
      has_look = m.ItemClassifier.has_look( equip_loc ),
      equip_loc = equip_loc,
      sub_type = m.get_item_sub_type( api, item_id ),
      classes = m.ItemClassifier.get_classes( lines ),
      role = m.ItemClassifier.get_role( lines )
    }
  end

  --- Calls back at once if the item is known. Otherwise asks the server for it first.
  --- The callback gets nil if the server didn't answer in time.
  local function with_item( item_id, callback )
    local info = inspect( item_id )

    if info then
      callback( info )
      return
    end

    tooltip_reader.get_item_lines( item_id ) -- Setting the tooltip makes the game query the item.
    local retries = 0

    local function retry()
      retries = retries + 1
      local result = inspect( item_id )

      if result or retries >= MAX_RETRIES then
        callback( result )
      else
        ace_timer.ScheduleTimer( M, retry, RETRY_INTERVAL )
      end
    end

    ace_timer.ScheduleTimer( M, retry, RETRY_INTERVAL )
  end

  ---@type ItemInspector
  return {
    inspect = inspect,
    with_item = with_item
  }
end

m.ItemInspector = M
return M
