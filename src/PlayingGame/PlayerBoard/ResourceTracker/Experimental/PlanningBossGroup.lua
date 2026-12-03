-- Joined level-based combat adapter. All entries and records are disposable;
-- production BossAllocation owns the budget, ordering and per-level rules.
local rangeResult=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.RangeResult")
local phasePolicy=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.RangePhasePolicy")
local M={}
function M.prepare(members,allEntries,prepared,records,position,defences,boss)
    local memberSet,entries,indices,rangeSources={},{},{},{}
    for _,member in ipairs(members) do memberSet[member.guid]=true end
    local first,last
    for i,entry in ipairs(allEntries) do
        if memberSet[entry.guid] then first=first or i last=i end
    end
    if not first or last-first+1~=#members then return nil,"Join adjacent boss enemies" end
    for i,member in ipairs(members) do
        local base,elusive=rangeResult.armour(member.data,member.perks)
        local copy={guid=member.guid,data=member.data,perks=member.perks,
            bossLevel=member.bossLevel,bossType=member.bossType,baseArmour=base,elusiveArmour=elusive}
        for k,v in pairs(prepared[member.guid] or {}) do copy[k]=v end
        local pos=position and position(member.guid)
        copy.x=pos and (pos.x or pos[1]) or i
        entries[i]=copy indices[i]=i
    end
    local group={members=memberSet,count=#members,bossSpecial=true,bossEntries=entries,
        indices=indices,records=records,rangeAssigned=false,attackAssigned=false}
    for _,record in ipairs(records) do
        if record.phase=="range" then
            group.rangeAssigned=true
            rangeSources[#rangeSources+1]={key=record.guid,resources=record.resources}
        elseif record.phase=="attack" then group.attackAssigned=true end
    end
    local rangeEntry=defences.rangeGroupEntry(entries)
    local total,_,_,fortification=rangeResult.resolve(rangeEntry,rangeSources,defences)
    group.range,group.fortification=total,fortification
    group.rangeArmour=rangeEntry.fullLevelArmour
    local plan=boss.phasePlan({members=indices},entries,group.range,"range",{})
    group.rangeSpent=plan.spent
    group.rangeDefeat=plan.full
    group.rangeKilled=plan.killed
    group.rangeLevels=plan.reductions
    for _,entry in ipairs(entries) do
        entry.bossRangeLevels=plan.reductions[entry.guid] or 0
        entry.rangeDead=plan.killed[entry.guid]==true
    end
    return group
end

-- Compute melee only against survivors, with their current resistances and
-- post-Damage Armour. A successful partial early attack consumes all legal
-- early R/S, just as production does; illegal R/S and reserved melee survive.
function M.late(group,results,defences,boss,live)
    local byGUID,blockedAll,entries,survivors={},{},{},{}
    local pending=false
    for _,result in ipairs(results) do byGUID[result.guid]=result end
    for i,original in ipairs(group.bossEntries) do
        local entry={}
        for k,v in pairs(original) do entry[k]=v end
        local result=byGUID[entry.guid]
        local bonus=result.vampiricBonus or 0
        entry.baseArmour=entry.baseArmour+bonus
        entry.elusiveArmour=entry.elusiveArmour+bonus
        entries[i]=entry
        blockedAll[entry.guid]=result.blocked
        if not entry.rangeDead then
            survivors[#survivors+1]=entry
            pending=pending or result.summonPending==true
        end
    end
    local sources={}
    local anyAttack=false
    for _,record in ipairs(group.records) do
        local resources={}
        if record.phase=="attack" or (record.phase=="range" and (live or group.rangeSpent)) then
            for k,v in pairs(record.resources or {}) do
                local spent=record.phase=="range" and group.rangeSpent
                    and ((k:sub(1,6)=="ranged" and phasePolicy.legal("ranged",group.fortification))
                        or (k:sub(1,5)=="siege" and phasePolicy.legal("siege",group.fortification)))
                if not spent then resources[k]=v anyAttack=true end
            end
        end
        sources[#sources+1]={key=record.guid,resources=resources}
    end
    group.attack,group.armour=0,0
    group.attackAssigned=anyAttack
    local plan
    if #survivors>0 then
        local shared,armour=defences.groupEntry(survivors,blockedAll,false)
        group.armour=armour
        group.attack=defences.attackTotal({
            {sources=sources,category="attack"},{sources=sources,category="ranged"},
            {sources=sources,category="siege"}},shared.data,shared.perks,"attack")
        if not pending then plan=boss.phasePlan({members=group.indices},entries,group.attack,"attack",blockedAll) end
    end
    group.attackDefeat=group.rangeDefeat or (plan~=nil and plan.full==true)
    group.attackKilled=plan and plan.killed or {}
    group.attackLevels=plan and plan.reductions or {}
    for _,entry in ipairs(entries) do
        local result=byGUID[entry.guid]
        result.groupRange=entry.rangeDead
        result.groupAttack=not entry.rangeDead and group.attackKilled[entry.guid]==true
        result.attackSufficient=result.groupAttack or result.groupRange
        if result.bossLevel then
            result.bossRangeLevels=entry.bossRangeLevels
            result.bossAttackLevels=group.attackLevels[entry.guid] or 0
        end
    end
end
return M
