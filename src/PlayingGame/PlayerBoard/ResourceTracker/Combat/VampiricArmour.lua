-- Side-effect-free Vampiric Armour from resolved damage, shared by both calculators.
local M={}
function M.gain(result)
    if result==nil then return 0 end
    local bonus=result.heroWounds or 0
    for _,hit in ipairs(result.units or {}) do
        local unit=hit.unit
        if unit~=nil and unit.arcaneImmunity~=true
            and (hit.wounded==true or unit.arcaneVulnerability==true) then
            bonus=bonus+1
        end
    end
    return bonus
end

function M.byOwner(items,results,gain)
    local bonuses={}
    gain=gain or M.gain
    for _,item in ipairs(items or {}) do
        if item.type~="M" and item.owner then
            local bonus=gain((results or {})[item.key])
            if bonus>0 then bonuses[item.owner]=(bonuses[item.owner] or 0)+bonus end
        end
    end
    return bonuses
end
return M
