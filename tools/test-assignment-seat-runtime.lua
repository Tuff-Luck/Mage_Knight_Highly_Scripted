-- Run from repository root: lua5.2 tools/test-assignment-seat-runtime.lua
-- Exercise the actual binding implementation with isolated logical aliases.
local f=assert(io.open("src/PlayingGame/Combat/AttackAssignments.lua","r"))
local source=f:read("*a")
f:close()
local first=assert(source:find("-- Seat-owned logical assignment state.",1,true))
local last=assert(source:find("-- A split source (one card feeding two targets)",first,true))
local env=setmetatable({gStates={turnNumber=1},turnOrder={{seatPos=1},{seatPos=2},{seatPos=5}}},{__index=_G})
local fixture=assert(load([[
local assignmentRegistry={}
local assignmentCounter=0
local targetingByPlayer={}
local blockLinkPending={}
local readyUnitPending={}
local damageTargets={}
local damagePending=nil
local damageSpec={attacks={},units={},byOwner={},byKey={},reserved={}}
local damageSignature=""
]]..source:sub(first,last-1)..[[
return {
    bind=attackAssignmentsBindActiveSeat,
    runtime=assignmentSeatRuntime,
    replace=function()
        assignmentRegistry={["1"]={sourceGUID="rage",targetGUID="orc"}}
        assignmentCounter=1
        damageTargets={orc={"unit"}}
        damagePending={key="orc",color="White"}
        damageSpec={attacks={{key="orc"}},units={unit=true},byOwner={},byKey={},reserved={}}
        targetingByPlayer.White={sourceGUID="rage"}
        damageSignature="first"
    end,
    read=function()
        return assignmentRegistry,assignmentCounter,damageTargets,damagePending,damageSpec,targetingByPlayer,damageSignature
    end
}
]],"Assignment seat runtime","t",env))()
fixture.bind()
local firstDraft=fixture.runtime.active
assert(firstDraft==fixture.runtime.bySeat[1])
fixture.replace()
fixture.bind()
assert(fixture.runtime.active==firstDraft)
local second=fixture.runtime.newDraft()
second.assignmentRegistry["1"]={sourceGUID="other",targetGUID="wolf"}
second.damageTargets.wolf={"secondUnit"}
fixture.runtime.bySeat[2]=second
env.gStates.turnNumber=2
fixture.bind()
local registry,count,targets,pending,spec,targeting,signature=fixture.read()
assert(fixture.runtime.active==second and fixture.runtime.bySeat[1]==nil)
assert(registry["1"].sourceGUID=="other" and count==0)
assert(targets.wolf[1]=="secondUnit" and targets.orc==nil)
assert(pending==nil and next(spec.attacks)==nil and next(targeting)==nil and signature=="")
assert(firstDraft.assignmentRegistry["1"].sourceGUID=="rage")
assert(firstDraft.damageTargets.orc[1]=="unit" and firstDraft.damagePending.color=="White")
assert(env.gStates.turnNumber==2)
env.gStates.turnNumber=3
fixture.bind()
assert(fixture.runtime.bySeat[5]==nil and fixture.runtime.bySeat[2]==nil)
env.gStates.turnNumber=1
fixture.bind()
registry,count,targets,pending,spec,targeting,signature=fixture.read()
assert(next(registry)==nil and count==0 and next(targets)==nil and pending==nil)
assert(next(spec.attacks)==nil and next(targeting)==nil and signature=="")
print("Assignment seat runtime isolation passed")
