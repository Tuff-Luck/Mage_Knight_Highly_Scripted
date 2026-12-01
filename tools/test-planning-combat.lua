-- Run from repo root: lua5.2 tools/test-planning-combat.lua
package.path="src/?.lua;"..package.path
local M=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningCombat")
local function run(data,amounts,perks)
    local result={observed={},unsupported=0}
    for i,a in ipairs(amounts) do result.observed[i]={guid=tostring(i),resources=a} end
    return M.calculate({{guid="enemy",data=data,perks=perks,settled=true}},result)
end
local plain={name="Prowlers",pugType="green",attack={P={4}},armour=3}
local a=run(plain,{{block=2},{block=2},{attack=3}})
assert(a.damage==0 and a.attackSufficient and not a.rangeDefeat)
a=run(plain,{{block=3},{attack=3}})
assert(a.damage==4 and a.attackSufficient)
a=run(plain,{{ranged=3}})
assert(a.rangeDefeat and a.damage==0)
local b=run(plain,{{attack=1}})
assert(b.damage==4 and not b.attackSufficient and a.rangeDefeat)
a=run(plain,{{ranged=3}}, {fortified=true})
assert(not a.rangeDefeat and a.range==0 and a.attack==3)
a=run(plain,{{siege=3}},{fortified=true})
assert(a.rangeDefeat)
a=run(plain,{{attack=5}},{pResist=true})
assert(a.attack==2 and not a.attackSufficient)
a=run({name="Fire",pugType="green",attack={F={4}},armour=3},{{block=4},{blockIce=2}})
assert(a.damage==0)
a=run({name="Swift",pugType="green",attack={P={3}},armour=3,swiftness=true},{{block=5}})
assert(a.damage==3)
assert(M.calculate({{},{}},{}) .deferred)
assert(run({name="Summoner",pugType="green",monsters={"tan"},armour=3},{}).deferred)
local second={name="Other",pugType="green",attack={P={4}},armour=3}
local enemies={{guid="a",data=plain,settled=true},{guid="b",data=second,settled=true}}
local records={observed={{guid="r",resources={ranged=3}},{guid="b",resources={block=4}},
    {guid="a",resources={attack=3}}},unsupported=0}
local draft={assignments={}}
local multi=M.calculate(enemies,records,draft)
assert(multi.damage==8 and multi.unassigned==3)
draft.assignments["r#ranged"]="a#range"
draft.assignments["b#block"]="b#block"
draft.assignments["a#attack"]="b#attack"
multi=M.calculate(enemies,records,draft)
assert(multi.damage==0 and multi.enemies[1].rangeDefeat and multi.enemies[1].attack==0)
assert(multi.enemies[2].attack==3 and multi.enemies[2].range==0)
draft.assignments["r#ranged"]="b#attack"
multi=M.calculate(enemies,records,draft)
assert(multi.damage==4 and multi.enemies[1].range==0 and multi.enemies[2].attack==6)
local other=M.calculate(enemies,records,{assignments={}})
assert(other.damage==8 and other.unassigned==3)
draft.cursor="r#ranged"
assert(M.click(multi,draft,"target","-1")=="changed" and draft.assignments["r#ranged"]==nil)
records.observed[3]=nil
M.calculate(enemies,records,draft)
assert(draft.assignments["a#attack"]==nil)
M.calculate({enemies[1]},records,draft)
assert(next(draft.assignments)==nil)
local groupDraft={assignments={},group={a=true,b=true}}
local grouped={observed={{guid="siege",resources={siege=6}},{guid="attack",resources={attack=6}},
    {guid="block",resources={block=4}}},unsupported=0}
local group=M.calculate(enemies,grouped,groupDraft)
assert(group.group.armour==6 and group.group.rangeArmour==6)
groupDraft.assignments["siege#siege"]="group:a,b#range"
group=M.calculate(enemies,grouped,groupDraft)
assert(group.group.rangeDefeat and group.damage==0 and group.enemies[1].rangeDefeat and group.enemies[2].rangeDefeat)
groupDraft.assignments["attack#attack"]="group:a,b#attack"
group=M.calculate(enemies,grouped,groupDraft)
assert(group.group.attackConflict and not group.group.attackDefeat)
groupDraft.assignments["siege#siege"]=nil
groupDraft.assignments["block#block"]="a#block"
group=M.calculate(enemies,grouped,groupDraft)
assert(group.group.attackDefeat and group.damage==4 and group.enemies[2].attackSufficient)
local resisted={{guid="a",data=plain,settled=true,perks={pResist=true}},{guid="b",data=second,settled=true}}
group=M.calculate(resisted,grouped,groupDraft)
assert(group.group.attack==3 and not group.group.attackDefeat)
assert(M.click(group,groupDraft,"group","-2")=="changed")
group=M.calculate(enemies,grouped,groupDraft)
assert(group.group==nil and groupDraft.assignments["attack#attack"]==nil)
print("Independent combat and group targeting passed")
