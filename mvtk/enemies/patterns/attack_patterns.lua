-- mvtk/enemies/patterns/attack_patterns.lua
-- Enemy attack pattern helpers and behaviours

local C = require "mvtk.core.constants"
local Geometry = require "mvtk.combat.attack_geometry"
local EnemySpeed = require "mvtk.enemies.enemy_speed"

local M = {}

local function play_attack_anim(self, state, guard_tell)
  if self and self.play_attack_animation then
    pcall(self.play_attack_animation, self, state or "attack", guard_tell)
  end
end

local function positive_number(value, fallback)
  local n = tonumber(value)
  if n and n > 0 then
    return n
  end
  return fallback
end

local function nonnegative_number(value, fallback)
  local n = tonumber(value)
  if n and n >= 0 then
    return n
  end
  return fallback
end

local function shoot_cooldown(self, fallback)
  return positive_number(self and self.shoot_cooldown, fallback)
end

local function projectile_speed(self, fallback)
  return EnemySpeed.final(self, "projectile_speed", positive_number(self and self.projectile_speed, fallback))
end

local function enemy_tuning(self, ...)
  local config = self and self.enemy_type_config
  for i = 1, select("#", ...) do
    local key = select(i, ...)
    local value = positive_number(self and self[key], nil)
    if value then
      return value, key
    end
    value = positive_number(config and config[key], nil)
    if value then
      return value, key
    end
  end
  return nil
end

local function enemy_nonnegative_tuning(self, ...)
  local config = self and self.enemy_type_config
  for i = 1, select("#", ...) do
    local key = select(i, ...)
    local value = nonnegative_number(self and self[key], nil)
    if value ~= nil then
      return value
    end
    value = nonnegative_number(config and config[key], nil)
    if value ~= nil then
      return value
    end
  end
  return nil
end

local function movement_speed(self, fallback)
  return EnemySpeed.final(self, "speed", positive_number(self and self.speed, fallback or 80))
end

local function effective_chase_speed(self, fallback)
  local config = self and self.enemy_type_config
  local absolute = positive_number(self and self.chase_speed, nil)
    or positive_number(config and config.chase_speed, nil)
    or positive_number(self and self.speed, fallback or 100)
  return EnemySpeed.chase(self, absolute, config and config.chase_speed_mult)
end

local function scaled_movement_tuning(self, ...)
  local value, key = enemy_tuning(self, ...)
  return value and EnemySpeed.final(self, key, value) or nil
end

local function target_within_detection(self, target)
  if not target then return false end
  local detection_range = enemy_tuning(self, "attack_detection_range")
    or positive_number(self and self._detection_range, nil)
    or enemy_tuning(self, "detection_range")
  return not detection_range or Geometry.distance_2d(self.pos, target) <= detection_range
end

local function face_direction(self, direction)
  local x
  if type(direction) == "number" then
    x = direction
  else
    x = tonumber(direction and direction.x) or 0
  end
  if x == 0 then return end
  self.facing = x > 0 and 1 or -1
  pcall(sprite.set_hflip, "#sprite", self.facing < 0)
end

local function player_position()
  local player_url = C.URL and C.URL.PLAYER
  if not player_url then
    return nil
  end
  local ok, pos = pcall(go.get_position, player_url)
  if ok then
    return pos
  end
  return nil
end

function M.idle()
  return { update = function(self, dt) end }
end

function M.patrol_horizontal()
  local dir = 1
  local Terrain = require "mvtk.enemies.patrol_terrain"
  return {
    update = function(self, dt)
      if self._ledge_blocked_dir == dir or Terrain.wall(self, "x", dir, dt) then dir = -dir end
      local patrol_distance = self.patrol_distance or self.patrol_width
      local span = patrol_distance and patrol_distance * 0.5 or self.patrol_width or 64
      Terrain.request(self, "x", dir * movement_speed(self, 80))
      if self.pos.x > self.start_pos.x + span then dir = -1 elseif self.pos.x < self.start_pos.x - span then dir = 1 end
    end
  }
end

function M.patrol_vertical()
  local dir = 1
  local Terrain = require "mvtk.enemies.patrol_terrain"
  return {
    update = function(self, dt)
      local height = self.hover_height or self.patrol_height or 48
      if Terrain.wall(self, "y", dir, dt) then dir = -dir end
      Terrain.request(self, "y", dir * movement_speed(self, 80))
      if self.pos.y > self.start_pos.y + height then dir = -1 elseif self.pos.y < self.start_pos.y - height then dir = 1 end
    end
  }
end

local function update_chase(self, grounded)
  self._simple_movement_state = "idle"
  local target = player_position()
  if not target then
    self.vel.x = 0
    self.vel.y = 0
    return
  end
  local len = Geometry.distance_2d(self.pos, target)
  local detection_range = self._detection_range or math.huge
  if len > 0 and len <= detection_range then
    self._simple_movement_state = "chase"
    local chase_speed = effective_chase_speed(self, 100)
    if grounded then
      local dx = target.x - self.pos.x
      self.vel.x = dx == 0 and 0 or (dx > 0 and chase_speed or -chase_speed)
      self.vel.y = 0
    else
      local aim = Geometry.aim_vector(self.pos, target)
      self.vel.x = aim.x * chase_speed
      self.vel.y = aim.y * chase_speed
    end
  else
    self.vel.x = 0
    self.vel.y = 0
  end
