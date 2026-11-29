-- Tween borrowed grading input and return a borrowed frame in shader slot order.
local M = {}
local frame = { count = 0, base = 0, channels = {} }
local tweens = {}
local snap_serial

for i = 1, 6 do
    frame.channels[i] = { x = 0, y = 0, z = 0, w = 0 }
    tweens[i] = {}
end

function M.step(input, dt)
    if not input then
        snap_serial = nil
        return nil
    end

    local snap = snap_serial ~= input.snap
    snap_serial = input.snap
    local duration = input.transition
    frame.count, frame.base = #input.channels, input.base
    for i = 1, 6 do
        local channel, slot, tween = input.channels[i], frame.channels[i], tweens[i]
        if channel then
            local target = channel.target
            if snap or duration == 0 then
                slot.w = target
                tween.target = target
            else
                if tween.target ~= target then
                    tween.start, tween.target, tween.elapsed = slot.w, target, 0
                end
                if slot.w ~= target then
                    tween.elapsed = tween.elapsed + dt
                    local t = math.min(1, tween.elapsed / duration)
                    slot.w = t == 1 and target or tween.start + (target - tween.start) * t * t * (3 - 2 * t)
                end
            end
            slot.x, slot.y, slot.z = channel.hue_turns, channel.half_band_turns, channel.softness_turns
        else
            slot.x, slot.y, slot.z, slot.w = 0, 0, 0, 0
            tween.target = nil
        end
    end
    return frame
end

return M
