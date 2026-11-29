-- Contact-grace state for the player's pushable-block grab, and the push that walks a block with him.
-- Collision callbacks own timer refresh; this module only ages and releases it.

local BlockPush = require "mvtk.world.block_push"

local M = {}

-- Seconds without a contact after which a pulling player waits for the held block (pull_step).
local TOUCH_LAPSE = 0.05
-- How much further off (px) than at a contact a held block may stand and stay in hand.
local REACH_SLACK = 4
local PUSH_MSG = hash("mvtk_push_contact")
local WORLD_GROUPS = { hash("world") }
-- Seconds a pushable block counts as touched after a contact or a push (the push clip and the grab read it).
local TOUCH_TIME = 0.12
-- How fast (px/s) a pushing player closes a gap to the block's face: a pixel per 60 Hz frame. A change of clip
-- moves his body box, and a jump that size in one frame would be a visible hitch in the push.
local CLOSE_SPEED = 60
-- Heights of the body (shares of its box, from the bottom) at which the push looks for a block's face.
local RAY_SHARES = { 0.25, 0.5 }

function M.clear(self)
    require("mvtk.player.hold_toggles").clear(self, "grab")
    self._block_grab = nil
    self._block_grab_contact_t = 0
    self._block_grab_motion = nil
end

-- --------------------------------------------------------------------------------------------- the push --
-- Station 25 of the ability gym, 2026-11-25. The block was pushed from each contact: it moved on one frame and
-- glided on the next two, while the player, walking faster than the block, ran into it, was thrown back by the
-- contact and started again from a standstill (+10.5, +17.9 and -0.9 px a frame at 60 Hz, irregular at 240 Hz).
-- Now the player drives the push: each frame on the ground, walking into the block, he sends it this frame's
-- step at its push speed (mvtk/world/block_push.lua, from the block's own properties) and walks the same step
-- himself, keeping his body box on its face. The block makes the step at once (pushable_block.script
-- drive_push), before the physics step, whichever script updated first.

local probes, props_by_block = {}, {}

-- Whether a collision object belongs to a Pushable Block (its script has a block_id property), cached.
local function is_block(id)
    local known = probes[id]
    if known == nil then
        known = pcall(go.get, msg.url(nil, id, "script"), "block_id")
        probes[id] = known
    end
    return known
end

-- A block's push properties and size, read from its script once (they are its go.property values).
local function block_props(id)
    local props = props_by_block[id]
    if props then return props end
    props = {}
    local url = msg.url(nil, id, "script")
    for _, name in ipairs(BlockPush.PROPERTIES) do
        local ok, value = pcall(go.get, url, name)
        if ok then props[name] = value end
    end
    for _, name in ipairs({ "capture_width", "capture_height" }) do
        local ok, value = pcall(go.get, url, name)
        props[name] = ok and tonumber(value) or 128
    end
    props_by_block[id] = props
    return props
end

local function block_pos(id)
    local ok, p = pcall(go.get_world_position, id)
    return ok and p or nil
end

-- The player's body box: its centre's x offset from his root, its half width, its bottom and its height. A bone
-- hero's torso box is placed by his last pose (its offset measured from where his root stood then); a box hero's
-- is his collider.
local function body_box(self)
    local b = require("mvtk.enemies.detection").get_published_player_body()
    if not b then
        local hh = self.collider_half_height or 60
        return 0, self.collider_half_width or 30, self.pos.y - hh, 2 * hh
    end
    return b.x - (b.placed_root_x or b.root_x or self.pos.x), b.half_w, b.y - b.half_h, 2 * b.half_h
end

-- The gap (px; negative when they overlap) from the player's body to the face of a pushable block on side `dir`
-- no further than `reach` px ahead, and the block: the one the body's rays meet first, or block `id` only.
local function face_gap(self, dir, reach, id)
    local off, half_w, bottom, height = body_box(self)
    local centre = self.pos.x + off
    local edge = centre + dir * half_w
    if physics and physics.raycast then
        for _, share in ipairs(RAY_SHARES) do
            local y = bottom + height * share
            local ok, hit = pcall(physics.raycast, vmath.vector3(centre, y, 0),
                vmath.vector3(edge + dir * reach, y, 0), WORLD_GROUPS)
            if ok and hit and hit.id and (id == nil or hit.id == id) and hit.normal and hit.normal.x * dir < -0.5
                and is_block(hit.id) then
                return (hit.position.x - edge) * dir, hit.id
            end
        end
    end
    -- A block lower than the rays: its own box, when it stands beside the body.
    return M.box_gap(self, id, dir, reach)
end

-- The gap from the player's body to block `id`'s face on side `dir`, from the block's own box (no ray); nil
-- when the block does not stand beside the body or is further than `reach` px off.
function M.box_gap(self, id, dir, reach)
    local p = id and block_pos(id)
    if not p then return nil end
    local off, half_w, bottom, height = body_box(self)
    local props = block_props(id)
    if math.abs(p.y - (bottom + height * 0.5)) >= (props.capture_height + height) * 0.5 then return nil end
    local gap = (p.x - dir * props.capture_width * 0.5 - (self.pos.x + off + dir * half_w)) * dir
    if gap > reach then return nil end
    return gap, id
end

local function mark_touched(self, id, dir)
    self._push_block_t = math.max(self._push_block_t or 0, TOUCH_TIME)
    self._push_block_dir, self._push_block_id = dir, id
    local cfg = self._block_grab_cfg
    if cfg and cfg.enabled == true and not self._carry_active then
        self._block_grab_contact_t = math.max(self._block_grab_contact_t or 0, cfg.release_grace or 0.15)
    end
end

local function stop_push(self)
    local push = self._block_push
    if push then push.active, push.made, push.prev_x, push.blocked = nil, nil, nil, nil end
end

-- One frame of a push: sends the block this frame's step and returns the player's x speed. Walking up to the
-- block, he reaches its face in this frame and pushes it on with what is left of his step (never more than the
-- block's step). Pushing, he makes the block's step and closes a gap, or works an overlap off by pushing the
-- block that much further, at CLOSE_SPEED. He asks the block's own wall sweep first (BlockPush.sweep), so at a
-- wall he walks only the part the block can still make; when the block still fell short of its last step
-- (something the sweep does not see stopped it), he stops and its contact may move him again.
local function push_step(self, id, dir, gap, walk, dt)
    local push = self._block_push
    if not push or push.id ~= id or push.dir ~= dir then
        push = { id = id, dir = dir }
        self._block_push = push
    end
    local props = block_props(id)
    local full = BlockPush.push_speed(props, walk) * dt
    local p = block_pos(id)
    push.blocked = push.active and push.made and push.made > 0 and push.prev_x and p
        and (p.x - push.prev_x) * dir < 0.99 * push.made or nil
    local close, sent
    if push.active or gap < 0 then
        -- An overlap is worked off by walking slower than the block: it never moves faster than its own speed.
        close = math.max(-CLOSE_SPEED * dt, math.min(CLOSE_SPEED * dt, gap))
        sent = full
    else
        close = math.min(gap, walk * dt)
        sent = math.max(0, math.min(walk * dt, gap + full) - gap)
    end
    local made = 0
    if p and sent > 0 then
        made = math.abs((BlockPush.sweep(p, props.capture_width, props.capture_height, dir * sent)))
    end
    local hero = math.max(0, (push.blocked and 0 or made) + close)
    msg.post(id, PUSH_MSG, { direction_x = dir, amount = walk, speed = sent / dt, dt = dt, from = msg.url() })
    push.active, push.made, push.prev_x = true, made, p and p.x
    self._block_pushing = true
    mark_touched(self, id, dir)
    return dir * hero / dt
end

-- Whether a contact with block `id` may move the player: not while he drives it (his step keeps his body on its
-- face; pushed back, a Spine hero's body box swinging with his clip would shake him), unless it stopped short.
function M.corrects(self, id)
    local push = self._block_push
    return not (self._block_pushing and push and push.id == id and not push.blocked)
end

-- The push without a grab (player.script apply_block_grab_motion, after the movement state set his walking
-- speed): on the ground, walking toward a pushable block whose face his step reaches, he pushes it.
function M.free_push(self, input, dt)
    self._block_pushing = nil
    local move_x = (input and input.move_x) or 0
    local dir = (move_x > 0.1 and 1) or (move_x < -0.1 and -1) or 0
    local walk = dir ~= 0 and math.max(0, (self.vx or 0) * dir) or 0
    local gap, id
    -- Also with no walking speed this frame (a landing holds him), so a block he touches does not shove him.
    if dir ~= 0 and dt > 0 and self.grounded == true and not self._in_water and not self._in_climb
        and not self._carry_active and not self._is_dead and not self._ledge_hanging then
        local push = self._block_push
        local known = push and push.active and push.dir == dir and push.id or nil
        gap, id = face_gap(self, dir, walk * dt + REACH_SLACK, known)
    end
    if not gap then
        local push = self._block_push
        if push and push.active and self.grounded and (self.vx or 0) * push.dir > 0 then
            -- He let go of the push: he stops with the block instead of walking on into it.
            self.vx = 0
            self._move_dx_correction = nil
        end
        stop_push(self)
        -- Standing beside the block he pushed, it stays touched: a grab can begin there.
        local last = self._block_push
        if last and last.id and self.grounded then
            local beside = M.box_gap(self, last.id, last.dir, REACH_SLACK)
            if beside and beside >= -REACH_SLACK then mark_touched(self, last.id, last.dir) end
        end
        return false
    end
    self.vx = push_step(self, id, dir, gap, walk, dt)
    self._move_dx_correction = nil
    return true
end

-- The push of a held block (Interact held, walking toward it): the same step. Out of reach he walks up to it.
function M.held_push(self, grab, dt)
    self._block_pushing = nil
    local dir = grab.dir
    local walk = math.max(0, (self.vx or 0) * dir)
    local gap = dt > 0 and face_gap(self, dir, walk * dt + REACH_SLACK, grab.block_id) or nil
    if not gap then
        stop_push(self)
        return
    end
    self.vx = push_step(self, grab.block_id, dir, gap, walk, dt)
    self._move_dx_correction = nil
end

-- A pull or a hold of the held block ends a push.
M.stop_push = stop_push

-- A horizontal contact with a pushable block (player.script on_message): it counts as touched.
function M.push_contact(self, id, dir)
    local d = (dir >= 0) and 1 or -1
    mark_touched(self, id, d)
    if not self._block_push or self._block_push.id ~= id then self._block_push = { id = id, dir = d } end
end

-- Test hook: forget cached block probes and properties.
function M._reset_cache()
    probes, props_by_block = {}, {}
end

function M.wants_hold(self, input)
    local toggles = require "mvtk.player.hold_toggles"
    toggles.sync(self)
    if not toggles.enabled("grab") then return self._interact_held == true end
    -- player.script checks the grab three times on this shared frame copy.
    -- It empties the copy next frame, so this marker never consumes a later press.
    if input and input.interact_down and not input._grab_toggle_processed then
        input._grab_toggle_processed = true
        toggles.set(self, "grab", not toggles.get(self, "grab"))
    end
    return toggles.get(self, "grab")
end

-- One frame of a pull: the player's x speed and the speed the held block is pulled at (station 25 of
-- the ability gym, 2026-11-24).
-- * The player walks backward only while he touches the block: a contact within TOUCH_LAPSE seconds
--   (a Spine hero's body box sways with his clip, so a contact can lapse for a frame or two while
--   both stand still). Otherwise he waits and the block, pulled on, catches up. A grab can begin
--   within the contact grace after he has already stepped away (Left pressed a moment before
--   Interact), and both then moved in step with the gap kept, so the contact never came back and the
--   grace ended a pull that was still held. The first pull frame primes the block while he waits.
-- * The block follows what the player did: he moves after this update posts the pull, and the block
--   on the next frame. When a wall (or anything else) stopped him, the block stops too: pulled on
--   regardless, it pressed into him, its contact shoved him into the wall, and once his centre was
--   past the wall's face he walked through it and the grab ended.
function M.pull_step(self, grab, move_dir, speed, was_pulling, dt)
    dt = tonumber(dt) or 0
    local x = self.pos and self.pos.x
    local block_speed = speed
    if was_pulling and x and grab.pull_x and (grab.pull_dt or 0) > 0 then
        local expected = math.abs(grab.pull_vx or 0) * grab.pull_dt
        -- Any shortfall counts: the frame he reaches the wall he still covers most of his step.
        if expected > 0 and (x - grab.pull_x) * move_dir < 0.99 * expected then block_speed = 0 end
    end
    local grace = tonumber(self._block_grab_cfg and self._block_grab_cfg.release_grace) or 0.15
    local touching = (tonumber(self._block_grab_contact_t) or 0) > grace - math.max(1.5 * dt, TOUCH_LAPSE)
    local vx = (was_pulling and touching) and (move_dir * speed) or 0
    grab.pull_x, grab.pull_dt, grab.pull_vx = x, dt, vx
    return vx, block_speed
end

-- Holding the block without pulling (the direction let go, or not yet pressed): the player's x speed.
-- The block still makes the step it was sent last frame, so the player makes it with him, then both
-- stop: he neither glides on away from the block nor gets it pressed into him.
function M.idle_step(grab, was_pulling)
    local vx = was_pulling and (grab.pull_vx or 0) or 0
    grab.pull_x, grab.pull_dt, grab.pull_vx = nil, nil, nil
    return vx
end

-- The held block's x distance from the player, positive toward the block; nil when it cannot be read.
local function held_gap(self, grab)
    local ok, p = pcall(go.get_world_position, grab.block_id)
    if not ok or not p or not self.pos then return nil end
    return (p.x - self.pos.x) * (grab.dir or 1)
end

-- A held block stays in hand while it is no farther away than it was at a contact. The engine reports
-- a contact only while the two boxes overlap, and a push leaves them overlapping by about a pixel: the
-- held block standing still a fraction further off ended the grab with Interact held (station 25 of the
-- ability gym at 240 Hz, 2026-11-24). Runs on the first latch check of a frame, after the contact
-- timer has aged: a contact in the last physics step leaves at least grace - dt on it.
local function keep_in_reach(self, dt)
    local grace = tonumber(self._block_grab_cfg and self._block_grab_cfg.release_grace) or 0.15
    local left = tonumber(self._block_grab_contact_t) or 0
    local fresh = left >= grace - 1.5 * dt
    local grab = self._block_grab
    if not grab or not grab.block_id then
        -- Before a grab: remember how far off a block in contact is. A box hero stopped by a block's face
        -- touches it without overlapping, so no contact comes while he stands beside it, and a grab begun
        -- there would otherwise run out with Interact held (the sprite hero at station 25).
        local id = self._push_block_id
        if fresh and id and (self._push_block_dir or 0) ~= 0 then
            local gap = held_gap(self, { block_id = id, dir = self._push_block_dir })
            if gap then self._block_touch_id, self._block_touch_gap = id, gap end
        end
        return
    end
    local gap = held_gap(self, grab)
    if not gap then return end
    if not grab.touch_gap and self._block_touch_id == grab.block_id then grab.touch_gap = self._block_touch_gap end
    if fresh then
        grab.touch_gap = math.max(grab.touch_gap or gap, gap)
    elseif grab.touch_gap and gap <= grab.touch_gap + REACH_SLACK then
        self._block_grab_contact_t = math.max(left, grace - dt)
    end
end

function M.update(self, dt, can_hold)
    if not can_hold then require("mvtk.player.hold_toggles").clear(self, "grab") end
    if dt and (self._block_grab_contact_t or 0) > 0 then
        self._block_grab_contact_t = math.max(0, (self._block_grab_contact_t or 0) - dt)
    end
    if dt and dt > 0 then keep_in_reach(self, dt) end

    if self._block_grab
        and (not can_hold or (self._block_grab_contact_t or 0) <= 0) then
        M.clear(self)
        return true
    end
    return false
end

return M

