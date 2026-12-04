package.path="src/?.lua;"..package.path
local policy=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.CoopUnitCommitment")
local state={units={{guid="u",ready=false,unwounded=true,woundCount=0}},nativeCommandCount=2}
local context={unitActive={u=true},unitDisplayedChoices={u=1}}
local observation=assert(policy.observe(state,context,{}, {},true))
local unit={guid="u",armour=3,level=2,resist={F=true},wounded=false,arcaneImmunity=false,arcaneVulnerability=false}
local units={u=unit}
local result={coopUnitObservation=observation,observed={{guid="u",rule="unit",posture="activated",resources={block=3}}}}
local proof=assert(policy.describe(result,units))
local function rules() return {{block=3}} end
local function card() return {armour=3,level=2,resistance={"Fire"}} end
assert(policy.validate(proof,units,rules,card).u.ability==1)
assert(not policy.validate(proof,units,function() return {{block=4}} end,card))
assert(not policy.validate(proof,units,rules,function() return {armour=4,level=2} end))
local damage={["a:1"]={units={{unit=unit,wounded=true,wounds=2,destroyed=true,absorbed=3}}}}
local plan={units={{guid="u",attackKey="a:1",wounds=2,destroyed=true,absorbed=3}}}
local consequences=assert(policy.consequences(plan,damage,units))
assert(consequences[1].wounds==2 and consequences[1].destroyed)
assert(not policy.consequences({units={}},damage,units))
observation.units.u.ready=true
assert(not policy.describe(result,units))
assert(proof.units.u.ready==false)
print("Cooperative Unit commitment preflight passed")

-- Surviving independent Unit attacks are projections of existing activation
-- proof, never a new command use. Injury or spent range excludes them.
local late=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.CoopUnitCommitment")
local lock={earlyEntries={{guid="enemy",name="Enemy"}},earlyGroups={{members={1}}},
    targets={u="enemy"},sources={{guid="u",key="u",kind="unit",activationIndex=1,attack=3,resources={attack=3}}},
    coopUnits={sources={u={ability=1,resources={attack=3}}},proof={units={u={active=true,ready=false,unwounded=true,ability=1}}},consequences={}}}
local layout={units={{guid="u",unit={},ready=false,unwounded=true}}}
local function definitions() return {{attack=3}} end
local function ready() return true end
local result=late.lateSources(lock,layout,definitions,ready)
assert(result.u and result.u.target=="enemy" and result.u.source.attack==3)
result.u.source.attack=99
assert(lock.sources[1].attack==3)
layout.units[1].ready=true
assert(not next(late.lateSources(lock,layout,definitions,ready)))
layout.units[1].ready=false
lock.coopUnits.consequences={{guid="u",wounds=1}}
assert(not next(late.lateSources(lock,layout,definitions,ready)))
lock.coopUnits.consequences={}
lock.spentRange={u=true}
assert(not next(late.lateSources(lock,layout,definitions,ready)))
lock.spentRange={}
assert(not next(late.lateSources(lock,layout,function() return {{attack=3,manaCost="Red"}} end,ready)))
print("Surviving committed Unit attack proof passed")

