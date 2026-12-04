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
assert(not M.start(state,order,3,"Red",read,deps))
storage.clearSeat(state,3)
assert(M.start(state,order,3,"Red",read,deps))
plan.signature="changed"
checkpoint()
assert(not success and not busy and storage.peek(state,3)==nil and dealt==1)
print("Cooperative wound delivery transaction passed")
