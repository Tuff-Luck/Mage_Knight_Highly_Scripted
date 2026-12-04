package.path="src/?.lua;"..package.path
local M=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.CoopWoundDelivery")
local storage=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.WoundLedger")
local scope={index=2,seat=3,hero="Krang",city="city",round=1,day=true,initiator=1,enemies={"a"}}
local order={{seatPos=1,mage="Tovak"},{seatPos=3,mage="Krang"}}
local state={turnNumber=1,currentRound=1,dayRound=true,coopAssaultPhase="combat",
    coopAssaultType="city",coopAssaultCityGUID="city",coopAssaultInitiator=1,skipTurn={},
    coopAssaultParticipants={[2]={planningCityScope={index=2,seat=3,hero="Krang",city="city",
        round=1,day=true,initiator=1,defenders={a=true}}}}}
local active=storage.ensure(state,1,1,order)
local phase={seat=3,turn=1,entries={{guid="a",data={armour=3}}},sources={},sourceKeys={},objectKeys={},
    damageResults={},defenseOutcome={},targets={},joined={},damage={},coopPaymentVerified=true}
local plan={complete=true,scope=scope,signature="verified",ledger={seat=3,applied={},cards={},hasPreview=true,
    preview={["a:1"]={hand=2,discard=1}},playDiscardApplied={},handDiscardApplied=false}}
local function read() return plan,phase end
local busy,checkpoint,settled,closed,success=false,nil,nil,0,nil
local deps={busy=function() return busy end,setBusy=function(v) busy=v end,
    authorize=function(seat,color) return seat==3 and color=="Red" end,canRewind=function() return true end,
    startRewind=function(fn) checkpoint=fn return true end,finishRewind=function() closed=closed+1 end,
    settle=function(_,fn) settled=fn end,done=function(ok) success=ok end}
local dealt=0
deps.deal=function(seat,allocations,onCard,onDone,guard)
    assert(seat==3 and guard())
    assert(allocations[1].hand==2 and allocations[1].discard==1)
    dealt=dealt+1
    onCard("a:1","hand","w1")
    onCard("a:1","hand","w2")
    onCard("a:1","discard","w3")
    onDone(true)
end
assert(M.canOffer(state,order,3,plan,phase),"Verified draft may expose Give Wounds")
assert(not M.canOffer(state,order,1,plan,phase),"Wrong seat cannot expose Give Wounds")
phase.coopEffectObjects={unsupported=true}
assert(not M.canOffer(state,order,3,plan,phase),"Unsupported effect remains draft only")
phase.coopEffectObjects=nil
assert(not M.start(state,order,3,"Blue",read,deps))
assert(M.start(state,order,3,"Red",read,deps))
assert(busy and dealt==0 and storage.peek(state,3)==nil)
assert(not M.start(state,order,3,"Red",read,deps))
checkpoint()
local receipt=assert(storage.peek(state,3))
assert(dealt==1 and receipt.coopCommit.status=="applying" and busy)
assert(receipt.cards.w1 and receipt.cards.w2 and not receipt.cards.w3)
assert(receipt.applied["a:1"].discard==1 and receipt.coopCommit.delivered.w3.destination=="discard")
settled(true)
assert(success and not busy and closed==1 and receipt.coopCommit.status=="complete")
assert(storage.peek(state,1)==active)
assert(not M.canOffer(state,order,3,plan,phase),"Committed receipt cannot offer a second Give Wounds")
assert(not M.start(state,order,3,"Red",read,deps))
storage.clearSeat(state,3)
assert(M.start(state,order,3,"Red",read,deps))
plan.signature="changed"
checkpoint()
assert(not success and not busy and storage.peek(state,3)==nil and dealt==1)
print("Cooperative wound delivery transaction passed")

-- A Unit-only commitment uses the same rewind gate and does not draw hero
-- cards. Partial physical failure remains an applying receipt, never a new plan.
local unit={guid="u",attackKey="a:1",wounds=2,destroyed=true,absorbed=3}
plan.signature="unit-only"
plan.units={unit}
plan.ledger.preview={["a:1"]={hand=0,discard=0,destroyed={u=3}}}
plan.ledger.previewUnitAssignments=1
phase.coopUnits={consequences={unit},proof={units={u={unwounded=true}}},sources={}}
phase.coopUnitCommitPending=true
deps.preflightUnits=function(seat,units,proof)
    assert(seat==3 and units[1].guid=="u" and proof.units.u.unwounded)
    return true
end
local applied=0
deps.applyUnit=function(seat,unit,_,touched)
    assert(seat==3 and unit.destroyed)
    applied=applied+1
    touched("accessory")
    return true
end
assert(M.start(state,order,3,"Red",read,deps))
checkpoint()
local unitReceipt=assert(storage.peek(state,3))
assert(applied==1 and dealt==1 and unitReceipt.damageAssignmentsCommitted)
assert(unitReceipt.applied["a:1"].destroyed.u==3 and unitReceipt.coopCommit.unitApplied.u.destroyed)
settled(true)
assert(success and unitReceipt.coopCommit.status=="complete")
assert(storage.peek(state,1)==active)
storage.clearSeat(state,3)
deps.applyUnit=function() return false,"partial transfer" end
assert(M.start(state,order,3,"Red",read,deps))
checkpoint()
settled(true)
local failed=assert(storage.peek(state,3))
assert(not success and failed.coopCommit.uncertain and failed.coopCommit.status=="applying")
assert(not M.start(state,order,3,"Red",read,deps))
print("Unit-only delivery and partial failure protection passed")

-- Hand discard is frozen by GUID and checked across the rewind checkpoint.
storage.clearSeat(state,3)
phase.coopUnits=nil phase.coopUnitCommitPending=nil
phase.attackDiscards={"attack"}
plan.signature="knockout" plan.units={}
plan.ledger.preview={["a:1"]={hand=0,discard=0,paralyse=true}}
plan.ledger.previewUnitAssignments=0
plan.ledger.previewStagedDiscards={"attack"}
local hand={"h1","h2"}
deps.inspectHand=function(seat,color) assert(seat==3 and color=="Red") return true,hand end
deps.inspectStaged=function(seat,guids) assert(seat==3 and guids[1]=="attack") return true end
local discardCalls=0
deps.applyHand=function(seat,color,expected)
    assert(seat==3 and color=="Red" and expected[1]=="h1" and expected[2]=="h2")
    discardCalls=discardCalls+1
    return true,2,{"h1","h2"}
end
deps.applyStaged=function(seat,guids) assert(seat==3) return true,1,guids end
assert(M.start(state,order,3,"Red",read,deps))
hand={"h1","changed"}
checkpoint()
assert(not success and discardCalls==0 and storage.peek(state,3)==nil)
hand={"h1","h2"}
assert(M.start(state,order,3,"Red",read,deps))
checkpoint()
local discarded=assert(storage.peek(state,3))
assert(discardCalls==1 and discarded.handDiscardApplied and discarded.applied["a:1"].paralyse)
assert(discarded.playDiscardApplied.attack)
settled(true)
assert(success and discarded.coopCommit.status=="complete")
print("Cooperative hand and staged discard commitment passed")
