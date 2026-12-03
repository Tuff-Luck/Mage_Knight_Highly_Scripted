-- Run from repo root: lua5.2 tools/test-planning-read-scheduler.lua
local M=assert(loadfile("src/PlayingGame/PlayerBoard/ResourceTracker/Experimental/ReadScheduler.lua"))()
local a,b={seat=2,expanded=true,members={old=true}},{seat=3,expanded=true,members={}}
local contexts={[2]=a,[3]=b}
local objects={old={guid="old",type="Card"},new={guid="new",type="Card"},die={guid="die",type="Dice",resting=false}}
local waits,reads={},{}
local deps={valid=function(c) return c.expanded and contexts[c.seat]==c end,
    getObject=function(g) return objects[g] end,ready=function(o) return not o.held end,
    wait=function(fn) waits[#waits+1]=fn end,refresh=function(c) reads[#reads+1]=c.seat end,
    relevant=function(o) return o.type=="Card" or o.type=="Dice" end,
    inside=function(c,o) return o.guid=="new" and c==b end}
local function tick() local q=waits waits={} for _,fn in ipairs(q) do fn() end end
M.zone(contexts,{zoneInfo={kind="play",seatPos=2},obj=objects.old,objGUID="old"},deps)
M.object(contexts,objects.old,false,deps)
assert(#waits==1,"Duplicate notifications coalesce")
M.object(contexts,objects.new,false,deps)
assert(#waits==2)
tick() tick()
assert(#reads==2 and reads[1]==2 and reads[2]==3)
M.object(contexts,objects.old,false,deps)
a.expanded=false M.cancel(a)
tick() tick()
assert(#reads==2,"Minimize cancels queued refresh")
a.expanded=true
M.zone(contexts,{zoneInfo={kind="play",seatPos=2},obj=objects.die,objGUID="die"},deps)
tick() tick()
assert(#reads==2,"Wait for randomized die to settle")
objects.die.resting=true tick() tick()
assert(#reads==3 and reads[3]==2)
M.object(contexts,objects.old,false,deps)
contexts[2]=nil tick() tick()
assert(#reads==3,"Stale session cannot refresh")
-- Live released dice must not delay powering until resting becomes true.
contexts[2]=a a.live=true a.expanded=true
objects.die.resting=false objects.die.face="Blue"
deps.dieFace=function(o) return o.face end
M.zone(contexts,{zoneInfo={kind="play",seatPos=2},obj=objects.die,objGUID="die"},deps)
tick() tick() tick()
assert(#reads==4 and reads[4]==2,"Stable live mana face must refresh even if die is wobbling")
print("Planning read scheduler passed")
