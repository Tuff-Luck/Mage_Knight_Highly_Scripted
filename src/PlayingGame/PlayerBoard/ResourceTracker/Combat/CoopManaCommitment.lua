-- Ordinary direct physical mana reservations. The saved cooperative receipt
-- owns a token until normal combat cleanup; never reassign it by overlap.
local M={}
local storage=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.WoundLedger")
local payment=require("PlayingGame.PlayerBoard.ResourceTracker.Scanning.ManaPayments")
local function receipts(state)
    local out={}
    if not state then return out end
    if state.combatWoundApplication then out[#out+1]=state.combatWoundApplication end
    for _,ledger in pairs(state.combatWoundApplicationsBySeat or {}) do out[#out+1]=ledger end
    for _,ledger in pairs(state.coopWoundQuarantine or {}) do out[#out+1]=ledger end
    return out
end
function M.reserved(state,guid)
    for _,ledger in ipairs(receipts(state)) do
        local map=ledger.coopCommit and ledger.phaseLock and ledger.phaseLock.coopManaPayments
        if map and map[guid] then return map[guid],ledger.seat end
    end
    return nil
end
-- Normal cleanup may consume the active participant's own payment, but
-- must never touch a different participant's or quarantined payment.
-- The deferred Source queue is saved as a list for compatibility with
-- existing co-op saves. Its entries are unavailable even after the original
-- participant's wound ledger is retired at the next turn.
function M.heldForReturn(state,guid)
    if state and (state.coopSourceArrivals or {})[guid] then return true end
    for _,queued in ipairs(state and state.coopAssaultDice or {}) do
        if queued==guid then return true end
    end
    return false
end
function M.enqueueDie(state,guid)
    if type(guid)~="string" then return false end
    if M.heldForReturn(state,guid) then return true end
    state.coopAssaultDice=state.coopAssaultDice or {}
    state.coopAssaultDice[#state.coopAssaultDice+1]=guid
    return true
end
-- Persist the ambiguous dispatch marker BEFORE moving a die. On an error
-- or reload of an interrupted dispatch, never blindly randomize it again.
function M.flushDice(state,dispatch)
    if state.coopAssaultDiceReturning then
        return false,"A cooperative Source die return was interrupted. Use Rewind Time."
    end
    local queue=state.coopAssaultDice or {}
    while #queue>0 do
        local guid=queue[1]
        state.coopAssaultDiceReturning=guid
        state.coopSourceArrivals=state.coopSourceArrivals or {}
        state.coopSourceArrivals[guid]=true
        local ok,returned,reason=pcall(dispatch,guid)
        if not ok or returned~=true then
            return false,"Cooperative Source die "..tostring(guid).." was not safely returned: "..tostring(ok and reason or returned)..". Use Rewind Time."
        end
        for i=#queue,1,-1 do if queue[i]==guid then table.remove(queue,i) end end
        state.coopAssaultDiceReturning=nil
    end
    state.coopAssaultDice={}
    return true
end
-- A dispatched die is still unavailable until the real Source confirms its
-- physical GUID and settled state. Reload may observe it, never reroll it.
function M.sourceArrivalsReady(state,settled)
    if not state then return true end
    if state.coopAssaultDiceReturning then return false end
    local arrivals=state.coopSourceArrivals
    if not arrivals then return true end
    for guid in pairs(arrivals) do
        if settled(guid) then arrivals[guid]=nil end
    end
    if next(arrivals) then return false end
    state.coopSourceArrivals=nil
    return true
end
function M.cleanupAllowed(state,seat,guid)
    if M.heldForReturn(state,guid) then return false end
    local record,owner=M.reserved(state,guid)
    if not record then return true end
    if owner~=seat or seat==nil then return false end
    local quarantine=state and state.coopWoundQuarantine or {}
    for _,ledger in pairs(quarantine) do
        local map=ledger.coopCommit and ledger.phaseLock and ledger.phaseLock.coopManaPayments
        if map and map[guid] then return false end
    end
    return true
end
function M.partition(state,seat,objects)
    local free,owned={},{}
    for _,obj in ipairs(objects or {}) do
        local record,owner=M.reserved(state,obj.guid)
        if not M.heldForReturn(state,obj.guid) then
            if not record then free[#free+1]=obj
            elseif owner==seat then owned[#owned+1]=obj end
        end
    end
    return free,owned
end
function M.observe(objects,physical)
    local out={}
    for _,obj in ipairs(objects or {}) do
        if physical.readyForXZ(obj) then
            local color=physical.manaColor(obj)
            if color then out[obj.guid]={color=color,kind=obj.type} end
        end
    end
    return out
end
function M.describe(result)
    local map={}
    if result.manaEvaluated~=true or result.manaDeferred or result.unitManaDeferred then
        return nil,"Mana observation incomplete"
    end
    if next(result.unitManaOwners or {}) then return nil,"Unit payment deferred" end
    for guid,owner in pairs(result.manaAssigned or {}) do
        local observed=(result.coopManaObservation or {})[guid]
        if not observed or type(owner)~="string" or type(observed.color)~="string" then
            return nil,"Mana identity unavailable"
        end
        map[guid]={owner=owner,color=observed.color,kind=observed.kind}
    end
    return map
end
function M.validate(map,result,snapshot,cardData,ruleOf)
    local records,paid={},{}
    for _,r in ipairs(result.observed or {}) do records[r.guid]=r end
    for guid,entry in pairs(map) do
        local owner=entry.owner
        local r=records[owner]
        local data=cardData(owner)
        local rule=data and ruleOf(data.resourceKey)
        if not r or r.posture~="upright" or not r.powered or r.linkedBy or r.enemyEffect
            or not data or (data.cardType~="Starting" and data.cardType~="Advanced Action")
            or not rule or not snapshot.objectKeys[owner] or paid[owner]
            or not snapshot.sourceKeys[owner] then return false,"Only one direct mana per committed ordinary source is supported" end
        for key in pairs(rule) do
            if not ({normal=true,powered=true,normalChoices=true,poweredChoices=true})[key] then
                return false,"Special mana rule deferred"
            end
        end
        local matched=false
        local colors=type(data.color)=="string" and {data.color} or data.color or {}
        for _,color in ipairs(colors) do
            if payment.basicPayment(entry.color,color,result.coopManaDay==true) then matched=true end
        end
        if not matched then return false,"Printed mana colour differs" end
        paid[owner]=guid
    end
    return true
end
-- Require actual unfiltered membership of the correct play zone. A moved
-- token remains reserved globally; it must be restored before cleanup.
function M.liveCheck(state,seat,map,deps,requireOwner)
    if not next(map or {}) then return true end
    local objects=deps.objects(seat)
    if type(objects)~="table" then return false,"Play zone unavailable for mana" end
    local byGUID={}
    for _,obj in ipairs(objects) do byGUID[obj.guid]=obj end
    for guid,record in pairs(map) do
        local obj=byGUID[guid]
        if M.heldForReturn(state,guid) then return false,"Mana already awaits Source return" end
        local existing,owner=M.reserved(state,guid)
        if existing and (owner~=seat or existing.owner~=record.owner or existing.color~=record.color) then
            return false,"Mana belongs to another commitment"
        end
        local claim=state and state.manaClaimHeldDice and state.manaClaimHeldDice[guid]
        if claim and claim.round==state.currentRound then
            return false,"Committed mana is already held by Mana Claim"
        end
        if not obj or not deps.ready(obj) or deps.color(obj)~=record.color or obj.type~=record.kind then
            return false,"Restore committed mana "..guid.." to its original play area and colour"
        end
        if requireOwner then
            local card=byGUID[record.owner]
            if not card or not deps.ready(card) or card.is_face_down==true
                or deps.posture(card)~="upright" or not deps.overlaps(obj,card) then
                return false,"Committed mana is no longer on its card"
            end
        end
    end
    return true
end
-- Recheck the exact active receipt after the asynchronous rewind checkpoint,
-- without re-running the ordinary soft two-click End Turn warning.
function M.checkCleanup(state,seat,deps)
    if next(state and state.coopWoundQuarantine or {}) then
        return false,"A cooperative damage receipt could not be safely restored. Use Rewind Time."
    end
    local ledger=storage.peek(state,seat)
    if not ledger or not ledger.coopCommit then return true end
    if ledger.coopCommit.status~="complete" then
        return false,"Cooperative damage is incomplete. Use Rewind Time."
    end
    return M.liveCheck(state,seat,ledger.phaseLock and ledger.phaseLock.coopManaPayments,
        deps or M.liveDeps(),false)
end
-- Observe only the saved cleanup objects, not another player's board.
-- A disappeared ordinary object may have merged into a deck or bag; a
-- committed die must instead exist in the deferred Source queue, and a
-- committed non-die payment must no longer exist as a loose object.
function M.cleanupSettled(state,seat,pending,lookup)
    local ledger=storage.peek(state,seat)
    local payments=ledger and ledger.coopCommit and ledger.phaseLock
        and ledger.phaseLock.coopManaPayments or {}
    for guid,record in pairs(payments) do
        local obj=lookup(guid)
        if record.kind=="Dice" then
            if not obj or obj.type~="Dice" or not M.heldForReturn(state,guid) then
                return false,"Committed die not queued: "..guid
            end
        elseif obj then return false,"Committed mana still loose: "..guid end
    end
    for guid in pairs(pending or {}) do
        local obj=lookup(guid)
        if obj and (obj.spawning==true or obj.resting~=true
            or (obj.held_by_color~=nil and obj.held_by_color~="")
            or (obj.isSmoothMoving and obj.isSmoothMoving())) then
            return false,"Cleanup object still moving: "..guid
        end
    end
    return true
end
function M.liveDeps()
    local physical=require("PlayingGame.PlayerBoard.ResourceTracker.Scanning.PhysicalObjects")
    return {
        objects=function(seat)
            local zone=playerPlayAreas and getObjectFromGUID(playerPlayAreas[seat])
            if not zone then return nil end
            local ok,objects=pcall(zone.getObjects,true)
            if not ok then ok,objects=pcall(zone.getObjects) end
            return ok and objects or nil
        end,
        ready=physical.readyForXZ,color=physical.manaColor,posture=physical.cardPosture,
        overlaps=function(mana,card)
            return payment.bestManaCard(mana,{card},{[card.guid]=physical.footprint(card)},function() return true end)==card
        end
    }
end
return M
