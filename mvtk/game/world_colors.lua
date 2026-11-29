-- Per-slot colour levels own their flag mirrors. Bootstrap attaches the save
-- provider separately so the module can load without engine globals.
local GameEvents = require "mvtk.core.game_events"
local RuntimeSettings = require "developer.config.runtime_settings"
local Baseline = require "developer.config.world_colors"

local M = {}
local config, config_revision, ordered
local levels, revision, snap = {}, 0, 0
local grade = {channels = {}}

function M.settings()
    local current = RuntimeSettings.revision()
    if config_revision ~= current then
        config = RuntimeSettings.section("world_colors", Baseline)
        config_revision = current
        ordered = {}
        for id, channel in pairs(config.channels) do
            ordered[#ordered + 1] = {
                id = id, slot = channel.slot, name = channel.name,
                hue = channel.hue, band = channel.band, softness = channel.softness,
                levels = channel.levels, swatch = channel.swatch,
            }
        end
        table.sort(ordered, function(a, b) return a.slot < b.slot end)
    end
    return config
end

function M.enabled() return M.settings().enabled == true end
function M.channels()
    M.settings()
    return ordered -- Borrowed config data, in slot order.
end
function M.max_level(id)
    local channel = M.settings().channels[id]
    return channel and #channel.levels or 0
end
function M.revision() return revision end
function M.snap_serial() return snap end

local function whole(value)
    if type(value) ~= "number" or value ~= value or value == math.huge or value <= 0 then return 0 end
    return math.floor(value)
end