end

function M.chase_ground()
  return {
    update = function(self, dt)
      update_chase(self, true)
    end
  }
end

function M.chase_flying()
  return {
    update = function(self, dt)
      update_chase(self, false)
    end
  }
end

-- Direct legacy pattern id. New resolution chooses an explicit ground/flying
-- variant, while pattern1 and old scripts retain their historical contract.
function M.chase_player()
  return {
    update = function(self, dt)
      update_chase(self, self._grounded_movement == true)
    end
  }
end

function M.ground_patrol_chase()
  local state = "patrol"
  local patrol_dir = 1
  local patrol_origin
  local Terrain = require "mvtk.enemies.patrol_terrain"

  local function set_state(self, next_state)
    state = next_state
    self._simple_movement_state = next_state
  end

  return {
    -- Read only when an observer requests a label; no update-path work.
    get_state = function() return state end,
    update = function(self, dt)
      local target = player_position()
      local detection_range = self._detection_range or 200
      local disengage_range = enemy_tuning(self, "disengage_range", "return_range")
        or (detection_range * 1.25)
      local distance = target and Geometry.distance_2d(self.pos, target) or math.huge

      if target and distance <= detection_range then
        set_state(self, "chase")
      elseif state == "chase" and distance > disengage_range then
        set_state(self, "return")
      end

      if state == "chase" then
        local dx = (target.x or 0) - (self.pos.x or 0)
        local speed = effective_chase_speed(self, 100)
        self.vel.x = dx == 0 and 0 or (dx > 0 and speed or -speed)
        self.vel.y = 0
        return
      end

      local patrol_distance = self.patrol_distance or self.patrol_width
      local span = patrol_distance and patrol_distance * 0.5 or self.patrol_width or 64
      local start_x = (self.start_pos and self.start_pos.x) or self.pos.x

      if state == "return" then
        local dx = start_x - (self.pos.x or 0)
        if math.abs(dx) <= 2 then
          set_state(self, "patrol")
          patrol_dir = patrol_dir < 0 and -1 or 1
        else
          local return_dir = dx > 0 and 1 or -1
          local wall = Terrain.wall(self, "x", return_dir, dt)
          if self._ledge_blocked_dir == return_dir or wall then
            set_state(self, "patrol")
            patrol_dir = -return_dir
            if wall or math.abs(self.pos.x - (patrol_origin or start_x)) > span then
              patrol_origin = self.pos.x
            end
          else
            Terrain.request(self, "x", return_dir * movement_speed(self, 80))
            self.vel.y = 0
            return
          end
        end
      end

      if self._ledge_blocked_dir == patrol_dir or Terrain.wall(self, "x", patrol_dir, dt) then
        patrol_dir = -patrol_dir
      end
      Terrain.request(self, "x", patrol_dir * movement_speed(self, 80))
      self.vel.y = 0
      start_x = patrol_origin or start_x
      if self.pos.x > start_x + span then
        patrol_dir = -1
      elseif self.pos.x < start_x - span then
        patrol_dir = 1
      end
      self._simple_movement_state = "patrol"
    end,
  }
end

function M.ghost_float()
  local patrol_dir = 1
  local triggered = false
  local Terrain = require "mvtk.enemies.patrol_terrain"
  return {
    update = function(self, dt)
      local detection_range = self._detection_range or 200
      local speed = movement_speed(self, 80)

      -- Check player distance
      local target = player_position()
      local player_dist = math.huge
      if target then
        player_dist = Geometry.distance_2d(self.pos, target)
      end

      -- Once triggered, chase permanently within the room
      if not triggered and player_dist <= detection_range then
        triggered = true
      end

      local chasing = triggered and target
      local target_y
      if chasing then
        -- Chase: float toward player
        if player_dist > 0 then
          local aim = Geometry.aim_vector(self.pos, target)
          local chase_speed = effective_chase_speed(self, 80)
          self.vel.x = aim.x * chase_speed
          self.vel.y = aim.y * chase_speed
        else
          self.vel.x = 0
          self.vel.y = 0
        end

        -- Close players make the ghost evade toward a bounded height above
        -- them. Clamp the last step so the rise cannot overshoot its target;
        -- once it is there, stop adding upward velocity instead of climbing
        -- forever toward the room ceiling.
        local rise_range = enemy_tuning(self, "rise_range", "evade_range") or 72
        target_y = target.y
        if player_dist <= rise_range then
          local rise_height = enemy_tuning(self, "rise_height", "evade_height") or 64
          local rise_speed = scaled_movement_tuning(self, "rise_speed", "evade_speed")
            or math.max(24, speed * 0.75)
          local desired_y = (target.y or 0) + rise_height
          local rise_delta = desired_y - (self.pos.y or 0)
          if rise_delta > 1 then
            target_y = desired_y
            local safe_dt = math.max(tonumber(dt) or 0, 0.000001)
            self.vel.y = math.min(rise_speed, rise_delta / safe_dt)
          elseif math.abs(rise_delta) <= 1 then
            self.vel.y = 0
          end
        end
      end

      local blocked = self._ghost_room_block
      if dt > 0 then
        if blocked then
          local edge = Terrain.room_edge(self, blocked.axis, blocked.direction)
          local destination = chasing and (blocked.axis == "x" and target.x or target_y)
          if not edge or not destination or (destination - edge) * blocked.direction <= 0 then blocked = nil end
        end
        if chasing and not blocked then
          if Terrain.at_room_edge(self, "x", self.vel.x) then
            local dir = self.vel.x > 0 and 1 or -1
            blocked, patrol_dir = {axis = "x", direction = dir}, -dir
          elseif math.abs(target.x - self.pos.x) <= 1
              and Terrain.at_room_edge(self, "y", self.vel.y) then
            -- An open horizontal pursuit can slide along the vertical edge.
            local dir = self.vel.y > 0 and 1 or -1
            blocked = {axis = "y", direction = dir}
          end
        end
        self._ghost_room_block = blocked
      end

      if not chasing or blocked then
        -- Patrol: horizontal float with gentle sine bob
        local span = self.patrol_width or 64
        if dt > 0 and Terrain.at_room_edge(self, "x", patrol_dir) then patrol_dir = -patrol_dir end
        self.vel.x = patrol_dir * speed * 0.6
        self.vel.y = math.sin((self.pos.x - self.start_pos.x) * 0.04) * speed * 0.3

        if self.pos.x > self.start_pos.x + span then
          patrol_dir = -1
        elseif self.pos.x < self.start_pos.x - span then
          patrol_dir = 1
        end
      end

      -- Face direction of movement
      if self.vel.x ~= 0 then
        self.facing = self.vel.x > 0 and 1 or -1
        pcall(sprite.set_hflip, "#sprite", self.facing < 0)
      end
    end
  }
