RollFor = RollFor or {}
local m = RollFor

if m.PlayerRole then return end

local M = {}

---@alias PlayerRoleType
---| "Melee"
---| "Caster"
---| "Hybrid"

local Role = { Melee = "Melee", Caster = "Caster", Hybrid = "Hybrid" }
M.Role = Role

---@class ClassSpecs
---@field token string -- Not localized, e.g. "WARRIOR".
---@field name PlayerClass
---@field specs { name: string, role: PlayerRoleType }[] -- In the order of the talent tabs.

local function class( name, n1, r1, n2, r2, n3, r3 )
  return { token = string.upper( name ), name = name, specs = { { name = n1, role = r1 }, { name = n2, role = r2 }, { name = n3, role = r3 } } }
end

---@type ClassSpecs[]
M.classes = {
  class( "Druid", "Balance", Role.Caster, "Feral", Role.Melee, "Restoration", Role.Caster ),
  class( "Hunter", "Beast Mastery", Role.Melee, "Marksmanship", Role.Melee, "Survival", Role.Melee ),
  class( "Mage", "Arcane", Role.Caster, "Fire", Role.Caster, "Frost", Role.Caster ),
  class( "Paladin", "Holy", Role.Caster, "Protection", Role.Hybrid, "Retribution", Role.Melee ),
  class( "Priest", "Discipline", Role.Caster, "Holy", Role.Caster, "Shadow", Role.Caster ),
  class( "Rogue", "Assassination", Role.Melee, "Combat", Role.Melee, "Subtlety", Role.Melee ),
  class( "Shaman", "Elemental", Role.Caster, "Enhancement", Role.Melee, "Restoration", Role.Caster ),
  class( "Warlock", "Affliction", Role.Caster, "Demonology", Role.Caster, "Destruction", Role.Caster ),
  class( "Warrior", "Arms", Role.Melee, "Fury", Role.Melee, "Protection", Role.Melee )
}

--- The role that all the talent trees of the class share. Hybrid if they differ.
---@param specs { role: PlayerRoleType }[]
---@return PlayerRoleType
function M.shared_role( specs )
  local role = specs[ 1 ].role
  return role == specs[ 2 ].role and role == specs[ 3 ].role and role or Role.Hybrid
end

---@param api table
---@return ClassSpecs?
local function get_class( api )
  local _, token = api.UnitClass( "player" )
  return m.find( token, M.classes, "token" )
end

---@param api table
---@return PlayerRoleType
function M.class_role( api )
  local my_class = get_class( api )
  return my_class and M.shared_role( my_class.specs ) or Role.Hybrid
end

--- The role of the talent tree with the most points.
---@param api table
---@return PlayerRoleType
function M.spec_role( api )
  local my_class = get_class( api )
  if not my_class or not api.GetTalentTabInfo then return M.class_role( api ) end

  local best_tab, best_points = nil, 0

  for tab = 1, 3 do
    local _, _, points = api.GetTalentTabInfo( tab )

    if points and points > best_points then
      best_tab = tab
      best_points = points
    end
  end

  return best_tab and my_class.specs[ best_tab ].role or M.class_role( api )
end

m.PlayerRole = M
return M