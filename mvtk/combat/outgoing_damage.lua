local M = {}

-- Enemy contact preserves fractional damage and has no positive minimum.
function M.scale(amount, factor)
    return amount * (factor or 1)
end

return M
