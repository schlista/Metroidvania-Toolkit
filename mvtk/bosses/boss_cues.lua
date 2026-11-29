-- Pending sound cues belong to one boss and run on its fight, entrance or defeat clock.
local Clips = require "mvtk.bosses.boss_clips"
local Clock = require "mvtk.bosses.boss_clock"
local M = {}

function M.play_sound(id, gain)
    require("mvtk.audio.audio").sfx(id, {gain = gain, cooldown = 0})
end

function M.schedule(boss, tag, clock, list, origin, map)
    if not list or #list == 0 then return end
    boss._sound_cues = boss._sound_cues or {}
    local queue = boss._sound_cues[clock] or {}
    boss._sound_cues[clock] = queue
    for _, cue in ipairs(list) do
        local at = origin + (map and map(cue.at) or cue.at)
        local index = #queue + 1
        while index > 1 and queue[index - 1].at > at do index = index - 1 end
        table.insert(queue, index, {at = at, tag = tag, sound = cue.sound, gain = cue.gain})
    end
end

function M.advance(boss, clock, now)
    local queue = boss._sound_cues and boss._sound_cues[clock]
    while queue and queue[1] and queue[1].at <= now do
        local cue = table.remove(queue, 1)
        M.play_sound(cue.sound, cue.gain)
    end
    if queue and #queue == 0 then boss._sound_cues[clock] = nil end
end

-- A message dispatched after the boss's update can start a clip on the
-- current draw. Let its opening beat use the fight time already reached.
function M.flush_fight(boss)
    if boss._in_boss_update or not (boss._sound_cues and boss._sound_cues.fight)
        or require("mvtk.core.pause").get() then return end
    M.advance(boss, "fight", boss.boss_data and boss.boss_data.fight_time or 0)
end

function M.cancel(boss, tag)
    if not boss._sound_cues then return end
    for _, queue in pairs(boss._sound_cues) do
        for index = #queue, 1, -1 do
            if queue[index].tag == tag then table.remove(queue, index) end
        end
    end
end

function M.clear(boss)
    boss._sound_cues, boss._defeat_cue_time, boss._cue_cleanup = nil, nil, nil
end

function M.attack(boss, pattern, name, plan, origin)
    local list = pattern.cues
    if list == nil and name then
        local clips = (boss.config or {}).clips or {}
        list = (clips[name] or {}).cues or (clips[pattern.animation] or {}).cues
    end
    if list and #list > 0 then
        M.schedule(boss, "attack", "fight", list, origin, function(at) return Clips.offset(plan, at) end)
    end
end

function M.event(boss, event, override)
    local list = override or ((boss.config or {}).cues or {})[event]
    local tag = event == "phase_change" and "transition" or event
    if event == "death" then
        M.clear(boss)
        M.schedule(boss, tag, "defeat", list, 0)
        if boss._sound_cues then
            boss._defeat_cue_time = 0
            if not require("mvtk.core.pause").get() then M.advance_defeat(boss, 0) end
        end
    elseif event == "intro" then
        -- The fight clock waits for the entrance, so its beats follow the entrance's own time.
        M.cancel(boss, tag)
        M.schedule(boss, tag, "intro", list, 0)
        M.advance(boss, "intro", 0)
    else
        M.cancel(boss, tag)
        M.schedule(boss, tag, "fight", list, Clock.time(boss.boss_data))
        M.flush_fight(boss)
    end
end

function M.advance_defeat(boss, dt)
    if not boss._defeat_cue_time then return end
    boss._defeat_cue_time = boss._defeat_cue_time + dt
    M.advance(boss, "defeat", boss._defeat_cue_time)
    if not boss._sound_cues.defeat then
        local cleanup = boss._cue_cleanup
        M.clear(boss)
        if cleanup then cleanup() end
    end
end

-- The ordinary actor cleanup can come due during a menu pause. Keep the
-- actor clock alive until its last authored death cue has played.
function M.after_defeat(boss, cleanup)
    if boss._defeat_cue_time then
        boss._cue_cleanup = cleanup
    else
        cleanup()
    end
end

return M