end

function M.swoop_attack()
  local timer_epsilon = 0.000001
  local state = "waiting"
  local swoop_dir = vmath.vector3(1, 0, 0)
  local swoop_speed = 0
  local swoop_remaining = 0
  local dart_dir = 1
  local dart_speed = 0
  local dart_interval = 0
  local dart_remaining = 0
  local dart_vertical_speed = 0

  local function apply_swoop_velocity(self)
    self._patrol_vx, self._patrol_vy = nil, nil
    self.vel.x = swoop_dir.x * swoop_speed
    self.vel.y = swoop_dir.y * swoop_speed
    face_direction(self, swoop_dir)
  end

  local function apply_dart_velocity(self, target)
    self._patrol_vx, self._patrol_vy = nil, nil
    self.vel.x = dart_dir * dart_speed
    if target then
      local dy = (target.y or 0) - (self.pos.y or 0)
      self.vel.y = math.max(-dart_vertical_speed, math.min(dart_vertical_speed, dy))
    else
      self.vel.y = 0
    end
    face_direction(self, dart_dir)
  end

  return {
    -- Read only when an observer requests a label; no update-path work.
    get_state = function() return state end,
    update = function(self, dt)
      dt = math.max(0, tonumber(dt) or 0)

      if state == "waiting" then
        self.vel.x = 0
        self.vel.y = 0

        local target = player_position()
        if not target then return end
        local detection_range = enemy_tuning(self, "swoop_detection_range")
          or self._detection_range
          or enemy_tuning(self, "detection_range")
          or 220
        if Geometry.distance_2d(self.pos, target) > detection_range then
          return
        end

        -- Lock the opening dive to the player's position at detection. After
        -- this one 2D swoop, the bat stays awake and darts until it dies.
        swoop_dir = Geometry.aim_vector(self.pos, target)
        swoop_speed = scaled_movement_tuning(self, "swoop_speed", "charge_speed")
          or (movement_speed(self, 80) * 2.5)
        local swoop_duration = enemy_tuning(self, "swoop_duration", "charge_duration") or 0.55
        dart_speed = scaled_movement_tuning(self, "dart_speed") or (movement_speed(self, 80) * 1.5)
        dart_interval = enemy_tuning(self, "dart_interval") or 0.85
        dart_vertical_speed = scaled_movement_tuning(self, "dart_vertical_speed")
          or (movement_speed(self, 80) * 0.6)
        dart_dir = swoop_dir.x < 0 and -1 or 1

        state = "swoop"
        play_attack_anim(self, "attack")
        apply_swoop_velocity(self)
        -- The triggering frame already moves along the locked dive vector.
        swoop_remaining = math.max(0, swoop_duration - dt)
        if swoop_remaining <= timer_epsilon then
          state = "dart"
          dart_remaining = dart_interval
        end
        return
      end

      if state == "swoop" then
        apply_swoop_velocity(self)
        swoop_remaining = swoop_remaining - dt
        if swoop_remaining <= timer_epsilon then
          state = "dart"
          dart_remaining = dart_interval
        end
        return
      end

      -- Darts never pause or return to the perch. Reverse horizontal travel on
      -- the configured interval and gently track the player's current height.
      dart_remaining = dart_remaining - dt
      while dart_remaining <= timer_epsilon do
        dart_dir = -dart_dir
        face_direction(self, dart_dir)
        play_attack_anim(self, "attack")
        dart_remaining = dart_interval + dart_remaining
      end
      apply_dart_velocity(self, player_position())
    end,
  }
