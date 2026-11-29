-- Keep baked actors in their room collection while their defeat rule holds.
local M = {}

local function disable(self)
    local Util = require "mvtk.core.util"
    Util.post_component_enabled("#sprite", false)
    Util.post_component_enabled("#co", false)
    if Util.actor_probe then Util.actor_probe(nil, go.get_id()) end
    self._dormant = true
end

function M.enter(self)
    disable(self)
    self.spawn_id = nil
    if not self._presence_held then
        require("mvtk.enemies.enemy_defeats").register_dormant(
            self.defeat_key, msg.url("."), self._room_id or self.room_id, self)
    end
end

function M.registry_held()
    return require("mvtk.world.presence_hold").is_held(".")
end

-- Both init orders must skip initial manager, group and ambush registration.
function M.starts_held(self)
    if M.registry_held() then return true end
    if require("mvtk.world.presence").present(self.appear_when, self.remove_when) then return false end
    -- The companion adopts this hold if the condition changes between inits.
    require("mvtk.world.presence_hold").set(".", true)
    return true
end

function M.track_death_hazard(self, id)
    local hazards = self._presence_hazards or {}
    for previous in pairs(hazards) do
        if not go.exists(previous) then hazards[previous] = nil end
    end
    hazards[id] = true
    self._presence_hazards = hazards
end

function M.hold(self)
    self._presence_held = true
    local defeats = require "mvtk.enemies.enemy_defeats"
    if self._dormant then defeats.unregister_dormant(self.defeat_key, msg.url(".")) end
    if not self._dormant and self.spawn_id then
        require("mvtk.enemies.enemy_manager").unregister_enemy_instance(self.spawn_id)
        if self.group_id then require("mvtk.enemies.group_coordination").leave_group(self.spawn_id) end
    end
    if self._ambush_url then
        require("mvtk.world.trigger_bus").unregister(self._ambush_trigger_id, self._ambush_url)
        self._ambush_url = nil
    end
    if self._champion and self._champion.state == "engaged" then
        self._champion:release(self, "held")
    end
    if self._summon_owner and self._summon then
        require("mvtk.enemies.enemy_spawn_service").despawn_owner(self._summon_owner, "held")
    end
    if self._presence_split_owner then
        require("mvtk.enemies.enemy_spawn_service").despawn_owner(self._presence_split_owner, "held")
        self._presence_split_owner = nil
    end
    for id in pairs(self._presence_hazards or {}) do
        if go.exists(id) then go.delete(id) end
    end
    self._presence_hazards = nil
    local shots = require("mvtk.core.spawn_budget").retire_projectiles(msg.url("."))
    if #shots > 0 then go.delete(shots) end
    if self._guard_open_timer then timer.cancel(self._guard_open_timer) end
    self._guard_open_timer = nil
    self._armor_remaining, self._guard_hits, self._guard_open_t = nil, 0, 0
    require("mvtk.player.timers").discard_window(self, "_guard_open_t")
    self.spawn_id = nil
    require("mvtk.combat.status_effects").clear(go.get_id())
    disable(self)
end

function M.release(self)
    if not self._presence_held then return false end
    self._presence_held = nil
    if require("mvtk.enemies.enemy_defeats").is_suppressed(self) then
        -- Rest or re-entry can revive a normally defeated actor once present.
        M.enter(self)
        return false
    end
    -- A room-reload death deletes the baked instance at the end of this frame.
    return not (self._died and not self._dormant_after_death)
end

return M
