package.path="src/?.lua;"..package.path
-- Regression: generated Influence scoring, explicit Move/Psychic pool
-- reservations, and primary-target stability when split arrows are removed.
-- Run from repo root: lua5.2 tools/test-resource-tracker-pool-integrity.lua
local function read(path)
    local f=assert(io.open(path,"r"))
    local source=f:read("*a")
    f:close()
    return source
end
local function section(source,first,last)
    local a=assert(source:find(first,1,true),"Missing "..first)
    local b=assert(source:find(last,a+#first,true),"Missing "..last)
    return source:sub(a,b-1)
end
local reader=read("src/PlayingGame/PlayerBoard/CardRecognition.lua")
local arrows=read("src/PlayingGame/Combat/AttackAssignments.lua")
local trackerUI=read("src/PlayingGame/Interface/UI.lua")
-- Reputation and conquered-city Shields are conditional Interaction bonuses,
-- not independent Influence sources. A played Influence source (or a manual
-- offset representing one) is needed before either modifier becomes usable.
assert(trackerUI:find('local canModifyInfluence=not combat and not specialAction and base>0',1,true),
    "Interaction modifiers require positive Influence outside combat")
assert(trackerUI:find('showRow("InfluAmountPlain",influenceBase>0,34)',1,true)
    and trackerUI:find('setResourceTrackerText("InfluAmountPlainText",{RESOURCE_TRACKER_FIELDS.InfluAmountPlain[3],influenceBase})',1,true),
    "The headline Influence row must exclude Interaction modifiers")
assert(trackerUI:find('refreshUnitOfferHighlights(recruitmentTotal)',1,true),
    "Unit affordability uses Interaction Influence, not Learning's ordinary pool")
assert(trackerUI:find('showRow("InfluAmountReput",canModifyInfluence and reputation~=0)',1,true),
    "Reputation must be hidden until Influence is available")
assert(trackerUI:find('showRow("InfluAmountCityS",canModifyInfluence and shields~=0 and reputation~=-99)',1,true),
    "Conquered-city Shields must be hidden until Influence is available")

-- Exercise the actual display and affordability calculation, not just its text.
local influenceEnv=setmetatable({
    gStates={turnNumber=1,resourceTracker={influence={generated=0,reputation=3}}},
    turnOrder={{seatPos=1}},refreshResourceTrackerReputation=function() end,
    resourceCardsCurrentTotals=function() return {influence=6} end,
    currentCityShieldInfluence=function() return 2 end
},{__index=_G})
local special,combat=false,false
influenceEnv.resourceCardsInfluenceActionActive=function() return special end
influenceEnv.resourceCardsEnemyPresent=function() return combat end
local spendable=assert(load(section(trackerUI,"local function trackerSpendableInfluence()",
    "-- nil: the Resource Tracker is closed").."\nreturn trackerSpendableInfluence",
    "Influence scope","t",influenceEnv))()
local interaction,base,generated,rep,shields=spendable()
assert(interaction==11 and base==6 and generated==6 and rep==3 and shields==2,
    "Ordinary Interaction still gets both modifiers")
special=true
interaction,base,generated,rep,shields=spendable()
assert(interaction==0 and base==6 and rep==0 and shields==0,
    "Special Action cannot advertise recruitment or use Interaction modifiers")
special=false
combat=true
interaction,base,generated,rep,shields=spendable()
assert(interaction==0 and base==6 and rep==0 and shields==0,
    "Combat Influence remains unmodified and cannot advertise Interaction")
combat=false
influenceEnv.gStates.resourceTracker.influence.generated=-3
interaction,base=spendable()
assert(base==3 and interaction==8,"Manual spending reduces ordinary and Interaction budget")
influenceEnv.gStates.resourceTracker.influence.reputation=-99
interaction,base=spendable()
assert(base==3 and interaction==0,"No Interaction does not erase ordinary Influence")
influenceEnv.gStates.resourceTracker.influence.generated=0
influenceEnv.gStates.resourceTracker.influence.reputation=3

local raw={influence=6,recruitDiscount=2}
influenceEnv.resourceCardsCurrentTotals=function() return raw end
local ordinary,ordinaryBase,_,_,_,_,recruitBudget,discount=spendable()
assert(ordinary==11 and ordinaryBase==6 and recruitBudget==13 and discount==2,
    "Recruitment bonus applies to Unit affordability only")
influenceEnv.gStates.resourceTracker.influence.reputation=-99
ordinary,ordinaryBase,_,_,_,_,recruitBudget=spendable()
assert(ordinary==0 and ordinaryBase==6 and recruitBudget==0,
    "Recruitment discount cannot bypass No Interaction")
influenceEnv.gStates.resourceTracker.influence.reputation=-5
raw.influence=1
ordinary,ordinaryBase,_,_,_,_,recruitBudget=spendable()
assert(ordinary==0 and recruitBudget==0,
    "Discount cannot erase a negative Interaction balance before flooring")
influenceEnv.gStates.resourceTracker.influence.reputation=3
raw.influence=6
special=true
ordinary,ordinaryBase,_,_,_,_,recruitBudget,discount=spendable()
assert(ordinary==0 and ordinaryBase==6 and recruitBudget==0 and discount==0,
    "Separate Action cannot use the recruitment discount")
special=false
-- Unplayed Reputation and Shields must never bias the default card resource choice.
local scoreEnv={
    gStates={resourceTracker={
        influence={generated=0,reputation=5,cityShields=2},
        move={move=0}}},
    resourceCardScanBySeat={[1]={cards={},totals={influence=0,move=4}}},
    trackerPrivate={}
}
setmetatable(scoreEnv,{__index=_G})
-- Use the full production resource-key mapping, not a partial test copy.
assert(load(section(reader,"trackerPrivate.resourceTotalsKeyByField={",
    "trackerPrivate.attackTransformFamilies="),"Resource key mapping","t",scoreEnv))()
local choiceFactory=assert(loadfile("src/PlayingGame/PlayerBoard/ResourceTracker/Cards/ResourceChoices.lua","t",scoreEnv))()
local scores=choiceFactory(scoreEnv.trackerPrivate,function() return {} end,{},nil).trackerChoiceScores
assert(scores("unused",1).influence==0,
    "Reputation and shields must not bias Influence option guesses")
assert(scores("unused",1).move==4,
    "Move generated by other cards must remain in the scores")
scoreEnv.gStates.resourceTracker.influence.generated=3
assert(scores("unused",1).influence==3,
    "Actual generated/manual Influence remains available to option scoring")

-- Two sources exist. One already has a manually chosen Cumbersome/Psychic
-- target and the second is free. Conversion must only offer the free pool.
local state={targets={moveA="enemy1",influenceA="enemy2"},
    explicit={moveA=true,influenceA=true}}
local cards={
    ["878d92"]={combatConversion="agility",resources={}},
    ["8c3de6"]={combatConversion="diplomacy",resources={}},
    moveA={resources={move=4}},
    moveB={resources={move=2}},
    influenceA={resources={influence=4}},
    influenceB={resources={influence=3}}}
local conversionEnv={
    gStates={},
    combatConfig={hasPsychicAttack=function(guid)
        return guid=="enemy2"
    end},
    combatAssignmentState=state,
    resourceCardScanBySeat={[1]={cards=cards}},
    resourceCardsCombatTargetAcceptsMove=function(guid) return guid=="enemy1" end,
    resourceCardsMoveRole=function() return "combat" end
}
setmetatable(conversionEnv,{__index=_G})
assert(load(section(reader,
    "combatConfig.sharedSpendable=function",
    "local function combatAssignmentSources(seat)"),
    "Conversion reservations","t",conversionEnv))()
local agility,available,active=conversionEnv.combatConfig.conversionFor(1,"agility")
assert(active and available==2,
    "Agility must not offer four points already assigned to Cumbersome")
agility.attack=2
local corrected=conversionEnv.combatConfig.conversionFor(1,"agility")
assert(corrected.attack==2,"Unassigned Move 2 must remain convertible")
state.explicit.moveA=nil
local _,freed=conversionEnv.combatConfig.conversionFor(1,"agility")
assert(freed==6,"Releasing the Move arrow must free the whole Move pool")

local diplomacy,payable,diplomacyOn=conversionEnv.combatConfig.conversionFor(1,"diplomacy")
assert(diplomacyOn and payable==3,
    "Diplomacy must not spend Influence already assigned as Psychic Block")
diplomacy.block=3
local saved=conversionEnv.combatConfig.conversionFor(1,"diplomacy")
assert(saved.block==3,"Unassigned Influence remains convertible")
state.targets.influenceA=nil
local _,allInfluence=conversionEnv.combatConfig.conversionFor(1,"diplomacy")
assert(allInfluence==7,"Clearing Psychic assignment must free Influence")
state.targets.influenceA="ordinaryEnemy"
local _,otherTarget=conversionEnv.combatConfig.conversionFor(1,"diplomacy")
assert(otherTarget==7,
    "Ordinary enemy targeting must not reserve an unrelated Influence pool")
cards.influenceB.influenceSpent=2
local _,afterReady=conversionEnv.combatConfig.conversionFor(1,"diplomacy")
assert(afterReady==5,"Paid Ready/Heal Influence is unavailable to Diplomacy")
state.targets.influenceA="enemy2"
local clamped,afterTarget=conversionEnv.combatConfig.conversionFor(1,"diplomacy")
assert(afterTarget==1 and clamped.block==1,
    "Ready payment and Psychic reservation share the same remaining pool")
cards.influenceB.influenceSpent=nil
state.targets.influenceA="ordinaryEnemy"

-- A current exact Block plan reserves only the spent points of each source.
state.targets.moveA="enemy1"
state.explicit.moveA=true
state.targets.influenceA="enemy2"
local partial={move={moveA=2},influence={influenceA=1}}
conversionEnv.combatConfig.sharedReservationsFor=function() return partial end
local _,partialMove=conversionEnv.combatConfig.conversionFor(1,"agility")
assert(partialMove==4,"Move 4 with two points reserved leaves two convertible plus free Move 2")
local _,partialInfluence=conversionEnv.combatConfig.conversionFor(1,"diplomacy")
assert(partialInfluence==6,"Influence 4 with one point reserved leaves three convertible plus free Influence 3")
assert(conversionEnv.combatConfig.sharedSpendable("moveA",4,"move",nil,partial)==2,
    "Physical payment and conversion counter share the exact reservation")
conversionEnv.combatConfig.phaseKeyLocked=function(key) return key=="moveA" end
assert(conversionEnv.combatConfig.sharedSpendable("moveA",4,"move",nil,partial)==0,
    "Committed source remains protected even with an unused remainder")
conversionEnv.combatConfig.phaseKeyLocked=nil
conversionEnv.combatConfig.sharedReservationsFor=nil
conversionEnv.combatConfig.sharedTargetDemand=function() return 2 end
assert(conversionEnv.combatConfig.sharedSpendable("moveA",4,"move")==2,
    "Live target bound permits excess Move before exact plan is available")
conversionEnv.attackAssignmentsTargetCounts=function() return {enemy1=1,enemy3=2} end
conversionEnv.resourceCardsCombatTargetAcceptsMove=function(guid) return guid=="enemy1" or guid=="enemy3" end
assert(conversionEnv.combatConfig.sharedSpendable("moveA",6,"move")==2,
    "Explicit secondary allocations reserve their points plus the primary demand")
conversionEnv.attackAssignmentsTargetCounts=nil
conversionEnv.resourceCardsCombatTargetAcceptsMove=function(guid) return guid=="enemy1" end
conversionEnv.combatConfig.sharedTargetDemand=nil
state.targets.influenceA="ordinaryEnemy"

-- Also test the actual source-consumption loop: its input order must never
-- let a reserved source be consumed before an unassigned one.
local consumeCode=section(reader,
    "local function consumeShared(field,amount)",
    "local function converted(guid,part,original,points,resourceCost)")
local consumeEnv={combatConfig=conversionEnv.combatConfig}
setmetatable(consumeEnv,{__index=_G})
local spend=assert(load([[
return function(sources,field,amount)
    local lateMoveSpent=0
]]..consumeCode..[[
    consumeShared(field,amount)
    return sources
end
]],"Shared source consumption","t",consumeEnv))()
state.targets.moveA="enemy1"
state.explicit.moveA=true
local sourceList={
    {key="moveA",move=4,resources={move=4},details={{key="move",amount=4}}},
    {key="moveB",move=2,resources={move=2},details={{key="move",amount=2}}}
}
spend(sourceList,"move",2)
assert(sourceList[1].move==4 and sourceList[2].move==0,
    "Converting free Move must leave the manually targeted Move unchanged")
state.targets.influenceA="enemy2"
sourceList={
    {key="influenceA",psychicInfluence=4,resources={influence=4},
        details={{key="influence",amount=4}}},
    {key="influenceB",psychicInfluence=3,resources={influence=3},
        details={{key="influence",amount=3}}}
}
spend(sourceList,"influence",3)
assert(sourceList[1].psychicInfluence==4
    and sourceList[2].psychicInfluence==0,
    "Converting free Influence must preserve the assigned Psychic pool")

-- Even when the physical scan changes record order, consuming free Move
-- must choose a consistent source rather than whichever pairs() visited first.
local unordered={
    {key="zFree",move=2,resources={move=2},details={{key="move",amount=2}}},
    {key="aFree",move=2,resources={move=2},details={{key="move",amount=2}}}
}
spend(unordered,"move",2)
assert(unordered[1].move==2 and unordered[2].move==0,
    "A rescan must consume the same unassigned source in key order")

-- Removing a secondary arrow must preserve the original primary. If the
-- primary disappears, the oldest remaining arrow becomes primary, regardless
-- of Lua pairs() enumeration order. Test duplicate arrows to one target too.
local registry={
    ["1"]={id="1",sourceGUID="move4",targetGUID="enemyA"},
    ["2"]={id="2",sourceGUID="move4",targetGUID="enemyB"},
    ["3"]={id="3",sourceGUID="move4",targetGUID="enemyC"}}
local combat={targets={move4="enemyA"},explicit={move4=true}}
local removals={}
local arrowEnv={
    assignmentRegistry=registry,gStates={attackAssignments={}},
    combatConfig={},
    resourceCardsCombatPrimaryTarget=function(key) return combat.targets[key] end,
    resourceCardsCombatForgetSource=function(key,replacement)
        removals[#removals+1]={key=key,target=replacement}
        combat.targets[key]=replacement
        combat.explicit[key]=replacement~=nil or nil
    end,
    refreshRenderedLines=function() end,
    resourceCardsSourceChanged=function() end
}
setmetatable(arrowEnv,{__index=_G})
local remove=assert(load(section(arrows,
    "local function persistAssignments()",
    "function attackAssignmentsBegin(")..
    "\nreturn removeAssignment","Arrow removal","t",arrowEnv))()
remove("2")
assert(combat.targets.move4=="enemyA" and #removals==0
    and #arrowEnv.gStates.attackAssignments==2,
    "Deleting a secondary arrow must not change the primary")
remove("1")
assert(combat.targets.move4=="enemyC" and combat.explicit.move4,
    "Deleting the primary must promote its oldest remaining arrow")
remove("3")
assert(combat.targets.move4==nil and combat.explicit.move4==nil,
    "Deleting the final arrow must clear its calculator allocation")
registry["4"]={id="4",sourceGUID="move4",targetGUID="enemyA"}
registry["5"]={id="5",sourceGUID="move4",targetGUID="enemyA"}
registry["6"]={id="6",sourceGUID="move4",targetGUID="enemyC"}
combat.targets.move4="enemyA"
combat.explicit.move4=true
remove("4")
assert(combat.targets.move4=="enemyA",
    "Removing one duplicate primary arrow must retain the other")
remove("5")
assert(combat.targets.move4=="enemyC",
    "The final primary arrow must promote another saved target")

-- Wings of Night must use the same budget as Agility, including restored
-- arrows and the separate Block-family key of a split Move/Attack reward.
local wingRecords={
    ["878d92"]={combatConversion="agility",resources={move=2}},
    moveA={resources={move=4}},
    normal={resources={move=5}},
    boot={resources={move=2,attack=2},splitTargets={"block","attack"}}
}
conversionEnv.gStates={}
conversionEnv.resourceCardScanBySeat[1].cards=wingRecords
conversionEnv.resourceCardsMoveRole=function(guid)
    return guid=="normal" and "movement" or "combat"
end
conversionEnv.attackAssignmentsTargetGUIDs=function(key)
    return key=="boot#block" and {enemy1=true} or {}
end
state.targets.moveA="enemy1"
state.explicit.moveA=true
local effects,totals={}, {move=13}
local wingEnv=setmetatable({
    gStates=conversionEnv.gStates,monsterPugs={},
    combatEffectAdd=function(result,guid,source,spec) result[guid]=spec end
},{__index=_G})
local finalize=assert(loadfile("src/PlayingGame/PlayerBoard/ResourceTracker/Scanning/ScanFinalization.lua","t",wingEnv))()
finalize.wingsNight({
    pendingWingsNight={{source="wings",targets={"enemy1","enemy2","enemy3"}}},
    records=wingRecords,resourceCardsMoveRole=conversionEnv.resourceCardsMoveRole,
    monsters={enemy1={},enemy2={},enemy3={}},enemyEffects=effects,totals=totals,
    sharedSpendable=conversionEnv.combatConfig.sharedSpendable,
    sharedSourceKey=conversionEnv.combatConfig.sharedSourceKey,
    moveEligible=function(guid) return guid=="enemy1" end
})
assert(effects.enemy1.moveCost==0 and effects.enemy2.moveCost==1
    and effects.enemy3.insufficientMove==true,
    "Only the first two Wings of Night targets are affordable")
assert(wingRecords.moveA.resources.move==4 and wingRecords.boot.resources.move==2
    and wingRecords.normal.resources.move==5 and totals.move==12,
    "Wings of Night preserves reserved and movement-role pools")
local remaining,budget=conversionEnv.combatConfig.conversionFor(1,"agility")
assert(budget==1,"Agility can only spend the one remaining free point")
remaining.attack=1
assert(conversionEnv.gStates.resourceCardConversions["1"].agility.attack==1,
    "Conversion decisions belong to saved game state")
local savedCounters=conversionEnv.gStates.resourceCardConversions
local preview=conversionEnv.combatConfig.conversionFor(1,"agility",true)
preview.attack=0
assert(savedCounters["1"].agility.attack==1,"UI preview never mutates saved counters")

local terrain={mode="set",cost=1}
local terrainRecords={
    movement={resources={move=2},pendingTerrainModifiers={terrain},pendingIgnoreRampagers=true},
    combat={resources={move=2},pendingTerrainModifiers={terrain},pendingSingleSpaceDiscount=1},
    shifted={resources={attack=2},pendingTerrainModifiers={terrain}},
    amulet={resources={},independentTerrain=true,pendingTerrainModifiers={terrain}}
}
local modifiers,flags={}, {singleSpaceDiscount=0}
finalize.playedMovement({
    records=terrainRecords,terrainModifiers=modifiers,movementEffects=flags,
    resourceCardsMoveRole=function(key) return key=="combat" and "combat" or "movement" end,
    objects={},setHighlight=function() end
})
assert(#modifiers==2 and flags.ignoreRampagers and flags.singleSpaceDiscount==0,
    "Only the movement-role source and independent amulet retain terrain effects")

print("Resource scoring, shared Move expenditure, terrain and split-arrow integrity passed")
