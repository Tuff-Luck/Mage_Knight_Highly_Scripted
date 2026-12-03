-- Shared Ranged/Siege timing. A deliberate melee reservation must not
-- count as Ranged damage or become frozen as spent in an earlier phase.
local M={}
function M.legal(family,fortification,source)
    return not (source and source.planningMeleeOnly)
        and ((family=="ranged" and fortification==0) or (family=="siege" and fortification<2))
end
function M.canReserve(source,family)
    -- The handoff can express one ordinary resource family. Special split,
    -- conversion and already committed sources retain production policy.
    if family~="ranged" and family~="siege" then return false end
    if source.kind~="card" and source.kind~="unit" and source.kind~="skill" then return false end
    if (tonumber(source[family]) or 0)<=0 or source.forkedLightning or source.autoConversion
        or source.noAttackPhase or source.damagePhaseWound or source.phaseLocked
        or source.conditionalFireAttack or source.conditionalCounterattack or source.dueling
        or source.flameWave or source.explosiveBolt or source.possessExclude
        or source.distinctAttackBonus or source.defeatFameRep then return false end
    for _,other in ipairs({"attack","block","move","psychicInfluence","ranged","siege"}) do
        if other~=family and (tonumber(source[other]) or 0)>0 then return false end
    end
    return not source.autoPsychic and not source.autoInfluencePool and not source.autoMovePool
end
function M.clear(state,key)
    if state.rangeMelee then state.rangeMelee[key]=nil end
end
function M.apply(source,state)
    local saved=state.rangeMelee and state.rangeMelee[source.key]
    local valid=saved~=nil and state.targets[source.key]==saved.target
        and M.canReserve(source,saved.family)
    source.planningMeleeOnly=valid or nil
    if saved and not valid then M.clear(state,source.key) end
end
return M
