-- Run from repo root: lua5.2 tools/test-planning-choice-controls.lua
local M=assert(loadfile("src/PlayingGame/PlayerBoard/ResourceTracker/Experimental/ChoiceControls.lua"))()
local function context()
    return {expanded=true,choiceControls=true,selections={}}
end
local function row(guid,side,selected)
    return {guid=guid,name="Rage",sideways=side,selected=selected,
        options={{key="attack",label="Attack 2"},{key="block",label="Block 2"}}}
end
local a,b=context(),context()
M.setRows(a,{row("a",false,"attack"),row("b",false,"attack")})
M.setRows(b,{row("c",false,"attack")})
assert(M.label(a)=="1/2 Rage: Attack 2")
assert(M.click(a,"-1",function() return true end)=="changed")
assert(a.selections.a.effect=="block" and next(b.selections)==nil)
assert(M.click(a,"-2",function() error("Navigation must not mutate") end)=="navigate")
assert(a.choiceGUID=="b")
assert(not M.click(a,"-1",function() return false end) and a.selections.b==nil)
M.setRows(a,{row("a",true,"attack"),row("b",true,"attack")})
assert(a.choiceGUID=="b","Refresh preserves cursor")
M.click(a,"-1",function() return true end)
assert(a.selections.b.sideways=="block" and a.selections.b.effect==nil)
M.setRows(a,{row("a",false,"block")})
assert(a.choiceGUID=="a")
a.expanded=false
assert(not M.click(a,"-1",function() return true end))
M.setRows(a,{})
assert(not a.choiceGUID and M.label(a)=="No resource choices")
print("Planning choice control isolation passed")
