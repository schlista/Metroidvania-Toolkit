-- developer/config/player_actions.lua
-- Tunables for player abilities/actions. Read by gameplay when implemented.

local M = {
  -- Ceiling breaking uses the ordinary movement-contact hitbox, following the player.
  super_jump = {
    contact_attack = {
      enabled = true, -- Create the contact on the rising edge of a charged launch.
      action_tag = "super_jump", -- Required ability super_jump on a Breakable Wall accepts this tag.
      damage_type = "impact", -- Movement contact type before optional infusions.
      damage = 1, -- Base hit damage, modified once by player damage bonuses.
      knockback_px = 60, -- Enemy hit knockback in pixels per second.
      stun_t = 0.1, -- Enemy hit stun duration in seconds.
      hit_enemy = true, -- Also strike enemies reached during the rise.
      hit_breakable = true, -- Permit contact damage to ceiling blocks.
      anchor = "head", -- Measure the vertical offset from collider_half_height.
      lifetime = 1.5, -- Maximum seconds alive; rise ending clears it earlier.
    },
  },
  -- Melee
  melee_light = {
    damage_type = "slash", -- Base type before ability infusions.
    cooldown = 0.18,
    damage = 1,
    range_px = 48,
    knockback_px = 80,
    -- Optional: action barrier tag sent as attack_type in damage payload.
    -- Example: set to "dash" so this move can open required_action="dash" barriers.
    action_tag = "",
    active = 0.18,
    recovery = 0.14,
    stun_t = 0.12,
    -- Animation lock (seconds). Safety cap only - anim.done releases the lock early.
    -- Keep this short: if anim.done fails to fire, player is frozen this long.
    anim_lock = 0.35,
  },

  -- Down Strike / Pogo
  down_strike = {
    damage_type = "slash", -- Base type before ability infusions.
    enabled = true,
    trigger = "light_melee",   -- use LIGHT_MELEE when holding down
    require_down_threshold = 0.6,
    bounce_speed = 1000,        -- vertical bounce on hit
    -- Optional: action barrier tag sent as attack_type.
    action_tag = "",
    hitbox_lifetime = 0.18,
    damage = 1,
    knockback_px = 0,           -- usually no horizontal knockback on pogo
    stun_t = 0.15,
    -- Animation lock safety cap - anim.done releases early.
    anim_lock = 0.45,
  },

  melee_heavy = {
    damage_type = "slash", -- Base type before ability infusions.
    cooldown = 0.40,
    damage = 2,
    range_px = 56,
    knockback_px = 140,
    -- Optional: action barrier tag sent as attack_type.
    action_tag = "",
    active = 0.35,
    recovery = 0.22,
    stun_t = 0.25,
    -- Animation lock safety cap - anim.done releases early.
    anim_lock = 0.55,
  },

  -- Bomb: Down + Ranged Attack while grounded (Ranged alone in Compact Form).
  -- Tuning stays here; the Bomb starting unlock is in Game Settings > Abilities.
  bomb = {
    trigger = "down_ranged", -- Uses the existing Ranged Attack press, with no new binding.
    down_threshold = 0.6, -- Minimum downward stick strength; keyboard Down is 1.
    fuse_time = 0.9, -- Seconds before exploding; holds while the game is paused.
    radius_tiles = 1.5, -- Explosion radius multiplied by tile_settings.width.
    damage = 3, -- Base damage, scaled once by the player's outgoing damage bonuses.
    knockback_px = 200, -- Hit knockback in pixels per second.
    max_active = 2, -- Maximum live bombs belonging to one player.
    explosion_fx = "death_explosion", -- Effect id from fx_types.lua; empty disables it.
    sound_place = "", -- Sound-bank id on placement; empty is silent.
    sound_explode = "death_explosion", -- Sound-bank id when exploding; empty is silent.
    camera_shake = 6, -- Explosion shake in pixels; 0 disables it.
    action_tag = "bomb", -- Attack identity shared by walls, secrets and progression.
  },

  -- Ranged
  ranged = {
    damage_type = "projectile", -- Base type before ability infusions.
    cooldown = 0.35,
    damage = 1,
    -- Optional: action barrier tag sent as attack_type.
    action_tag = "",
    projectile_speed = 1200,
    lifetime = 1.5,
    offset = { x = 24, y = 18 },
  },

  -- Movement Contact Attacks
  -- These let movement abilities emit attack payloads for action barriers.
  -- Set `required_action` on the barrier in Tiled to match `action_tag` below.
  air_dash = {
    contact_attack = {
      enabled = true,         -- default on so dash barriers work out of the box
      action_tag = "dash",    -- matches gate.required_action
      damage_type = "impact", -- Movement contact type before optional infusions.
      damage = 0,             -- set > 0 if dash should also deal damage
      knockback_px = 80,
      stun_t = 0.08,
      hit_enemy = false,      -- set true if dash should also damage enemies
      hit_breakable = true,   -- allows hitting action barriers/breakables
      offset_x = 0,           -- local offset from player center
      offset_y = 0,
      lifetime_pad = 0.04,    -- extra time added to current dash state
    },
  },

  slide = {
    contact_attack = {
      enabled = true,
      action_tag = "slide",
      damage_type = "impact", -- Movement contact type before optional infusions.
      damage = 1,
      knockback_px = 60,
      stun_t = 0.08,
      hit_enemy = false,
      hit_breakable = true,
      offset_x = 0,
      offset_y = 0,
      lifetime_pad = 0.04,
    },
  },

  backdash = {
    contact_attack = {
      enabled = false,
      action_tag = "backdash",
      damage_type = "impact", -- Movement contact type before optional infusions.
      damage = 0,
      knockback_px = 60,
      stun_t = 0.08,
      hit_enemy = false,
      hit_breakable = true,
      offset_x = 0,
      offset_y = 0,
      lifetime_pad = 0.04,
    },
  },

  ground_pound = {
    contact_attack = {
      enabled = true,         -- Active only during a slam; hits enemies and pound-only floors.
      action_tag = "ground_pound",
      damage_type = "impact", -- Movement contact type before optional infusions.
      damage = 2,             -- Health points dealt to enemies during the slam.
      knockback_px = 90,
      stun_t = 0.14,
      hit_enemy = true,
      hit_breakable = true,
      offset_x = 0,
      -- "feet": offset_y is measured from the player's feet, so the 100 px tall
      -- hitbox reaches half into the floor at any body size. "origin" measures
      -- from the player's origin, like the other movement hitboxes.
      anchor = "feet",
      offset_y = 0,            -- Pixels above (+) or below (-) the anchor; safe -100..100.
      -- Safety cap in seconds (safe 3..10), for a slam that never ends.
      -- Landing or cancellation clears the hitbox sooner.
      lifetime = 3.0,
    },
    -- Slam feedback (presentation only). "" or 0 turns a part off.
    feedback = {
      -- Player animation state shown while slamming, in place of the fall
      -- pose. Any state the player has (crouch_idle, roll, air_spin...); ""
      -- keeps the fall pose.
      slam_animation = "crouch_idle",
      -- Effects from developer/config/fx_types.lua played at the feet on
      -- landing: a list of names, or "" for none.
      impact_fx = { "ground_pound", "crit_hit" },
      impact_shake = 10,          -- Camera shake on landing in pixels (0 = none; safe 0..30). Needs Camera Shake on.
      impact_shake_time = 0.16,   -- Seconds the shake lasts; safe 0..1.
      impact_hitstop = 0.03,      -- Freeze-frame on landing in seconds (0 = none; safe 0..0.1).
      impact_rumble = 0.45,       -- Controller rumble strength (0 = none; safe 0..1).
      impact_rumble_ms = 120,     -- Rumble length in milliseconds; safe 0..500.
    },
  },

  -- Parry
  parry = {
    window = 0.18,      -- press-to-parry active window
    cooldown = 0.15,
    perfect_window = 0.08,
  },

  -- Grapple targeting, timing and appearance. Movement and rope dimensions
  -- live in player_settings.grapple, where player_scale applies once.
  grapple = {
    cooldown = 0.08, -- Minimum delay before a newly released hook can fire again.
    latch_groups = { "solid", "world" }, -- Terrain undersides accepted only in targets="ceilings"; tagged grapple is always targeted.
    block_groups = { "solid", "world" }, -- Stops the hook and cuts the rope; excludes one-way platforms.
    default_aim = "up", -- Neutral and Up aim up; sides aim diagonally up. Down is ignored. "forward" aims toward facing when neutral.
    diagonal_angle_deg = 45, -- Diagonal aim angle above horizontal.
    aim_assist_deg = 12, -- Maximum grounded assist angle; zero disables grounded extra rays.
    aim_assist_air_deg = 20, -- Maximum airborne assist angle, replacing aim_assist_deg in the air; zero disables airborne extra rays.
    aim_assist_step_deg = 6, -- Assist ray spacing in degrees, trying the input/facing side first.
    ceiling_normal_min = 0.5, -- Minimum downward normal for untagged ceiling faces.
    wall_normal_min = 0.7, -- Minimum horizontal normal for untagged walls when allowed.
    attach_grace_s = 0.12, -- Ignore impact release immediately after attaching, in seconds.
    ladder_grab_delay_s = 0.25, -- Seconds before a ladder may catch after a momentum-preserving release.
    rope_check = true, -- Check each frame that the anchor still exists and terrain does not cut the rope.
    aim_deadzone = 0.3, -- Ignore small controller stick drift while aiming.
    -- Reach, pull speed, grapple style, Stay hooked, Pull hang and pumping
    -- are configured in player_settings.grapple.
    release_on_jump = true, -- Jump also lets go, useful for chained aerial moves.
    release_carry_brake = 0.35, -- Fraction of normal air braking when steering against released swing momentum.
    max_duration = 0, -- Zero allows unlimited attachment while the button is held.
    rope_enabled = true, -- Draw the actual rope using the player prefab's baked sprite.
    rope_width_px = 3, -- Thin rope remains readable against dark backgrounds.
    rope_color = { 1.0, 0.84, 0.44, 1.0 }, -- Warm gold RGBA, values from zero to one.
    -- Offset from player Z (0.90 here). Keep the total inside the camera's
    -- -1..1 depth range and below the foreground scenery at 0.96.
    rope_z = 0.02,
    -- Where the rope leaves the player's hand, in base pixels from the player's
    -- origin (his middle) at Player Size 1.00, following Player Size: x toward
    -- the way he faces (it mirrors when he turns), y up. 0, 0 draws the rope
    -- from the origin. Only the drawn rope moves: the swing still turns about
    -- the origin, so the drawn rope is shorter or longer than the swinging one
    -- by the hand's distance from the origin.
    rope_hand_offset = { x = 0, y = 0 },
    -- Spine hero only: the name of the bone of the hand that holds the rope.
    -- The rope then starts at that bone wherever the clip moves the hand, and
    -- rope_hand_offset is not used. "" uses rope_hand_offset. Pick the bone at
    -- the wrist or palm of the hand your grapple clip raises. If the rig has
    -- no bone of that name (or the player is a sprite hero), the rope starts at
    -- rope_hand_offset and the game's log says so once. Needs Create Go Bones
    -- on the player's Spine model (on in the toolkit's player models).
    rope_hand_bone = "",
    -- With rope_hand_bone: where in that hand the rope starts, in the rig's
    -- pixels in the bone's own directions: x along the bone toward its tip,
    -- y across it. It turns and mirrors with the hand. 0, 0 is the bone's
    -- origin, the wrist for most hand bones; the middle of the glove picture
    -- puts the rope in the fist.
    rope_hand_bone_offset = { x = 0, y = 0 },
    -- Spine hero only: the names of the IK constraints of the arm (or arms)
    -- that hold the rope, as your Spine project names them, for example
    -- { "hand_ik" }. While the hook flies and while it holds, each one is
    -- aimed at the hook every frame, so the arm reaches along the rope
    -- whatever the grapple clip keys, except while an attack runs: then the
    -- attack's clip has the arm (a shot cast with the rope hand casts). After
    -- the rope ends the clip has the arm again. Name the constraint that bends
    -- the arm toward its target, and one that turns the hand if your rig has
    -- one. {} leaves every arm to its clip. A name your rig does not have is
    -- skipped; Prepare & Check warns about it and the game's log says so once.
    rope_aim_ik = {},
    -- Seconds over which an aimed arm turns from straight ahead (at the
    -- player's origin height) up to the hook when it is thrown or catches, and
    -- back again after a let-go, a lost rope or an impact, while the clips
    -- blend, so the arm never flips across in one frame; safe 0..0.3. 0 aims
    -- and gives back at once. Death, water, a climb or a room change always
    -- give the arm back at once.
    rope_aim_ease_s = 0.1,
  },

  -- Interact (contextual)
  interact = {
    hold_time = 0.0,    -- 0 = tap
  },

  -- Consumables
  potion = {
    heal_amount = 1,
    cooldown = 0.1,
    item_id = "potion_small",
    alternate_item = "potion_large",
  },

  -- Charge Attack (hold light, release for charged strike)
  charge_attack = {
    damage_type = "slash", -- Base type before ability infusions.
    enabled = true,
    threshold = 0.45,      -- seconds to charge
    damage_mult = 2.5,
    knockback_mult = 1.8,
    -- Optional: action barrier tag sent as attack_type.
    action_tag = "",
    -- Animation lock safety cap - anim.done releases early.
    anim_lock = 0.55,
    -- Charge-ready cue: tells the player the charge is ready. It plays once per hold, on the
    -- first frame at which letting go would start the charged attack: the hold has reached
    -- `threshold`, the attack is off cooldown, he stands on the ground (or swims with a
    -- charged swimming attack) and no other attack is running. Not again until he lets go.
    -- Sound id from developer/config/sound_bank.lua; "" plays no sound.
    ready_sfx = "",
    -- Seconds the hero flashes ready_flash_color and fades back; 0 shows no flash.
    ready_flash = 0,
    -- Flash colour {red, green, blue, alpha} from 0 to 1. It multiplies the hero's own
    -- colours, so white {1, 1, 1, 1} shows nothing; a warm gold reads on most art.
    ready_flash_color = { 1, 0.85, 0.35, 1 },
  },
}

return M
