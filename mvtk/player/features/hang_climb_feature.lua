local function settings()
    return require("developer.config.runtime_settings").get_player_settings().ladder_climb or {}
end
local cfg = settings()
local M = { id = "hang_climb", order = 22, movement_anims = {
    cfg.hang_idle_animation or "hang", cfg.hang_move_animation or "hang", cfg.mesh_animation or "",
} }

-- A ladder climb clip can start at the phase the player's height gives
-- (clip_cycle_px, clip_phase_px): the clip otherwise starts at its first frame
-- wherever he is, so after a stop his planted hands and feet land between the
-- rungs. The phase is his root's height above clip_phase_px in cycles; the
-- climb-down clip is taken as the climb-up clip played backwards.
-- The height is taken at the start of the frame: a clip started this frame and
-- placed by its cursor runs one frame ahead of a plain start (engine runs:
-- 0.067 of a 0.25 s cycle at 60 Hz, 0.017 at 240 Hz), the height this frame's
-- climb step covers.
function M.pre_physics(self)
    local s = self._host and self._host.features.hang_climb
    if s then s.y = self.pos and self.pos.y or nil end
end

local function ladder_phase(self, state)
    local cycle = tonumber(cfg.clip_cycle_px) or 0
    local s = self._host and self._host.features.hang_climb
    local y = (s and s.y) or (self.pos and self.pos.y)
    if cycle <= 0 or not y then return nil end
    local phase = ((y - (tonumber(cfg.clip_phase_px) or 0)) / cycle) % 1
    if state == "climb_up" then return phase end
    if state == "climb_down" then return (1 - phase) % 1 end
    return nil
end

-- Hanging still, traversing a bar and climbing a mesh are held moves: their
-- clips loop whatever they are called. A ladder keeps its own states and may
-- add where its clip starts.
function M.anim_state(self, state)
    if not self._in_climb or self._in_water then return nil end
    -- The load-time copy: get_player_settings deep-copies the scaled settings,
    -- which would allocate a whole table every climbing frame.
    local current = cfg
    if self._climb_axis == "hang" then
        if math.abs(self.vx or 0) > 0 then return current.hang_move_animation or "hang", true end
        return current.hang_idle_animation or "hang", true
    elseif self._climb_axis == "mesh" and current.mesh_animation and current.mesh_animation ~= "" then
        return current.mesh_animation, true
    elseif self._climb_axis == "vertical" then
        local phase = ladder_phase(self, state)
        if phase then return state, true, phase end
    end
end

return M
