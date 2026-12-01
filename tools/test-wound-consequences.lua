-- Run from repo root: lua5.2 tools/test-wound-consequences.lua
package.path="src/?.lua;"..package.path
local M=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.WoundConsequences")
local items={{key="enemy:1"}}
local a,b={applied={}},{applied={}}
M.record(a,items,{["enemy:1"]={heroWounds=2,discard=1,paralyse=true,
    units={{unit={guid="u"},wounded=true,destroyed=true,absorbed=3}}}},false,0,{"card"})
M.record(b,items,{["enemy:1"]={heroWounds=5}},false,0,{})
local _,h,d,changed,effects=M.pending(a)
assert(h==2 and d==1 and not changed and effects.handDiscard)
assert(effects.unitAssignments==1 and effects.destroyCount==1 and effects.stagedDiscardCount==1)
local _,bh,bd,_,be=M.pending(b)
assert(bh==5 and bd==0 and not be.handDiscard and be.unitAssignments==0)
a.applied["enemy:1"]={hand=1,discard=1,paralyse=true,destroyed={u=3}}
a.handDiscardApplied=true
a.playDiscardApplied={card=true}
a.damageAssignmentsCommitted=true
local _,remaining,poison,_,pending=M.pending(a)
assert(remaining==1 and poison==0 and not pending.handDiscard and pending.destroyCount==0
    and pending.stagedDiscardCount==0 and not pending.unitCommitPending)
assert(b.applied["enemy:1"]==nil and b.preview["enemy:1"].hand==5)
a.phaseLock={attackDiscards={"frozen"}}
M.record(a,items,{["enemy:1"]={heroWounds=2,discard=1,committedDestroyed={u=3}}},false,0,{"new"})
assert(a.preview["enemy:1"].destroyed.u==3 and a.previewStagedDiscards[1]=="frozen")
print("Wound consequence isolation passed")
