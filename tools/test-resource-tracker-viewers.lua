-- Run from repo root: lua5.2 tools/test-resource-tracker-viewers.lua
local function read(path)
    local f=assert(io.open(path,"r"))
    local data=f:read("*a")
    f:close()
    return data
end
local function section(source,first,last)
    local a=assert(source:find(first,1,true),first)
    local b=assert(source:find(last,a+#first,true),last)
    return source:sub(a,b-1)
end
local function eq(actual,expected,label)
    assert(actual==expected,label..": expected "..tostring(expected)..", got "..tostring(actual))
end
local shared=read("src/Shared.lua")
local card=read("src/PlayingGame/PlayerBoard/CardRecognition.lua")
local xml=read("src/UI/ResourceTracker.xml")
local attrs={}
local colors={"Blue","Red","Green","Yellow"}
local Player={getAvailableColors=function() return colors end}
for _,color in ipairs(colors) do Player[color]={seated=true} end
local seatColors={"Blue","Red","Green","Yellow"}
local env={
    gStates={firstStarted=true,playerCount=4,turnNumber=1},
    turnOrder={{seatPos=1},{seatPos=2},{seatPos=3},{seatPos=4}},
    Player=Player,
    positionToColor=function(index) return seatColors[index] end,
    UI={setAttribute=function(id,field,value)
        attrs[id]=attrs[id] or {}
        attrs[id][field]=value
    end}
}
setmetatable(env,{__index=_G})
local source=section(shared,"function setUIVisibility(id,viewers)","--A load starts")
    ..section(card,"function resourceCardsSeatEnabled(seat)","-- Observers cannot")
    ..section(shared,"local function resourceTrackerViewerSeat(color)","--TTS team assignments")
assert(load(source,"Tracker viewer routing","t",env))()
local function attr(id,key) return attrs[id] and attrs[id][key] end
local function canSee(id,color)
    local value=attr(id,"visibility") or ""
    return value=="" or ("|"..value.."|"):find("|"..color.."|",1,true)~=nil
end
local function click(color,id,button)
    return env.resourceTrackerToggleObserver({color=color},button or "-1",id)
end
local full={"ResourceTracker","CombatEnemyPanel","CombatCalculatorHelp"}
local function sees(color,value)
    for _,id in ipairs(full) do eq(canSee(id,color),value,color.." "..id) end
end

env.resourceTrackerRefreshViewerVisibility()
eq(attr("ResourceTrackerObserverHeader","active"),"false","No hidden observers initially")
eq(click("Red","DisplayResourceTrackerDetails"),true,"Off-turn click handled")
eq(env.resourceCardsSeatEnabled(2),false,"Red's own seat preference")
eq(env.resourceCardsSeatEnabled(1),true,"Active player still enabled")
sees("Red",false)
sees("Blue",true)
sees("Green",true)
eq(canSee("ResourceTrackerObserverHeader","Red"),true,"Red can restore")
eq(canSee("ResourceTrackerObserverHeader","Blue"),false,"Blue has no duplicate header")
eq(attr("ResourceTrackerObserverHeader","active"),"true","Restore header active")
eq(click("Green","DisplayResourceTrackerDetails"),true,"Another observer hides")
sees("Red",false)
sees("Green",false)
eq(click("Red","ResourceTrackerObserverRestore"),true,"Red restores")
sees("Red",true)
sees("Green",false)
eq(env.resourceCardsSeatEnabled(1),true,"Restore does not change active preference")
eq(click("Red","ResourceTrackerObserverRestore"),true,"Repeated restore idempotent")
eq(click("Blue","DisplayResourceTrackerDetails"),false,"Active click delegated to existing automation")
eq(click("Blue","ResourceTrackerObserverRestore"),true,"Stale observer restore ignored")
eq(click("Grey","DisplayResourceTrackerDetails"),false,"Spectator not treated as a hero")
eq(click("Black","DisplayResourceTrackerDetails"),false,"GM retains normal callback")
eq(click("Green","CombatApplyWounds"),false,"Wound action not intercepted")
env.gStates.turnNumber=3
env.resourceTrackerRefreshViewerVisibility()
sees("Green",true)
eq(env.resourceCardsSeatEnabled(3),false,"Incoming hidden seat stays disabled")
eq(attr("ResourceTrackerObserverHeader","active"),"false","Incoming hero uses normal header")
env.gStates.turnNumber=1
seatColors[3]="Yellow"
seatColors[4]="Green"
env.resourceTrackerRefreshViewerVisibility()
sees("Yellow",false)
sees("Green",true)
eq(click("Yellow","ResourceTrackerObserverRestore"),true,"Seat preference follows colour changes")
eq(attr("ResourceTrackerObserverHeader","active"),"false","No hidden observers")
-- Integrate the live own/current selection with the existing observer visibility.
local modes={Red="own",Green="current"}
env.resourceTrackerExperimentSyncLive=function() return modes end
env.resourceTrackerExperimentViewerMode=function(color) return modes[color] end
env.resourceCardsSetSeatEnabled(false,4)
env.resourceTrackerRefreshViewerVisibility()
sees("Red",false)
sees("Green",true)
sees("Blue",true)
assert(canSee("ResourceTrackerObserverHeader","Green")==false)
assert(canSee("ResourceTrackerObserverHeader","Red")==false)
eq(click("Green","DisplayResourceTrackerDetails"),true,"Current-turn observer cannot change tracker setting")
eq(env.resourceCardsSeatEnabled(4),false,"Observer click leaves incoming seat setting unchanged")
modes.Red="current"
env.resourceTrackerRefreshViewerVisibility()
sees("Red",true)
sees("Green",true)
modes.Green="own"
env.resourceTrackerRefreshViewerVisibility()
sees("Green",false)
sees("Red",true)
env.resourceTrackerExperimentSyncLive=nil
env.resourceTrackerExperimentViewerMode=nil
env.gStates.playerCount=1
eq(click("Red","DisplayResourceTrackerDetails"),false,"Solo unchanged")
assert(xml:find('id="ResourceTrackerObserverHeader"',1,true))
assert(xml:find('id="ResourceTrackerObserverRestore" onClick="resourceTracker"',1,true))
print("Resource Tracker viewer routing passed")
