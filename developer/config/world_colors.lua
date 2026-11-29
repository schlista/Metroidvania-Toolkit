-- Colour restoration lets the world start grey and regain colour in stages.
-- Each channel controls a band of hues, such as reds or greens. Levels are
-- saved separately in each save slot. Keep channel ids stable across updates.
-- On devices without the scene render target, the world keeps its original
-- colours. Sprites marked for true colour still draw in the world pass.
-- Game Settings > Progression > Colour restoration can override the
-- switches and numbers below. Edit the channel definitions in this file.
return {
    enabled = false, -- Turn on colour restoration for your game.
    base_saturation = 0, -- 0 starts fully grey. 1 keeps the original saturation.
    transition_time = 1.5, -- Seconds for a colour change. Use 0 for an instant change.
    -- Keep boss danger shapes in full colour while colour restoration is on.
    -- With Curvature at 0, they draw over characters and stay bright in dark rooms.
    -- Turn this off to give them the world's colour and draw order.
    danger_shapes_keep_color = true,

    -- You can define up to six channels. Use lowercase words separated by
    -- single underscores for ids, with no digits. The id orb is reserved.
    -- Pick a different slot from 1 to 6 for each channel to set its order.
    -- With N evenly spaced channels, widths of 360/N degrees cover the whole
    -- hue wheel. Soft edges extend beyond those bands and can overlap.
    channels = {
        red = {
            slot = 1, -- First in the channel order.
            name = "Red", -- Name shown to players.
            hue = 0, -- Centre of the band in degrees around the hue wheel.
            band = 120, -- Full width of the band in degrees.
            softness = 10, -- Extra degrees on each edge to fade into nearby hues. A large value lets this channel tint its neighbours.
            levels = {0.55, 0.8, 1}, -- Saturation at levels 1, 2 and 3. Below about 0.5 a colour looks faded, not restored.
            swatch = {r = 1, g = 0.25, b = 0.25}, -- Display colour, with each RGB value from 0 to 1.
            -- Optional milestone sound id from sound_bank.lua. Blank or absent uses color_restored.
            -- sound = "color_restored",
        },
        green = {
            slot = 2,
            name = "Green",
            hue = 120,
            band = 120,
            softness = 10,
            levels = {0.55, 0.8, 1},
            swatch = {r = 0.25, g = 0.85, b = 0.35},
        },
        blue = {
            slot = 3,
            name = "Blue",
            hue = 240,
            band = 120,
            softness = 10,
            levels = {0.55, 0.8, 1},
            swatch = {r = 0.35, g = 0.55, b = 1},
        },
    },
    -- Each channel has 1 to 8 levels. List their saturation values from
    -- lowest to highest, between base_saturation and 1. A channel at level 0
    -- uses base_saturation. The length of the list sets its highest level.
    -- For example, reaching red level 2 sets color_red, color_red_1 and
    -- color_red_2. Use these flags in world-state conditions.
}
