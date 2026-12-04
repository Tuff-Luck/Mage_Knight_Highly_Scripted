-- Pure frozen offensive destination policy, shared without a dependency cycle.
local M={}
function M.resolve(lock)
    local destinations={}
    if not lock then return destinations end
    local entries=lock.earlyEntries or {}
    if not lock.earlyGroups then
        if next(lock.joined or {}) then return destinations end
        for _,entry in ipairs(entries) do
            if not entry.rangeDead and not entry.destroyed and not entry.attackOnly
                and not entry.attackPhaseDestroyed and not entry.preview then
                destinations[entry.guid]=entry.name or entry.data and entry.data.name or entry.guid
            end
        end
        return destinations
    end
    for _,group in ipairs(lock.earlyGroups) do
        local names,leader={},nil
        local supported=not group.rangeDefeated and not group.destroyed and not group.bossSpecial
        for _,index in ipairs(group.members or {}) do
            local entry=entries[index]
            if not entry or entry.rangeDead or entry.destroyed or entry.attackOnly
                or entry.attackPhaseDestroyed or entry.preview then supported=false break end
            leader=leader or entry.guid
            names[#names+1]=entry.name or entry.data and entry.data.name or entry.guid
        end
        if supported and leader then destinations[leader]=table.concat(names," + ") end
    end
    return destinations
end
return M
