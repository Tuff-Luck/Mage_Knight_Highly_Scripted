-- Shared side-effect-free Ranged/Siege arithmetic and base Armour construction.
local M={}
function M.armour(data,perks)
    local printed=tonumber(data.armour) or 0
    local bonus=tonumber(perks and perks.armour) or 0
    return printed+bonus,printed*2+bonus
end
function M.resolve(entry,sources,defences,forkedPhase)
    local eligible={}
    for _,source in ipairs(sources) do
        if not source.planningMeleeOnly and not source.damagePhaseWound and (not source.forkedLightning
            or forkedPhase~="attack") then
            eligible[#eligible+1]=source
        end
    end
    local data,perks=entry.data,entry.perks
    local fortification=defences.fortificationCount(data,perks)
    local groups={}
    if fortification==0 then groups[#groups+1]={sources=eligible,category="ranged"} end
    if fortification<2 then groups[#groups+1]={sources=eligible,category="siege"} end
    local total=defences.attackTotal(groups,data,perks,"range")
    local armour=defences.hasTrait(data,perks,"elusive") and entry.elusiveArmour or entry.baseArmour
    return total,armour,total>0 and total>=(entry.fullLevelArmour or armour),fortification
end
return M
