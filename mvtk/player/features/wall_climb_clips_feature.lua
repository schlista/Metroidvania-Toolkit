-- Wall climb clips: a creator's own clips while the player climbs up or down a
-- wall with Wall Climb (player_settings.lua wall_climb.climb_up_animation and
-- climb_down_animation). On a wall the player otherwise asks for one state
-- whatever he does: wall_cling at rest and wall_slide while moving, climbing up
-- included. Blank names, the default, give no answer, so a hero with only a
-- cling clip plays exactly what he played before.
local cfg = require("developer.config.runtime_settings").get_player_settings().wall_climb or {}
local UP = cfg.climb_up_animation or ""
local DOWN = cfg.climb_down_animation or ""
local M = { id = "wall_climb_clips", order = 23, movement_anims = { UP, DOWN } }

-- A climb is read from where he went, not from his velocity: climbing down
-- lets go of the wall each frame and the wall is caught again before the clip
-- is chosen (player_state.lua), so the velocity reads near zero there, and at
-- the top of a climbable stretch Up holds him still. MIN_SPEED is the
-- player's own split between a cling and a slide (player.script).
local MIN_SPEED = 40
local INPUT = 0.1

function M.pre_physics(self, dt, input)
    local s = self._host.features.wall_climb_clips
    s.y = self.pos and self.pos.y or nil
    s.move_y = input and input.move_y or 0
end

function M.post_physics(self, dt)
    local s = self._host.features.wall_climb_clips
    if s.y and self.pos and (dt or 0) > 0 then
        s.vy = (self.pos.y - s.y) / dt
    else
        s.vy = 0
    end
end

-- Only a climb on a wall Wall Climb holds: a wall slide (Wall Jump without
-- Wall Climb, or a wall that refuses climbing) keeps its own state. The climb
-- clips loop whatever they are called.
function M.anim_state(self, state)
    if state ~= "wall_cling" and state ~= "wall_slide" then return nil end
    if (UP == "" and DOWN == "") or self._wall_sliding then return nil end
    local s = self._host.features.wall_climb_clips
    local vy, move_y = s.vy or 0, s.move_y or 0
    if UP ~= "" and move_y > INPUT and vy > MIN_SPEED then return UP, true end
    if DOWN ~= "" and move_y < -INPUT and vy < -MIN_SPEED then return DOWN, true end
    return nil
end

return M
