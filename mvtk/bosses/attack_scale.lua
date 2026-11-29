-- Framework boss patterns use 64-pixel tiles. Resolve pixel values into the
-- project's units without changing angles, timing, damage or the shared source.
local M = {}
local Util = require "mvtk.core.util"
local Stationary = require "mvtk.bosses.stationary_attack_defaults"
local Moving = require "mvtk.bosses.moving_attack_defaults"

M.PIXEL_KEYS = {
    speed = true,             -- px/s: projectile, hazard or special movement
    dash_speed = true,        -- px/s: charge movement
    slam_speed = true,        -- px/s: downward movement
    dash_distance = true,     -- px: charge travel
    range = true,             -- px: attack range
    attack_range = true,      -- px: special attack range
    reach = true,             -- px: melee reach
    width = true,             -- px: attack width
    height = true,            -- px: attack height
    hitbox_half_width = true, -- px: horizontal hitbox half-size
    hitbox_half_height = true, -- px: vertical hitbox half-size
    radius = true,            -- px: circular attack radius
    radius_step = true,       -- px: radius increment
    spawn_radius = true,      -- px: spawn distance from the boss
    beam_length = true,       -- px: beam length
    beam_width = true,        -- px: beam width
    thickness = true,         -- px: ring or wave thickness
    jump_height = true,       -- px: attack jump height
    vertical_clearance = true, -- px: vertical space required by the attack
    edge_padding = true,      -- px: arena-edge clearance
    knockback = true,         -- px or px/s: horizontal knockback
    knockback_y = true,       -- px or px/s: vertical knockback
    throw_knockback = true,   -- px or px/s: horizontal throw knockback
    throw_knockback_y = true, -- px or px/s: vertical throw knockback
}

-- Several new blocks use short field names that older kinds never scaled.
local SCOPED_PIXEL_KEYS = {
    telegraph_size = {x = true, y = true},
    ground_wave = {distance = true},
    sweep = {length = true},
    rain = {gap_width = true},
    leap = {max_distance = true},
    dive = {rise = true, track_speed = true},
}

-- These fields also follow World scale when resolving a live cast. Keep the
-- standalone pattern copier's original field set for its other callers.
local CAST_SCOPED_PIXEL_KEYS = {beam = {length = true}}

-- Recursive independent copy, including nested attack tables and arrays.
-- k is a positive, unitless factor supplied by the boss pattern resolver.
function M.scale_pattern(pattern, k, scoped_keys, live_cast)
    local out = {}
    for key, value in pairs(pattern) do
        if type(value) == "table" then
            local keys = SCOPED_PIXEL_KEYS[key] or (live_cast and CAST_SCOPED_PIXEL_KEYS[key])
            out[key] = M.scale_pattern(value, k, keys, live_cast)
        elseif type(value) == "number" and (M.PIXEL_KEYS[key] or (live_cast and key == "telegraph_offset")
            or (scoped_keys and scoped_keys[key])) then
            out[key] = value * k
        else
            out[key] = value
        end
    end
    return out
end

-- Resolve through the same settings section as enemy movement.
function M.world_factor(tile)
    local Runtime = require "developer.config.runtime_settings"
    return Runtime.section("enemy_defaults", require "developer.config.enemy_defaults", tile).world_scale_factor
end

function M.legacy_attack_factor(config, tile)
    -- The original attack scale used tile width. Preset movement and moveset
    -- ranges did not use it.
    return M.factor(config, (tile.width or 64) / 64)
end

function M.factor(config, world_factor)
    local override = tonumber(config and config.attack_pixel_scale)
    return override and override > 0 and override < math.huge and override or world_factor
end

