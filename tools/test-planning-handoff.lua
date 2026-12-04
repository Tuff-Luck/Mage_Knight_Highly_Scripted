package.path="src/?.lua;"..package.path
local M=assert(loadfile("src/PlayingGame/PlayerBoard/ResourceTracker/Experimental/PlanningHandoff.lua"))()
local context={seat=3,hero="Krang",live=true,offturn=true,ready=true,
    selections={rage={effect="block"},unit={effect="unit:2"},removed={effect="attack"}},
    choiceRows={{guid="side",sideways=true,selected="attack"},{guid="rage",selected="move"}},
    combatDraft={assignments={["rage#block"]="b#block",["side#attack"]="a#attack",
        ["mixed#block"]="a#block",["mixed#attack"]="b#attack",["gone#attack"]="missing#attack",
        ["split#block"]="b#block",["split#attack"]="a#attack"},group={}},
    playCandidates={rage=true},phaseLock={wounds=99}}
local round={currentRound=2,dayRound=true}
context.unitEpoch="2:true"
context.unitActive={unit=true}
context.unitDisplayedChoices={unit=2,spent=3}
local snapshot=assert(M.capture(context,round))
assert(snapshot.unitChoices.unit==2 and snapshot.unitChoices.spent==nil)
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
local unit={guid="unit"}
local abilities={{attack=2},{block=2},{blockFire=4,manaCost="Red"},{blockIce=4,manaCost="Blue"}}
local function decide(_unit,_abilities,activation,counts)
    local paid=counts.Red and counts.Blue and activation.manaChoice or counts.Red and 3 or counts.Blue and 4
    return {index=paid or activation.choice,signature="live"}
end
local activation={seatPos=3,choice=1}
assert(M.unitChoice(snapshot,unit,abilities,activation,{},decide))
assert(activation.choice==2 and snapshot.unitChoices.unit==nil)
snapshot.unitChoices.unit=4
assert(not M.unitChoice(snapshot,unit,abilities,activation,{Red=1},decide))
assert(activation.choice==2 and activation.manaChoice==nil)
snapshot.unitChoices.unit=4
assert(M.unitChoice(snapshot,unit,abilities,activation,{Red=1,Blue=1},decide))
assert(activation.manaChoice==4 and activation.manaSignature=="live")
snapshot.unitChoices.unit=2
activation.frozenCounts={}
assert(not M.unitChoice(snapshot,unit,abilities,activation,{},decide))
assert(activation.manaChoice==4)
snapshot.unitChoices.unit=2
activation.frozenCounts=nil activation.seatPos=1
assert(not M.unitChoice(snapshot,unit,abilities,activation,{},decide))
local phasePolicy=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.RangePhasePolicy")
context.offturn=true
context.combatDraft={assignments={["bow#ranged"]="a#attack",["siege#siege"]="b#attack"},
    manualMelee={["bow#ranged"]=true}}
snapshot=M.capture(context,round)
local ranged={guid="bow",key="bow",kind="card",ranged=4}
local siege={guid="siege",key="siege",kind="unit",siege=3}
state={targets={},explicit={}}
M.targets(snapshot,{ranged,siege},entries,state,{},function(_source,_target) return true end)
assert(state.targets.bow=="a" and state.targets.siege=="b")
assert(ranged.planningMeleeOnly and not siege.planningMeleeOnly)
assert(not phasePolicy.legal("ranged",0,ranged) and phasePolicy.legal("siege",1,siege))
phasePolicy.clear(state,"bow") phasePolicy.apply(ranged,state)
assert(not ranged.planningMeleeOnly and phasePolicy.legal("ranged",0,ranged))
state={targets={},explicit={}}
ranged.forkedLightning=true
M.targets(snapshot,{ranged},entries,state,{},function(_source,_target) return true end)
assert(not ranged.planningMeleeOnly and state.targets.bow=="a")
ranged.forkedLightning=nil
state={targets={},explicit={}}
M.targets(snapshot,{ranged},entries,state,{},function(_source,_target) return true end)
assert(ranged.planningMeleeOnly)
state.targets.bow="b"
phasePolicy.apply(ranged,state)
assert(not ranged.planningMeleeOnly and not state.rangeMelee.bow)
print("Planning handoff identity, choices, live source mapping, group, Unit and phase validation passed")