end

function M.melee_swipe()
  local timer_epsilon = 0.000001
  local cooldown = 0
  local windup = 0
  local swiping = false
  local swipe_dir = 1
  local swipe_range = 72
  local swipe_height = 56
  local swipe_cooldown = 1.4
  local covered = false

  local function target_in_front(self, target)
    local center = vmath.vector3(
      (self.pos.x or 0) + swipe_dir * swipe_range * 0.5,
      self.pos.y or 0,
      self.pos.z or 0
    )
    return Geometry.point_in_box(center, swipe_range * 0.5, swipe_height, target)
  end

  local function strike(self, target)
    if target and target_in_front(self, target) and type(self.strike_player) == "function" then
      if require("mvtk.player.crouch_cover").blocks((self.pos.y or 0) - swipe_height) then
        return true
      end
      self.strike_player(self, {
        direction = swipe_dir,
        damage = enemy_nonnegative_tuning(self, "swipe_damage", "attack_damage", "damage")
          or positive_number(self._attack_contact_damage or self.contact_damage, 1),
        knockback = enemy_tuning(self, "swipe_knockback", "knockback_force")
          or positive_number(self.contact_knockback_px, 180),
        knockback_y = enemy_nonnegative_tuning(self, "swipe_knockback_y", "attack_knockback_y") or 80,
        stun_t = enemy_nonnegative_tuning(self, "swipe_stun_t", "attack_stun_t") or 0.1,
        damage_type = "physical",
        source_attack = "melee_swipe",
        parryable = self.attack_parryable == true,
      })
    end
    return false
  end

  local function finish_swipe(self)
    swiping = false
    covered = strike(self, player_position())
    cooldown = swipe_cooldown
  end

  return {
    -- Read only when an observer requests a label; no update-path work.
    get_state = function() return swiping and "windup" or (cooldown > 0 and "cooldown" or "ready") end,
    update = function(self, dt)
      dt = math.max(0, tonumber(dt) or 0)

      if swiping then
        -- Movement patterns execute first, so explicitly plant the mummy for
        -- every windup frame before delivering exactly one strike callback.
        self.vel.x = 0
        self.vel.y = 0
        windup = windup - dt
        if windup <= timer_epsilon then
          finish_swipe(self)
        end
        return
      end

      -- A previously refused swipe can still land while its box overlaps.
      -- Losing the overlap or starting a later swing retires this retry.
      if covered then covered = strike(self, player_position()) end
      if cooldown > 0 then
        cooldown = math.max(0, cooldown - dt)
        return
      end

      local target = player_position()
      if not target then return end

      swipe_range = enemy_tuning(self, "swipe_range", "attack_range", "melee_range") or 72
      swipe_height = enemy_tuning(self, "swipe_height", "attack_height", "melee_height") or 56
      local dx = (target.x or 0) - (self.pos.x or 0)
      local dy = math.abs((target.y or 0) - (self.pos.y or 0))
      if math.abs(dx) > swipe_range or dy > swipe_height then
        return
      end

      swipe_dir = dx < 0 and -1 or 1
      face_direction(self, swipe_dir)
      swipe_cooldown = enemy_nonnegative_tuning(self, "swipe_cooldown", "attack_cooldown")
      if swipe_cooldown == nil then swipe_cooldown = 1.4 end
      windup = enemy_nonnegative_tuning(self, "swipe_windup", "attack_windup")
      if windup == nil then windup = 0.25 end
      -- The triggering update is already a planted windup frame.
      windup = math.max(0, windup - dt)
      covered = false
      swiping = true
      self.vel.x = 0
      self.vel.y = 0
      play_attack_anim(self, "attack")

      require("mvtk.combat.attack_tells").windup(self, self.attack_parryable == true)

      if windup <= timer_epsilon then
        finish_swipe(self)
      end
    end,
  }
end

function M.flee_player()
  return {
    update = function(self, dt)
      local target = player_position()
      if target then
        local len = Geometry.distance_2d(target, self.pos)
        if len > 0 then
          local away = Geometry.aim_vector(target, self.pos)
          local speed = movement_speed(self, 100)
          self.vel.x = away.x * speed
          self.vel.y = away.y * speed
        end
      end
    end
  }
end