-- Build these fallbacks into the cast only when converting its units.
local ATTACK_PIXELS = {
    melee_range = 80,
    default_melee_width = 60,
    default_melee_height = 80,
    default_melee_knockback_x = 200,
    default_melee_knockback_y = 100,
    default_aoe_radius = 150,
    default_aoe_knockback = 150,
    default_projectile_speed = 300,
    default_projectile_spawn_offset = 30,
    default_projectile_fallback_radius = 50,
    default_beam_length = 400,
    default_beam_width = 40,
    default_mine_radius = 48,
    default_wave_radius_step = 80,
    default_grab_throw_kb = 350,
    default_slam_dodge_height = 0,
    behind_player_distance = Moving.behind_player_distance,
    default_charge_distance = 180,
    default_charge_edge_padding = 72,
    default_charge_half_width = 72,
    default_wave_thickness = 40,
    default_telegraph_width = 80,
    default_telegraph_height = 40,
    legacy_hazard_min_radius = 48,
    legacy_hazard_radius_per_count = 18,
    legacy_explosion_radius = 100,
    legacy_blade_storm_speed = 300,
    chase_speed = 300, -- Charge fallback uses the default, independent of the phase chase speed.
}

local MOVEMENT_PIXELS = {
    chase_speed = 120,
    attack_range = 150,
    min_chase_distance = 80,
    engage_range = 800,
    approach_margin = 8,
    near_wall_distance = 64,
    player_height_dead_band = 24,
    contact_knockback_x = 120,
    contact_knockback_y = 80,
    jump_height = 96,
    jump_min_travel = 4,
    behind_player_distance = Moving.behind_player_distance,
}

local PHASE_PIXELS = {"attack_range", "chase_speed", "jump_height", "jump_speed", "hover_height", "leash_radius"}

-- Copy reference-pixel presets before the manager merges world-pixel fields
-- from a placement. A placed phase can still inherit a scaled preset value.
function M.for_config(config, factor, defaults)
    local out = Util.deep_copy(config)
    if factor == 1 then return out end
    defaults = defaults or {}
    for key, fallback in pairs(MOVEMENT_PIXELS) do
        out[key] = (tonumber(out[key]) or tonumber(defaults[key]) or fallback) * factor
    end
    for _, phase in ipairs(out.phases or {}) do
        for _, key in ipairs(PHASE_PIXELS) do
            if type(phase[key]) == "number" then phase[key] = phase[key] * factor end
        end
    end
    return out
end

function M.for_moveset(moveset, factor)
    if factor == 1 then return moveset end
    local out = Util.deep_copy(moveset)
    for _, entry in ipairs(out.entries) do
        if entry.min_range then entry.min_range = entry.min_range * factor end
        if entry.max_range then entry.max_range = entry.max_range * factor end
    end
    return out
end

local function scale_default_block(kind, block, defaults, factor)
    local settings = {}
    for key, value in pairs(block) do settings[key] = value end
    local configured = defaults["default_" .. kind]
    if type(configured) == "table" then
        for key, value in pairs(configured) do settings[key] = value end
    end
    return M.scale_pattern(settings, factor, SCOPED_PIXEL_KEYS[kind])
end

local function snapshot_defaults(kind, defaults, factor)
    defaults = defaults or {}
    local snapshot = {}
    for key, fallback in pairs(ATTACK_PIXELS) do
        snapshot[key] = (tonumber(defaults[key]) or fallback) * factor
    end
    -- These legacy casts can translate to a different kind after applying
    -- entry overrides, so retain the applicable fallback blocks for them.
    if kind == "hazard" then
        for _, name in ipairs({"zone", "ground_wave"}) do
            snapshot["default_" .. name] = scale_default_block(name, Stationary[name], defaults, factor)
        end
    elseif kind == "special" then
        snapshot.default_ring = scale_default_block("ring", Stationary.ring, defaults, factor)
        snapshot.default_reposition = scale_default_block("reposition", Moving.reposition, defaults, factor)
    else
        local block = Stationary[kind] or Moving[kind]
        if type(block) == "table" then
            snapshot["default_" .. kind] = scale_default_block(kind, block, defaults, factor)
        end
    end
    return snapshot
end

