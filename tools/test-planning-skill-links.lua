-- Run from repository root: lua5.2 tools/test-planning-skill-links.lua
package.path="src/?.lua;"..package.path
local root="PlayingGame.PlayerBoard.ResourceTracker."
local links=require(root.."Experimental.PlanningSkillLinks")
local read=require(root.."Experimental.BasicRead")
local policy=require(root.."Experimental.PlanningPolicies")
gameCards={card={cardType="Starting",resourceKey="rage",color={"Red"}}}
skillResourceDefinitions={pain={linkedCard={targetKind="wound",posture="sideways",sideways={value=2}}},
    desperate={linkedCard={targetKind="card",posture="sideways",sideways={value=2,faceDownValue=3}}},
    universal={linkedCard={targetKind="card",posture="sideways",sideways={value=3,manaRequired=true,matchingManaValue=4}}}}
local function object(id,kind,x,face,color)
    return {guid=id,type=kind=="card" or kind=="wound" and "Card" or "Tile",kind=kind,is_face_down=face,color=color,
        getPosition=function() return {x,1,0} end}
end
local card=object("card","card",0) card.type="Card"
local wound=object("wound","wound",0) wound.type="Card"
local physical={readyForXZ=function() return true end,cardPosture=function() return "sideways" end,
    resourceObjectKind=function(o) return o.kind end,manaColor=function(o) return o.color end,
    isMana=function(o) return o.color~=nil end,isOtherEffect=function(o) return o.kind=="skill" end,
    footprint=function(o) return {x=o.getPosition()[1],z=0,halfX=1,halfZ=1} end,
    overlapArea=function(a,b) return math.max(0,2-math.abs(a.x-b.x)) end}
local function run(objects)
    local choices=policy.newChoices({},physical.cardPosture)
    local allowed,resolve=links.new(choices,true,physical,skillResourceDefinitions)
    return read.scan(objects,gameCards,{},physical,{day=true,choices=choices,powered=policy.powered,
        linkedSkill=allowed,resolveSkillLinks=resolve,choiceControls=true})
end
assert(run({wound}).totals.move==nil)
local r=run({wound,object("pain","skill",0)})
assert(r.totals.move==2 and r.recognized==2)
r=run({card,object("desperate","skill",0,true)})
assert(r.totals.move==3 and r.recognized==2)
local universal=object("universal","skill",0)
r=run({card,universal})
assert(r.totals.move==1)
r=run({card,universal,object("red","mana",0,false,"Red")})
assert(r.totals.move==4 and r.manaAssigned.red=="card")
r=run({card,universal,object("blue","mana",0,false,"Blue")})
assert(r.totals.move==3)
assert(run({card}).totals.move==1)
-- A neutral printed effect and an Artifact can still receive a sideways Skill.
gameCards.card.resourceTracked=false
r=run({card,object("desperate","skill",0,true)})
assert(r.totals.move==3 and r.recognized==2)
gameCards.card.cardType="Artifact"
r=run({card,object("desperate","skill",0,true)})
assert(r.totals.move==3 and r.recognized==2)
print("Independent sideways Skill links passed")
