-- Runtime hold state belongs to the streamed instance, never the save.
local Util = require "mvtk.core.util"
local M = {}

M.MSG = hash("presence_hold")

-- Key by socket and path, dropping the fragment. Use stable hexadecimal
-- engine hashes even when the target path is released before companion final.
local held_instances = {}
local held_placements = {}
local revision = 0

local function key_part(value)
    return type(value) == "userdata" and Util.hash_key_hex(value) or tostring(value)
end

local function key(url)
    local instance = msg.url(url)
    return key_part(instance.socket) .. "|" .. key_part(instance.path)
end

function M.set(url, held, room_id, instance_id)
    local instance = key(url)
    held_instances[instance] = held and true or nil
    if room_id and instance_id then
        local placement = room_id .. "/" .. instance_id
        local previous = held_placements[placement]
        if previous and previous.instance ~= instance then
            if not go.exists(previous.url) then
                held_instances[previous.instance] = nil
            elseif not held then
                -- Finalizing an earlier instance cannot clear its replacement.
                return
            end
        elseif previous and held then
            return
        end
        if previous or held then
            held_placements[placement] = held and {instance = instance, url = msg.url(url)} or nil
            revision = revision + 1
        end
    end
end

function M.is_held(url)
    return next(held_instances) ~= nil and held_instances[key(url)] ~= nil
end

-- Owned runtime helpers are deleted at frame end. Guard queued gameplay in
-- the meantime, even if their initial owner-override message is still queued.
function M.retire(url)
    held_instances[key(url)] = "retiring"
end

function M.finish_retirement(url)
    if next(held_instances) == nil then return end
    local instance = key(url)
    if held_instances[instance] == "retiring" then held_instances[instance] = nil end
end

-- Collision callbacks report the other object's path hash in this socket.
function M.is_path_held(path)
    return next(held_instances) ~= nil and M.is_held(msg.url(nil, path, nil))
end

-- Map markers address authored placements, even when the room is unloaded.
function M.placement_held(room_id, instance_id)
    if room_id == nil or instance_id == nil then return false end
    return held_placements[room_id .. "/" .. instance_id] ~= nil
end

function M.revision()
    return revision
end

function M.forget(url, room_id, instance_id)
    M.set(url, false, room_id, instance_id)
end

function M.apply(self, held, parts)
    if (self._presence_held == true) == held then return false end
    self._presence_held = held
    for _, part in ipairs(parts) do
        Util.set_component_enabled(part.url, not held, part.probe)
    end
    return true
end

local function change(self, held, parts, hooks)
    if M.apply(self, held, parts) and hooks then
        local callback = held and hooks.hold or (not held and hooks.release)
        if callback then callback(self) end
    end
end

function M.adopt(self, parts, hooks)
    if M.is_held(".") then change(self, true, parts, hooks) end
end

local allowed = {
    [hash("enable")] = true,
    [hash("disable")] = true,
    [hash("apply_tiled_props")] = true,
    [hash("apply_tiled_overrides")] = true,
}

function M.on_message(self, id, message, parts, hooks)
    if id == M.MSG then
        change(self, message.held == true, parts, hooks)
        return true
    end
    -- The companion sets the registry before posting, so already-queued
    -- gameplay messages cannot slip through ahead of the hold message.
    return not allowed[id] and (self._presence_held or M.is_held(".")) or false
end

return M
