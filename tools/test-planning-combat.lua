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
print("Independent single enemy combat preview passed")
