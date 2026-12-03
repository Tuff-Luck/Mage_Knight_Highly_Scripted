local observation=assert(loadfile("src/PlayingGame/PlayerBoard/ResourceTracker/Experimental/PlanningObservation.lua"))()
local objects={}
local function obj(guid,kind)
    local value={guid=guid,kind=kind,inside=true,ready=true}
    objects[guid]=value
    return value
end
local card=obj("card","card")
local mana=obj("mana","mana")
local skill=obj("skill","skill")
obj("unseen","card")
local contents={card,mana,skill}
local zone={getObjects=function() return contents end}
local deps={getObject=function(guid) return objects[guid] end,kind=function(o) return o.kind end,
    ready=function(o) return o.ready end,inside=function(o,_zone) return o.inside end,enemy=function(_obj) return false end}
local context={}
local function read()
    local set={}
    for _,o in ipairs(observation.objects(context,zone,deps)) do set[o.guid]=true end
    return set
end
local seen=read()
assert(seen.card and seen.mana and seen.skill and not seen.unseen)
contents={}
seen=read()
assert(seen.card and seen.skill and not seen.mana and not seen.unseen,
    "Recover only known physical play sources; outside-zone mana never pays")
card.ready=false
skill.inside=false
seen=read()
assert(not seen.card and not seen.skill and not context.playCandidates.skill)
card.ready=true
seen=read()
assert(seen.card)
print("Planning shallow-zone observation passed")
