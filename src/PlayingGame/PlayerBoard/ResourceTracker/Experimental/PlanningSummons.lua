-- Read only the existing combat summon links. Never draw tokens, use
-- another seat's board, or treat a summoned token as a separate kill.
local M={}
function M.observe(entries,state)
    if not state then return entries end
    local byGUID,children={},{}
    for _,entry in ipairs(entries) do byGUID[entry.guid]=entry end
    for guid,details in pairs(state.attackedMonsters or {}) do
        if type(details)=="table" and details[3]=="summoned" then
            local parent=byGUID[details[4]]
            if parent and parent.data.monsters then
                children[parent.guid]=children[parent.guid] or {}
                children[parent.guid][#children[parent.guid]+1]=guid
            end
        end
    end
    local out={}
    for _,entry in ipairs(entries) do
        local details=(state.attackedMonsters or {})[entry.guid]
        local linked=type(details)=="table" and details[3]=="summoned"
        local marked=(state.summonStates or {})[entry.guid]=="summoned"
        if not linked and not marked then
            if entry.data.monsters then
                entry.summonObserved=true
                entry.summoned={}
                entry.summonDone=(state.summonStates or {})[entry.guid]=="SummonDone"
                local draw=(state.summonDrawPlans or {})[entry.guid]
                local ids=children[entry.guid] or {}
                table.sort(ids)
                for _,guid in ipairs(ids) do
                    local child=byGUID[guid]
                    if child and not child.hidden and child.settled
                        and (state.summonStates or {})[guid]=="summoned" then
                        entry.summoned[#entry.summoned+1]=child
                    else entry.summonUnresolved=true end
                end
                -- Existing production draw plan tracks outstanding tokens,
                -- then becomes count=0 when the asynchronous draw finishes.
                entry.summonPending=entry.summonDone and draw and math.max(0,(tonumber(draw.count) or 0)-#entry.summoned) or nil
                entry.noAttack=entry.summonDone and draw and draw.preventAll==true or nil
                if not entry.summonDone or (entry.summonPending or 0)>0 then entry.summonUnresolved=true end
                if entry.noAttack then entry.summonUnresolved=nil end
            end
            out[#out+1]=entry
        end
    end
    return out
end
return M