local function normalized(saved)
    local out = {}
    for _, channel in ipairs(M.channels()) do
        local level = math.min(#channel.levels, whole(saved[channel.id]))
        if level > 0 then out[channel.id] = level end
    end
    return out
end

function M.level(id) return math.min(levels[id] or 0, M.max_level(id)) end
function M.levels() return normalized(levels) end

local function publish_hud()
    if not M.enabled() then return end
    local rows = {}
    for i, channel in ipairs(M.channels()) do
        rows[i] = {slot = channel.slot, level = M.level(channel.id), max = #channel.levels, swatch = channel.swatch}
    end
    require("mvtk.ui.hud_bus").post("colors", {rows = rows})
end

local function publish_milestone(event)
    local channel = M.settings().channels[event.channel]
    local sound = channel.sound
    if not sound or not sound:match("%S") then sound = "color_restored" end
    local key = "notice.color_strengthened"
    if event.level == event.max then key = "notice.color_complete"
    elseif event.level == 1 then key = "notice.color_restored" end
    if require("mvtk.core.localization").ui(key, "") == "" then return end
    local notice_key = "color_" .. event.channel .. "_" .. event.level
    -- The queue caps keys at 64 bytes. Keep long ids distinct by slot and level.
    if #notice_key > 64 then notice_key = "color_slot_" .. channel.slot .. "_" .. event.level end
    require("mvtk.ui.notices").post({
        kind = "color", key = notice_key,
        title = {key = key, omit_if_missing = true,
            params = {name = {text = channel.name}, level = event.level, max = event.max}},
        sound = sound, sound_on_toast = true,
    })
end

local function publish_gain(event)
    publish_hud()
    publish_milestone(event)
end

function M.on_session_start()
    require("mvtk.ui.screens.journal_records").add_section({
        id = "colors", order = 57,
        visible = function()
            if not M.enabled() or next(M.levels()) == nil then return false end
            local text = require "mvtk.core.localization"
            return text.ui("journal.colors", "") ~= "" and text.ui("journal.color_level", "") ~= ""
        end,
        header = function() return {key = "journal.colors", omit_if_missing = true} end,
        lines = function()
            local lines = {}
            for i, channel in ipairs(M.channels()) do
                lines[i] = {label = {text = channel.name}, value = {key = "journal.color_level", omit_if_missing = true,
                    params = {level = M.level(channel.id), max = #channel.levels}}}
            end
            return lines
        end,
    })
    publish_hud()
end

local function mirror_flag(Flags, key, value)
    if value ~= nil then Flags.set(key, value) else Flags.clear(key) end
end

local function mirror_key(id, level)
    local prefix = "color_" .. id
    return level == 0 and prefix or prefix .. "_" .. level
end

function M.capture_mirrors(id)
    local Flags = require "mvtk.core.flags"
    local mirrors = {}
    for n = 0, M.max_level(id) do
        local key = mirror_key(id, n)
        mirrors[key] = Flags.get(key)
    end
    return mirrors
end

local function mirror_channel(Flags, id, level, maximum, mirrors)
    for n = 0, maximum do
        local key = mirror_key(id, n)
        local value
        if mirrors then value = mirrors[key]
        elseif level > 0 and n <= level then value = true end
        mirror_flag(Flags, key, value)
    end
end

local function store_level(Flags, id, level, maximum, mirrors)
    local previous = levels[id] or 0
    levels[id] = level > 0 and level or nil
    if previous ~= level then revision = revision + 1 end
    mirror_channel(Flags, id, level, maximum, mirrors)
end

function M.raise(id, n, opts)
    if not M.enabled() then return false end
    local maximum = M.max_level(id)
    if maximum == 0 then return false end

    local previous = M.level(id)
    if n == nil then n = 1 end
    if n ~= whole(n) or n == 0 then return previous, previous end
    local level = math.min(maximum, previous + n)
    if level == previous then return level, previous end

    local Flags = require "mvtk.core.flags"
    local source = opts and opts.source
    local mark = GameEvents.hold()
    store_level(Flags, id, level, maximum)
    GameEvents.emit("color_level_changed", {
        channel = id, level = level, previous = previous, max = maximum,
        source = type(source) == "string" and source or "script",
    }, opts and opts.silent and publish_hud or publish_gain)
    GameEvents.release(mark)
    return level, previous
end

-- Grant rollback may restore an earlier level. Flag writes must stay silent.
function M.set_level(id, level, mirrors)
    local maximum = M.max_level(id)
    if maximum == 0 then return false end
    local Flags = require "mvtk.core.flags"
    local token = GameEvents.mute()
    store_level(Flags, id, math.min(maximum, whole(level)), maximum, mirrors)
    GameEvents.unmute(token)
end

function M.grade_input()
    if not M.enabled() then return nil end
    local settings = M.settings()
    grade.base, grade.transition, grade.snap = settings.base_saturation, settings.transition_time, snap
    local channels = M.channels()
    for i, channel in ipairs(channels) do
        local input = grade.channels[i] or {}
        input.hue_turns = (channel.hue % 360) / 360
        input.half_band_turns = channel.band / 720
        input.softness_turns = channel.softness / 360
        input.target = channel.levels[math.min(#channel.levels, levels[channel.id] or 0)] or grade.base
        grade.channels[i] = input
    end
    for i = #grade.channels, #channels + 1, -1 do grade.channels[i] = nil end
    return grade
end

-- Restore can see old mirrors after a channel or its highest levels were
-- removed from the config. Limit cleanup to configured or saved channel ids.
local function restore(data, context)
    local saved = type(data) == "table" and data.levels
    saved = type(saved) == "table" and saved or {}
    levels = normalized(saved)
    revision, snap = revision + 1, snap + 1

    -- A project with colour restoration off may use these flag names for
    -- its own progress. An empty colour payload claims none of them.
    if context and (context.source == "load" or context.source == "reapply")
        and not next(saved) and not M.enabled() then
        publish_hud()
        return
    end

    local Flags = require "mvtk.core.flags"
    local configured = M.settings().channels
    for key in pairs(Flags.all()) do
        if type(key) == "string" then
            local id, n = key:match("^color_([a-z_]+)_([1-9]%d*)$")
            id = id or key:match("^color_([a-z_]+)$")
            local channel = configured[id]
            if (channel and n and tonumber(n) > #channel.levels)
                or (id and not channel and saved[id] ~= nil) then
                Flags.clear(key)
            end
        end
    end
    for _, channel in ipairs(M.channels()) do
        mirror_channel(Flags, channel.id, levels[channel.id] or 0, #channel.levels)
    end
    publish_hud()
end

function M.ensure_checkpoint_provider()
    local Checkpoint = require "mvtk.core.checkpoint"
    require "mvtk.core.flags" -- Ensure the flags provider is registered first.
    return Checkpoint.register_provider("world_colors", {
        version = 1, order = 225,
        capture = function() return {levels = M.levels()} end,
        apply = restore,
        defaults = function(context) restore(nil, context) end,
    })
end

return M
