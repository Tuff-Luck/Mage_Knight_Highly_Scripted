-- Direct effect-only choices. Reuse the production accumulator with
-- explicit observations; never inspect authoritative effect commitments.
local M={}
local allowed={choice=true,attackReduce=true,attackIncrease=true,removeOneAttackAbilities=true,
    removeAbilities=true,noAttack=true,noAttackUnfortified=true,armourReduce=true,
    armourReduceFortified=true,armourReduceByResist=true,armourReduceRangedUnfortifiedOnly=true,
    removeFortify=true,removeResist=true,removeFireResist=true,
    fireSpell=true,iceSpell=true}
function M.spec(rule,powered,category)
    if not rule or not rule.enemyEffect then return nil end
    local spec=combatEffectSpec(rule,powered,category)
    if not spec then return nil end
    for key in pairs(spec) do if not allowed[key] then return nil,true end end
    return spec,false
end
function M.effectOnly(choice)
    if type(choice)~="table" then return false end
    for key in pairs(choice) do
        if key~="key" and key~="icon" and key~="iconOverlay" and key~="tooltip" and key~="other" then return false end
    end
    return true
end
function M.eligible(entry)
    return entry.settled and not entry.hidden and not entry.attackOnly and not entry.data.monsters
        and not entry.preview
end
function M.prepare(entries,rows,rangeResult,defences,enemyAttacks)
    local byGUID,aggregate,prepared={},{},{}
    for _,entry in ipairs(entries) do byGUID[entry.guid]=entry end
    local incomplete=false
    for _,row in ipairs(rows) do
        if row.family=="effect" then
            local entry=row.target and byGUID[row.target.enemy]
            if entry and M.eligible(entry) then
                combatEffectAdd(aggregate,entry.guid,row.guid,row.effect,row.key,
                    {data=entry.data,perks=entry.perks,late=false})
            else incomplete=true end
        end
    end
    for guid,effect in pairs(aggregate) do
        local original=byGUID[guid]
        local copy={}
        for key,value in pairs(original) do copy[key]=value end
        copy.baseArmour,copy.elusiveArmour=rangeResult.armour(copy.data,copy.perks)
        copy.effect=effect
        defences.prepareFortifications({copy},false)
        defences.applyEffects(copy,effect,enemyAttacks)
        copy.noAttack=effect.noAttack==true or (effect.noAttackUnfortified==true
            and (copy.stripFortify or defences.fortificationCount(copy.data,copy.perks)==0))
        copy.removeAbilities=effect.removeAbilities==true
        prepared[guid]=copy
    end
    return prepared,incomplete
end
return M
