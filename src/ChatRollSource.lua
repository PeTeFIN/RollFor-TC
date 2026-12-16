RollFor = RollFor or {}
local m = RollFor

if m.ChatRollSource then return end

-- Follows the rolls of master looters whose RollFor doesn't send the roll data (e.g. the original RollFor).
-- It reads their chat announcements and the roll results and passes them to the client as if they were sent by the addon.
local M = {}

local getn = m.getn
local RT = m.Types.RollType
local RS = m.Types.RollingStrategy

-- The time to wait for the addon data before falling back to the chat.
local START_DELAY = 1
local LINK = "(|c%x%x%x%x%x%x%x%x|Hitem:.-|h%[.-%]|h|r)"
local UNKNOWN_TEXTURE = "Interface\\Icons\\INV_Misc_QuestionMark"

--- "A, B [2 rolls] (+10) and C"
---@return { name: string, rolls: number }[]
function M.parse_players( text )
  local result = {}
  local list = string.gsub( text, " and ", ", " ) .. ", "

  for entry in string.gmatch( list, "(.-), " ) do
    local name = string.match( entry, "^%s*(%S+)" )
    local rolls = tonumber( string.match( entry, "%[(%d+) rolls%]" ) or 1 )
    if name then table.insert( result, { name = name, rolls = rolls } ) end
  end

  return result
end

---@return { link: string, count: number, sr_players: table, ms: number?, os: number?, tmog: number? }?
function M.parse_start( text )
  local count, link, rest = string.match( text, "^Roll for (%d*)x?" .. LINK .. ":%s*(.*)$" )
  if not link then return end

  rest = string.gsub( rest, "%.%s%d+ top rolls win%.$", "" )
  local sr = string.match( rest, "^SR by (.+)$" )
  local has_thresholds = string.find( rest, "(MS)", 1, true )

  return {
    link = link,
    count = tonumber( count ) or 1,
    sr_players = sr and M.parse_players( sr ) or {},
    ms = tonumber( string.match( rest, "/roll (%d+) ?%(MS%)" ) or nil ),
    os = tonumber( string.match( rest, "/roll (%d+) ?%(OS%)" ) or nil ),
    -- No transmog in the regular message means that it's disabled.
    tmog = tonumber( string.match( rest, "/roll (%d+) ?%(TMOG%)" ) or has_thresholds and 0 or nil )
  }
end

local roll_type_suffixes = { [ " (OS)" ] = RT.OffSpec, [ " (TMOG)" ] = RT.Transmog, [ " (SR)" ] = RT.SoftRes }

---@return { link: string, players: table, roll: number, roll_type: RollType }?
function M.parse_top_roll( text )
  local names, roll, link, suffix = string.match( text, "^(.-) r?e?%-?rolled the .-highest %((.-)%) for " .. LINK .. "(.*)%.$" )
  if not link then return end

  return {
    link = link,
    players = M.parse_players( names ),
    roll = tonumber( string.match( roll, "(%d+)$" ) or nil ),
    roll_type = roll_type_suffixes[ suffix ] or RT.MainSpec
  }
end

---@class ChatRollSource
---@field on_chat_message fun( text: string, sender: string )
---@field on_roll fun( player_name: string, roll: number, min: number, max: number )