function M.aimed_shot()
  -- Resolve defaults at pattern creation (spawn/apply), never copy creator
  -- overrides every frame. Detection stays lazy: its module creates a msg.url.
  local defaults = require("developer.config.runtime_settings").section(
    "enemy_defaults", require "developer.config.enemy_defaults")
  local angle, cooldown, burst_left, animation = nil, 0, 0, nil
  local function wrap(degrees) return (degrees + 180) % 360 - 180 end
  local function boolean(self, key)
    local value = self.enemy_type_config and self.enemy_type_config[key]
    if value == nil then value = defaults[key] end
    return value == true
  end
  return {
    get_state = function() return burst_left > 0 and "burst" or (cooldown > 0 and "cooldown" or "aim") end,
    update = function(self, dt)
      cooldown = cooldown - dt
      local Detection = require "mvtk.enemies.detection"
      local target = Detection.get_player_position()
      if not target_within_detection(self, target) then return end
      -- Match spawn_projectile's first sweep origin, including body scale.
      local origin = go.get_position() + vmath.vector3(0, 18 * (self._body_scale or 1), 0)
      local speed = projectile_speed(self, 300)
      local lead = enemy_nonnegative_tuning(self, "aim_lead") or defaults.aim_lead
      if lead > 0 then
        local velocity = Detection.get_player_velocity()
        if velocity then target = target + velocity * (Geometry.distance_2d(origin, target) / speed * lead) end
      end
      local mount = self.aim_mount
      if not mount or mount == "" or mount == "type_default" then
        mount = self.enemy_type_config and self.enemy_type_config.aim_mount
      end
      local arc = defaults.aim_mounts[mount] or defaults.aim_mounts[defaults.default_aim_mount]
      local centre, half = arc.centre, arc.half_width
      local desired = wrap(math.deg(math.atan2(target.y - origin.y, target.x - origin.x)) - centre)
      local in_arc = half >= 180 or math.abs(desired) <= half + 0.000001
      desired = math.max(-half, math.min(half, desired))
      angle = angle or 0 -- Offset from the mount centre, independent of sprite facing.
      local delta = half >= 180 and wrap(desired - angle) or desired - angle
      local step = (enemy_tuning(self, "aim_turn_speed") or defaults.aim_turn_speed) * dt
      angle = angle + math.max(-step, math.min(step, delta))
      if half >= 180 then angle = wrap(angle) end
      local radians = math.rad(centre + angle)
      if boolean(self, "aim_rotates_body") then go.set_rotation(vmath.quat_rotation_z(radians)) end
      local error_angle = half >= 180 and wrap(desired - angle) or desired - angle
      local tolerance = enemy_nonnegative_tuning(self, "aim_tolerance") or defaults.aim_tolerance
      if in_arc and math.abs(error_angle) <= tolerance and cooldown <= 0.000001
          and (not boolean(self, "aim_line_of_sight") or physics.raycast(
            origin, target, require("mvtk.core.surface_classifier").RAYCAST.TERRAIN) == nil) then
        if burst_left == 0 then
          burst_left = math.max(1, math.floor(enemy_tuning(self, "burst_count") or defaults.burst_count))
        end
        self.spawn_projectile(self, vmath.vector3(math.cos(radians), math.sin(radians), 0), speed)
        -- The shared spawner may have selected the generic attack state for an
        -- archetype-only enemy; explicitly select the ranged state after it.
        play_attack_anim(self, "ranged_attack")
        animation = "ranged_attack"
        burst_left = burst_left - 1
        cooldown = burst_left > 0 and (enemy_tuning(self, "burst_interval") or defaults.burst_interval)
          or shoot_cooldown(self, 1.5)
      elseif math.abs(error_angle) > tolerance and animation ~= "aim" then
        play_attack_anim(self, "aim")
        animation = "aim"
      end
    end
  }
end

function M.shoot_straight()
  local cd = 0
  return {
    -- Read only when an observer requests a label; no update-path work.
    get_state = function() return cd > 0 and "cooldown" or "ready" end,
    update = function(self, dt)
      cd = cd - dt
      if cd <= 0 then
        local dir = 1
        local target = player_position()
        if not target_within_detection(self, target) then
          cd = shoot_cooldown(self, 1.0)
          return
        end
        if target.x < self.pos.x then dir = -1 end
        self.spawn_projectile(self, dir, projectile_speed(self, 300))
        cd = shoot_cooldown(self, 1.0)
      end
    end
  }
end

function M.shoot_spread()
  local cd = 0
  return {
    -- Read only when an observer requests a label; no update-path work.
    get_state = function() return cd > 0 and "cooldown" or "ready" end,
    update = function(self, dt)
      cd = cd - dt
      if cd <= 0 then
        local target = player_position()
        if not target_within_detection(self, target) then
          cd = shoot_cooldown(self, 1.2)
          return
        end
        for _, angle in ipairs(Geometry.compute_spread_angles(3, math.deg(0.4), 0)) do
          self.spawn_projectile(self, math.cos(angle) >= 0 and 1 or -1, projectile_speed(self, 300))
        end
        cd = shoot_cooldown(self, 1.2)
      end
    end
  }
end

function M.shoot_burst()
  local cd, shots = 0, 0
  return {
    -- Read only when an observer requests a label; no update-path work.
    get_state = function() return shots > 0 and "burst" or (cd > 0 and "cooldown" or "ready") end,
    update = function(self, dt)
      cd = cd - dt
      if cd <= 0 then
        local target = player_position()
        if not target_within_detection(self, target) then
          cd = shoot_cooldown(self, 2.0)
          return
        end
        self.spawn_projectile(self, 1, projectile_speed(self, 300))
        shots = shots + 1
        if shots >= 5 then
          cd = shoot_cooldown(self, 2.0)
          shots = 0
        else
          cd = 0.1
        end
      end
    end
  }
end

