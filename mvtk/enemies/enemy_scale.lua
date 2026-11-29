-- Resolve authored enemy configuration from reference pixels to world pixels.
-- Placed enemy properties arrive in world pixels and never pass through here.
local M = {}

local REFERENCE_TILE_HEIGHT = 64

M.TYPE_KEYS = {
    "speed", "chase_speed", "detection_range", "attack_detection_range",
    "swoop_detection_range", "ally_detection_range", "patrol_distance",
    "hover_height", "attack_range", "attack_height", "projectile_speed",
    "charge_speed", "charge_distance", "swoop_speed", "dart_speed",
    "dart_vertical_speed", "rise_range", "rise_height", "rise_speed",
    "swim_speed", "crawl_speed", "hop_height", "leash_distance", "ambush_range",
    "swarm_ring_radius", "swarm_separation", "ledge_margin", "death_burst_speed",
    "split_spacing_px", "death_hazard_width", "death_hazard_height", "summon.radius",
}

M.DEFAULT_KEYS = {
    "chase_speed", "crawl_speed", "ambush_range", "swarm_ring_radius",
    "swarm_separation", "swim_speed", "swim_margin_px", "hop_height",
    "leash_distance", "death_burst_speed", "split_spacing_px", "death_hazard_width",
    "death_hazard_height", "summon.radius", "champion.engage_range",
}

