-- Run from repo root: lua5.2 tools/test-planning-action-links.lua
package.path="src/?.lua;"..package.path
local root="PlayingGame.PlayerBoard.ResourceTracker."
local read=require(root.."Experimental.BasicRead")
local policy=require(root.."Experimental.PlanningPolicies")
local shared=require(root.."Experimental.SharedEffects")
local links=require(root.."Experimental.PlanningLinks")
-- Execute the authoritative static catalogue in its own environment, rather
-- than parsing Lua source text or overwriting the mock game state.
local catalogue=setmetatable({}, {__index=_G})
assert(loadfile("src/Data.lua","t",catalogue))()
-- The shared production evaluator reads this authoritative global.
cardResourceDefinitions=assert(catalogue.cardResourceDefinitions)
gameCards={}
for guid,key in pairs({conc="concentration",will="willFocus",swift="swiftness",rage="rage",imp="improvisation",cost="march"}) do
    gameCards[guid]={resourceKey=key,cardType="Starting",
        color={(key=="rage" or key=="improvisation") and "Red" or (key=="swiftness" and "White" or "Green")}}
end
local function obj(guid,x,posture,color)
    return {guid=guid,type=color and "Dice" or "Card",posture=posture or "upright",
        color=color,getPosition=function() return {x,color and 2 or 1,0} end,
        getGMNotes=function() return "" end}
end
local physical={
    readyForXZ=function() return true end,cardPosture=function(o) return o.posture end,
    footprint=function(o) return {x=o.getPosition()[1],z=0,halfX=1,halfZ=1} end,
    overlapArea=function(a,b) return math.max(0,2-math.abs(a.x-b.x)) end,
    manaColor=function(o) return o.color end,isMana=function(o) return o.type=="Dice" end,
    isOtherEffect=function() return false end
}
gStates=setmetatable({},{__newindex=function() error("Planning must not mutate live state") end})
local function run(objects,selections)
    local choices=policy.newChoices(selections or {},physical.cardPosture)
    return read.scan(objects,gameCards,cardResourceDefinitions,physical,{
        day=true,choices=choices,powered=policy.powered,ruleAllowed=shared.linkedRuleAllowed,
        sharedEffects=shared.new(choices,physical,true,true),resolveLinks=links.resolve})
end
local conc,swift,green=obj("conc",0),obj("swift",1.5),obj("green",0,nil,"Green")
local r=run({conc,swift,green})
assert(r.totals.ranged==5 and r.totals.move==nil and r.linkState.boostSource.swift=="conc")
r=run({swift})
assert(r.totals.move==2 and r.totals.ranged==nil)
r=run({obj("will",0),obj("rage",1.5),green})
assert(r.totals.attack==7)
local imp,cost=obj("imp",0),obj("cost",1.5,"discard")
local red=obj("red",0,nil,"Red")
r=run({imp},{imp={effect="block"}})
assert(r.totals.block==nil,"Unpaid Improvisation must contribute nothing")
r=run({imp,cost},{imp={effect="block"}})
assert(r.totals.block==3 and r.totals.move==nil and r.linkState.discarded.cost=="imp")
r=run({imp,cost,red},{imp={effect="block"}})
assert(r.totals.block==5 and r.totals.move==nil)
r=run({conc,obj("imp",1.5),green},{imp={effect="block"}})
assert(r.totals.block==nil,"Free strong side still requires discard")
r=run({conc,obj("imp",1.5),obj("cost",3,"discard"),green},{imp={effect="block"}})
assert(r.totals.block==7 and r.totals.move==nil)
assert(next(gStates)==nil)
print("Shared planning action links passed")
