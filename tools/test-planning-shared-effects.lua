-- Run from repo root: lua5.2 tools/test-planning-shared-effects.lua
package.path="src/?.lua;"..package.path
local root="PlayingGame.PlayerBoard.ResourceTracker."
local read=require(root.."Experimental.BasicRead")
local policy=require(root.."Experimental.PlanningPolicies")
local shared=require(root.."Experimental.SharedEffects")
local f=assert(io.open("src/Data.lua","r"))
local text=f:read("*a") f:close()
local start=assert(text:find("cardResourceDefinitions={",1,true))
local tail=text:sub(start)
local finish=assert(tail:find("\n}",1,true))
assert(load(tail:sub(1,finish+1)))()
gameCards={rage={cardType="Starting",resourceKey="rage",color={"Red"}},
    snow={cardType="Spell",resourceKey="spellSnowstorm",color={"Blue"}},
    threaten={cardType="Starting",resourceKey="threaten",color={"Red"}},
    frost={cardType="Advanced Action",resourceKey="frostBridge",color={"Blue"}},
    imp={cardType="Advanced Action",resourceKey="improvisation",color={"Red"}}}
local function obj(guid,kind,x,color)
    return {guid=guid,type=kind,color=color,getPosition=function() return {x,kind=="Card" and 1 or 2,0} end}
end
local physical={readyForXZ=function() return true end,cardPosture=function() return "upright" end,
    footprint=function(o) return {x=o.getPosition()[1],z=0,halfX=1,halfZ=1} end,
    manaColor=function(o) return o.color end,isMana=function(o) return o.type=="Dice" end,isOtherEffect=function() return false end}
local function run(objects,day)
    local choices=policy.newChoices({},physical.cardPosture)
    return read.scan(objects,gameCards,cardResourceDefinitions,physical,{day=day,choices=choices,powered=policy.powered,
        ruleAllowed=shared.ruleAllowed,sharedEffects=shared.new(choices,physical,day)})
end
gStates=setmetatable({},{__newindex=function() error("Shared planning must not write game state") end})
local snow=obj("snow","Card",0)
local blue=obj("blue","Dice",0,"Blue")
local black=obj("black","Dice",0,"Black")
local r=run({snow},false)
assert(r.totals.rangedIce==nil and r.totals.siegeIce==nil)
r=run({snow,black},false)
assert(r.totals.rangedIce==nil and r.totals.siegeIce==nil,"Black alone cannot cast")
r=run({snow,blue},false)
assert(r.totals.rangedIce==5 and r.totals.siegeIce==nil)
r=run({snow,blue,black},false)
assert(r.totals.siegeIce==8 and r.totals.rangedIce==nil)
r=run({snow,blue,black},true)
assert(r.totals.rangedIce==5 and r.manaAssigned.black==nil)
local threat=obj("threaten","Card",5)
local red=obj("red","Dice",5,"Red")
r=run({threat,red},true)
assert(r.totals.influence==5 and r.partial==1)
r=run({obj("frost","Card",0),blue},true)
assert(r.totals.move==4 and r.partial==1)
r=run({snow,blue,obj("imp","Card",5)},false)
assert(not r.manaDeferred and r.totals.rangedIce==5,"Unrelated unsupported Action must not block Spell casting")
assert(next(gStates)==nil)
print("Shared planning effects passed")
