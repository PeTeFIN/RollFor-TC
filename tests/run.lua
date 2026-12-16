-- Run from the addon folder: lua5.1 tests/run.lua
-- Loads the addon in the order of the .toc file with a fake WoW API, then logs in and plays through rolls.

math.mod = math.mod or math.fmod
table.getn = table.getn or function( t ) return #t end
unpack = unpack or table.unpack

local failures, count = 0, 0

local function eq( actual, expected, message )
  if actual ~= expected then
    error( string.format( "%s: expected %s, got %s", message or "value", tostring( expected ), tostring( actual ) ), 2 )
  end
end

------------------------------------------------------------------------------------------------------------------------
-- Fake WoW API
------------------------------------------------------------------------------------------------------------------------

local items, cached, timers, sent, rolled, chat_log, talents, me

local RED, WHITE = { 1, .125, .125 }, { 1, 1, 1 }

local function font_string()
  return { shown = true, color = WHITE,
    GetText = function( self ) return self.text end,
    IsShown = function( self ) return self.shown end,
    GetTextColor = function( self ) return self.color[ 1 ], self.color[ 2 ], self.color[ 3 ] end }
end

local frame_mt = {}
frame_mt.__index = function( self, key )
  if type( key ) ~= "string" or not string.find( key, "^%u" ) then return nil end
  if key == "GetParent" then return function() return rawget( self, "parent_frame" ) end end
  if key == "IsVisible" or key == "IsShown" then return function() return rawget( self, "visible" ) end end
  if key == "Show" then return function() self.visible = true end end
  if key == "Hide" then return function() self.visible = false end end
  if key == "GetScript" then return function( _, name ) return rawget( self, "script_" .. name ) end end
  if key == "SetScript" then return function( _, name, f ) self[ "script_" .. name ] = f end end
  if key == "SetText" then return function( _, text ) self.text_value = text end end
  if key == "GetText" then return function() return rawget( self, "text_value" ) end end
  if key == "GetName" then return function() return rawget( self, "name" ) end end
  if key == "GetPoint" then return function() return "CENTER", nil, "CENTER", 0, 0 end end
  if key == "GetCenter" then return function() return 0, 0 end end
  if string.find( key, "^Create" ) or key == "GetFontString" or string.find( key, "^Get.*Texture$" ) then
    return function() return setmetatable( { parent_frame = self }, frame_mt ) end
  end
  if string.find( key, "^Get" ) then return function() return 1 end end
  if string.find( key, "^Set" ) or string.find( key, "^Register" ) or string.find( key, "^Enable" ) or string.find( key, "^Clear" )
      or string.find( key, "^Unregister" ) or string.find( key, "^Start" ) or string.find( key, "^Stop" ) or key == "AddMessage"
      or key == "UpdateScrollChildRect" or key == "Raise" or key == "Lock" or key == "Disable" then
    return function() end
  end
end

local function tooltip( name )
  local frame = setmetatable( { name = name, lines = 0 }, frame_mt )

  function frame:ClearLines() self.lines = 0 end
  function frame:NumLines() return self.lines end
  function frame:SetHyperlink( link )
    local id = tonumber( string.match( link, "item:(%d+)" ) )
    if not cached[ id ] then self.queried = id return end
    local item = items[ id ]
    self.lines = #item.lines + 1
    for i = 1, self.lines do
      local left = _G[ name .. "TextLeft" .. i ] or font_string()
      local right = _G[ name .. "TextRight" .. i ] or font_string()
      _G[ name .. "TextLeft" .. i ], _G[ name .. "TextRight" .. i ] = left, right
      local line = i == 1 and { item.name } or item.lines[ i - 1 ]
      if type( line ) == "string" then line = { line } end
      left.text, left.color = line[ 1 ], line.red_left and RED or WHITE
      right.shown = line[ 2 ] and true or false
      -- Like the game, keep the old text in hidden lines.
      if line[ 2 ] then right.text, right.color = line[ 2 ], line.red_right and RED or WHITE end
    end
  end

  return frame
end

local event_frame

function CreateFrame( _, name, parent )
  if name == "RollForTooltipFrame" then return tooltip( name ) end
  local frame = setmetatable( { name = name, parent_frame = parent }, frame_mt )
  if name == "RollForFrame" then event_frame = frame end
  if name then _G[ name ] = frame end
  return frame
