-- Retain passage only for a player who entered while intangibility was active. `active` here is the passage of
-- the physics step whose overlap the trigger reports: action_barrier.script passes the passage it saw at its
-- previous update too, and the player publishes it for the whole step in which a dash ends.
local M = {}

function M.next_inside(player_nearby, inside, active)
    return player_nearby == true and (inside == true or active == true)
end

function M.collision_enabled(active, inside)
    return not (active == true or inside == true)
end

return M
