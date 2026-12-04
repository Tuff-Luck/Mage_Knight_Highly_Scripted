-- Run from repo root: lua5.2 tools/test-planning-skills.lua
package.path="src/?.lua;"..package.path
local root="PlayingGame.PlayerBoard.ResourceTracker."
local skills=require(root.."Experimental.PlanningSkills")
local policy=require(root.."Experimental.PlanningPolicies")
local read=require(root.."Experimental.BasicRead")
-- Execute the authoritative static catalogue in its own environment, rather
-- than parsing Lua source text or overwriting the mock game state.
local catalogue=setmetatable({}, {__index=_G})
assert(loadfile("src/Data.lua","t",catalogue))()
-- The shared production evaluator reads this authoritative global.
skillResourceDefinitions=assert(catalogue.skillResourceDefinitions)
local function token(guid,flipped)
    return {guid=guid,type="Tile",is_face_down=flipped,getName=function() return guid end}
end
local selection={}
local choices=policy.newChoices(selection,function() return "upright" end)
local day=skills.new(choices,true,{Red=2,Green=1})
local night=skills.new(choices,false,{})
local function get(eval,guid,flip) return eval(token(guid,flip),skillResourceDefinitions[guid]) end
local ok,amount=get(day,"046187")
assert(ok and amount.ranged==2)
ok,amount=get(night,"046187")
assert(ok and amount.ranged==1)
ok,amount=get(day,"0fbcfe",true)
assert(ok and amount.attack==4)
ok,amount=get(day,"8cea19")
assert(ok and amount.influence==2)
local row
ok,amount,row=get(day,"1906f4")
assert(ok and amount.attack==2 and #row.options==2)
selection["1906f4"]={effect="fireAttack"}
ok,amount=get(day,"1906f4")
assert(ok and amount.attackFire==2)
assert(not skills.allowed(skillResourceDefinitions["257c0c"]))
assert(skills.allowed(skillResourceDefinitions["257c0c"],true))
local forward=skills.new(choices,true,{}, {units={{guid="a",ready=true,unwounded=true},
    {guid="b",ready=false,unwounded=true},{guid="c",ready=true,unwounded=false},
    {guid="d",ready=true,unwounded=true}}})
local fOK,fAmount=get(forward,"257c0c")
assert(fOK and fAmount.move==2)
assert(not skills.allowed(skillResourceDefinitions["33d341"]))
local inv=skills.inventory({{guid="a",color="Red"},{guid="a",color="Red"},
    {guid="b",color="Blue"},{guid="c",color="Green"}},{b=true},function() return true end,function(o) return o.color end)
assert(inv.Red==1 and inv.Green==1 and inv.Blue==nil)
local obj=token("1906f4")
local physical={readyForXZ=function() return true end,cardPosture=function() return "upright" end,
    isOtherEffect=function() return true end,isMana=function() return false end}
local result=read.scan({obj,obj},{},{},physical,{day=true,choices=choices,powered=policy.powered,
    passiveSkill=function(o) return o.guid==obj.guid end,skillRules=skillResourceDefinitions,
    skillEffect=day,choiceControls=true})
assert(result.recognized==1 and result.totals.attackFire==2 and not result.manaDeferred)
assert(#result.choiceRows==1)
print("Independent planning Skills passed")

local late=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningSkills")
local lock={coopPreDamageObjects={old=true},earlyEntries={{guid="a",name="A"}},
    earlyGroups={{members={1}}}}
local objects={{guid="skill",getName=function() return "Attack Skill" end},
    {guid="old",getName=function() return "Old" end}}
local rules={skill={normal={attackColdFire=2}},old={normal={attack=2}}}
local function available() return true end
local result=late.lateSources(lock,objects,rules,true,available)
assert(result.skill.source.attack==2 and result.skill.target=="a" and not result.old)
objects[1].is_face_down=true
assert(not next(late.lateSources(lock,objects,rules,true,available)))
objects[1].is_face_down=false
rules.skill={day={ranged=2},night={ranged=1}}
assert(late.lateSources(lock,objects,rules,false,available).skill.source.ranged==1)
rules.skill={normal={attack=2},linkedCard={}}
assert(not next(late.lateSources(lock,objects,rules,true,available)))
assert(not next(late.lateSources(lock,objects,{skill={normal={attack=2}}},true,function() return false end)))
print("Independent committed late Skill proof passed")
