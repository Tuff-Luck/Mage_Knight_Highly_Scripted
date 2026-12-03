-- Run from repository root: lua5.2 tools/test-planning-units.lua
package.path="src/?.lua;"..package.path
local M=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningUnits")
dofile("src/PlayingGame/PlayerBoard/Units/UnitResources.lua")
local function context() return {selections={}} end
local function entry(guid,ready,unwounded)
    return {guid=guid,ready=ready,unwounded=unwounded,unit={getName=function() return guid end}}
end
local a,b=context(),context()
local guid="484fa3"
local function state(ready,unwounded) return {units={entry(guid,ready,unwounded)},bannersByUnit={}} end
M.observe(a,state(false,true),"turn1")
assert(not a.unitActive[guid],"Already-spent Unit must not be counted")
M.observe(a,state(true,true),"turn1")
M.observe(a,state(false,true),"turn1")
local records,rows=M.evaluate(a,state(false,true),unitResourceDefinitions,true)
assert(#records==1 and records[1].resources.attack==2 and #rows[1].options==4)
a.selections[guid]={effect="unit:2"}
records=M.evaluate(a,state(false,true),unitResourceDefinitions,true)
assert(records[1].resources.block==2)
M.observe(b,state(false,true),"turn1")
assert(not b.unitActive[guid])
M.observe(a,state(false,false),"turn1")
assert(not a.unitActive[guid])
M.observe(a,state(false,true),"turn1")
assert(not a.unitActive[guid],"Healing alone does not reactivate")
M.observe(a,state(true,true),"turn1")
M.observe(a,state(false,true),"turn1")
M.observe(a,state(false,true),"turn2")
assert(not a.unitActive[guid])
assert(#M.options(unitResourceDefinitions["c10664"])==2,"Self-wounding ability excluded")
assert(#M.options(unitResourceDefinitions["84e5d3"])==2,"Paid abilities excluded")
local golem="84e5d3"
local function golemState(ready)
    local e=entry(golem,ready,true)
    e.unit.guid=golem
    e.unit.getPosition=function() return {0,1,0} end
    return {units={e},bannersByUnit={}}
end
local c=context()
M.observe(c,golemState(true),"turn1")
M.observe(c,golemState(false),"turn1")
local state=golemState(false)
local red={guid="red",getPosition=function() return {0,2,0} end,color="Red"}
local blue={guid="blue",getPosition=function() return {0,2,0} end,color="Blue"}
local physical={readyForXZ=function() return true end,manaColor=function(o) return o.color end,
    footprint=function() return {x=0,z=0,halfX=1,halfZ=1} end}
local counts,owners=M.payments(state,{red},{red},physical)
assert(counts[golem].Red==1 and owners.red==golem)
local r=M.evaluate(c,state,unitResourceDefinitions,true,counts)
assert(r[1].resources.blockFire==4)
counts=M.payments(state,{red,blue},{blue},physical)
r=M.evaluate(c,state,unitResourceDefinitions,true,counts)
assert(r[1].resources.blockFire==4,"Preserve the previous paid effect")
c.selections[golem]={effect="unit:4"}
r=M.evaluate(c,state,unitResourceDefinitions,true,counts)
assert(r[1].resources.blockIce==4)
r=M.evaluate(c,state,unitResourceDefinitions,true,{})
assert(r[1].resources.attack==2)
local goldCounts={[golem]={Gold=1}}
local fresh=context()
M.observe(fresh,golemState(true),"turn1")
M.observe(fresh,golemState(false),"turn1")
local rr,choiceRows=M.evaluate(fresh,state,unitResourceDefinitions,true,goldCounts)
assert(rr[1].resources==nil and #choiceRows[1].options==2,"Ambiguous Gold needs choice")
fresh.selections[golem]={effect="unit:3"}
rr=M.evaluate(fresh,state,unitResourceDefinitions,true,goldCounts)
assert(rr[1].resources.blockFire==4)
rr=M.evaluate(fresh,state,unitResourceDefinitions,false,goldCounts)
assert(rr[1].resources.attack==2,"Night Gold cannot pay")
assert(fresh.unitDisplayedChoices[golem]==1,"Displayed choice follows current legal payment")
local round={turnNumber=1,currentRound=2,dayRound=true}
local live=context()
M.observe(live,golemState(true),M.epoch(round,true))
M.observe(live,golemState(false),M.epoch(round,true))
round.turnNumber=2
M.observe(live,golemState(false),M.epoch(round,true))
assert(live.unitActive[golem],"Another hero's turn must not erase the live plan")
M.evaluate(live,golemState(false),unitResourceDefinitions,true,{})
assert(live.unitDisplayedChoices[golem]==1)
round.currentRound=3
M.observe(live,golemState(false),M.epoch(round,true))
assert(not live.unitActive[golem] and not next(live.unitDisplayedChoices))
print("Independent Unit observation, numeric choices and ordinary mana passed")
