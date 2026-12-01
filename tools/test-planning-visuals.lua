-- Run from repo root: lua5.2 tools/test-planning-visuals.lua
package.path="src/?.lua;"..package.path
local M=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.PlanningVisuals")
local function row(guid,family,enemy,phase)
    return {guid=guid,family=family,target={enemy=enemy,phase=phase}}
end
local preview={multi=true,rows={row("rage","attack","a","attack"),
    row("block","block","b","block"),row("siege","siege","group:a,b","range")},
    group={members={a=true,b=true}}}
local specs=M.specs(preview)
assert(#specs==4 and specs[1].sourceGUID=="block" and specs[1].targetGUID=="b")
assert(specs[3].targetGUID=="a" and specs[4].targetGUID=="b")
preview.group.rangeConflict=true
assert(#M.specs(preview)==2)
preview.rows[1].target=nil
assert(#M.specs(preview)==1)
assert(#M.specs(nil)==0 and #M.specs({multi=false})==0)
assert(#M.specs({multi=true,rows={row("other","attack","c","attack")}})==1)
assert(#M.specs(preview)==1)
local damage={items={{key="a:1",owner="a"}},results={["a:1"]={units={{unit={guid="u"}}}}}}
local arrows=M.specs({damagePreview=damage})
assert(#arrows==1 and arrows[1].sourceGUID=="a" and arrows[1].targetGUID=="u" and arrows[1].resource=="damage")
print("Independent planning visual projection passed")
