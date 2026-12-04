-- Run from repo root: lua5.2 tools/test-wound-ledger-seat-ownership.lua
package.path="src/?.lua;"..package.path
local M=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.WoundLedger")
local s={turnNumber=1}
local order={{seatPos=2},{seatPos=4}}
assert(M.activeSeat(s,order)==2)
assert(M.peek(s,2)==nil and s.combatWoundApplicationsBySeat==nil)
local live=M.ensure(s,2,2)
assert(live==s.combatWoundApplication and s.combatWoundApplicationsBySeat==nil)
live.applied["enemy:1"]={hand=1}
live.cards.wound=true
live.phaseLock={turn=1,seat=2}
local other=M.ensure(s,4,2)
other.applied["enemy:1"]={hand=3}
other.cards.otherWound=true
assert(M.peek(s,2)==live and M.peek(s,4)==other)
assert(live.applied["enemy:1"].hand==1 and not live.cards.otherWound)
assert(other~=live and s.combatWoundApplicationsBySeat["4"]==other)
assert(M.ensure(s,4,2)==other and M.ensure(s,2,2)==live)
local transaction={seat=2,turn=1,ledger=live}
assert(M.matchesActiveTransaction(s,order,transaction))
order[1].mage="Dummy"
assert(not M.matchesActiveTransaction(s,order,transaction))
order[1].mage=nil
assert(not M.matchesActiveTransaction(s,order,{seat=4,turn=1,ledger=other}))
assert(not M.matchesActiveTransaction(s,order,{seat=2,turn=2,ledger=live}))
assert(not M.matchesActiveTransaction(s,order,{seat=2,turn=1,ledger=other}))
assert(not M.matchesActiveTransaction(s,order,{seat=2,turn=1}))
s.turnNumber=2
assert(not M.matchesActiveTransaction(s,order,transaction))
s.turnNumber=1
assert(M.ensure(s,5,2)==nil and M.ensure(s,1,nil)==nil)
M.clearSeat(s,4)
assert(M.peek(s,4)==nil and M.peek(s,2)==live and s.combatWoundApplicationsBySeat==nil)
other=M.ensure(s,4,2)
M.clearSeat(s,2)
assert(M.peek(s,2)==nil and M.peek(s,4)==other)
assert(not M.matchesActiveTransaction(s,order,transaction))
assert(M.ensure(s,2,2)~=live)
assert(not M.matchesActiveTransaction(s,order,transaction))
local nextLive=M.ensure(s,4,4)
assert(nextLive~=other and s.combatWoundApplication==nextLive and next(nextLive.applied)==nil)
M.clearTurn(s)
assert(s.combatWoundApplication==nil and s.combatWoundApplicationsBySeat==nil)
s.combatWoundApplication={seat=2,cards={old=true}}
local legacy=M.ensure(s,2,2)
assert(legacy.cards.old and legacy.handDiscardApplied==false and legacy.applied~=nil)
assert(M.peek(s,4)==nil)
print("Wound ledger seat ownership passed")

-- A production-shaped receipt is distinct from a private defence draft.
local heroes={{seatPos=2,mage="Tovak"},{seatPos=4,mage="Krang"},{seatPos=1,mage="Goldyx"}}
local state={turnNumber=1,currentRound=2,dayRound=true,coopAssaultPhase="combat",
    coopAssaultType="city",coopAssaultCityGUID="city",coopAssaultInitiator=1,
    coopAssaultParticipants={},skipTurn={}}
local function receipt(index,guid,status)
    local hero=heroes[index]
    local scope={index=index,seat=hero.seatPos,hero=hero.mage,city="city",round=2,day=true,initiator=1,enemies={guid}}
    state.coopAssaultParticipants[index]={planningCityScope={index=index,seat=hero.seatPos,
        hero=hero.mage,city="city",round=2,day=true,initiator=1,defenders={[guid]=true}}}
    local ledger=M.ensure(state,hero.seatPos,2,heroes)
    ledger.coopCommit={scope=scope,status=status}
    ledger.phaseLock={seat=hero.seatPos,turn=1,entries={{guid=guid,data={armour=3}}},
        sources={},sourceKeys={},objectKeys={},damageResults={},defenseOutcome={},
        targets={},joined={},damage={targets={}}}
    ledger.hasPreview=true
    ledger.preview={[guid..":1"]={hand=2,discard=2}}
    ledger.applied[guid..":1"]={hand=1,discard=2}
    ledger.cards[guid.."Wound"]=true
    return ledger
