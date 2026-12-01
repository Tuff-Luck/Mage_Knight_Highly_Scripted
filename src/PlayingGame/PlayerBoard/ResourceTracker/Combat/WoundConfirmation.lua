-- Pure confirmation validation. All calculator inputs are supplied by the
-- caller; never read active-player globals or switch the live calculator.
local M={}
function M.phaseFor(ledger,context)
    if type(ledger)~="table" or type(context)~="table"
        or type(context.seat)~="number" or type(context.turn)~="number"
        or ledger.seat~=context.seat then return nil end
    local phase=ledger.phaseLock or context.phasePreview
    if type(phase)~="table" or phase.seat~=context.seat
        or phase.turn~=context.turn then return nil end
    return phase
end

-- Deterministic, unambiguous plain-data fingerprint. The saved phase preview
-- already contains scalar snapshots; sorting keys avoids pairs() traversal order
-- making unchanged decisions look different.
function M.decisionFingerprint(value)
    local function encode(item)
        if type(item)~="table" then
            local kind=type(item)
            local valueText=tostring(item)
            return kind..":"..#valueText..":"..valueText
        end
        local keys={}
        for key in pairs(item) do
            if type(key)=="string" or type(key)=="number" then
                keys[#keys+1]=key
            end
        end
        table.sort(keys,function(a,b)
            if type(a)==type(b) then return a<b end
            return type(a)<type(b)
        end)
        local parts={"{"}
        for _,key in ipairs(keys) do
            parts[#parts+1]=encode(key)
            parts[#parts+1]=encode(item[key])
        end
        parts[#parts+1]="}"
        return table.concat(parts,"|")
    end
    return encode(value)
end

-- A Damage commit is a deliberate phase boundary: record a stable
-- fingerprint of the planned Wounds, Paralysis, and assigned enemy targets.
-- The latest preview is checked after the dialog and again after TTS
-- records its rewind point; a changed plan must not use stale counts.
function M.signature(ledger,context)
    if type(context)~="table" or context.scanAwaitingRescan
        or type(ledger)~="table" or ledger.hasPreview~=true
        or ledger.seat~=context.seat then return nil end
    local phase=M.phaseFor(ledger,context)
    if phase==nil or phase.damageResults==nil then return nil end
    local parts={tostring(ledger.seat),tostring(context.turn),tostring(ledger.previewKnockout==true),
        tostring(ledger.previewOtherWounds or 0),
        tostring(ledger.handDiscardApplied==true),
        tostring(ledger.previewUnitAssignments or 0),
        tostring(ledger.damageAssignmentsCommitted==true),
        M.decisionFingerprint(ledger.previewFortitude or {})}
    local keys,seen={},{}
    for key in pairs(ledger.preview or {}) do
        keys[#keys+1]=key
        seen[key]=true
    end
    for key in pairs(ledger.applied or {}) do
        if not seen[key] then keys[#keys+1]=key end
    end
    table.sort(keys)
    for _,key in ipairs(keys) do
        local expected=ledger.preview[key] or {}
        local applied=ledger.applied[key] or {}
        parts[#parts+1]=table.concat({key,tostring(expected.hand or 0),
            tostring(expected.discard or 0),tostring(expected.paralyse==true),
            tostring(applied.hand or 0),tostring(applied.discard or 0),
            tostring(applied.paralyse==true)},":")
        local guids,seenGUIDs={},{}
        for guid in pairs(expected.destroyed or {}) do
            guids[#guids+1]=guid seenGUIDs[guid]=true
        end
        for guid in pairs(applied.destroyed or {}) do
            if not seenGUIDs[guid] then guids[#guids+1]=guid end
        end
        table.sort(guids)
        for _,guid in ipairs(guids) do
            parts[#parts+1]=key..":"..guid..":"
                ..tostring((expected.destroyed or {})[guid])..":"
                ..tostring((applied.destroyed or {})[guid])
        end
    end
    -- Fingerprint staged physical discards so a changed selection cannot
    -- use a stale confirmation or its rewind snapshot.
    for _,guid in ipairs(ledger.previewStagedDiscards or {}) do
        parts[#parts+1]="staged:"..guid..":"
            ..tostring((ledger.playDiscardApplied or {})[guid]==true)
    end
    local targets={}
    local assignments=context.assignments or {}
    for source,target in pairs(assignments.targets or {}) do
        targets[#targets+1]=tostring(source)..":"..tostring(target)
            ..":"..tostring((assignments.explicit or {})[source]==true)
    end
    table.sort(targets)
    for _,target in ipairs(targets) do parts[#parts+1]=target end
    -- Equal Wound totals do not mean equal decisions: a different Unit can
    -- receive the same damage, or a Block/Attack option can be changed while
    -- leaving the pending consequence counts unchanged. Reject that dialog.
    do
        parts[#parts+1]="phase:"..M.decisionFingerprint({
            entries=phase.entries,sources=phase.sources,
            enemyEffects=phase.enemyEffects,joined=phase.joined,
            targets=phase.targets,explicit=phase.explicit,
            earlyGroups=phase.earlyGroups,rowBlock=phase.rowBlock,
            spentRange=phase.spentRange,damage=phase.damage,
            damageResults=phase.damageResults,attackDiscards=phase.attackDiscards,
            defenseOutcome=phase.defenseOutcome,
            rangeSourceKeys=phase.rangeSourceKeys,rangeObjectKeys=phase.rangeObjectKeys,
            defenseSourceKeys=phase.defenseSourceKeys,defenseObjectKeys=phase.defenseObjectKeys
        })
    end
    if ledger.phaseLock==nil then
        parts[#parts+1]="choices:"..M.decisionFingerprint(context.choices or {})
    end
    return table.concat(parts,"|")
end

return M
