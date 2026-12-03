-- Adapt read-only draft target rows to the production Defend allocator.
-- All mutable entries, groups and source descriptors are disposable.
local rangeResult=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.RangeResult")
local allocate=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.DefendAllocation")
local enemyGroups=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.EnemyGroups")
local M={}
local function hasAttack(record)
    for key,value in pairs(record.resources or {}) do
        if type(value)=="number" and value>0 and
            (key:match("^attack") or key:match("^ranged") or key:match("^siege")) then return true end
    end
    return false
end
function M.prepare(entries,recordsByEnemy,members,groupKey,defences,effectEntries)
    effectEntries=effectEntries or {}
    local hasDefend=false
    for _,entry in ipairs(entries) do
        local e=effectEntries[entry.guid] or entry
        if (tonumber(e.data.defend) or 0)+(tonumber(e.perks and e.perks.defend) or 0)>0 then
            hasDefend=true break
        end
    end
    if not hasDefend then return effectEntries end
    local joined,memberSet={},{}
    local first,last,count=nil,nil,0
    if groupKey then
        for _,member in ipairs(members) do memberSet[member.guid]=true end
        for index,entry in ipairs(entries) do
            if memberSet[entry.guid] then
                first=first or index last=index count=count+1
                -- The draft allows individual and group Attack assignments
                -- in the same encounter. Production uses one joined group.
                for _,record in ipairs(recordsByEnemy[entry.guid] or {}) do
                    if hasAttack(record) then return nil,"Defend: use group Attack targets only" end
                end
                if index~=first then joined[entry.guid]=true end
            end
        end
        if count<2 or last-first+1~=count then return nil,"Defend: group adjacent enemies" end
    end
    local fresh,byGUID,allocated={},{},{}
    local function add(row,record)
        local source={key=record.guid,resources=record.resources or {},
            planningMeleeOnly=record.phase=="attack"}
        row.sources[#row.sources+1]=source
        for _,family in ipairs({"attack","ranged","siege"}) do
            for _,suffix in ipairs({"","Fire","Ice","ColdFire","Psychic"}) do
                local amount=source.resources[family..suffix]
                if type(amount)=="number" and amount>0 then
                    row.details[#row.details+1]={source=source,detail={family=family}}
                    break
                end
            end
        end
    end
    for index,entry in ipairs(entries) do
        local base,elusive=rangeResult.armour(entry.data,entry.perks)
        local copy={guid=entry.guid,data=entry.data,perks=entry.perks,
            baseArmour=base,elusiveArmour=elusive,bossLevel=entry.bossLevel,bossType=entry.bossType,
            attackOnly=entry.attackOnly}
        for key,value in pairs(effectEntries[entry.guid] or {}) do copy[key]=value end
        fresh[index]=copy byGUID[copy.guid]=copy
        local row={sources={},details={}}
        allocated[index]=row
        for _,record in ipairs(recordsByEnemy[copy.guid] or {}) do add(row,record) end
        if groupKey and index==first then
            for _,record in ipairs(recordsByEnemy[groupKey] or {}) do add(row,record) end
        end
    end
    local groups=enemyGroups.build(fresh,joined)
    local applied=allocate(defences,function(entry,sources)
        return rangeResult.resolve(entry,sources,defences)
    end)(fresh,groups,allocated)
    for index,bonus in pairs(applied) do fresh[index].defendBonus=bonus end
    return byGUID
end
return M