local function add_cast_defaults(pattern, defaults, factor)
    pattern._attack_pixel_defaults = snapshot_defaults(pattern.type, defaults, factor)
    if pattern.type ~= "combo" or type(pattern.combo) ~= "table" then return end
    for _, step in ipairs(pattern.combo) do
        if type(step) == "table" and step.type and not step.pattern then
            add_cast_defaults(step, defaults, factor)
        end
    end
end

function M.attack_value(pattern, key, fallback)
    local defaults = pattern and pattern._attack_pixel_defaults
    if defaults and defaults[key] ~= nil then return defaults[key] end
    return fallback
end

function M.hazard_radius(pattern, count)
    if count then
        return math.max(M.attack_value(pattern, "legacy_hazard_min_radius", 48),
            count * M.attack_value(pattern, "legacy_hazard_radius_per_count", 18))
    end
end

-- Preserve the older charge patterns that use range or omit both distances.
function M.charge_distance(pattern)
    return math.max(0, tonumber(pattern.dash_distance or pattern.range)
        or M.attack_value(pattern, "default_charge_distance", 180))
end

-- Resolve a melee box in facing-relative pixels. Keep the forward edge of
-- wide swings and clip their rear edge at the boss's origin.
function M.melee_box(pattern, defaults)
    defaults = defaults or {}
    local midpoint = math.max(0, tonumber(pattern.range)
        or M.attack_value(pattern, "melee_range", tonumber(defaults.melee_range) or 80)) * 0.5
    local width = math.max(0, tonumber(pattern.width)
        or math.max(midpoint, M.attack_value(pattern, "default_melee_width", tonumber(defaults.default_melee_width) or 60)))
    local height = math.max(0, tonumber(pattern.height)
        or M.attack_value(pattern, "default_melee_height", tonumber(defaults.default_melee_height) or 80))
    local near, far = math.max(0, midpoint - width), midpoint + width
    return (near + far) * 0.5, (far - near) * 0.5, height
end

local CHARGE_PATTERN_OVERRIDES = {
    charge_speed = "dash_speed",
    charge_distance = "dash_distance",
    charge_telegraph_time = "telegraph_time",
    charge_duration = "duration",
    charge_cooldown = "cooldown",
    charge_recovery = "recovery",
    charge_edge_padding = "edge_padding",
}

local POSITIVE_CHARGE_OVERRIDES = {
    charge_speed = true,
    charge_distance = true,
}

local function apply_direct_charge_pattern_overrides(pattern, source)
    for source_key, pattern_key in pairs(CHARGE_PATTERN_OVERRIDES) do
        local value = tonumber(source[source_key])
        local accepts_value = value ~= nil and value >= 0
            and (not POSITIVE_CHARGE_OVERRIDES[source_key] or value > 0)
        if accepts_value then
            pattern[pattern_key] = value
        end
    end
end

local function apply_charge_pattern_overrides(pattern, source)
    if type(pattern) ~= "table" or type(source) ~= "table" then
        return
    end

    -- Also accept an explicit attack_tuning table for hand-authored presets.
    -- Tiled class properties are flattened, so their values are applied by
    -- the second pass and take precedence over this optional nested form.
    if type(source.attack_tuning) == "table" then
        apply_direct_charge_pattern_overrides(pattern, source.attack_tuning)
    end
    apply_direct_charge_pattern_overrides(pattern, source)
end

-- Convert framework patterns to project units before applying authored tuning.
function M.for_boss(base_pattern, config, phase, creator_pattern, factor, defaults, legacy)
    if creator_pattern and base_pattern.scale_with_tiles ~= true then factor = 1 end
    local pattern = M.scale_pattern(base_pattern, factor, nil, not legacy)
    if factor ~= 1 and not legacy then add_cast_defaults(pattern, defaults, factor) end
    if pattern.type == "charge" then
        apply_charge_pattern_overrides(pattern, config)
        apply_charge_pattern_overrides(pattern, phase)
    end
    return pattern
end

return M
