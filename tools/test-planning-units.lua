-- Run from repository root: lua5.2 tools/test-planning-units.lua
package.path="src/?.lua;"..package.path
local M=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningUnits")
dofile("src/PlayingGame/PlayerBoard/Units/UnitResources.lua")
local function context() return {selections={}} end
local function entry(guid,ready,unwounded)
    return {guid=guid,ready=ready,unwounded=unwounded,unit={getName=function() return guid end}}
end
local a,b=context(),context()
local guid="484fa3"
local function state(ready,unwounded) return {units={entry(guid,ready,unwounded)},bannersByUnit={}} end
M.observe(a,state(false,true),"turn1")
assert(not a.unitActive[guid],"Already-spent Unit must not be counted")
M.observe(a,state(true,true),"turn1")
M.observe(a,state(false,true),"turn1")
local records,rows=M.evaluate(a,state(false,true),unitResourceDefinitions,true)
assert(#records==1 and records[1].resources.attack==2 and #rows[1].options==4)
a.selections[guid]={effect="unit:2"}
records=M.evaluate(a,state(false,true),unitResourceDefinitions,true)
assert(records[1].resources.block==2)
M.observe(b,state(false,true),"turn1")
assert(not b.unitActive[guid])
M.observe(a,state(false,false),"turn1")
assert(not a.unitActive[guid])
M.observe(a,state(false,true),"turn1")
assert(not a.unitActive[guid],"Healing alone does not reactivate")
M.observe(a,state(true,true),"turn1")
M.observe(a,state(false,true),"turn1")
M.observe(a,state(false,true),"turn2")
assert(not a.unitActive[guid])
assert(#M.options(unitResourceDefinitions["c10664"])==2,"Self-wounding ability excluded")
assert(#M.options(unitResourceDefinitions["84e5d3"])==2,"Paid abilities excluded")
print("Independent Unit observation and numeric choices passed")
