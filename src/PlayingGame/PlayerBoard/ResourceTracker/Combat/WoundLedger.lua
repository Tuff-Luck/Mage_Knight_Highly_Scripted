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
function M.ensure(state,seat,activeSeat)
    if not state or not valid(seat) or not valid(activeSeat) then return nil end
    local ledger
    if seat==activeSeat then
        ledger=state.combatWoundApplication
        if type(ledger)~="table" or ledger.seat~=seat then
            -- Do not promote a planning preview to a live commitment.
            ledger=new(seat)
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
