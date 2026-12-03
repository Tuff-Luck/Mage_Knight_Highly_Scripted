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

-- Exercise the exact live calculation path that supplies physical controls and arrows.
local visual=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningVisuals")
local controls=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningObjectControls")
local pos={a={0,1,0},b={10,1,0},aa11={1,1,0},bb22={9,1,0},cc33={1,1,0}}
local live={position=function(guid) return pos[guid] end}
local sources={observed={{guid="aa11",resources={attack=3}},{guid="bb22",resources={block=4}},
    {guid="cc33",resources={ranged=1}}},unsupported=0}
local liveDraft={assignments={}}
local single=M.calculate({enemies[1]},sources,liveDraft,live)
assert(single.rows and #single.rows==3 and #visual.specs(single)==3,"Single-enemy live preview must supply targets and arrows")
assert(single.range==1 and single.attack==4 and single.damage==0,"Unspent Ranged must fall back to Attack")
assert(single.rows[3] and single.rows[3].resolvedPhase=="attack")
local context={combatPreview=single,combatDraft=liveDraft}
assert(controls.target(context,"aa11","attack") and controls.target(context,"bb22","block"))
assert(controls.beginTarget(context,"cc33","ranged","-2"))
assert(controls.finishTarget(context,"a",false))
single=M.calculate({enemies[1]},sources,liveDraft,live)
assert(single.range==0 and single.attack==4,"Ranged retargeted into regular Attack")
assert(liveDraft.manualMelee["cc33#ranged"])
local sufficient={observed={{guid="cc33",resources={ranged=3}}},unsupported=0}
local automatic=M.calculate({enemies[1]},sufficient,{assignments={}},live)
assert(automatic.rangeDefeat and automatic.attack==0 and automatic.damage==0)
local reserved=M.calculate({enemies[1]},sufficient,liveDraft,live)
assert(not reserved.rangeDefeat and reserved.attack==3 and reserved.damage==4)
local fortified=M.calculate({{guid="a",data=plain,settled=true,perks={fortified=true}}},sufficient,{assignments={}},live)
assert(fortified.range==0 and fortified.attack==3 and not fortified.rangeDefeat)
local groupFallback=M.calculate(enemies,{observed={{guid="cc33",resources={siege=4}}},unsupported=0},
    {assignments={["cc33#siege"]="group:a,b#range"},group={a=true,b=true}},live)
assert(groupFallback.group.range==4 and groupFallback.group.attack==4 and not groupFallback.group.rangeDefeat)
local combined=M.calculate({{guid="a",data=plain,settled=true,perks={pResist=true}}},
    {observed={{guid="aa11",resources={attack=3}},{guid="cc33",resources={ranged=3}}},unsupported=0},
    {assignments={}},live)
assert(combined.range==1 and combined.attack==3 and combined.attackSufficient,
    "Combined resisted Attack must be rounded once")
liveDraft={assignments={}}
local multiLive=M.calculate(enemies,sources,liveDraft,live)
assert(liveDraft.assignments["aa11#attack"]=="a#attack" and liveDraft.assignments["bb22#block"]=="b#block")
assert(#visual.specs(multiLive)==3)
liveDraft.assignments["aa11#attack"]="b#attack"
multiLive=M.calculate(enemies,sources,liveDraft,live)
assert(liveDraft.assignments["aa11#attack"]=="b#attack","Manual target survives refresh")
local special={guid="b",data={name="Summoner",pugType="green",monsters={"tan"},armour=3},settled=true}
local deferred=M.calculate({enemies[1],special},sources,liveDraft,live)
assert(deferred.deferred and deferred.targetOnly and #deferred.rows==3)
assert(#visual.specs(deferred)==3 and controls.target({combatPreview=deferred},"aa11","attack"),
    "Unsupported enemies must not hide all physical targeting controls")
print("Live single/multi enemy automatic targets and target-only fallback passed")

-- Shared production Armour and R/S rules: Elusive bonuses apply once,
-- including in a joined attack, and only full Block lowers Attack Armour.
local elusive={name="Tracker",pugType="green",attack={P={4}},armour=3,elusive=true}
local e=run(elusive,{{ranged=5}},{armour=1})
assert(e.rangeArmour==7 and not e.rangeDefeat and e.attackArmour==7)
e=run(elusive,{{ranged=7}},{armour=1})
assert(e.rangeDefeat and e.damage==0 and e.armour==7)
e=run(elusive,{{block=4},{attack=4}},{armour=1})
assert(e.blocked and e.attackArmour==4 and e.attackSufficient)
e=run(elusive,{{block=3},{attack=4}},{armour=1})
assert(not e.blocked and e.attackArmour==7 and not e.attackSufficient)
local multiAttack={name="Sprites",pugType="green",attack={I={1,1}},armour=1,elusive=true}
e=run(multiAttack,{{blockFire=1},{attack=1}})
assert(not e.blocked and e.attackArmour==2 and not e.attackSufficient)
e=run(multiAttack,{{blockFire=1},{blockFire=1},{attack=1}})
assert(e.blocked and e.attackArmour==1 and e.attackSufficient)
local elusiveGroup={{guid="a",data=elusive,perks={armour=1},settled=true},enemies[2]}
local gDraft={assignments={["aa11#attack"]="group:a,b#attack",["bb22#block"]="a#block"},group={a=true,b=true}}
local gResources={observed={{guid="aa11",resources={attack=7}},{guid="bb22",resources={block=4}}},unsupported=0}
local g=M.calculate(elusiveGroup,gResources,gDraft,live)
assert(g.group.armour==7 and g.group.rangeArmour==10 and g.group.attackDefeat)
gResources.observed[2].resources.block=3
g=M.calculate(elusiveGroup,gResources,gDraft,live)
assert(g.group.armour==10 and not g.group.attackDefeat)
print("Shared Elusive and grouped Armour parity passed")

-- Defend: identical allocation module, fresh entries and production table order.
local defender={name="Defender",pugType="green",attack={P={2}},armour=3,defend=2}
local ds={{guid="b",data=defender,settled=true},{guid="a",data=plain,settled=true}}
local dr={observed={{guid="aa11",resources={ranged=4}},{guid="bb22",resources={attack=3}}},unsupported=0}
local dd={assignments={["aa11#ranged"]="a#range",["bb22#attack"]="b#attack"}}
local dp=M.calculate(ds,dr,dd,live)
assert(dp.enemies[1].guid=="a" and dp.enemies[1].rangeArmour==5 and not dp.enemies[1].rangeDefeat)
assert(dp.enemies[2].attackArmour==3 and dp.enemies[2].attackSufficient)
assert(defender.armour==3 and plain.armour==3,"Do not modify printed catalogue")
local repeatPreview=M.calculate(ds,dr,dd,live)
assert(repeatPreview.enemies[1].rangeArmour==5,"No repeated Defend bonus")
-- A melee-only target receives a late bonus, not a retroactive Range bonus.
dd={assignments={["aa11#ranged"]="a#attack",["bb22#attack"]="b#attack"}}
dp=M.calculate(ds,dr,dd,live)
assert(dp.enemies[1].rangeArmour==3 and dp.enemies[1].attackArmour==5)
-- Defeat the only defender in Range: its already spent symbol cannot
-- also protect the other enemy in Attack.
dr.observed[1].resources.ranged=5
dd={assignments={["aa11#ranged"]="b#range",["bb22#attack"]="a#attack"}}
dp=M.calculate(ds,dr,dd,live)
assert(dp.enemies[2].rangeDefeat and dp.enemies[1].attackArmour==3)
-- Joined R/S receives one bonus, not one bonus per resource.
dr={observed={{guid="aa11",resources={siege=8}}},unsupported=0}
dd={assignments={["aa11#siege"]="group:a,b#range"},group={a=true,b=true}}
dp=M.calculate(ds,dr,dd,live)
assert(dp.group.rangeArmour==8 and dp.group.rangeDefeat and dp.damage==0)
dr.observed[2]={guid="bb22",resources={attack=3}}
dd.assignments["bb22#attack"]="b#attack"
dp=M.calculate(ds,dr,dd,live)
assert(dp.deferred and dp.targetOnly,"Incompatible draft grouping must not produce a Defend verdict")
local one=run(defender,{{ranged=4}})
assert(one.rangeArmour==5 and not one.rangeDefeat)
print("Shared Defend allocation, phase ordering, grouping and isolation passed")

-- Cumbersome uses only explicitly Combat Move sources, once per target.
local movement=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningMove")
local cumbersome={guid="a",data={name="Stonethrowers",pugType="green",attack={P={5}},armour=3,cumbersome=true},settled=true}
local cm={observed={{guid="aa11",resources={move=2}},{guid="bb22",resources={block=3}}},unsupported=0}
local seat={}
local normal,combat=movement.update(seat,cm.observed,{})
assert(normal==2 and combat==0)
normal,combat=movement.update(seat,cm.observed,{cumbersome})
assert(normal==2 and combat==0,"Do not reclassify previously played Move")
local draft={assignments={}}
local cp=M.calculate({cumbersome},cm,draft,live)
assert(cp.damage==5 and cp.moveSpent==0)
assert(movement.toggle(seat,"aa11"))
normal,combat=movement.update(seat,cm.observed,{cumbersome})
assert(normal==0 and combat==2)
cp=M.calculate({cumbersome},cm,draft,live)
assert(cp.damage==0 and cp.blocked and cp.moveSpent==2)
assert(draft.assignments["aa11#move"]=="a#move")
cm.observed[2].resources.block=1
cp=M.calculate({cumbersome},cm,draft,live)
assert(cp.damage==3 and not cp.blocked and cp.moveSpent==2)
local otherEnemy={guid="b",data=plain,settled=true}
draft.assignments["aa11#move"]="b#move"
cp=M.calculate({otherEnemy,cumbersome},cm,draft,live)
assert(draft.assignments["aa11#move"]=="a#move","Never spend Move against non-Cumbersome enemy")
assert(cp.enemies[1].moveSpent==2 and cp.enemies[2].moveSpent==0)
cm.observed[3]={guid="cc33",resources={ranged=3}}
cp=M.calculate({cumbersome},cm,{assignments={}},live)
assert(cp.rangeDefeat and cp.moveSpent==0 and cp.damage==0)
seat.phaseLock={}
assert(not movement.toggle(seat,"aa11"))
seat.phaseLock=nil
movement.update(seat,{}, {})
assert(not next(seat.moveRoles))
print("Cumbersome and independent Combat Move roles passed")

-- Combat Influence uses independent Psychic Block points, not physical Block.
local influence=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningInfluence")
local psychic={guid="a",data={name="Psychic",pugType="green",attack={M={2,2},P={3}},armour=3,brutal=true},settled=true}
local ir={observed={{guid="aa11",resources={influence=4}},{guid="bb22",resources={block=6}}},unsupported=0}
local iSeat={}
local interaction,ci=influence.update(iSeat,ir.observed,{})
assert(interaction==4 and ci==0)
interaction,ci=influence.update(iSeat,ir.observed,{psychic})
assert(interaction==4 and ci==0)
assert(influence.toggle(iSeat,"aa11"))
interaction,ci=influence.update(iSeat,ir.observed,{psychic})
assert(interaction==0 and ci==4)
local idraft={assignments={}}
local ip=M.calculate({psychic},ir,idraft,live)
assert(ip.blocked and ip.damage==0 and ip.influenceSpent==4)
assert(idraft.assignments["aa11#influence"]=="a#influence")
ir.observed[2].resources.block=0
ip=M.calculate({psychic},ir,idraft,live)
assert(ip.damage==6 and ip.influenceSpent==4,"Influence cannot block ordinary attacks; Psychic does not inherit Brutal")
local physicalOnly={guid="b",data=plain,settled=true}
idraft.assignments["aa11#influence"]="b#influence"
ip=M.calculate({psychic,physicalOnly},ir,idraft,live)
assert(idraft.assignments["aa11#influence"]=="a#influence")
assert(ip.enemies[2].influenceSpent==0)
assert(not influence.psychic({data=psychic.data,perks={attack={M={}}},settled=true}))
assert(influence.psychic({data=plain,perks={attack={M={2}}},settled=true}))
ir.observed[3]={guid="cc33",resources={ranged=3}}
ip=M.calculate({psychic},ir,{assignments={}},live)
assert(ip.rangeDefeat and ip.influenceSpent==0)
iSeat.phaseLock={}
assert(not influence.toggle(iSeat,"aa11"))
iSeat.phaseLock=nil
influence.update(iSeat,{}, {})
assert(not next(iSeat.influenceRoles))
print("Psychic Block and independent Combat Influence roles passed")

-- Real summon ownership, pending slots and revealed attacks.
local summonCatalog={a={name="Summoner",pugType="green",monsters={"tan"},armour=3},
    b={name="Summoned",pugType="tan",attack={F={4}},armour=9,poison=true},
    c={name="Other summon",pugType="tan",attack={P={7}},armour=5}}
local objects={{guid="a"},{guid="b"},{guid="c"}}
local state={attackedMonsters={b={{},{},"summoned","a"},c={{},{},"summoned","elsewhere"}},
    summonStates={b="summoned",c="summoned",a="SummonDone"},summonDrawPlans={a={count=0}}}
local function observed(objs) return M.observe(objs,summonCatalog,{},function(o) return not o.moving end,state) end
local foes=observed(objects)
assert(#foes==1 and #foes[1].summoned==1 and foes[1].summoned[1].guid=="b")
local sr={observed={{guid="aa11",resources={attack=3}}},unsupported=0}
local sp=M.calculate(foes,sr,{assignments={}},live)
assert(sp.damage==4 and sp.attackSufficient and sp.armour==3)
assert(sp.damageItems[1].owner=="b" and sp.damageItems[1].key=="b:1" and sp.damageItems[1].poison)
assert(sp.damageItems[1].name=="Summoned")
sr.observed[2]={guid="bb22",resources={blockIce=4}}
sp=M.calculate(foes,sr,{assignments={}},live)
assert(sp.blocked and sp.damage==0)
sp=M.calculate(observed({objects[1]}),sr,{assignments={}},live)
assert(sp.summonPending and sp.incomplete and not sp.attackSufficient)
state.attackedMonsters.b=nil state.summonStates.a=nil
sp=M.calculate(observed({objects[1]}),sr,{assignments={}},live)
assert(sp.summonPending and sp.incomplete and not sp.attackSufficient)
sr.observed[3]={guid="cc33",resources={ranged=3}}
sp=M.calculate(observed({objects[1]}),sr,{assignments={}},live)
assert(sp.rangeDefeat and not sp.summonPending and sp.damage==0)
sr.observed[3]=nil state.summonStates.a="SummonDone" state.summonDrawPlans.a={count=0,preventAll=true}
sp=M.calculate(observed({objects[1]}),sr,{assignments={}},live)
assert(not sp.summonPending and sp.blocked and sp.damage==0)
print("Summon ownership, pending protection and shared attack records passed")

-- Individual level-based enemies share the production level-count rule.
local leader={guid="a",data={name="Leader",pugType="leader",attack={P={4}},armour=3,arcaneImmunity=true},settled=true,bossType="leader",bossLevel=3}
local function bossFight(amounts,enemy)
    local observed={}
    for i,a in ipairs(amounts) do observed[i]={guid="bossSource"..i,resources=a} end
    return M.calculate({enemy or leader},{observed=observed,unsupported=0},{assignments={}},live)
end
local bp=bossFight({{ranged=4},{attack=3}})
assert(bp.bossRangeLevels==1 and bp.bossAttackLevels==1 and not bp.rangeDefeat and not bp.attackSufficient)
assert(bp.damage==4 and bp.attack==3,"Spent R/S must not be reused")
bp=bossFight({{ranged=2},{attack=4}})
assert(bp.bossRangeLevels==0 and bp.bossAttackLevels==2 and bp.attack==6)
bp=bossFight({{ranged=9}})
assert(bp.rangeDefeat and bp.bossRangeLevels==3 and bp.damage==0)
bp=bossFight({{attack=99}})
assert(bp.bossAttackLevels==3 and bp.attackSufficient)
local fortifiedBoss={guid="a",data=leader.data,perks={fortified=true},bossLevel=3,bossType="leader",settled=true}
bp=bossFight({{ranged=3},{siege=3}},fortifiedBoss)
assert(bp.bossRangeLevels==1 and bp.attack==3 and bp.bossAttackLevels==1)
local dragon={guid="a",data={name="Head",pugType="dragonHead",armour=3,attack={P={4}}},
    perks={dragonGround=true,dragonGroundLevel=2,dragonLevelFame=1},bossLevel=2,bossType="dragon",settled=true}
bp=bossFight({{attack=6}},dragon)
assert(bp.bossAttackLevels==2 and bp.attackSufficient)
local clone=M.observe({{guid="clone"}},{},{},function() return true end,{},function()
    return {data=leader.data,bossType="leader",bossLevel=2,preview=true}
end)
assert(#clone==1 and clone[1].preview and clone[1].bossLevel==2)
local joinedBoss=M.calculate({leader,enemies[2]},{observed={{guid="aa11",resources={attack=9}}},unsupported=0},
    {assignments={},group={a=true,b=true}},live)
assert(joinedBoss.group.bossSpecial and joinedBoss.enemies[1].bossAttackLevels==2
    and joinedBoss.enemies[2].groupAttack and not joinedBoss.group.attackDefeat)
print("Individual boss reductions, spent R/S, fortification, preview and joined guard passed")

-- Attack-only reminders and Dragon Control are never legal kill targets.
local control={guid="a",data={name="Control",pugType="dragonHead",attack={M={4}},armour=0},
    perks={dragonGround=true,dragonGroundLevel=5},bossType="control",bossLevel=0,attackOnly=true,settled=true}
local trap={guid="b",data={name="Trap",armour=0,trap=true,attackOnly=true},
    perks={attack={P={4}},cumbersome=true,brutal=true},attackOnly=true,settled=true}
local reminders=M.observe({{guid="a"},{guid="b"}},{},{a=control.perks,b=trap.perks},function() return true end,{},function(o)
    local e=o.guid=="a" and control or trap
    return {data=e.data,bossType=e.bossType,bossLevel=e.bossLevel,attackOnly=true}
end)
assert(#reminders==2 and reminders[1].attackOnly and reminders[2].attackOnly)
local rr={observed={{guid="aa11",resources={attack=99}},{guid="bb22",resources={ranged=99}},
    {guid="cc33",resources={influence=4},influenceRole="combat"},{guid="dd44",resources={move=2},moveRole="combat"}},
    unsupported=0}
local rd={assignments={["aa11#attack"]="a#attack",["bb22#ranged"]="b#range"},group={a=true,b=true}}
local rp=M.calculate(reminders,rr,rd,live)
assert(not rp.deferred and not rp.group and not next(rd.group))
assert(not rd.assignments["aa11#attack"] and not rd.assignments["bb22#ranged"])
assert(rd.assignments["cc33#influence"]=="a#influence" and rd.assignments["dd44#move"]=="b#move")
assert(rp.enemies[1].blocked and rp.enemies[1].damage==0 and not rp.enemies[1].attackSufficient)
assert(rp.enemies[1].bossLevel==nil and not rp.enemies[1].rangeDefeat)
assert(rp.enemies[2].damage==4 and not rp.enemies[2].rangeDefeat)
for _,row in ipairs(rp.rows) do
    if row.family=="attack" or row.family=="ranged" then assert(#row.options==1 and not row.target) end
end
local lone=M.calculate({trap},rr,{assignments={}},live)
assert(not lone.rangeDefeat and not lone.attackSufficient and lone.attack==0)
local normal={guid="c",data=plain,settled=true}
rd={assignments={},group={a=true,c=true}}
rp=M.calculate({control,normal},rr,rd,live)
assert(not rp.deferred and not rp.group and rp.enemies[1].attackOnly and not rp.enemies[1].attackSufficient)
assert(rd.assignments["aa11#attack"]=="c#attack" and rd.assignments["bb22#ranged"]=="c#range")
local other={guid="d",data=plain,settled=true}
local byPosition={c=1,b=2,d=3}
local orderedLive={position=function(guid) return {byPosition[guid] or 0,1,0} end}
rp=M.calculate({normal,trap,other},rr,{assignments={},group={c=true,d=true}},orderedLive)
assert(rp.deferred and rp.targetOnly and rp.text:find("defence%-only"))
print("Attack-only recognition, defence, offensive exclusion and group boundary passed")
