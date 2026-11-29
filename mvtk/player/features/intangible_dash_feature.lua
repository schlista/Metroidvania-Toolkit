local M = { id = "intangible_dash", order = 32 }

function M.apply_abilities(overrides, base, is_unlocked)
    local settings = require("developer.config.runtime_settings").get_player_settings()
    local config = {}
    for key, value in pairs(settings.intangible_dash or {}) do config[key] = value end
    config.enabled = is_unlocked("intangible_dash")
    overrides.intangible_dash = config
end

function M.post_physics(self, dt)
    local config = self._cfg.intangible_dash or {}
    local enabled = config.enabled == true
    local left = 0
    if config.during_air_dash == true then left = math.max(left, self._dash_t or 0) end
    if config.during_slide == true then left = math.max(left, self._slide_t or 0) end
    local active = enabled and left > 0
    local state = self._host.features.intangible_dash
    -- A dash that ran out during this step carried him on intangible until it ended, and a barrier sees that step's
    -- overlap only after it: the passage is published for the whole step (plan GF-C row GC-26). A dash cut short
    -- (a Blink) ends its passage at once.
    local ran_out = enabled and not active and (state.passage_left or 0) > 0
        and state.passage_left <= (tonumber(dt) or 0) + 1e-6
    require("mvtk.player.intangibility").set(active or ran_out)
    state.passage_left = active and left or 0
    local invulnerable = active and config.invulnerable == true
    local Stats = require "mvtk.player.player_stats"
    if invulnerable then
        Stats.set_source("ability:intangible_dash", { invulnerable = true }, { lease = true })
    elseif state.invulnerable then
        Stats.clear_source("ability:intangible_dash")
    end
    state.invulnerable = invulnerable
end

function M.reset(self, reason)
    require("mvtk.player.intangibility").set(false)
    require("mvtk.player.player_stats").clear_source("ability:intangible_dash")
    self._host.features.intangible_dash.invulnerable = false
    self._host.features.intangible_dash.passage_left = 0
end

return M
