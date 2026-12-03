-- Pure projection of private planning targets into renderer input. No
-- live assignment registration, callbacks, persistence or object mutation.
local M={}
function M.specs(preview)
    local specs,seen={},{}
    if not preview then return specs end
    local function add(row,target)
        local resource=(row.effect or row.family=="effect") and "other" or row.family
        local key=row.guid..":"..target..":"..resource
        if not seen[key] then
            seen[key]=true
            specs[#specs+1]={sourceGUID=row.guid,targetGUID=target,resource=resource}
        end
    end
    for _,row in ipairs(preview.rows or {}) do
        if row.target then
            if preview.group and row.target.enemy:sub(1,6)=="group:" then
                -- Do not draw invalid group assignments as effective targets.
                local conflict=row.target.phase=="range" and preview.group.rangeConflict
                    or row.target.phase=="attack" and preview.group.attackConflict
                if not conflict then
                    for guid in pairs(preview.group.members) do
                        if not preview.group.bossSpecial or row.resolvedPhase=="range"
                            or not preview.group.rangeKilled[guid] then add(row,guid) end
                    end
                end
            else add(row,row.target.enemy) end
        end
    end
    local damage=preview.damagePreview
    if damage then
        for _,item in ipairs(damage.items) do
            for _,entry in ipairs(damage.results[item.key].units) do
                add({guid=item.owner,family="damage"},entry.unit.guid)
            end
        end
    end
    table.sort(specs,function(a,b)
        if a.sourceGUID~=b.sourceGUID then return a.sourceGUID<b.sourceGUID end
        if a.targetGUID~=b.targetGUID then return a.targetGUID<b.targetGUID end
        return a.resource<b.resource
    end)
    return specs
end
return M
