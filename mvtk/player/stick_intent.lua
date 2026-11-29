-- mvtk/player/stick_intent.lua
-- What a controller's left stick asks of the hero, by the way it points (plan row GC-20).
--
-- Defold's stick dead zone is round (engine/input/src/input.cpp: both axes are zeroed only
-- inside the circle, and values outside it are kept as they are), so a stick held mostly
-- one way still carries a little of the other: held down to crouch it leans 0.3 sideways,
-- held toward a wall it dips 0.3, a resting thumb adds 0.1. Rules that test one axis read
-- that small part as a second direction. In the ability test world with a controller (runs
-- pad-low60-walk and pad-lean60, a Spine hero, 60 Hz; pad-lean240 at 240 Hz): Down leaning 0.3
-- turned the hero and crouch-walked him off a ledge into a dip (station 4); a leaning Down
-- never charged the super jump and A made an ordinary jump (17); a leaning Up turned him
-- for an up attack and walked him (33); Up leaning away from a wall let go of it at once
-- (6: the wall's away threshold is 0.2); the stick toward a wall and 0.3 low crept him
-- down it at 30 percent of climb speed and off its foot; Up leaning away from a ledge with
-- Jump in the same frame jumped away from it instead of climbing over (10). A keyboard
-- cannot make these inputs.
--
-- Within player_settings.stick_axis_snap_degrees of straight up, down, left or right, the
-- smaller part is dropped and the larger kept at its own strength (the eight sectors of
-- mvtk/core/direction8.lua, which the air dash and aiming already use, without rounding
-- the strength). Diagonals between the sectors and every keyboard input are unchanged.
-- The grapple swing keeps the whole stick. On a wall, a part pointing into the wall is
-- the hold and is
-- always kept.
local RuntimeSettings = require "developer.config.runtime_settings"

local M = {}

M.DEFAULT_DEGREES = 22.5

-- Read once, as player_state.lua reads its settings: get_player_settings builds a fresh
-- scaled copy of the whole settings table on every call, and this rule runs every frame.
local SETTING = tonumber((RuntimeSettings.get_player_settings and RuntimeSettings.get_player_settings() or {})
  .stick_axis_snap_degrees)

local function degrees_setting()
  if SETTING == nil then return M.DEFAULT_DEGREES end
  return SETTING
end

-- x, y with the smaller part dropped when the stick points within `degrees` of an axis.
function M.snap(x, y, degrees)
  x, y = tonumber(x) or 0, tonumber(y) or 0
  degrees = tonumber(degrees) or M.DEFAULT_DEGREES
  if degrees <= 0 then return x, y end
  local ratio = math.tan(math.rad(math.min(degrees, 44.9)))
  local ax, ay = math.abs(x), math.abs(y)
  if ay > 0 and ay < ax * ratio then
    y = 0
  elseif ax > 0 and ax < ay * ratio then
    x = 0
  end
  return x, y
end

-- The grapple swing keeps the whole stick (its pumping follows the stick's sideways part).
-- Nothing else is exempt. Down leaning to drop from a hang bar turned the hero in the frame
-- he let go while a bar kept the whole stick (pad-st-low60-fix station 8), and in water a
-- leaning Down drifted him 0.3 sideways for a whole dive and a leaning sideways swim dove
-- under the way out (the act's route, pad-route-low60-fix steps 2 and 6). A diagonal
-- beyond the sector still swims and climbs diagonally. A grapple pull and its pull hang
-- are not a swing (plan row GC-24): hanging under the ring, Down leaning 0.3 kept its
-- sideways part and the facing rule turned him.
local function keeps_whole_stick(self)
  return self._grapple_active and self._grapple_swinging == true
end

-- Whether a grapple swing's travel turns him (animation.lua update_facing): while he swings,
-- and while the momentum of a swing he let go of himself carries him. A launch cannon's or
-- bounce pad's flight (launch.lua sets the same carry fields), a pull's release, a timeout
-- and a hook lost or cut by a room change are not: the stick turns him as anywhere else
-- (Codex's review of the movement fixes, finding 8; plan row GC-24).
function M.swing_faces_travel(self)
  if self._grapple_active then return self._grapple_swinging == true end
  return self._grapple_released_swing == true and self._grapple_release_kind == "let_go"
    and (self._grapple_carry_t or 0) > 0
end

-- An attack or shot begun while the swing owns his facing is aimed by the thumb: with a
-- sideways part he faces that way for the attack (its hit box, a facing-mode shot and the
-- model), at rest he keeps facing his travel. The swing's rule waits until the attack ends
-- (animation.lua update_facing, player_grapple.lua attached_step). Returns the facing it
-- replaced, so a refused request can put it back (Codex's review, finding 9).
function M.face_attack_in_swing(self, input)
  if not M.swing_faces_travel(self) then return nil end
  local before = self.facing
  local x = input and input.move_x or 0
  if math.abs(x) > 0.1 then self.facing = x > 0 and 1 or -1 end
  self._attack_facing = self.facing
  return before
end

-- The facing an attack begun in a swing keeps while it lasts, or nil (and forgotten) once it ends.
-- A Spine hero's attack clip runs on past the attack: the facing waits for it (animation.lua
-- open_attack_clip; plan row GC-31).
function M.attack_facing(self)
  if not self._attack and not self._attack_clip_open then self._attack_facing = nil end
  return self._attack_facing
end

-- The player's own frame copy of the input, changed in place and returned. Never pass the
-- input controller's shared state table: use M.copy for that.
function M.apply(self, input, degrees)
  if not input or keeps_whole_stick(self or {}) then return input end
  local x, y = input.move_x or 0, input.move_y or 0
  local sx, sy = M.snap(x, y, degrees or degrees_setting())
  local side = self and self._on_wall and (self._wall_side or 0) or 0
  if side ~= 0 and x * side > 0 then sx = x end
  input.move_x, input.move_y = sx, sy
  return input
end

-- A snapped copy of a shared input table (the input controller's state, which a press
-- handler reads in on_input).
function M.copy(self, input, degrees)
  if not input then return input end
  local out = {}
  for key, value in pairs(input) do out[key] = value end
  return M.apply(self, out, degrees)
end

return M
