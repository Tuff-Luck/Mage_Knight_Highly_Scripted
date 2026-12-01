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
