local M = {}

-- Box2D compares float endpoints after physics scaling. Far from the origin
-- even distinct world coordinates can collapse to the same point.
M.EPSILON = 0.01

function M.is_near_zero(from, to)
    return math.abs(from.x - to.x) < M.EPSILON and math.abs(from.y - to.y) < M.EPSILON
end

return M
