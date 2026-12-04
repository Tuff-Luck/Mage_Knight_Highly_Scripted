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
print("Cooperative mana reservation passed")
