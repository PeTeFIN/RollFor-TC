RollFor = RollFor or {}
local m = RollFor

if m.Professions then return end

local M = {}

--- Does the player have the profession at any skill level?
---@param api table
---@param name string -- E.g. "Tailoring".
---@return boolean
function M.has( api, name )
  -- The skill list leaves out the skills under collapsed headers, so look in the spellbook too.
  for i = 1, api.GetNumSkillLines and api.GetNumSkillLines() or 0 do
    local skill_name, is_header = api.GetSkillLineInfo( i )
    if skill_name == name and not is_header then return true end
  end

  if not api.GetSpellName then return false end

  local i = 1
  local spell_name = api.GetSpellName( i, "spell" )

  while spell_name do
    if spell_name == name then return true end
    i = i + 1
    spell_name = api.GetSpellName( i, "spell" )
  end

  return false
end

m.Professions = M
return M