end

for _, name in ipairs( { "UIParent", "WorldFrame", "Minimap", "GameTooltip", "LootFrame" } ) do CreateFrame( nil, name ) end
DEFAULT_CHAT_FRAME = { AddMessage = function( _, text ) table.insert( chat_log, text ) end }
UISpecialFrames, SlashCmdList, RAID_CLASS_COLORS, ITEM_QUALITY_COLORS = {}, {}, {}, {}
FONT_COLOR_CODE_CLOSE = "|r"
for _, class in ipairs( { "HUNTER", "WARLOCK", "PRIEST", "PALADIN", "MAGE", "ROGUE", "DRUID", "SHAMAN", "WARRIOR" } ) do
  RAID_CLASS_COLORS[ class ] = { r = 1, g = 1, b = 1 }
end
for i, hex in ipairs( { "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000" } ) do
  ITEM_QUALITY_COLORS[ i - 1 ] = { r = 1, g = 1, b = 1, hex = "|cff" .. hex }
end

time, format, random, tinsert = os.time, string.format, math.random, table.insert
function GetAddOnMetadata( name ) return name == "RollFor-TC" and "4.9.0" or nil end
function IsAddOnLoaded( name ) return name == "RollFor" and original_loaded or false end
function GetCVar( name ) return name == "gxResolution" and "1920x1080" or "1" end
function GetNumRaidMembers() return 2 end
function GetNumPartyMembers() return 0 end
function GetLootMethod() return "group" end
function GetZoneText() return "" end
GetRealZoneText, GetSubZoneText = GetZoneText, GetZoneText
function UnitName( unit ) return unit == "player" and me.name or nil end
function UnitClass( unit ) if unit == "player" then return me.class, string.upper( me.class ) end end
function UnitIsPartyLeader() return false end
function GetRaidRosterInfo( i )
  if i == 1 then return me.name, 0, 1, 60, me.class, string.upper( me.class ), "Zone" end
  if i == 2 then return "Boss", 2, 1, 60, "Rogue", "ROGUE", "Zone" end
end
function GetTalentTabInfo( tab ) return "Tab", "", talents[ tab ] end
function GetItemInfo( id )
  local item = cached[ id ] and items[ id ]
  if item then return item.name, "item:" .. id .. ":0:0:0", item.quality or 4, 60, item.type or "", item.sub or "", 1, item.loc or "", "Interface\\Icons\\Test" end
end
function RandomRoll( min, max ) table.insert( rolled, min .. "-" .. max ) end
function SendAddonMessage( _, message ) table.insert( sent, message ) end
function SendChatMessage() end
function PlaySound() end
function IsAltKeyDown() return me.alt end
function IsShiftKeyDown() return false end
IsControlKeyDown = IsShiftKeyDown
function UnitAffectingCombat() return false end
function UnitExists() return false end
function UnitIsDead() return false end
function IsInGuild() return false end
for _, name in ipairs( { "GetLootSlotInfo", "GetLootSlotLink", "GetNumLootItems", "LootSlot", "CloseLoot", "UnitGUID", "GetLootThreshold",
  "LootSlotIsItem", "LootSlotIsCoin", "GetLootSourceInfo", "GetLootSlotType" } ) do
  _G[ name ] = _G[ name ] or function() end
end
function GetNumSkillLines() return #me.skills end
function GetSkillLineInfo( i ) return me.skills[ i ] end
function GetSpellName( i ) return me.spells[ i ] end
local links_opened
function SetItemRef() links_opened = links_opened + 1 end

local ace_timer = {
  ScheduleTimer = function( _, f ) table.insert( timers, f ) return f end,
  ScheduleRepeatingTimer = function() end,
  CancelTimer = function() end
}
LibStub = setmetatable( { NewLibrary = function() return {} end }, { __call = function() return ace_timer end } )

local function run_timers()
  local current = timers
  timers = {}
  for _, f in ipairs( current ) do f() end
end

------------------------------------------------------------------------------------------------------------------------
-- Test setup
------------------------------------------------------------------------------------------------------------------------

local original_set_item_ref = SetItemRef
local popup, hidden

