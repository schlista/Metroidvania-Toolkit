-- A narrow-phase rule for damage. The player keeps the same physics and
-- interaction geometry and publishes the same rectangle to Detection.
local M = {}
local DEFAULT_SHARE = 0.6
local BASE_TRACK = { index = 1 }
local player
local warned_share

function M.init(self)
    local share = (self._cfg or {}).crouch_hurtbox_height_share
    if share ~= nil and (type(share) ~= "number" or not (share >= 0.3 and share <= 1)) then
        if not warned_share then
            print("[PLAYER] crouch_hurtbox_height_share must be between 0.3 and 1; using 0.6.")
            warned_share = true
        end
        share = nil
    end
    self._crouch_cover_share = share or DEFAULT_SHARE
end

function M.clear(self)
    if player == self then player = nil end
end

local function visual_clip(self, requested)
    local clip = require("mvtk.animation.names").canon(requested)
    if not self._anim_is_spine then return clip end
    local ok, auto = pcall(go.get, "#anim", "auto_resolve_player_type")
    if ok and (tonumber(auto) or 0) ~= 0 then
        local map = require("mvtk.core.util").require_config("developer.config.player_spine_map", {})
        if type(map) == "table" then
            for name, mapped in pairs(map) do
                if type(name) == "string" and type(mapped) == "string" and mapped ~= "" and hash(name) == clip then
                    return hash(mapped)
                end
            end
        end
    end
    return clip
end

function M.pose(self, state)
    if self._crouch_cover_share == nil or self._crouch_cover_share >= 1
        or (state ~= "crouch_idle" and state ~= "crouch_walk") then
        M.clear(self)
        return
    end
    local requested = self._anim_current
    if player == self and self._crouch_requested_clip == requested then return end
    player = self
    self._crouch_requested_clip = requested
    self._crouch_cover_clip = visual_clip(self, requested)
    if self._anim_is_spine then
        self._crouch_visual = self._crouch_visual or require("mvtk.player.spine_visual").resolve()
    else
        if not self._crouch_visual then
            local ok, sprite = pcall(go.get, "#anim", "sprite_id")
            self._crouch_visual = ok and sprite or msg.url("#sprite")
        end
    end
end

function M.current()
    local self = player
    if not self or not self.grounded or self._in_water or self._in_climb or self._is_dead
        or self._room_arrival or self._compact_active or (self._slide_t or 0) > 0
        or (self._backdash_t or 0) > 0 or not self._crouch_cover_clip then return end
    -- A clip request alone proves nothing. Read the actual animation after
    -- its controller and the engine have had the chance to accept it.
    local ok, clip
    if self._anim_is_spine then
        ok, clip = pcall(go.get, self._crouch_visual, "animation", BASE_TRACK)
    else
        ok, clip = pcall(go.get, self._crouch_visual, "animation")
    end
    if not ok or clip ~= self._crouch_cover_clip then return end
    local box = require("mvtk.enemies.detection").get_published_player_body()
    if box and box.half_h > 0 then
        return box.y - box.half_h + 2 * box.half_h * self._crouch_cover_share, box
    end
end

function M.blocks(bottom)
    if type(bottom) ~= "number" then return false end
    local top = M.current()
    return top ~= nil and bottom >= top
end

local function fixture_bottom(component)
    local body = b2d.get_body(component)
    if not body then return end
    local origin = b2d.body.get_position(body)
    local angle = b2d.body.get_angle(body)
    local sin, cos = math.sin(angle), math.cos(angle)
    local bottom = math.huge
    for _, fixture in ipairs(b2d.body.get_fixtures(body)) do
        local shape = b2d.fixture.get_shape(body, fixture.index)
        if shape.vertices and #shape.vertices > 0 then
            for _, v in ipairs(shape.vertices) do
                bottom = math.min(bottom, origin.y + sin * v.x + cos * v.y)
            end
        elseif shape.radius and shape.center then
            local center = shape.center
            bottom = math.min(bottom, origin.y + sin * center.x + cos * center.y - shape.radius)
        else
            return
        end
    end
    if bottom < math.huge then return bottom end
end

function M.blocks_fixture(component)
    if not component then return false end
    local top = M.current()
    if top == nil or not b2d then return false end
    local ok, bottom = pcall(fixture_bottom, component)
    return ok and bottom ~= nil and bottom >= top
end

-- Physics triggers report entry and exit, so only rejected entries need to
-- be retained. The caller retries after the next physics/message pass.
function M.defer_trigger(self, target, component, message, sender)
    if not M.blocks_fixture(component) then return false end
    self._covered_targets = self._covered_targets or {}
    self._covered_targets[target] = { message = message, sender = sender }
    return true
end

function M.end_trigger(self, target)
    if self._covered_targets and target then self._covered_targets[target] = nil end
end

function M.retry_triggers(self, component, hit)
    local targets = self._covered_targets
    if not targets or not next(targets) or M.blocks_fixture(component) then return end
    self._covered_targets = nil
    for target, context in pairs(targets) do
        if go.exists(target) then hit(self, target, hash("player"), context.message, context.sender) end
    end
end

return M
