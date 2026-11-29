-- Static GUI-context registry. List every authored node a block needs in
-- addition to its root, so the host can check the scene before calling init.
local function with_children(block, ...)
    block.required_children = {...}
    return block
end

return {
    with_children(require "mvtk.ui.hud_blocks.notices", "notice_title", "notice_body", "notice_icon"),
    with_children(require "mvtk.ui.hud_blocks.quick_item", "quick_item_pip"),
    with_children(require "mvtk.ui.hud_blocks.oxygen", "oxygen_fill", "oxygen_background"),
    with_children(require "mvtk.ui.hud_blocks.status_chips", "status_chip_bg", "status_chip_text"),
    require "mvtk.ui.hud_blocks.play_timer",
    with_children(require "mvtk.ui.hud_blocks.level_xp", "level_xp_fill", "level_xp_background"),
    with_children(require "mvtk.ui.hud_blocks.weapon", "weapon_label", "weapon_icon"),
    with_children(require "mvtk.ui.hud_blocks.powerups", "powerup_row"),
    with_children(require "mvtk.ui.hud_blocks.colors", "colors_segment"),
    with_children(require "mvtk.ui.hud_blocks.area_title", "area_title_text"),
    require "mvtk.ui.hud_blocks.goal",
    with_children(require "mvtk.ui.hud_blocks.countdown", "countdown_label", "countdown_clock"),
    with_children(require "mvtk.ui.hud_blocks.trial", "trial_goal", "trial_clock"),
}
