-- mvtk/player/player_death.lua
-- Death transition and dead-body ground snapping extracted from player.script.

local PlayerState = require "mvtk.player.player_state"
local PlayerHost = require "mvtk.player.player_host"
local GameEvents = require "mvtk.core.game_events"
local BonePhysics = require "mvtk.player.bone_physics"
local M = {}
local guards = {}

-- Only active, transient protections may cancel a death before its side effects.
function M.register_guard(id, fn)
  assert(type(id) == "string" and id ~= "" and type(fn) == "function")
  guards[id] = fn
end
function M.unregister_guard(id) guards[id] = nil end

local DEATH_SETTLE_VY = -240
local AttackExecutor
local C
local GROUND_GROUPS

local clear_all_movement_contact_hitboxes = function() end
local anim_once_lock = function() end
local sync_player_position = function() end

function M.configure(opts)
  opts = opts or {}
  DEATH_SETTLE_VY = opts.DEATH_SETTLE_VY or DEATH_SETTLE_VY
  AttackExecutor = opts.AttackExecutor or AttackExecutor
  C = opts.C or C
  GROUND_GROUPS = opts.GROUND_GROUPS or GROUND_GROUPS
  clear_all_movement_contact_hitboxes = opts.clear_all_movement_contact_hitboxes or clear_all_movement_contact_hitboxes
  anim_once_lock = opts.anim_once_lock or anim_once_lock
  sync_player_position = opts.sync_player_position or sync_player_position
end

local function play_death_clip(self)
  self._death_clip_pending = nil
  anim_once_lock(self, "death", 1.0, { blend = 0.12, allow_movement = false })
end

-- The death screen (developer/ui/menus/death_menu.gui_script) holds the game
-- once the body is at rest, so a body that died in the air is seen to fall.
local function tell_death_screen(id)
  pcall(msg.post, (C and C.URL and C.URL.DEATH_GUI) or "main:/death_gui#death", id)
end

-- The body has come to rest: it stops, and a death clip held back while it fell plays now.
local function come_to_rest(self)
  self.vy = 0
  self._death_settled = true
  if self._death_clip_pending then
    play_death_clip(self)
    tell_death_screen(hash("death_body_at_rest"))
  end
end

function M.trigger_death(self, reason)
  if self._is_dead then return end
  local ids = {}
  for id in pairs(guards) do ids[#ids+1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    if guards[id] and guards[id](self, reason) == true then return end
  end
  PlayerHost.reset(self, "death")
  PlayerState.cancel_ground_pound(self)
  local timers = require "mvtk.player.timers"
  timers.clear_window(self, "_backdash_t")
  timers.clear_window(self, "_backdash_cool")
  timers.clear_window(self, "_platform_drop_t")
  timers.clear_window(self, "_one_way_ground_bypass_t")
  print("========================================")
  print("[PLAYER] ⚠️ PLAYER DEATH TRIGGERED! Reason:", reason or "unknown")
  print("========================================")
  require("mvtk.game.death_drop").capture_death(self)
  self._is_dead = true
  require("mvtk.world.water_registry").set_player_alive(false)
  GameEvents.emit("player_died", { reason = reason or "unknown" })
  self.health = 0
  require("mvtk.player.resources").clamp_health(self)
  -- Let gravity finish pulling us down so the corpse settles on ground.
  self.vx = 0
  self._jump_cut_pending = nil
  self.vy = math.min(self.vy or 0, DEATH_SETTLE_VY)
  self._control_locked = true
  self._death_settled = false
  self._attack = nil  -- Clear any in-progress attack
  AttackExecutor.cancel(self)
  clear_all_movement_contact_hitboxes(self)
  -- A body that dies in the air falls first and plays its death clip where it
  -- comes to rest (snap_dead_to_ground); played at once, the clip ran out in
  -- the air and the body dropped already lying down.
  self._death_clip_pending = not self.grounded or nil
  if self._death_clip_pending then tell_death_screen(hash("death_body_falling")) else play_death_clip(self) end
  pcall(msg.post, msg.url("main:/mode_hud#mode_hud"), hash("hud_health"), {
    hp = 0,
    hp_max = self.max_health
  })
  local death_msg_id = C.MSG and C.MSG.PLAYER_DIED or hash("mvtk_player_died")
  local main_url = msg.url("main:/main_go#script")
  print("[PLAYER] 📤 Sending death message:", death_msg_id, "to:", main_url)
  msg.post(main_url, death_msg_id, {
    reason = reason or "unknown"
  })
  print("[PLAYER] Death message sent successfully")
end

function M.snap_dead_to_ground(self, collision)
  -- A bone-physics hero lies with his soles on the ground (collider_bounds.stand).
  local Bounds = require "mvtk.player.collider_bounds"
  local half_h = self.death_collider_half_height
    or (Bounds.bone_feet(self._bone_physics) and Bounds.stand(self)) or self.collider_half_height or 60
  local adjust = self.foot_floor_adjust or 0

  -- Prefer the ground hit we already got from BonePhysics.
  local hit_y = collision and collision.ground_hit and collision.ground_hit.y
  if not hit_y then
    -- Cast down from the current position to find the nearest ground.
    local origin = self.pos + vmath.vector3(0, half_h, 0)
    local target = origin - vmath.vector3(0, half_h * 3, 0)
    local hit = BonePhysics.raycast_without_inverted(origin, target, GROUND_GROUPS)
    if hit and hit.position then
      hit_y = hit.position.y
    end
  end

  if hit_y then
    local desired_y = hit_y + half_h - adjust
    if math.abs((self.pos.y or 0) - desired_y) > 0.05 then
      self.pos.y = desired_y
      sync_player_position(self)
    end
    come_to_rest(self)
  elseif M.below_room(self) then
    -- No ground will come: the body fell out of its room's bounds (a pit, the
    -- void under the world). It rests there instead of falling for ever under
    -- the death screen's hold.
    come_to_rest(self)
  end
end

-- Whether the body's top is below the bottom of the room it is in.
function M.below_room(self)
  local Rooms = require "mvtk.map.streaming.room_manager"
  local room = Rooms.get_current_room and Rooms.get_current_room()
  local bounds = room and Rooms.get_room_bounds and Rooms.get_room_bounds(room)
  if not (bounds and tonumber(bounds.min_y) and self.pos) then return false end
  local Bounds = require "mvtk.player.collider_bounds"
  local top = Bounds.bone_feet(self._bone_physics) and Bounds.standing_top(self) or (self.collider_half_height or 60)
  return self.pos.y + top < bounds.min_y
end

return M
