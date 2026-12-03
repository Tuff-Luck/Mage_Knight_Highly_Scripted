-- Run from repository root: lua5.2 tools/test-resource-planning-pools.lua
local function read(path)
    local f=assert(io.open(path,"r"))
    local s=f:read("*a")
    f:close()
    return s
end
local function section(source,first,last)
    local a=assert(source:find(first,1,true),first)
    local b=assert(source:find(last,a+#first,true),last)
    return source:sub(a,b-1)
end
local root="src/PlayingGame/PlayerBoard/"
local env=setmetatable({
    gStates={turnNumber=1,resourceTracker={move={move=-3,travelSpent=3},
        influence={generated=-2,reputation=4,cityShields=2},healing={healing=1}}},
    turnOrder={{seatPos=1},{seatPos=2},{seatPos=3}},
    resourceCardsPanelOpen=function() return true end,
    resourceCardsSeatEnabled=function(seat) return seat~=3 end,
    resourceCardScanBySeat={
        [1]={totals={move=6,influence=7,healing=1}},
        [2]={totals={move=2,influence=5,healing=3},phaseAttackPreview={attack=2}},
        [3]={totals={influence=10}}
    }
},{__index=_G})
local factory=assert(loadfile(root.."ResourceTracker/Core/State.lua","t",env))()
local private=factory()
env.trackerPrivate=private
local live=env.gStates.resourceTracker
assert(private.resourceTrackerForSeat(1)==live,"Live pool remains authoritative")
local two=private.resourceTrackerForSeat(2)
local three=private.resourceTrackerForSeat(3)
assert(two~=three and two.influence~=three.influence and two~=live)
assert(two.influence.reputation==nil and two.influence.cityShields==nil and two.move.travelSpent==nil)
two.influence.generated=-1
two.healing.healing=2
assert(live.influence.generated==-2 and three.influence.generated==0)
assert(private.resourceTrackerForSeat(5)==nil and private.resourceDraftBySeat[5]==nil)
local source=read(root.."CardRecognition.lua")
local snapshot=section(source,"function resourceCardsCurrentTotals()","local function resourceCardsMoveByRole(")
assert(load(snapshot,"Effective pool projection","t",env))()
-- Bind the function installed in this isolated environment, not the global
-- active-player signature inferred from the production source.
---@type fun(seat?: integer): table
local effectiveSnapshot=assert(rawget(env,"resourceCardsEffectiveValueSnapshot"))
local active=effectiveSnapshot()
local other=effectiveSnapshot(2)
assert(active.tracker==live and other.tracker==two)
assert(env.resourceCardsEffectiveValue("influence","generated",active)==5)
assert(env.resourceCardsEffectiveValue("influence","generated",other)==4)
assert(env.resourceCardsEffectiveValue("healing","healing",other)==5)
assert(env.resourceCardsEffectiveValue("attack","physical",other)==2)
-- Real initial-choice scoring must use the same seat-owned offsets.
env.resourceCardScanBySeat[1].cards={}
env.resourceCardScanBySeat[2].cards={}
local choiceFactory=assert(loadfile(root.."ResourceTracker/Cards/ResourceChoices.lua","t",env))()
local scores=choiceFactory(private,function() return {} end,{},nil).trackerChoiceScores
assert(scores("unused",1).influence==5,"Active score excludes interaction modifiers")
assert(scores("unused",2).influence==4 and scores("unused",2).healing==5,
    "Planning score never borrows the active hero's spending")
assert(not effectiveSnapshot(3).open,"Minimised draft unavailable")
assert(not effectiveSnapshot(4).open,"No scan means no draft display")
assert(not effectiveSnapshot(5).open,"Dummy cannot have planning UI")
env.resourceCardsPanelOpen=function() return false end
assert(not effectiveSnapshot().open)
assert(effectiveSnapshot(2).open,"Planning projection independent of active panel")
-- A stale/off-turn publication must return before even reading the remaining
-- context fields, let alone writing game state or invoking game callbacks.
local publication=assert(loadfile(root.."ResourceTracker/Scanning/ScanPublication.lua","t",env))()
local offTurn=setmetatable({seatPos=2},{__index=function(_,key) error("Unexpected read "..key) end})
assert(publication.publish(offTurn)==false)
assert(env.gStates.resourceTracker==live and env.resourceCardScanBySeat[2].totals.influence==5)
private.retireSeatRuntime(2)
assert(private.resourceDraftBySeat[2]==nil and private.resourceTrackerForSeat(2).influence.generated==0)
assert(private.resourceTrackerForSeat(3)==three)
env.gStates.turnNumber=2
assert(private.resourceTrackerForSeat(2)==live,"Turn promotion remains authoritative")
print("Resource planning pool ownership and publication guard passed")
