-- Fight-clock rules shared by the prefab body and the forwarded hurtbox.
local Defaults = require "developer.config.boss_defaults"
local Clock = require "mvtk.bosses.boss_clock"
local Detection = require "mvtk.enemies.detection"
local CrouchCover = require "mvtk.player.crouch_cover"

local M = {}

function M.settings(config)
    local overrides = config and config.contact or {}
    -- Before contact settings were authored, the hit interval also governed
    -- held overlap and contact stayed active through warnings and transitions.
    local settings = {
        during_warning = true,
        during_transition = true,
        repeat_while_touching = true,
        stay_rehit = Defaults.contact_damage_interval,
        touch_gap = 0,
    }
    for key, value in pairs(Defaults.contact or {}) do settings[key] = value end
    for key, value in pairs(overrides) do settings[key] = value end
    return settings
end

local function warning_allows(settings, pattern)
    local override = pattern.contact_during_warning
    if override ~= nil then return override end
    return settings.during_warning
end

function M.allowed(boss, settings)
    local record, sm = boss.boss_data, boss.state_machine
    local state = sm and sm:get_state()
    if state == "intro" or state == "defeated" or boss._defeat_started
        or boss._active_charge or (record and (record.defeated or record._burrowing)) then
        return false
    end
    -- An entrance, or an opening scene still playing, keeps the body safe.
    if record and require("mvtk.bosses.boss_intro").blocks(record) then return false end
    if state == "transitioning" and not settings.during_transition then return false end
    if state == "attacking" then
        local data = sm.state_data
        if data.pattern and not data.attack_started and not warning_allows(settings, data.pattern) then
            return false
        end
    end
    for _, attack in ipairs(boss._attacks or {}) do
        if attack._warning_active and not attack._cancelled and not warning_allows(settings, attack.pattern) then
            return false
        end
    end
    return true
end

local function touch_state(boss)
    if not boss._contact then boss._contact = {settings = M.settings(boss.config)} end
    return boss._contact
end

local function separated(touch, now, draw)
    -- A long draw with contact at both ends is still one touch.
    return touch.last_at and now > touch.last_at
        and (not draw or not touch.last_draw or draw > touch.last_draw + 1)
        and Clock.reached(now, touch.last_at + touch.settings.touch_gap)
end

-- A landing can release movement ownership on the draw that posts its hit.
-- Remember that hit for any contact delivered after the release on that draw.
function M.mark_moving_hit(boss)
    if not boss.boss_data then return end
    local now = boss.boss_data.fight_time or 0
    local draw = boss._attack_clock and boss._attack_clock.draw
    local touch = touch_state(boss)
    touch.moving_hit_at = now
    if touch.last_at and not separated(touch, now, draw) then
        -- Spend a fresh touch without pushing back a pending body rehit.
        touch.spent_at = touch.spent_at or now
    end
end

function M.on_contact(boss, message, sender)
    if (message.other_group or message.group) ~= hash("player") or boss._defeat_started then return end
    local record = boss.boss_data
    if record and record.defeated then return end
    local touch = touch_state(boss)
    local now = Clock.time(record)
    local draw = boss._attack_clock and boss._attack_clock.draw
    if separated(touch, now, draw) then touch.spent_at = nil end
    -- Track overlap even during warnings and owned moves so they cannot
    -- re-arm a touch that never ended.
    touch.last_at, touch.last_draw = now, draw
    if record and touch.moving_hit_at == (record.fight_time or 0) then
        touch.spent_at = touch.spent_at or now
        return
    end
    local settings = touch.settings
    if not M.allowed(boss, settings) then return end
    if touch.spent_at and not settings.repeat_while_touching then
        local delay = settings.stay_rehit
        if delay == 0 or now <= touch.spent_at or not Clock.reached(now, touch.spent_at + delay) then return end
    elseif touch.next_hit and not Clock.reached(now, touch.next_hit) then
        return
    end
    if CrouchCover.blocks_fixture(message.collision or sender or "#collision") then return end

    local config = boss.config
    touch.spent_at = now
    touch.next_hit = now + (config.contact_damage_interval or Defaults.contact_damage_interval)
    local damage = config.contact_damage or Defaults.contact_damage
    local amount = damage * ((record and record.damage_multiplier) or 1)
    local dir = boss.facing or 1
    local player = Detection.get_player_position()
    if player then
        local body = record and record.hurtbox_id and go.get_position(record.hurtbox_id) or go.get_position()
        dir = player.x < body.x and -1 or 1
    end
    msg.post(message.other_id, hash("mvtk_apply_damage"), {
        amount = amount,
        source = boss.boss_id,
        boss_id = boss.boss_id,
        dir = dir,
        kx = (config.contact_knockback_x or Defaults.contact_knockback_x) * dir,
        ky = config.contact_knockback_y or Defaults.contact_knockback_y,
        stun_t = config.contact_stun_t or Defaults.default_hit_stun,
    })
end

return M
