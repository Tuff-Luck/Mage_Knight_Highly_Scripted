-- Bounded delivery path: ordinary hero/Poison and verified Unit wounds.
-- The caller owns authorization, fresh observation and the rewind service.
-- Not connected to a public UI until the end-to-end preflight is validated.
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
    if changed or effects.handDiscard or effects.stagedDiscardCount>0 then return nil end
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
        or next(phase.coopManaPayments or {}) or phase.coopPaymentVerified~=true
        or #(phase.attackDiscards or {})>0 then return nil,"Special commitments deferred" end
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
    if total==0 and #units==0 then return nil,"No supported wound delivery" end
    if not storage.validCoopReceipt(state,order,ledger) then return nil,"Assault receipt not verified" end
    return ledger
end

function M.start(state,order,seat,color,read,deps)
    if deps.busy() or not deps.authorize(seat,color) or not deps.canRewind() then return false,"Not authorized or busy" end
    local candidate,reason=prepare(state,order,seat,read)
    if not candidate then return false,reason end
    local unitPlan=(candidate.phaseLock.coopUnits or {}).consequences or {}
    if #unitPlan>0 then
        if type(deps.preflightUnits)~="function" or type(deps.applyUnit)~="function" then
            return false,"Unit delivery unavailable"
        end
        local ok,valid,problem=pcall(deps.preflightUnits,seat,unitPlan,candidate.phaseLock.coopUnits.proof)
        if not ok or valid~=true then return false,problem or "Unit preflight failed" end
    end
    local existing=storage.peek(state,seat)
    if existing and (not existing.coopCommit or existing.coopCommit.status~="applying"
        or existing.coopCommit.uncertain or existing.coopCommit.unitsStarted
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
        local ledger=existing or fresh
        local allocations,total,effects=pending(ledger)
        if not allocations then finish(false,"Receipt changed") return end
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
                local ok,valid,reason=pcall(applyUnits)
                if not ok or valid~=true then
                    success=false problem=ok and reason or valid
                    if receipt.unitsStarted then receipt.uncertain=true end
                end
            end
            local _,remainingAfter,remainingEffects=pending(ledger)
            local function settled(ok)
                if success and ok and remainingAfter==0 and remainingEffects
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
