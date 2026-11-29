local CombatFeedback = require "mvtk.combat.combat_feedback"
local Util = require "mvtk.core.util"

local M = {}
-- A retiring id stays marked until the hurtbox's final callback. Physics
-- contacts already queued for the player must still skip penetration correction.
local owners = {}

function M.owner(id)
    return owners[id]
end

function M.is_hurtbox(id)
    return owners[id] ~= nil
end

local function resolve_bone(boss, name)
    local ok, id = pcall(function()
        return spine.get_go(boss.boss_data.sprite_url, hash(name))
    end)
    if ok and id then return id end
    print(("[BOSS] %s: hurtbox bone '%s' unavailable. Check the bone name and enable Create Go Bones on the Spine model. Following the boss origin.")
        :format(tostring(boss.config.name or boss.id), name))
end

local function move(id, position)
    -- This is a root-level kinematic object. Contacts signal a touch only.
    go.set_position(position, id)
end

local function position(boss)
    local root = go.get_position()
    local bone = boss._hurtbox_bone
    if bone then
        -- Both world transforms come from the same previous frame. Keep
        -- this update's actor travel even while the Spine pose is sampled.
        root = root + (go.get_world_position(bone) - go.get_world_position())
    end
    local box = boss.config.hurtbox
    return vmath.vector3(root.x + (box.offset_x or 0) * boss.facing,
        root.y + (box.offset_y or 0), root.z)
end

function M.create(boss, uses_spine)
    local box = boss.config.hurtbox
    if type(box) ~= "table" or not (type(box.width) == "number" and box.width > 0
        and type(box.height) == "number" and box.height > 0) then return end

    if uses_spine and box.bone then boss._hurtbox_bone = resolve_bone(boss, box.bone) end
    -- This hurtbox is part of the factory-made boss actor. The placed Tiled
    -- Boss stays a baked gameobject in the room collection.
    local id = factory.create("#hurtbox_factory", position(boss), nil, nil, 1)
    if not id then return end
    local ok, detail = pcall(physics.set_shape, msg.url(nil, id, "collision"), "body", {
        type = physics.SHAPE_TYPE_BOX,
        dimensions = vmath.vector3(box.width, box.height, 20),
    })
    if not ok then
        go.delete(id)
        print(("[BOSS] %s: could not size the hurtbox: %s"):format(tostring(boss.config.name or boss.id), detail))
        return
    end
    owners[id] = msg.url()
    boss.boss_data.hurtbox_id = id
    CombatFeedback.set_target_owner(id, true)
    -- Ground probes and arena confinement still use the actor's movement box.
    Util.post_component_enabled("#collision", false)
end

function M.follow(boss)
    move(boss.boss_data.hurtbox_id, position(boss))
end

function M.retire(record)
    local id = record.hurtbox_id
    if not id then return end
    record.hurtbox_id = nil
    if owners[id] == nil then return end
    owners[id] = false
    go.delete(id)
end

function M.disable(record)
    local id = record.hurtbox_id
    if not id then return end
    if owners[id] then msg.post(msg.url(nil, id, "collision"), "disable") end
    M.retire(record)
end

function M.clear(id)
    owners[id] = nil
    CombatFeedback.set_target_owner(id, false)
end

return M
