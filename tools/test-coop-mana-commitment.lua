package.path="src/?.lua;"..package.path
local M=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.CoopManaCommitment")
local mana={guid="m",type="Dice",color="Red"}
local card={guid="c",type="Card"}
local result={manaEvaluated=true,manaAssigned={m="c"},coopManaDay=true,
    coopManaObservation={m={color="Red",kind="Dice"}},
    observed={{guid="c",posture="upright",powered=true,resources={block=4}}}}
local map=assert(M.describe(result))
local snapshot={objectKeys={c=true},sourceKeys={c=true}}
assert(M.validate(map,result,snapshot,function() return {cardType="Starting",color="Red",resourceKey="r"} end,
    function() return {normal={block=2},powered={block=4}} end))
local state={combatWoundApplicationsBySeat={["3"]={seat=3,coopCommit={status="applying"},
    phaseLock={coopManaPayments=map}}}}
local free,own=M.partition(state,1,{mana,card})
assert(#free==1 and free[1]==card and #own==0)
free,own=M.partition(state,3,{mana,card})
assert(#free==1 and #own==1 and own[1]==mana)
local objects={mana,card}
local deps={objects=function(seat) assert(seat==3) return objects end,ready=function() return true end,
    color=function(o) return o.color end,posture=function() return "upright" end,
    overlaps=function() return true end}
assert(M.liveCheck(state,3,map,deps,true))
assert(M.cleanupAllowed(state,3,"m"))
assert(not M.cleanupAllowed(state,1,"m"))
assert(not M.cleanupAllowed(state,nil,"m"))
assert(M.cleanupAllowed(state,1,"unreserved"))
assert(not M.checkCleanup(state,3,deps),"Applying receipt blocks cleanup")
state.combatWoundApplicationsBySeat["3"].coopCommit.status="complete"
assert(M.checkCleanup(state,3,deps))
state.currentRound=2
state.manaClaimHeldDice={m={round=2,seatPos=3}}
assert(not M.checkCleanup(state,3,deps),"Mana Claim cannot retain committed mana")
state.manaClaimHeldDice=nil
state.coopWoundQuarantine={["3"]=state.combatWoundApplicationsBySeat["3"]}
assert(not M.cleanupAllowed(state,3,"m"),"Quarantined mana cannot be consumed")
assert(not M.checkCleanup(state,1,deps),"Quarantine blocks cleanup even for another seat")
state.coopWoundQuarantine=nil
mana.color="Blue"
assert(not M.liveCheck(state,3,map,deps,false))
mana.color="Red"
objects={card}
assert(not M.liveCheck(state,3,map,deps,false))
assert(not M.checkCleanup(state,3,deps),"Missing payment blocks post-checkpoint cleanup")
assert(M.reserved(state,"m").owner=="c")
state.combatWoundApplicationsBySeat=nil
assert(not M.reserved(state,"m"))
-- Saved deferred Source queue survives retirement of the damage ledger.
local queueState={coopAssaultDice={"m","m","n"}}
assert(M.heldForReturn(queueState,"m"))
assert(M.enqueueDie(queueState,"m") and #queueState.coopAssaultDice==3)
assert(M.enqueueDie(queueState,"p") and #queueState.coopAssaultDice==4)
free,own=M.partition(queueState,3,{mana,card})
assert(#free==1 and free[1]==card and #own==0)
assert(not M.cleanupAllowed(queueState,3,"m"))
local calls={}
assert(M.flushDice(queueState,function(guid)
    assert(queueState.coopAssaultDiceReturning==guid)
    calls[#calls+1]=guid
    return true
end))
assert(table.concat(calls,",")=="m,n,p","Legacy duplicates return once")
assert(M.heldForReturn(queueState,"m"),"Dispatch alone does not release payment")
assert(M.heldForReturn(queueState,"n"))
assert(not M.sourceArrivalsReady(queueState,function(guid) return guid=="m" end))
assert(not M.heldForReturn(queueState,"m"))
assert(M.heldForReturn(queueState,"n"))
assert(M.flushDice(queueState,function() error("empty queue must not dispatch") end))
assert(M.sourceArrivalsReady(queueState,function() return true end))
assert(not M.heldForReturn(queueState,"n"))
assert(queueState.coopSourceArrivals==nil)
queueState.coopAssaultDice={"m","n"}
assert(not M.flushDice(queueState,function(guid)
    if guid=="m" then return true end
    error("ambiguous physical dispatch")
end))
assert(#queueState.coopAssaultDice==1 and queueState.coopAssaultDice[1]=="n")
assert(queueState.coopAssaultDiceReturning=="n")
assert(not M.sourceArrivalsReady(queueState,function() return true end),"Interrupted dispatch cannot be acknowledged by observation")
assert(not M.flushDice(queueState,function() error("interrupted dispatch must not repeat") end))
local cleanupState={combatWoundApplication={seat=3,coopCommit={status="complete"},
    phaseLock={coopManaPayments={m={kind="Dice"},crystal={kind="Figurine"}}}},coopAssaultDice={"m"}}
local physicalObjects={m={type="Dice",resting=true},crystal={type="Figurine",resting=true},
    skill={type="Tile",resting=false},unrelated={resting=false}}
local function lookup(guid) return physicalObjects[guid] end
assert(not M.cleanupSettled(cleanupState,3,{skill=true},lookup),"Loose committed crystal blocks cleanup")
physicalObjects.crystal=nil
assert(not M.cleanupSettled(cleanupState,3,{skill=true},lookup),"Moving Skill blocks cleanup")
physicalObjects.skill.resting=true
physicalObjects.skill.isSmoothMoving=function() return true end
assert(not M.cleanupSettled(cleanupState,3,{skill=true},lookup),"Smooth movement blocks cleanup")
physicalObjects.skill.isSmoothMoving=function() return false end
assert(M.cleanupSettled(cleanupState,3,{skill=true},lookup),"Unrelated motion does not block")
cleanupState.coopAssaultDice={}
assert(not M.cleanupSettled(cleanupState,3,{skill=true},lookup),"Unqueued die blocks cleanup")
print("Cooperative mana reservation, Source queue and physical cleanup passed")

-- A mirror claim is not an independent physical payment until the real
-- Source identity and its sibling copies have been retired.
local sourceState={turnNumber=1,currentRound=2,manaSource={{manaDie="real"}},
    manaMirror={m="real",other="real"}}
local order={{seatPos=1},{seatPos=3}}
assert(not M.sourcePaymentReady(sourceState,3,"m"))
assert(not M.sourcePaymentReady(sourceState,3,"real"))
assert(M.recordSourceUse(sourceState,order,3,"m","real"))
assert(not order[1].whoNeedsMagicSourceDieUsed and order[2].whoNeedsMagicSourceDieUsed)
assert(order[2].whoNeedsMagicPendingSourceRound==2)
sourceState.manaMirror.m=nil
assert(not M.sourcePaymentReady(sourceState,3,"m"),"Sibling mirror still published")
sourceState.manaSource={}
sourceState.manaMirror={}
assert(M.sourcePaymentReady(sourceState,3,"m"))
assert(not M.sourcePaymentReady(sourceState,1,"m"))
assert(M.recordSourceUse(sourceState,order,1,"other","real"))
assert(not M.sourcePaymentReady(sourceState,3,"m"),"Duplicate real identity")
sourceState.sourceDiceSpentByGUID.other=nil
M.beginSourceUseTurn(sourceState,order[2])
assert(order[2].whoNeedsMagicSourceDieUsed and not order[2].whoNeedsMagicPendingSourceRound)
M.beginSourceUseTurn(sourceState,order[2])
assert(not order[2].whoNeedsMagicSourceDieUsed)
assert(M.sourcePaymentReady(sourceState,3,"ordinary"),"Non-Source dice unaffected")
print("Shared Source ownership and alias preflight passed")