function M.shoot_circle()
  local cd = 0
  return {
    -- Read only when an observer requests a label; no update-path work.
    get_state = function() return cd > 0 and "cooldown" or "ready" end,
    update = function(self, dt)
      cd = cd - dt
      if cd <= 0 then
        local target = player_position()
        if not target_within_detection(self, target) then
          cd = shoot_cooldown(self, 3.0)
          return
        end
        for i=0,7 do
          local angle = i * math.pi * 0.25
          local dir = vmath.vector3(math.cos(angle), math.sin(angle), 0)
          self.spawn_projectile(self, dir, projectile_speed(self, 300))
        end
        cd = shoot_cooldown(self, 3.0)
      end
    end
  }
end

function M.shoot_random()
  local cd = 0
  return {
    -- Read only when an observer requests a label; no update-path work.
    get_state = function() return cd > 0 and "cooldown" or "ready" end,
    update = function(self, dt)
      cd = cd - dt
      if cd <= 0 then
        local target = player_position()
        if not target_within_detection(self, target) then
          cd = shoot_cooldown(self, 0.8)
          return
        end
        local dir = (math.random()<0.5) and -1 or 1
        self.spawn_projectile(self, dir, projectile_speed(self, 300))
        cd = shoot_cooldown(self, 0.8)
      end
    end
  }
end

function M.dash_attack()
  local timer_epsilon = 0.000001
  local cooldown = 0
  local dash_time = 0
  local dash_dir = 1
  local dash_speed = 0
  return {
    -- Read only when an observer requests a label; no update-path work.
    get_state = function() return dash_time > 0 and "active" or (cooldown > 0 and "cooldown" or "ready") end,
    update = function(self, dt)
      dt = math.max(0, tonumber(dt) or 0)
      cooldown = cooldown - dt
      if cooldown <= timer_epsilon then cooldown = 0 end

      -- Movement patterns run before attack patterns and may replace velocity
      -- every frame. Reapply the locked dash vector for its full duration.
      if dash_time > 0 then
        self._patrol_vx = nil
        self.vel.x = dash_dir * dash_speed
        if self._grounded_movement then
          self.vel.y = 0
        end
        dash_time = dash_time - dt
        if dash_time <= timer_epsilon then dash_time = 0 end
        return
      end

      if cooldown > 0 then
        return
      end

      local target = player_position()
      if not target_within_detection(self, target) then
        return
      end

      play_attack_anim(self, "charge")
      dash_dir = (target.x < self.pos.x) and -1 or 1
      dash_speed = scaled_movement_tuning(self, "dash_speed", "charge_speed")
        or (movement_speed(self, 100) * 4)

      local dash_duration = enemy_tuning(self, "dash_duration", "charge_duration")
      if not dash_duration then
        local dash_distance = enemy_tuning(self, "dash_distance", "charge_distance") or 96
        dash_duration = dash_distance / dash_speed
      end

      self._patrol_vx = nil
      self.vel.x = dash_dir * dash_speed
      if self._grounded_movement then
        self.vel.y = 0
      end
      -- The triggering frame already advances at dash speed, so retain only
      -- the remaining time for subsequent updates.
      dash_time = dash_duration - dt
      if dash_time <= timer_epsilon then dash_time = 0 end
      cooldown = enemy_tuning(self, "dash_cooldown", "charge_cooldown") or 2.0
    end
  }
end

function M.jump_attack()
  local cd = 0
  return {
    -- Read only when an observer requests a label; no update-path work.
    get_state = function() return cd > 0 and "cooldown" or "ready" end,
    update = function(self, dt)
      cd = cd - dt
      if cd <= 0 then
        local target = player_position()
        if not target_within_detection(self, target) then
          cd = 0.25
          return
        end
        play_attack_anim(self, "jump")
        if self._grounded_movement then
          if self.launch_ground_jump then
            self.launch_ground_jump(self, movement_speed(self, 100) * 3)
          end
        else
          self._patrol_vy = nil
          self.vel.y = movement_speed(self, 100) * 3
        end
        cd = 2.5
      end
    end
  }
end

function M.teleport_attack()
  local cd = 0
  return {
    -- Read only when an observer requests a label; no update-path work.
    get_state = function() return cd > 0 and "cooldown" or "ready" end,
    update = function(self, dt)
      cd = cd - dt
      if cd <= 0 then
        local target = player_position()
        if target_within_detection(self, target) then
          play_attack_anim(self, "attack")
          self.pos.x = target.x + ((math.random()<0.5) and -64 or 64)
          self.pos.y = target.y
        end
        cd = 3.0
      end
    end
  }
end

function M.rain_attack()
  local cd = 0
  return {
    -- Read only when an observer requests a label; no update-path work.
    get_state = function() return cd > 0 and "cooldown" or "ready" end,
    update = function(self, dt)
      cd = cd - dt
      if cd <= 0 then
        local target = player_position()
        if not target_within_detection(self, target) then
          cd = 4.0
          return
        end
        play_attack_anim(self, "attack")
        for i=1,4 do
          self.spawn_projectile(self, -1, projectile_speed(self, 300))
        end
        cd = 4.0
      end
    end
  }
end

