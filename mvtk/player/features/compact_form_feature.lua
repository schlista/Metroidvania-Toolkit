-- The configured clip names, read once like hang_climb_feature's: a general
-- animation lock that lets movement through must let Compact Form's own names
-- through too, whatever they are called.
local names = require("developer.config.runtime_settings").get_player_settings().compact_form or {}
local M = { id = "compact_form", order = 36,
    movement_anims = { names.idle_animation or "crouch_idle", names.move_animation or "crouch_walk",
        names.roll_animation or "roll" } }

function M.init(self)
    require("mvtk.player.compact_form").init(self)
end

function M.reset(self, reason)
    require("mvtk.player.compact_form").reset(self, reason)
end

function M.pre_physics(self, dt, input)
    require("mvtk.player.compact_form").pre_physics(self, dt, input)
end

function M.owns_motion(self, dt, input)
    return require("mvtk.player.compact_form").owns_motion(self, dt, input)
end

function M.actions(self, input, stunned)
    if require("mvtk.core.pause").get() or stunned or not input.morph_toggle_down then return end
    input.morph_toggle_down = false
    local Compact = require "mvtk.player.compact_form"
    if self._compact_active then Compact.stand(self) else Compact.enter(self) end
end

-- The entry roll plays once; the idle and the crawl loop.
function M.anim_state(self)
    if not self._compact_active then return end
    local cfg, state = self._cfg.compact_form or {}, self._host.features.compact_form
    if (state.roll or 0) > 0 then return cfg.roll_animation or "roll", false end
    return math.abs(self.vx or 0) > (self._cfg.stop_epsilon or 3)
        and (cfg.move_animation or "crouch_walk") or (cfg.idle_animation or "crouch_idle"), true
end

return M