---@param ace_timer AceTimer
---@param player_info PlayerInfo
---@param group_roster GroupRoster
---@param config Config
---@param client Client
function M.new( ace_timer, player_info, group_roster, config, client )
  local active

  local function add_class( players )
    for _, player in ipairs( players ) do
      local group_player = group_roster.find_player( player.name )
      player.class = group_player and group_player.class
    end

    return players
  end

  -- Until we know that the addon data isn't coming, the commands are queued.
  local function send( command, data )
    if active.queue then
      table.insert( active.queue, { command = command, data = data } )
    else
      client.on_command( command, data )
    end
  end

  local function quality_of( link )
    local color = string.lower( string.sub( link, 1, 10 ) )

    for quality = 0, 5 do
      local quality_color = m.api.ITEM_QUALITY_COLORS[ quality ]
      if quality_color and string.lower( quality_color.hex ) == color then return quality end
    end

    return 1
  end

  local function start( data, sender )
    local item_id = m.ItemUtils.get_item_id( data.link )
    if not item_id then return end

    local is_sr_roll = getn( data.sr_players ) > 0
    local sr_players = add_class( data.sr_players )

    local roll = {
      sender = sender,
      item_id = item_id,
      is_sr_roll = is_sr_roll,
      rollers = is_sr_roll and sr_players or nil,
      winners_left = data.count,
      threshold = {
        ms = data.ms or 100,
        os = data.os or config.os_roll_threshold(),
        tmog = data.tmog or config.tmog_roll_threshold()
      },
      rolls = {},
      queue = {}
    }

    active = roll

    ace_timer.ScheduleTimer( M, function()
      if active ~= roll then return end

      if client.is_addon_sender( sender ) then
        active = nil
        return
      end

      local _, texture = m.get_item_quality_and_texture( m.api, item_id )
      local queue = roll.queue
      roll.queue = nil

      client.on_command( "START_ROLL", {
        item = {
          id = item_id,
          name = m.ItemUtils.get_item_name( data.link ),
          link = data.link,
          quality = quality_of( data.link ),
          texture = texture or UNKNOWN_TEXTURE
        },
        item_count = data.count,
        strategy_type = is_sr_roll and RS.SoftResRoll or RS.NormalRoll,
        softressing_players = sr_players,
        roll_threshold = roll.threshold
      } )

      for _, entry in ipairs( queue ) do client.on_command( entry.command, entry.data ) end
    end, START_DELAY )
  end

  local function is_active_item( link )
    return m.ItemUtils.get_item_id( link ) == active.item_id
  end

  local function on_chat_message( text, sender )
    if not text or sender == player_info.get_name() then return end
    if config.client_show_roll_popup() == "Off" or client.is_addon_sender( sender ) then return end

    local start_data = M.parse_start( text )

    if start_data then
      start( start_data, sender )
      return
    end

    if not active or active.sender ~= sender then return end

    local canceled_link = string.match( text, "^Rolling for " .. LINK .. " was canceled%.$" )

    if canceled_link and is_active_item( canceled_link ) then
      send( "CANCEL_ROLL" )
      active = nil
      return
    end

    local no_rolls_link = string.match( text, "^No one rolled for " .. LINK .. "%.$" )

    if no_rolls_link and is_active_item( no_rolls_link ) then
      send( "FINISH", {} )
      active = nil
      return
    end

    local top_roll = M.parse_top_roll( text )

    if top_roll and is_active_item( top_roll.link ) then
      active.closed = true
      local players = add_class( top_roll.players )

      if getn( players ) > active.winners_left then
        active.tie = { players = players, roll_type = top_roll.roll_type, roll = top_roll.roll }
        return
      end

      for _, player in ipairs( players ) do
        player.roll = top_roll.roll
        player.roll_type = top_roll.roll_type
      end

      active.winners_left = active.winners_left - getn( players )
      send( "FINISH", players )
      return
    end

    local tie_link = string.match( text, "^.+ /roll ?%d* for %d*x?" .. LINK .. " now%." )

    if tie_link and active.tie and is_active_item( tie_link ) then
      active.rollers = active.tie.players
      active.tie_roll_type = active.tie.roll_type
      active.rolls = {}
      active.closed = false
      send( "TIE", active.tie )
      send( "TIESTART" )
      active.tie = nil
    end
  end

  local function get_roll_type( max )
    local threshold = active.threshold
    local roll_type = max == threshold.ms and RT.MainSpec or max == threshold.os and RT.OffSpec or
        max == threshold.tmog and RT.Transmog or nil
    local expected = active.tie_roll_type or active.is_sr_roll and RT.SoftRes

    if not expected then return roll_type end
    if expected == RT.SoftRes then return roll_type == RT.MainSpec and expected or nil end
    return (roll_type == expected or roll_type == RT.MainSpec) and expected or nil
  end

  local function on_roll( player_name, roll, min, max )
    if not active or active.closed or min ~= 1 then return end

    local roll_type = get_roll_type( max )
    if not roll_type then return end

    local roller = active.rollers and m.find( player_name, active.rollers, "name" )
    if active.rollers and not roller then return end

    local key = player_name .. roll_type
    local roll_count = active.rolls[ key ] or 0
    if roll_count >= (roller and roller.rolls or 1) then return end
    active.rolls[ key ] = roll_count + 1

    local player = group_roster.find_player( player_name )

    send( "ROLL", {
      player_name = player_name,
      player_class = player and player.class,
      roll_type = roll_type,
      roll = roll,
      plus_ones = 0
    } )
  end

  ---@type ChatRollSource
  return {
    on_chat_message = on_chat_message,
    on_roll = on_roll
  }
end

m.ChatRollSource = M
return M
