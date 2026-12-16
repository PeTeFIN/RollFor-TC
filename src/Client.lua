RollFor = RollFor or {}
local m = RollFor

if m.Client then return end

---@class Client
---@field on_message fun( data: string, sender: string )
---@field on_command fun( command: string, data: table? )
---@field test fun( item: Item )
---@field is_addon_sender fun( player_name: string ): boolean

local M = m.Module.new( "Client" )

local IU = m.ItemUtils ---@type ItemUtils
local RT = m.Types.RollType
local RS = m.Types.RollingStrategy
local S = m.Types.RollingStatus

local getn = m.getn

---@param ace_timer AceTimer
---@param player_info PlayerInfo
---@param rolling_popup RollingPopup
---@param config Config
---@param item_inspector ItemInspector
---@param wishlist Wishlist
function M.new( ace_timer, player_info, rolling_popup, config, item_inspector, wishlist )
  local roll_tracker ---@type RollTracker
  local roll_threshold = { ms = 100, os = 99, tmog = 98 }
  local visible = false
  local rolling_open = false
  local rolls_left = 0
  local allowed_rolls = {} ---@type RollType[]
  local tie_roll_type ---@type RollType
  local is_tie = false
  local is_test = false
  local note ---@type string?
  local addon_senders = {}
  local chunked_messages = {}
  local var_names = {
    i = "item",
    t = "type",
    l = "link",
    tx = "texture",
    q = "quality",
    ic = "item_count",
    s = "seconds",
    sl = "seconds_left",
    st = "strategy_type",
    pn = "player_name",
    pc = "player_class",
    rt = "roll_type",
    pl = "plus_ones",
    r = "roll",
    n = "name",
    c = "class",
    th = "roll_threshold",
    sr = "softressing_players",
    ro = "rolls",
    p = "players",
    cl = "classes",
    tm = "tmog"
  }
  setmetatable( var_names, { __index = function( _, key ) return key end } );

  rolling_popup:align_bottom()

  local function parse_table( str )
    local function parse_inner( pos )
      local tbl = {}
      local key
      local i = 1

      while pos <= string.len( str ) do
        local char = string.sub( str, pos, pos )

        if char == "{" then
          local newTable, newPos = parse_inner( pos + 1 )
          if key then
            tbl[ var_names[ key ] ] = newTable
            key = nil
          else
            tbl[ i ] = newTable
            i = i + 1
          end
          pos = newPos
        elseif char == "}" then
          return tbl, pos
        elseif char == "[" then
          local _, newPos, extracted_key = string.find( str, '%["*(.-)"*%]', pos )
          key = tonumber( extracted_key ) and tonumber( extracted_key ) or extracted_key
          pos = newPos
        elseif char == "=" then
        elseif char == "," then
          key = nil
        else
          local _, newPos, raw_value = string.find( str, '([^,%]}]+)', pos )
          if raw_value then
            local value = tonumber( raw_value ) and tonumber( raw_value ) or raw_value
            if key then
              tbl[ var_names[ key ] ] = value
              key = nil
            else
              tbl[ i ] = value
              i = i + 1
            end
            pos = newPos
          end
        end
        pos = pos + 1
      end
      return tbl, pos
    end

    local final_table = parse_inner( 1 )
    return final_table[ 1 ]
  end

  ---@param item_id number
  ---@param name string
  ---@param quality number
  local function item_link( item_id, name, quality )
    if not item_id then return end

    local id = tonumber( item_id )
    if not id or id == 0 then return end

    local details = string.format( "item:%d:0:0:0", id )

    return string.format( "%s|H%s|h[%s]|h|r", m.api.ITEM_QUALITY_COLORS[ quality or 0 ].hex, details, name )
  end

  local function close_rolling()
    rolling_popup.hide()
    visible = false
    if is_test then rolling_open = false end
  end

  local function can_i_roll()
    return rolling_open and rolls_left > 0 and getn( allowed_rolls ) > 0
  end

  ---@param roll_type RollType
  local function get_threshold( roll_type )
    return roll_type == RT.OffSpec and roll_threshold.os or roll_type == RT.Transmog and roll_threshold.tmog or roll_threshold.ms
  end

  local function roll( threshold )
    if not is_test then
      m.api.RandomRoll( 1, threshold )
      return
    end

    m.info( string.format( "Test: this would roll %s.", m.colors.hl( "1-" .. threshold ) ) )
  end

  local button_types = {
    [ RT.SoftRes ] = "SRRoll",
    [ RT.MainSpec ] = "MSRoll",
    [ RT.OffSpec ] = "OSRoll",
    [ RT.Transmog ] = "TMOGRoll"
  }

  local function roll_buttons()
    local buttons = {}
    local can_roll = can_i_roll()

    if can_roll then
      for _, roll_type in ipairs( allowed_rolls ) do
        local threshold = is_tie and roll_threshold.ms or get_threshold( roll_type ) -- Everyone is used to rolling ties with 1-100.
        table.insert( buttons, { type = button_types[ roll_type ], callback = function() roll( threshold ) end } )
      end
    end

    table.insert( buttons, { type = "Close", label = can_roll and "Pass" or nil, callback = close_rolling } )

    return buttons
  end

  local function tie_content()
    if not roll_tracker then
      M.debug.add( "roll_tracker not initialized" )
      return
    end
    local tracker_data = roll_tracker.get()
    local first_iteration = tracker_data.iterations[ 1 ]
    local waiting = tracker_data.status.type == "Waiting" or false

    local tie_iterations = {}
    for i, iteration in ipairs( tracker_data.iterations ) do
      if i > 1 then
        table.insert( tie_iterations,
          ---@type TieIteration
          {
            tied_roll = iteration.tied_roll,
            rolls = iteration.rolls
          }
        )
      end
    end

    ---@type RollingPopupTieData
    local rolling_popup_data = {
      ---@type RollingPopupRollData
      roll_data = {
        item_link = tracker_data.item.link,
        item_tooltip_link = IU.get_tooltip_link( tracker_data.item.link ),
        item_texture = tracker_data.item.texture,
        item_count = tracker_data.item_count,
        rolls = first_iteration.rolls,
        winners = tracker_data.winners,
        strategy_type = first_iteration.rolling_strategy,
        buttons = roll_buttons(),
        waiting_for_rolls = waiting or false,
        type = "Roll"
      },
      tie_iterations = tie_iterations,
      type = "Tie"
    }

    rolling_popup:show()
    rolling_popup:refresh( rolling_popup_data )
  end

  ---@param type string?
  ---@param awarded string?
  local function roll_content( type, awarded )
    if not roll_tracker then
      M.debug.add( "roll_tracker not initialized" )
      return
    end
    local tracker_data, current_iteration = roll_tracker.get()
    local strategy_type = current_iteration and current_iteration.rolling_strategy
    local waiting_for_rolls = tracker_data.status.type == "Waiting" or false
    local seconds = not waiting_for_rolls and tracker_data.status.seconds_left or nil

    if strategy_type == "TieRoll" then
      tie_content()
      return
    end

    ---@type RollingPopupRollData
    local rolling_popup_data = {
      item_link = tracker_data.item.link,
      item_tooltip_link = IU.get_tooltip_link( tracker_data.item.link ),
      item_texture = tracker_data.item.texture,
      item_count = tracker_data.item_count,
      seconds_left = seconds,
      rolls = current_iteration.rolls,
      winners = tracker_data.winners,
      awarded = awarded or nil,
      buttons = roll_buttons(),
      strategy_type = strategy_type,
      waiting_for_rolls = waiting_for_rolls,
      note = can_i_roll() and note or nil,
      type = type and type or "Roll"
    }

    rolling_popup:show()
    rolling_popup:refresh( rolling_popup_data )

    local color = m.get_popup_border_color( tracker_data.item.quality )
    rolling_popup:border_color( color )
  end

  --- Decides if the popup shows and which roll buttons it has.
  ---@param data table
  ---@param item_info ItemInfo? -- nil if the game doesn't know the item
  local function apply_eligibility( data, item_info )
    local mode = config.client_show_roll_popup()
    local wishlisted = wishlist.contains( data.item.id )
    local main_spec = config.client_main_spec()
    local classes = data.item.classes or item_info and item_info.classes -- Not every master looter sends the classes.

    local eligibility = m.RollEligibility.decide( {
      mode = mode,
      filter = config.client_role_filter(),
      main_role = main_spec == "Auto" and m.PlayerRole.spec_role( m.api ) or main_spec,
      item = item_info,
      class_allowed = not classes or getn( classes ) == 0 or m.find( player_info.get_class(), classes ) and true or false,
      is_sr_roll = data.is_sr_roll,
      did_i_sr = data.did_i_sr,
      wishlisted = wishlisted,
      tmog_enabled = roll_threshold.tmog > 0
    } )

    allowed_rolls = eligibility.rolls
    note = data.did_i_sr and m.roll_type_color( RT.SoftRes, "You soft-reserved this item." ) or
        wishlisted and m.colors.green( "This item is on your wishlist." ) or nil
    visible = eligibility.show

    if visible then
      roll_content()
    else
      rolling_popup.hide()
    end
  end

  local function start_roll( data )
    local sr_players = data.strategy_type == RS.SoftResRoll and data.softressing_players or {}
    local my_sr = m.find( player_info.get_name(), sr_players, "name" )
    local threshold = data.roll_threshold

    data.is_sr_roll = getn( sr_players ) > 0
    data.did_i_sr = my_sr and true or false

    -- There's an item for everyone who soft-ressed it, so nobody has to roll.
    local is_decided = data.is_sr_roll and getn( sr_players ) == data.item_count

    roll_threshold = { ms = threshold.ms or 100, os = threshold.os or 99, tmog = threshold.tmog or 0 }
    rolling_open = not is_decided
    is_tie = false
    is_test = data.is_test or false
    rolls_left = my_sr and my_sr.rolls or 1
    allowed_rolls = {}
    note = nil
    visible = false

    roll_tracker = m.RollTracker.new( data.item )
    roll_tracker.start( data.is_sr_roll and RS.SoftResRoll or RS.NormalRoll, data.item_count, data.seconds, nil, sr_players )

    if is_decided then
      roll_tracker.finish( {} )
      roll_tracker.add_winners( sr_players )
    elseif not data.seconds then
      roll_tracker.waiting_for_rolls()
    end

    if my_sr and not is_decided and config.client_auto_roll_sr() then
      m.api.RandomRoll( 1, roll_threshold.ms )
    end

    local tracker = roll_tracker

    -- The soft-res rolls don't depend on the item.
    if data.is_sr_roll or item_inspector.inspect( data.item.id ) then
      apply_eligibility( data, item_inspector.inspect( data.item.id ) )
      return
    end

    rolling_popup.hide()

    item_inspector.with_item( data.item.id, function( item_info )
      -- It might be over by now.
      if roll_tracker ~= tracker or visible or not rolling_open and config.client_show_roll_popup() ~= "Always" then return end
      apply_eligibility( data, item_info )
    end )
  end

  --- Shows the window for an item the way it would show in a raid, but without rolling.
  ---@param item Item
  local function test( item )
    if rolling_open and not is_test then
      m.info( "Can't test while a roll is in progress." )
      return
    end

    start_roll( {
      item = item,
      item_count = 1,
      strategy_type = RS.NormalRoll,
      roll_threshold = { ms = config.ms_roll_threshold(), os = config.os_roll_threshold(), tmog = config.tmog_roll_threshold() },
      is_test = true
    } )

    if config.client_show_roll_popup() == "Off" then
      close_rolling()
      m.info( "The roll window is turned off in your settings." )
    elseif not visible then
      rolling_open = false
      m.info( string.format( "With your settings the roll window stays hidden for %s.", item.link ) )
    end
  end

  local on_command

  on_command = function( command, data )
    if command == "START_ROLL" then
      start_roll( data )
      return
    elseif command == "ENABLE_ROLL_POPUP" then
      config.enable_client_roll_popup()
      return
    end

    if not roll_tracker then return end

    if command == "ROLL" then
      if not data.player_name then
        M.debug.add( "No player_name on roll" )
        return
      end

      roll_tracker.add( data.player_name, data.player_class, data.player_role, data.roll_type, data.roll, data.plus_ones or 0 )

      if data.player_name == player_info.get_name() then
        rolls_left = rolls_left - 1
      end

      if visible then roll_content() end
    elseif command == "TICK" then
      local tracker_data = roll_tracker.get()
      if tracker_data.status.type == S.Finished or tracker_data.status.type == S.Canceled then
        return
      end

      roll_tracker.tick( data.seconds_left )

      if data.seconds_left == 1 then
        local tracker = roll_tracker
        roll_tracker.waiting_for_rolls()
        ace_timer.ScheduleTimer( M, function()
          if roll_tracker == tracker then on_command( "TICK", { seconds_left = 0 } ) end
        end, 2 )
      end

      if visible then roll_content() end
    elseif command == "FINISH" then
      roll_tracker.finish( {} )
      roll_tracker.add_winners( data )
      rolling_open = false

      if visible then roll_content() end
    elseif command == "CANCEL_ROLL" then
      roll_tracker.rolling_canceled()
      rolling_open = false

      if config.client_auto_hide_popup() then
        close_rolling()
      elseif visible then
        roll_content( "RollingCanceled" )
      end
    elseif command == "TIE" then
      roll_tracker.tie( data.players, data.roll_type, data.roll )
      tie_roll_type = data.roll_type
      rolling_open = false

      if visible then tie_content() end
    elseif command == "TIESTART" then
      roll_tracker.tie_start()

      local tracker_data = roll_tracker.get()
      local last_iteration = tracker_data.iterations[ getn( tracker_data.iterations ) ]

      if m.find( player_info.get_name(), last_iteration.rolls, 'player_name' ) then
        rolling_open = true
        is_tie = true
        rolls_left = 1
        allowed_rolls = { tie_roll_type }
        visible = true -- Even if the popup was closed or filtered out, the player has to roll again.
      end

      if visible then tie_content() end
    elseif command == "AWARDED" then
      if data.player_name == player_info.get_name() then
        m.api.PlaySound( "RaidWarning" )
        m.api.PlaySound( "PVPTHROUGHQUEUE" )
      end

      if data.id and data.id ~= roll_tracker.get().item.id then return end
      rolling_open = false

      if config.client_auto_hide_popup() then
        close_rolling()
      elseif visible then
        roll_content( "Awarded", data )
      end
    end
  end

  local function on_message( data_str, sender )
    local command = string.match( data_str, "^(.-)::" )
    if sender == player_info.get_name() then return end
    if config.client_show_roll_popup() == "Off" and command ~= "ENABLE_ROLL_POPUP" then return end

    addon_senders[ sender ] = true
    data_str = string.gsub( data_str, "^.-::", "" )

    if command == "CHUNK" then
      local chunk_num, total_chunks, chunk_content = string.match( data_str, "^(%d+)::(%d+)::(.+)$" )
      chunked_messages[ sender ] = chunked_messages[ sender ] or {}

      local sender_chunks = chunked_messages[ sender ]
      sender_chunks[ tonumber( chunk_num ) ] = chunk_content

      M.debug.add( (string.format( "Got chunk %d of %d", tonumber( chunk_num ), tonumber( total_chunks ) )) )

      if getn( sender_chunks ) == tonumber( total_chunks ) then
        data_str = table.concat( sender_chunks )
        command = string.match( data_str, "^(.-)::" )
        data_str = string.gsub( data_str, "^.-::", "" )

        chunked_messages[ sender ] = nil
      else
        return
      end
    end

    local data = data_str ~= "" and parse_table( data_str ) or {}

    M.debug.add( string.format( "Received command %s", command ) )

    if command == "START_ROLL" then
      local item = data.item
      item.texture = "Interface\\Icons\\" .. (item.texture or "INV_Misc_QuestionMark")
      -- Commas in the name don't survive the parsing, so prefer the name that the game knows.
      item.name = m.api.GetItemInfo( item.id ) or string.gsub( item.name, "_", " " )
      item.link = item_link( item.id, item.name, item.quality )
    end

    on_command( command, data )
  end

  ---@type Client
  return {
    on_message = on_message,
    on_command = on_command,
    test = test,
    is_addon_sender = function( player_name ) return addon_senders[ player_name ] or false end
  }
end

m.Client = M
return M