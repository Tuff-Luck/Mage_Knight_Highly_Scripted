package.path="src/?.lua;"..package.path
dofile("src/PlayingGame/PlayerBoard/CombatEffects.lua")
local root="PlayingGame.PlayerBoard.ResourceTracker."
local M=require(root.."Experimental.PlanningCombat")
local effects=require(root.."Experimental.PlanningEnemyEffects")
local rule={normalChoices={{key="reduce",icon="other"}},enemyEffect={normal={choice="reduce",attackReduce=2}}}
local spec=assert(effects.spec(rule,false,"reduce"))
assert(effects.effectOnly(rule.normalChoices[1]))
assert(not effects.effectOnly({key="reduce",attack=2}))
local unsupported,deferred=effects.spec({enemyEffect={normal={noAttack=true,all=true}}},false)
assert(not unsupported and deferred)
local enemy={guid="a",data={name="Enemy",pugType="green",armour=4,attack={P={5}},brutal=true},settled=true}
local live={position=function(_guid) return {0,1,0} end}
local function run(s,e,resources)
    local observed={{guid="x",resources={},enemyEffect=s}}
    if resources then observed[2]={guid="y",resources=resources} end
    return M.calculate({e or enemy},{observed=observed,unsupported=0},{assignments={}},live)
end
local p=run(spec,nil,{block=3})
assert(not p.deferred and p.blocked and p.damage==0 and p.rows[1].family=="effect")
p=run({armourReduce=2},nil,{ranged=2})
assert(p.rangeDefeat and p.rangeArmour==2)
p=run({noAttack=true})
assert(p.blocked and p.damage==0 and not p.rangeDefeat)
p=run({removeOneAttackAbilities=true})
assert(p.damage==5)
local immune={guid="a",data={name="Leader",pugType="leader",armour=4,attack={P={5}},arcaneImmunity=true},
    settled=true,bossType="leader",bossLevel=2}
p=run({noAttack=true,armourReduce=2},immune)
assert(p.damage==5 and p.armour==4)
p=run({attackReduce=2},immune)
assert(p.damage==3)
local resist={guid="a",data={name="Ice",pugType="green",armour=4,attack={P={5}},iResist=true},settled=true}
p=run({armourReduce=3,iceSpell=true},resist)
assert(p.armour==4)
assert(enemy.data.armour==4 and enemy.data.attack.P[1]==5)
-- Defensive removal uses effective traits in both combat phases, without
-- changing the observed enemy or its site modifiers.
local fortified={guid="a",data={name="Fortified",pugType="green",armour=4,attack={P={5}},fortified=true,pResist=true,fResist=true},settled=true,perks={wallFortified=true}}
assert(effects.spec({enemyEffect={normal={removeFortify=true}}},false))
assert(effects.spec({enemyEffect={normal={removeResist=true}}},false))
assert(effects.spec({enemyEffect={normal={removeFireResist=true}}},false))
p=run({removeFortify=true},fortified,{ranged=8})
assert(p.rangeDefeat and p.rangeFortification==0)
p=run({removeFortify=true,noAttackUnfortified=true},fortified)
assert(p.blocked and p.damage==0)
p=run({removeResist=true},fortified,{attack=4})
assert(p.attack==4 and p.attackSufficient)
p=run({removeFireResist=true},fortified,{attackFire=4})
assert(p.attack==4 and p.attackSufficient)
p=run({removeFireResist=true},fortified,{attack=4})
assert(p.attack==2 and not p.attackSufficient)
local elemental={guid="a",data={name="Resistant",pugType="green",armour=4,attack={P={5}},fResist=true},settled=true}
p=run({removeFireResist=true},elemental,{rangedFire=4})
assert(p.rangeDefeat)
p=run({removeFireResist=true,fireSpell=true},elemental,{attackFire=4})
assert(p.attack==2 and not p.attackSufficient)
assert(fortified.data.fortified and fortified.data.pResist and fortified.data.fResist and fortified.perks.wallFortified)
assert(elemental.data.fResist)
-- The actual reader must export only a selected and paid effect.
local read=require(root.."Experimental.BasicRead")
local policy=require(root.."Experimental.PlanningPolicies")
local shared=require(root.."Experimental.SharedEffects")
gameCards={x={cardType="Advanced Action",resourceKey="test",color={"Blue"}},
    spell={cardType="Spell",resourceKey="testSpell",color={"Blue"}}}
