-- mvtk/rooms/input_controller.lua
-- Unified keyboard and Defold 1.13.2+ SDL game-controller input.

local Util = require "mvtk.core.util"
local RuntimeSettings = require "developer.config.runtime_settings"
local PS = RuntimeSettings.get_player_settings()
local Bindings = require "mvtk.core.input_bindings"
local Debug = Util.require_config("developer.config.debug_config")
local C = require "mvtk.core.constants"
local TutorialPopups = require "mvtk.ui.tutorial_popups"
local ACTION_ROWS = require "mvtk.rooms.input_actions"

local M = {}
local hud_covers = {}

-- Scenes that draw over HUD controls own an entry for their visible lifetime,
-- including closing fades. This is separate from gameplay blocking: dialogue
-- and the death screen block gameplay while leaving the Menu button visible.
function M.set_hud_covered(owner, covered)
  hud_covers[owner] = covered and true or nil
end

function M.is_hud_covered()
  return next(hud_covers) ~= nil
end

local function debug_enabled()
  return (Debug.global and Debug.global.enable)
    or (Debug.gameplay and Debug.gameplay.input)
end

local input_log = Util.make_debug_log("[INPUT]", debug_enabled)

local KEYBOARD_DIRECTIONS = {
  [hash("key_left")] = "left",
  [hash("key_a")] = "left",
  [hash("key_right")] = "right",
  [hash("key_d")] = "right",
  [hash("key_up")] = "up",
  [hash("key_w")] = "up",
  [hash("key_down")] = "down",
  [hash("key_s")] = "down",
}

M.input_state = { move_x = 0, move_y = 0, left_mag = 0, camera_y = 0 }

local sources = {
  digital = { left = {}, right = {}, up = {}, down = {} },
  left_stick = { left = 0, right = 0, up = 0, down = 0 },
  camera = { up = 0, down = 0 },
}

