-- Run from repo root: lua5.2 tools/test-planning-phase.lua
package.path="src/?.lua;"..package.path
local phase=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningPhase")
local result={observed={{guid="block",resources={block=4}},{guid="rage",resources={attack=2}}},unsupported=0}
local draft={group={},assignments={}}
local dmg={targets={}}
local preview={guid="enemy",armour=3,range=0,rangeDefeat=false,blocked=true,damage=0,
    damagePreview={items={},results={},heroWounds=0,unitWounds=0}}
local function candidate()
    return phase.candidate(preview,result,draft,dmg,{},2,"turn1")
end
local lock=phase.begin(candidate())
assert(lock and phase.check(lock,candidate()))
result.observed[2].resources.attack=4
assert(phase.check(lock,candidate()),"Regular attack can change")
result.observed[1].resources.block=3
assert(not phase.check(lock,candidate()),"Changing early resources invalidates lock")
result.observed[1].resources.block=4
assert(phase.check(lock,candidate()))
preview.damagePreview.heroWounds=9
assert(lock.damage.heroWounds==0,"Frozen damage is a deep copy")
local second=phase.begin(candidate())
assert(second.damage.heroWounds==9 and lock.damage.heroWounds==0)
preview.damagePreview.items={{key="enemy:1",owner="enemy",type="P",damage=3}}
assert(not phase.check(lock,candidate()),"Different incoming attack cannot replace frozen wounds")
preview.damagePreview.items={}
result.unsupported=1
assert(candidate()==nil)
result.unsupported=0
local rows=phase.attackRows({rows={
    {family="block",options={}},
    {family="ranged",target={phase="range"},options={}},
    {key="s#siege",family="siege",options={{key="none"},{key="e#range",enemy="e",phase="range"},{key="e#attack",enemy="e",phase="attack"}}}
}})
assert(#rows==1 and #rows[1].options==2 and rows[1].options[2].phase=="attack")
print("Independent phase lock passed")

-- Verified city participants may freeze supported direct effects, but
-- ordinary off-turn planning remains a reversible numeric-only draft.
local scope={index=2,seat=1,hero="Krang",city="city",round=1,day=true,initiator=1,enemies={"enemy"}}
local entries={{guid="enemy",data={armour=3,attack={P={4}}},settled=true}}
preview.damagePreview.heroWounds=0
preview.damagePreview.results={}
preview.rows={{guid="slow",key="slow#effect1",family="effect1",effect={attackReduce=2},
    target={enemy="enemy",key="enemy#effect1",phase="effect1"},attackSlot=1,slotSignature="slow"}}
result.observed[3]={guid="slow",resources={},powered=true,posture="upright"}
result.manaAssigned={mana="slow"}
assert(not candidate())
local function coop()
    return phase.candidate(preview,result,draft,dmg,{},2,"turn1",scope,entries)
end
local verified=assert(coop())
local frozen=phase.begin(verified)
assert(frozen.coopScope.seat==1 and frozen.coopDefence.effects["slow#effect1"].slot==1)
assert(phase.check(frozen,coop()))
result.observed[2].resources.attack=9
assert(phase.check(frozen,coop()),"Late Attack remains editable")
preview.rows[1].attackSlot=2
assert(not phase.check(frozen,coop()))
preview.rows[1].attackSlot=1
preview.rows[1].effect.attackReduce=3
assert(not phase.check(frozen,coop()))
preview.rows[1].effect.attackReduce=2
result.manaAssigned={otherMana="slow"}
assert(not phase.check(frozen,coop()))
result.manaAssigned={mana="slow"}
preview.damagePreview.heroWounds=1
assert(not phase.check(frozen,coop()),"Co-op wound outcome must remain identical")
preview.damagePreview.heroWounds=0
entries[1].data.attack.P[1]=5
assert(not phase.check(frozen,coop()))
entries[1].data.attack.P[1]=4
scope.city="other"
assert(not phase.check(frozen,coop()))
scope.city="city"
assert(phase.check(frozen,coop()))
assert(not phase.check(frozen,candidate()))
assert(#phase.attackRows(preview)==0,"Split effect targeting cannot survive defence lock")
assert(frozen.coopDefence.effects["slow#effect1"].spec.attackReduce==2)
print("Verified cooperative defence lock and effect isolation passed")

-- The provisional co-op consequence plan is separate from live save state.
local woundPlan=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.CoopWoundPlan")
local damageResolver=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.DamageCalculation").resolution(
    function() return nil end,function() return false end,function() return {} end)
local hero={seatPos=1,mage="Krang",baseHand=5}
local damageItems={{key="enemy:1",owner="enemy",type="P",damage=7,poison=true},
    {key="enemy:2",owner="enemy",type="P",damage=3,paralyse=true}}
local unitMap={u={guid="u",armour=3,level=1,resist={},wounded=false}}
result.coopUnitObservation={units={u={ready=true,unwounded=true,woundCount=0,attached=false,active=false,counts={}}},payments={},day=true,nativeCommandCount=2}
dmg.targets={["enemy:2"]={"u"}}
preview.damagePreview.items=damageItems
preview.damagePreview.results=damageResolver.resolve(damageItems,unitMap,2,
    function(key) return dmg.targets[key] or {} end,nil,nil,false,nil)
preview.damagePreview.heroWounds=4
preview.damagePreview.discard=4
preview.damagePreview.unitWounds=1
preview.damagePreview.paralyse=false
local function woundCandidate()
    return phase.candidate(preview,result,draft,dmg,unitMap,2,"turn1",scope,entries)
end
local woundLock=phase.begin(assert(woundCandidate()))
local provisional=assert(woundPlan.prepare(woundLock,woundCandidate(),hero,nil,nil))
assert(not provisional.complete and provisional.hand==4 and provisional.discard==4)
assert(provisional.units[1].guid=="u" and provisional.units[1].destroyed)
assert(provisional.knockout==nil and provisional.consequences.destroyCount==1)
local normal=assert(woundPlan.prepare(woundLock,woundCandidate(),hero,0,nil))
assert(normal.complete and normal.knockout==false and not normal.consequences.handDiscard)
assert(woundPlan.matches(normal,woundLock,woundCandidate(),hero,0,nil))
local knockout=assert(woundPlan.prepare(woundLock,woundCandidate(),hero,1,nil))
assert(knockout.knockout and not knockout.complete and knockout.consequences.handDiscard)
knockout=assert(woundPlan.prepare(woundLock,woundCandidate(),hero,1,{"attackCard"}))
assert(knockout.complete and knockout.consequences.stagedDiscardCount==1)
assert(not woundPlan.matches(knockout,woundLock,woundCandidate(),hero,1,{"otherCard"}))
assert(not woundPlan.matches(knockout,woundLock,woundCandidate(),hero,0,{}))
assert(not woundPlan.prepare(woundLock,woundCandidate(),{seatPos=3,mage="Krang",baseHand=5},0,nil))
assert(next(normal.ledger.applied)==nil and next(knockout.ledger.cards)==nil)
assert(woundLock.damage.heroWounds==4 and woundLock.damage.results["enemy:2"].units[1].unit.guid=="u")
print("Co-op consequence plan, Poison, Paralysis and Knockout preflight passed")

-- The production snapshot initially accepts only bounded ordinary numeric
-- cards. A private lock or wound total alone cannot be promoted.
local combat=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningCombat")
local basicEntry={guid="a",settled=true,data={name="Test",pugType="green",armour=3,attack={P={4}}}}
local basicScope={seat=1,index=2,hero="Krang",city="city",enemies={"a"}}
local basicResult={unsupported=0,manaEvaluated=true,observed={{guid="card",rule="test",posture="upright",resources={block=4}}}}
local basicDraft={assignments={["card#block"]="a#block"}}
local basicDamage={targets={}}
local basicPreview=combat.calculate({basicEntry},basicResult,basicDraft,{position=function() return {0,1,0} end})
local damageReader=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningDamage")
basicPreview.damagePreview=damageReader.calculate(basicPreview,basicDamage,{},2,{})
local basicCandidate=assert(phase.candidate(basicPreview,basicResult,basicDraft,basicDamage,{},2,"turn",basicScope,{basicEntry}))
local basicLock=phase.begin(basicCandidate)
local plan=assert(woundPlan.prepare(basicLock,basicCandidate,hero,0,nil))
local function production()
    return combat.productionSnapshot(basicLock,basicCandidate,plan,basicPreview,basicResult,{basicEntry},1,
        function() return {0,1,0} end,function() return {cardType="Starting",resourceKey="test"} end,
        function() return {normal={block=4}} end)
end
local snapshot=assert(production())
assert(snapshot.seat==1 and snapshot.sourceKeys.card and snapshot.objectKeys.card)
assert(snapshot.defenseSourceKeys.card and not snapshot.spentRange.card)
assert(snapshot.targets.card=="a" and snapshot.rowBlock[1].allBlocked)
assert(next(snapshot.damageResults)==nil and snapshot.entries[1].guid=="a")
basicResult.observed[1].enemyEffect={attackReduce=2}
assert(not production())
assert(basicLock.early.card.block==4)
print("Bounded production phase reconstruction passed")

-- Grouped Range and Cumbersome Move use production keys and spent resources.
local function buildNumeric(entries,scope,records,assignments,group)
    local r={unsupported=0,manaEvaluated=true,observed=records}
    local d={assignments=assignments,group=group}
    local damageDraft={targets={}}
    local pos=function(guid) return {guid=="b" and 2 or 0,1,0} end
    local preview=combat.calculate(entries,r,d,{position=pos})
    preview.damagePreview=damageReader.calculate(preview,damageDraft,{},2,{})
    local candidate=assert(phase.candidate(preview,r,d,damageDraft,{},2,"turn",scope,entries))
    local lock=phase.begin(candidate)
    local plan=assert(woundPlan.prepare(lock,candidate,hero,0,nil))
    return combat.productionSnapshot(lock,candidate,plan,preview,r,entries,1,pos,
        function() return {cardType="Starting",resourceKey="test"} end,
        function() return {normal={move=2}} end)
end
local groupEntries={{guid="a",settled=true,data={name="A",pugType="green",armour=3,attack={P={3}}}},
    {guid="b",settled=true,data={name="B",pugType="green",armour=3,attack={P={3}}}}}
local groupScope={seat=1,index=2,hero="Krang",city="city",enemies={"a","b"}}
local grouped=assert(buildNumeric(groupEntries,groupScope,
    {{guid="r",posture="upright",resources={siege=6}}},
    {["r#siege"]="group:a,b#range"},{a=true,b=true}))
assert(grouped.joined.b and not grouped.joined.a and grouped.targets.r=="a")
assert(grouped.spentRange.r and grouped.earlyGroups[1].rangeDefeated)
local moveEnemy={guid="a",settled=true,data={name="A",pugType="green",armour=3,attack={P={4}},cumbersome=true}}
local moved=assert(buildNumeric({moveEnemy},basicScope,
    {{guid="m",posture="upright",resources={move=2},moveRole="combat"}},
    {["m#move"]="a#move"},{}))
assert(moved.sourceKeys.m and moved.rowBlock[1].sharedSpent.move.m==2)
local psychicEnemy={guid="a",settled=true,data={name="A",pugType="green",armour=3,attack={M={2}}}}
local psychic=assert(buildNumeric({psychicEnemy},basicScope,
    {{guid="i",posture="upright",resources={influence=3},influenceRole="combat"}},
    {["i#influence"]="a#influence"},{}))
assert(psychic.sourceKeys.i and psychic.rowBlock[1].sharedSpent.influence.i==2)
assert(psychic.sources[1].autoPsychicAllocations.a==2)
print("Grouped Range, Cumbersome and bounded Psychic snapshot fixtures passed")

-- Reconstruct a shared Block and attack reduction on the same physical key.
-- CombatEffects provides the same global accumulator used by the game.
dofile("src/PlayingGame/PlayerBoard/CombatEffects.lua")
local effectEntry={guid="a",settled=true,data={name="Test",pugType="green",armour=3,attack={P={4}}}}
local function effectSnapshot(records,assignments,rule)
    local r={unsupported=0,manaEvaluated=true,observed=records}
    local d={assignments=assignments,group={}}
    local dd={targets={}}
    local pos=function() return {0,1,0} end
    local pv=combat.calculate({effectEntry},r,d,{position=pos})
    pv.damagePreview=damageReader.calculate(pv,dd,{},2,{})
    local c=assert(phase.candidate(pv,r,d,dd,{},2,"turn",basicScope,{effectEntry}))
    local l=phase.begin(c)
    local p=assert(woundPlan.prepare(l,c,hero,0,nil))
    return combat.productionSnapshot(l,c,p,pv,r,{effectEntry},1,pos,
        function() return {cardType="Starting",resourceKey="test"} end,function() return rule end)
end
local shared=assert(effectSnapshot({{guid="slow",posture="upright",powered=false,
    resources={block=2},enemyEffect={attackReduce=2},effectFamily="block"}},
    {["slow#block"]="a#block"},{normal={block=2},enemyEffect={normal={attackReduce=2}}}))
assert(shared.targets.slow=="a" and shared.sourceKeys.slow and shared.coopEffectObjects.slow)
assert(shared.entries[1].coopAttackChoices.slow==1 and shared.rowBlock[1].allBlocked)
local mixed=assert(effectSnapshot({{guid="mixed",posture="upright",resources={block=4,attack=2}}},
    {["mixed#block"]="a#block",["mixed#attack"]="a#attack"},{normal={block=4,attack=2}}))
assert(#mixed.sources==1 and mixed.sources[1].attack==2 and mixed.sources[1].block==4)
print("Shared effect and mixed numeric reconstruction fixtures passed")

-- Basic printed split must preserve the two distinct production keys.
local splitRule={normalChoices={{block=2,attack=1,splitTargets={"block","attack"}}},
    poweredTargetBonuses={}}
local split=assert(effectSnapshot({{guid="steel",posture="upright",powered=false,
    resources={block=2,attack=1},splitTargets=true}},
    {["steel#block"]="a#block",["steel#attack"]="a#attack"},splitRule))
assert(#split.sources==2 and split.targets["steel#block"]=="a" and split.targets["steel#attack"]=="a")
assert(not split.targets.steel)
local dodgeRule={normal={attack=1},powered={attack=2},enemyEffect={normal={attackReduce=2},powered={attackReduce=4}},
    dodgeAttackSplit=true,conditionalAttackNoWounds=true,separateEffectTargetAllSides=true}
local dodge=assert(effectSnapshot({{guid="dodge",posture="upright",powered=true,
    resources={attack=2},enemyEffect={attackReduce=4},dodgeCount=2}},
    {["dodge#effect1"]="a#effect1",["dodge#effect2"]="a#effect2",["dodge#attack"]="a#attack"},dodgeRule))
assert(dodge.targets["dodge#effect1"]=="a" and dodge.targets["dodge#effect2"]=="a")
assert(#dodge.enemyEffects.a.attackReductions==2 and dodge.coopDodgeSources.dodge==2)
assert(dodge.objectKeys.dodge and dodge.sources[1].dodgeConditional)
print("Printed split and Dodge conditional snapshot fixtures passed")

-- Post-damage UI edits target intent only, not the saved defence or resource amounts.
local latePhase=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningPhase")
local scope={seat=2,enemies={"a","b","dead"}}
local receipt={status="complete",scope=scope}
local lock={joined={},objectKeys={frozen=true},earlyEntries={
    {guid="a",name="A"},{guid="b",name="B"},{guid="dead",rangeDead=true}},
    targets={card="a",frozen="a"},coopLateCards={
        card={family="attack",posture="upright",name="Attack"},
        frozen={family="attack",posture="upright",name="Frozen"}}}
local rows=latePhase.committedAttackRows(lock,receipt,scope,function() return true end)
assert(#rows==1 and rows[1].guid=="card" and #rows[1].options==2)
assert(rows[1].target.enemy=="a")
local draft={assignments={["card#attack"]="b#attack"}}
assert(latePhase.saveCommittedAttackTarget(receipt,rows,draft))
assert(receipt.lateTargets["card#attack"]=="b" and lock.targets.card=="a")
rows=latePhase.committedAttackRows(lock,receipt,scope,function() return true end)
assert(rows[1].target.enemy=="b")
assert(#latePhase.committedAttackRows(lock,receipt,scope,function() return false end)==0)
assert(#latePhase.committedAttackRows(lock,receipt,{seat=3},function() return true end)==0)
receipt.status="applying"
assert(#latePhase.committedAttackRows(lock,receipt,scope,function() return true end)==0)
print("Committed late target intent checks passed")

-- Committed projection: aggregate resisted attack before halving, preserve
-- frozen Elusive/Vampiric armour, and never report a final combat verdict.
local combat=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningCombat")
local scope2={seat=2,enemies={"a","b","dead"}}
local receipt2={status="complete",scope=scope2,lateTargets={["card2#attack"]="a"}}
local locked={joined={},objectKeys={},targets={card1="a",card2="b",shot="b"},
    earlyEntries={{guid="a",name="Resistant",data={pResist=true,vampiric=true}},
        {guid="b",name="Other",data={}},{guid="dead",name="Dead",data={},rangeDead=true}},
    earlyGroups={{members={1},entry={data={pResist=true},perks={}},attackArmour=4,rangeTotal=0},
        {members={2},entry={data={},perks={}},attackArmour=3,rangeTotal=0},
        {members={3},entry={data={},perks={}},attackArmour=2,rangeTotal=2,rangeDefeated=true}},
    rowBlock={{damage=3},{damage=0},{damage=0}},
    defenseOutcome={{key="a:1",owner="a",type="P"}},
    damageResults={["a:1"]={heroWounds=1,units={}}},
    coopLateCards={card1={family="attack"},card2={family="attack"},shot={family="ranged"}},
    sources={{guid="card1",key="card1",kind="card",attack=3,resources={attack=3}},
        {guid="card2",key="card2",kind="card",attack=3,resources={attack=3}},
        {guid="shot",key="shot",kind="card",ranged=3,resources={rangedFire=3}}}}
local preview=assert(combat.committedAttackPreview(locked,receipt2,scope2,function() return true end))
assert(preview.enemies[1].attack==3 and preview.enemies[1].armour==5,"Aggregate resistance and Vampiric armour")
assert(preview.enemies[2].attack==3 and preview.enemies[3].rangeDefeat)
assert(not preview.enemies[2].attackSufficient and preview.committedSubtotal)
assert(#preview.attackRows==3 and locked.earlyGroups[1].attackArmour==4)
preview=assert(combat.committedAttackPreview(locked,receipt2,scope2,function(guid) return guid~="card2" end))
assert(preview.enemies[1].attack==1,"Unavailable physical source is excluded")
locked.joined.b=true
locked.earlyGroups={{members={1,2},entry={data={pResist=true},perks={}},attackArmour=7,rangeTotal=0},
    {members={3},entry={data={},perks={}},attackArmour=2,rangeTotal=2,rangeDefeated=true}}
-- A target on a nonleader is never counted twice or silently normalized.
locked.targets.shot="a"
preview=assert(combat.committedAttackPreview(locked,receipt2,scope2,function() return true end))
assert(#preview.enemies==2 and preview.enemies[1].groupSize==2)
assert(preview.enemies[1].attack==6 and preview.enemies[1].armour==8)
assert(#preview.attackRows==0,"Only one surviving group destination")
assert(preview.enemies[2].rangeDefeat)
locked.spentRange={shot=true}
preview=assert(combat.committedAttackPreview(locked,receipt2,scope2,function() return true end))
assert(preview.enemies[1].attack==3,"Spent Ranged excluded")
locked.earlyEntries[2].attackPhaseDestroyed=true
assert(not combat.committedAttackPreview(locked,receipt2,scope2,function() return true end),"Partially destroyed group deferred")
print("Committed melee subtotal projection passed")

-- New post-wound cards are fixed, independent printed effects only.
locked.earlyEntries[2].attackPhaseDestroyed=nil
locked.coopLateNewAllowed=true
locked.coopPreDamageObjects={card1=true,card2=true,shot=true,old=true}
local newData={cardType="Starting",name={"New Attack"}}
local newRule={normal={attackFire=3},powered={attackFire=5}}
local newProof=assert(latePhase.newLateCard(locked,receipt2,"new",newData,newRule))
assert(newProof.family=="attack" and newProof.amount==3)
assert(not latePhase.newLateCard(locked,receipt2,"old",newData,newRule))
assert(not latePhase.newLateCard(locked,receipt2,"new",newData,{normal={attack=2,block=2}}))
assert(not latePhase.newLateCard(locked,receipt2,"new",newData,{normal={attack=2},enemyEffect={}}))
receipt2.lateAddedCards={new=newProof}
preview=assert(combat.committedAttackPreview(locked,receipt2,scope2,function() return true end))
assert(preview.enemies[1].attack==6,"New elemental Attack joins frozen group subtotal")
locked.coopLateNewAllowed=false
assert(not latePhase.newLateCard(locked,receipt2,"new",newData,newRule))
preview=assert(combat.committedAttackPreview(locked,receipt2,scope2,function() return true end))
assert(preview.enemies[1].attack==3,"No new sources after hand discard")
print("New fixed post-damage card projection passed")

locked.coopLateNewAllowed=true
local sideways=assert(latePhase.newLateCard(locked,receipt2,"side",{cardType="Artifact",resourceTracked=false},nil,"sideways"))
assert(sideways.amount==1 and sideways.resources.attack==1)
assert(not latePhase.newLateCard(locked,receipt2,"side",{cardType="Wound"},nil,"sideways"))
local poweredRule={normalChoices={{attack=2},{block=2}},powered={attackFire=4}}
local poweredData={cardType="Starting",color="Red"}
local red={guid="mana",color="Red",kind="Dice"}
local stronger=assert(latePhase.newLateCard(locked,receipt2,"strong",poweredData,poweredRule,"upright",red,true))
assert(stronger.amount==4 and stronger.resources.attackFire==4 and stronger.mana.guid=="mana")
assert(latePhase.newLateCard(locked,receipt2,"strong",poweredData,poweredRule,"upright",nil,true).choice=="attack")
local gold={guid="gold",color="Gold",kind="Dice"}
assert(latePhase.newLateCard(locked,receipt2,"strong",poweredData,poweredRule,"upright",gold,true))
assert(not latePhase.newLateCard(locked,receipt2,"strong",poweredData,poweredRule,"upright",gold,false))
assert(not latePhase.lateManaAvailable({manaMirror={mana="real"}},2,"mana","Dice"))
assert(not latePhase.lateManaAvailable({coopAssaultDice={"mana"}},2,"mana","Dice"))
assert(latePhase.lateManaAvailable({},2,"mana","Dice"))
print("New sideways and powered late-card policy passed")

-- A surviving Unit can retarget independently without changing its frozen ability.
locked.joined={}
locked.earlyGroups={{members={1},entry={data={pResist=true},perks={}},attackArmour=4,rangeTotal=0},
    {members={2},entry={data={},perks={}},attackArmour=3,rangeTotal=0},
    {members={3},entry={data={},perks={}},attackArmour=2,rangeTotal=2,rangeDefeated=true}}
locked.earlyEntries[2].attackPhaseDestroyed=nil
local unitProof={unit={source={guid="unit",key="unit",kind="unit",name="Unit",attack=4,resources={attack=4}},target="a",family="attack",ability=1}}
local unitReceipt={status="complete",scope=scope2,lateTargets={["unit#attack"]="b"}}
local unitPreview=assert(combat.committedAttackPreview(locked,unitReceipt,scope2,function() return false end,unitProof))
assert(unitPreview.enemies[1].attack==0 and unitPreview.enemies[2].attack==4)
assert(#unitPreview.attackRows==1 and unitPreview.attackRows[1].target.enemy=="b")
assert(#unitPreview.attackRows[1].options==2)
assert(latePhase.saveCommittedAttackTarget(unitReceipt,unitPreview.attackRows,{assignments={["unit#attack"]="a#attack"}}))
unitPreview=assert(combat.committedAttackPreview(locked,unitReceipt,scope2,function() return false end,unitProof))
assert(unitPreview.enemies[1].attack==2 and unitPreview.enemies[2].attack==0)
assert(unitProof.unit.target=="a" and unitProof.unit.ability==1)
print("Committed Unit retargeting projection passed")

-- Counterattack is evaluated from committed Block, not current damage or
-- current active seat. The same helper is used by the live card evaluator.
local counterattack={normal={attack=2},powered={attack=4},blockedEnemyAttackBonus={normal=2,powered=3}}
local data={cardType="Advanced Action",color={"Red"}}
local lateLock={coopLateNewAllowed=true,coopPreDamageObjects={},coopBlockedEnemies=2}
local lateReceipt={status="complete"}
local policy=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningPhase")
local normal=assert(policy.newLateCard(lateLock,lateReceipt,"counter",data,counterattack,"upright"))
assert(normal.amount==6 and normal.resources.attack==6)
local powered=assert(policy.newLateCard(lateLock,lateReceipt,"counter",data,counterattack,"upright",
    {guid="red",kind="Dice",color="Red"},true))
assert(powered.amount==10 and powered.resources.attack==10)
assert(counterattack.normal.attack==2 and counterattack.powered.attack==4)
lateLock.coopBlockedEnemies=0
assert(policy.newLateCard(lateLock,lateReceipt,"counter",data,counterattack,"upright").amount==2)
lateLock.coopBlockedEnemies=nil
assert(not policy.newLateCard(lateLock,lateReceipt,"counter",data,counterattack,"upright"))
print("Committed Counterattack bonus passed")

-- A single casting mana pays the normal Spell, not the stronger side.
local catalogFile=assert(io.open("src/Data.lua","r"))
local catalogText=catalogFile:read("*a")
catalogFile:close()
local spellStart=assert(catalogText:find("    -- Spell resources are independent",1,true))
local spellEnd=assert(catalogText:find("    -- Full-size Artifacts use a saved Break toggle",spellStart,true))
local spellRules=assert(load("return {\n"..catalogText:sub(spellStart,spellEnd-1).."\n}"))()
local snow={cardType="Spell",color={"Blue"},name={"Snowstorm","Blizzard"}}
local blue={guid="blue",kind="Figurine",color="Blue"}
local spellProof=assert(policy.newLateCard(lateLock,lateReceipt,"snow",snow,spellRules.spellSnowstorm,"upright",blue,true))
assert(spellProof.family=="ranged" and spellProof.amount==5 and spellProof.resources.rangedIce==5)
assert(spellProof.resources.siegeIce==nil and spellProof.mana.guid=="blue")
assert(policy.newLateCard(lateLock,lateReceipt,"snow",snow,spellRules.spellSnowstorm,"upright",blue,false).amount==5)
assert(policy.newLateCard(lateLock,lateReceipt,"snow",snow,spellRules.spellSnowstorm,"upright",gold,true).amount==5)
assert(not policy.newLateCard(lateLock,lateReceipt,"snow",snow,spellRules.spellSnowstorm,"upright",gold,false))
assert(not policy.newLateCard(lateLock,lateReceipt,"snow",snow,spellRules.spellSnowstorm,"upright",red,true))
assert(not policy.newLateCard(lateLock,lateReceipt,"snow",snow,spellRules.spellSnowstorm,"upright",nil,true))
assert(not policy.newLateCard(lateLock,lateReceipt,"snow",snow,spellRules.spellSnowstorm,"upright",
    {guid="black",kind="Dice",color="Black"},false))
assert(not policy.newLateCard(lateLock,lateReceipt,"snow",snow,spellRules.spellSnowstorm,"upright",
    {guid="storm",kind="Dice",color="StormGold"},true))
assert(not policy.newLateCard(lateLock,lateReceipt,"bolt",snow,spellRules.spellManaBolt,"upright",blue,true))
assert(not policy.newLateCard(lateLock,lateReceipt,"chill",snow,spellRules.spellChill,"upright",blue,true))
assert(not policy.newLateCard(lateLock,lateReceipt,"snow",snow,{normal={rangedIce=5,block=2}},"upright",blue,true))
local withStrongChoice={normal={rangedIce=5},poweredChoices={{siegeIce=8},{attackIce=9}}}
assert(policy.newLateCard(lateLock,lateReceipt,"snow",snow,withStrongChoice,"upright",blue,true).amount==5)
lateLock.coopPreDamageObjects.snow=true
assert(not policy.newLateCard(lateLock,lateReceipt,"snow",snow,spellRules.spellSnowstorm,"upright",blue,true))
lateLock.coopPreDamageObjects.snow=nil

local spellReceipt={status="complete",scope=scope2,lateAddedCards={snow=spellProof},lateTargets={["snow#ranged"]="b"}}
local spellPreview=assert(combat.committedAttackPreview(locked,spellReceipt,scope2,function(guid) return guid=="snow" end))
assert(spellPreview.enemies[1].attack==0 and spellPreview.enemies[2].attack==5)
assert(spellPreview.enemies[3].rangeDefeat and spellPreview.enemies[1].armour==5)
assert(#spellPreview.attackRows==1 and spellPreview.attackRows[1].target.phase=="attack")
assert(spellRules.spellSnowstorm.normal.rangedIce==5 and spellRules.spellSnowstorm.powered.siegeIce==8)
print("Ordinary late Spell casting and committed melee projection passed")

-- New normal Deed choices use the production catalogue's stable IDs.
-- The static definitions are evaluated independently of the live tracker.
local defsEnv={}
setmetatable(defsEnv,{__index=_G})
assert(loadfile("src/Data.lua","t",defsEnv))()
local versatility=assert(defsEnv.cardResourceDefinitions.battleVersatility)
local choiceData={cardType="Advanced Action",color={"Red"}}
local choiceReceipt={status="complete",scope=scope2}
local choiceLock={coopLateNewAllowed=true,coopPreDamageObjects={}}
local proof=assert(policy.newLateCard(choiceLock,choiceReceipt,"versatile",choiceData,versatility,"upright"))
assert(proof.choice=="attack" and proof.amount==2 and #proof.options==2)
choiceReceipt.lateAddedCards={versatile=proof}
local choiceRows=policy.lateCardChoiceRows(choiceReceipt.lateAddedCards)
assert(#choiceRows==1 and choiceRows[1].lateCard and choiceRows[1].selected=="attack")
assert(not policy.selectLateCardChoice(choiceReceipt,choiceRows[1],"block"))
assert(policy.selectLateCardChoice(choiceReceipt,choiceRows[1],"ranged"))
local changed=assert(policy.newLateCard(choiceLock,choiceReceipt,"versatile",choiceData,versatility,"upright"))
assert(changed.choice=="ranged" and changed.amount==1 and changed.family=="ranged" and not changed.resources.block)
assert(proof.choice=="attack" and proof.resources.attack==2)
choiceReceipt.lateAddedCards.versatile=changed
local fakeRow={lateCard=true,guid="missing",options={{key="attack"}}}
assert(not policy.selectLateCardChoice(choiceReceipt,fakeRow,"attack"))
choiceReceipt.status="applying"
assert(not policy.selectLateCardChoice(choiceReceipt,choiceRows[1],"attack"))
choiceReceipt.status="complete"
assert(policy.newLateCard(choiceLock,choiceReceipt,"versatile",choiceData,versatility,"upright",red,true).choice=="ranged")
assert(not policy.newLateCard(choiceLock,choiceReceipt,"linked",choiceData,defsEnv.cardResourceDefinitions.improvisation,"upright"))
assert(not policy.newLateCard(choiceLock,choiceReceipt,"wound",choiceData,defsEnv.cardResourceDefinitions.bloodRage,"upright"))
local rage=assert(policy.newLateCard(choiceLock,choiceReceipt,"rage",choiceData,defsEnv.cardResourceDefinitions.rage,"upright"))
assert(rage.choice=="attack" and rage.amount==2 and #rage.options==1)
assert(#policy.lateCardChoiceRows({rage=rage})==0)
choiceReceipt.lateCardChoices.versatile="block"
assert(policy.newLateCard(choiceLock,choiceReceipt,"versatile",choiceData,versatility,"upright").choice=="attack")
choiceLock.coopPreDamageObjects.versatile=true
assert(not policy.newLateCard(choiceLock,choiceReceipt,"versatile",choiceData,versatility,"upright"))
print("Committed independent normal Deed choice policy passed")

-- A powered choice uses the printed stronger side, not the normal fallback.
local powerLock={coopLateNewAllowed=true,coopPreDamageObjects={}}
local powerReceipt={status="complete",scope=scope2}
local strongChoice=assert(policy.newLateCard(powerLock,powerReceipt,"versatile",choiceData,versatility,"upright",red,true))
assert(strongChoice.choice=="attack" and strongChoice.amount==4 and #strongChoice.options==4)
powerReceipt.lateAddedCards={versatile=strongChoice}
local powerRow=policy.lateCardChoiceRows(powerReceipt.lateAddedCards)[1]
assert(not policy.selectLateCardChoice(powerReceipt,powerRow,"block"))
assert(not policy.selectLateCardChoice(powerReceipt,powerRow,"fireBlock"))
assert(policy.selectLateCardChoice(powerReceipt,powerRow,"fireAttack"))
local fire=assert(policy.newLateCard(powerLock,powerReceipt,"versatile",choiceData,versatility,"upright",red,true))
assert(fire.choice=="fireAttack" and fire.resources.attackFire==3 and fire.resources.attack==nil)
assert(policy.selectLateCardChoice(powerReceipt,powerRow,"siege"))
local siege=assert(policy.newLateCard(powerLock,powerReceipt,"versatile",choiceData,versatility,"upright",red,true))
assert(siege.family=="siege" and siege.amount==2 and siege.mana.guid==red.guid)
assert(policy.newLateCard(powerLock,powerReceipt,"versatile",choiceData,versatility,"upright",gold,true).amount==2)
assert(not policy.newLateCard(powerLock,powerReceipt,"versatile",choiceData,versatility,"upright",gold,false))
assert(not policy.newLateCard(powerLock,powerReceipt,"versatile",choiceData,versatility,"upright",blue,true))
assert(not policy.newLateCard(powerLock,powerReceipt,"versatile",choiceData,versatility,"upright",
    {guid="black",kind="Dice",color="Black"},false))
assert(not policy.newLateCard(powerLock,powerReceipt,"versatile",choiceData,versatility,"upright",
    {guid="storm",kind="Dice",color="StormGold"},true))
local reverted=assert(policy.newLateCard(powerLock,powerReceipt,"versatile",choiceData,versatility,"upright"))
assert(reverted.choice=="attack" and reverted.amount==2)
local force=assert(policy.newLateCard(powerLock,powerReceipt,"force",{cardType="Advanced Action",color={"Green"}},
    defsEnv.cardResourceDefinitions.forceOfNature,"upright",{guid="green",kind="Dice",color="Green"},true))
assert(force.family=="siege" and force.amount==3 and #force.options==1)
assert(not policy.newLateCard(powerLock,powerReceipt,"force",choiceData,defsEnv.cardResourceDefinitions.forceOfNature,"upright"))
assert(not policy.newLateCard(powerLock,powerReceipt,"tempered",choiceData,defsEnv.cardResourceDefinitions.temperedSteel,"upright",red,true))
local used={[red.guid]="versatile"}
assert(policy.matchesLateChoicePayment(siege,"versatile",true,used,{Red=true}))
assert(not policy.matchesLateChoicePayment(siege,"versatile",false,used,{Red=true}))
assert(not policy.matchesLateChoicePayment(siege,"versatile",true,{}, {Red=true}))
assert(not policy.matchesLateChoicePayment(siege,"versatile",true,{other="versatile"},{Red=true}))
assert(not policy.matchesLateChoicePayment(siege,"versatile",true,{[red.guid]="other"},{Red=true}))
assert(not policy.matchesLateChoicePayment(siege,"versatile",true,used,{StormGold=true}))
assert(not policy.matchesLateChoicePayment(siege,"versatile",true,used,{Red=true,Blue=true}))
assert(not policy.matchesLateChoicePayment(siege,"versatile",true,{[red.guid]="versatile",extra="versatile"},{Red=true}))
assert(policy.matchesLateChoicePayment(reverted,"versatile",nil,{},nil))
assert(not policy.matchesLateChoicePayment(reverted,"versatile",nil,used,nil))
assert(not policy.matchesLateChoicePayment(reverted,"versatile",true,{},nil))
print("Committed powered Deed choices and exact payment matching passed")

-- Strong ordinary Spells require two independent physical payments.
local black={guid="night",kind="Dice",color="Black"}
local strongSnow=assert(policy.newLateCard(lateLock,lateReceipt,"snow",snow,spellRules.spellSnowstorm,
    "upright",blue,false,black))
assert(strongSnow.spell and strongSnow.family=="siege" and strongSnow.amount==8
    and strongSnow.resources.siegeIce==8 and strongSnow.resources.rangedIce==nil)
assert(strongSnow.mana.guid==blue.guid and strongSnow.blackMana.guid==black.guid)
assert(not policy.newLateCard(lateLock,lateReceipt,"snow",snow,spellRules.spellSnowstorm,"upright",blue,true,black))
assert(not policy.newLateCard(lateLock,lateReceipt,"snow",snow,spellRules.spellSnowstorm,"upright",blue,nil,black))
assert(not policy.newLateCard(lateLock,lateReceipt,"snow",snow,spellRules.spellSnowstorm,"upright",nil,false,black))
assert(not policy.newLateCard(lateLock,lateReceipt,"snow",snow,spellRules.spellSnowstorm,"upright",gold,false,black))
assert(not policy.newLateCard(lateLock,lateReceipt,"snow",snow,spellRules.spellSnowstorm,"upright",blue,false,
    {guid=blue.guid,kind="Dice",color="Black"}))
assert(not policy.newLateCard(lateLock,lateReceipt,"snow",snow,spellRules.spellSnowstorm,"upright",blue,false,
    {guid="other",kind="Dice",color="StormBlack"}))
assert(not policy.newLateCard(lateLock,lateReceipt,"snow",snow,withStrongChoice,"upright",blue,false,black))
assert(not policy.newLateCard(lateLock,lateReceipt,"bolt",snow,spellRules.spellManaBolt,"upright",blue,false,black))
assert(not policy.newLateCard(powerLock,powerReceipt,"versatile",choiceData,versatility,"upright",red,false,black))
local spellUsed={[blue.guid]="snow",[black.guid]="snow"}
local spellRecord={spellCastPaid=true,powered=true}
assert(policy.matchesLateSpellPayment(strongSnow,"snow",spellRecord,spellUsed))
assert(not policy.matchesLateSpellPayment(strongSnow,"snow",{spellCastPaid=true,powered=false},spellUsed))
assert(not policy.matchesLateSpellPayment(strongSnow,"snow",{spellCastPaid=false,powered=true},spellUsed))
assert(not policy.matchesLateSpellPayment(strongSnow,"snow",spellRecord,{[blue.guid]="snow"}))
assert(not policy.matchesLateSpellPayment(strongSnow,"snow",spellRecord,{[blue.guid]="snow",other="snow"}))
assert(not policy.matchesLateSpellPayment(strongSnow,"snow",spellRecord,{[blue.guid]="snow",[black.guid]="other"}))
assert(not policy.matchesLateSpellPayment(strongSnow,"snow",spellRecord,{[blue.guid]="snow",[black.guid]="snow",extra="snow"}))
assert(policy.matchesLateSpellPayment(spellProof,"snow",{spellCastPaid=true},{[blue.guid]="snow"}))
assert(not policy.matchesLateSpellPayment(spellProof,"snow",spellRecord,spellUsed))
local strongReceipt={status="complete",scope=scope2,lateAddedCards={snow=strongSnow},lateTargets={["snow#siege"]="b"}}
local strongPreview=assert(combat.committedAttackPreview(locked,strongReceipt,scope2,function(guid) return guid=="snow" end))
assert(strongPreview.enemies[1].attack==0 and strongPreview.enemies[2].attack==8)
assert(strongPreview.enemies[3].rangeDefeat and strongPreview.enemies[1].armour==5)
assert(strongPreview.attackRows[1].target.phase=="attack")
-- Physical observation is shared between private preview and active handover.
local mat={}
local spellObj={guid="snow",type="Card",x=0}
local castObj={guid=blue.guid,type=blue.kind,color=blue.color,x=0}
local powerObj={guid=black.guid,type=black.kind,color=black.color,x=0}
local physical={
    readyForXZ=function(obj) return not obj.moving end,
    cardPosture=function(obj) return obj.posture or "upright" end,
    zoneFootprintContainsXZ=function(obj,zone) return zone==mat and not obj.outside end,
    footprint=function(obj) return obj.x end,
    overlaps=function(a,b) return math.abs(a-b)<1 end,
    manaColor=function(obj) return obj.color end
}
local function observe(list,spell,state)
    return policy.observeLateCardPayment(state or {},2,spellObj,mat,list,"upright",spell,physical,{})
end
local ok,castToken,powerToken=observe({spellObj,powerObj,castObj},true)
assert(ok and castToken.guid==blue.guid and powerToken.guid==black.guid)
ok,castToken,powerToken=observe({spellObj,castObj,powerObj},true)
assert(ok and castToken.guid==blue.guid and powerToken.guid==black.guid)
assert(not observe({spellObj,castObj,powerObj},false))
assert(not observe({spellObj,powerObj},true))
assert(not observe({spellObj,castObj,powerObj,{guid="extra",type="Dice",color="Black",x=0}},true))
assert(not observe({spellObj,castObj,powerObj,{guid="extra",type="Dice",color="Blue",x=0}},true))
assert(not observe({spellObj,castObj,powerObj,{guid="otherCard",type="Card",x=0.8}},true))
assert(not observe({spellObj,castObj,powerObj},true,{coopAssaultDice={black.guid}}))
powerObj.moving=true
assert(not observe({spellObj,castObj,powerObj},true))
powerObj.moving=nil
powerObj.outside=true
assert(not observe({spellObj,castObj,powerObj},true))
powerObj.outside=nil
ok,castToken,powerToken=observe({spellObj,castObj},true)
assert(ok and castToken.guid==blue.guid and powerToken==nil)
print("Committed stronger Spell payment, physical observation and melee projection passed")

-- Mana Bolt and Thunderbolt enumerate distinct cast, effect and power roles
-- using the same shared resolver as the live card calculator.
do
    local boltData={cardType="Spell",resourceKey="spellManaBolt",color={"Blue"}}
    local boltRule=spellRules.spellManaBolt
    local boltLock={coopLateNewAllowed=true,coopPreDamageObjects={}}
    local boltReceipt={status="complete",scope=scope2}
    local function bolt(a,b,day,power)
        return policy.newLateCard(boltLock,boltReceipt,"bolt",boltData,boltRule,"upright",a,day,power,b)
    end
    local basic=assert(bolt(blue,red,true))
    assert(basic.choice=="red" and basic.family=="attack" and basic.amount==7 and basic.resources.attackColdFire==7)
    assert(#basic.options==1 and basic.effectMana.guid==red.guid)
    local reverse=assert(bolt(red,blue,true))
    assert(reverse.choice==basic.choice and reverse.amount==basic.amount)
    local strong=assert(bolt(blue,red,false,black))
    assert(strong.amount==10 and strong.resources.attackColdFire==10 and strong.blackMana.guid==black.guid)
    assert(not bolt(blue,red,true,black))
    assert(not bolt(blue,nil,false,black))
    assert(not bolt(blue,blue,true))
    assert(not bolt(red,{guid="green",kind="Dice",color="Green"},true))
    assert(not bolt(blue,gold,false))
    assert(not bolt(blue,{guid="virtual",kind="Dice",color="StormGold"},true))
    local wildcard=assert(bolt(blue,gold,true))
    assert(#wildcard.options==4)
    boltReceipt.lateAddedCards={bolt=wildcard}
    local row=policy.lateCardChoiceRows(boltReceipt.lateAddedCards)[1]
    assert(row.lateCard and policy.selectLateCardChoice(boltReceipt,row,"green"))
    local selected=assert(bolt(blue,gold,true))
    assert(selected.family=="siege" and selected.amount==5 and selected.resources.siegeIce==5)
    assert(not policy.selectLateCardChoice(boltReceipt,row,"block"))
    local white={guid="white",kind="Figurine",color="White"}
    local whiteBolt=assert(bolt(blue,white,false,black))
    assert(whiteBolt.choice=="white" and whiteBolt.family=="ranged" and whiteBolt.amount==9)
    assert(policy.matchesLateSpellPayment(strong,"bolt",{powered=true,spellCastPaid=true},
        {[blue.guid]="bolt",[red.guid]="bolt",[black.guid]="bolt"}))
    assert(not policy.matchesLateSpellPayment(strong,"bolt",{powered=true,spellCastPaid=true},
        {[blue.guid]="bolt",[red.guid]="other",[black.guid]="bolt"}))
    assert(not policy.matchesLateChoicePayment(basic,"bolt",true,{[blue.guid]="bolt"},{Blue=true}))
    local extraObj={guid=red.guid,type=red.kind,color=red.color,x=0}
    local a,m,p,e=policy.observeLateCardPayment({},2,spellObj,mat,
        {spellObj,extraObj,powerObj,castObj},"upright",true,physical,{},true)
    assert(a and m.guid==blue.guid and p.guid==black.guid and e.guid==red.guid)
    local b,m2,p2,e2=policy.observeLateCardPayment({},2,spellObj,mat,
        {spellObj,castObj,powerObj,extraObj},"upright",true,physical,{},true)
    assert(b and policy.sameLatePayment(m,m2) and policy.sameLatePayment(p,p2) and policy.sameLatePayment(e,e2))
    assert(not policy.observeLateCardPayment({},2,spellObj,mat,
        {spellObj,castObj,powerObj,extraObj,{guid="fourth",type="Dice",color="White",x=0}},
        "upright",true,physical,{},true))
    boltReceipt.lateAddedCards={bolt=whiteBolt}
    boltReceipt.lateTargets={["bolt#ranged"]="b"}
    local result=assert(combat.committedAttackPreview(locked,boltReceipt,scope2,function(guid) return guid=="bolt" end))
    assert(result.enemies[2].attack==9 and result.enemies[3].rangeDefeat)
    assert(result.attackRows[1].target.phase=="attack")
end
print("Selectable Mana Bolt/Thunderbolt distinct payment and late melee tests passed")

-- Independent Improvisation may consume only a newly observed tilted Deed.
do
    local data={cardType="Starting",resourceKey="improvisation",color={"Red"}}
    local rule=defsEnv.cardResourceDefinitions.improvisation
    local lock={coopLateNewAllowed=true,coopPreDamageObjects={old=true},objectKeys={frozen=true},
        sourceKeys={spent=true},coopLinks={objects={linked=true}}}
    local receipt={status="complete",scope=scope2}
    local function improv(cost,mana)
        return policy.newLateCard(lock,receipt,"improv",data,rule,"upright",mana,true,nil,nil,cost)
    end
    assert(not improv(nil))
    assert(not improv("improv"))
    assert(not improv("old"))
    assert(not improv("frozen"))
    assert(not improv("spent"))
    assert(not improv("linked"))
    local basic=assert(improv("cost"))
    assert(basic.choice=="attack" and basic.amount==3 and #basic.options==1 and basic.discardGUID=="cost")
    local powered=assert(improv("cost",red))
    assert(powered.choice=="attack" and powered.amount==5 and powered.resources.attack==5)
    assert(policy.matchesLateDiscard(powered,"improv","cost","improv",true))
    assert(not policy.matchesLateDiscard(powered,"improv","other","improv",true))
    assert(not policy.matchesLateDiscard(powered,"improv","cost","other",true))
    assert(not policy.matchesLateDiscard(powered,"improv","cost","improv",false))
    local record={complete=true,powered=true,links={"cost",red.guid}}
    local cost={links={"improv"}}
    assert(policy.matchesLateDiscardRecords(powered,"improv",record,cost,{[red.guid]="improv"}))
    assert(not policy.matchesLateDiscardRecords(powered,"improv",record,cost,{}))
    assert(not policy.matchesLateDiscardRecords(powered,"improv",record,{links={"improv"},resources={attack=1}},
        {[red.guid]="improv"}))
    assert(not policy.matchesLateDiscardRecords(powered,"improv",record,{links={"other"}},
        {[red.guid]="improv"}))
    local obj={guid="improv",type="Card",x=0}
    local payment={guid="cost",type="Card",x=0.8,posture="discard"}
    local token={guid=red.guid,type=red.kind,color=red.color,x=-0.8}
    local function cardData(id)
        if id=="cost" then return {cardType="Starting"} end
    end
    local function observeCost(list)
        return policy.observeLateCardPayment({},2,obj,mat,list,"upright",false,physical,{},false,cardData)
    end
    local ok,m,_,_,d=observeCost({obj,payment,token})
    assert(ok and d=="cost" and m.guid==red.guid)
    assert(not observeCost({obj,token}))
    payment.posture="sideways"
    assert(not observeCost({obj,payment,token}))
    payment.posture="discard"
    payment.moving=true
    assert(not observeCost({obj,payment,token}))
    payment.moving=nil
    token.x=0.3
    assert(not observeCost({obj,payment,token}))
    local other={guid="other",type="Card",x=1.5}
    assert(not observeCost({obj,payment,other}))
    receipt.lateAddedCards={improv=powered}
    receipt.lateTargets={["improv#attack"]="b"}
    local preview=assert(combat.committedAttackPreview(locked,receipt,scope2,function(guid) return guid=="improv" end))
    assert(preview.enemies[2].attack==5 and preview.enemies[3].rangeDefeat)
end
print("Committed Improvisation discard and melee payment tests passed")

-- Independent stronger-side links share the printed production bonus.
do
    local defs=defsEnv.cardResourceDefinitions
    local concentration={cardType="Starting",resourceKey="concentration",color={"Green"}}
    local focus={cardType="Starting",resourceKey="willFocus",color={"Green"}}
    local rage={cardType="Starting",resourceKey="rage",color={"Red"}}
    local swift={cardType="Starting",resourceKey="swiftness",color={"White"}}
    local ice={cardType="Advanced Action",resourceKey="iceBolt",color={"Blue"}}
    local green={guid="green",kind="Dice",color="Green"}
    local lock={coopLateNewAllowed=true,coopPreDamageObjects={old=true},objectKeys={frozen=true}}
    local receipt={status="complete",scope=scope2}
    local function boost(data,support,mana,day,sourceGUID)
        return policy.newLateBoost(lock,receipt,"recipient",data,defs[data.resourceKey],
            sourceGUID or "support",support,defs[support.resourceKey],mana,day)
    end
    local proof=assert(boost(rage,concentration,green,true))
    assert(proof.family=="attack" and proof.amount==6 and proof.resources.attack==6
        and proof.boostGUID=="support" and proof.boostMana.guid==green.guid)
    assert(boost(rage,focus,green,true).amount==7)
    assert(boost(swift,concentration,green,true).resources.ranged==5)
    assert(boost(ice,focus,green,true).resources.rangedIce==6)
    assert(boost(rage,concentration,gold,true).amount==6)
    assert(not boost(rage,concentration,gold,false))
    assert(not boost(rage,concentration,red,true))
    assert(not boost(rage,concentration,nil,true))
    assert(not boost(rage,concentration,green,true,"old"))
    assert(not boost(rage,concentration,green,true,"frozen"))
    assert(not boost(rage,concentration,green,true,"recipient"))
    assert(not boost({cardType="Starting",resourceKey="improvisation"},concentration,green,true))
    assert(not boost({cardType="Advanced Action",resourceKey="battleVersatility"},concentration,green,true))
    assert(not boost({cardType="Starting",resourceKey="determination"},concentration,green,true))
    local targetRecord={complete=true,powered=true,compositeAction=true,links={"support"}}
    local supportRecord={powered=true,links={"recipient",green.guid}}
    local used={[green.guid]="support"}
    assert(policy.matchesLateBoostRecords(proof,"recipient",targetRecord,supportRecord,used))
    assert(not policy.matchesLateBoostRecords(proof,"recipient",targetRecord,supportRecord,{}))
    assert(not policy.matchesLateBoostRecords(proof,"recipient",targetRecord,supportRecord,
        {[green.guid]="support",extra="recipient"}))
    assert(not policy.matchesLateBoostRecords(proof,"recipient",targetRecord,
        {powered=true,links={"recipient"},resources={attack=1}},used))
    assert(not policy.matchesLateBoostRecords(proof,"recipient",
        {complete=true,powered=true,compositeAction=true,links={"other"}},supportRecord,used))
    local obj={guid="recipient",type="Card",x=0}
    local source={guid="support",type="Card",x=0.8}
    local token={guid=green.guid,type=green.kind,color=green.color,x=1.6}
    local function data(id)
        if id=="support" then return concentration end
    end
    local function observe(list)
        return policy.observeLateBoost({},2,obj,mat,list,physical,{},data)
    end
    local id,payment=observe({obj,source,token})
    assert(id=="support" and payment.guid==green.guid)
    assert(not observe({obj,source}))
    assert(not observe({obj,source,token,{guid="extra",type="Card",x=1.5}}))
    token.x=0.5
    assert(not observe({obj,source,token}))
    token.x=1.6
    source.posture="discard"
    assert(not observe({obj,source,token}))
    source.posture="upright"
    token.moving=true
    assert(not observe({obj,source,token}))
    token.moving=nil
    receipt.lateAddedCards={recipient=proof}
    receipt.lateTargets={["recipient#attack"]="b"}
    local preview=assert(combat.committedAttackPreview(locked,receipt,scope2,function(guid) return guid=="recipient" end))
    assert(preview.enemies[2].attack==6 and preview.enemies[3].rangeDefeat)
    assert(#preview.attackRows==1 and preview.attackRows[1].guid=="recipient")
    assert(defs.rage.powered.attack==4 and defs.concentration.poweredLink.bonus==2)
end
print("Committed Concentration/Will Focus fixed offensive link tests passed")