function M.shield()
  local timer, tell = 0, 0
  local defaults = require("developer.config.runtime_settings").section(
    "enemy_defaults", require "developer.config.enemy_defaults")
  local defense = defaults.defense or {}
  local up = positive_number(defense.shield_up_time, 2)
  local down = positive_number(defense.shield_down_time, 2)
  local configured = false
  return {
    -- Read only when an observer requests a label; no update-path work.
    get_state = function() return timer < up and "active" or "passive" end,
    update = function(self, dt)
      if not configured then
        -- The actor arrives only on first update; snapshot its archetype once.
        local profile = (self.enemy_type_config or {}).defense or {}
        up = positive_number(profile.shield_up_time, up)
        down = positive_number(profile.shield_down_time, down)
        configured = true
      end
      self._guard_pattern = true
      timer = (timer + dt) % (up + down)
      self.shielded = timer < up
      if self.shielded then
        tell = tell - dt
        if tell <= 0 then
          msg.post("#anim", "anim.flash", {color = vmath.vector4(1, 1, 1, 1), duration = 0.1})
          tell = defaults.shield_tell_period or 0.5
        end
      else
        tell = 0
      end
    end
  }
end

function M.spike_cycle()
  -- Defaults are copied at creation, never on the per-frame path.
  local defaults = require("developer.config.runtime_settings").section(
    "enemy_defaults", require "developer.config.enemy_defaults")
  local clock, exposed, warning, armored, multiplier, state
  return {
    get_state = function() return state or "exposed" end,
    update = function(self, dt)
      self._guard_pattern = true
      if not clock then
        exposed = enemy_tuning(self, "spike_exposed_time") or defaults.spike_exposed_time
        warning = enemy_nonnegative_tuning(self, "spike_warn_time") or defaults.spike_warn_time
        armored = enemy_tuning(self, "spike_armored_time") or defaults.spike_armored_time
        multiplier = enemy_nonnegative_tuning(self, "spike_contact_multiplier") or defaults.spike_contact_multiplier
        local start = (self.enemy_type_config or {}).spike_start_phase or defaults.spike_start_phase
        clock = math.max(0, tonumber(self.spike_offset) or 0)
          + (start == "armored" and exposed + warning or (start == "warn" and exposed or 0))
      end
      clock = (clock + math.max(0, tonumber(dt) or 0)) % (exposed + warning + armored)
      local next_state = clock < exposed and "exposed" or (clock < exposed + warning and "warning" or "armored")
      self.shielded = next_state == "armored"
      self._contact_damage_mult = self.shielded and multiplier or nil
      if next_state ~= state then
        state = next_state
        play_attack_anim(self, state == "warning" and "charge" or (self.shielded and "attack" or "idle"), true)
        if state == "warning" then
          local color = defaults.spike_warn_color
          msg.post("#anim", "anim.flash", {
            color = vmath.vector4(color[1], color[2], color[3], 1), duration = warning,
          })
        end
      end
    end,
  }
end

function M.summon_minion()
  local cd, telegraph, positions = 0, nil, nil
  local total = 0
  local Spawn = require "mvtk.enemies.enemy_spawn_service"
  return {
    -- Read only when an observer requests a label; no update-path work.
    get_state = function() return telegraph and "telegraph" or (cd > 0 and "cooldown" or "ready") end,
    update = function(self, dt)
      local tuning = self._summon
      if not tuning then return end
      -- Only truly untyped actors reach update without apply_overrides. Runtime
      -- factories receive their text spawn_id by message before this point.
      if not self._summon_owner then
        local identity = self.defeat_key
        if not identity or identity == "" then identity = self.spawn_id end
        if not identity or identity == "" then identity = hash_to_hex(go.get_id()) end
        self._summon_owner = "summoner:" .. identity
      end
      if telegraph then
        telegraph = telegraph - dt
        if telegraph > 0 then return end
        for _, pos in ipairs(positions) do
          if Spawn.count_alive(self._summon_owner) >= tuning.max_alive
              or (tuning.max_total > 0 and total >= tuning.max_total) then break end
          local overrides = {}
          if not tuning.drops then overrides.drops = "none" end
          local id = Spawn.spawn({owner=self._summon_owner, room_id=self._room_id,
            enemy_type=tuning.enemy_type, archetype=tuning.archetype, position=pos,
            settle_to_ground=true, size=1, overrides=overrides})
          if id then total = total + 1 end
        end
        -- Failed attempts consume the interval too, including a room-cap rejection.
        telegraph, positions, cd = nil, nil, tuning.interval
        return
      end
      cd = cd - dt
      if cd <= 0 then
        local target = player_position()
        if not target_within_detection(self, target) then
          cd = 0.25
          return
        end
        cd = tuning.interval
        if Spawn.count_alive(self._summon_owner) >= tuning.max_alive
            or (tuning.max_total > 0 and total >= tuning.max_total) then return end
        go.update_world_transform()
        local origin = go.get_world_position()
        positions = {}
        for i=1,tuning.count do
          -- A horizontal row stays within the radius and above the same floor.
          local x = tuning.count == 1 and 0 or (2 * (i-1) / (tuning.count-1) - 1) * tuning.radius
          positions[i] = vmath.vector3(origin.x + x, origin.y, origin.z)
          if tuning.effect and tuning.effect ~= "" then
            require("mvtk.fx.fx").play(tuning.effect, positions[i])
          end
        end
        play_attack_anim(self, "charge")
        telegraph = tuning.telegraph_time
      end
    end
  }
end

