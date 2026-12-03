-- Run from repo root: lua5.2 tools/test-planning-damage.lua
package.path="src/?.lua;"..package.path
local M=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningDamage")
local units={u={guid="u",name="Peasants",armour=3,level=1,resist={}},
    g={guid="g",name="Golems",armour=3,level=2,resist={P=true}}}
local p={damageItems={{key="a:1",owner="a",name="Orc",type="P",damage=5,poison=true},
    {key="b:1",owner="b",name="Other",type="P",damage=4}}}
local draft={targets={}}
local function run(d) return M.calculate(p,d,units,2,{}) end
assert(M.heroArmour(1,1)==2 and M.heroArmour(3,2)==3 and M.heroArmour(7,4)==4)
local r=run(draft)
assert(r.heroWounds==5 and r.discard==3 and r.unitWounds==0)
assert(r.consequenceDraft.hand==5 and r.consequenceDraft.discard==3)
assert(r.consequenceDraft.complete==false and r.consequenceDraft.unitAssignments==0)
draft.targets["a:1"]={"g"}
r=run(draft)
assert(r.heroWounds==2 and r.unitWounds==2 and r.discard==0)
draft.targets["b:1"]={"g","u"}
r=run(draft)
assert(#draft.targets["b:1"]==1 and draft.targets["b:1"][1]=="u")
assert(r.heroWounds==1 and r.unitWounds==3)
assert(r.consequenceDraft.hand==1 and r.consequenceDraft.unitAssignments==2)
assert(run({targets={}}).consequenceDraft.unitAssignments==0)
assert(run({targets={}}).heroWounds==5)
p.damageItems[1].assassination=true
r=run(draft)
assert(#draft.targets["a:1"]==0 and r.heroWounds==4)
p.damageItems[2]=nil
r=run(draft)
assert(draft.targets["b:1"]==nil)
assert(M.calculate(nil,draft,units,2,{})==nil and next(draft.targets)==nil)
print("Independent damage planning passed")

-- End-to-end planning Damage -> late Vampiric Armour, without dealing wounds.
local combat=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningCombat")
local vampire={name="Vampire",pugType="green",attack={P={5}},armour=3,vampiric=true,poison=true}
local entries={{guid="a",data=vampire,settled=true}}
local records={observed={{guid="aa11",resources={attack=5}}},unsupported=0}
local live={position=function() return {0,1,0} end}
local function fight(targets,resources,foes,combatDraft,eligible)
    local p=combat.calculate(foes or entries,resources or records,combatDraft or {assignments={}},live)
    local d=M.calculate(p,{targets=targets or {}},eligible or units,2,{})
    combat.applyVampiric(p,d)
    return p,d
end
local v,d=fight()
assert(v.rangeArmour==3 and v.attackArmour==6 and v.vampiricBonus==3 and not v.attackSufficient)
assert(d.heroWounds==3 and d.discard==3)
combat.applyVampiric(v,d)
assert(v.armour==6,"Repeated application must not accumulate growth")
v,d=fight({["a:1"]={"u"}})
assert(v.armour==5 and v.attackSufficient and d.heroWounds==1 and d.unitWounds==2)
v,d=fight({["a:1"]={"g"}})
assert(v.armour==4 and d.heroWounds==0 and d.unitWounds==2)
local blocked={observed={{guid="aa11",resources={block=5,attack=3}}},unsupported=0}
v=fight({},blocked)
assert(v.blocked and v.armour==3 and v.vampiricBonus==0)
v=fight({}, {observed={{guid="aa11",resources={ranged=3}}},unsupported=0})
assert(v.rangeDefeat and v.armour==3 and v.vampiricBonus==0)
local immune={u={guid="u",name="Immune",armour=5,level=1,resist={},arcaneImmunity=true}}
v=fight({["a:1"]={"u"}},nil,nil,nil,immune)
assert(v.armour==3)
local vulnerable={u={guid="u",name="Vulnerable",armour=5,level=1,resist={P=true},arcaneVulnerability=true}}
v=fight({["a:1"]={"u"}},nil,nil,nil,vulnerable)
assert(v.armour==4)
local psychic={{guid="a",data={name="Psychic",pugType="green",attack={M={4}},armour=3,vampiric=true},settled=true}}
v=fight({},nil,psychic)
assert(v.armour==3 and v.vampiricBonus==0)
local groupEntries={entries[1],{guid="b",data={name="Other",pugType="green",attack={P={2}},armour=3},settled=true}}
local groupResources={observed={{guid="aa11",resources={attack=8}}},unsupported=0}
local groupDraft={assignments={["aa11#attack"]="group:a,b#attack"},group={a=true,b=true}}
v,d=fight({},groupResources,groupEntries,groupDraft)
assert(v.group.rangeArmour==6 and v.group.armour==9 and not v.group.attackDefeat)
assert(not v.enemies[1].attackSufficient and not v.enemies[2].attackSufficient)
v,d=fight({["a:1"]={"g"}},groupResources,groupEntries,groupDraft)
assert(v.group.armour==7 and v.group.attackDefeat)
assert(vampire.armour==3,"Catalogue must stay immutable")
print("Vampiric late Armour, Wound allocation, Psychic exclusion and group recalculation passed")
