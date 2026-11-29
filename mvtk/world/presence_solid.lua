-- A newly visible solid must never close around an actor. Query the same
-- polygon and filter as its baked Box2D fixture while the body is disabled.
local Util = require "mvtk.core.util"
local M = {}
local warned = false

-- True when nothing solid overlaps the body's fixtures.
local function clear(body)
    -- Defold 1.14.1's b2d.body.get_world_point reads its point from argument 1
    -- (the body) and always raises, so place the local vertices with the body's
    -- own position and angle.
    local origin, angle = b2d.body.get_position(body), b2d.body.get_angle(body)
    local c, s = math.cos(angle), math.sin(angle)
    for _, fixture in ipairs(b2d.body.get_fixtures(body)) do
        local shape = b2d.fixture.get_shape(body, fixture.index)
        for index, v in ipairs(shape.vertices) do
            shape.vertices[index] = vmath.vector3(origin.x + c * v.x - s * v.y, origin.y + s * v.x + c * v.y, 0)
        end
        local filter = b2d.fixture.get_filter_data(body, fixture.index, 1)
        -- Defold 1.14.1 creates the result table before it reads max_results, so
        -- a call with a filter and no max_results raises. 0 means unlimited.
        local hits = b2d.world.overlap_shape(b2d.body.get_world(body), shape, filter, 0)
        for _, hit in ipairs(hits) do
            if not hit.sensor then return false end
        end
    end
    return true
end

function M.enable_if_clear(component)
    local body = b2d.get_body(component)
    if not body then return false end
    local ok, result = pcall(clear, body)
    if not ok then
        -- A solid that never arrives breaks the room. Turn it on without the
        -- clearance check and say so once.
        if not warned then
            warned = true
            print("[PRESENCE] A solid appeared without its clearance check: " .. tostring(result))
        end
    elseif not result then
        return false
    end
    Util.post_component_enabled(component, true)
    return true
end

return M
