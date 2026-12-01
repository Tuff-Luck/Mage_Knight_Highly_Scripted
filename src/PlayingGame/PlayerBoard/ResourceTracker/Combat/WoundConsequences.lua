-- Pure damage-to-consequence projection for an explicitly supplied ledger.
-- No saved-state access, physical transfers, UI, or turn authorization.
local M={}
function M.record(ledger,items,results,knockout,otherWounds,stagedCards)
    if ledger==nil then return end
    local expected={}
    local unitAssignments,fortitude=0,{}
    for _,item in ipairs(items or {}) do
        local result=results[item.key] or {}
        -- Previously destroyed Units are no longer physically in the Unit zone.
        -- Keep them in this attack's expected record and retain the damage
        -- they absorbed before removal, so they cannot hurt the Hero twice.
        local destroyed={}
        for guid,absorbed in pairs(result.committedDestroyed or {}) do
            destroyed[guid]=absorbed
        end
        for _,entry in ipairs(result.units or {}) do
            if entry.unit~=nil and entry.unit.guid~=nil then
                unitAssignments=unitAssignments+1
                if entry.fortitudePrevented and entry.unit.fortitudeGUID~=nil then
                    fortitude[entry.unit.fortitudeGUID]={attackKey=item.key}
                end
            end
            if entry.destroyed==true and entry.wounded==true
                and entry.unit~=nil and entry.unit.guid~=nil then
                destroyed[entry.unit.guid]=entry.absorbed or 0
            end
        end
        expected[item.key]={hand=result.heroWounds or 0,
            discard=result.discard or 0,paralyse=result.paralyse==true,
            destroyed=destroyed}
    end
    ledger.preview=expected
    ledger.previewUnitAssignments=unitAssignments
    ledger.previewFortitude=fortitude
    ledger.previewKnockout=knockout==true
    ledger.previewOtherWounds=math.max(0,tonumber(otherWounds) or 0)
    -- The confirmed plan survives moving cards away and save/reload.
    ledger.previewStagedDiscards=ledger.phaseLock~=nil
        and (ledger.phaseLock.attackDiscards or {}) or (stagedCards or {})
    ledger.hasPreview=true
end

-- Retain the original first four return values for existing consumers.
-- The fifth describes uncommitted physical Paralysis consequences.
function M.pending(ledger)
    local allocations,hand,discard,changed={},0,0,false
    local effects={paralyse={},destroyed={},paralyseCount=0,destroyCount=0,
        stagedDiscards={},stagedDiscardCount=0,
        knockout=false,handDiscard=false,unitAssignments=0,unitCommitPending=false}
    if ledger==nil or not ledger.hasPreview then
        return allocations,hand,discard,changed,effects
    end
    effects.unitAssignments=ledger.previewUnitAssignments or 0
    effects.unitCommitPending=effects.unitAssignments>0 and ledger.damageAssignmentsCommitted~=true
    for key,expected in pairs(ledger.preview) do
        local applied=(ledger.applied or {})[key] or {}
        local h=math.max(0,(expected.hand or 0)-(applied.hand or 0))
        local d=math.max(0,(expected.discard or 0)-(applied.discard or 0))
        if h>0 or d>0 then
            allocations[#allocations+1]={key=key,hand=h,discard=d}
            hand=hand+h discard=discard+d
        end
        if expected.paralyse==true and applied.paralyse~=true
            and ledger.handDiscardApplied~=true then
            effects.paralyse[#effects.paralyse+1]=key
            effects.paralyseCount=effects.paralyseCount+1
        elseif applied.paralyse==true and expected.paralyse~=true then
            changed=true
        end
        for guid,absorbed in pairs(expected.destroyed or {}) do
            if (applied.destroyed or {})[guid]==nil then
                effects.destroyed[#effects.destroyed+1]={
                    key=key,guid=guid,absorbed=absorbed}
                effects.destroyCount=effects.destroyCount+1
            end
        end
        for guid in pairs(applied.destroyed or {}) do
            if (expected.destroyed or {})[guid]==nil then changed=true end
        end
        if (applied.hand or 0)>(expected.hand or 0)
            or (applied.discard or 0)>(expected.discard or 0) then changed=true end
    end
    for key,applied in pairs(ledger.applied or {}) do
        if ledger.preview[key]==nil and ((applied.hand or 0)>0
            or (applied.discard or 0)>0 or applied.paralyse==true
            or next(applied.destroyed or {})~=nil) then changed=true end
    end
    effects.knockout=ledger.previewKnockout==true
        and ledger.handDiscardApplied~=true
    effects.handDiscard=effects.knockout or effects.paralyseCount>0
    for _,guid in ipairs(ledger.previewStagedDiscards or {}) do
        if (ledger.playDiscardApplied or {})[guid]~=true then
            effects.stagedDiscards[#effects.stagedDiscards+1]=guid
            effects.stagedDiscardCount=effects.stagedDiscardCount+1
        end
    end
    table.sort(effects.stagedDiscards)
    table.sort(allocations,function(a,b) return a.key<b.key end)
    table.sort(effects.paralyse)
    table.sort(effects.destroyed,function(a,b)
        if a.key~=b.key then return a.key<b.key end
        return a.guid<b.guid
    end)
    return allocations,hand,discard,changed,effects
end

return M
