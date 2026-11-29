-- mvtk/ui/tutorial_popups.lua
-- Config-driven tutorial popup dispatcher.

-- The flag store is looked up when a popup is about to show, never when this
-- file loads. The first script to load this module has not registered the
-- store: loaded by name at file scope it failed ("module 'mvtk.core.flags' not
-- found") and that nil lasted the session, so the shown flag was never read or
-- set and every Jump, Slide and map press brought its popup back (plan row
-- GC-31, round 3, the ability test world). A literal require is no answer: it makes
-- that early script the store's first loader, before mvtk.core.checkpoint is
-- registered, and the store's checkpoint provider then fails to register (a
-- real run logged "[mvtk.core.util.register_checkpoint_provider] require
-- failed"). By the first popup event the game's own scripts have loaded the
-- store, and require returns it by name.
local FLAGS_MODULE = "mvtk.core.flags"
local loaded_store

local function flag_store()
    if loaded_store == nil then
        local ok, store = pcall(require, FLAGS_MODULE)
        if ok and type(store) == "table" and store.get and store.set then loaded_store = store end
    end
    return loaded_store
end

-- Literal require: Bob registers the config with this module, so it exists
-- when the boot GUI first loads us (AUDIT_BUILD_BUNDLING row 1).
local Config = require "developer.config.tutorial_popups"
local C = require "mvtk.core.constants"

local popups = {}
local shown = {}

local function load()
    if type(Config) == "table" and type(Config.popups) == "table" then
        popups = Config.popups
    end
end

load()

local M = {}

function M.reset()
    shown = {}
end

function M.on_event(event_name)
    for id, def in pairs(popups) do
        local matches_event = def.condition and def.condition.event == event_name
        if matches_event then
            -- Named Flags here so the flag ledger census finds the writer below (test/flag_ledger_census_tests.lua).
            local Flags = def.trigger_flag and flag_store()
            -- With no store to ask, a flagged popup still shows only once in a session.
            local already_shown
            if Flags then
                already_shown = Flags.get(def.trigger_flag)
            else
                already_shown = def.trigger_flag and shown[id]
            end
            if not already_shown then
                local title = def.title
                local body = def.body
                local hud = C.url and C.url("MODE_HUD")
                if hud then pcall(msg.post, hud, "show_tutorial", { id = id, title = title, description = body, title_key = def.title_key, body_key = def.body_key, position = def.position or "top" }) end
                shown[id] = true
                -- The store is set before its flag_set event goes out; a failing listener must not stop input.
                if Flags then pcall(Flags.set, def.trigger_flag, true) end
            end
        end
    end
end

return M