-- Combat Move roles/targets carry intent only; validate physical membership
-- and eligible Cumbersome destination. Preserve an existing production choice.
context.moveRoles={walk="movement",combat="combat",gone="combat",unit="combat"}
context.combatDraft={assignments={["combat#move"]="a#move"}}
snapshot=M.capture(context,round)
local roles={walk="combat"}
M.moveRoles(snapshot,roles,{walk={},combat={},gone={}}, {walk="play",combat="play",gone="hand"},function() return true end)
assert(roles.walk=="combat" and roles.combat=="combat" and not roles.gone)
M.unitMoveRole(snapshot,roles,{guid="unit"},"unit#use1",{seatPos=3})
assert(roles["unit#use1"]=="combat")
M.unitMoveRole(snapshot,roles,{guid="unit"},"unit#use2",{seatPos=1})
assert(not roles["unit#use2"])
local moveSource={guid="combat",key="combat",move=2,kind="card"}
state={targets={},explicit={}}
M.targets(snapshot,{moveSource},{{guid="a",data={cumbersome=true}}},state,{},function() return true end)
assert(state.targets.combat=="a" and state.explicit.combat)
state={targets={},explicit={}}
M.targets(snapshot,{moveSource},{{guid="a",data={}}},state,{},function() return true end)
assert(not state.targets.combat)
print("Combat Move handoff roles and eligible targets passed")

-- Production builds autoInfluencePool before allocating numeric Psychic Block.
-- Handoff must therefore use that pool, not the initially zero psychicInfluence.
context.influenceRoles={influence="combat",trade="interaction",gone="combat",unit="combat"}
context.combatDraft={assignments={["influence#influence"]="a#influence"}}
snapshot=M.capture(context,round)
local iroles={trade="interaction"}
M.influenceRoles(snapshot,iroles,{influence={},trade={},gone={}},
    {influence="play",trade="play",gone="hand"},function() return true end)
assert(iroles.influence=="combat" and iroles.trade=="interaction" and not iroles.gone)
M.unitInfluenceRole(snapshot,iroles,{guid="unit"},"unit#use1",{seatPos=3})
assert(iroles["unit#use1"]=="combat")
M.unitInfluenceRole(snapshot,iroles,{guid="unit"},"unit#use2",{seatPos=1})
assert(not iroles["unit#use2"])
local influenceSource={guid="influence",key="influence",kind="card",autoInfluencePool=4,autoPsychic=true,psychicInfluence=0}
state={targets={},explicit={}}
M.targets(snapshot,{influenceSource},{{guid="a",data={attack={M={4}}}}},state,{},function() return true end)
assert(state.targets.influence=="a" and state.explicit.influence)
state={targets={},explicit={}}
M.targets(snapshot,{influenceSource},{{guid="a",data={attack={P={4}}}}},state,{},function() return true end)
assert(not state.targets.influence)
influenceSource.autoPsychic=false
state={targets={},explicit={}}
M.targets(snapshot,{influenceSource},{{guid="a",data={attack={M={4}}}}},state,{},function() return true end)
assert(not state.targets.influence,"Do not import an unrelated Influence conversion")
print("Combat Influence handoff role and Psychic target validation passed")

-- Only resolved paid effect intent survives, including a private explicit
-- slot preference. Capture never aliases live/draft tables.
context.offturn=true
context.combatPreview={rows={{guid="spear",key="spear#effect",family="effect",
    effect={stripAttackColor="F",iceSpell=true},target={enemy="a"},slotSignature="fire",attackSlot=2,
    attackSlots={{index=1,slot=1,key="F"},{index=2,slot=2,key="IF"}}},
    {guid="quake",key="quake#effect",effect={all=true,armourReduce=2},automatic=true}}}
context.combatDraft={assignments={["spear#effect"]="a#effect"},
    attackSlots={["spear#effect"]={enemy="a",signature="fire",index=2}}}
snapshot=M.capture(context,round)
assert(snapshot.effects["spear#effect"].slot.index==2 and not snapshot.effects["quake#effect"])
local intent=M.claimEffect(snapshot,"spear#effect","spear",{stripAttackColor="F",iceSpell=true},false,function(guid) return guid=="a" end)
assert(intent and intent.enemy=="a" and not snapshot.effects["spear#effect"])
assert(not M.claimEffect(snapshot,"spear#effect","spear",intent.spec,false,function() return true end))
local aggregate={attackReductions={{source="other",id="other"},{source="spear",id="spear#effect1"}}}
M.recordEffectSlot(snapshot,intent,aggregate,1)
assert(snapshot.effectSlots.a["spear#effect1"].slot.index==2)
local liveEntry={guid="a",data={},attackReductions=aggregate.attackReductions}
local liveChoices={}
local function inspect(_entry,_cancel,requested,observe)
    observe("spear#effect1",{{index=1,slot=1,key="F"},{index=2,slot=2,key="IF"}},requested["spear#effect1"])
end
M.restoreEffectSlots(snapshot,liveEntry,liveChoices,inspect)
assert(liveChoices.a["spear#effect1"]==2 and not snapshot.effectSlots.a)
snapshot=M.capture(context,round)
assert(not M.claimEffect(snapshot,"spear#effect","spear",{stripAttackColor="I",iceSpell=true},false,function() return true end))
snapshot=M.capture(context,round)
assert(not M.claimEffect(snapshot,"spear#effect","spear",intent.spec,true,function() return true end))
snapshot=M.capture(context,round)
assert(not M.claimEffect(snapshot,"spear#effect","spear",intent.spec,false,function() return false end))
snapshot=M.capture(context,round)
M.recordEffectSlot(snapshot,intent,aggregate,1)
liveChoices={a={["spear#effect1"]=1}}
M.restoreEffectSlots(snapshot,liveEntry,liveChoices,inspect)
assert(liveChoices.a["spear#effect1"]==1)
print("Enemy-effect handover and production attack-slot revalidation passed")

