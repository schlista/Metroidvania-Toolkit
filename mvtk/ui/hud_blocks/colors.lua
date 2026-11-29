-- One untextured box per level, ordered by channel slot, on a shared backing.
local MAX_CHANNELS, MAX_LEVELS, COLUMNS = 6, 8, 3
local DEFAULT = require("developer.config.hud_layout").colors

local function bounds(layout, padding, count)
    if count == 0 then return {w = 0, h = 0} end
    local columns, rows = math.min(count, COLUMNS), math.ceil(count / COLUMNS)
    local size, gap = layout.meter_size, layout.meter_gap
    return {w = columns * size.w + (columns - 1) * gap.x + 2 * padding.x,
        h = rows * size.h + (rows - 1) * gap.y + 2 * padding.y}
end

local M = {id = "colors", layout_key = "colors", root = "colors_root", field = "hud_colors",
    size = DEFAULT and bounds(DEFAULT, DEFAULT.plate_padding, MAX_CHANNELS) or {w = 0, h = 0},
    nodes = {static = 2, runtime_max = MAX_CHANNELS * MAX_LEVELS},
    text_role = "hud", pack_when_shown = true,
    default_entry = DEFAULT or {enabled = false, plate_enabled = false}}

function M.init(state, get_node, hud_layout)
    state.root = get_node(M.root)
    state.template = get_node("colors_segment")
    local cfg = state.layout
    local plate = cfg.plate_enabled ~= false
    state.padding = plate and cfg.plate_padding or {x = 0, y = 0}
    -- Segments do not inherit alpha. The root still anchors them with the plate off.
    local color = cfg.plate_color or hud_layout.message_plate
    if type(color) == "table" then
        gui.set_color(state.root, vmath.vector4(color.r, color.g, color.b, plate and (color.a or 1) or 0))
    elseif not plate then
        gui.set_color(state.root, vmath.vector4(0, 0, 0, 0))
    end
    state.meters, state.bounds, state.visible = {}, bounds(cfg, state.padding, 0), false
end

local function update_meter(state, meter, index, row)
    local cfg = state.layout
    local size, gap = cfg.meter_size, cfg.meter_gap
    local column, line = (index - 1) % COLUMNS, math.floor((index - 1) / COLUMNS)
    local x = state.padding.x + column * (size.w + gap.x)
    local y = -state.padding.y - line * (size.h + gap.y)
    local levels = math.min(row.max, MAX_LEVELS)
    -- Retain room for each level even when a creator makes the meter very narrow.
    local spacing = math.min(cfg.segment_gap, size.w / (2 * levels))
    local width = (size.w - (levels - 1) * spacing) / levels
    local cell_size = vmath.vector3(width, size.h, 0)
    local swatch = row.swatch
    local filled = vmath.vector4(swatch.r, swatch.g, swatch.b, 1)
    local empty = vmath.vector4(swatch.r, swatch.g, swatch.b, cfg.track_alpha)
    for level = 1, levels do
        local node = meter[level]
        if not node then
            node = gui.clone(state.template)
            gui.set_parent(node, state.root, false)
            meter[level] = node
        end
        gui.set_position(node, vmath.vector3(x + (level - 1) * (width + spacing), y, 0))
        gui.set_size(node, cell_size)
        gui.set_color(node, level <= row.level and filled or empty)
        gui.set_enabled(node, true)
    end
    for level = levels + 1, #meter do gui.set_enabled(meter[level], false) end
end

function M.on_data(state, data)
    local rows = data.rows or {}
    local count = math.min(#rows, MAX_CHANNELS)
    if state.layout.enabled == false or state.layout.visible == false then count = 0 end
    state.visible = count > 0
    state.bounds = bounds(state.layout, state.padding, count)
    gui.set_size(state.root, vmath.vector3(state.bounds.w, state.bounds.h, 0))
    for i = 1, count do
        local meter = state.meters[i] or {}
        state.meters[i] = meter
        update_meter(state, meter, i, rows[i])
    end
    for i = count + 1, #state.meters do
        for _, node in ipairs(state.meters[i]) do gui.set_enabled(node, false) end
    end
end

function M.measure(state) return state.bounds end
function M.update() end
return M
