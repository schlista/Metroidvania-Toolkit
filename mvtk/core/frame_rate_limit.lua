-- Shared choice rules for player Settings and the creator's Game Settings.
local M = { SCREEN = 0, MAX = 2147483647 } -- Defold takes a signed 32-bit frequency.

function M.is_valid(value)
    return type(value) == "number" and value >= M.SCREEN and value <= M.MAX
        and value == math.floor(value)
end

function M.choices(config, refresh_rate)
    local choices, seen = {}, {}
    local authored = type(config.choices) == "table" and config.choices or {}
    for _, value in ipairs(authored) do
        if M.is_valid(value) and not seen[value] and (not refresh_rate or value <= refresh_rate) then
            choices[#choices + 1] = value
            seen[value] = true
        end
    end
    if not seen[M.SCREEN] then table.insert(choices, 1, M.SCREEN) end
    return choices
end

function M.resolve(config, saved)
    if saved ~= nil and not M.is_valid(saved) then return M.SCREEN end
    local default = M.SCREEN
    for _, value in ipairs(M.choices(config)) do
        if value == saved then return value end
        if value == config.default then default = value end
    end
    return default
end

return M
