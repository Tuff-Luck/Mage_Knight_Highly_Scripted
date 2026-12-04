local controls=assert(loadfile("src/PlayingGame/PlayerBoard/ResourceTracker/Experimental/PlanningObjectControls.lua"))()
local context={seat=2,live=true,visible=true,expanded=true,ready=true,color="Blue",selections={},
    choiceRows={{guid="abc123",selected="move",options={{key="move",label="Move 2"},{key="block",label="Block 2"}}}},
    combatDraft={assignments={}},combatPreview={rows={{key="abc123#block",guid="abc123",family="block",
        options={{key="none"},{key="def456#block",enemy="def456",phase="block"}}}}}}
local seat,guid,action=controls.parse(controls.id(2,"abc123","choose_block"))
assert(seat==2 and guid=="abc123" and action=="choose_block")
assert(controls.select(context,"abc123","block") and context.selections.abc123.effect=="block")
assert(not controls.select(context,"abc123","attack"))
assert(controls.beginTarget(context,"abc123","block","-1"))
assert(not controls.finishTarget(context,"bad123",false))
assert(controls.finishTarget(context,"def456",false))
assert(context.combatDraft.assignments["abc123#block"]=="def456#block")
assert(controls.beginTarget(context,"abc123","block","-2"))
assert(not context.combatDraft.assignments["abc123#block"])
context.phaseLock={}
assert(not controls.select(context,"abc123","move"))
context.combatPreview={locked=true,attackRows={}}
assert(not controls.beginTarget(context,"abc123","block","-1"))
context.phaseLock=nil
context.combatPreview={rows={{key="abc123#ranged",guid="abc123",family="ranged",
    options={{key="none"},{key="def456#range",enemy="def456",phase="range"},{key="def456#attack",enemy="def456",phase="attack"}}}}}
assert(controls.beginTarget(context,"abc123","ranged","-2"))
assert(controls.finishTarget(context,"def456",false))
assert(context.combatDraft.assignments["abc123#ranged"]=="def456#attack")
local removed={}
local deps={getObject=function(g) return {UI={},getButtons=function() return {{index=0,click_function="unrelated"},{index=1,click_function="resourceTrackerExperimentEnemyClicked"}} end,
    removeButton=function(i) assert(i==1) removed[g]=true end} end,
    removePrefixes=function(obj,p) assert(p[1]=="MKPlanning_2_") removed.source=true end}
context.planningControlObjects={abc123=true}
context.planningEnemyObjects={def456=true}
controls.clear(context,deps)
assert(removed.source and removed.def456 and not context.pendingTarget)
assert(next(context.planningControlObjects)==nil and next(context.planningEnemyObjects)==nil)
print("Independent physical planning control policy tests passed")

-- Visibility is public; the owning seat is validated in the click callback.
local f=assert(io.open("src/PlayingGame/PlayerBoard/ResourceTracker/Experimental/PlanningObjectControls.lua","r"))
local source=f:read("*a") f:close()
assert(not source:find("visibility=context.color",1,true))

-- Completed receipts use the same visible buttons, but only for melee.
context.coopCommitStatus="complete"
context.phaseLock=nil -- also covers a reload without the draft lock
context.combatPreview={locked=true,attackRows={{key="abc123#ranged",guid="abc123",family="ranged",
    options={{key="def456#attack",enemy="def456",phase="attack"},{key="fed654#attack",enemy="fed654",phase="attack"}}}}}
context.combatDraft.assignments["abc123#ranged"]="def456#attack"
assert(not controls.choice(context,"abc123"))
assert(not controls.beginTarget(context,"abc123","block","-1"))
assert(controls.beginTarget(context,"abc123","ranged","-1"))
assert(context.pendingTarget.phase=="attack")
assert(controls.finishTarget(context,"def456",false))
assert(context.combatDraft.assignments["abc123#ranged"]=="def456#attack","Same target never clears committed intent")
assert(controls.beginTarget(context,"abc123","ranged","-1"))
assert(controls.finishTarget(context,"fed654",false))
assert(context.combatDraft.assignments["abc123#ranged"]=="fed654#attack" and context.combatDraft.manualMelee["abc123#ranged"])
assert(controls.beginTarget(context,"abc123","ranged","-1"))
assert(controls.finishTarget(context,"def456",true))
assert(context.combatDraft.assignments["abc123#ranged"]=="fed654#attack","Alt click cancels")
assert(controls.beginTarget(context,"abc123","ranged","-1"))
assert(controls.beginTarget(context,"abc123","ranged","-2") and not context.pendingTarget)
context.coopCommitStatus="rewind"
assert(not controls.beginTarget(context,"abc123","ranged","-1"))
context.coopCommitStatus="complete"
context.coopCommitPending=true
assert(not controls.beginTarget(context,"abc123","ranged","-1"))
print("Committed melee physical targeting policy passed")

context.coopCommitPending=nil
context.coopCommitStatus="complete"
context.choiceRows={{guid="abc123",lateUnit=true,options={{key="unit:1"},{key="unit:2"}}},
    {guid="def456",options={{key="move"}}}}
assert(controls.choice(context,"abc123").lateUnit)
assert(not controls.choice(context,"def456"))
assert(not controls.select(context,"abc123","unit:2"),"Receipt choice must not enter generic mutable selections")
context.coopCommitStatus="rewind"
assert(not controls.choice(context,"abc123"))
print("Committed Unit choice control gating passed")

context.coopCommitStatus="complete"
context.choiceRows={{guid="abc123",lateCard=true,selected="attack",
    options={{key="attack",label="Attack 2"},{key="ranged",label="Ranged 1"}}},
    {guid="def456",options={{key="block"}}}}
assert(controls.choice(context,"abc123").lateCard)
assert(not controls.choice(context,"def456"))
assert(not controls.select(context,"abc123","ranged"),"Committed Deed must use receipt callback, not draft choices")
context.coopCommitPending=true
assert(not controls.choice(context,"abc123"))
context.coopCommitPending=nil
context.coopCommitStatus="rewind"
assert(not controls.choice(context,"abc123"))
print("Committed Deed choice control gating passed")
