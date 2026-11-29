-- Last walkable, room-local placement shared by death drops and hazard returns.
-- Trigger hazards cannot be raycast, so their authored rectangles are tracked
-- separately. No safe sample means the fee is waived rather than trapping it.
local Util = require "mvtk.core.util"
local CONFIG_MODULE = "developer.config.resolved_config"
local loaded_config
local function resolved_config()
    loaded_config = loaded_config or Util.require_config(CONFIG_MODULE, nil)
    return loaded_config
end
local Surface = require "mvtk.core.surface_classifier"
local Geometry = require "mvtk.map.streaming.room_geometry"
local ColliderBounds = require "mvtk.player.collider_bounds"
local M = {}
local blockers = {}
local RoomManager
-- A bone-feet body's edge rays start this far inside its sides, so a body flush
-- against a wall does not start a ray inside it.
local EDGE_INSET = 2

local function return_sampling_enabled(progression)
    return (progression and progression.hazard_return and progression.hazard_return.enabled == true)
        or require("mvtk.hazards.hazard_contact").return_sampling_override()
end

function M.return_sampling_enabled()
    local Config = loaded_config or resolved_config()
    return return_sampling_enabled(Config and Config.progression)
end
function M.sampling_enabled()
    local Config = loaded_config or resolved_config()
    local progression = Config and Config.progression
    return (progression and progression.death and progression.death.drop_enabled == true)
        or return_sampling_enabled(progression)
end
local function rooms()
    RoomManager = RoomManager or require "mvtk.map.streaming.room_manager"
    return RoomManager
end

-- Called by static hazard/water scripts after their world transform is ready.
-- Keep the live owner so activation/retraction changes need no frame messages.
function M.register_blocker(id, owner, position, width, height, water)
    blockers[id] = { owner = owner, x = position.x, y = position.y,
        width = tonumber(width) or 0, height = tonumber(height) or 0,
        water = water == true }
end
function M.unregister_blocker(id) blockers[id] = nil end
function M.clear() blockers = {} end

-- bottom/top (optional): the body's soles and head relative to y, for a hero
-- with bone feet. Without them the body is half_height either side of y.
function M.is_safe(room_id, x, y, half_width, half_height, allow_water, bottom, top)
    local rm = rooms()
    local low = y + (bottom or -(half_height or 0))
    local high = y + (top or (half_height or 0))
    for _, zone in pairs(blockers) do
        local owner = zone.owner
        if (zone.water and not allow_water)
            or (not zone.water and owner.is_enabled ~= false and not owner.is_retracted) then
            if zone.width <= 0 or zone.height <= 0 then
                -- An unconfigured legacy zone has no trustworthy footprint.
                -- Conservatively refuse this room instead of guessing a size.
                if rm.get_room_for_position(zone) == room_id then return false end
            elseif math.abs(x - zone.x) <= zone.width * 0.5 + (half_width or 0)
                and low <= zone.y + zone.height * 0.5 and high >= zone.y - zone.height * 0.5 then
                return false
            end
        end
    end
    return true
end

-- The body a sample keeps (plan GF-C D-GC-1): a hero with bone feet stands on
-- his soles and ends at his standing head bone. nil for every other hero, who
-- keeps the movement collider's box.
local function bone_body(self)
    if not ColliderBounds.bone_feet(self._bone_physics) then return nil end
    return ColliderBounds.bottom(self), ColliderBounds.standing_top(self)
end

local function ground_under(x, y, reach)
    local from = vmath.vector3(x, y, 0)
    local hit = physics.raycast(from, from - vmath.vector3(0, reach, 0),
        { Surface.GROUPS.SOLID, Surface.GROUPS.WORLD })
    return hit ~= nil and Surface.classify_normal(hit.normal) == Surface.KINDS.GROUND
end

-- Stable terrain under a sample; moving and one-way platforms are excluded.
-- A hero without bone feet needs it under the root, as he always has. A bone-
-- feet body needs it under its middle and both sides: the ground fits the whole
-- body, so the hero is not put back with half of it over a drop.
local function supported(sample, x, y)
    if not sample.bottom then
        return ground_under(x, y, math.max(1, sample.half_height * 2 + math.abs(sample.foot_adjust)))
    end
    local reach = math.max(1, sample.half_height - sample.bottom)
    local edge = math.max(0, sample.half_width - EDGE_INSET)
    return ground_under(x, y, reach) and ground_under(x - edge, y, reach) and ground_under(x + edge, y, reach)
