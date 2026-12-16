RollFor = RollFor or {}
local m = RollFor

if m.ItemClassifier then return end

local M = {}

local getn = m.getn

---@alias ItemRole
---| "Melee"
---| "Caster"
---| "Both"
---| "Neutral"

local Role = { Melee = "Melee", Caster = "Caster", Both = "Both", Neutral = "Neutral" }
M.Role = Role

-- All patterns are matched against lowercase text.

-- These lines say nothing about the role.
local ignored_patterns = {
  "^%(%d+%) set:",
  "^set:",
  "^\"",
  "spells and attacks",
  "attacks and spells",
  "attack and casting speed"
}

local caster_patterns = {
  "spell damage",
  "spell power",
  "spell hit",
  "spell crit",
  "spell penetration",
  "spell targets",
  "magical spells",
  "damage done by %a+ spells",
  "damage and healing",
  "healing done",
  "healing spells",
  "with spells",
  "with all spells"
}

local melee_patterns = {
  "attack power",
  "chance to get a critical strike",
  "chance to hit",
  "chance to dodge",
  "chance to parry",
  "armor penetration",
  "opponent's armor",
  "target's armor",
  "^equip: increased .+ %+%d+"
}

-- Only used if none of the above is found.
local weak_caster_patterns = {
  "^%+%d+ intellect",
  "^%+%d+ spirit",
  "mana every 5",
  "mana per 5",
  "while casting"
}

local weak_melee_patterns = {
  "^%+%d+ strength",
  "^%+%d+ agility",
  "^chance on hit:"
}

local caster_item_types = { [ "wand" ] = true }
local melee_item_types = { [ "bow" ] = true, [ "crossbow" ] = true, [ "gun" ] = true, [ "thrown" ] = true }

local function matches( text, patterns )
  for _, pattern in ipairs( patterns ) do
    if string.find( text, pattern ) then return true end
  end

  return false
end

local function to_role( caster, melee )
  if caster and melee then return Role.Both end
  if caster then return Role.Caster end
  if melee then return Role.Melee end
end

---@class TooltipLine
---@field left string?
---@field right string?
---@field red boolean

--- Spell damage/healing makes it a caster item, attack power and other physical stats make it a melee item.
---@param lines TooltipLine[]
---@return ItemRole
function M.get_role( lines )
  local caster, melee, weak_caster, weak_melee = false, false, false, false

  -- The first line is the item name, e.g. "Orb of Spell Power".
  for i = 2, getn( lines ) do
    local left = string.lower( lines[ i ].left or "" )
    local right = string.lower( lines[ i ].right or "" )

    if caster_item_types[ right ] or caster_item_types[ left ] then weak_caster = true end
    if melee_item_types[ right ] or melee_item_types[ left ] then weak_melee = true end

    if not matches( left, ignored_patterns ) then
      if matches( left, caster_patterns ) then
        caster = true
        if string.find( left, "attack power", 1, true ) then melee = true end
      elseif matches( left, melee_patterns ) then
        melee = true
      end

      if matches( left, weak_caster_patterns ) then weak_caster = true end
      if matches( left, weak_melee_patterns ) then weak_melee = true end
    end
  end

  local weak_role = to_role( weak_caster, weak_melee )
  return to_role( caster, melee ) or weak_role == Role.Both and Role.Neutral or weak_role or Role.Neutral
end

--- The game shows every unmet requirement (class, armor type, weapon skill, level) in red.
---@param lines TooltipLine[]
function M.is_usable( lines )
  for _, line in ipairs( lines ) do
    if line.red then return false end
  end

  return true
end

--- The classes of "Classes: Priest, Mage".
---@param lines TooltipLine[]
---@return PlayerClass[]? -- nil if there's no restriction
function M.get_classes( lines )
  for _, line in ipairs( lines ) do
    local classes = string.match( line.left or "", "^Classes: (.+)" )

    if classes then
      local result = {}
      for class in string.gmatch( classes, "([^, ]+)" ) do table.insert( result, class ) end
      return result
    end
  end
end

--- The lines of the recipe itself. The item that it makes follows after "Use: Teaches you...".
---@param lines TooltipLine[]
---@return TooltipLine[]
function M.get_recipe_lines( lines )
  local result = {}

  for _, line in ipairs( lines ) do
    if string.find( line.left or "", "^Use:" ) then return result end
    table.insert( result, line )
  end

  return result
end

--- "Requires Tailoring (300)" -> "Tailoring"
---@param recipe_lines TooltipLine[]
---@return string?
function M.get_profession( recipe_lines )
  for _, line in ipairs( recipe_lines ) do
    local profession = string.match( line.left or "", "^Requires (.+) %(%d+%)" )
    if profession then return profession end
  end
end

---@param lines TooltipLine[]
---@param known_text string -- "Already known"
function M.is_known( lines, known_text )
  for _, line in ipairs( lines ) do
    if line.left == known_text then return true end
  end

  return false
end

local not_worn = { [ "" ] = true, INVTYPE_BAG = true, INVTYPE_QUIVER = true, INVTYPE_AMMO = true }
local invisible = { INVTYPE_NECK = true, INVTYPE_FINGER = true, INVTYPE_TRINKET = true, INVTYPE_RELIC = true }

--- Can the item be collected for its looks?
---@param equip_loc string?
function M.has_look( equip_loc )
  local loc = equip_loc or ""
  return not not_worn[ loc ] and not invisible[ loc ]
end

m.ItemClassifier = M
return M
