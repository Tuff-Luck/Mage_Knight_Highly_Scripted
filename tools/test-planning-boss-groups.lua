-- Run from repo root: lua5.2 tools/test-planning-boss-groups.lua
package.path="src/?.lua;"..package.path
local M=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningCombat")
local damage=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningDamage")
local visuals=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningVisuals")
local function boss(guid,level,armour,traits)
    local data={name=guid,pugType="leader",armour=armour,attack={P={4}}}
    for k,v in pairs(traits or {}) do data[k]=v end
    return {guid=guid,data=data,bossLevel=level,bossType="leader",settled=true}
end
local ordinary={guid="b",data={name="Defender",pugType="green",armour=3,attack={P={4}},pResist=true},settled=true}
local a=boss("a",3,3)
local b=boss("b",2,3)
local live={position=function(guid) return {guid=="b" and 2 or 1,1,0} end}
local function run(entries,resources,assignments)
    local observed={}
    for i,resource in ipairs(resources) do observed[i]={guid="s"..i,resources=resource} end
    local draft={assignments=assignments or {},group={a=true,b=true}}
    local p=M.calculate(entries,{observed=observed,unsupported=0},draft,live)
    assert(not p.deferred,p.text)
    return p,draft
end
local p,draft=run({a,b},{{attack=9}})
assert(p.group.bossSpecial and p.group.attack==9 and not p.group.attackDefeat)
assert(p.enemies[1].bossAttackLevels==2 and p.enemies[2].bossAttackLevels==1)
assert(draft.assignments["s1#attack"]=="group:a,b#attack")
p=run({a,b},{{ranged=9},{attack=6}})
assert(p.enemies[1].bossRangeLevels==2 and p.enemies[2].bossRangeLevels==1)
assert(p.group.attack==6 and p.group.attackDefeat and p.damage==8)
p=run({a,b},{{ranged=5},{attack=4}})
assert(p.group.range==5 and not p.group.rangeSpent and p.group.attack==9)
p=run({a,b},{{ranged=15}})
assert(p.group.rangeDefeat and p.damage==0 and p.group.attack==0)
local physical=boss("a",3,3)
-- Fire bypasses the ordinary member's Physical resistance in Range.
-- After its defeat the surviving leader no longer inherits that resistance.
p=run({physical,ordinary},{{rangedFire=6},{attack=6}})
assert(p.group.rangeSpent and not p.group.rangeDefeat and p.enemies[2].rangeDefeat)
assert(p.group.armour==3 and p.group.attack==6 and p.group.attackDefeat and p.damage==4)
local arrows=visuals.specs(p)
for _,spec in ipairs(arrows) do
    assert(not (spec.sourceGUID=="s2" and spec.targetGUID=="b"),"Melee line to defeated member")
end
local fort=boss("b",2,3,{fortified=true})
p=run({a,fort},{{siege=6},{ranged=6},{attack=3}})
assert(p.group.range==6 and p.group.attack==9)
assert(p.enemies[1].bossRangeLevels==1 and p.enemies[2].bossRangeLevels==1)
p=run({boss("a",2,3,{vampiric=true}),b},{{attack=9}})
local d=damage.calculate(p,{targets={}}, {},2,{})
M.applyVampiric(p,d)
assert(p.enemies[1].vampiricBonus==2 and p.group.armour==8)
assert(p.enemies[1].bossAttackLevels==1 and p.enemies[2].bossAttackLevels==1)
M.applyVampiric(p,d)
assert(p.group.armour==8,"No cumulative Vampiric gain")
assert(a.bossLevel==3 and a.data.armour==3 and b.bossLevel==2)
print("Joined boss allocation, partial Range, survivor resistances and Vampiric passed")