local function login( player, config )
  items = {
    [ 1 ] = { name = "Caster Robe", sub = "Cloth", loc = "INVTYPE_ROBE", lines = { { "Chest", "Cloth" }, "+10 Intellect",
      "Equip: Increases damage and healing done by magical spells and effects by up to 20." } },
    [ 2 ] = { name = "Melee Ring", loc = "INVTYPE_FINGER", lines = { "Finger", "Equip: +30 Attack Power." } },
    [ 3 ] = { name = "Big Plate", sub = "Plate", loc = "INVTYPE_CHEST", lines = { { "Chest", "Plate", red_right = true }, "+20 Strength" } },
    [ 4 ] = { name = "Thunderfury, Blessed Blade of the Windseeker", sub = "One-Handed Swords", loc = "INVTYPE_WEAPON", lines = { { "One-Hand", "Sword" }, "+5 Agility" } },
    [ 5 ] = { name = "Plain Cloak", sub = "Cloth", loc = "INVTYPE_CLOAK", lines = { "Back", "+10 Stamina" } },
    [ 6 ] = { name = "Class Token", lines = { { "Classes: Priest, Mage", red_left = true } } },
    [ 7 ] = { name = "Pattern: Caster Plate", type = "Recipe", sub = "Tailoring", lines = {
      { "Requires Tailoring (300)", red_left = true }, "Use: Teaches you how to sew Caster Plate.", "Caster Plate",
      { "Chest", "Plate", red_right = true }, "Classes: Priest", "Equip: Increases your spell damage by up to 20.",
      { "Requires Engineering (300)", red_left = true } } },
    [ 8 ] = { name = "Codex", type = "Recipe", sub = "Book", lines = { { "Classes: Priest, Mage", red_left = player.class ~= "Mage" },
      { "Requires Level 60", red_left = true }, "Use: Teaches a spell." } }
  }
  cached = { true, true, true, true, true, true, true, true }
  AtlasCFMCharDB, AtlasTWCharDB, AtlasLootCharDB = nil, nil, nil
  timers, sent, rolled, chat_log, talents = {}, {}, {}, {}, player.talents or { 0, 0, 0 }
  me = { name = "Me", class = player.class, skills = {}, spells = {} }
  links_opened = 0
  SetItemRef = original_set_item_ref
  RollFor = nil
  RollForDb, RollForCharDb = nil, { config = config }

  for line in io.lines( "RollFor-TC.toc" ) do
    line = string.gsub( string.gsub( line, "\r", "" ), "\\", "/" )
    if string.find( line, "^src/.*%.lua$" ) or line == "main.lua" then
      if line == "main.lua" then
        -- Capture what the popup shows.
        RollFor.RollingPopup.new = function()
          return { align_bottom = function() end, show = function() hidden = false end, hide = function() hidden = true end,
            border_color = function() end, refresh = function( _, data ) popup = data end }
        end
      end
      main = assert( loadfile( line ) )() or main
    end
  end

  popup, hidden = nil, true
  this = event_frame -- The game sets it while a script runs.
  event_frame.script_OnEvent( event_frame, "PLAYER_LOGIN" )
  timers, chat_log = {}, {}
end

local function fire( ... )
  this = event_frame
  event_frame.script_OnEvent( event_frame, ... )
end

-- Lua 5.1 passes the arguments directly, the same way the event handler supports it.
local function buttons()
  if hidden then return "hidden" end
  local data = popup.type == "Tie" and popup.roll_data or popup
  local result = {}
  for _, b in ipairs( data.buttons ) do table.insert( result, b.label or b.type ) end
  return table.concat( result, " " )
end

local function click( type )
  local data = popup.type == "Tie" and popup.roll_data or popup
  for _, b in ipairs( data.buttons ) do if b.type == type then b.callback() return end end
  error( "No button " .. type )
end

--- Sends data the way the master looter's addon does.
local function ml( command, data )
  local controller, subscribers = {}, {}
  controller.subscribe = function( event, f ) subscribers[ event ] = f end
  local softres = { get = function() return data.sr or {} end }
  RollFor.ClientBroadcast.new( controller, softres, main.config )
  sent = {}
  subscribers[ command ]( data )
  for _, message in ipairs( sent ) do fire( "CHAT_MSG_ADDON", "RollFor", message, "RAID", "Boss" ) end
end

local function start( id, sr, strategy, item_count )
  ml( "start", {
    strategy_type = strategy or "SoftResRoll", item_count = item_count or 1, seconds = 8, sr = sr,
    item = { id = id, name = items[ id ].name, quality = 4, texture = "Interface\\Icons\\Test", type = "Item", is_boss_loot = true }
  } )
