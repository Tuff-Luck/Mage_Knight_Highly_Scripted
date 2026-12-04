-- Full Resource Tracker assembly audit. Run with Lua 5.2 from the repository root.
-- Historical public and private names are recorded from the pre-refactor
-- baseline (896735a4). This detects accidental global reads/writes after extraction.
local root="src/PlayingGame/PlayerBoard/"
local prefix="PlayingGame.PlayerBoard.ResourceTracker."
local modules=[[
Cards.ActionLinks Cards.CardCallbacks Cards.CardEffects Cards.CrossCardEffects Cards.MovementEffects
Cards.PlayedCardScan Cards.ResourceChoices Cards.SkillEffects Cards.SkillInteractions Cards.SkillLinks Cards.TerrainModifiers
Combat.AttackEligibility Combat.AutomaticPools Combat.BlockCalculation Combat.BossAllocation Combat.CombatInteraction
Combat.CombatTargetPolicy Combat.ConditionalBlockEffects Combat.DamageCalculation Combat.DefendAllocation
Combat.DivisibleResources Combat.EarlyCombatPhase Combat.EnemyEffectRecords Combat.EnemyGroups Combat.EnemyProperties
Combat.ExplosiveBolt Combat.FlameWave Combat.LateCombatPhase Combat.SourceTargetAllocation
Core.Diagnostics Core.HighlightPolicy Core.ObjectEvents Core.PhysicalLinks Core.ResourceOperations Core.State Core.TrackerLifecycle Interface.CardControlOptions
Interface.CardControls Interface.CombatDisplay Interface.CombatEffectDisplay Interface.CombatPanel
Interface.CombatResourceDisplay Interface.CombatRowRenderer Interface.MoveRoleOptions Interface.UnitControls
Scanning.FactionRewardScan Scanning.ManaPayments Scanning.PhysicalObjects Scanning.ScanFinalization
Scanning.ScanObservation Scanning.ScanPayments Scanning.ScanPublication Units.ReadyPolicy
Units.UnitChoices Units.UnitEffects Units.UnitManagement Units.UnitScan Units.UnitSelfWounds
]]
local publicNames=[[
attackAssignmentReadySourceClicked combatBossAutomationActive combatBossLevelCount combatBossSetManual
combatWoundsEndTurnReminder magicTalentManaPayments magicTalentSpellCastingPaid
magicTalentSpellCastingPaymentCount resourceCardsAfterTurnHandoff resourceCardsAmbushLinkTargets
resourceCardsAmbushSourceActive resourceCardsAmbushCombatMoveActive resourceCardsSplitMoveActive resourceCardsAmuletSunRevealActive resourceCardsApplyCombatWounds
resourceCardsArtifactBreakClear resourceCardsArtifactBreakClicked resourceCardsArtifactBroken
resourceCardsArtifactGrailFameClicked resourceCardsArtifactHealUnitsClicked
resourceCardsBattleHardenedAttackClicked resourceCardsBeforeTurnHandoff resourceCardsBlackAllowed
resourceCardsBlockLinkSkillActive resourceCardsBlockLinkTargets resourceCardsChoiceClicked
resourceCardsChoicesRestore resourceCardsChoicesSave resourceCardsCombatAdditionalTargetLimit
resourceCardsCombatAssignSource resourceCardsCombatAssignmentClick resourceCardsCombatCalculatorOn resourceCardsCombatInfluenceDisplay
resourceCardsCombatClearOneUnit resourceCardsCombatCycleAttack resourceCardsCombatEffectArrowKind
resourceCardsCombatForgetSource resourceCardsCombatPage resourceCardsCombatPrimaryTarget
resourceCardsCombatSelectOneUnit resourceCardsCombatTargetAcceptsMove
resourceCardsCombatTargetAcceptsSource resourceCardsCombatTargetObjects
resourceCardsCombatTargetRejectMessage resourceCardsCombatToggleGroup resourceCardsCombatToggleResult
resourceCardsCombatWoundsSkipChanged resourceCardsConfirmCombatWounds resourceCardsStartCoopWoundDelivery
resourceTrackerExperimentBossObservation resourceCardsCoopPlanningIndex resourceCardsConversionClicked
resourceCardsCureCanDraw resourceCardsCurrentMovementEffects resourceCardsCurrentTotals resourceCardsInfluenceActionActive
resourceCardsEffectiveCombatMove resourceCardsEffectiveExploreCost resourceCardsEffectiveMove
resourceCardsEffectiveTerrainCost resourceCardsEffectiveValue resourceCardsEffectiveValueSnapshot resourceCardsEnemyEffectivelyUnfortified
resourceCardsProductionHighlightOwns resourceCardsProductionHighlightColor
resourceCardsEnemyPresent resourceCardsForkedLightningPhaseClicked resourceCardsGeneratedMove
resourceCardsBrowserSpellValid resourceCardsGoldAllowed resourceCardsMaximalEffectBeforeEndTurn resourceCardsMaximalEffectLink
resourceCardsMaximalEffectMark resourceCardsMaximalEffectMarked resourceCardsMaximalEffectMarkerNoop
resourceCardsMaximalEffectOffDrop resourceCardsMaximalEffectSourceManaGUIDs
resourceCardsMaximalEffectSyncMarks resourceCardsMountainLoreEndTurnBonus resourceCardsObjectMoved
resourceCardsObjectPickedUp resourceCardsOnLoad resourceCardsPanelChanged resourceCardsPanelOpen
resourceCardsPanelReady resourceCardsPlayerCanEdit resourceCardsReadySourceLevelLimit
resourceCardsReadySourceValid resourceCardsReadyTargetEligible resourceCardsRefreshCombatEnemies
resourceCardsRecountWoundsClicked resourceCardsRegenerationReadyClicked resourceCardsRequestCombatWounds resourceCardsSeatEnabled resourceCardsTrapCommitReady resourceCardsTranquilityDrawClicked
resourceCardsResetEncounter resourceCardsResetZigguratEncounter resourceCardsReturnedToHand resourceCardsSetSeatEnabled resourceCardsSourceChanged resourceCardsStartingCardControlClicked
resourceCardsSteadyTempoPowered resourceCardsSummonPlan resourceCardsThrowAwayReason resourceCardsTimeBendingPaid
resourceCardsTraceCommand resourceCardsTraceMutation resourceCardsTrainingMode resourceCardsTransformedKey resourceCardsUnderAction
resourceCardsUnitTargetRequiresUnfortified resourceCardsZoneEntered resourceCardsZoneLeft
resourceUnitsAdoptCommand resourceUnitsBorrowedUnitEnded resourceUnitsChoiceClicked
resourceUnitsCommandDropped resourceUnitsCommandOwner resourceUnitsCommandPickedUp
resourceUnitsCommandSpent resourceUnitsPruneHistoricalTargets resourceUnitsReconcileChoiceTargets
resourceUnitsReconcileNewUnit resourceUnitsRecordSpentCommands resourceUnitsRefreshButtons
resourceUnitsResetTurn resourceUnitsRetireUnit resourceUnitsSetCommandSpent resourceUnitsSpentCommands
]]
local privateNames=[[
addResourceAmounts applyLinkedResourceBonus calculateCard calculateSideways calculateSkill canPayDiscard
cardCanPlaySideways cardInSeatPlayArea cardPosture cardRotationOffset cardTerrainEffects choiceAvailable
choiceButtonShown choiceCategory choiceExpandedByGUID choiceHasTargetableCombatResource choiceLetters
chosenEffect clearAll clearChoiceButtons clearHighlight combatApplyAttackReductions combatApplyDefend
combatAssignmentActiveSeat combatAssignmentIconButton combatAssignmentJoined combatAssignmentRefreshRows
combatAssignmentRowIndices combatAssignmentRowTargets combatAssignmentSlotSources combatAssignmentSources
combatAssignmentState combatAttackChoiceByRow combatAttackTotal combatBlockEfficient combatBlockLegal
combatBlockResult combatBlockSpent combatBossIdentity combatBossPhasePlan combatCalcOn combatCalcShutdown
combatCalcUpdate combatCompactResultLines combatConfig combatConversionReserved combatCumbersomeActive
combatDamageNotes combatDamageResolve combatDamageUnits combatDefeatFameRep combatDetailPhase
combatEffectChosenEnemy combatEffectOf combatEffectTargetEligible combatEnemyAttacks combatEnemyData
combatEnemyFortificationCount combatEnemyHasTrait combatEnemyInPlay combatEnemyOffenceTraits
combatEnemyPage combatEnemyPrintedAttacks combatEnemyResists combatEnemyTraitsText
combatEntryHasCumbersome combatExpandedResults combatForgetPhysicalSourceTargets combatFrozenCopy
combatGUIDHasCumbersome combatGroupAttackLine combatGroupEntry combatGroupResourceRows
combatGroupTraitsText combatHardenedAttackOptions combatHeroArmour combatIsSummonedToken
combatKeepHeldEnemies combatNatureVengeanceBlockBonus combatNearestEnemyGUID combatOneUnitChosen
combatOneUnitSelect combatOrderedReductions combatPanelSetAttribute combatPhaseLock
combatPhaseLockSources combatPlayMonsters combatPsychicActive combatRangeGroupEntry combatRangeResult
combatReductionActiveSource combatReductionAttackChoice combatReductionChoiceIcon combatRich
combatSetDefenderDecal combatSolveBlocks combatSourceArrowKind combatSourceKeepsLock
combatSummonedAttackPrevented combatSummonedFor combatSyncDefenderMark combatTrackedEnemies
combatTrackedSeat combatTypeRich combatUnitResists combatUnitSitePermits combatUnitSiteRestriction
combatWoundsText convertedManaMatchesCard currentChoice currentLandBlockValue currentSpellTerrain
effectHasTrackedResource effectManaPossibilities effectManaPowerColors enemyPrintedIconBonus
enemyPrintedPossessAttack factionRewardForObject footprint guessInitialCardChoice inventorySetChoice
linkedColorChoices manaColor manaInsideFootprint matchesCardMana matchingSidewaysMana
matchingSidewaysPaymentMana overlapArea overlaps ownedSkillAtSeat puppetResourceOptions queueSeat
refreshCombatEnemyPanel removeChoiceButtons renderSeat resolveActionLinks resolveManaSkillLinks
resolveSkillCardLinks resourceCardsApplyFameRep resourceCardsCombatNightFromEnemies
resourceCardsDetailsOpen resourceCardsHideAutomaticEnemyTarget resourceCardsIgnoreSiteFortification
resourceCardsMoveByRole resourceCardsMoveRole resourceCardsRawValue resourceCardsRecruitInfluenceBonus
resourceCardsRelevantZone resourceCardsSyncInteractionPower resourceCardsUsesDayMana
resourceCardsWeatherTerrainEffects resourceChoiceColumn resourceChoiceFamilies resourceChoiceRank
resourceObjectKind resourceUnitsCancelMovedCommand resourceUnitsRebuildFromTable
scheduleChoiceResetAfterPlay scheduleSeatRender selectedResourceByGUID setHighlight showChoiceButtons
showUnitAbilityButtons shown sideChoices sidewaysManaAvailable sidewaysModifierValue skillChoiceFamily
skillChoicePositions skillChoicesForCurrentTurn skillUsesDayStrength terrainEffectActive
terrainEffectApplies terrainModifierPrecedes trackerChoiceScores trackerPrivate unitAbilityPaid
unitAbilityTargetCategory unitAbilityTargetKey unitManaCounts unitManaDecision unitManaSignature
weatherTerrain
]]
local private={}
for name in privateNames:gmatch("%S+") do private[name]=true end
local expected={}
for name in publicNames:gmatch("%S+") do expected[name]=true end

