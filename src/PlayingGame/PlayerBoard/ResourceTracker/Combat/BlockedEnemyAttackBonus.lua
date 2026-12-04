-- Shared numeric Counterattack effect. Callers own the verified count.
local M={}
function M.apply(base,spec,powered,count)
    local adjusted={}
    for key,value in pairs(base or {}) do adjusted[key]=value end
    local perEnemy=powered and spec.powered or spec.normal
    adjusted.attack=(adjusted.attack or 0)+count*(perEnemy or 0)
    return adjusted
end
return M