function M.spiral_shot()
  local angle, cd = 0, 0
  return {
    -- Read only when an observer requests a label; no update-path work.
    get_state = function() return cd > 0 and "cooldown" or "ready" end,
    update = function(self, dt)
      cd = cd - dt
      if cd <= 0 then
        local target = player_position()
        if not target_within_detection(self, target) then
          cd = 0.2
          return
        end
        local dir = math.cos(angle) >= 0 and 1 or -1
        self.spawn_projectile(self, dir, projectile_speed(self, 300))
        angle = angle + 0.3
        cd = 0.2
      end
    end
  }
end

function M.zigzag_move()
  local dir = 1
  local Terrain = require "mvtk.enemies.patrol_terrain"
  return {
    update = function(self, dt)
      local wall = Terrain.wall(self, "x", dir, dt)
      if self._ledge_blocked_dir == dir or wall then dir = -dir end
      Terrain.request(self, "x", dir * movement_speed(self, 80))
      self.vel.y = math.sin(self.pos.x * 0.1) * 40
      self._patrol_sway_y = self.vel.y
      local offset = self.pos.x - self.start_pos.x
      -- Crossing the bound reverses outward travel. The next inward step
      -- can still begin outside the span.
      if not wall and offset * dir > 96 then dir = -dir end
    end
  }
end

function M.homing_shot()
  local cd = 0
  return {
    -- Read only when an observer requests a label; no update-path work.
    get_state = function() return cd > 0 and "cooldown" or "ready" end,
    update = function(self, dt)
      cd = cd - dt
      if cd <= 0 then
        local target = player_position()
        if not target_within_detection(self, target) then
          cd = 1.5
          return
        end
        self.spawn_projectile(self, 1, projectile_speed(self, 200))
        cd = 1.5
      end
    end
  }
end

function M.charge_shoot()
  local cd = 0
  return {
    -- Read only when an observer requests a label; no update-path work.
    get_state = function() return cd > 0 and "cooldown" or "ready" end,
    update = function(self, dt)
      cd = cd - dt
      if cd <= 0 then
        local target = player_position()
        if not target_within_detection(self, target) then
          cd = 2.0
          return
        end
        play_attack_anim(self, "charge")
        local direction = target.x < self.pos.x and -1 or 1
        local charge_speed = scaled_movement_tuning(self, "charge_speed")
          or (movement_speed(self, 100) * 3)
        self._patrol_vx = nil
        self.vel.x = direction * charge_speed
        self.spawn_projectile(self, direction, projectile_speed(self, 300))
        cd = 2.0
      end
    end
  }
end

local REGISTRY = {
  [hash("aimed_shot")] = M.aimed_shot,
  [hash("idle")] = M.idle,
  [hash("patrol_horizontal")] = M.patrol_horizontal,
  [hash("patrol_vertical")] = M.patrol_vertical,
  [hash("ground_patrol_chase")] = M.ground_patrol_chase,
  [hash("chase_ground")] = M.chase_ground,
  [hash("chase_flying")] = M.chase_flying,
  [hash("chase_player")] = M.chase_player,
  [hash("flee_player")] = M.flee_player,
  [hash("shoot_straight")] = M.shoot_straight,
  [hash("shoot_spread")] = M.shoot_spread,
  [hash("shoot_burst")] = M.shoot_burst,
  [hash("shoot_circle")] = M.shoot_circle,
  [hash("shoot_random")] = M.shoot_random,
  [hash("swoop_attack")] = M.swoop_attack,
  [hash("melee_swipe")] = M.melee_swipe,
  [hash("dash_attack")] = M.dash_attack,
  [hash("jump_attack")] = M.jump_attack,
  [hash("teleport_attack")] = M.teleport_attack,
  [hash("rain_attack")] = M.rain_attack,
  [hash("shield")] = M.shield,
  [hash("spike_cycle")] = M.spike_cycle,
  [hash("summon_minion")] = M.summon_minion,
  [hash("spiral_shot")] = M.spiral_shot,
  [hash("zigzag_move")] = M.zigzag_move,
  [hash("homing_shot")] = M.homing_shot,
  [hash("charge_shoot")] = M.charge_shoot,
  [hash("ghost_float")] = M.ghost_float,
}

-- Keep ordinary pattern-only hosts independent of the roster's runtime edges.
REGISTRY[hash("surface_crawl")] = function()
  return require("mvtk.enemies.patterns.roster_patterns").surface_crawl()
end
REGISTRY[hash("ambush")] = function()
  return require("mvtk.enemies.patterns.roster_patterns").ambush()
end

REGISTRY[hash("swim")] = function()
  return require("mvtk.enemies.patterns.roster_patterns").swim()
end
REGISTRY[hash("hop")] = function()
  return require("mvtk.enemies.patterns.roster_patterns").hop()
end
REGISTRY[hash("swarm")] = function()
  return require("mvtk.enemies.patterns.roster_patterns").swarm()
end

-- Plain-string helpers are intentionally available for deterministic Lua
-- tests and editor diagnostics; runtime pattern lookup remains hash-based.
REGISTRY._helpers = {
  movement_speed = movement_speed,
  effective_chase_speed = effective_chase_speed,
  target_within_detection = target_within_detection,
}

return REGISTRY
