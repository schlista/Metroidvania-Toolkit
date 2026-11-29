-- Pure capability data shared by the room bake and the content checks.
local M = {}

M.TYPES = {
    sign = {script = "script"},
    lever = {script = "script"},
    collectible = {script = "collectible"},
    ability = {script = "collectible"},
    lore_item = {script = "script"},
    chest = {script = "chest"},
    color_orb = {script = "script"},
    enemy = {script = "enemy"},
    npc = {script = "npc"},
    pressure_plate = {script = "script"},
    strike_switch = {script = "script"},
    timed_door = {script = "script"},
}

-- Copy aliases for supported types from developer/tools/tiled/object_ownership.tsv.
local ALIASES = {journal_entry = "lore_item", note = "lore_item"}

function M.resolve(kind)
    local canonical = ALIASES[kind] or kind
    return M.TYPES[canonical] and canonical or nil
end

function M.supports(kind)
    return M.resolve(kind) ~= nil
end

function M.script_of(kind)
    local entry = M.TYPES[M.resolve(kind)]
    return entry and entry.script
end

return M
