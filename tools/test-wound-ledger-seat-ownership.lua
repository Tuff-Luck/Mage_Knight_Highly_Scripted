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
