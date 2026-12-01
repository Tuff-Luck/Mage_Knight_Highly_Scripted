-- Run from repo root: lua5.2 tools/test-planning-phase.lua
package.path="src/?.lua;"..package.path
local phase=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningPhase")
local result={observed={{guid="block",resources={block=4}},{guid="rage",resources={attack=2}}},unsupported=0}
local draft={group={},assignments={}}
local dmg={targets={}}
local preview={guid="enemy",armour=3,range=0,rangeDefeat=false,blocked=true,damage=0,
    damagePreview={items={},results={},heroWounds=0,unitWounds=0}}
local function candidate()
    return phase.candidate(preview,result,draft,dmg,{},2,"turn1")
end
local lock=phase.begin(candidate())
assert(lock and phase.check(lock,candidate()))
result.observed[2].resources.attack=4
assert(phase.check(lock,candidate()),"Regular attack can change")
result.observed[1].resources.block=3
assert(not phase.check(lock,candidate()),"Changing early resources invalidates lock")
result.observed[1].resources.block=4
assert(phase.check(lock,candidate()))
preview.damagePreview.heroWounds=9
assert(lock.damage.heroWounds==0,"Frozen damage is a deep copy")
local second=phase.begin(candidate())
assert(second.damage.heroWounds==9 and lock.damage.heroWounds==0)
preview.damagePreview.items={{key="enemy:1",owner="enemy",type="P",damage=3}}
assert(not phase.check(lock,candidate()),"Different incoming attack cannot replace frozen wounds")
preview.damagePreview.items={}
result.unsupported=1
assert(candidate()==nil)
result.unsupported=0
local rows=phase.attackRows({rows={
    {family="block",options={}},
    {family="ranged",target={phase="range"},options={}},
    {key="s#siege",family="siege",options={{key="none"},{key="e#range",enemy="e",phase="range"},{key="e#attack",enemy="e",phase="attack"}}}
}})
assert(#rows==1 and #rows[1].options==2 and rows[1].options[2].phase=="attack")
print("Independent phase lock passed")
