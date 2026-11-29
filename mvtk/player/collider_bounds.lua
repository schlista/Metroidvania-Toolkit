-- Local fixture edges, including the authored offset and baked player scale.
-- Read on demand: compact/roll swaps can change the live shape between frames.
local M = {}

local function fixture_edges(body)
    local left, right, top, bottom
    -- Same pixel-space polygon geometry used by player placement, without
    -- the extra skin included in a Box2D AABB.
    for _, fixture in ipairs(b2d.body.get_fixtures(body)) do
        local shape = b2d.fixture.get_shape(body, fixture.index)
        if shape.vertices then
            for _, vertex in ipairs(shape.vertices) do
                left = math.min(left or math.huge, vertex.x or 0)
                right = math.max(right or -math.huge, vertex.x or 0)
                top = math.max(top or -math.huge, vertex.y)
                bottom = math.min(bottom or math.huge, vertex.y)
            end
        elseif shape.radius then
            local center_x = shape.center and shape.center.x or 0
            local center_y = shape.center and shape.center.y or 0
            left = math.min(left or math.huge, center_x - shape.radius)
            right = math.max(right or -math.huge, center_x + shape.radius)
            top = math.max(top or -math.huge, center_y + shape.radius)
            bottom = math.min(bottom or math.huge, center_y - shape.radius)
        end
    end
    return top, bottom, left, right
end

function M.body(component)
    local body = assert(b2d.get_body(component), "Player headroom needs its live collision body")
    local top, bottom = fixture_edges(body)
    assert(top and bottom, "Player headroom needs a polygon or circle collision shape")
    return top, bottom
end

function M.rect(component)
    local body = b2d and b2d.get_body(component)
    if not body then return nil end
    local top, bottom, left, right = fixture_edges(body)
    if not top then return nil end
    return {
        half_w = (right - left) * 0.5, half_h = (top - bottom) * 0.5,
        x = (left + right) * 0.5, y = (bottom + top) * 0.5,
    }
end

-- One body span for the movement solver (plan GF-C D-GC-1). A hero with bone
-- physics stands on his foot bones and ends at his head bone; his movement
-- collider is only a small box at his waist. A dash or slide stops the foot
-- rays (player.script keeps the setting in _bone_feet_restore), not the body.
function M.bone_feet(ctx)
    return ctx ~= nil and (ctx.use_bone_feet == true or ctx._bone_feet_restore == true)
end

-- Height of the root above the soles, as the solver adds it to a surface:
-- root = surface + stand - foot_floor_adjust. Bone feet use the calibrated
-- root-to-foot-bone distance; every other hero keeps the collider's half height.
function M.stand(self)
    local ctx = self._bone_physics
    if M.bone_feet(ctx) then
        local offset = tonumber(ctx.ground_bone_offset)
        if not offset and ctx.offsets_ready and ctx.offsets and ctx.feet then
            offset = tonumber(ctx.offsets[ctx.feet[1]])
        end
        if offset then return offset end
    end
    return self.collider_half_height or 60
end

-- The soles relative to the root.
function M.bottom(self)
    local ctx = self._bone_physics
    local adjust = ctx and ctx.foot_floor_adjust or self.foot_floor_adjust or 0
    return -M.stand(self) + adjust
end

local function share(value, fallback)
    value = tonumber(value) or fallback
    return math.max(0.1, math.min(1, value))
end

-- Posture (plan GF-C D-GC-2): a bone-physics hero who slides or curls into
-- Compact Form keeps his soles and lowers his head to a share of his standing
-- height (player_settings spine_physics.posture). Compact Form defaults to the
-- share the sprite hero's compact body keeps; a hero without bone feet keeps
-- its live collider.
function M.posture_share(self)
    local cfg = self._cfg or {}
    local spine = type(cfg.spine_physics) == "table" and cfg.spine_physics or {}
    local posture = type(spine.posture) == "table" and spine.posture or {}
    if self._compact_active then
        local compact = type(cfg.compact_form) == "table" and cfg.compact_form or {}
        local reduction = math.max(0, math.min(0.9, tonumber(compact.height_reduction_ratio) or 0.45))
        return share(posture.compact, 1 - reduction * 0.5)
    end
    if (self._slide_t or 0) > 0 then return share(posture.slide, 0.6) end
    return 1
end

-- The standing head relative to the root (bone feet), whatever the posture.
function M.standing_top(self)
    local ctx = self._bone_physics
    return ctx and ctx.head_offset or self.collider_half_height or 60
end

-- Where a bone-physics hero's hands grip a ledge he hangs from, relative to the
-- root: spine_physics.posture.ledge_hands of his standing height above his
-- soles (1 = his head bone). nil for a hero without bone feet, who keeps the
-- movement collider's ledge window.
function M.ledge_hands(self)
    if not M.bone_feet(self._bone_physics) then return nil end
    local cfg = self._cfg or {}
    local spine = type(cfg.spine_physics) == "table" and cfg.spine_physics or {}
    local posture = type(spine.posture) == "table" and spine.posture or {}
    local hands = math.max(0.3, math.min(1.5, tonumber(posture.ledge_hands) or 1))
    local bottom = M.bottom(self)
    return bottom + (M.standing_top(self) - bottom) * hands
end

function M.top(self, component)
    local ctx = self._bone_physics
    if not component and ctx and (ctx.use_bone_feet ~= false or ctx._bone_feet_restore == true) then
        -- Spine keeps its resolved head bone; it has no sprite body component.
        local head = ctx.head_offset or self.collider_half_height or 60
        local posture = M.posture_share(self)
        if posture >= 1 then return head end
        local bottom = M.bottom(self)
        return bottom + (head - bottom) * posture
    end
    -- The second result lets a sprite probe start inside its offset body even
    -- when a very short compact form lies entirely below the player origin.
    return M.body(component or (self._compact_active and "#co_compact" or "#co"))
end

-- Room for a bone-physics hero to rise from his posture's head to his standing
-- head here. One-way platforms do not obstruct standing; a ray starts in the
-- open low body, because a ray starting inside a ceiling ignores it.
local HEADROOM_GROUPS
function M.has_standing_headroom(self, pos)
    pos = pos or self.pos
    local low, high = M.top(self), M.standing_top(self)
    if high <= low then return true end
    HEADROOM_GROUPS = HEADROOM_GROUPS or { hash("solid"), hash("world") }
    local reach = self.collider_half_width or 30
    for _, sample in ipairs({ -1, 0, 1 }) do
        local x = pos.x + sample * reach
        if physics.raycast(vmath.vector3(x, pos.y + low - 2, pos.z or 0),
            vmath.vector3(x, pos.y + high, pos.z or 0), HEADROOM_GROUPS) then return false end
    end
    return true
end

return M
