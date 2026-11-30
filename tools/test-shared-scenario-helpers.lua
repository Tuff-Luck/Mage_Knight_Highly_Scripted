-- Shared scenario helpers preserve physical and scenario-specific policies.
local helpers=dofile("tools/regression-helpers.lua")
local read,section,eq=helpers.read,helpers.section,helpers.eq
local dragon=read("src/PlayingGame/Scenarios/ApocalypseDragon.lua")
local apoc=read("src/PlayingGame/Scenarios/APOCScenario.lua")
local overrides={}
local tile={guid="tile",getPosition=function() return {10,1,20} end,
    getRotation=function() return {0,60,0} end}
local env=setmetatable({gStates={},terrainTiles={tile={hexFeature={center="city",["240"]="rampaging",["300"]="draconum"}}},
    angleToXY=function(obj,bearing,pos,rotation)
        eq(obj,tile,"Correct tile")
        eq(pos[1],10,"Cached position")
        eq(rotation[2],60,"Cached rotation")
        return bearing=="240" and {11,21} or {12,22}
    end,
    terrainHexBearing=function(obj,pos)
        return pos[1]==10 and "center" or pos[1]==11 and "240" or "300"
    end,
    runtimeMapSetHexFeature=function(guid,bearing,value) overrides[bearing]=value end
},{__index=_G})
assert(load(section(dragon,"function apocalypseDragonPrepareCityLair(tile)",
    "function apocalypseDragonCityVariantApplyTerrainOverride()"),"shared Dragon footprint","t",env))()
local target,rotation=env.apocalypseDragonPrepareCityLair(tile)
eq(target[1],10,"Dragon centre X")
eq(target[2],1.18,"Dragon height")
eq(target[3],20,"Dragon centre Z")
eq(rotation[2],60,"Dragon follows tile yaw")
eq(rotation[3],180,"Dragon rotation")
local lair=env.gStates.apocalypseDragonLair
eq(#lair.hexes,3,"Three occupied spaces")
eq(lair.cityHexKey,"tile|center","Former City key")
eq(lair.hexes[1].formerCity,true,"Centre is former City")
eq(lair.hexes[2].formerCity,false,"Other hex is not former City")
eq(lair.hexes[2].position[2],0.97,"Occupied hex height")
eq(overrides.center,"","Covered site removed")
eq(overrides["240"],nil,"Rampaging enemies preserved")
eq(overrides["300"],nil,"Draconum preserved")
eq(env.gStates.hexOverideSave.tile.center,"","Persisted site override")
for _,source in ipairs({dragon,apoc}) do
    assert(source:find("local target,dragonRotation=apocalypseDragonPrepareCityLair(tile)",1,true),
        "City replacement must use the shared footprint")
end
local quests=read("src/PlayingGame/Scenarios/Quests.lua")
local qenv=setmetatable({GUID={bag={discard={keepGarrison="keep",towerGarrison="tower",cityGarrison="city",
    draconum="dragon",orcs="orc",dungeon="dungeon",ruin="ruin"}}},
    monsterPugs={orc={pugType="green"},ruin={pugType="yellow"},unknown={pugType="other"}},
    getObjectFromGUID=function(guid) return guid end},{__index=_G})
local map=section(quests,"local apocalypseQuestEnemyDiscardByType={","apocalypseQuestPlaceNamedEnemy=function")
local lookup=section(quests,"local function apocalypseQuestEnemyDiscardDestination(enemy)",
    "local function apocalypseQuestDiscardEnemyNow(enemy)")
local destination,mapping=assert(load(map..lookup.."\nreturn apocalypseQuestEnemyDiscardDestination,apocalypseQuestEnemyDiscardByType",
    "Quest discard mapping","t",qenv))()
eq(mapping.yellow,"ruin","Named enemy lookup retains Ruin pile")
eq(destination({guid="orc"}),"orc","Ordinary enemy cleanup uses shared mapping")
eq(destination({guid="ruin"}),nil,"Ruin site tokens are excluded from Quest cleanup")
eq(destination({guid="unknown"}),nil,"Unknown enemy not routed")
print("Shared scenario helper regressions passed")