-- Only a Ready pre-damage Unit with the same settled command may activate.
lock.coopUnits.proof.units.v={ready=true,unwounded=true,active=false,commandGUID="cmd",commandSettled=true}
layout.units[2]={guid="v",unit={},ready=false,unwounded=true,commandGUID="cmd",commandOnUnit=true,commandSettled=true}
local function commandAllowed(token,guid) return token=="cmd" and guid=="v" end
local function ordinary(guid) return guid=="v" and {{block=3},{attackFire=4}} or {{attack=3}} end
result=late.lateSources(lock,layout,ordinary,ready,commandAllowed)
assert(result.v and result.v.newActivation and result.v.ability==2 and result.v.source.attack==4)
assert(result.v.source.resources.attackFire==4 and result.v.commandGUID=="cmd")
assert(not late.lateSources(lock,layout,ordinary,ready,function() return false end).v)
layout.units[2].commandGUID="other"
assert(not late.lateSources(lock,layout,ordinary,ready,commandAllowed).v)
layout.units[2].commandGUID="cmd"
lock.coopUnits.proof.units.v.ready=false
assert(not late.lateSources(lock,layout,ordinary,ready,commandAllowed).v)
lock.coopUnits.proof.units.v.ready=true
lock.coopUnits.consequences={{guid="v",wounds=1}}
assert(not late.lateSources(lock,layout,ordinary,ready,commandAllowed).v)
lock.coopUnits.consequences={}
local function multiple() return {{attack=2},{ranged=3},{block=5}} end
local multipleResult=late.lateSources(lock,layout,multiple,ready,commandAllowed)
assert(multipleResult.v.ability==1 and multipleResult.v.family=="attack")
local rows=late.lateChoiceRows(multipleResult)
assert(#rows==1 and #rows[1].options==2 and rows[1].lateUnit)
local receipt={status="complete"}
assert(not late.selectLateChoice(receipt,rows[1],"unit:3"))
assert(late.selectLateChoice(receipt,rows[1],"unit:2"))
local chosen=late.lateSources(lock,layout,multiple,ready,commandAllowed,receipt.lateUnitChoices)
assert(chosen.v.ability==2 and chosen.v.family=="ranged" and chosen.v.source.ranged==3)
assert(not chosen.v.source.attack and lock.coopUnits.proof.units.v.ready)
assert(late.lateSources(lock,layout,multiple,ready,commandAllowed,{v=3}).v.ability==1)
assert(not late.lateSources(lock,layout,function() return {{attack=2},{attackFire=4,manaCost="Red"}} end,ready,commandAllowed).v)
assert(late.commandAvailable({currentRound=2}, "cmd","v"))
assert(not late.commandAvailable({currentRound=2,unitSpentCommandTokens={round=2,tokens={cmd=true}}},"cmd","v"))
assert(not late.commandAvailable({currentRound=2,unitSpentCommandTokens={round=2,owners={cmd="other"}}},"cmd","v"))
print("New committed Unit activation proof passed")

-- Paid choices override free ones, and an invalid physical payment does
-- not fall back to an apparently legal unpowered attack.
local function paidRules() return {{attack=2},{attackFire=4,manaCost="Red"},{rangedIce=3,manaCost="Blue"}} end
local function red() return {Red=1} end
local powered=late.lateSources(lock,layout,paidRules,ready,commandAllowed,{v=1},red,true)
assert(powered.v.ability==2 and powered.v.source.resources.attackFire==4)
local function gold() return {Gold=1} end
assert(late.lateSources(lock,layout,paidRules,ready,commandAllowed,{v=3},gold,true).v.ability==3)
assert(late.lateSources(lock,layout,paidRules,ready,commandAllowed,{v=3},gold,false).v.ability==1)
assert(not late.lateSources(lock,layout,paidRules,ready,commandAllowed,nil,function() return nil end,true).v)
local function mixed() return {{attack=2},{block=4,manaCost="Red"}} end
assert(not late.lateSources(lock,layout,mixed,ready,commandAllowed,nil,red,true).v)
local physical={footprint=function(o) return o.area end,overlaps=function(a,b) return math.abs(a.x-b.x)<a.halfX+b.halfX end,
    manaColor=function(o) return o.color end,readyForXZ=function(o) return not o.moving end}
local mat={units={{guid="v",unit={area={x=0,z=0,halfX=1,halfZ=1}}}}}
local token={guid="die",type="Dice",color="Red",area={x=0,z=0,halfX=0.2,halfZ=0.2}}
assert(late.observeLateMana({},2,mat,{token},physical).v.Red==1)
assert(not late.observeLateMana({manaMirror={die="real"}},2,mat,{token},physical).v)
assert(not late.observeLateMana({coopAssaultDice={"die"}},2,mat,{token},physical).v)
local second={guid="other",type="Dice",color="Blue",area=token.area}
assert(not late.observeLateMana({},2,mat,{token,second},physical).v)
print("Paid late Unit choice and physical mana proof passed")
