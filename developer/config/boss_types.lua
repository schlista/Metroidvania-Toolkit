-- Optional on_defeat.xp sets preset defeat XP; Rewards and persistence > Reward XP
-- overrides it when positive. Otherwise Game Settings Boss XP is the fallback.
-- status_immune={"poison"} (or CSV text) adds immunities to the placed list.
-- status_effects.lua bosses.immune adds global immunity (Freeze by default).
-- Clear that global list to allow Freeze; bosses do not stop or slow their movement.
-- Optional element affinities (damage_types.lua ids): weak_to, resist_to,
-- immune_to and vulnerable_to are comma-separated text, e.g. weak_to="physical".
-- Blank placed fields inherit these preset values. vulnerable_to makes all
-- other types immune. damage_taken={fire=0.5,physical=2} supplies exact numeric
-- factors (exact type, then family); tags={"armored"} uses tag_multipliers.
-- Boss attacks set damage_type="fire" on each attack pattern; omitted means physical.
--- Boss Type Definitions
-- Defines reusable boss presets: stats, fallback boss phases, rewards, audio, and
-- default visuals for the boss Tiled template.
--
-- AUTHORING NOTE
-- ============================================================================
-- New encounters should usually be authored in Tiled with:
--   boss.tx         - encounter-wide identity, visuals, rewards, audio
--   boss_arena.tx   - arena bounds, lock/camera behavior, shared music
--   boss_phase.tx   - attacks, movement, and transitions for each boss phase
--
-- boss_types.lua is the reusable preset layer under those Tiled objects.
-- Use it for starter bosses, shared defaults, and encounter families that
-- multiple rooms can reuse without copy/pasting values.
-- The health bar shows Bar name first, then a non-generic Tiled object Name,
-- then this preset's name when set, then the boss id. Blank, "Boss" and
-- "Boss Spawn" object Names are generic (ignoring case and surrounding spaces).
-- Boss HUD defaults can also live here with `show_health_bar` and
-- `health_bar_position` ("top" or "bottom"), then be overridden per
-- boss object in Tiled.
-- Preset movement, reach and contact knockback use pixels at 64 px tiles, multiplied by World scale.
-- Optional attack_pixel_scale replaces World scale for this boss's reference-pixel values.
-- Use a positive, unitless factor. Omit it to share the project's World scale.
-- Size, feet_offset, hurtbox, charge_* tuning and values on a placed Boss or Boss Phase
-- use world pixels, never multiplied. Times, angles and damage keep their authored units.
-- A phase can name a moveset from boss_movesets.lua. Every shipped phase
-- keeps its individual attacks as a fallback if its named moveset is missing
-- or invalid. To choose the attacks for a placed Boss Phase, leave Moveset
-- at none and edit its Attacks field. If both fields are empty, the phase
-- inherits its boss type's moveset and fallback attacks.
-- Optional phase telegraph_scale and cooldown_scale multiply attack warnings and
-- cooldowns after attack overrides. Omit either to keep the normal timing.
-- Optional stagger = {threshold = 30, stun_time = 2, damage_mult = 1.5}
-- enables a pressure knockdown for a preset. Omitted values inherit the
-- commented stagger block in boss_defaults.lua; threshold = 0 keeps it off.
-- absorb_shield adds an HP pool, counter_stance punishes a hit with its
-- configured counter pattern. DoT bypasses both and adds no stagger.
-- Knockdown and phase changes interrupt the boss's pending hits. Planted mines,
-- raised shields, buffs and shots already in flight stay through both; set
-- persist = false on a mine, shield or buff pattern to end it there too.
-- persist = true keeps any other attack going. Defeat ends every attack.
--
-- GROUND MOVEMENT
-- ============================================================================
-- Shipped walking types opt in below. Set ground_motion = true to use terrain on
-- Ground Chase, Jump Attack, Burrow, Teleport and Stationary phases.
-- Missing or false uses the legacy movement. Hover, Flying Patrol and
-- Wall Crawl continue to use their authored heights.
-- feet_offset is how many pixels below the boss's centre its feet are.
-- Leave it out to keep the height you placed. Set a positive value if the
-- boss floats or sinks with ground motion on.
-- A Teleport phase can inherit teleport_interval (seconds) and
-- teleport_anchors (an ordered list of anchor names) from its boss type.
-- For example, teleport_anchors = {"left", "right"}. The fallback is
-- {"near_player", "far_from_player"} and the interval in boss_defaults.lua.
--
-- BODY HURTBOX
-- Optional example for a tall rig:
--   hurtbox = {bone = "torso", width = 180, height = 320, offset_x = 8, offset_y = 12}
-- Width and height are required. Offsets default to zero. A positive X offset
-- goes toward the boss's facing direction and a positive Y offset goes up.
-- All four values are world pixels, independent of size and world scale.
-- Sprite bosses and rigs without a bone use the boss origin. For a named Spine
-- bone, enable Create Go Bones on the Spine model. If the bone is unavailable,
-- the box follows the boss origin and the game logs one notice for that actor.
-- This box receives hits and deals contact damage. Ground motion, feet_offset
-- and arena limits still use the movement body. Omit hurtbox to use the
-- prefab's one box for hits and contact as usual.
-- Optional contact settings override boss_defaults.contact one field at a time.
-- Set during_warning or during_transition to true to allow body hits in that
-- part of the fight. An attack pattern can set its own warning rule.
-- stay_rehit sets the fight seconds between body hits in a held touch (0 for
-- one hit per touch). Set repeat_while_touching to true to use
-- contact_damage_interval for held touches instead. touch_gap sets the time
-- apart needed for a new touch. contact_damage_interval also gates new touches.
--
-- VISUAL AUTHORING
-- ============================================================================
-- The active visual fields are:
--   boss_visual_type = "sprite" or "spine"
--   visual_component = "<component id on boss_runtime.go>"
--
-- Example sprite setup:
--   boss_visual_type = "sprite"
--   visual_component = "sprite_gate_warden"
--
-- Example Spine setup:
--   boss_visual_type = "spine"
--   visual_component = "spine"
--   rig clips = idle, move, hit, defend, death, attack_1..attack_5,
--   plus the boss phase transition clip configured in boss_animations.lua
--
-- `visual_component` must match a component id that exists on
-- developer/game/prefabs/boss_runtime.go and is registered in
-- developer/config/boss_visuals.lua.
-- On a placed Boss, leave Visual type at "inherit" and Visual component blank
-- to use these values. Fill in either field to override it for that Boss.
--
-- Optional intro_animation names the sprite or Spine entrance clip. A placed
-- Boss can inherit it, choose "none" to skip it, or name a different clip.
-- Optional intro_duration holds combat for exactly that many game seconds
-- from clip start. Leave it out to wait for clip completion, up to the
-- intro_max_seconds limit in boss_defaults.lua. A missing sprite clip skips it.
-- intro_replay = "first_attempt" (default) remembers the entrance for this
-- Boss in the save slot. Use "always" to play it on every attempt. Boss
-- practice skips the entrance animation for the selected fight.
--
-- The shared boss animation contract lives in
-- developer/config/boss_animations.lua and lets a Spine boss run with this
-- compact clip list:
--   idle, move, hit, defend, death, attack_1, attack_2, attack_3,
--   attack_4, attack_5, and the configured boss phase transition clip
--
-- Set death_cleanup_delay in seconds to keep the defeated boss in the room
-- before removal. The default comes from boss_defaults.lua (defeat_cleanup_delay).
-- Spine death plays once and holds its last frame until removal. For a sprite
-- boss, atlas playback decides. Choose Once Forward to play once and hold.
--
-- A phase's optional transition.animation uses the same animation contract.
-- For example, phase_transition resolves to phase. Spine plays the clip once
-- and holds its last frame until the next animation. For sprite clips, choose
-- Once Forward in the atlas to get that hold. Omit animation to skip the clip.
--
-- Optional clips = {attack_1 = {windup = 0.25}} means the strike in attack_1
-- comes 0.25 seconds into the clip. Measure from the start of your art to
-- the moment the swing should hurt, the shot should leave or the move should start.
-- Leave windup out to start the clip when the attack launches.
-- Add cues to a clip to play sound effects at its beats. Each entry has
-- at = seconds from the clip's start, sound = a sound_bank.lua SFX ID, and
-- optional gain = 0..1. Omit gain to use the sound's normal level.
-- For example, clips = {attack_1 = {windup = 0.25, cues = {{at = 0.25, sound = "attack_light"}}}}.
-- The cues follow the clip's warning hold and playback speed.
-- A separate cues table on the boss type can give intro, phase_change,
-- stagger and death their own lists in the same format, timed from the event.
-- For example, cues = {death = {{at = 0, sound = "enemy_death"}}}.
-- Set transition.cues on a phase to replace phase_change for that phase.
-- Use an empty list to skip that phase's sounds. Timed cues wait during pause.
-- Optional warning_animation names the pose to loop before an attack clip
-- begins, or for the whole warning when the attack has no clip. The project
-- default is idle. An attack pattern can override the pose or the clip wind-up.
--
-- See docs/CREATOR_WORKFLOW.html for the supported Tiled-first boss workflow.
-- ============================================================================
--
-- Public toolkit-facing preset ids follow the `<biome>_boss` convention:
--   default_boss, graveyard_boss, desert_boss, foundry_boss,
--   forest_boss, catacombs_boss, sanctum_boss, factory_boss, ruins_boss
-- Every preset uses only attacks defined in mvtk/bosses/patterns/attack_patterns.lua
-- (or your developer/config/attack_patterns.lua) and sets the flag
-- `<preset id>_defeated` when the boss falls. Author arena locking, item drops
-- and encounter-specific flags on the Tiled boss/boss_arena objects
-- (reward_drops, reward_unlock_flag) rather than in these shared presets.
--
-- @module boss_types
-- Entries here become the Tiled bosses dropdown after Project > Prepare & Check.