local held_sources, EDGE_FIELDS = {}, {}
local edge_fields_seen = {}
for _, row in ipairs(ACTION_ROWS) do
  for _, field in ipairs({ row.down or false, row.up or false, row.tap or false, row.hold or false }) do
    if field and not edge_fields_seen[field] then
      edge_fields_seen[field] = true
      EDGE_FIELDS[#EDGE_FIELDS + 1] = field
      M.input_state[field] = false
    end
  end
  if row.held then
    M.input_state[row.held] = false
    held_sources[row.held] = { keyboard = {}, gamepads = {} }
  end
end

-- Pending holds are per physical source, just like held bookkeeping. They
-- exist only for rows with hold variants; no timing lookup occurs at load.
local pending_holds = {}

local edge_sources = {}
for _, field in ipairs(EDGE_FIELDS) do
  edge_sources[field] = { keyboard = false, gamepads = {} }
end

local controllers = {}
local active_gamepad = nil
local last_device = nil
local DEVICE_LIFECYCLE = { [hash("gamepad_connected")] = true, [hash("gamepad_disconnected")] = true }
local DEVICE_STICKS = {}
for _, direction in ipairs({ "left", "right", "up", "down" }) do
  DEVICE_STICKS[hash("gamepad_lstick_" .. direction)] = "left"
  DEVICE_STICKS[hash("gamepad_rstick_" .. direction)] = "right"
end
local UI_BLOCK = false
local block_generation = 0
local CFG = nil

-- A controller trigger is a button read from its value (plan row GC-21). Defold 1.14.1 sends
-- a trigger as an analog action from 0 to 1, every frame while it is pulled and once more at
-- 0, with `pressed` only when it reaches 0.9 and `released` as soon as it falls below 0.9
-- (engine/input/src/input.cpp). A normal pull that stops short of 0.9 never pressed, and a
-- held trigger relaxed to 0.85 let go. Here a trigger presses when its value rises to the
-- press point and lets go only below the lower release point (default_bindings.lua), and
-- note_device writes that answer into action.pressed and action.released before anything
-- reads them: the gameplay controller, player.script, menus and the Controls capture all
-- pass through it. The engine's own flags no longer decide for a trigger.
local TRIGGERS = { [hash("gamepad_ltrigger")] = true, [hash("gamepad_rtrigger")] = true }
local TRIGGER_PRESS, TRIGGER_RELEASE = 0.35, 0.25
if Bindings.trigger_points then TRIGGER_PRESS, TRIGGER_RELEASE = Bindings.trigger_points() end
-- One record per physical trigger ("<gamepad>:<action>"). It follows the trigger whoever
-- receives it (a menu that consumes input reports it through note_device too), so a trigger
-- held while a menu opens is still held, not pressed again, when gameplay sees it next.
local trigger_records = {}
-- Every script with input focus gets the same action in one frame, each in its own table,
-- and must get the same answer. All input of a frame is dispatched before any script updates,
-- so the frame ends at an update: next_frame. In a running game the boot host's update is the
-- only caller that counts ("boot", or no source: a test's explicit tick); the player's
-- begin_frame ("player") counts only where no boot host has ever ticked (a test, a probe
-- without it). Plan rows GC-21 and GC-22, third round.
local input_frame = 0
local boot_ticks = false
-- The frame of each controller's latest reported sample of any kind.
local pad_seen = {}
local frame_census
local seen_pad

function M.next_frame(source)
  if source == "player" then
    if boot_ticks then return end
  else
    boot_ticks = true
  end
  local ended = input_frame
  input_frame = input_frame + 1
  if frame_census then frame_census(ended) end
end

local function trigger_button(action_id, action)
  local index = tonumber(action.gamepad)
  if index == nil or not TRIGGERS[action_id] then return end
  seen_pad(index)
  local key = tostring(index) .. ":" .. tostring(action_id)
  local record = trigger_records[key]
  local value = tonumber(action.value)
  if value == nil then
    value = (action.pressed and 1) or (action.released and 0) or (record and record.value) or 0
  end
  value = math.abs(value)
  -- Another reader of this frame's action already decided (one frame carries one value).
  if not (record and record.frame == input_frame and record.value == value) then
    -- A trigger recorded down stays down until a report shows it below the release point, its
    -- controller departs or the census rests it: a stretch in which nobody reported it never
    -- makes a new pull (third round; every sample reaches the boot host's report).
    local was = record ~= nil and record.down == true
    local down = value >= TRIGGER_PRESS or (was and value >= TRIGGER_RELEASE)
    record = record or {}
    record.down, record.frame, record.value = down, input_frame, value
    record.index, record.id = index, action_id
    record.pressed, record.released = down and not was, was and not down
    trigger_records[key] = record
  end
  action.pressed, action.released = record.pressed, record.released
end

-- Row GC-22: since when each stick direction has been off centre, whoever received it. A menu
-- that opens asks this (stick_held_before) to tell a stick held from before it opened from a
-- fresh push. Defold sends `pressed` only at 0.9, so a quick push that stops at 0.7 looked, by
-- its first sample alone, like a stick held from before, and the menu ignored it.
local STICK_DIRECTIONS = {}
for _, stick in ipairs({ "lstick", "rstick" }) do
  for _, direction in ipairs({ "left", "right", "up", "down" }) do
    STICK_DIRECTIONS[hash("gamepad_" .. stick .. "_" .. direction)] = true
  end
end
local stick_records = {}

local function stick_run(action_id, action)
  local index = tonumber(action.gamepad)
  if index == nil or not STICK_DIRECTIONS[action_id] then return nil end
  seen_pad(index)
  local key = tostring(index) .. ":" .. tostring(action_id)
  local value = tonumber(action.value)
  if value == nil then value = (action.pressed and 1) or 0 end
  value = math.abs(value)
  local record = stick_records[key]
  if record and record.frame == input_frame and record.value == value then return record end
  record = record or {}
  -- The value of the direction's latest sample in an earlier frame, for a menu's let-go test.
  if record.frame ~= input_frame then record.prev_value = record.value or 0 end
  if value > 0 then
    -- Off centre and not put to rest since: the same push (a stretch with no report does not
    -- end it; the census rests a direction its controller stopped sending).
    if record.since == nil then record.since = input_frame end
  else
    record.since = nil
  end
  record.frame, record.value = input_frame, value
  record.index, record.id = index, action_id
  stick_records[key] = record
  return record
end

-- True when this stick direction was already off centre before this frame's input (held from
-- before a menu opened), false for a push that began this frame, nil when unknown (not a
-- controller stick, or a controller other than the active one). With `release`, the menu's
-- release threshold: a push that had fallen to it in the frame before was let go, for that
-- menu, even if it never reached zero (third round).
function M.stick_held_before(action_id, action, release)
  if not action or not STICK_DIRECTIONS[action_id] or not M.accepts_gamepad(action) then return nil end
  local record = stick_run(action_id, action)
  if not record then return nil end
  if record.since == nil or record.since >= input_frame then return false end
  if release ~= nil and (record.prev_value or 0) <= release then return false end
  return true
end

-- Whether a trigger is held as a button now (after note_device); nil for anything else. For a
-- reader that holds on a trigger over time, such as hold-to-skip a cutscene.
function M.trigger_held(action_id, action)
  local index = tonumber(action and action.gamepad)
  if index == nil or not TRIGGERS[action_id] then return nil end
  local record = trigger_records[tostring(index) .. ":" .. tostring(action_id)]
  return record ~= nil and record.down == true
end

local function forget_triggers(index)
  local prefix = tostring(index) .. ":"
  for key in pairs(trigger_records) do
    if key:sub(1, #prefix) == prefix then trigger_records[key] = nil end
  end
  for key in pairs(stick_records) do
    if key:sub(1, #prefix) == prefix then stick_records[key] = nil end
  end
end

local function reset_frame_flags(state)
  for field, source in pairs(edge_sources) do
    source.keyboard = false
    source.gamepads = {}
    state[field] = false
  end
end

local function clear_axis_sources()
  local digital = sources.digital
  digital.left, digital.right, digital.up, digital.down = {}, {}, {}, {}
  local stick = sources.left_stick
  stick.left, stick.right, stick.up, stick.down = 0, 0, 0, 0
  sources.camera.up, sources.camera.down = 0, 0
end

local function direction_active(direction_sources)
  return next(direction_sources) ~= nil
end

local function signed_axis(negative_digital, positive_digital, negative_analog, positive_analog)
  local digital = (positive_digital and 1 or 0) - (negative_digital and 1 or 0)
  local analog = (positive_analog or 0) - (negative_analog or 0)
  if math.abs(digital) >= math.abs(analog) then return digital end
  return analog
end

local function refresh_axes()
  local state = M.input_state
  local digital = sources.digital
  local stick = sources.left_stick
  state.move_x = signed_axis(
    direction_active(digital.left),
    direction_active(digital.right),
    stick.left,
    stick.right
  )
  state.move_y = signed_axis(
    direction_active(digital.down),
    direction_active(digital.up),
    stick.down,
    stick.up
  )
  state.camera_y = (sources.camera.up or 0) - (sources.camera.down or 0)
  state.left_mag = math.min(1, math.sqrt(state.move_x * state.move_x + state.move_y * state.move_y))
end

-- An analog direction's value decides (plan row GC-21). Defold sends `released` when a stick
-- direction falls below 0.9 while the stick is still pushed, with its value; the return to rest
-- has its own dispatch at value 0. Zeroing every `released` action gave one centred frame in
-- the middle of any push eased from full tilt. Without a value the flags decide, as before: a
-- press is 1, a release 0.
local function action_magnitude(action)
  local value = tonumber(action.value)
  if value == nil then return (action.pressed and not action.released) and 1 or 0 end
  value = math.abs(value)
  if value == 0 and action.pressed then value = 1 end
  return math.min(1, value)
end

local function copy_table(value)
  if type(value) ~= "table" then return value end
  local out = {}
  for key, item in pairs(value) do out[key] = item end
  return out
end

local function controller_is_selectable(record)
  return record ~= nil and record.unknown ~= true
end

local function remember_controller(action)
  local index = tonumber(action and action.gamepad)
  if index == nil then return nil end
  local existing = controllers[index] or { index = index }
  if action.gamepad_name ~= nil then existing.name = action.gamepad_name end
  if action.gamepad_guid ~= nil then existing.guid = action.gamepad_guid end
  if action.gamepad_guid_info ~= nil then
    existing.guid_info = copy_table(action.gamepad_guid_info)
  end
  if action.userid ~= nil then existing.userid = action.userid end
  if action.gamepad_unknown ~= nil then
    existing.unknown = action.gamepad_unknown and true or false
  end
  controllers[index] = existing
  if active_gamepad == nil and controller_is_selectable(existing) then
    active_gamepad = index
  end
  return index
end

local function first_connected_gamepad()
  local first = nil
  for index, record in pairs(controllers) do
    if controller_is_selectable(record) and (first == nil or index < first) then
      first = index
    end
  end
  return first
end

local function refresh_held_state(field)
  local source = held_sources[field]
  local held = next(source.keyboard) ~= nil
  if not held then
    for _, inputs in pairs(source.gamepads) do
      if next(inputs) ~= nil then
        held = true
        break
      end
    end
  end
  M.input_state[field] = held and true or false
end

local function set_held_state(field, action_id, action, held)
  local source = held_sources[field]
  local index = tonumber(action and action.gamepad)
  if index == nil then
    source.keyboard[action_id] = held and true or nil
  else
    local inputs = source.gamepads[index]
    if held then
      inputs = inputs or {}
      inputs[action_id] = true
      source.gamepads[index] = inputs
    elseif inputs then
      inputs[action_id] = nil
      if next(inputs) == nil then source.gamepads[index] = nil end
    end
  end
  refresh_held_state(field)
end

local function clear_held_state(include_keyboard)
  for field, source in pairs(held_sources) do
    if include_keyboard then source.keyboard = {} end
    source.gamepads = {}
    refresh_held_state(field)
  end
end

local function refresh_edge_state(field)
  local source = edge_sources[field]
  local active = source.keyboard
  if not active then
    for _, gamepad_edge in pairs(source.gamepads) do
      if gamepad_edge then
        active = true
        break
      end
    end
  end
  M.input_state[field] = active and true or false
end

local function set_edge_state(field, action)
  local source = edge_sources[field]
  local index = tonumber(action and action.gamepad)
  if index == nil then
    source.keyboard = true
  else
    source.gamepads[index] = true
  end
  M.input_state[field] = true
end

local function clear_edge_state(include_keyboard)
  for field, source in pairs(edge_sources) do
    if include_keyboard then source.keyboard = false end
    source.gamepads = {}
    refresh_edge_state(field)
  end
end

local function clear_gamepad_state()
  for row, pending in pairs(pending_holds) do
    for key, hold in pairs(pending) do
      if hold.action.gamepad ~= nil then pending[key] = nil end
    end
    if next(pending) == nil then pending_holds[row] = nil end
  end
  local stick = sources.left_stick
  stick.left, stick.right, stick.up, stick.down = 0, 0, 0, 0
  sources.camera.up, sources.camera.down = 0, 0
  clear_held_state(false)
  clear_edge_state(false)
  refresh_axes()
end

-- A controller that disconnected: the engine can still deliver its last samples in the frame of
-- its gamepad_disconnected (the departing packet is processed with the event, in no fixed order),
-- and they would select it again and restore its stick and trigger. Its samples are ignored
-- until it connects again (plan row GC-21, second round).
local departed = {}

local function handle_gamepad_lifecycle(action_id, action)
  if action_id == C.INPUT.GAMEPAD_CONNECTED then
    departed[tonumber(action and action.gamepad) or -1] = nil
    local index = remember_controller(action)
    if index ~= nil then
      local record = controllers[index]
      input_log(string.format(
        "[INPUT] gamepad %d connected: %s%s",
        index,
        tostring(record.name or record.guid or "unknown controller"),
        record.unknown and " (unmapped)" or ""
      ))
    end
    return true
  end

  if action_id == C.INPUT.GAMEPAD_DISCONNECTED then
    local index = tonumber(action and action.gamepad)
    if index ~= nil then
      controllers[index] = nil
      departed[index] = true
      forget_triggers(index)
      if active_gamepad == index then
        if last_device == "gamepad" and M.on_active_gamepad_lost then
          M.on_active_gamepad_lost(index)
        end
        clear_gamepad_state()
        active_gamepad = first_connected_gamepad()
      end
      input_log(string.format("[INPUT] gamepad %d disconnected", index))
    end
    return true
  end

  return false
end

function M.accepts_gamepad(action)
  local index = tonumber(action and action.gamepad)
  if index == nil then return true end
  if departed[index] then return false end
  remember_controller(action)
  return index == active_gamepad
end

function M.get_active_gamepad()
  return active_gamepad
end

-- Whether a controller is still connected as far as the registry knows (not departed).
function M.gamepad_present(index)
  index = tonumber(index)
  return index ~= nil and not departed[index] and controllers[index] ~= nil
end

-- A trigger's held state by controller and action, with no sample in hand (nil: no record).
function M.trigger_down(index, action_id)
  local record = trigger_records[tostring(index) .. ":" .. tostring(action_id)]
  if record == nil then return nil end
  return record.down == true
end

-- Menus that consume input report it here too. Device identity comes from
-- action.gamepad, not a binding name; controller index zero is valid.
-- A trigger's action.pressed and action.released are rewritten here first (see trigger_button),
-- so a reader calls this before it reads them.
function M.note_device(action_id, action)
  if not action_id or not action then return end
  -- A connection or removal goes through the registry from any reader (the boot host on the
  -- title, while loading, in Extras or the Layout Editor; a modal that consumes it), not only
  -- from a living player. Handling it twice in a frame changes nothing (third round).
  if DEVICE_LIFECYCLE[action_id] then handle_gamepad_lifecycle(action_id, action) return end
  if not M.accepts_gamepad(action) then return end
  if action.gamepad ~= nil then seen_pad(tonumber(action.gamepad)) end
  trigger_button(action_id, action)
  stick_run(action_id, action)
  if action.gamepad ~= nil then
    local stick = DEVICE_STICKS[action_id]
    if stick then
      if stick == "left" and not action.released and math.abs(tonumber(action.value) or 0) > 0.5 then
        last_device = "gamepad"
      end
    elseif action.pressed then
      last_device = "gamepad"
    end
  elseif action.pressed then
    last_device = "keyboard"
  end
end

function M.get_last_device()
  return last_device or (active_gamepad ~= nil and "gamepad" or "keyboard")
end

function M.set_active_gamepad(index)
  if index == nil then
    clear_gamepad_state()
    active_gamepad = nil
    return true
  end
  index = tonumber(index)
  if index == nil or not controller_is_selectable(controllers[index]) then return false end
  if active_gamepad ~= index then clear_gamepad_state() end
  active_gamepad = index
  return true
end

function M.get_connected_gamepads()
  local out = {}
  for index, record in pairs(controllers) do
    out[#out + 1] = {
      index = index,
      name = record.name,
      guid = record.guid,
      guid_info = copy_table(record.guid_info),
      userid = record.userid,
      unknown = record.unknown and true or false,
      active = index == active_gamepad,
    }
  end
  table.sort(out, function(a, b) return a.index < b.index end)
  return out
end

function M.reset_controllers()
  controllers = {}
  active_gamepad = nil
  clear_gamepad_state()
end

function M.clear_all()
  pending_holds = {}
  local state = M.input_state
  clear_axis_sources()
  reset_frame_flags(state)
  clear_held_state(true)
  state.move_x, state.move_y, state.left_mag = 0, 0, 0
  state.camera_y = 0
end

-- Only named nonpausing readers may hand off to Pause on focus loss.
function M.get_auto_pause_screen() return M._auto_pause_screen end

function M.set_blocked(blocked, auto_pause_screen)
  local next_state = blocked and true or false
  if next_state and not UI_BLOCK then block_generation = block_generation + 1 end
  if UI_BLOCK ~= next_state and debug_enabled() then
    input_log(string.format("[INPUT] set_blocked -> %s", tostring(next_state)))
  end
  UI_BLOCK = next_state
  M._auto_pause_screen = next_state and auto_pause_screen or nil
  if UI_BLOCK then M.clear_all() end
end

function M.get_blocked()
  return UI_BLOCK
end

-- Monotonic across sessions: gameplay may miss an entire blocked interval.
function M.block_generation() return block_generation end

-- The module outlives the game proxy. A screen that blocked input and was torn
-- down by Quit to title never clears its block, so each session starts clean.
-- Connected controllers stay known; only blocks and held input are dropped.
function M.reset_session()
  M.set_blocked(false)
  M.clear_all()
end

function M.set_config(config)
  CFG = config
end

function M.begin_frame()
  M.next_frame("player")
  reset_frame_flags(M.input_state)
end

local function set_digital_direction(action_id, action)
  local digital = sources.digital
  local name = KEYBOARD_DIRECTIONS[action_id]
  if not name then return false end
  if action.pressed then digital[name][action_id] = true end
  if action.released then digital[name][action_id] = nil end
  refresh_axes()
  return true
end

local function set_left_stick_direction(action_id, action)
  local stick = sources.left_stick
  local name = nil
  if action_id == C.INPUT.GAMEPAD_LSTICK_LEFT then name = "left"
  elseif action_id == C.INPUT.GAMEPAD_LSTICK_RIGHT then name = "right"
  elseif action_id == C.INPUT.GAMEPAD_LSTICK_UP then name = "up"
  elseif action_id == C.INPUT.GAMEPAD_LSTICK_DOWN then name = "down"
  end
  if not name then return false end
  stick[name] = action_magnitude(action)
  refresh_axes()
  return true
end

local function post_action(row)
  if row.event then TutorialPopups.on_event(row.event) end
  if row.post then
    pcall(msg.post, msg.url(row.post.url), hash(row.post.message), row.post.payload or {})
  end
end

local hold_timers = require "mvtk.player.timers"

local function hold_key(action_id, action)
  return tostring(action.gamepad == nil and "keyboard" or action.gamepad) .. ":" .. tostring(action_id)
end

local function dispatch_row(row, action_id, action, owns_press)
  if action.pressed and not owns_press then
    if row.down then set_edge_state(row.down, action) end
    if row.held then set_held_state(row.held, action_id, action, true) end
    post_action(row)
    if row.hold then
      local pending = pending_holds[row] or {}
      pending_holds[row] = pending
      local key = hold_key(action_id, action)
      -- Repeat presses do not restart a hold that is already in progress.
      if not pending[key] then
        local seconds = (Bindings.hold_seconds and Bindings.hold_seconds(row.action)) or row.hold_seconds
        assert(type(seconds) == "number" and seconds > 0, "Hold row needs a threshold: " .. row.action)
        local hold = { elapsed = 0, seconds = seconds, reference_trace = true, opening = true,
          fired = false, action = { gamepad = action.gamepad } }
        hold_timers.start_combat_window(hold, "remaining", seconds)
        pending[key] = hold
      end
    end
  end
  if action.released then
    if row.up then set_edge_state(row.up, action) end
    if row.held then set_held_state(row.held, action_id, action, false) end
    local pending = pending_holds[row]
    local key = hold_key(action_id, action)
    local hold = pending and pending[key]
    if hold then
      if not hold.fired and row.tap then set_edge_state(row.tap, action) end
      pending[key] = nil
      if next(pending) == nil then pending_holds[row] = nil end
    end
  end
end

seen_pad = function(index)
  if index ~= nil then pad_seen[index] = input_frame end
end

local LEFT_STICK_NAME = {
  [hash("gamepad_lstick_left")] = "left", [hash("gamepad_lstick_right")] = "right",
  [hash("gamepad_lstick_up")] = "up", [hash("gamepad_lstick_down")] = "down",
}

-- The engine dispatches every action of a controller that is off its rest value in every frame,
-- all to the same input stack, and every reader reports what it gets (note_device). So a stick
-- direction or a held trigger that was not reported in a frame in which its controller reported
-- something else is at rest: its last zero was lost (a departing packet, a reader that did not
-- report). It is put to rest here, and gameplay lets go of it, instead of staying pushed or held
-- with no input at all. A controller that reported nothing in the frame proves nothing (a
-- screen that reads no input, a load): the trigger's gap rule handles its next sample.
-- Window focus is not a signal: Defold 1.14.1 keeps polling and dispatching controllers while
-- the window is unfocused (hid_native.cpp, engine.cpp StepFrame has no focus gate), and an
-- iconified game neither dispatches nor updates, then sends the dirty zero itself on return.
-- Gameplay lets go of a trigger as after a real release that fires nothing: its held source
-- and its pending hold (no tap, no hold) go; no `up` edge, so a charge is cancelled, not
-- released. For a rested trigger and for a stale gameplay hold its returning sample finds.
local function rest_trigger_gameplay(action_id, index)
  local source = { gamepad = index }
  for _, row in ipairs(ACTION_ROWS) do
    if not row.unblocked and not row.axis and Bindings.is(row.action, action_id) then
      if row.held then
        local inputs = held_sources[row.held] and held_sources[row.held].gamepads[index]
        if inputs and inputs[action_id] then set_held_state(row.held, action_id, source, false) end
      end
      local pending = pending_holds[row]
      if pending then
        pending[hold_key(action_id, source)] = nil
        if next(pending) == nil then pending_holds[row] = nil end
      end
    end
  end
end

frame_census = function(ended)
  local touched = false
  for _, record in pairs(trigger_records) do
    if record.down and record.frame < ended and pad_seen[record.index] == ended then
      record.down, record.value, record.pressed, record.released = false, 0, false, false
      rest_trigger_gameplay(record.id, record.index)
    end
  end
  for _, record in pairs(stick_records) do
    if (record.value or 0) > 0 and record.frame < ended and pad_seen[record.index] == ended then
      record.value, record.since = 0, nil
      if record.index == active_gamepad then
        local name = LEFT_STICK_NAME[record.id]
        if name then sources.left_stick[name] = 0; touched = true end
        for _, row in ipairs(ACTION_ROWS) do
          if row.axis and Bindings.is(row.action, record.id) then
            sources.camera[row.axis == "camera_up" and "up" or "down"] = 0
            touched = true
          end
        end
      end
    end
  end
  if touched then refresh_axes() end
end

-- A player-owned press still passes device/UI checks. Keep its release so a
-- button held before the player took ownership is cleared normally.
function M.on_input(action_id, action, owned_action)
  action = action or {}

  -- Lifecycle events must be processed even while a UI blocks gameplay.
  if handle_gamepad_lifecycle(action_id, action) then return false end
  if not M.accepts_gamepad(action) then return false end

  M.note_device(action_id, action)

  -- Pause and settings remain available while another UI owns gameplay input.
  for _, row in ipairs(ACTION_ROWS) do
    if row.unblocked and action.pressed and Bindings.is(row.action, action_id) then
      dispatch_row(row, action_id, action)
      return false
    end
  end
  if M.get_blocked() then return false end

  if action.pressed and debug_enabled() then
    local labels = {}
    if KEYBOARD_DIRECTIONS[action_id] == "up" or action_id == C.INPUT.GAMEPAD_LSTICK_UP then labels[#labels + 1] = "UP" end
    for _, row in ipairs(ACTION_ROWS) do
      if not row.unblocked and not row.axis and Bindings.is(row.action, action_id) then
        labels[#labels + 1] = row.action
      end
    end
    if #labels > 0 then
      input_log(string.format("[INPUT] pressed id=%s -> %s", tostring(action_id), table.concat(labels, ",")))
    end
  end

  -- A trigger that is not held as a button leaves no gameplay hold behind it (a hold or a
  -- pending hold timer whose release went unseen ends here, firing nothing).
  if TRIGGERS[action_id] and action.gamepad ~= nil and not action.released and not action.pressed then
    if M.trigger_held(action_id, action) == false then rest_trigger_gameplay(action_id, tonumber(action.gamepad)) end
  end

  set_digital_direction(action_id, action)
  set_left_stick_direction(action_id, action)

  local camera_set = false
  for _, row in ipairs(ACTION_ROWS) do
    if not row.unblocked and Bindings.is(row.action, action_id) then
      if row.axis then
        if not camera_set then
          sources.camera[row.axis == "camera_up" and "up" or "down"] = action_magnitude(action)
          refresh_axes()
          camera_set = true
        end
      else
        dispatch_row(row, action_id, action, row.action == owned_action)
      end
    end
  end
  return true
end

function M.end_frame(dt)
  for row, pending in pairs(pending_holds) do
    for _, hold in pairs(pending) do
      if not hold.fired then
        local frame = math.max(0, tonumber(dt) or 0)
        local scale = hold_timers.combat_scale(frame)
        local count = frame
        if frame > 0 then
          if not hold_timers.combat_reference_frame(frame, scale) then
            hold.reference_trace = false
            if hold.opening then count = math.max(frame, hold_timers.REFERENCE_STEP * scale) end
          end
          hold.opening = false
        end
        local ready = hold_timers.tick_combat_deadline(hold, "remaining", count, scale)
        if hold.reference_trace then
          hold.elapsed = hold.elapsed + frame
          ready = hold.elapsed >= hold.seconds
        end
        if ready then
          set_edge_state(row.hold, hold.action)
          hold.fired = true
        end
      end
    end
  end
  local state = M.input_state
  refresh_axes()
  local debug_movement = (CFG and CFG.debug_movement) or PS.debug_movement
  if debug_movement and state.slide_held then
    input_log(string.format("[INPUT] slide_held=%s, move_x=%.3f",
      tostring(state.slide_held), state.move_x))
  end
  return state
end

function M.get_state()
  return M.input_state
end

return M