end
local first=receipt(2,"a","applying")
local second=receipt(3,"b","complete")
local oldActive=M.ensure(state,2,2,heroes)
local unrelated=M.ensure(state,3,2,heroes)
unrelated.hasPreview=true
state.turnNumber=2 state.skipTurn[2]=true
assert(M.advanceTurn(state,heroes)==first)
assert(M.peek(state,4)==first and M.peek(state,1)==second and not M.peek(state,3))
assert(not M.peek(state,2) and first.phaseLock.turn==2 and first.applied["a:1"].hand==1)
assert(first.cards.aWound and first.coopCommit.status=="applying")
assert(M.ensure(state,4,4,heroes)==first and M.advanceTurn(state,heroes)==first)
state.turnNumber=3 state.skipTurn[3]=true
assert(M.advanceTurn(state,heroes)==second)
assert(second.phaseLock.turn==3 and not M.peek(state,4))
assert(second.cards.bWound and second.applied["b:1"].discard==2)
M.clearCoop(state)
assert(not M.peek(state,1))
-- Simulate the earlier UI ensure path, without allowing unverified
-- or nonproduction snapshots to be treated as authoritative.
state.turnNumber=1 state.skipTurn={}
first=receipt(2,"a","complete")
state.turnNumber=2 state.skipTurn[2]=true
assert(M.ensure(state,4,4,heroes)==first)
assert(M.advanceTurn(state,heroes)==first)
M.clearTurn(state)
state.turnNumber=1 state.skipTurn={}
first=receipt(2,"a","complete")
first.coopCommit.scope.city="wrong"
state.turnNumber=2 state.skipTurn[2]=true
assert(not M.advanceTurn(state,heroes) and not M.peek(state,4))
assert(state.coopWoundQuarantine["4"]==first and not M.ensure(state,4,4,heroes))
state.coopWoundQuarantine=nil -- simulate rewinding to before the invalid receipt
state.turnNumber=1 state.skipTurn={}
first=receipt(2,"a","complete")
first.phaseLock={seat=4,turn=1,damage={items={}}}
state.turnNumber=2 state.skipTurn[2]=true
assert(not M.advanceTurn(state,heroes))
assert(state.coopWoundQuarantine["4"]==first)
state.coopWoundQuarantine=nil
state.turnNumber=1 state.skipTurn={}
first=receipt(2,"a","complete")
state.turnNumber=2
assert(not M.advanceTurn(state,heroes),"Missing skip marker cannot promote")
assert(state.coopWoundQuarantine["4"]==first)
state.coopWoundQuarantine=nil
print("Co-op wound receipt retention, promotion and retirement passed")

-- Capture each assistant's old Wounds at deployment, not the first scan.
local baseline=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.CoopWoundBaseline")
state.turnNumber=1 state.skipTurn={}
first=receipt(2,"a","complete")
M.clearTurn(state)
heroes[2].deadDeckInventory={"oldOutside"}
local function card(guid) return {guid=guid,type="Card",getGMNotes=function() return "Wound" end} end
local physical={hand={card("oldHand")},play={},deed={{type="Deck",getObjects=function()
    return {{guid="oldDeck",gm_notes="Wound"}} end}},discard={card("oldDiscard")}}
local native={card("oldNative")}
local deps={zone=function(kind,seat)
    assert(seat==4)
    return physical[kind] and {getObjects=function() return physical[kind] end} or nil
end,hand=function(index) assert(index==2) return native end}
assert(baseline.capture(state,heroes,2,deps))
assert(not baseline.capture(state,heroes,2,deps),"Baseline cannot be recaptured")
physical.hand={card("oldDeck"),card("oldOutside"),card("oldNative"),card("new")}
assert(baseline.observe(state,heroes,2,deps)==1)
physical.hand={}
assert(baseline.observe(state,heroes,2,deps)==1,"Healed or discarded new Wounds still count")
baseline.drawn(state,heroes,4,"manual","hand")
baseline.drawn(state,heroes,4,"poison","discard")
baseline.drawn(state,heroes,4,"damage","hand",{cards={damage=true}})
physical.play={card("poison"),card("damage")}
assert(baseline.observe(state,heroes,2,deps,{cards={damage=true}})==2)
physical.hand=nil
assert(baseline.observe(state,heroes,2,deps)==nil)
physical.hand={}
state.turnNumber=2 state.skipTurn[2]=true
assert(baseline.observe(state,heroes,2,deps)==2,"Survives normal activation")
state.coopAssaultCityGUID="other"
assert(baseline.observe(state,heroes,2,deps)==nil)
print("Co-op pre-combat wound baseline and seat isolation passed")