end

local function sr( name, rolls ) return { name = name, class = "Rogue", rolls = rolls or 1, type = "RollingPlayer" } end
local function link( id ) return "|cffa335ee|Hitem:" .. id .. ":0:0:0|h[" .. items[ id ].name .. "]|h|r" end

local function has_message( text )
  for _, message in ipairs( chat_log ) do if string.find( message, text, 1, true ) then return true end end
  return false
end

local function test( name, f )
  count = count + 1
  local ok, err = xpcall( f, debug.traceback )
  if not ok then
    failures = failures + 1
    print( "FAIL " .. name .. "\n" .. err )
  end
end

local ROGUE, MAGE, DRUID = { class = "Rogue" }, { class = "Mage" }, { class = "Druid", talents = { 0, 40, 11 } }

------------------------------------------------------------------------------------------------------------------------
-- Tests
------------------------------------------------------------------------------------------------------------------------

test( "item roles", function()
  login( ROGUE )
  local role = function( ... )
    local lines = { { left = "Orb of Spell Power" } }
    for _, text in ipairs( { ... } ) do table.insert( lines, { left = text } ) end
    return RollFor.ItemClassifier.get_role( lines )
  end

  eq( role( "Equip: Increases damage and healing done by magical spells and effects by up to 30." ), "Caster" )
  eq( role( "Equip: Increases damage done by Shadow spells and effects by up to 20." ), "Caster" )
  eq( role( "Equip: Increases healing done by spells and effects by up to 44." ), "Caster" )
  eq( role( "Equip: Improves your chance to get a critical strike with spells by 1%." ), "Caster" )
  eq( role( "+14 Shadow Spell Damage" ), "Caster" )
  eq( role( "Equip: +40 Attack Power." ), "Melee" )
  eq( role( "Equip: +40 Attack Power.", "Equip: Restores 5 mana every 5 sec.", "+10 Intellect" ), "Melee" )
  eq( role( "Equip: Improves your chance to get a critical strike by 1%." ), "Melee" )
  eq( role( "Equip: Increased Defense +7." ), "Melee" )
  eq( role( "+10 Strength" ), "Melee" )
  eq( role( "+10 Intellect", "+5 Spirit" ), "Caster" )
  eq( role( "+10 Intellect", "+5 Agility" ), "Neutral" )
  eq( role( "+10 Stamina" ), "Neutral", "the name doesn't count" )
  eq( role( "+10 Stamina", "(3) Set: +40 Attack Power." ), "Neutral" )
  eq( role( "Equip: +40 Attack Power.", "Equip: Increases your spell damage by up to 10." ), "Both" )
end )

test( "player roles", function()
  login( ROGUE )
  eq( main.config.client_role_filter(), "Melee" )
  login( MAGE )
  eq( main.config.client_role_filter(), "Caster" )
  login( DRUID )
  eq( main.config.client_role_filter(), "Hybrid" )
  eq( RollFor.PlayerRole.spec_role( RollFor.api ), "Melee" )
end )

test( "the saved Off is enabled once and then respected", function()
  login( ROGUE, { client_show_roll_popup = "Off" } )
  eq( main.config.client_show_roll_popup(), "Eligible" )
  SlashCmdList.RF( "config client show-roll off" )
  eq( main.config.client_show_roll_popup(), "Off" )
  start( 2 )
  eq( buttons(), "hidden" )
  login( ROGUE, { client_show_roll_popup = "Off", client_player_mode_introduced = true } )
  eq( main.config.client_show_roll_popup(), "Off" )
end )

test( "the filter hides items of the other role", function()
  login( ROGUE )
  start( 1 )
  eq( buttons(), "hidden", "caster item for melee" )
  start( 2 )
  eq( buttons(), "MSRoll OSRoll Pass", "a ring has no look" )
  start( 5 )
  eq( buttons(), "MSRoll OSRoll TMOGRoll Pass", "neutral item" )
  login( MAGE )
  start( 1 )
  eq( buttons(), "MSRoll OSRoll TMOGRoll Pass" )
  start( 2 )
  eq( buttons(), "hidden", "melee item for caster" )
end )