-- Compile each real module and inspect the _ENV accesses. A formerly private
-- coordinator helper must be passed explicitly, never fall through to _ENV.
-- unitResourceDefinitions is deliberately also an authoritative global.
local compiler
for _,name in ipairs({"luac5.2","luac52","luac"}) do
    local probe=io.popen(name.." -v 2>&1")
    local version=probe:read("*a")
    probe:close()
    if version:find("Lua 5.2",1,true) then compiler=name break end
end
assert(compiler,"Lua 5.2 compiler required for module assembly audit")
local violations={}
local environmentReads=0
local function checkGlobals(path)
    local pipe=assert(io.popen(compiler..' -l -p "'..path..'"'))
    local listing=pipe:read("*a")
    assert(pipe:close(),"Compiler failed: "..path)
    for line in listing:gmatch("[^\n]+") do
        local name=line:match('[_]ENV%s+"([%w_]+)"')
        if name then environmentReads=environmentReads+1 end
        if name and private[name] then
            violations[#violations+1]=path..": "..name.." ("..line..")"
        end
    end
end
for name in modules:gmatch("%S+") do checkGlobals(root.."ResourceTracker/"..name:gsub("%.","/")..".lua") end
checkGlobals(root.."CardRecognition.lua")
assert(environmentReads>100,"Compiler listing did not expose global references")
assert(#violations==0,"Private helper escaped into globals:\n"..table.concat(violations,"\n"))

-- Load the entire coordinator, not extracted snippets. No TTS calls should
-- occur during module initialization. Data and UnitResources are already loaded
-- in TTS; supply their catalogs and callback publisher, not permissive fake globals.
local env=setmetatable({unitResourceDefinitions={},skillResourceDefinitions={},publishPublicUICallbacks=function(callbacks)
    for name,callback in pairs(callbacks) do assert(type(callback)=="function",name) end
end},{__index=_G})
local loaded,loading={},{}
local combinedFactories={
    ["PlayingGame.PlayerBoard.ResourceTracker.Interface.CombatPanel"]={"renderer"},
    ["PlayingGame.PlayerBoard.ResourceTracker.Combat.EnemyProperties"]={"attacks","defences"},
    ["PlayingGame.PlayerBoard.ResourceTracker.Combat.DamageCalculation"]={"preparation","resolution"},
    ["PlayingGame.PlayerBoard.ResourceTracker.Combat.BlockCalculation"]={"solver","results"},
}
local function checkedFactory(name,factory)
    return function(...)
        for index=1,select("#",...) do
            assert(select(index,...)~=nil,name..": nil factory dependency "..index)
        end
        return factory(...)
    end
end
env.require=function(name)
    assert(not loading[name],"Circular require: "..name)
    if loaded[name]~=nil then return loaded[name] end
    assert(name:sub(1,#prefix)==prefix,"Unexpected tracker dependency: "..name)
    loading[name]=true
    local result=assert(loadfile("src/"..name:gsub("%.","/")..".lua","t",env))()
    loading[name]=nil
    assert(result~=nil,"Module returned nil: "..name)
    if type(result)=="function" then
        result=checkedFactory(name,result)
    elseif combinedFactories[name]~=nil then
        for _,member in ipairs(combinedFactories[name]) do
            assert(type(result[member])=="function",name.." missing factory "..member)
            result[member]=checkedFactory(name.."."..member,result[member])
        end
    end
    loaded[name]=result
    return result
end
assert(loadfile(root.."CardRecognition.lua","t",env))()
for name in modules:gmatch("%S+") do
    assert(loaded[prefix..name]~=nil,"Unreachable tracker module: "..name)
end
for name in pairs(expected) do assert(type(rawget(env,name))=="function","Lost public function: "..name) end
for name,value in pairs(env) do
    if type(value)=="function" and name~="require" and name~="publishPublicUICallbacks" then
        assert(expected[name],"Unexpected public function: "..name)
    end
    assert(not private[name],"Private state leaked into Global: "..name)
end

-- Exercise Mountain Lore through the actual public function. The isolated
-- older regression supplied overlapArea directly and hid a forward-local bug.
local function card(guid,x)
    return {guid=guid,type="Card",is_face_down=false,
        getRotation=function() return {0,180,0} end,
        getPosition=function() return {x,1,0} end,
        getBounds=function() return {size={2,1,3}} end}
end
local lore=card("d3995b",0)
local concentration=card("450552",1.4)
local maximal=card("8fac50",1.4)
local function token(color,x)
    return {type="Figurine",color=color,getPosition=function() return {x,1,0} end}
end
local objects={}
env.gStates={turnNumber=1,firstStarted=false}
env.turnOrder={{seatPos=1}}
env.playerPlayAreas={"zone"}
env.getObjectFromGUID=function(guid)
    if guid=="zone" then return {getObjects=function() return objects end} end
end
local terrain="mountain"
env.fracturedLandsTeleportSourcePosition=function(turn) return {0,1,0} end
env.runtimeMapHexAtPosition=function(position) return nil,nil,nil,nil,nil,nil,terrain end
env.isManaTokenFigurine=function(obj) return obj.type=="Figurine" end
env.manaTokenColor=function(obj) return obj.color end
env.gameCards={
    [lore.guid]={cardType="Advanced Action",color="Green",resourceKey="mountainLore"},
    [concentration.guid]={cardType="Starting",color="Green",resourceKey="concentration"},
    [maximal.guid]={cardType="Advanced Action",color="Red",resourceKey="maximalEffect"}
}
env.cardResourceDefinitions={
    concentration={poweredLink={mode="stronger"}},
    maximalEffect={requiredLink={mode="repeat",normalCount=3,poweredCount=2}}
}
objects={lore,concentration,token("Green",2.1)}
assert(env.resourceCardsMountainLoreEndTurnBonus(1)==2,"Closed tracker Concentration link")
objects={lore,maximal,token("Red",2.1)}
assert(env.resourceCardsMountainLoreEndTurnBonus(1)==4,"Closed tracker powered Maximal Effect")
terrain="hills"
objects={lore,maximal}
assert(env.resourceCardsMountainLoreEndTurnBonus(1)==3,"Closed tracker normal Maximal Effect")
assert(rawget(env,"overlapArea")==nil,"Geometry helper must not leak into Global")

-- Exercise the actual coordinator and Block solver together. The earlier
-- automatic-pool test used mock probes and could miss integration failures.
local function upvalue(fn,wanted)
    for index=1,100 do
        local name,value=debug.getupvalue(fn,index)
        if name==wanted then return value end
        if name==nil then break end
    end
    error("Missing upvalue "..wanted)
end
local config=upvalue(env.resourceCardsCombatAssignSource,"combatConfig")
local runtime=upvalue(config.planAutomaticPools,"trackerPrivate")
-- Load the actual Vampiric calculation, rather than mock the Armour increase.
assert(loadfile(root.."CombatEffects.lua","t",env))()
env.attackAssignmentsDamageTargetsOf=function() return {} end
local function observation(units)
    return {units=units or {},commands=0,otherWounds=0}
end
local originalEarlyResolve=runtime.earlyCombatPhase.resolve
local previewCalls=0
runtime.earlyCombatPhase.resolve=function(entries,groups,allocated,emptyTarget,rangedBeforeBlock,profiler)
    assert(profiler==runtime,"Automatic allocation preview must pass the early-phase profiler")
    previewCalls=previewCalls+1
    return originalEarlyResolve(entries,groups,allocated,emptyTarget,rangedBeforeBlock,profiler)
end
local assignment=upvalue(env.resourceCardsCombatAssignSource,"combatAssignmentState")
assignment.seat=1
local enemyData={diggers={name="Diggers",armour=3,attack={P={3}},fortified=true},
    hags={name="Cursed Hags",armour=5,attack={P={3}},poison=true}}
env.monsterPugs=enemyData
local entries={}
for _,guid in ipairs({"diggers","hags"}) do
    local data=enemyData[guid]
    entries[#entries+1]={guid=guid,data=data,perks={},name=data.name,
        baseArmour=data.armour,elusiveArmour=data.armour*2,x=#entries}
end
local diplomacyKey="8c3de6#convertBlock"
local arrows={[diplomacyKey]={diggers=true},rage={diggers=true},determination={diggers=true}}
env.attackAssignmentsTargetGUIDs=function(key) return arrows[key] or {} end
env.attackAssignmentsTargetCounts=function(key) return arrows[key] or {} end
env.attackAssignmentsIsTargeting=function() return false end
env.attackAssignmentsEnsureTarget=function(key,guid)
    arrows[key]=arrows[key] or {} arrows[key][guid]=true
end
env.attackAssignmentsClearForObject=function(key) arrows[key]=nil end
env.attackAssignmentsOrderedTargets=function()
    return {{sourceKey=diplomacyKey,targetGUID="diggers"}}
end
for key in pairs(arrows) do assignment.targets[key]="diggers" assignment.explicit[key]=true end
local function source(key,amount)
    return {guid=key,key=key,name=key,kind="card",ranged=0,siege=0,
        block=amount or 0,attack=0,move=0,psychicInfluence=0,
        resources={block=amount or 0},details=amount and amount>0 and
            {{text="Block "..amount,amount=amount,key="block",family="block",icon="MKChoiceBlock",typeKey="P"}} or {}}
end
local function calculate(extraBlock)
    -- The zero-value card was absent from the previous pass and its ordinary
    -- target may be cleared. Recreate its real arrow when it is played again.
    if extraBlock>0 then
        arrows.determination={diggers=true}
        assignment.targets.determination="diggers"
        assignment.explicit.determination=true
    end
    local permission=source(diplomacyKey)
    permission.guid="8c3de6"
    permission.autoConversion=true
    permission.convertedFamily,permission.convertedResource,permission.convertedAmount="block","block",0
    permission.details={{text="block 0",key="block",family="block",amount=0,icon="MKChoiceBlock",typeKey="P"}}
    local influence=source("8c3de6")
    influence.autoInfluencePool=2
    local sources={source("rage",2),source("determination",extraBlock),influence,permission}
    config.planAutomaticPools(1,entries,sources,nil,observation())
    return permission
end
assert(calculate(0).convertedAmount==1,"Diplomacy fills exactly the remaining Block")
assert(calculate(2).convertedAmount==0,"Ordinary Block refunds the automatic spend")
assert(calculate(0).convertedAmount==1,"Removing Block restores the allocation")
assert(previewCalls>=3,"Diplomacy refund regression must exercise early combat preview")
runtime.earlyCombatPhase.resolve=originalEarlyResolve
print("Automatic Diplomacy coordinator and real solver regression passed")

-- Agility has an ordinary Move pool plus independent conversion permissions.
-- Drive the real coordinator and melee/ranged solver rather than mock totals.
local agilityKey="878d92#convertAttack"
local rangedKey="878d92#convertRanged"
local function agilitySources(extraAttack,powered)
    local move=source("878d92")
    move.move=powered and 4 or 2
    move.autoMovePool=move.move
    move.resources={move=move.move}
    move.details={{text="Move "..move.move,amount=move.move,key="move",family="move",icon="MKChoiceMove"}}
    local function permission(key,family)
        local p=source(key)
        p.guid="878d92" p.autoConversion=true
        p.convertedFamily,p.convertedResource,p.convertedAmount=family,family,0
        p.resources={[family]=0}
        p.details={{text=family.." 0",amount=0,key=family,family=family,typeKey="P"}}
        return p
    end
    local melee=permission(agilityKey,"attack")
    local ranged=permission(rangedKey,"ranged")
    local ordinary=source("ordinary")
    ordinary.attack=extraAttack ordinary.resources={attack=extraAttack}
    ordinary.details={{text="Attack "..extraAttack,amount=extraAttack,key="attack",family="attack",typeKey="P"}}
    local sources={move,melee,ordinary}
    if powered then sources[#sources+1]=ranged end
    return sources,move,melee,ranged
end
local function calculateAgility(extraAttack,powered)
    assignment.targets={} assignment.explicit={}
    arrows={[agilityKey]={diggers=true},ordinary={diggers=true}}
    local ordered={{sourceKey=agilityKey,targetGUID="diggers"}}
    if powered then
        arrows[rangedKey]={hags=true}
        ordered[#ordered+1]={sourceKey=rangedKey,targetGUID="hags"}
    end
    for key,targets in pairs(arrows) do
        assignment.targets[key]=next(targets) assignment.explicit[key]=true
    end
    env.attackAssignmentsOrderedTargets=function() return ordered end
    local sources,move,melee,ranged=agilitySources(extraAttack,powered)
    local result=config.planAutomaticPools(1,entries,sources,nil,observation())
    return result,move,melee,ranged
end
local result,move,melee=calculateAgility(0,false)
assert(melee.convertedAmount==2 and move.move==0 and result.attack==2,"Agility uses its own default Combat Move")
result,move,melee=calculateAgility(2,false)
assert(melee.convertedAmount==1 and move.move==1,"Ordinary Attack refunds surplus Combat Move")
local ranged
result,move,melee,ranged=calculateAgility(0,true)
assert(ranged.convertedAmount==2 and melee.convertedAmount==0 and move.move==0,
    "Powered Agility shares the pool and spends two Move per Ranged Attack")
print("Automatic Agility coordinator and real solver regression passed")

-- Use the actual phase solvers on a five-level enemy, not a mock threshold.
local function calculateBossAgility(kind,generated,extra,fortified,bossType)
    local guid="boss"
    local data={name="Test Leader",armour=3,attack={P={3}},fortified=fortified}
    enemyData[guid]=data
    local bossEntries={{guid=guid,name=data.name,data=data,perks={},
        baseArmour=3,elusiveArmour=6,x=1,bossLevel=5,bossType=bossType or "leader"}}
    local sources,payer,melee,ranged=agilitySources(0,true)
    payer.move=generated payer.autoMovePool=generated
    payer.resources.move=generated payer.details[1].amount=generated
    local ordinary=sources[3]
    ordinary[kind]=extra
    ordinary.resources={[kind]=extra}
    ordinary.details={{text=kind.." "..extra,amount=extra,key=kind,family=kind,typeKey="P"}}
    local key=kind=="ranged" and rangedKey or agilityKey
    arrows={[key]={[guid]=true},ordinary={[guid]=true}}
    assignment.targets={[key]=guid,ordinary=guid}
    assignment.explicit={[key]=true,ordinary=true}
    env.attackAssignmentsOrderedTargets=function() return {{sourceKey=key,targetGUID=guid}} end
    local summary=config.planAutomaticPools(1,bossEntries,sources,nil,observation())
    return summary,payer,kind=="ranged" and ranged or melee
end
local summary,payer,permission=calculateBossAgility("attack",8,0,false)
assert(permission.convertedAmount==6 and payer.move==2 and summary.moveSpent==6,
    "Leader receives two levels with two Move refunded")
summary,payer,permission=calculateBossAgility("attack",8,2,false)
assert(permission.convertedAmount==7 and payer.move==1,
    "Ordinary Attack changes the best reachable level reduction")
summary,payer,permission=calculateBossAgility("attack",2,0,false)
assert(permission.convertedAmount==0 and payer.move==2,"No additional level means no conversion")
summary,payer,permission=calculateBossAgility("attack",17,0,false)
assert(permission.convertedAmount==15 and payer.move==2,"Full Leader defeat uses only enough Attack")
summary,payer,permission=calculateBossAgility("ranged",17,0,false,"dragon")
assert(permission.convertedAmount==6 and payer.move==5 and summary.moveSpent==12,
    "Dragon head receives two levels at two Move per Ranged Attack")
summary,payer,permission=calculateBossAgility("ranged",17,0,true)
assert(permission.convertedAmount==0 and payer.move==17,"Fortified boss cannot receive Agility Ranged")
print("Automatic Agility boss-level coordinator regression passed")

-- Run automatic permissions through real Damage and late-Attack preparation.
-- Damage must not mutate the caller's entries, Unit observation or phase snapshot.
local function lateCase(data,attack,generated,configure,units)
    local guid="late"
    enemyData[guid]=data
    local caseEntries={{guid=guid,name=data.name,data=data,perks={},
        baseArmour=data.armour,elusiveArmour=data.armour*2,x=1}}
    local sources,payer,permission=agilitySources(attack,true)
    payer.move=generated payer.autoMovePool=generated
    payer.resources.move=generated payer.details[1].amount=generated
    arrows={[agilityKey]={[guid]=true},ordinary={[guid]=true}}
    assignment.targets={[agilityKey]=guid,ordinary=guid}
    assignment.explicit={[agilityKey]=true,ordinary=true}
    env.attackAssignmentsOrderedTargets=function() return {{sourceKey=agilityKey,targetGUID=guid}} end
    env.attackAssignmentsDamageTargetsOf=function() return {} end
    if configure then configure(sources) end
    local previous=config.phasePreview
    local summary=config.planAutomaticPools(1,caseEntries,sources,nil,observation(units))
    assert(caseEntries[1].baseArmour==data.armour,"Automatic preview must not mutate live Armour")
    assert(config.phasePreview==previous,"Automatic preview must not replace the actual phase snapshot")
    return permission.convertedAmount,payer.move,summary
end

local spent,left=lateCase({name="Vampiric enemy",armour=3,attack={P={3}},vampiric=true},2,4)
assert(spent==3 and left==1,"Vampiric Armour gain must raise the Agility spend from one to three")
spent,left=lateCase({name="Paralyzing enemy",armour=3,attack={P={3}},paralyse=true},2,4)
assert(spent==0 and left==4,"An unplayed Agility cannot manufacture Attack after Paralysis")
spent,left=lateCase({name="Knockout enemy",armour=3,attack={P={10}}},2,4)
assert(spent==0 and left==4,"An unplayed Agility cannot manufacture Attack after Knockout")
local units={ordinary={guid="ordinary",name="Unit",armour=3,level=1,resist={},wounded=false}}
spent,left=lateCase({name="Wounding enemy",armour=3,attack={P={3}}},3,4,function(sources)
    sources[3].kind="unit"
    env.attackAssignmentsDamageTargetsOf=function() return {"ordinary"} end
end,units)
assert(spent==3 and left==1,"A wounded Unit's earlier planned Attack must not reduce Agility spend")
assert(units.ordinary.wounded==false,"Automatic preview must not mutate observed Unit state")
spent,left=lateCase({name="Enemy",armour=5,attack={P={3}}},1,4,function(sources)
    sources[3].combatWoundAttack={maxWounds=5,perWound=1,copies=1,baseCredit=0}
end)
assert(spent==2 and left==2,"An Attack bonus earned from Wounds must refund surplus Move")
print("Automatic Damage and late Attack coordinator regression passed")

-- An automatic Psychic target must participate in the very first planner
-- invocation, before the real calculator's ordinary row allocation occurs.
local originalObjectLookup=env.getObjectFromGUID
local positions={autoInfluence=0,ordinaryEnemy=1,nearPsychic=3,farPsychic=6}
env.getObjectFromGUID=function(guid)
    if positions[guid]~=nil then
        return {getPosition=function() return {positions[guid],0,0} end}
    end
    return originalObjectLookup(guid)
end
local psychicEntries={}
for _,guid in ipairs({"ordinaryEnemy","nearPsychic","farPsychic"}) do
    local data={name=guid,armour=3,attack=guid=="ordinaryEnemy" and {P={3}} or {M={3}}}
    enemyData[guid]=data
    psychicEntries[#psychicEntries+1]={guid=guid,data=data,perks={},name=guid,
        baseArmour=3,elusiveArmour=6,x=positions[guid]}
end
assignment.targets={} assignment.explicit={} arrows={}
env.attackAssignmentsOrderedTargets=function()
    local result={}
    for key,targets in pairs(arrows) do
        for guid in pairs(targets) do result[#result+1]={sourceKey=key,targetGUID=guid} end
    end
    return result
end
local auto=source("autoInfluence")
auto.autoPsychic=true auto.autoInfluencePool=4 auto.resources={influence=4}
local firstPlan=config.planAutomaticPools(1,psychicEntries,{auto},nil,observation())
assert(arrows.autoInfluence.nearPsychic and not arrows.autoInfluence.ordinaryEnemy,
    "First scan publishes nearest eligible Psychic target")
assert(firstPlan~=nil and firstPlan.psychic==3 and auto.autoPsychicAllocations.nearPsychic==3,
    "First scan allocates only the needed Influence")
print("First-scan automatic Combat Influence regression passed")

print("Resource Tracker module assembly, lexical boundaries, public API and Mountain Lore audit passed")
