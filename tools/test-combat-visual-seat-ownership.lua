package.path="src/?.lua;"..package.path
-- Run from repo root: lua5.2 tools/test-combat-visual-seat-ownership.lua
local f=assert(io.open("src/PlayingGame/Combat/AttackAssignments.lua","r"))
local code=f:read("*a")
f:close()
local function section(first,last)
    local a=assert(code:find(first,1,true),first)
    local b=assert(code:find(last,a+#first,true),last)
    return code:sub(a,b-1)
end
local compose=assert(load(section("local function composeSeatVisualLines(","local function composedVisualLines()")
    .."\nreturn composeSeatVisualLines"))()
local one,two={},{}
local runtime={active=one,bySeat={[1]=one,[2]=two}}
local a,b,c={id="a"},{id="b"},{id="c"}
local lines={a}
assert(compose(runtime,lines)==lines,"Single published seat avoids copying")
two.visualLines={b}
local combined=compose(runtime,lines)
assert(#combined==2 and combined[1]==a and combined[2]==b)
combined=compose(runtime,{c})
assert(#combined==2 and combined[1]==c and combined[2]==b,"Another seat survives refresh")
combined=compose(runtime,{})
assert(#combined==1 and combined[1]==b,"Clearing active arrows preserves other seat")
runtime.active=two
combined=compose(runtime,{b})
assert(#combined==1 and combined[1]==b,"Changing active seat does not duplicate lines")

local discarded,removed={},{}
local function object(guid,kind)
    return {guid=guid,type=kind=="unit" and "Card" or "Tile",
        hasTag=function(tag) return kind=="ghost" and tag=="CombatPreviewWound" end,
        getGMNotes=function() return kind=="ghost" and "Combat Preview Wound" or "" end,
        destruct=function() removed[guid]=true end}
end
local entries={u1={seat=1,guids={"g1"},kind="normal"},u2={seat=2,guids={"g2"},kind="normal"}}
local env=setmetatable({
    PREVIEW_WOUND_TAG="CombatPreviewWound",previewWoundsByUnit=entries,
    previewOrphansScanned=false,
    previewDiscardWounds=function(entry) discarded[entry.seat]=true end,
    previewUnitMarker=function(obj) removed[obj.guid]=true end,
    unitLayoutIsUnit=function(obj) return obj.type=="Card" end,
    getObjects=function() return {object("g2","ghost"),object("orphan","ghost"),
        object("u2","unit"),object("orphanMarker","unit"),object("permanent","wound")} end,
    resourceCardsPanelOpen=function() return true end,
    getObjectFromGUID=function() return nil end,
},{__index=_G})
assert(load(section("local function previewSweepOrphans()","local function previewMakePermanent(")
    ..section("function attackAssignmentsUnitPreviewSync(","-- Physical destruction is separate from planning."),"Preview seat ownership","t",env))()
env.attackAssignmentsUnitPreviewSync(1,{},nil)
assert(entries.u1==nil and discarded[1] and entries.u2~=nil and not discarded[2])
assert(removed.orphan and removed.orphanMarker and not removed.g2 and not removed.u2 and not removed.permanent)
env.attackAssignmentsUnitPreviewClear(1)
assert(entries.u2~=nil and not discarded[2],"Seat clear must not remove another seat's preview")
env.attackAssignmentsUnitPreviewClear(2)
assert(entries.u2==nil and discarded[2])
entries.u1={seat=1,guids={},kind="normal"}
entries.u2={seat=2,guids={},kind="normal"}
env.attackAssignmentsUnitPreviewClear()
assert(next(entries)==nil,"Explicit whole-table clear still works")
print("Combat visual seat ownership passed")
