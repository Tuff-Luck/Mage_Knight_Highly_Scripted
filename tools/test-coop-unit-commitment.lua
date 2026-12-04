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
