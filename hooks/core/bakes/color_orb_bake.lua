local Kit = require "hooks.core.bake_kit"
local M = {TYPES = {"color_orb"}}

function M.key(room, object_id, orb_id)
    local key = Kit.opt(orb_id)
    return key == "" and (room .. "_" .. object_id) or tostring(key)
end

function M.bake(C, room, obj, obj_type, obj_id, defold_y)
    local key = M.key(room.id, obj.id, C.get_prop_value(obj, "orb_id"))
    local sound = Kit.text(C, obj, "sound_collect", "collectible_sparkle")
    sound.value = Kit.opt(sound.value)
    local prototype = C.visual_helpers.resolve_visual_proto(room.id, obj, obj_type,
        "/developer/game/prefabs/color_orb.go")
    local scale
    if (tonumber(obj.width) or 0) > 0 and (tonumber(obj.height) or 0) > 0 then
        local _, _, sx, sy = Kit.rect(C, room, obj, defold_y, 16, 16, 32, 32)
        -- The longer side sets the diameter, as with rectangle lights.
        scale = math.max(sx, sy)
    end
    -- The art pass centers the rectangle and fits linked artwork separately.
    C.add_prefab_instance(room.rows, obj_id, prototype, obj.x, defold_y, scale, scale, "script", {
        Kit.text(C, obj, "channel", "red"),
        Kit.number(C, obj, "levels", 1),
        C.text_prop("orb_key", key, ""),
        C.text_prop("room_id", room.id, ""),
        Kit.bool(C, obj, "true_color", true),
        Kit.text(C, obj, "reveal_when", ""),
        sound,
    })
    room.has_color_orb = true
    return true
end

return M
