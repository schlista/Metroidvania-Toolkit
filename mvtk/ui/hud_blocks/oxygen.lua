-- Breath meter: a percentage label over a bar. swim_state.lua posts the whole
-- percentage and whether the water's oxygen rules apply; this GUI-owned block
-- decides when to show it and how low breath looks.
local LABEL_HEIGHT = 22
local M = {
    id = "oxygen", layout_key = "oxygen", root = "oxygen_root", field = "hud_oxygen",
    text_role = "hud", nodes = { static = 3, runtime_max = 0 }, size = { w = 200, h = 30 },
    default_entry = {
        enabled = true, visible = true, anchor = "top_left", offset = { x = 12, y = -156 },
        bar_size = { w = 200, h = 8 }, show_when_full = false,
        low_share = 0.3, low_color = { r = 1, g = 0.3, b = 0.25, a = 1 }, low_track_alpha = 0.35,
        low_pulse_seconds = 0.6, low_pulse_alpha = 0.45,
    },
}

local function faded(color, opacity)
    return vmath.vector4(color.x, color.y, color.z, color.w * opacity)
end

-- A low bar is all low colour: the fill at full strength and the empty track
-- at low_track_alpha, so a nearly empty bar still reads as a warning. The
-- pulse fades both together.
local function paint(state, low, opacity)
    gui.set_color(state.fill, low and faded(state.low_color, opacity) or state.fill_color)
    gui.set_color(state.track, low and state.low_track and faded(state.low_track, opacity) or state.track_color)
end

function M.init(state, get_node)
    local entry = state.layout or M.default_entry
    local bar = entry.bar_size
    state.entry = entry
    state.label = get_node(M.root)
    state.fill = get_node("oxygen_fill")
    state.track = get_node("oxygen_background")
    -- The authored label scale also scales its children. Bar sizes are design
    -- pixels before HUD scaling, so convert them to the label's local space.
    local scale = gui.get_scale(state.label)
    state.fill_size = vmath.vector3(bar.w / scale.x, bar.h / scale.y, gui.get_size(state.fill).z)
    gui.set_size(state.track, state.fill_size)
    gui.set_size(state.fill, state.fill_size)
    state.label_color = gui.get_color(state.label)
    state.fill_color = gui.get_color(state.fill)
    state.track_color = gui.get_color(state.track)
    local color = entry.low_color
    state.low_color = vmath.vector4(color.r, color.g, color.b, color.a)
    -- Zero keeps the scene's own track colour under a low bar.
    state.low_track = entry.low_track_alpha > 0 and faded(state.low_color, entry.low_track_alpha) or nil
    state.phase = 0
    state.visible = false
end

function M.on_data(state, data)
    local entry = state.entry
    local percent = data.percent
    if type(percent) ~= "number" or percent ~= percent then percent = 0 end
    percent = math.floor(math.max(0, math.min(100, percent)) + 0.5)
    local share = percent / 100
    state.visible = data.active == true and (percent < 100 or entry.show_when_full)
    local low = percent < 100 and share <= entry.low_share
    state.pulsing = low and state.visible and entry.enabled ~= false and entry.visible ~= false
        and entry.low_pulse_seconds > 0
    if not state.pulsing then state.phase = 0 end

    local size = state.fill_size
    gui.set_size(state.fill, vmath.vector3(size.x * share, size.y, size.z))
    gui.set_color(state.label, low and state.low_color or state.label_color)
    -- A running pulse repaints the bar on its next update.
    if state.phase == 0 then paint(state, low, 1) end
    state.set_text(state.label, { key = "underwater.oxygen", params = { percent = percent } })
end

function M.measure(state)
    local bar = (state.entry or M.default_entry).bar_size
    return { w = bar.w, h = LABEL_HEIGHT + bar.h }
end

function M.update(state, dt, frozen)
    if not state.pulsing or frozen then return end
    local entry = state.entry
    state.phase = (state.phase + dt) % entry.low_pulse_seconds
    local phase = state.phase / entry.low_pulse_seconds
    local dip = 1 - math.abs(2 * phase - 1)
    paint(state, true, 1 - dip * (1 - entry.low_pulse_alpha))
end

return M
