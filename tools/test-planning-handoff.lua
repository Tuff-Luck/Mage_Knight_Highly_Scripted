local M=assert(loadfile("src/PlayingGame/PlayerBoard/ResourceTracker/Experimental/PlanningHandoff.lua"))()
local context={seat=3,hero="Krang",live=true,offturn=true,ready=true,
    selections={rage={effect="block"},unit={effect="unit:2"},removed={effect="attack"}},
    choiceRows={{guid="side",sideways=true,selected="attack"},{guid="rage",selected="move"}},
    combatDraft={assignments={["rage#block"]="b#block",["side#attack"]="a#attack",
        ["mixed#block"]="a#block",["mixed#attack"]="b#attack",["gone#attack"]="missing#attack",
        ["split#block"]="b#block",["split#attack"]="a#attack"},group={}},
    playCandidates={rage=true},phaseLock={wounds=99}}
local round={currentRound=2,dayRound=true}
local snapshot=assert(M.capture(context,round))
assert(M.matches(snapshot,{seatPos=3,mage="Krang"},round))
assert(not M.matches(snapshot,{seatPos=2,mage="Krang"},round))
assert(not M.matches(snapshot,{seatPos=3,mage="Krang"},{currentRound=3,dayRound=true}))
assert(snapshot.phaseLock==nil and snapshot.choices.unit==nil)
context.selections.rage.effect="move"
assert(snapshot.choices.rage.effect=="block" and snapshot.choices.side.sideways=="attack")
local selected={}
M.choices(snapshot,selected,{rage={},side={},removed={}}, {rage="play",side="play",removed="crystal"},function(_obj) return true end)
assert(selected.rage.effect=="block" and selected.side.sideways=="attack" and selected.removed==nil)
local state={targets={},explicit={}}
local sources={{guid="rage",key="rage",block=2},{guid="side",key="side",attack=1},
    {guid="mixed",key="mixed",block=2,attack=2},{guid="gone",key="gone",attack=3},
    {guid="split",key="split#block",block=4},{guid="split",key="split#attack",attack=4}}
local entries={{guid="a"},{guid="b"}}
M.targets(snapshot,sources,entries,state,{},function(_source,_target) return true end)
assert(state.targets.rage=="b" and state.targets.side=="a" and state.explicit.rage)
assert(not state.targets.mixed and not state.targets.gone)
assert(state.targets["split#block"]=="b" and state.targets["split#attack"]=="a")
snapshot.group={a=true,b=true}
snapshot.assignments["side#attack"]="group:a,b#attack"
local joined={}
state={targets={},explicit={}}
M.targets(snapshot,sources,entries,state,joined,function(_source,_target) return true end)
assert(joined.b and state.targets.side=="a")
state={targets={},explicit={}} joined={}
M.targets(snapshot,sources,{{guid="a"},{guid="other"},{guid="b"}},state,joined,function(_source,_target) return true end)
assert(not next(joined) and not state.targets.side)
state={targets={rage="a"},explicit={rage=true}}
M.targets(snapshot,sources,entries,state,{},function(_source,_target) return false end)
assert(state.targets.rage=="a" and not state.targets.side)
context.offturn=false assert(M.capture(context,round)==nil)
print("Planning handoff identity, choices, live source mapping and group validation passed")
