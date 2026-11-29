-- How fast a Pushable Block moves when the player walks into it: one rule for the block
-- (mvtk/prefabs/pushable_block.script) and the player who drives it (mvtk/player/block_grab_contact.lua).
-- The numbers are the block's own script properties, so a creator's push settings stay the speed they get.
local M = {}

-- The block's push properties, read by name from its script component.
M.PROPERTIES = { "push_force", "min_force_scale", "max_force_scale", "push_drive_scale", "push_max_speed" }

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

-- The speed (px/s, never negative) a block settles at when the player walks into it at `walk` px/s: its push
-- force times the walk's force scale (walk / 140, within the block's force scales) times its drive share,
-- capped by its max speed (0 keeps it uncapped). These are the numbers the block always settled at.
function M.settled_speed(props, walk)
    walk = math.abs(tonumber(walk) or 0)
    if walk <= 0 then return 0 end
    props = props or {}
    local lo = math.max(0, tonumber(props.min_force_scale) or 0.35)
    local hi = math.max(lo, tonumber(props.max_force_scale) or 1.5)
    local scale = clamp(walk / 140, lo, hi)
    local drive = clamp(tonumber(props.push_drive_scale) or 0.72, 0, 1)
    local speed = math.abs((tonumber(props.push_force) or 2200) * scale * drive)
    local cap = math.max(0, tonumber(props.push_max_speed) or 700)
    if cap > 0 then speed = math.min(speed, cap) end
    return speed
end

-- The speed the player pushes the block at: the block's settled speed, never faster than he walks.
function M.push_speed(props, walk)
    walk = math.abs(tonumber(walk) or 0)
    return math.min(walk, M.settled_speed(props, walk))
end

-- Raycast groups claim collision-group slots (see surface_classifier.lua), so
-- list only groups some collider uses; "bounds" is a Tiled layer name only.
M.SWEEP_GROUPS = { require("mvtk.core.surface_classifier").GROUPS.SOLID }
local SWEEP_SKIN = 0.1

-- How far (signed px) a block centred at `pos`, `width` by `height` px, can move by `delta_x` before a wall:
-- returns the allowed move, whether a wall stopped it, and whether a ray failed (then it does not move at all).
-- The block makes its pushes and pulls with this; the player who pushes it asks the same question first, so he
-- walks exactly the step the block will make in the same frame.
function M.sweep(pos, width, height, delta_x)
    local distance = math.abs(tonumber(delta_x) or 0)
    -- A step under a hundredth of a pixel cannot move the block, and its ray counts as zero length far from
    -- the origin (mvtk/debug/ray_trace.lua EPSILON): a 0.008 px sub-step of a held block traced one there.
    if distance < 0.01 then
        return 0, false
    end
    if not (physics and physics.raycast) then
        return 0, true, true
    end

    local dir = delta_x > 0 and 1 or -1
    local half_w = math.max(0.5, (tonumber(width) or 128) * 0.5)
    local half_h = math.max(0.5, (tonumber(height) or 128) * 0.5)
    local leading_x = (pos.x or 0) + dir * half_w
    local target_x = leading_x + delta_x
    local y_inset = math.max(0, half_h - 0.5)
    local nearest = distance
    local blocked = false
    local successful_cast = false
    local failed_cast = false

    -- Cast the leading face at both corners and the centre. The generated
    -- block collider uses capture_width/capture_height as its full extents,
    -- so clamping the centre by the nearest leading-face hit is a swept-box
    -- guard for the axis-aligned horizontal movement used by push and pull.
    for _, offset_y in ipairs({ -y_inset, 0, y_inset }) do
        local from = vmath.vector3(leading_x, (pos.y or 0) + offset_y, pos.z or 0)
        local to = vmath.vector3(target_x, from.y, from.z)
        -- Far from the origin a vector cannot hold a very small step, and the
        -- engine warns about a zero-length ray on every draw. Such a step
        -- cannot move the block either.
        if to.x == from.x then return 0, false end
        local ok, hit = pcall(physics.raycast, from, to, M.SWEEP_GROUPS)
        if ok then
            successful_cast = true
            if hit then
                local normal_x = tonumber(hit.normal and hit.normal.x) or 0
                local hit_distance = nil
                if hit.position and hit.position.x then
                    hit_distance = ((hit.position.x or leading_x) - leading_x) * dir
                elseif tonumber(hit.fraction) then
                    hit_distance = distance * clamp(tonumber(hit.fraction), 0, 1)
                end
                if hit_distance and hit_distance >= -SWEEP_SKIN
                    and math.abs(normal_x) > 0.25 then
                    nearest = math.min(nearest, math.max(0, hit_distance))
                    blocked = true
                end
            end
        else
            failed_cast = true
        end
    end

    -- A transient raycast API failure must fail closed. Moving the full step
    -- here would reintroduce the exact dt-spike tunnelling this sweep prevents.
    if failed_cast or not successful_cast then
        return 0, true, true
    end
    if blocked then
        return dir * math.max(0, nearest - SWEEP_SKIN), true
    end
    return delta_x, false
end

return M