cardResourceDefinitions={test={normalChoices={{attack=2},{key="reduce",icon="other"}},enemyEffect={normal={choice="reduce",attackReduce=2}}},
    testSpell={normalChoices={{key="other"}},enemyEffect={normal={choice="other",noAttack=true}}}}
local physical={readyForXZ=function(_o) return true end,cardPosture=function(_o) return "upright" end,
    footprint=function(_o) return {x=0,z=0,halfX=1,halfZ=1} end,
    manaColor=function(o) return o.color end,isMana=function(o) return o.type=="Dice" end,isOtherEffect=function(_o) return false end}
local function scan(objects,selections)
    local choices=policy.newChoices(selections,physical.cardPosture)
    return read.scan(objects,gameCards,cardResourceDefinitions,physical,{day=true,choices=choices,powered=policy.powered,
        ruleAllowed=shared.ruleAllowed,sharedEffects=shared.new(choices,physical,true),choiceControls=true})
end
local x={guid="x",type="Card",getPosition=function() return {0,1,0} end}
local spell={guid="spell",type="Card",getPosition=function() return {0,1,0} end}
local blue={guid="blue",type="Dice",color="Blue",getPosition=function() return {0,2,0} end}
local result=scan({x},{x={effect="reduce"}})
assert(result.observed[1].enemyEffect and result.observed[1].enemyEffect.attackReduce==2)
assert(#result.choiceRows==1 and #result.choiceRows[1].options==2)
result=scan({x},{x={effect="attack"}})
assert(result.totals.attack==2 and not result.observed[1].enemyEffect)
result=scan({spell},{})
assert(not result.observed[1].enemyEffect)
result=scan({spell,blue},{})
local found
for _,record in ipairs(result.observed) do if record.guid=="spell" then found=record.enemyEffect end end
assert(found and found.noAttack)
print("Planning direct enemy effects, immunity and paid choices passed")

-- Production-shaped mixed effects: Ice Shield shares its Block destination,
-- while Expose has a separate R/S and defensive-effect destination.
gameCards.shield={cardType="Spell",resourceKey="iceShield",color={"Blue"}}
gameCards.expose={cardType="Spell",resourceKey="spellExpose",color={"Blue"}}
cardResourceDefinitions.iceShield={normal={blockIce=3},powered={blockIce=3},
    enemyEffect={powered={armourReduce=3,iceSpell=true}}}
cardResourceDefinitions.spellExpose={normal={ranged=2},separateEffectTarget=true,
    poweredChoices={{key="fortify",ranged=3},{key="resist",ranged=3}},
    enemyEffect={normal={removeFortify=true,removeResist=true},
        powered={{choice="fortify",removeFortify=true,all=true},{choice="resist",removeResist=true,all=true}}}}
local shield={guid="shield",type="Card",getPosition=function() return {0,1,0} end}
local expose={guid="expose",type="Card",getPosition=function() return {0,1,0} end}
local black={guid="black",type="Dice",color="Black",getPosition=function() return {0,3,0} end}
local function nightScan(objects)
    local choices=policy.newChoices({},physical.cardPosture)
    return read.scan(objects,gameCards,cardResourceDefinitions,physical,{day=false,choices=choices,powered=policy.powered,
        ruleAllowed=shared.ruleAllowed,sharedEffects=shared.new(choices,physical,false),choiceControls=true})
end
local function observed(result,guid)
    for _,record in ipairs(result.observed) do if record.guid==guid then return record end end
end
result=nightScan({shield,blue,black})
local shieldRecord=assert(observed(result,"shield"))
assert(shieldRecord.powered and shieldRecord.resources.blockIce==3 and shieldRecord.effectFamily=="block")
assert(shieldRecord.enemyEffect.armourReduce==3 and result.totals.blockIce==3)
local second={guid="b",data={name="Second",pugType="green",armour=5,attack={I={3}}},settled=true}
local draft={assignments={["shield#block"]="b#block"}}
p=M.calculate({enemy,second},result,draft,live)
assert(#p.rows==1 and p.rows[1].family=="block" and p.rows[1].effect and p.rows[1].target.enemy=="b")
assert(p.enemies[1].armour==4 and p.enemies[2].armour==2)
draft.assignments["shield#block"]="a#block"
p=M.calculate({enemy,second},result,draft,live)
assert(p.enemies[1].armour==1 and p.enemies[2].armour==5)
result=nightScan({shield,blue})
assert(result.totals.blockIce==3 and not observed(result,"shield").enemyEffect)
result=nightScan({shield})
assert(not observed(result,"shield").enemyEffect and not result.totals.blockIce)
result=nightScan({expose,blue})
local exposeRecord=assert(observed(result,"expose"))
assert(exposeRecord.resources.ranged==2 and exposeRecord.enemyEffect.removeFortify and not exposeRecord.effectFamily)
draft={assignments={["expose#effect"]="a#effect",["expose#ranged"]="b#range"}}
p=M.calculate({fortified,second},result,draft,live)
assert(#p.rows==2 and p.enemies[1].rangeFortification==0 and p.enemies[2].range==2)
assert(p.enemies[1].range==0 and result.totals.ranged==2)
-- Powered Expose applies its chosen defensive effect globally but still
-- contributes exactly one Ranged Attack 3 to its selected enemy.
result=nightScan({expose,blue,black})
local mass=assert(observed(result,"expose"))
assert(mass.powered and mass.enemyEffect.all and mass.enemyEffect.removeFortify)
assert(result.totals.ranged==3 and not mass.effectFamily)
assert(#result.choiceRows==1 and #result.choiceRows[1].options==2)
local fortifiedSecond={guid="b",data={name="Wall",pugType="green",armour=3,attack={P={3}},fortified=true},settled=true}
draft={assignments={["expose#effect"]="a#effect",["expose#ranged"]="b#range"}}
p=M.calculate({fortified,fortifiedSecond},result,draft,live)
assert(not p.deferred and p.unassigned==0 and #p.rows==2)
assert(p.rows[1].automatic and #p.rows[1].options==0 and not draft.assignments["expose#effect"])
assert(p.enemies[1].rangeFortification==0 and p.enemies[1].range==0)
assert(p.enemies[2].rangeFortification==0 and p.enemies[2].rangeDefeat and p.enemies[2].range==3)
local arrows=require(root.."Experimental.PlanningVisuals").specs(p)
assert(#arrows==1 and arrows[1].targetGUID=="b" and arrows[1].resource=="ranged")
local targets=require(root.."Experimental.PlanningTargets")
draft.cursor="expose#effect"
assert(targets.click(p.rows,draft,"-1")==false)
local choices=policy.newChoices({expose={effect="resist"}},physical.cardPosture)
result=read.scan({expose,blue,black},gameCards,cardResourceDefinitions,physical,{day=false,choices=choices,powered=policy.powered,
    ruleAllowed=shared.ruleAllowed,sharedEffects=shared.new(choices,physical,false),choiceControls=true})
assert(observed(result,"expose").enemyEffect.removeResist and result.totals.ranged==3)
local resistantSecond={}
for key,value in pairs(elemental) do resistantSecond[key]=value end
resistantSecond.guid="b"
p=M.calculate({fortified,resistantSecond},result,{assignments={["expose#ranged"]="a#range"}},live)
assert(p.enemies[1].rangeFortification==2 and p.enemies[1].attack==3)
-- Static all-enemy effects respect protection independently and never stack
-- again on a second scan. Earthquake's explicit "1st" mode preserves its
-- extra fortified reduction even if another source removes fortification.
local globalSpec=assert(effects.spec({enemyEffect={normal={all=true,armourReduce=2}}},false))
local earthquake={all=true,armourReduce=2,armourReduceFortified=4,armourBeforeFortificationRemoval=true}
local fortStrip={all=true,removeFortify=true}
local allResult={observed={{guid="q",resources={},enemyEffect=earthquake},
    {guid="s",resources={},enemyEffect=fortStrip}},unsupported=0}
local highFort={guid="a",data={name="Fort",pugType="green",armour=6,attack={P={3}},fortified=true},settled=true}
local highPlain={guid="b",data={name="Plain",pugType="green",armour=6,attack={P={3}}},settled=true}
for _=1,2 do
    p=M.calculate({highFort,highPlain},allResult,{assignments={}},live)
    assert(not p.deferred and p.unassigned==0 and p.enemies[1].armour==2 and p.enemies[2].armour==4)
end
assert(highFort.data.armour==6 and highFort.data.fortified and highPlain.data.armour==6)
allResult.observed[1].enemyEffect={all=true,armourReduce=2,armourReduceFortified=4}
p=M.calculate({highFort,highPlain},allResult,{assignments={}},live)
assert(p.enemies[1].armour==4 and p.enemies[2].armour==4)
allResult={observed={{guid="q",resources={},enemyEffect={all=true,armourReduce=2,fireSpell=true}}},unsupported=0}
local fireEnemy={guid="b",data=elemental.data,settled=true}
p=M.calculate({enemy,fireEnemy},allResult,{assignments={}},live)
assert(p.enemies[1].armour==2 and p.enemies[2].armour==4)
assert(globalSpec.all and not effects.spec({enemyEffect={normal={all=true,destroy=true}}},false))

assert(not effects.amounts({block=3,conditionalFireAttack=4}))
assert(effects.mode({},true,{attack=3})==nil)
print("Mixed enemy effects, shared and independent targeting passed")

-- Spear Glare: the Block and attack modification retain independent targets.
local spearRule={normalChoices={{attack=2},{block=2}},poweredChoices={{key="block",block=3},
    {key="stripFire",block=3,icon="block",iconOverlay="F"},
    {key="stripBrutal",block=3,icon="block",iconOverlay="B"}},
    separateEffectTargetAllSides=true,enemyEffect={powered={
        {choice="stripFire",stripAttackColor="F",iceSpell=true},
        {choice="stripBrutal",stripAttackTrait="brutal",iceSpell=true}}}}
gameCards.spear={cardType="Advanced Action",resourceKey="spearGlare",color={"Blue"}}
cardResourceDefinitions.spearGlare=spearRule
local spear={guid="spear",type="Card",getPosition=function() return {0,1,0} end}
result=scan({spear,blue},{spear={effect="stripFire"}})
local spearRecord=assert(observed(result,"spear"))
assert(spearRecord.powered and spearRecord.resources.block==3 and spearRecord.enemyEffect.stripAttackColor=="F")
assert(#result.choiceRows==1 and #result.choiceRows[1].options==3)
local multi={guid="a",data={name="Multi",pugType="green",armour=4,attack={F={3},IF={5}},brutal=true},settled=true}
draft={assignments={["spear#block"]="b#block",["spear#effect"]="a#effect"}}
p=M.calculate({multi,second},result,draft,live)
local effectRow=p.rows[2]
assert(effectRow.family=="effect" and effectRow.attackSlot==2 and #effectRow.attackSlots==2)
assert(p.enemies[1].printedAttacks=="F 3, I 5" and p.enemies[2].blocked==false)
local controls=require(root.."Experimental.PlanningObjectControls")
local ctx={combatPreview=p,combatDraft=draft}
assert(controls.cycleAttackSlot(ctx,"spear","effect","-1"))
p=M.calculate({multi,second},result,draft,live)
assert(p.enemies[1].printedAttacks=="P 3, IF 5" and p.rows[2].attackSlot==1)
assert(draft.attackSlots["spear#effect"].index==1)
-- A changed effect choice invalidates the old per-slot preference.
result=scan({spear,blue},{spear={effect="stripBrutal"}})
p=M.calculate({multi,second},result,draft,live)
assert(p.enemies[1].damage==11 and not draft.attackSlots["spear#effect"])
assert(multi.data.attack.F[1]==3 and multi.data.attack.IF[1]==5 and multi.data.brutal)
-- Two drafts cannot share selections or change the catalogue.
local independent={assignments={["spear#block"]="b#block",["spear#effect"]="a#effect"}}
result=scan({spear,blue},{spear={effect="stripFire"}})
p=M.calculate({multi,second},result,independent,live)
assert(p.rows[2].attackSlot==2)
assert(not effects.spec({enemyEffect={normal={all=true,stripAttackColor="F"}}},false))
print("Spear Glare and private attack-slot selection passed")

-- Dodge and Weave: independent reductions and one conditional numeric source.
gameCards.dodge={cardType="Advanced Action",resourceKey="dodgeAndWeave",color={"Blue"}}
cardResourceDefinitions.dodgeAndWeave={normal={attack=1},powered={attack=2},
    enemyEffect={normal={attackReduce=2},powered={attackReduce=4}},dodgeAttackSplit=true,
    conditionalAttackNoWounds=true,separateEffectTargetAllSides=true}
local dodge={guid="dodge",type="Card",getPosition=function() return {0,1,0} end}
local ordinaryA={guid="a",data={name="First",pugType="green",armour=4,attack={P={5}}},settled=true}
local ordinaryB={guid="b",data={name="Second",pugType="green",armour=4,attack={P={5}}},settled=true}
result=scan({dodge,blue},{})
assert(observed(result,"dodge").dodgeCount==2 and result.totals.attack==2)
draft={assignments={["dodge#effect1"]="a#effect1",["dodge#effect2"]="b#effect2"}}
p=M.calculate({ordinaryA,ordinaryB},result,draft,live)
assert(not p.deferred and #p.rows==3 and p.rows[1].hideControl)
assert(p.enemies[1].damage==3 and p.enemies[2].damage==3)
draft.assignments["dodge#effect2"]="a#effect2"
p=M.calculate({ordinaryA,ordinaryB},result,draft,live)
assert(p.enemies[1].damage==1 and p.enemies[2].damage==5)
assert(p.rows[2].attackSlot==1 and p.rows[3].attackSlot==1)
local damageReader=require(root.."Experimental.PlanningDamage")
local damage=damageReader.calculate(p,{targets={}}, {},2,gameCards)
assert(damage.heroWounds>0 and M.resolveDodge(result,damage))
assert(result.totals.attack==0 and observed(result,"dodge").resources.attack==0)
p=M.calculate({ordinaryA,ordinaryB},result,draft,live)
assert(p.enemies[1].attack==0 and p.enemies[1].damage==1 and p.enemies[2].damage==5)
assert(#p.rows==2 and draft.assignments["dodge#effect1"]=="a#effect1" and draft.assignments["dodge#effect2"]=="a#effect2")
local visual=require(root.."Experimental.PlanningVisuals").specs(p)
assert(#visual==1 and visual[1].resource=="other")
result=scan({dodge,blue},{})
assert(not M.resolveDodge(result,{heroWounds=0,unitWounds=2,partial=false}) and result.totals.attack==2)
assert(M.resolveDodge(result,{heroWounds=0,partial=true}) and result.totals.attack==0)
result=scan({dodge},{})
assert(observed(result,"dodge").dodgeCount==1 and result.totals.attack==1)
p=M.calculate({ordinaryA,ordinaryB},result,draft,live)
assert(#p.rows==2 and not draft.assignments["dodge#effect2"])
assert(ordinaryA.data.attack.P[1]==5 and ordinaryB.data.attack.P[1]==5)
result=scan({dodge,blue},{})
local dual={guid="a",data={name="Dual",pugType="green",armour=4,attack={P={5,4}}},settled=true}
draft={assignments={["dodge#effect1"]="a#effect1",["dodge#effect2"]="a#effect2"}}
p=M.calculate({dual},result,draft,live)
assert(p.rows[2].attackSlot==1 and p.rows[3].attackSlot==2)
local secondReduction=p.rows[3]
draft.attackSlots[secondReduction.key]={enemy="a",signature=secondReduction.slotSignature,index=1}
p=M.calculate({dual},result,draft,live)
assert(p.printedAttacks=="P 1, P 4" and p.rows[3].attackSlot==1)
print("Dodge and Weave independent reductions and conditional Attack passed")