-- Production receipt import must work with no private context and preserve
-- frozen targets, reject changed sources and never overwrite subsequent edits.
local committed={coopCommit={status="complete",scope={enemies={"a","b","dead"}},
    lateTargets={["card#attack"]="b",["ranged#ranged"]="b",["frozen#attack"]="b",["changed#attack"]="b",["deadcard#attack"]="dead"}},
    phaseLock={joined={},sourceKeys={frozen=true},objectKeys={frozen=true},targets={card="a",ranged="a",frozen="a",changed="a",deadcard="a"},
        earlyEntries={{guid="a"},{guid="b"},{guid="dead",rangeDead=true}},
        coopLateCards={card={family="attack"},ranged={family="ranged"},frozen={family="attack"},changed={family="attack"},deadcard={family="attack"}},
        sources={}}}
local function simple(guid,family,n)
    return {key=guid,guid=guid,kind="card",[family]=n,resources={[family]=n}}
end
local liveSources={simple("card","attack",3),simple("ranged","ranged",2),
    simple("frozen","attack",2),simple("changed","attack",4),simple("deadcard","attack",1)}
committed.phaseLock.sources={simple("card","attack",3),simple("ranged","ranged",2),simple("frozen","attack",2),simple("changed","attack",2),simple("deadcard","attack",1)}
local targetState={targets={frozen="a"},explicit={}}
local cleared={}
local function yes() return true end
assert(M.committedTargets(committed,liveSources,{{guid="a"},{guid="b"},{guid="dead"}},targetState,yes,yes,function(key) cleared[key]=true end))
assert(targetState.targets.card=="b" and targetState.targets.ranged=="b")
assert(targetState.rangeMelee.ranged.target=="b" and liveSources[2].planningMeleeOnly)
assert(targetState.targets.frozen=="a" and not targetState.targets.changed and not targetState.targets.deadcard)
assert(cleared.card and cleared.ranged and not cleared.frozen)
assert(committed.phaseLock.targets.card=="a" and committed.coopCommit.lateTargetsImported)
targetState.targets.card="a"
assert(not M.committedTargets(committed,liveSources,{{guid="a"},{guid="b"}},targetState,yes,yes))
assert(targetState.targets.card=="a","Do not replay committed target over active edit")
print("Committed attack target production import passed")

-- A committed joined group is a single legal offensive destination.
committed.coopCommit.lateTargetsImported=nil
committed.phaseLock.joined={b=true}
committed.phaseLock.earlyGroups={{members={1,2}},{members={3},rangeDefeated=true}}
committed.coopCommit.lateTargets={["card#attack"]="a",["ranged#ranged"]="b"}
targetState={targets={},explicit={}}
assert(M.committedTargets(committed,liveSources,{{guid="a"},{guid="b"},{guid="dead"}},targetState,yes,yes))
assert(targetState.targets.card=="a" and not targetState.targets.ranged,"Only group leader accepts committed preference")
print("Committed joined target import passed")

committed.coopCommit.lateTargetsImported=nil
committed.phaseLock.coopLateNewAllowed=true
committed.phaseLock.coopPreDamageObjects={card=true,ranged=true,changed=true,frozen=true,deadcard=true}
committed.coopCommit.lateAddedCards={fresh={family="attack",amount=4,resources={attack=4}}}
committed.coopCommit.lateTargets["fresh#attack"]="a"
liveSources[#liveSources+1]=simple("fresh","attack",4)
targetState={targets={},explicit={}}
assert(M.committedTargets(committed,liveSources,{{guid="a"},{guid="b"},{guid="dead"}},targetState,yes,yes))
assert(targetState.targets.fresh=="a","New late source preference reaches production")
print("New late card handover passed")

-- Retarget a verified surviving ordinary Unit on the active scan.
committed.coopCommit.lateTargetsImported=nil
committed.phaseLock.joined={}
committed.phaseLock.earlyGroups={{members={1}},{members={2}},{members={3},rangeDefeated=true}}
committed.coopCommit.lateTargets={["unit#attack"]="b"}
local unitSource={guid="unit",key="unit",kind="unit",activationIndex=1,attack=4,resources={attack=4}}
local unitProof={unit={source=unitSource,target="a",family="attack",ability=1}}
targetState={targets={},explicit={}}
assert(M.committedTargets(committed,{unitSource},{{guid="a"},{guid="b"},{guid="dead"}},targetState,yes,yes,nil,unitProof))
assert(targetState.targets.unit=="b")
print("Committed Unit retargeting handover passed")
