-- Run from repo root: lua5.2 tools/test-calculator-seat-runtime.lua
-- Execute the actual seat factory and transitional coordinator binding.
local function read(path)
    local f=assert(io.open(path,"r"))
    local s=f:read("*a")
    f:close()
    return s
end
local function section(source,first,last)
    local a=assert(source:find(first,1,true),first)
    local b=assert(source:find(last,a+#first,true),last)
    return source:sub(a,b-1)
end
local root="src/PlayingGame/PlayerBoard/"
local factory=assert(loadfile(root.."ResourceTracker/Core/State.lua"))()
local tracker=factory()
local one,two=tracker.seatRuntimeAt(1),tracker.seatRuntimeAt(2)
assert(one==tracker.seatRuntimeAt(1),"Seat context must be stable")
assert(one~=two,"Seats must own different drafts")
for field,value in pairs(one) do
    if type(value)=="table" then
        assert(value~=two[field],"Shared mutable field: "..field)
    end
end
one.selectedResourceByGUID.rage={effect="block"}
one.combatAssignmentState.targets.rage="orc"
one.combatAssignmentState.explicit.rage=true
one.combatEnemyPage=2
one.combatTrackedEnemies.orc=true
one.combatDefeatFameRep.fame=3
assert(next(two.selectedResourceByGUID)==nil and next(two.combatAssignmentState.targets)==nil)
assert(next(two.combatAssignmentState.explicit)==nil and two.combatEnemyPage==1)
assert(next(two.combatTrackedEnemies)==nil and two.combatDefeatFameRep.fame==0)
one.calculation.config.amuletMana.gold=true
one.calculation.config.bowSourceModes.rage="double"
one.calculation.private.combatBlockResultCache.orc={blocked=true}
one.calculation.config.phasePreview={seat=1,turn=1,damageResults={orc={heroWounds=2}}}
two.calculation.config.phasePreview={seat=2,turn=1,damageResults={orc={heroWounds=5}}}
assert(tracker.seatPhasePreview(1,1).damageResults.orc.heroWounds==2)
assert(tracker.seatPhasePreview(2,1).damageResults.orc.heroWounds==5)
assert(tracker.seatPhasePreview(1,2)==nil and tracker.seatPhasePreview(3,1)==nil)
assert(tracker.runtimeBySeat[3]==nil,"Snapshot read must not allocate a seat")
tracker.clearSeatPhasePreview(2)
assert(tracker.seatPhasePreview(2,1)==nil and tracker.seatPhasePreview(1,1)~=nil)
assert(not two.calculation.config.amuletMana.gold and next(two.calculation.config.bowSourceModes)==nil)
assert(next(two.calculation.private.combatBlockResultCache)==nil)
assert(tracker.seatRuntimeAt(5)~=tracker.seatRuntimeAt(5),"Dummy must not acquire a persistent hero draft")
assert(tracker.runtimeBySeat[5]==nil)
tracker.retireSeatRuntime(1)
assert(tracker.seatRuntimeAt(1)~=one and tracker.seatRuntimeAt(2)==two)
assert(next(tracker.seatRuntimeAt(1).selectedResourceByGUID)==nil)

local source=read(root.."CardRecognition.lua")
local binding=section(source,"-- Transitional binding:","-- Explicit card choices represent player decisions")
-- Declare the real aliases from the seat factory's field definitions. They
-- remain locals, as in CardRecognition, rather than globals in the harness.
local names={}
for name in pairs(tracker.newSeatRuntime()) do
    if name~="calculation" then names[#names+1]=name end
end
names[#names+1]="combatTrackedSeat" -- nil defaults do not appear in pairs
table.sort(names)
local env=setmetatable({
    trackerPrivate=factory(),
    turnOrder={{seatPos=1},{seatPos=2},{seatPos=5}},
    gStates={turnNumber=1,firstStarted=true}
},{__index=_G})
local preamble="local initial=trackerPrivate.newSeatRuntime()\nlocal combatConfig=initial.calculation.config\ntrackerPrivate.combatBlockResultCache=initial.calculation.private.combatBlockResultCache\n"
for _,name in ipairs(names) do
    preamble=preamble.."local "..name.."=initial."..name.."\n"
end
local fixture=assert(load(preamble..binding..[[
return {
    bind=trackerPrivate.bindSeatRuntime,
    aliases=function() return selectedResourceByGUID,combatAssignmentState,combatEnemyPage end,
    calculation=function() return combatConfig,trackerPrivate.combatBlockResultCache end,
    replace=function()
        selectedResourceByGUID={new={effect="attack"}}
        combatAssignmentState={seat=1,targets={new="enemy"},explicit={new=true}}
        combatEnemyPage=3
        combatConfig.amuletMana={gold=true,black=false}
        combatConfig.lastSimpleScanKey="old-seat"
        combatConfig.phasePreview={seat=1,turn=1,damageResults={orc={heroWounds=2}}}
        trackerPrivate.captureSeatCalculation(trackerPrivate.activeSeatRuntime,combatConfig)
        combatConfig.bowSourceModes.rage="double"
        trackerPrivate.combatBlockResultCache={orc={blocked=true}}
        trackerPrivate.syncSeatRuntime()
    end
}
]],"Seat runtime coordinator","t",env))()
fixture.bind()
local activeOne=env.trackerPrivate.runtimeBySeat[1]
assert(activeOne~=nil and activeOne==env.trackerPrivate.activeSeatRuntime)
fixture.replace()
local choices,assignments,page=fixture.aliases()
assert(choices==activeOne.selectedResourceByGUID and assignments==activeOne.combatAssignmentState)
assert(page==3 and activeOne.combatEnemyPage==3)
fixture.bind()
assert(env.trackerPrivate.activeSeatRuntime==activeOne,"Same-seat handoff must not replace a live draft")
-- Pre-create the other seat's independent draft to prove the binding can
-- select an existing context without overwriting it with the outgoing one.
local incoming=env.trackerPrivate.seatRuntimeAt(2)
incoming.selectedResourceByGUID.second={effect="move"}
incoming.combatAssignmentState.targets.second="other"
env.gStates.turnNumber=2
fixture.bind()
choices,assignments,page=fixture.aliases()
assert(choices==incoming.selectedResourceByGUID and choices.second.effect=="move" and choices.new==nil)
assert(assignments.targets.second=="other" and assignments.targets.new==nil and page==1)
assert(env.trackerPrivate.runtimeBySeat[1]==nil,"Completed outgoing turn must be retired")
assert(env.gStates.turnNumber==2,"Binding must never change the authoritative turn")
local config,blockCache=fixture.calculation()
assert(config.amuletMana==incoming.calculation.config.amuletMana and not config.amuletMana.gold)
assert(config.lastSimpleScanKey==nil and next(config.bowSourceModes)==nil)
assert(config.phasePreview==nil,"New active hero must not inherit previous phase snapshot")
assert(activeOne.calculation.config.phasePreview.seat==1)
assert(env.trackerPrivate.seatPhasePreview(1,1)==nil,"Retired seat snapshot is unavailable")
assert(blockCache==incoming.calculation.private.combatBlockResultCache and next(blockCache)==nil)
assert(activeOne.calculation.config.lastSimpleScanKey=="old-seat")
assert(activeOne.calculation.private.combatBlockResultCache.orc.blocked)
env.gStates.turnNumber=3
fixture.bind()
assert(env.trackerPrivate.runtimeBySeat[5]==nil)
assert(env.trackerPrivate.runtimeBySeat[2]==nil)
env.gStates.turnNumber=1
fixture.bind()
choices,assignments,page=fixture.aliases()
assert(next(choices)==nil and next(assignments.targets)==nil and page==1,"Next round starts fresh")
print("Calculator seat runtime isolation passed")