M.UNSCALED = {
    aim_lead = "Velocity prediction multiplier",
    ["aim_mounts.ceiling.centre"] = "Resting aim in degrees",
    ["aim_mounts.ceiling.half_width"] = "Aim arc in degrees",
    ["aim_mounts.floor.centre"] = "Resting aim in degrees",
    ["aim_mounts.floor.half_width"] = "Aim arc in degrees",
    ["aim_mounts.free.centre"] = "Resting aim in degrees",
    ["aim_mounts.free.half_width"] = "Aim arc in degrees",
    ["aim_mounts.wall_left.centre"] = "Resting aim in degrees",
    ["aim_mounts.wall_left.half_width"] = "Aim arc in degrees",
    ["aim_mounts.wall_right.centre"] = "Resting aim in degrees",
    ["aim_mounts.wall_right.half_width"] = "Aim arc in degrees",
    aim_tolerance = "Firing tolerance in degrees",
    aim_turn_speed = "Turning speed in degrees per second",
    attack_cooldown = "Seconds between attacks",
    attack_duration = "Active attack seconds",
    attack_windup = "Windup seconds",
    burst_count = "Shots per burst",
    burst_interval = "Seconds between shots in a burst",
    ["champion.damage_mult"] = "Contact damage multiplier",
    ["champion.enrage_below"] = "Remaining health fraction",
    ["champion.health_mult"] = "Health multiplier",
    ["champion.scale_mult"] = "Body and art multiplier",
    charge_cooldown = "Seconds between charges",
    chase_speed_mult = "Chase speed multiplier",
    cleanup_delay = "Seconds before corpse removal",
    ["color.1"] = "Red tint channel",
    ["color.2"] = "Green tint channel",
    ["color.3"] = "Blue tint channel",
    ["color.4"] = "Alpha tint channel",
    contact_damage = "Contact damage",
    contact_damage_cooldown = "Seconds between contact hits",
    crawl_half_height_px = "Collision half-height follows enemy Size",
    crawl_probe_tiles = "Support probe measured in tile heights",
    crawl_skin_px = "Fixed clearance outside the scaled crawling body",
    damage = "Damage",
    dart_interval = "Seconds before reversing dart direction",
    death_burst_count = "Shots per death burst",
    death_hazard_time = "Hazard lifetime in seconds",
    ["defense.armor_hits"] = "Hits to break armor",
    ["defense.guard_hits"] = "Hits to break guard",
    ["defense.guard_open_time"] = "Seconds before the guard closes",
    ["defense.guard_recoil_px_s"] = "Recoil speed applied to the player",
    ["defense.guard_top_margin_px"] = "Top guard offset from the enemy centre",
    ["defense.rear_damage_mult"] = "Rear hit damage multiplier",
    ["defense.shield_down_time"] = "Seconds with shield lowered",
    ["defense.shield_up_time"] = "Seconds with shield raised",
    ["drops.currency.chance"] = "Loot probability",
    ["drops.currency.max"] = "Maximum currency count",
    ["drops.currency.min"] = "Minimum currency count",
    fall_gravity_tiles = "Acceleration measured in tile heights per second squared",
    ground_skin_px = "Fixed clearance outside the scaled ground body",
    health = "Health",
    hop_interval = "Idle seconds between hops",
    hop_land_time = "Landing pause in seconds",
    hop_prepare_time = "Hop windup in seconds",
    iframe_flash_period = "Seconds between flashes",
    iframes_on_hit = "Invulnerability seconds after a hit",
    invincibility_time = "Invulnerability seconds",
    knockback_force = "Knockback applied to the player",
    knockback_resistance = "Fraction of received knockback resisted",
    leash_cooldown = "Seconds before detecting again after returning",
    leash_time = "Seconds outside the radius before returning",
    ledge_margin_tiles = "Ledge margin measured in tile widths",
    ledge_probe_depth_tiles = "Floor probe measured in tile heights",
    ledge_step_tolerance_tiles = "Floor step measured in tile heights",
    max_fall_speed_tiles = "Speed measured in tile heights per second",
    poise_threshold = "Accumulated damage needed to stagger",
    projectile_damage = "Damage per projectile",
    reflect_damage_mult = "Reflected damage multiplier",
    scale = "Body and art multiplier",
    shield_tell_period = "Seconds between shield tells",
    shoot_cooldown = "Seconds between shots",
    spawn_settle_depth_tiles = "Floor search measured in tile heights",
    spike_armored_time = "Seconds with spikes armed",
    spike_contact_multiplier = "Armed contact damage multiplier",
    spike_exposed_time = "Seconds with spikes exposed",
    ["spike_warn_color.1"] = "Red warning tint channel",
    ["spike_warn_color.2"] = "Green warning tint channel",
    ["spike_warn_color.3"] = "Blue warning tint channel",
    spike_warn_time = "Spike warning seconds",
    split_count = "Children per split",
    split_max_depth = "Maximum split generations",
    split_size = "Child scale relative to parent",
    step_down_tiles = "Step down measured in tile heights",
    step_up_tiles = "Step up measured in tile heights",
    ["summon.count"] = "Attempts per summon",
    ["summon.interval"] = "Seconds between summon attempts",
    ["summon.max_alive"] = "Maximum living helpers",
    ["summon.max_total"] = "Maximum spawns per life",
    ["summon.telegraph_time"] = "Seconds of charge before summoning",
    swarm_cohesion = "Weight of neighbour separation steering",
    swoop_duration = "Swoop duration in seconds",
    telegraph_time = "Attack warning seconds",
    world_scale = "Explicit factor or zero for automatic scaling",
    world_scale_reference_tile = "Reference tile height used to compute the factor",
}

function M.factor(world_scale, reference_tile, tile_height)
    if world_scale and world_scale > 0 then return world_scale end
    return (tile_height or REFERENCE_TILE_HEIGHT) / (reference_tile or REFERENCE_TILE_HEIGHT)
end

local function apply(config, keys, factor)
    if factor == 1 then return end
    for _, path in ipairs(keys) do
        local parent, key = path:match("^([^.]+)%.(.+)$")
        local fields = config
        if parent then
            fields = config[parent]
        else
            key = path
        end
        if type(fields) == "table" and type(fields[key]) == "number" then
            fields[key] = fields[key] * factor
        end
    end
end

-- Both callers own the copy they pass in.
function M.apply_type(config, factor)
    apply(config, M.TYPE_KEYS, factor)
    return config
end

function M.apply_defaults(defaults, factor)
    if not defaults._world_scaled then
        apply(defaults, M.DEFAULT_KEYS, factor)
        defaults.world_scale_factor = factor
        defaults._world_scaled = true
    end
    return defaults
end

return M