local BossTypes = {
    --[[========================================================================
        EXAMPLE BOSS - READY TO USE (No assets required)
    ========================================================================]]

    default_boss = {
        ground_motion = true, -- Walk on terrain and stop at walls and ledges.
        name = "Default Boss",
        description = "Asset-free starter boss for trying out a new encounter (no art needed)",

        -- Stats
        max_health = 50,
        defense = 0,
        damage_resistance = 1.0,

        -- Single boss phase (simple)
        phases = {
            {
                health_range = {min = 0.0, max = 1.0},
                moveset = "close_and_ranged",
                attacks = {"test_melee", "test_projectile"},
                attack_interval = {min = 2.0, max = 4.0},
                behavior = "aggressive",
                speed_multiplier = 1.0,
                damage_multiplier = 1.0,
            },
        },

        boss_visual_type = "sprite",
        visual_component = "sprite_test",
        size = {width = 64, height = 64},

        -- No audio required
        audio = nil,

        -- Rewards
        on_defeat = {
            currency = {min = 50, max = 100},
            unlock_flag = "default_boss_defeated",
        },

        arena = nil,
    },

    --[[========================================================================
        STARTER BOSS: GATE WARDEN (uses starter atlas)
    ========================================================================]]
    graveyard_boss = {
        ground_motion = true, -- Keep the Warden's walk and charge on terrain.
        name = "Gate Warden",
        description = "A bulky sentinel that guards early-game routes",
        max_health = 80,
        defense = 1,
        damage_resistance = 1.0,

        phases = {
            {
                health_range = { min = 0.5, max = 1.0 },
                moveset = "warden_patrol",
                attacks = { "sword_combo", "dash_slash" },
                attack_interval = { min = 2.4, max = 3.6 },
                behavior = "cautious",
                speed_multiplier = 1.0,
                damage_multiplier = 1.0,
            },
            {
                health_range = { min = 0.0, max = 0.5 },
                moveset = "warden_last_stand",
                attacks = { "ground_slam", "dash_slash", "sword_combo" },
                attack_interval = { min = 1.8, max = 3.0 },
                behavior = "aggressive",
                speed_multiplier = 1.1,
                damage_multiplier = 1.2,
                transition = {
                    type = "rage",
                    duration = 1.5,
                    invulnerable = true,
                    camera_shake = { intensity = 8, duration = 1.0 },
                },
            },
        },

        boss_visual_type = "sprite",
        visual_component = "sprite_gate_warden",
        size = { width = 96, height = 96 },
        audio = nil, -- use default/no audio

        on_defeat = {
            currency = { min = 80, max = 150 },
            unlock_flag = "graveyard_boss_defeated",
        },
        arena = nil,
    },

    --[[========================================================================
        DESERT BOSS: CACTUS COLOSSUS
    ========================================================================]]
    desert_boss = {
        ground_motion = true, -- Walk on terrain between charges and hops.
        name = "Cactus Colossus",
        description = "A relentless desert bruiser with slams, needle volleys, and charges",
        max_health = 110,
        defense = 1,
        damage_resistance = 1.0,
        -- Brisk repositioning keeps the long charge from creating several
        -- seconds of dead time when the player jumps it cleanly.
        chase_speed = 260,

        phases = {
            {
                health_range = { min = 0.5, max = 1.0 },
                moveset = "needles_and_slams",
                attacks = { "cactus_ground_slam", "cactus_needle_volley" },
                attack_interval = { min = 1.4, max = 2.0 },
                attack_range = 320,
                behavior = "aggressive",
                movement_profile = "ground_chase",
                speed_multiplier = 1.0,
                damage_multiplier = 1.0,
            },
            {
                health_range = { min = 0.0, max = 0.5 },
                moveset = "colossus_rage",
                attacks = { "cactus_charge", "cactus_needle_volley", "cactus_ground_slam" },
                attack_interval = { min = 0.8, max = 1.4 },
                attack_range = 320,
                behavior = "berserk",
                movement_profile = "ground_chase",
                speed_multiplier = 1.1,
                damage_multiplier = 1.25,
                transition = {
                    type = "rage",
                    animation = "idle",
                    duration = 0.75,
                    invulnerable = true,
                    camera_shake = { intensity = 6, duration = 0.4 },
                },
            },
        },

        boss_visual_type = "sprite",
        visual_component = "sprite_cactus_boss",
        -- 64/64 means no GO scaling; the authored frames are already 362px.
        size = { width = 64, height = 64 },
        audio = nil,

        on_defeat = {
            currency = { min = 75, max = 125 },
            unlock_flag = "desert_boss_defeated",
        },
        arena = nil,
    },

    --[[========================================================================
        STARTER BOSS: ARENA SENTINEL (uses the starter boss art)
    ========================================================================]]
    foundry_boss = {
        ground_motion = true, -- Walk on terrain between swipes and beam attacks.
        name = "Arena Sentinel",
        description = "A sentinel construct that swipes, fires bursts and summons help",
        max_health = 120,
        defense = 1,
        damage_resistance = 1.0,

        phases = {
            {
                health_range = { min = 0.5, max = 1.0 },
                moveset = "sentinel_watch",
                attacks = { "sentinel_swipe", "sentinel_burst" },
                attack_interval = { min = 2.2, max = 3.2 },
                behavior = "cautious",
                speed_multiplier = 1.0,
                damage_multiplier = 1.0,
            },
            {
                health_range = { min = 0.0, max = 0.5 },
                moveset = "sentinel_reinforcements",
                attacks = { "sentinel_slam", "sentinel_summon", "sentinel_burst" },
                attack_interval = { min = 1.6, max = 2.6 },
                behavior = "aggressive",
                speed_multiplier = 1.1,
                damage_multiplier = 1.2,
                transition = {
                    type = "rage",
                    animation = "phase_transition",
                    duration = 1.2,
                    invulnerable = true,
                    camera_shake = { intensity = 8, duration = 0.8 },
                },
            },
        },

        boss_visual_type = "sprite",
        visual_component = "sprite_arena_sentinel",
        audio = nil, -- use default/no audio

        on_defeat = {
            currency = { min = 80, max = 140 },
            unlock_flag = "foundry_boss_defeated",
        },
        arena = nil,
    },

    --[[========================================================================
        EARLY GAME BOSS (WARNING: Requires custom assets)
    ========================================================================]]

    forest_boss = {
        ground_motion = true, -- Walk on terrain between slams and swings.
        name = "Forest Guardian",
        description = "Ancient protector of the sacred grove",

        -- Stats
        max_health = 80,
        defense = 1,
        damage_resistance = 0.9,

        -- Boss phases
        phases = {
            {
                health_range = {min = 0.60, max = 1.0},
                moveset = "whip_and_roots",
                attacks = {"vine_whip", "root_spike"},
                attack_interval = {min = 2.5, max = 4.0},
                behavior = "cautious",
                speed_multiplier = 1.0,
                damage_multiplier = 1.0,
            },
            {
                health_range = {min = 0.25, max = 0.60},
                moveset = "forest_guardian_grove",
                attacks = {"vine_whip", "root_spike", "summon_thorns"},
                attack_interval = {min = 2.0, max = 3.0},
                behavior = "aggressive",
                speed_multiplier = 1.2,
                damage_multiplier = 1.2,
                transition = {
                    type = "cutscene",
                    animation = "grow_vines",
                    duration = 2.0,
                    invulnerable = true,
                    camera_shake = {intensity = 5, duration = 1.5},
                },
            },
            {
                health_range = {min = 0.0, max = 0.25},
                moveset = "forest_guardian_poison",
                cooldown_scale = 0.92, -- The final phase brings back its attacks a little sooner.
                attacks = {"berserk_whip", "root_spike", "summon_thorns", "poison_cloud"},
                attack_interval = {min = 1.5, max = 2.5},
                behavior = "berserk",
                speed_multiplier = 1.5,
                damage_multiplier = 1.5,
                transition = {
                    type = "cutscene",
                    animation = "enrage",
                    duration = 2.5,
                    invulnerable = true,
                    camera_shake = {intensity = 10, duration = 2.0},
                },
            },
        },

        -- Replace `sprite` with your own sprite/spine component id when you
        -- wire in custom boss art.
        boss_visual_type = "sprite",
        visual_component = "sprite",
        size = {width = 128, height = 128},

        audio = nil,

        -- Rewards
        on_defeat = {
            currency = {min = 150, max = 250},
            unlock_flag = "forest_boss_defeated",
        },

        arena = nil,
    },

    --[[========================================================================
        MID GAME BOSS (WARNING: Requires custom assets)
    ========================================================================]]

    catacombs_boss = {
        ground_motion = true, -- Walk on terrain between throws and slams.
        name = "Crystal Golem",
        description = "Guardian of the underground crystal mines",

        max_health = 150,
        defense = 3,
        damage_resistance = 0.8,

        phases = {
            {
                health_range = {min = 0.70, max = 1.0},
                moveset = "crystal_guard",
                attacks = {"crystal_slam", "crystal_throw"},
                attack_interval = {min = 3.0, max = 5.0},
                behavior = "defensive",
                speed_multiplier = 0.8,
                damage_multiplier = 1.0,
            },
            {
                health_range = {min = 0.35, max = 0.70},
                moveset = "crystal_refraction",
                attacks = {"crystal_slam", "crystal_throw", "laser_sweep"},
                attack_interval = {min = 2.5, max = 4.0},
                behavior = "aggressive",
                speed_multiplier = 1.0,
                damage_multiplier = 1.3,
                transition = {
                    type = "shield",
                    animation = "charge_crystal",
                    duration = 3.0,
                    invulnerable = true,
                    camera_shake = {intensity = 7, duration = 2.0},
                    spawn_hazards = {"spikes"}, -- Wake linked pulse-only Spikes during the shield transition.
                },
            },
            {
                health_range = {min = 0.0, max = 0.35},
                moveset = "crystal_shatter",
                attacks = {"ground_slam", "crystal_barrage", "laser_sweep", "summon_crystals"},
                attack_interval = {min = 1.5, max = 3.0},
                behavior = "berserk",
                speed_multiplier = 1.3,
                damage_multiplier = 1.5,
                transition = {
                    type = "transform",
                    animation = "shatter_reform",
                    duration = 3.5,
                    invulnerable = true,
                    camera_shake = {intensity = 12, duration = 3.0},
                },
            },
        },

        boss_visual_type = "sprite",
        visual_component = "sprite",
        size = {width = 160, height = 160},
        audio = nil,

        on_defeat = {
            currency = {min = 300, max = 500},
            unlock_flag = "catacombs_boss_defeated",
        },

        arena = nil,
    },

    --[[========================================================================
        LATE GAME BOSS (WARNING: Requires custom assets)
    ========================================================================]]

    sanctum_boss = {
        ground_motion = true, -- Walk on terrain between attacks and phase transitions.
        name = "Shadow Knight",
        description = "Corrupted champion of the dark castle",

        max_health = 200,
        defense = 4,
        damage_resistance = 0.85,

        phases = {
            {
                health_range = {min = 0.75, max = 1.0},
                moveset = "dark_swordsman",
                attacks = {"sword_combo", "dash_slash", "dark_wave"},
                attack_interval = {min = 2.0, max = 3.5},
                behavior = "skilled",
                speed_multiplier = 1.2,
                damage_multiplier = 1.0,
            },
            {
                health_range = {min = 0.40, max = 0.75},
                moveset = "sanctum_call",
                attacks = {"sword_combo", "dash_slash", "dark_wave", "summon_shadows"},
                attack_interval = {min = 1.5, max = 3.0},
                behavior = "aggressive",
                speed_multiplier = 1.4,
                damage_multiplier = 1.3,
                transition = {
                    type = "teleport",
                    animation = "shadow_merge",
                    duration = 2.0,
                    invulnerable = true,
                    teleport_to = "arena_center",
                },
            },
            {
                health_range = {min = 0.20, max = 0.40},
                moveset = "sanctum_clones",
                attacks = {"berserk_combo", "shadow_clones", "dark_wave", "summon_shadows"},
                attack_interval = {min = 1.0, max = 2.5},
                behavior = "relentless",
                speed_multiplier = 1.6,
                damage_multiplier = 1.5,
                transition = {
                    type = "rage",
                    animation = "shadow_burst",
                    duration = 2.5,
                    invulnerable = true,
                    camera_shake = {intensity = 15, duration = 2.0},
                    arena_darkness = true,
                },
            },
            {
                health_range = {min = 0.0, max = 0.20},
                moveset = "sanctum_blades",
                attacks = {"berserk_combo", "shadow_clones", "dark_wave", "blade_storm"},
                attack_interval = {min = 0.8, max = 2.0},
                behavior = "desperate",
                speed_multiplier = 1.8,
                damage_multiplier = 2.0,
                transition = {
                    type = "desperation",
                    animation = "final_form",
                    duration = 3.0,
                    invulnerable = true,
                    camera_shake = {intensity = 20, duration = 2.5},
                },
            },
        },

        boss_visual_type = "sprite",
        visual_component = "sprite",
        size = {width = 96, height = 128},
        audio = nil,

        on_defeat = {
            currency = {min = 500, max = 800},
            unlock_flag = "sanctum_boss_defeated",
        },

        arena = nil,
    },

    --[[========================================================================
        MINI-BOSS (WARNING: Requires custom assets)
    ========================================================================]]

    factory_boss = {
        ground_motion = true, -- Follow terrain while patrolling and chasing.
        name = "Corrupted Sentinel",
        description = "Malfunctioning guardian construct",

        max_health = 60,
        defense = 2,
        damage_resistance = 0.95,

        phases = {
            {
                health_range = {min = 0.50, max = 1.0},
                moveset = "factory_patrol_fire",
                attacks = {"laser_shot", "dash_slash"},
                attack_interval = {min = 2.0, max = 3.5},
                behavior = "patrol",
                speed_multiplier = 1.0,
                damage_multiplier = 1.0,
            },
            {
                health_range = {min = 0.0, max = 0.50},
                moveset = "factory_unstable",
                telegraph_scale = 0.9, -- The unstable machine winds up a little faster.
                attacks = {"laser_sweep", "dash_slash", "overload"},
                attack_interval = {min = 1.5, max = 2.5},
                behavior = "erratic",
                speed_multiplier = 1.3,
                damage_multiplier = 1.2,
                transition = {
                    type = "malfunction",
                    animation = "sparking",
                    duration = 1.5,
                    invulnerable = true,
                },
            },
        },

        boss_visual_type = "sprite",
        visual_component = "sprite",
        size = {width = 96, height = 96},
        audio = nil,

        on_defeat = {
            currency = {min = 80, max = 120},
            unlock_flag = "factory_boss_defeated",
        },

        arena = nil,
    },

    --[[========================================================================
        FINAL BOSS (WARNING: Requires custom assets)
    ========================================================================]]

    ruins_boss = {
        ground_motion = true, -- Walk on terrain between attacks, including teleport strikes.
        name = "The Dark Lord",
        description = "Ancient evil awakened",

        max_health = 300,
        defense = 5,
        damage_resistance = 0.75,

        phases = {
            {
                health_range = {min = 0.75, max = 1.0},
                moveset = "shadow_ambush",
                attacks = {"sword_combo", "shadow_bolt", "teleport_strike"},
                attack_interval = {min = 2.5, max = 4.0},
                behavior = "testing",
                speed_multiplier = 1.0,
                damage_multiplier = 1.0,
            },
            {
                health_range = {min = 0.50, max = 0.75},
                moveset = "ruins_shadow_host",
                attacks = {"sword_combo", "shadow_bolt", "teleport_strike", "summon_shadows"},
                attack_interval = {min = 2.0, max = 3.5},
                behavior = "aggressive",
                speed_multiplier = 1.2,
                damage_multiplier = 1.2,
                transition = {
                    type = "power_up",
                    animation = "dark_aura",
                    duration = 3.0,
                    invulnerable = true,
                    camera_shake = {intensity = 10, duration = 2.5},
                },
            },
            {
                health_range = {min = 0.25, max = 0.50},
                moveset = "ruins_dark_beam",
                attacks = {"berserk_combo", "shadow_barrage", "teleport_strike", "summon_shadows", "dark_beam"},
                attack_interval = {min = 1.5, max = 3.0},
                behavior = "relentless",
                speed_multiplier = 1.4,
                damage_multiplier = 1.5,
                transition = {
                    type = "transform",
                    animation = "second_form",
                    duration = 4.0,
                    invulnerable = true,
                    camera_shake = {intensity = 15, duration = 3.0},
                    cutscene = true,
                },
            },
            {
                health_range = {min = 0.0, max = 0.25},
                moveset = "ruins_last_ritual",
                attacks = {"ultimate_combo", "shadow_barrage", "dark_beam", "summon_shadows"},
                attack_interval = {min = 1.0, max = 2.5},
                behavior = "desperate",
                speed_multiplier = 1.6,
                damage_multiplier = 2.0,
                transition = {
                    type = "final_form",
                    animation = "ultimate_power",
                    duration = 5.0,
                    invulnerable = true,
                    camera_shake = {intensity = 20, duration = 4.0},
                    cutscene = true,
                },
            },
        },

        boss_visual_type = "sprite",
        visual_component = "sprite",
        size = {width = 192, height = 192},
        audio = nil,

        on_defeat = {
            currency = {min = 1000, max = 1500},
            unlock_flag = "ruins_boss_defeated",
        },

        arena = nil,
    },
}

return BossTypes
