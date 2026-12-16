RollFor = RollFor or {}
local m = RollFor

if m.RollEligibility then return end

local M = {}

local getn = m.getn
local RT = m.Types.RollType

---@param role PlayerRoleType
---@param item_role ItemRole
local function fits( role, item_role )
  return role == "Hybrid" or item_role == "Both" or item_role == "Neutral" or item_role == role
end

---@class RollEligibilityInput
---@field mode "Eligible"|"Wishlist"|"Always"
---@field filter PlayerRoleType -- Which items to show.
---@field main_role PlayerRoleType -- Which items are main-spec items.
---@field item ItemInfo? -- nil if the game doesn't know the item.
---@field class_allowed boolean
---@field is_sr_roll boolean
---@field did_i_sr boolean
---@field wishlisted boolean
---@field tmog_enabled boolean

--- Decides if the roll window shows and what can be rolled.
---@param data RollEligibilityInput
---@return { show: boolean, rolls: RollType[] }
function M.decide( data )
  local rolls = {}
  local always = data.mode == "Always"

  if data.is_sr_roll then
    if data.did_i_sr then table.insert( rolls, RT.SoftRes ) end
    return { show = always or data.did_i_sr, rolls = rolls }
  end

  local item = data.item

  if data.class_allowed then
    -- The player asked for wishlisted items and nothing is known about unknown items, so don't limit those.
    local unrestricted = data.wishlisted or not item

    if unrestricted or item.usable then
      if unrestricted or fits( data.main_role, item.role ) then table.insert( rolls, RT.MainSpec ) end
      table.insert( rolls, RT.OffSpec )
      if data.tmog_enabled and (not item or item.usable and item.has_look) then table.insert( rolls, RT.Transmog ) end
    end
  end

  -- Other classes can only roll OS for a class book.
  if not data.class_allowed and item and item.is_class_book then table.insert( rolls, RT.OffSpec ) end

  if always then return { show = true, rolls = rolls } end
  if getn( rolls ) == 0 then return { show = false, rolls = rolls } end
  if data.wishlisted then return { show = true, rolls = rolls } end
  if data.mode == "Wishlist" then return { show = false, rolls = rolls } end

  return { show = not item or fits( data.filter, item.role ), rolls = rolls }
end

m.RollEligibility = M
return M