end

-- A sample is kept only where the body stands on the ground: the solver keeps
-- reporting grounded for a few frames after the floor ends (bone_physics.lua
-- bridges ray misses with its cached ground plane) and its side rays hold a
-- body whose root is already past an edge. Those frames keep the last sample.
function M.observe(self)
    if not M.sampling_enabled() or not self.grounded or self._is_dead or self._room_arrival
        or self._in_water or self._in_climb or self._ledge_kinematic
        or self._grapple_active or self._block_grab or self._ground_is_platform then return false end
    local pos = self.pos
    if not pos then return false end
    local group = self._bone_physics and self._bone_physics.last_ground_group
    if group ~= Surface.GROUPS.SOLID and group ~= Surface.GROUPS.WORLD
        and group ~= Surface.GROUPS.GROUND then return false end
    local rm = rooms()
    if not rm.is_startup_ready() then return false end
    local room_id = rm.get_room_for_position(pos)
    if not room_id or not rm.is_room_enterable(room_id) then return false end
    local room = rm.get_room_data(room_id)
    if not room then return false end
    local hw, hh = self.collider_half_width or 0, self.collider_half_height or 0
    local bottom, top = bone_body(self)
    -- A crawl or slide under a roof is not where his standing body fits.
    if bottom and not ColliderBounds.has_standing_headroom(self, pos) then return false end
    if not M.is_safe(room_id, pos.x, pos.y, hw, hh, nil, bottom, top) then return false end
    local x, y = Geometry.compute_spawn_xy(room)
    local local_x, local_y = pos.x - x, pos.y - y
    local foot_adjust = self.foot_floor_adjust or 0
    local sample = self._death_safe_ground
    -- Standing still re-reads nothing: the same place was checked last frame.
    local same = sample and sample.room_id == room_id and sample.x == local_x and sample.y == local_y
        and sample.half_width == hw and sample.half_height == hh and sample.bottom == bottom and sample.top == top
    if not same and not supported({ half_width = hw, half_height = hh, foot_adjust = foot_adjust,
        bottom = bottom }, pos.x, pos.y) then return false end
    sample = sample or {}
    sample.room_id, sample.x, sample.y = room_id, local_x, local_y
    sample.half_width, sample.half_height = hw, hh
    sample.foot_adjust = foot_adjust
    sample.bottom, sample.top = bottom, top
    self._death_safe_ground = sample
    return true
end

local function placement(self, sample, opts)
    if not sample then return nil end
    opts = opts or {}
    local rm = rooms()
    local room_id = rm.get_room_for_position(self.pos) or rm.get_current_room()
    if room_id ~= sample.room_id then
        local neighbor = false
        if opts.neighbor_rooms and room_id then
            for _, edge in ipairs(rm.get_room_neighbors(room_id) or {}) do
                if edge.id == sample.room_id then neighbor = true; break end
            end
        end
        if not neighbor or not rm.is_room_enterable(sample.room_id) then return nil end
    end
    if opts.fit_current_collider and sample.half_height < (self.collider_half_height or 0) then return nil end
    local room = rm.get_room_data(sample.room_id)
    if not room then return nil end
    local x, y = Geometry.compute_spawn_xy(room)
    if not M.is_safe(sample.room_id, x + sample.x, y + sample.y,
        sample.half_width, sample.half_height, opts.allow_water, sample.bottom, sample.top) then return nil end
    -- A destructible/crumbling floor may have disappeared since the sample.
    local from = vmath.vector3(x + sample.x, y + sample.y, 0)
    if not supported(sample, from.x, from.y) then return nil end
    return { room_id = sample.room_id, x = sample.x, y = sample.y, world = from }
end

function M.peek(self, opts)
    return placement(self, self._death_safe_ground, opts)
end

function M.forget(self)
    self._death_safe_ground = nil
end

function M.capture(self)
    local sample = self._death_safe_ground
    M.forget(self)
    local result = placement(self, sample)
    if result then return { room_id = result.room_id, x = result.x, y = result.y } end
end
return M
