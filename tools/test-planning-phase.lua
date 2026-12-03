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

-- Verified city participants may freeze supported direct effects, but
-- ordinary off-turn planning remains a reversible numeric-only draft.
local scope={index=2,seat=1,hero="Krang",city="city",round=1,day=true,initiator=1,enemies={"enemy"}}
local entries={{guid="enemy",data={armour=3,attack={P={4}}},settled=true}}
preview.damagePreview.heroWounds=0
preview.damagePreview.results={}
preview.rows={{guid="slow",key="slow#effect1",family="effect1",effect={attackReduce=2},
    target={enemy="enemy",key="enemy#effect1",phase="effect1"},attackSlot=1,slotSignature="slow"}}
result.observed[3]={guid="slow",resources={},powered=true,posture="upright"}
result.manaAssigned={mana="slow"}
assert(not candidate())
local function coop()
    return phase.candidate(preview,result,draft,dmg,{},2,"turn1",scope,entries)
end
local verified=assert(coop())
local frozen=phase.begin(verified)
assert(frozen.coopScope.seat==1 and frozen.coopDefence.effects["slow#effect1"].slot==1)
assert(phase.check(frozen,coop()))
result.observed[2].resources.attack=9
assert(phase.check(frozen,coop()),"Late Attack remains editable")
preview.rows[1].attackSlot=2
assert(not phase.check(frozen,coop()))
preview.rows[1].attackSlot=1
preview.rows[1].effect.attackReduce=3
assert(not phase.check(frozen,coop()))
preview.rows[1].effect.attackReduce=2
result.manaAssigned={otherMana="slow"}
assert(not phase.check(frozen,coop()))
result.manaAssigned={mana="slow"}
preview.damagePreview.heroWounds=1
assert(not phase.check(frozen,coop()),"Co-op wound outcome must remain identical")
preview.damagePreview.heroWounds=0
entries[1].data.attack.P[1]=5
assert(not phase.check(frozen,coop()))
entries[1].data.attack.P[1]=4
scope.city="other"
assert(not phase.check(frozen,coop()))
scope.city="city"
assert(phase.check(frozen,coop()))
assert(not phase.check(frozen,candidate()))
assert(#phase.attackRows(preview)==0,"Split effect targeting cannot survive defence lock")
assert(frozen.coopDefence.effects["slow#effect1"].spec.attackReduce==2)
print("Verified cooperative defence lock and effect isolation passed")
