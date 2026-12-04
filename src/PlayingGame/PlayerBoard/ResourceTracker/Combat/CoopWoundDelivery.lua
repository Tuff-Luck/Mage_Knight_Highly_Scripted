-- Bounded delivery path: ordinary hero/Poison and verified Unit wounds.
-- The caller owns authorization, fresh observation and the rewind service.
-- The experimental live UI uses this same preflight; manual probes cannot commit.
local storage=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.WoundLedger")
local consequences=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.WoundConsequences")
local fingerprint=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.WoundConfirmation").decisionFingerprint
local M={}
local function copy(value)
    if type(value)~="table" then return value end
    local out={}
    for key,item in pairs(value) do out[key]=copy(item) end
    return out
end
local function pending(ledger)
    local allocations,hand,discard,changed,effects=consequences.pending(ledger)
    if changed then return nil end
    return allocations,hand+discard,effects
end
local function prepare(state,order,seat,read)
    local ok,plan,phase=pcall(read)
    if not ok or type(plan)~="table" or not plan.complete or type(phase)~="table"
        or type(plan.scope)~="table" or plan.scope.seat~=seat or phase.seat~=seat
        or phase.turn~=state.turnNumber or storage.activeSeat(state,order)==seat
        or type(plan.ledger)~="table" or type(plan.signature)~="string" then
        return nil,"Fresh verified damage plan unavailable"
    end
    -- Do not allow irreversible delivery before the corresponding physical
    -- payment and Unit transaction implementations are available.
    if next((phase.coopLinks or {}).objects or {}) or next(phase.coopEffectObjects or {})
        or phase.coopPaymentVerified~=true
        then return nil,"Special commitments deferred" end
    if fingerprint(phase.attackDiscards or {})~=fingerprint(plan.ledger.previewStagedDiscards or {}) then
        return nil,"Staged discard plan differs"
    end
    local ledger=copy(plan.ledger)
    ledger.seat=seat
    ledger.phaseLock=copy(phase)
    ledger.coopCommit={scope=copy(plan.scope),status="applying",signature=plan.signature,
        delivered={},unitApplied={},phaseSignature=fingerprint(phase)}
    local allocations,total,effects=pending(ledger)
    if not allocations then return nil,"Unsupported wound delivery" end
    local units=(phase.coopUnits or {}).consequences or {}
    if #units~=effects.unitAssignments or fingerprint(units)~=fingerprint(plan.units or {}) then
        -- The two plans can differ in ordering, but never in the decision
        -- for a particular physical Unit. Compare sorted copies.
        local expected=copy(plan.units or {})
        table.sort(expected,function(a,b) return a.guid<b.guid end)
        if #units~=effects.unitAssignments or fingerprint(units)~=fingerprint(expected) then
            return nil,"Unit consequence receipt differs"
        end
    end
    if total==0 and #units==0 and not effects.handDiscard and effects.stagedDiscardCount==0 then return nil,"No supported wound delivery" end
    if not storage.validCoopReceipt(state,order,ledger) then return nil,"Assault receipt not verified" end
    return ledger
end

-- Inert display eligibility only: start() still performs fresh authorization,
-- physical preflight and post-rewind revalidation.
function M.canOffer(state,order,seat,plan,phase)
    if not state or next(state.coopWoundQuarantine or {}) or storage.peek(state,seat) then return false end
    local candidate=prepare(state,order,seat,function() return plan,phase end)
    return candidate~=nil
end

