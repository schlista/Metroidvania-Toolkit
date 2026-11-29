-- Entrance selection and persistence. Combat time starts after the entrance.
local Flags = require "mvtk.core.flags"
local Defaults = require "developer.config.boss_defaults"

local M = {}

function M.override(value)
    if type(value) ~= "string" then return nil end
    local trimmed = value:match("^%s*(.-)%s*$")
    if trimmed ~= "" and trimmed ~= "inherit" then return trimmed end
end

function M.select(record, actor_override, allow_legacy)
    local config = record.config
    if config.skip_intro then return nil end
    local clip = M.override(config.intro_animation) or M.override(actor_override)
    if not clip or clip == "none" then return nil end
    -- A legacy placed entrance played on every spawn, without holding combat.
    if config.intro_duration == nil and Defaults.intro_max_seconds == nil then
        if allow_legacy then return clip, nil, true end
        return nil
    end
    local identity = config.spawn_id
    if config.intro_replay ~= "always" and identity then
        local key = "boss_intro_seen_" .. identity
        if Flags.get(key) then return nil end
        return clip, key
    end
    return clip
end

function M.mark_seen(key)
    if not key then return end
    local checkpoint = require "mvtk.core.checkpoint"
    if not checkpoint.is_save_sandboxed() then
        -- Restarts reload the slot. Persist just this flag alongside the last
        -- saved flags, leaving all other unsaved progress subject to restart.
        local saved = {}
        for name, value in pairs(checkpoint.data.flags or {}) do saved[name] = value end
        saved[key] = true
        local ok, err = checkpoint.save_provider_updates({flags = saved})
        if not ok then print("[BOSS] Cannot save the intro flag: " .. tostring(err)) end
    end
    Flags.set(key, true)
end

-- Manager records own the group query. An actor outside a managed fight can
-- still be gated by its own intro.
function M.blocks(record)
    return record and (record.intro_active or record.opening_pending
        or (record.intro_blocks and record:intro_blocks())) or false
end

function M.waits_for_opening(record)
    return record.opening_pending or (record.intro_blocks and record:intro_blocks(true))
end

return M
