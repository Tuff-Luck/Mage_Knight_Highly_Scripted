package.path="src/?.lua;"..package.path
local highlights=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningHighlights")
local objects,calls={},{}
local function make(guid,kind)
    local obj={guid=guid,kind=kind,highlightOn=function(color) calls[guid]=color end,
        highlightOff=function() calls[guid]="off" end}
    objects[guid]=obj
    return obj
end
local card=make("a","card")
local neutral=make("b","card")
local linked=make("c","card")
local partial=make("d","card")
local die=make("e","mana")
local crystal=make("f","mana")
local wound=make("g","wound")
local owns={}
local deps={getObject=function(guid) return objects[guid] end,
    ready=function() return true end,kind=function(obj) return obj.kind end,
    crystal=function(obj) return obj==crystal end,cardData=function() return {} end,
    productionOwns=function(guid) return owns[guid] end,belongs=function() return true end,
    color=function(kind,powered) return kind..(powered and "+" or "") end}
local result={observed={{guid="a",resources={move=2},powered=true},
    {guid="b",resources={}},{guid="c",resources={attack=2},linkedBy="a"},
    {guid="d",partial=true,resources={move=2}},{guid="g",skipped=true}},
    manaAssigned={e="a",f="a"}}
local desired=highlights.project(result,{card,neutral,linked,partial,die,crystal,wound},deps)
assert(desired.a.kind=="green" and desired.a.powered)
assert(desired.b.kind=="blue" and desired.c.kind=="purple")
assert(desired.d.kind=="yellow" and desired.e.powered and not desired.f and not desired.g)
local first={live=true,visible=true,expanded=true,ready=true}
local second={live=true,visible=true,expanded=true,ready=true}
highlights.sync(first,desired,deps)
assert(calls.a=="green+" and calls.b=="blue" and calls.c=="purple+")
highlights.sync(second,{a={kind="yellow",powered=false}},deps)
highlights.clear(first,deps)
assert(calls.a=="yellow" and calls.b=="off")
assert(highlights.relinquish("a"))
calls.a="production" owns.a=true
highlights.clear(second,deps)
highlights.sync(second,desired,deps)
assert(calls.a=="production")
second.visible=false
highlights.sync(second,desired,deps)
assert(calls.a=="production" and calls.c=="off")
print("Planning highlights and ownership tests passed")