function M.start(state,order,seat,color,read,deps)
    if next(state.coopWoundQuarantine or {}) then return false,"A damage receipt requires rewind" end
    if deps.busy() or not deps.authorize(seat,color) or not deps.canRewind() then return false,"Not authorized or busy" end
    local candidate,reason=prepare(state,order,seat,read)
    if not candidate then return false,reason end
    local manaPlan=candidate.phaseLock.coopManaPayments or {}
    local function inspectMana()
        if not next(manaPlan) then return true end
        if type(deps.inspectMana)~="function" then return false,"Mana preflight unavailable" end
        return deps.inspectMana(seat,manaPlan,true)
    end
    local inspectedMana,manaValid,manaReason=pcall(inspectMana)
    if not inspectedMana or manaValid~=true then return false,manaReason or "Mana preflight failed" end
    local unitPlan=(candidate.phaseLock.coopUnits or {}).consequences or {}
    if #unitPlan>0 then
        if type(deps.preflightUnits)~="function" or type(deps.applyUnit)~="function" then
            return false,"Unit delivery unavailable"
        end
        local ok,valid,problem=pcall(deps.preflightUnits,seat,unitPlan,candidate.phaseLock.coopUnits.proof)
        if not ok or valid~=true then return false,problem or "Unit preflight failed" end
    end
    local _,_,discardEffects=pending(candidate)
    local handGUIDs
    local function inspectDiscards(effects)
        if not effects.handDiscard and effects.stagedDiscardCount==0 then return true end
        if type(deps.inspectHand)~="function" or type(deps.applyHand)~="function"
            or type(deps.inspectStaged)~="function" or type(deps.applyStaged)~="function" then
            return false,"Discard helpers unavailable"
        end
        if effects.handDiscard then
            local ok,guids=deps.inspectHand(seat,color)
            if ok~=true or type(guids)~="table" then return false,"Hand inspection failed" end
            if handGUIDs and fingerprint(guids)~=fingerprint(handGUIDs) then return false,"Hand changed" end
            handGUIDs=copy(guids)
            for _,guid in ipairs(handGUIDs) do
                if candidate.phaseLock.objectKeys[guid] then return false,"Committed card found in hand" end
            end
        end
        for _,guid in ipairs(effects.stagedDiscards or {}) do
            if candidate.phaseLock.objectKeys[guid] then return false,"Committed card in staged discard" end
        end
        if deps.inspectStaged(seat,effects.stagedDiscards)~=true then return false,"Staged discard inspection failed" end
        return true
    end
    local inspected,valid,problem=pcall(inspectDiscards,discardEffects)
    if not inspected or valid~=true then return false,problem or "Discard preflight failed" end
    candidate.coopCommit.handGUIDs=copy(handGUIDs or {})
    local existing=storage.peek(state,seat)
    if existing and (not existing.coopCommit or existing.coopCommit.status~="applying"
        or existing.coopCommit.uncertain or existing.coopCommit.unitsStarted or existing.coopCommit.discardsStarted
        or fingerprint(existing.coopCommit.handGUIDs or {})~=fingerprint(candidate.coopCommit.handGUIDs)
        or not storage.validCoopReceipt(state,order,existing)
        or existing.coopCommit.signature~=candidate.coopCommit.signature
        or existing.coopCommit.phaseSignature~=candidate.coopCommit.phaseSignature) then
        return false,"Existing receipt cannot be replaced"
    end
    local turn=state.turnNumber
    local owner="Cooperative combat damage "..seat
    local finished=false
    deps.setBusy(true)
    local function finish(success,problem)
        if finished then return end
        finished=true
        deps.setBusy(false)
        local ok,err=pcall(deps.finishRewind,owner)
        if deps.done then deps.done(success,problem or (not ok and err or nil)) end
    end
    local function stillCurrent()
        return state.turnNumber==turn and deps.authorize(seat,color)
            and storage.peek(state,seat)==existing
    end
    local function afterRewind()
        if finished then return end
        if not stillCurrent() then finish(false,"Participant changed during rewind") return end
        local fresh,problem=prepare(state,order,seat,read)
        if not fresh or fresh.coopCommit.signature~=candidate.coopCommit.signature
            or fresh.coopCommit.phaseSignature~=candidate.coopCommit.phaseSignature then
            finish(false,problem or "Damage changed during rewind") return
        end
        local inspectedMana,manaValid,manaReason=pcall(inspectMana)
        if not inspectedMana or manaValid~=true then finish(false,manaReason or "Mana changed during rewind") return end
        local ledger=existing or fresh
        local allocations,total,effects=pending(ledger)
        if not allocations then finish(false,"Receipt changed") return end
        local inspected,valid,problem=pcall(inspectDiscards,effects)
        if not inspected or valid~=true then finish(false,problem or "Discard preflight changed") return end
        ledger.coopCommit.handGUIDs=copy(handGUIDs or {})
        if #unitPlan>0 then
            local ok,valid,problem=pcall(deps.preflightUnits,seat,unitPlan,ledger.phaseLock.coopUnits.proof)
            if not ok or valid~=true then finish(false,problem or "Unit preflight changed") return end
        end
        -- Store the receipt before the first irreversible card draw.
        state.combatWoundApplicationsBySeat=state.combatWoundApplicationsBySeat or {}
        state.combatWoundApplicationsBySeat[tostring(seat)]=ledger
        local receipt=ledger.coopCommit
        local touched={}
        local completed=false
        local function authorized()
            return not finished and state.turnNumber==turn and deps.authorize(seat,color)
                and storage.peek(state,seat)==ledger and storage.validCoopReceipt(state,order,ledger)
        end
        local function onCard(key,destination,guid)
            local expected=ledger.preview[key]
            if not expected or (destination~="hand" and destination~="discard")
                or type(guid)~="string" or guid=="" or receipt.delivered[guid] then
                receipt.uncertain=true
                error("Unexpected wound delivery acknowledgement")
            end
            local applied=ledger.applied[key] or {hand=0,discard=0}
            if (applied[destination] or 0)>=(expected[destination] or 0) then
                receipt.uncertain=true
                error("Wound delivery exceeds receipt")
            end
            ledger.applied[key]=applied
            applied[destination]=(applied[destination] or 0)+1
            receipt.delivered[guid]={key=key,destination=destination}
            if destination=="hand" then ledger.cards[guid]=true end
            touched[guid]=true
        end
        local function applyDiscards()
            local _,_,effects=pending(ledger)
            if not effects then return false,"Invalid discard receipt" end
            if not effects.handDiscard and effects.stagedDiscardCount==0 then return true end
            if not authorized() then return false,"Participant changed before discards" end
            local ok,problem=inspectDiscards(effects)
            if not ok then return false,problem end
            receipt.discardsStarted=true
            if effects.handDiscard then
                local done,count,moved,partial=deps.applyHand(seat,color,receipt.handGUIDs)
                for _,guid in ipairs(type(moved)=="table" and moved or type(partial)=="table" and partial or {}) do touched[guid]=true end
                if done~=true then return false,count end
                ledger.handDiscardApplied=true
                for _,key in ipairs(effects.paralyse) do
                    local applied=ledger.applied[key] or {hand=0,discard=0}
                    ledger.applied[key]=applied applied.paralyse=true
                end
            end
            if effects.stagedDiscardCount>0 then
                if not authorized() then return false,"Participant changed before staged discards" end
                local done,count,moved,partial=deps.applyStaged(seat,effects.stagedDiscards)
                for _,guid in ipairs(type(moved)=="table" and moved or type(partial)=="table" and partial or {}) do
                    touched[guid]=true ledger.playDiscardApplied[guid]=true
                end
                if done~=true then return false,count end
                for _,guid in ipairs(effects.stagedDiscards) do
                    if not ledger.playDiscardApplied[guid] then return false,"Missing staged discard acknowledgment" end
                end
            end
            return true
        end
        local function applyUnits()
            if #unitPlan==0 then return true end
            if not authorized() then return false,"Participant changed" end
            local valid,problem=deps.preflightUnits(seat,unitPlan,ledger.phaseLock.coopUnits.proof)
            if not valid then return false,problem end
            receipt.unitsStarted=true
            -- Place ordinary wounds before destruction schedules compaction.
            local ordered=copy(unitPlan)
            table.sort(ordered,function(a,b)
                if a.destroyed~=b.destroyed then return not a.destroyed end
                return a.guid<b.guid
            end)
            for _,unit in ipairs(ordered) do
                if not authorized() then return false,"Unit delivery authorization changed" end
                if receipt.unitApplied[unit.guid] then return false,"Duplicate Unit commitment" end
                local ok,transferred=deps.applyUnit(seat,unit,ledger.phaseLock.coopUnits.proof,
                    function(guid) touched[guid]=true end)
                if ok~=true then return false,transferred end
                receipt.unitApplied[unit.guid]=copy(unit)
                if unit.destroyed then
                    local applied=ledger.applied[unit.attackKey] or {hand=0,discard=0}
                    ledger.applied[unit.attackKey]=applied
                    applied.destroyed=applied.destroyed or {}
                    applied.destroyed[unit.guid]=unit.absorbed or 0
                end
            end
            ledger.damageAssignmentsCommitted=true
            return true
        end
        local function onDone(success,problem)
            if completed or finished then return end
            completed=true
            local _,remaining=pending(ledger)
            if success and remaining==0 then
                local ok,valid,reason=pcall(applyDiscards)
                if ok and valid==true then ok,valid,reason=pcall(applyUnits) end
                if not ok or valid~=true then
                    success=false problem=ok and reason or valid
                    if receipt.unitsStarted or receipt.discardsStarted then receipt.uncertain=true end
                end
            end
            local _,remainingAfter,remainingEffects=pending(ledger)
            local function settled(ok)
                if success and next(manaPlan) then
                    local checked,valid,reason=pcall(deps.inspectMana,seat,manaPlan,false)
                    if not checked or valid~=true then
                        success=false problem=reason or "Committed mana moved during delivery"
                        receipt.uncertain=true
                    end
                end
                if success and ok and remainingAfter==0 and remainingEffects
                    and not remainingEffects.handDiscard and remainingEffects.stagedDiscardCount==0
                    and not remainingEffects.unitCommitPending and remainingEffects.destroyCount==0
                    and not receipt.uncertain and authorized() then
                    receipt.status="complete"
                    finish(true)
                else
                    if not ok or remainingAfter==nil then receipt.uncertain=true end
                    finish(false,problem or "Wounds incomplete or unsettled")
                end
            end
            local ok,err=pcall(deps.settle,touched,settled)
            if not ok then receipt.uncertain=true finish(false,err) end
        end
        if total==0 then onDone(true) return end
        local ok,err=pcall(deps.deal,seat,allocations,onCard,onDone,authorized)
        if not ok then receipt.uncertain=true onDone(false,err) end
    end
    local ok,started=pcall(deps.startRewind,afterRewind,owner,function() finish(false,"Rewind snapshot failed") end)
    if not ok or started~=true then finish(false,"Could not start rewind transaction") return false end
    return true
end
return M
