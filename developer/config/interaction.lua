-- developer/config/interaction.lua
-- Tunable defaults for interaction ranges and priorities.

local M = {
    default_range = 192, -- Default reach in world pixels.
    -- Ordinary objects share this priority. Interact goes to the nearest object
    -- at the same priority. Higher priorities still win for levers, stations,
    -- people, and locked doors when they are in reach.
    default_priority = 4,
}

return M
