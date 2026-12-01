-- Run from repo root: lua5.2 tools/test-wound-confirmation-context.lua
package.path="src/?.lua;"..package.path
local M=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.WoundConfirmation")
local function fixture(seat)
    local ledger={seat=seat,hasPreview=true,applied={},preview={attack={hand=2,discard=0}}}
    local context={seat=seat,turn=3,phasePreview={seat=seat,turn=3,
        damageResults={attack={heroWounds=2}},damage={targets={attack="unitA"}}},
        assignments={targets={block="enemyA"},explicit={block=true}},
        choices={reductions={enemyA="first"},arrows={block="enemyA"}}}
    return ledger,context
end
local a,ac=fixture(1)
local b,bc=fixture(2)
local first,second=M.signature(a,ac),M.signature(b,bc)
assert(first and second and first~=second)
assert(M.signature(a,bc)==nil and M.signature(b,ac)==nil)
bc.assignments.targets.block="enemyB"
assert(M.signature(b,bc)~=second and M.signature(a,ac)==first)
bc.scanAwaitingRescan=true
assert(M.signature(b,bc)==nil and M.signature(a,ac)==first)
ac.phasePreview.damage.targets.attack="unitB"
assert(M.signature(a,ac)~=first,"Equal wound counts cannot hide changed damage target")
ac.phasePreview.damage.targets.attack="unitA"
assert(M.signature(a,ac)==first)
ac.choices.reductions.enemyA="second"
assert(M.signature(a,ac)~=first)
ac.choices.reductions.enemyA="first"
assert(M.signature(a,ac)==first)
ac.phasePreview.turn=2
assert(M.signature(a,ac)==nil)
ac.phasePreview.turn=3
ac.phasePreview.seat=2
assert(M.signature(a,ac)==nil)
ac.phasePreview.seat=1
a.phaseLock=ac.phasePreview
ac.phasePreview=nil
local locked=M.signature(a,ac)
assert(locked and M.phaseFor(a,ac)==a.phaseLock)
ac.choices.reductions.enemyA="irrelevant-after-lock"
assert(M.signature(a,ac)==locked)
a.phaseLock.seat=2
assert(M.signature(a,ac)==nil)
a.phaseLock=nil
assert(M.signature(a,ac)==nil)
print("Wound confirmation context isolation passed")
