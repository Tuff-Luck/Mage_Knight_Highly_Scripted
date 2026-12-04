-- Storage only: does not authorize a participant or begin a transaction.
-- The active turn keeps its original save field; other seats are independent.
local M={}
local function valid(seat)
    return type(seat)=="number" and seat%1==0 and seat>=1 and seat<=4
end
function M.activeSeat(state,order)
    local player=state and order and order[state.turnNumber]
    return player and player.seatPos or nil
end
function M.peek(state,seat)
    if not state or not valid(seat) then return nil end
    local ledger=state.combatWoundApplication
    if type(ledger)=="table" and ledger.seat==seat then return ledger end
    local others=state.combatWoundApplicationsBySeat
    if type(others)~="table" then return nil end
    ledger=others[tostring(seat)]
    if type(ledger)=="table" and ledger.seat==seat then return ledger end
    return nil
end
-- The confirmed transaction owns an exact ledger, not just a seat number.
-- For now this deliberately authorizes only the active seat. A future co-op
-- authorization policy can replace that gate without reselecting the ledger.
function M.matchesActiveTransaction(state,order,transaction)
    if type(transaction)~="table" or not state or not valid(transaction.seat)
        or type(transaction.ledger)~="table" then return false end
    return transaction.turn==state.turnNumber
        and require("PlayingGame.PlayerBoard.ResourceTracker.Combat.CombatParticipants").activeIndex(
            state,order,transaction.seat)~=nil
        and M.peek(state,transaction.seat)==transaction.ledger
end
local function new(seat)
    return {seat=seat,applied={},cards={},preview={},hasPreview=false,
        playDiscardApplied={},handDiscardApplied=false}
end
-- Only a real, explicitly recorded cooperative transaction may cross turns.
-- A planning snapshot (including a reversible defence lock) is never a
-- production phase. No caller is enabled to create this receipt yet.
local function coopReceiptMatches(state,order,ledger)
    local receipt=type(ledger)=="table" and ledger.coopCommit
    local scope=type(receipt)=="table" and receipt.scope
    local lock=type(ledger)=="table" and ledger.phaseLock
    if type(scope)~="table" or (receipt.status~="applying" and receipt.status~="complete")
        or state.coopAssaultPhase~="combat" or state.coopAssaultType~="city"
        or scope.city~=state.coopAssaultCityGUID or scope.round~=state.currentRound
        or scope.day~=state.dayRound or scope.initiator~=state.coopAssaultInitiator
        or not valid(scope.seat) or ledger.seat~=scope.seat
        or type(scope.index)~="number" or type(scope.enemies)~="table"
        or type(lock)~="table" or lock.seat~=scope.seat or ledger.hasPreview~=true
        or (receipt.status=="complete" and lock.coopUnitCommitPending==true
            and ledger.damageAssignmentsCommitted~=true)
        or type(lock.entries)~="table" or type(lock.sources)~="table"
        or type(lock.sourceKeys)~="table" or type(lock.objectKeys)~="table"
        or type(lock.damageResults)~="table" or type(lock.defenseOutcome)~="table"
        or type(lock.targets)~="table" or type(lock.joined)~="table"
        or type(lock.damage)~="table" or type(ledger.preview)~="table" then return false end
    local hero=order and order[scope.index]
    local participant=state.coopAssaultParticipants and state.coopAssaultParticipants[scope.index]
    local saved=type(participant)=="table" and participant.planningCityScope
    local dummy=state.positionMageKnight and state.positionMageKnight[5]
    if not hero or hero.seatPos~=scope.seat or hero.mage~=scope.hero
        or hero.mage=="Dummy" or hero.mage==dummy
        or hero.dropoutState=="pending" or hero.dropoutState=="dropped"
        or type(saved)~="table" or saved.index~=scope.index or saved.seat~=scope.seat
        or saved.hero~=scope.hero or saved.city~=scope.city or saved.round~=scope.round
        or saved.day~=scope.day or saved.initiator~=scope.initiator
        or type(saved.defenders)~="table" then return false end
    local expected,actual={},{}
    for _,guid in ipairs(scope.enemies) do
        if type(guid)~="string" or expected[guid] or saved.defenders[guid]~=true then return false end
        expected[guid]=true
    end
    if next(expected)==nil then return false end
    for guid in pairs(saved.defenders) do if not expected[guid] then return false end end
    for _,entry in ipairs(lock.entries) do
        if not expected[entry.guid] or actual[entry.guid] or entry.preview or entry.attackOnly
            or entry.bossType or not entry.data or entry.data.monsters or entry.data.trap then return false end
        actual[entry.guid]=true
    end
    for guid in pairs(expected) do if not actual[guid] then return false end end
    for index,other in pairs(state.coopAssaultParticipants) do
        local otherScope=type(other)=="table" and other.planningCityScope
        if index~=scope.index and type(otherScope)=="table" then
            for guid in pairs(otherScope.defenders or {}) do if expected[guid] then return false end end
        end
    end
    return true
end

