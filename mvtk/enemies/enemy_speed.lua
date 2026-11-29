-- The value already includes world scale if it came from resolved config.
local M = {}

local function factor(value)
    local n = tonumber(value)
    return n and n > 0 and n or 1
end

local function resolve(self, key, value, chase_factor)
    local placed = self and self._placed_speed
    if not (placed and placed[key]) then
        value = value * factor(self and self._speed_mult) * chase_factor
    end
    return value * factor(self and self._elite_speed_mult)
end

function M.final(self, key, value)
    return resolve(self, key, value, 1)
end

function M.chase(self, value, inherited_mult)
    local mult = tonumber(self and self._chase_speed_mult)
    if not mult or mult <= 0 then mult = inherited_mult end
    return resolve(self, "chase_speed", value, factor(mult))
end

return M
