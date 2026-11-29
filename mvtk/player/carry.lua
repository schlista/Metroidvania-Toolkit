-- PlayerHost owns the carry relationship; only PlayerStats owns its slowdown.
local Timers = require "mvtk.player.timers"
local M = {}

local function state(self) return self._host.features.carry end
local function settings() return require("mvtk.core.util").require_config("developer.config.carry_settings") end
-- hold_above_ratio counts from the root to the top of the body: the collider's
-- half height, or a bone-physics hero's head bone (collider_bounds).
local function hold_y(self, pos, half_h)
    local Bounds = require "mvtk.player.collider_bounds"
    local top = Bounds.bone_feet(self._bone_physics) and Bounds.top(self)
        or (self.collider_half_height or self._cfg.collider_half_height)
    return pos.y + top * settings().hold_above_ratio + half_h
end
local function blocked(self)
    return self._is_dead or self._in_water or self._in_climb or self._ledge_hanging
        or self._ledge_kinematic or self._grapple_active or (self._stun_t or 0) > 0
end
local function suppress(self, input)
    self._light_buffer_count, self._heavy_buffer_count, self._ranged_buffer_count = 0, 0, 0
    self._light_hold_t = 0
    if input then
        for _, key in ipairs({"light_down", "light_held", "light_up", "heavy_down", "heavy_held", "heavy_up",
            "ranged_down", "ranged_held", "ranged_up", "parry_down", "interact_down"}) do input[key] = false end
    end
end

-- What Interact does while he carries something, and the prompt that names it (station 26 of the ability gym,
-- 2026-11-25): put it into a place in reach that takes it (an empty Socket registers as a carry target with the
-- interaction manager), or set it down. The prompt (player_interaction.lua) and Interact (pre_physics) both ask
-- this, so they always agree, and nothing else is offered until his hands are free. Before, the prompt offered
-- the nearest Sign's "Read" while Interact set the crate down. The labels are kept tables: the prompt is sent to
-- the HUD only when its label changes, by identity.
local PUT_IN, SET_DOWN = {key = "interaction.put_in"}, {key = "interaction.set_down"}
function M.action(self)
    local s = state(self)
    local mgr = require "mvtk.game.interaction_manager"
    local place = s.object and mgr.peek(go.get_world_position(), {carrying = {kind = s.kind, carry_id = s.carry_id}})
    if place and place.url then
        return {mode = "socket", url = place.url, label = place.label or PUT_IN}
    end
    return {mode = "drop", url = s.object, label = SET_DOWN}
end

function M.release(self, mode, input, place)
    local s = state(self)
    local object = s.object
    if object and go.exists(object) then
        local vx, vy = 0, 0
        if mode == "throw" then
            local cfg = settings()
            vx, vy = require("mvtk.world.carry_motion").vector(s.throw_speed,
                (input and (input.move_y or 0) > 0) and cfg.up_throw_angle or cfg.throw_angle, self.facing or 1)
        end
        -- Send final world placement with release: never depend on cross-object update order.
        local pos = self.pos
        local facing = (self.facing or 1) < 0 and -1 or 1
        local x = pos.x
        local y = hold_y(self, pos, s.half_h)
        local socket
        if mode == "socket" then
            -- Into the place he chose: the object offers itself to it there (carryable.script).
            local ok, at = pcall(go.get_world_position, place and place.url)
            if ok and at then
                socket, x, y = place.url, at.x, at.y
            else
                mode = "drop"
            end
        end
        if mode == "drop" then
            x = x + facing * ((self.collider_half_width or self._cfg.collider_half_width) + s.half_w)
            y = pos.y
        end
        msg.post(object, "carry_release", {mode=mode, vx=vx, vy=vy, x=x, y=y, socket=socket,
            damage=require("mvtk.player.player_stats").outgoing_damage(s.impact_damage),
            bomb_damage=require("mvtk.player.player_stats").outgoing_damage(s.bomb_damage), owner=msg.url()})
    end
    for key in pairs(s) do s[key] = nil end
    self._carry_active, self._carry_blocks_jump = false, false
    require("mvtk.player.player_stats").clear_source("carry")
end

function M.begin(self, request)
    if request.ended then
        if state(self).object == request.object then M.release(self, "lost") end
        return false
    end
    if require("mvtk.core.pause").get() or self._carry_active or blocked(self) or self._block_grab
        or self._room_arrival or not request.object or not go.exists(request.object) then return false end
    local s, cfg = state(self), settings()
    local kind = cfg.kinds[request.kind]
    if not kind or request.room_id ~= require("mvtk.map.streaming.room_manager").get_current_room() then return false end
    -- An attack already playing must not spawn a late hit while carrying.
    require("mvtk.combat.attack_executor").cancel(self)
    require("mvtk.player.player_combat").clear_all_movement_contact_hitboxes(self)
    require("mvtk.player.player_state").end_dash_slide(self)
    require("mvtk.player.player_state").cancel_ground_pound(self)
    self._backdash_t = 0
    self._teleport_request = nil
    s.object, s.room_id = request.object, request.room_id
    s.kind, s.carry_id = request.kind, request.carry_id
    s.half_w, s.half_h = request.half_w, request.half_h
    s.throw_speed = request.throw_speed
    s.impact_damage, s.bomb_damage = kind.impact_damage or 0, kind.damage or 0
    self._carry_active, self._carry_blocks_jump = true, request.blocks_jump == true
    if self._carry_blocks_jump then Timers.clear_window(self, "_jump_buffer_t") end
    suppress(self)
    require("mvtk.player.player_stats").set_source("carry",
        {speed_mult=math.max(0.25, math.min(1, request.move_speed_mult))}, {layer="temporary"})
    msg.post(s.object, "carry_accept", {owner=msg.url(),
        bomb_damage=require("mvtk.player.player_stats").outgoing_damage(s.bomb_damage)})
    return true
end

function M.pre_physics(self, dt, input)
    if require("mvtk.core.pause").get() or not self._carry_active then return end
    local s = state(self)
    local mode
    if not go.exists(s.object) then mode = "lost"
    elseif s.room_id ~= require("mvtk.map.streaming.room_manager").get_current_room() then mode = "lost"
    elseif blocked(self) then mode = "drop"
    elseif input.light_down then mode = "throw" end
    local place
    if not mode and input.interact_down then
        place = M.action(self)
        mode = place.mode
    end
    if mode then M.release(self, mode, input, place) end
    suppress(self, input)
end

function M.post_physics(self)
    if require("mvtk.core.pause").get() or not self._carry_active then return end
    local s = state(self)
    if not go.exists(s.object) then M.release(self, "lost"); return end
    if s.room_id ~= require("mvtk.map.streaming.room_manager").get_current_room() then M.release(self, "lost"); return end
    if blocked(self) then M.release(self, "drop"); return end
    msg.post(s.object, "carry_follow", {x=self.pos.x,
        y=hold_y(self, self.pos, s.half_h),
        facing=self.facing or 1})
end

-- Standing and walking with a held object loop whatever the clips are called.
function M.anim_state(self)
    if not self._carry_active then return end
    local name = settings().animations[math.abs(self.vx or 0) > 1 and "move" or "idle"]
    if name and name ~= "" then return name, true end
end

return M