function M.validCoopReceipt(state,order,ledger)
    return state~=nil and coopReceiptMatches(state,order,ledger)
end

local function quarantine(state,ledger)
    if type(ledger)~="table" or type(ledger.coopCommit)~="table" then return end
    -- Keep the entire saved receipt, including physical GUIDs and mana.
    -- Never convert a damaged receipt into a new empty damage transaction.
    state.coopWoundQuarantine=state.coopWoundQuarantine or {}
    state.coopWoundQuarantine[tostring(ledger.seat)]=ledger
end

local function promote(state,order,ledger)
    if not coopReceiptMatches(state,order,ledger) then quarantine(state,ledger) return nil end
    local scope=ledger.coopCommit.scope
    -- The turn engine sets the skip marker BEFORE changing turnNumber.
    if state.turnNumber~=scope.index or not state.skipTurn or state.skipTurn[scope.index]~=true then
        quarantine(state,ledger) return nil
    end
    ledger.phaseLock.turn=state.turnNumber
    return ledger
end

-- Run at startOfTurn, after the turn index has changed. Keep receipts for
-- still-pending participants and promote the incoming participant's exact
-- ledger (including applied cards and partial consequence flags).
function M.advanceTurn(state,order)
    if not state then return end
    local active=M.activeSeat(state,order)
    local previous=state.combatWoundApplication
    local others=state.combatWoundApplicationsBySeat
    local incoming
    local retained={}
    if type(others)=="table" then
        for key,ledger in pairs(others) do
            if type(ledger)=="table" and key==tostring(ledger.seat)
                and coopReceiptMatches(state,order,ledger) then
                local index=ledger.coopCommit.scope.index
                if ledger.seat==active then incoming=promote(state,order,ledger)
                elseif state.skipTurn and state.skipTurn[index]==nil then retained[key]=ledger
                else quarantine(state,ledger) end
            else quarantine(state,ledger) end
        end
    end
    -- Idempotent even when ensure() has promoted the receipt during the
    -- incoming UI refresh, before startOfTurn runs.
    if not incoming and type(previous)=="table" and previous.seat==active then
        incoming=promote(state,order,previous)
    end
    state.combatWoundApplication=incoming
    state.combatWoundApplicationsBySeat=next(retained) and retained or nil
    return incoming
end

function M.clearCoop(state)
    if not state then return end
    local active=state.combatWoundApplication
    if type(active)=="table" and active.coopCommit~=nil then state.combatWoundApplication=nil end
    local others=state.combatWoundApplicationsBySeat
    if type(others)=="table" then
        for key,ledger in pairs(others) do
            if type(ledger)=="table" and ledger.coopCommit~=nil then others[key]=nil end
        end
        if next(others)==nil then state.combatWoundApplicationsBySeat=nil end
    end
end

function M.ensure(state,seat,activeSeat,order)
    if not state or not valid(seat) or not valid(activeSeat) then return nil end
    if state.coopWoundQuarantine and state.coopWoundQuarantine[tostring(seat)] then return nil end
    local ledger
    if seat==activeSeat then
        ledger=state.combatWoundApplication
        if type(ledger)~="table" or ledger.seat~=seat then
            local others=state.combatWoundApplicationsBySeat
            local pending=type(others)=="table" and others[tostring(seat)] or nil
            -- Do not promote ordinary planning previews. Only a matching
            -- production-shaped transaction may survive activation.
            ledger=order and promote(state,order,pending)
            if pending and pending.coopCommit and not ledger then
                quarantine(state,pending)
                return nil
            end
            ledger=ledger or new(seat)
            state.combatWoundApplication=ledger
        end
        local others=state.combatWoundApplicationsBySeat
        if type(others)=="table" then others[tostring(seat)]=nil end
    else
        if type(state.combatWoundApplication)=="table"
            and state.combatWoundApplication.seat==seat then return nil end
        local others=state.combatWoundApplicationsBySeat
        if type(others)~="table" then others={} state.combatWoundApplicationsBySeat=others end
        ledger=others[tostring(seat)]
        if type(ledger)~="table" or ledger.seat~=seat then
            ledger=new(seat)
            others[tostring(seat)]=ledger
        end
    end
    ledger.applied=ledger.applied or {}
    ledger.cards=ledger.cards or {}
    ledger.preview=ledger.preview or {}
    ledger.playDiscardApplied=ledger.playDiscardApplied or {}
    if ledger.handDiscardApplied==nil then ledger.handDiscardApplied=false end
    return ledger
end
function M.clearSeat(state,seat)
    if not state or not valid(seat) then return end
    if type(state.combatWoundApplication)=="table" and state.combatWoundApplication.seat==seat then
        state.combatWoundApplication=nil
    end
    local others=state.combatWoundApplicationsBySeat
    if type(others)=="table" then
        others[tostring(seat)]=nil
        if next(others)==nil then state.combatWoundApplicationsBySeat=nil end
    end
end
function M.clearTurn(state)
    if not state then return end
    state.combatWoundApplication=nil
    state.combatWoundApplicationsBySeat=nil
end
return M
