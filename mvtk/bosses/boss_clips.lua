-- Plan a boss clip against an existing warning on the fight clock.
local Animations = require "mvtk.bosses.boss_animations"
local Defaults = require "developer.config.boss_defaults"
local M = {}

local function clip_windup(entry, key)
    local windup = type(entry) == "table" and entry[key or "windup"]
    if type(windup) == "number" and windup >= 0 and windup < math.huge then return windup end
end

function M.windup(boss, pattern)
    local key = pattern.animation
    if type(key) ~= "string" or key == "" then return nil, 0 end
    local name = Animations.resolve_or_key(boss, key)
    local clips = (boss.config or {}).clips
    clips = type(clips) == "table" and clips or {}
    return name, clip_windup(pattern, "clip_windup")
        or clip_windup(clips[name]) or clip_windup(clips[key]) or 0
end

function M.plan(warning, windup)
    if warning > 0 and windup > warning then
        return {hold = 0, rate = windup / warning}
    end
    return {hold = math.max(0, warning - windup), rate = 1}
end

function M.offset(plan, clip_time)
    return plan.hold + clip_time / plan.rate
end

function M.pose(boss, pattern)
    local key = pattern.warning_animation or (boss.config or {}).warning_animation or Defaults.warning_animation
    return Animations.resolve_or_key(boss, key)
end

function M.hold(boss, held)
    local url = boss.boss_data and boss.boss_data.anim_url
    if not url or (boss._clip_held == true) == held then return end
    boss._clip_held = held or nil
    require("mvtk.animation.api").hold(url, held)
end

return M
