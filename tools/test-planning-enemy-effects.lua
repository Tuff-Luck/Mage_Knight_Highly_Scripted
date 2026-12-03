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
