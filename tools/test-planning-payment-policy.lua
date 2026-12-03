-- Run from repo root: lua5.2 tools/test-planning-payment-policy.lua
package.path="src/?.lua;"..package.path
local root="PlayingGame.PlayerBoard.ResourceTracker."
local policy=require(root.."Experimental.PlanningPolicies")
local reading=require(root.."Experimental.BasicRead")
local function obj(id,kind,x,y,color)
    return {guid=id,type=kind,color=color,getPosition=function() return {x,y,0} end}
end
local physical={
    readyForXZ=function() return true end,cardPosture=function(o) return o.posture or "upright" end,
    footprint=function(o) return {x=o.getPosition()[1],z=0,halfX=1,halfZ=1} end,
    manaColor=function(o) return o.type=="Dice" and o.color or nil end,
    isMana=function(o) return o.type=="Dice" end,isOtherEffect=function(o) return o.type=="Skill" end
}
local cards={rage={cardType="Starting",resourceKey="rage",color={"Red"}},
    det={cardType="Starting",resourceKey="determination",color={"Blue"}}}
local rules={rage={normalChoices={{attack=2},{block=2}},powered={attack=4},normalPartial=true},
    determination={normalChoices={{attack=2},{block=2}},powered={block=5},normalPartial=true}}
local a,b=obj("rage","Card",0,1),obj("det","Card",0,1.2)
local red=obj("red","Dice",0,2,"Red")
local gold=obj("gold","Dice",0,2,"Gold")
local one,two={rage={effect="block"}},{}
local function run(objects,selection,day)
    return reading.scan(objects,cards,rules,physical,{day=day,choices=policy.newChoices(selection,physical.cardPosture),powered=policy.powered})
end
local r=run({a},one,true)
assert(r.totals.block==2 and r.totals.attack==nil)
r=run({a},two,true)
assert(r.totals.attack==2 and r.totals.block==nil)
r=run({a,red},one,true)
assert(r.totals.attack==4 and r.manaAssigned.red=="rage","Fixed powered side must override basic choice")
r=run({a,b,gold},two,true)
assert(r.totals.attack==2 and r.totals.block==5 and r.manaAssigned.gold=="det")
r=run({a,b,gold},two,false)
assert(r.totals.attack==4 and next(r.manaAssigned)==nil)
r=run({a,red,obj("skill","Skill",0,1.1)},one,true)
assert(r.manaDeferred and r.totals.block==2 and next(r.manaAssigned)==nil)
r=run({a,red,obj("skill","Skill",5,1)},one,true)
assert(not r.manaDeferred and r.totals.attack==4 and r.manaAssigned.red=="rage",
    "A distant unsupported Skill must not block Rage's payment")
local unsupported=obj("unsupported","Card",5,1)
r=run({a,red,unsupported},one,true)
assert(r.totals.attack==4 and r.manaAssigned.red=="rage",
    "An unrelated unsupported card must not block ordinary payments")
a.posture="sideways"
one.rage.sideways="attack"
r=run({a},one,true)
assert(r.totals.attack==1)
assert(one.rage.effect=="block" and next(two)==nil,"No cross-seat selection mutation")
print("Shared planning payment and choice policy passed")
