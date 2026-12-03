-- Run from repo root: lua5.2 tools/test-combat-participant-permissions.lua
package.path="src/?.lua;"..package.path
local M=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.CombatParticipants")
-- Seat and turn-order index intentionally differ.
local order={{seatPos=3,mage="Arythea"},{seatPos=1,mage="Krang"},
    {seatPos=2,mage="Goldyx"},{seatPos=5,mage="Dummy"}}
local state={turnNumber=1,coopAssaultPhase="combat",coopAssaultType="city",
    coopAssaultCityGUID="city",coopAssaultParticipants={[1]={lead=true},[2]={},[4]={}},
    skipTurn={}}
local physical={[2]={inactive=false,tokenFaceDown=true},[3]={inactive=false,tokenFaceDown=true}}
local function observe(index) return physical[index] end
local function activeEditor(color) return color=="Red" or color=="Black" end
local function offTurnEditor(color,seat) return color=="Blue" and seat==1 end
local function edit(seat,color,allow)
    return M.editorIndex(state,order,seat,color,allow,activeEditor,observe,offTurnEditor)
end
assert(edit(3,"Red",false)==1 and edit(3,"Black",false)==1)
assert(edit(3,"Blue",true)==nil and edit(3,"Grey",true)==nil)
assert(edit(1,"Blue",false)==nil and edit(1,"Blue",true)==2)
assert(edit(1,"Red",true)==nil and edit(1,"Black",true)==nil)
assert(edit(2,"Blue",true)==nil and edit(5,"Black",true)==nil)
state.skipTurn[2]=true
assert(edit(1,"Blue",true)==nil)
state.skipTurn[2]=false
assert(edit(1,"Blue",true)==nil,"Pending combat requires absence of skip marker")
state.skipTurn[2]=nil
physical[2].tokenFaceDown=false
assert(edit(1,"Blue",true)==nil)
physical[2].tokenFaceDown=true
physical[2].inactive=true
assert(edit(1,"Blue",true)==nil)
physical[2].inactive=false
local old=physical[2]
physical[2]=nil
assert(edit(1,"Blue",true)==nil)
physical[2]=old
state.preEndTurn=true
assert(edit(1,"Blue",true)==nil)
state.preEndTurn=false
state.coopCombatHandoffReady=true
assert(edit(1,"Blue",true)==nil)
state.coopCombatHandoffReady=nil
for _,kind in ipairs({"leader","dragon","horsemen","volkare"}) do
    state.coopAssaultType=kind
    assert(edit(1,"Blue",true)==nil)
end
state.coopAssaultType="city"
state.coopAssaultPhase="rewards"
assert(edit(1,"Blue",true)==nil and edit(3,"Red",false)==1)
state.coopAssaultPhase="combat"
state.coopAssaultParticipants[2]=nil
assert(edit(1,"Blue",true)==nil)
state.coopAssaultParticipants[2]={}
state.coopAssaultCityGUID=nil
assert(edit(1,"Blue",true)==nil)
state.coopAssaultCityGUID="city"
assert(edit(1,"Blue",true)==2)
-- A dummy may use a real hero name and a physical mat numbered 1..4.
state.positionMageKnight={[5]="Krang"}
assert(edit(1,"Blue",true)==nil)
state.turnNumber=2
assert(M.activeIndex(state,order,1)==nil)
print("Combat participant permissions passed")

-- Verified city assignment is a separate boundary from roster permissions.
state.positionMageKnight=nil
state.turnNumber=1
state.currentRound=2
state.dayRound=true
state.coopAssaultInitiator=1
local assigned={joined=true,primary={"a"},secondary={"b"}}
local scope=assert(M.captureCityScope(state,2,order[2],assigned))
state.coopAssaultParticipants[2].planningCityScope=scope
assigned.primary[1]="changed"
assert(scope.defenders.a and not scope.defenders.changed)
local entries={{guid="a",settled=true,data={}}, {guid="b",settled=true,data={}}}
local verified=assert(M.cityScope(state,order,2,entries))
assert(verified.index==2 and verified.seat==1 and verified.hero=="Krang" and #verified.enemies==2)
assert(edit(1,"Blue",true)==2)
assert(not M.cityScope(state,order,2,{entries[1]}))
assert(not M.cityScope(state,order,2,{entries[1],entries[2],{guid="test",settled=true,data={}}}))
entries[2].settled=false
assert(not M.cityScope(state,order,2,entries))
entries[2].settled=true entries[2].hidden=true
assert(not M.cityScope(state,order,2,entries))
entries[2].hidden=false entries[2].data.monsters={"green"}
assert(not M.cityScope(state,order,2,entries))
entries[2].data.monsters=nil
state.coopAssaultParticipants[1].planningCityScope={defenders={a=true}}
assert(not M.cityScope(state,order,2,entries))
state.coopAssaultParticipants[1].planningCityScope=nil
state.coopAssaultCityGUID="different"
assert(not M.cityScope(state,order,2,entries))
state.coopAssaultCityGUID="city"
state.preEndTurn=true
assert(not M.cityScope(state,order,2,entries))
state.preEndTurn=false
assert(M.cityScope(state,order,2,entries))
state.coopAssaultParticipants[2].planningCityScope=nil
assert(not M.cityScope(state,order,2,entries),"Old saves fail closed")
assert(not M.captureCityScope(state,2,order[2],{joined=true,primary={"a","a"}}))
print("Verified distributed city assignment scope passed")