test( "hybrids see both but only their spec is MS", function()
  login( DRUID )
  start( 1 )
  eq( buttons(), "OSRoll TMOGRoll Pass" )
  start( 2 )
  eq( buttons(), "MSRoll OSRoll Pass" )
  SlashCmdList.RF( "config client main-spec caster" )
  start( 1 )
  eq( buttons(), "MSRoll OSRoll TMOGRoll Pass" )
end )

test( "unusable items don't show", function()
  login( ROGUE )
  start( 3 )
  eq( buttons(), "hidden" )
  start( 5 ) -- The red "Plate" must not leak into this item.
  eq( buttons(), "MSRoll OSRoll TMOGRoll Pass" )
end )

test( "recipes", function()
  login( ROGUE )
  start( 7 )
  eq( buttons(), "hidden", "no profession" )
  me.spells = { "Attack", "Engineering" }
  start( 7 )
  eq( buttons(), "hidden", "the profession of the crafted item doesn't count" )
  me.spells = { "Attack", "Tailoring" }
  start( 7 )
  eq( buttons(), "MSRoll OSRoll Pass", "low skill, and the crafted item doesn't matter" )
  me.spells, me.skills = {}, { "Tailoring" }
  start( 7 )
  eq( buttons(), "MSRoll OSRoll Pass", "from the skill list" )
  table.insert( items[ 7 ].lines, 2, { "Already known", red_left = true } )
  start( 7 )
  eq( buttons(), "hidden", "already known" )
end )

test( "class books", function()
  login( ROGUE )
  start( 8 )
  eq( buttons(), "OSRoll Pass", "other class" )
  main.wishlist.add( 8 )
  start( 8 )
  eq( buttons(), "OSRoll Pass", "also if wishlisted" )
  start( 6 )
  eq( buttons(), "hidden", "other class items don't change" )
  local item = main.item_inspector.inspect( 8 )
  local describe = function( class )
    return RollFor.ItemTest.describe( RollFor.ItemTest.evaluate( item, class, class.specs[ 1 ], "Default", "ROGUE" ) )
  end
  for _, class in ipairs( RollFor.PlayerRole.classes ) do
    local proper = class.name == "Priest" or class.name == "Mage"
    eq( describe( class ), RollFor.colors.green( proper and "MS OS" or "OS" ), class.name )
  end

  login( MAGE )
  start( 8 )
  eq( buttons(), "MSRoll OSRoll Pass", "the proper class, level too low" )
  table.insert( items[ 8 ].lines, 2, { "Already known", red_left = true } )
  start( 8 )
  eq( buttons(), "hidden", "already known" )
end )

test( "Always shows everything", function()
  login( ROGUE, { client_show_roll_popup = "Always" } )
  start( 3 )
  eq( buttons(), "Close" )
  start( 2, { sr( "Boss" ), sr( "Other" ) } )
  eq( buttons(), "Close" )
end )

test( "roll ranges", function()
  login( ROGUE )
  start( 5 )
  click( "MSRoll" )
  click( "OSRoll" )
  click( "TMOGRoll" )
  eq( table.concat( rolled, " " ), "1-100 1-99 1-98" )
end )

test( "SR roll shows only for those who reserved, whatever the filter", function()
  login( ROGUE )
  start( 1, { sr( "Boss" ), sr( "Me", 2 ) } )
  eq( buttons(), "SRRoll Pass" )
  click( "SRRoll" )
  eq( rolled[ 1 ], "1-100" )
  local roll = { player_name = "Me", player_class = "Rogue", roll_type = "SoftRes", roll = 5, plus_ones = 0 }
  ml( "roll", roll )
  eq( buttons(), "SRRoll Pass", "second reserve left" )
  ml( "roll", roll )
  eq( buttons(), "Close" )
  start( 2, { sr( "Boss" ), sr( "Other" ) } )
  eq( buttons(), "hidden" )
end )

