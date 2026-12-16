RollFor = RollFor or {}
local m = RollFor

if m.ItemTest then return end

-- Works out who would see the roll window for an item.
local M = {}

local RT = m.Types.RollType

---@param values string[]
local function set( values )
  local result = {}
  for _, value in ipairs( values ) do result[ value ] = true end
  return result
end

-- What each class can learn to use. Anything that isn't in the first list is usable by everyone.
local restricted_types = set( { "Leather", "Mail", "Plate", "Shields", "Librams", "Idols", "Totems",
  "One-Handed Axes", "Two-Handed Axes", "One-Handed Maces", "Two-Handed Maces", "One-Handed Swords", "Two-Handed Swords",
  "Polearms", "Staves", "Daggers", "Fist Weapons", "Bows", "Guns", "Crossbows", "Thrown", "Wands" } )

local usable_types = {
  DRUID = set( { "Leather", "Idols", "One-Handed Maces", "Two-Handed Maces", "Staves", "Daggers", "Fist Weapons" } ),
  HUNTER = set( { "Leather", "Mail", "One-Handed Axes", "Two-Handed Axes", "One-Handed Swords", "Two-Handed Swords", "Polearms",
    "Staves", "Daggers", "Fist Weapons", "Bows", "Guns", "Crossbows", "Thrown" } ),
  MAGE = set( { "One-Handed Swords", "Staves", "Daggers", "Wands" } ),
  PALADIN = set( { "Leather", "Mail", "Plate", "Shields", "Librams", "One-Handed Axes", "Two-Handed Axes", "One-Handed Maces",
    "Two-Handed Maces", "One-Handed Swords", "Two-Handed Swords", "Polearms" } ),
  PRIEST = set( { "One-Handed Maces", "Staves", "Daggers", "Wands" } ),
  ROGUE = set( { "Leather", "One-Handed Maces", "One-Handed Swords", "Daggers", "Fist Weapons", "Bows", "Guns", "Crossbows", "Thrown" } ),
  SHAMAN = set( { "Leather", "Mail", "Shields", "Totems", "One-Handed Axes", "Two-Handed Axes", "One-Handed Maces",
    "Two-Handed Maces", "Staves", "Daggers", "Fist Weapons" } ),
  WARLOCK = set( { "One-Handed Swords", "Staves", "Daggers", "Wands" } ),
  WARRIOR = set( { "Leather", "Mail", "Plate", "Shields", "One-Handed Axes", "Two-Handed Axes", "One-Handed Maces",
    "Two-Handed Maces", "One-Handed Swords", "Two-Handed Swords", "Polearms", "Staves", "Daggers", "Fist Weapons", "Bows",
    "Guns", "Crossbows", "Thrown" } )
}

---@param item ItemInfo
---@param class_token string
function M.can_class_use( item, class_token )
  return not restricted_types[ item.sub_type or "" ] or usable_types[ class_token ][ item.sub_type ] or false
end

---@class ItemTestResult
---@field show boolean
---@field rolls RollType[]
---@field reason string? -- Why it's hidden.

--- The item as a class and spec would get it with the window set to Eligible.
---@param item ItemInfo
---@param class ClassSpecs
---@param spec { name: string, role: PlayerRoleType }
---@param filter PlayerRoleType|"Default" -- Default is what a new character of the class starts with.
---@param my_class_token string
---@return ItemTestResult
function M.evaluate( item, class, spec, filter, my_class_token )
  local role_filter = filter == "Default" and m.PlayerRole.shared_role( class.specs ) or filter
  local class_allowed = not item.classes or m.find( class.name, item.classes ) and true or false

  -- The game itself tells what the player's own class can use, so prefer that to the list above.
  local usable = M.can_class_use( item, class.token )
  if class.token == my_class_token then usable = item.usable end

  local result = m.RollEligibility.decide( {
    mode = "Eligible",
    filter = role_filter,
    main_role = spec.role,
    item = { id = item.id, name = item.name, usable = usable, has_look = item.has_look, role = item.role,
      is_class_book = item.is_class_book },
    class_allowed = class_allowed,
    is_sr_roll = false,
    did_i_sr = false,
    wishlisted = false,
    tmog_enabled = true
  } )

  return {
    show = result.show,
    rolls = result.rolls,
    reason = not result.show and (not class_allowed and "other class" or not usable and "can't use" or role_filter .. " filter") or nil
  }
end

local roll_names = { [ RT.MainSpec ] = "MS", [ RT.OffSpec ] = "OS", [ RT.Transmog ] = "TMOG" }

---@param result ItemTestResult
---@return string
function M.describe( result )
  if not result.show then return m.colors.red( "Hidden: " .. result.reason ) end

  return m.colors.green( table.concat( m.map( result.rolls, function( roll_type ) return roll_names[ roll_type ] end ), " " ) )
end

m.ItemTest = M
return M