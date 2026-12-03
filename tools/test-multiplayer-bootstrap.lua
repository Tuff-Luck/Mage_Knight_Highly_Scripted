-- The editor can round-trip Global.lua from an older game. Its stable
-- Callbacks dependency must still bring in the experimental module.
local function read(path)
    local f=assert(io.open(path,"r"))
    local s=f:read("*a") f:close() return s
end
local entry=read(".tts/objects/Global.lua")
local callbacks=read("src/PlayingGame/GameFlow/Callbacks.lua")
local module="PlayingGame.PlayerBoard.ResourceTracker.Experimental.Probe"
assert(entry:find('require("PlayingGame.GameFlow.Callbacks")',1,true),"Global no longer loads Callbacks")
local requireLine='require("'..module..'")'
local loadAt=assert(callbacks:find(requireLine,1,true),"Missing probe bootstrap dependency")
local validateAt=assert(callbacks:find("validatePublicUICallbacks()",1,true))
assert(loadAt<validateAt,"Probe must load before callback validation")
local registered={}
local env=setmetatable({
    require=function() return {} end,
    publishPublicUICallbacks=function(items)
        for name,callback in pairs(items) do
            assert(type(callback)=="function",name)
            registered[name]=true
        end
    end
},{__index=_G})
local function loadProbe(name)
    assert(name==module)
    assert(loadfile("src/"..name:gsub("%.","/")..".lua","t",env))()
end
-- Execute the actual callback bootstrap statement, not a duplicate require.
local bootstrap=assert(load(callbacks:sub(loadAt,loadAt+#requireLine-1),"bootstrap","t",{require=loadProbe}))
bootstrap()
for _,name in ipairs({"resourceTrackerExperimentClick","resourceTrackerExperimentViewClick","resourceTrackerExperimentNoop",
    "resourceTrackerExperimentObjectClicked","resourceTrackerExperimentEnemyClicked"}) do
    assert(registered[name],"Probe failed to publish "..name)
    assert(callbacks:find('"'..name..'"',1,true),"Callback validation missing "..name)
end
assert(type(env.resourceTrackerExperimentSyncLive)=="function")
assert(type(env.resourceTrackerExperimentOnLoad)=="function")
assert(type(env.resourceTrackerExperimentStatus)=="function")
assert(read(".tts/objects/Global.xml"):find('UI/MultiplayerCalculator.xml',1,true),"Missing static panels")
print("Multiplayer bootstrap dependency and callback publication passed")