test( "no roll if there's an item for every reserve", function()
  login( ROGUE, { client_auto_roll_sr = true } )
  start( 1, { sr( "Me" ) } )
  eq( buttons(), "Close" )
  eq( #rolled, 0 )
  start( 1, { sr( "Me" ) }, nil, 2 )
  eq( buttons(), "SRRoll Pass", "one reserve, two items" )
  eq( rolled[ 1 ], "1-100", "auto roll" )
end )

test( "/arf ignores the reserves", function()
  login( ROGUE )
  start( 2, { sr( "Boss" ) }, "NormalRoll" )
  eq( buttons(), "MSRoll OSRoll Pass" )
end )

test( "wishlist mode", function()
  login( ROGUE, { client_show_roll_popup = "Wishlist" } )
  start( 2 )
  eq( buttons(), "hidden" )
  SlashCmdList.RFWL( link( 1 ) )
  start( 1 )
  eq( buttons(), "MSRoll OSRoll TMOGRoll Pass", "ignores the filter" )
  start( 2, { sr( "Me" ), sr( "Boss" ) } )
  eq( buttons(), "SRRoll Pass" )
  SlashCmdList.RFWL( link( 1 ) )
  start( 1 )
  eq( buttons(), "hidden", "removed" )
end )

test( "adding to the wishlist", function()
  login( ROGUE )
  IsAltKeyDown = function() return true end
  SetItemRef( "item:2:0:0:0", "", "LeftButton" )
  eq( main.wishlist.contains( 2 ), true )
  eq( links_opened, 0 )
  IsAltKeyDown = function() return false end
  SetItemRef( "item:2:0:0:0", "", "LeftButton" )
  eq( links_opened, 1 )
  SlashCmdList.RFWL( "5" )
  SlashCmdList.RFWL( "https://example.com/?item=4" )
  cached[ 4 ] = false
  local names = {}
  for _, item in ipairs( main.wishlist.get_items() ) do table.insert( names, item.name ) end
  eq( table.concat( names, "|" ), "Melee Ring|Plain Cloak|Thunderfury, Blessed Blade of the Windseeker" )
  main.wishlist_popup.toggle()
  main.wishlist.remove( 5 )
  main.wishlist_popup.toggle()
end )

test( "the popup waits for unknown items", function()
  login( ROGUE )
  cached[ 1 ], cached[ 2 ] = false, false
  start( 1 )
  eq( buttons(), "hidden" )
  cached[ 1 ] = true
  run_timers()
  eq( buttons(), "hidden", "it's a caster item" )
  start( 2 )
  for _ = 1, 10 do run_timers() end
  eq( buttons(), "MSRoll OSRoll TMOGRoll Pass", "never arrived, so everything is offered" )
end )

test( "passing hides the rest of the roll", function()
  login( ROGUE )
  start( 2 )
  click( "Close" )
  ml( "tick", { seconds_left = 5 } )
  eq( buttons(), "hidden" )
end )

test( "every tie is rolled with 1-100", function()
  login( ROGUE )
  start( 4 )
  eq( popup.item_link, link( 4 ), "a comma in the name" )
  click( "Close" )
  ml( "there_was_a_tie", { roll_type = "OffSpec", roll = 50, players = { sr( "Me" ), sr( "Boss" ) } } )
  eq( buttons(), "hidden" )
  ml( "tie_start", {} )
  eq( buttons(), "OSRoll Pass" )
  click( "OSRoll" )
  eq( rolled[ 1 ], "1-100" )
end )

test( "the master looter accepts 1-100 for an offspec tie", function()
  login( ROGUE )
  local accepted, announced = {}, {}
  local controller = { roll_was_accepted = function( name, _, roll_type ) table.insert( accepted, name .. roll_type ) end,
    roll_was_ignored = function() end, finish = function() end }
  local chat = { info = function() end, announce = function( text ) table.insert( announced, text ) end }
  local players = { sr( "Me" ), sr( "Boss" ) }
  local item = { id = 5, link = link( 5 ) }
  local tie = RollFor.TieRollingLogic.new( chat, players, item, 1, function() end, "OffSpec", main.config, controller )
  tie.start_rolling()
  tie.on_roll( players[ 1 ], 70, 1, 98 )
  eq( #accepted, 0, "transmog range" )
  tie.on_roll( players[ 1 ], 70, 1, 100 )
  tie.on_roll( players[ 2 ], 60, 1, 99 )
  eq( table.concat( accepted, " " ), "MeOffSpec BossOffSpec" )

  local subscribers = {}
  RollFor.RollResultAnnouncer.new( chat, { subscribe = function( event, f ) subscribers[ event ] = f end }, {}, main.config )
  subscribers.tie_start( { tracker_data = { item = item, item_count = 1, winners = {} },
    iteration = { rolls = { { player_name = "Me", roll_type = "OffSpec" }, { player_name = "Boss", roll_type = "OffSpec" } } } } )
  eq( announced[ #announced ], "Me and Boss /roll for " .. link( 5 ) .. " now." )
end )

test( "import from the Atlas addons", function()
  login( ROGUE )
  SlashCmdList.RFWL( "import" )
  eq( has_message( "No wishlist found" ), true )

  -- The formats that the addons save.
  AtlasCFMCharDB = { WishList = {
    { type = "item", instance = "Maraudon", sourcePage = "Landslide|Maraudon", id = 1, element = "Landslide" },
    { type = "enchant", id = 2 }, { type = "spell", id = 3 }, { id = 4 } } }
  AtlasLootCharDB = { WishList = { { 5, "Icon", "Name" }, { "s123", "Icon", "Name" }, { 0, "", "Header" } } }
  main.wishlist.add( 4 )
  SlashCmdList.RFWL( "import" )
  local ids = {}
  for _, item in ipairs( main.wishlist.get_items() ) do table.insert( ids, item.id ) end
  table.sort( ids )
  eq( table.concat( ids, " " ), "1 4 5" )
  eq( has_message( "Atlas-CFM: " .. RollFor.colors.hl( 1 ) .. " of 2" ), true )
  eq( #AtlasCFMCharDB.WishList, 4, "the other list stays the same" )
end )

test( "item lists", function()
  login( ROGUE )
  local parse = function( text ) return table.concat( RollFor.Wishlist.parse_item_ids( text ), " " ) end
  eq( parse( "1, 2;3 4" ), "1 2 3 4" )
  eq( parse( link( 1 ) .. link( 2 ) ), "1 2" )
  eq( parse( "top 10" ), "" )
end )

test( "long imports ask the server for one item at a time", function()
  login( ROGUE )
  main.wishlist_popup.toggle()
  cached = {}
  AtlasCFMCharDB = { WishList = { { id = 1 }, { id = 2 }, { id = 3 } } }
  SlashCmdList.RFWL( "import" )
  eq( #timers, 1 )
  cached[ 1 ] = true
  run_timers()
  eq( #timers, 1, "the next one" )
end )

test( "who sees an item", function()
  login( ROGUE )
  local function result( id, class_name, spec_index, filter )
    local class = RollFor.find( class_name, RollFor.PlayerRole.classes, "name" )
    local text = RollFor.ItemTest.describe( RollFor.ItemTest.evaluate( main.item_inspector.inspect( id ), class, class.specs[ spec_index ],
      filter or "Default", "ROGUE" ) )
    text = string.gsub( text, "|c%x%x%x%x%x%x%x%x", "" )
    text = string.gsub( text, "|r", "" )
    return text
  end

  eq( result( 1, "Mage", 1 ), "MS OS TMOG" )
  eq( result( 1, "Warrior", 1 ), "Hidden: Melee filter" )
  eq( result( 1, "Druid", 1 ), "MS OS TMOG", "balance" )
  eq( result( 1, "Druid", 2 ), "OS TMOG", "feral" )
  eq( result( 1, "Druid", 2, "Melee" ), "Hidden: Melee filter" )
  eq( result( 3, "Warrior", 1 ), "MS OS TMOG" )
  eq( result( 3, "Priest", 1 ), "Hidden: can't use" )
  eq( result( 4, "Druid", 2 ), "Hidden: can't use", "swords" )
  eq( result( 4, "Paladin", 3 ), "MS OS TMOG" )
  eq( result( 6, "Priest", 1 ), "MS OS" )
  eq( result( 6, "Warlock", 1 ), "Hidden: other class" )
end )

test( "the test window", function()
  login( ROGUE )
  SlashCmdList.RFTEST( link( 1 ) .. link( 5 ) )
  local frame = RollForItemTestFrame
  eq( frame.page:GetText(), "2/2" )
  SetItemRef( "item:1:0:0:0", "", "LeftButton" )
  eq( frame.page:GetText(), "1/2", "already in the list" )
  eq( frame.item.name, "Caster Robe" )
  eq( links_opened, 1, "the link still opens" )
  cached[ 2 ] = false
  SetItemRef( "item:2:0:0:0", "", "LeftButton" )
  eq( frame.item, nil )
  cached[ 2 ] = true
  run_timers()
  eq( frame.item.name, "Melee Ring" )
  SlashCmdList.RFTEST( "" )
  eq( frame:IsVisible(), false )
end )

test( "testing the roll window never rolls", function()
  login( ROGUE )
  local item = function( id ) return { id = id, name = items[ id ].name, link = link( id ), quality = 4, texture = "" } end
  main.client.test( item( 5 ) )
  eq( buttons(), "MSRoll OSRoll TMOGRoll Pass" )
  click( "OSRoll" )
  eq( #rolled, 0 )
  eq( has_message( "1-99" ), true )
  main.client.test( item( 1 ) )
  eq( buttons(), "hidden" )
  eq( has_message( "stays hidden" ), true )

  start( 2 )
  main.client.test( item( 5 ) )
  eq( popup.item_link, link( 2 ), "a real roll isn't replaced" )
  click( "MSRoll" )
  eq( rolled[ 1 ], "1-100", "real again" )
end )

test( "the original RollFor is left alone", function()
  original_loaded = true
  event_frame = nil
  SlashCmdList.RFTEST = nil
  pcall( login, ROGUE ) -- Without the addon there's no event frame to log in with.
  original_loaded = false
  eq( event_frame, nil )
  eq( SlashCmdList.RFTEST, nil )
end )

test( "the addon refers to its own folder", function()
  for line in io.lines( "RollFor-TC.toc" ) do
    local path = string.gsub( string.gsub( line, "\r", "" ), "\\", "/" )
    if string.find( path, "^src/.*%.lua$" ) then
      for text in io.lines( path ) do
        local folder = string.match( text, "AddOns\\+([^\\]+)" )
        if folder then eq( folder, "RollFor-TC", path ) end
      end
    end
  end
end )

test( "the Player tab opens", function()
  login( ROGUE )
  main.options_popup.show( "Player" )
end )

test( "reading the chat of the original RollFor", function()
  login( ROGUE )
  local say = function( text ) fire( "CHAT_MSG_RAID_WARNING", text, "Boss" ) end

  say( "Roll for " .. link( 5 ) .. ": /roll (MS) or /roll 99 (OS) or /roll 98 (TMOG)" )
  eq( buttons(), "hidden", "waits for the addon data" )
  fire( "CHAT_MSG_SYSTEM", "Boss rolls 50 (1-100)" )
  run_timers()
  eq( buttons(), "MSRoll OSRoll TMOGRoll Pass" )
  eq( popup.rolls[ 1 ].player_name, "Boss", "rolls during the wait count" )
  fire( "CHAT_MSG_SYSTEM", "Me rolls 50 (1-100)" )
  eq( #popup.rolls, 2 )
  eq( buttons(), "Close" )
  say( "Boss and Me rolled the highest (50) for " .. link( 5 ) .. "." )
  say( "Boss and Me /roll for " .. link( 5 ) .. " now." )
  eq( buttons(), "MSRoll Pass" )
  fire( "CHAT_MSG_SYSTEM", "Me rolls 70 (1-100)" )
  say( "Me re-rolled the highest (70) for " .. link( 5 ) .. "." )
  eq( popup.roll_data.winners[ 1 ].name, "Me" )

  say( "Roll for 2x" .. link( 1 ) .. ": SR by Boss [2 rolls] (+10), Other and Me. 2 top rolls win." )
  run_timers()
  eq( buttons(), "SRRoll Pass" )
  eq( #popup.rolls, 4 )
  eq( popup.item_count, 2 )
  say( "Rolling for " .. link( 1 ) .. " was canceled." )
  eq( popup.type, "RollingCanceled" )

  say( "Roll for " .. link( 5 ) .. ": /roll (MS) or /roll 99 (OS)" )
  run_timers()
  eq( buttons(), "MSRoll OSRoll Pass", "transmog is disabled" )
end )

test( "the addon data wins over the chat", function()
  login( ROGUE )
  fire( "CHAT_MSG_RAID_WARNING", "Roll for " .. link( 5 ) .. ": /roll (MS) or /roll 99 (OS)", "Boss" )
  start( 5 )
  run_timers()
  eq( popup.seconds_left, 8 )
  fire( "CHAT_MSG_SYSTEM", "Boss rolls 50 (1-100)" )
  eq( #popup.rolls, 0, "the roll comes with the addon data" )
end )

print( string.format( "%d tests, %d failed", count, failures ) )
os.exit( failures == 0 and 0 or 1 )
