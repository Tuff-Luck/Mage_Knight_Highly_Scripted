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
