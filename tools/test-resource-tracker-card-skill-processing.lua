-- Exercise the production scan passes with current records and controlled helpers.
package.path="src/?.lua;"..package.path
local root="src/PlayingGame/PlayerBoard/ResourceTracker/"
local function eq(actual,expected,label)
    assert(actual==expected,label..": expected "..tostring(expected)..", got "..tostring(actual))
end
local function card(guid) return {guid=guid} end
local function posture(obj) return "upright" end
local function add(result,totals)
    result.contributes=false
    for key,value in pairs(result.resources or {}) do
        if type(value)=="number" then
            totals[key]=(totals[key] or 0)+value
            result.contributes=result.contributes or value~=0
        end
    end
end
local env=setmetatable({gameCards={},cardResourceDefinitions={},skillResourceDefinitions={},
    gStates={resourceCardPlayOrder={}},resourceCardsArtifactBroken=function() return false end},
    {__index=_G})
local played=assert(loadfile(root.."Cards/PlayedCardScan.lua","t",env))()
local interactions=assert(loadfile(root.."Cards/CrossCardEffects.lua","t",env))()
local skillPass=assert(loadfile(root.."Cards/SkillInteractions.lua","t",env))()
local unit,action,following,skill=card("unit"),card("action"),card("following"),card("skill")
env.gameCards.action={cardType="Advanced Action",resourceKey="action"}
env.gameCards.following={cardType="Starting",resourceKey="following"}
env.cardResourceDefinitions.action={unitCombatBoost={normal=1,powered=2},
    preventUnitDamage=true,poweredUnitResistances=true,poweredHeroFirstWound=true,
    movementEffects={powered={jumpTwoSpaces=true}},followingMoveBonus={normal={count=1,amount=1},powered={all=true,amount=2}}}
env.cardResourceDefinitions.following={}
local printed={move=2}
local ctx={seatPos=1,cards={action,following},powered={action=true},boostBy={},repeatByTarget={},
    linkedCardBySource={},discarded={},hasDiscard={},spellCastingPaid={},links={},skillLinksByTarget={},
    discardBoostBySource={},inventoryCrystalCounts={},monsters={},footprints={},current={},records={},totals={},
    terrainModifiers={},movementEffects={jumpTwoSpaces=false,ignoreRampagers=false,windFlightMax=0,singleSpaceDiscount=0},
    trackerPrivate={totalsKeys={move=true}},combatConfig={ambushCombatCategories={}},manaByCard={},
    extraTerrainManaByCard={},cardPosture=posture,linkedColorChoices=function() return nil end,
    sideChoices=function() return nil end,calculateCard=function(obj,powered)
        return {guid=obj.guid,complete=true,powered=powered,resources=printed,links={},status="green"}
    end,resourceCardsRecruitInfluenceBonus=function() return 0 end,
    showChoiceButtons=function() end,cardTerrainEffects=function() return {} end,
    resourceCardsIgnoreSiteFortification=function(rule,result,obj) return obj.guid=="action" end,
    addResourceAmounts=add,setHighlight=function() end,usesCurrentHexBlock=false,usesCurrentHexHealing=false,
    ignoreSiteFortifications=false,unitCombatBoost=0,preventUnitDamage=false,
    allUnitResistances=false,heroFirstWoundIgnored=false}
local block,heal,ignore,boost,prevent,resist,wound=played.process(ctx)
eq(ctx.records.action.powered,true,"Paid strong side reaches the card record")
eq(ctx.totals.move,4,"Both played cards contribute once")
eq(ctx.current.following,true,"Played source registered")
eq(ctx.movementEffects.jumpTwoSpaces,true,"Movement flags retained")
eq(block,false,"No terrain Block invented")
eq(heal,false,"No terrain Healing invented")
eq(ignore,true,"Site Fortification bypass returned")
eq(boost,2,"Unit boost returned to coordinator")
eq(prevent,true,"Damage prevention returned")
eq(resist,true,"Unit resistances returned")
eq(wound,true,"Hero mitigation returned")
env.gStates.resourceCardPlayOrder={action=1,following=2}
ctx.wounds={}
interactions.process(ctx)
interactions.tirelessness(ctx.cards,ctx.records,ctx.totals,ctx.cardPosture)
eq(ctx.records.following.resources.move,4,"Tirelessness boosts only later card")
eq(ctx.records.action.resources.move,2,"Origin does not boost itself")
eq(ctx.totals.move,6,"Following-card bonus updates shared totals")
eq(printed.move,2,"Shared printed resource table remains unchanged")
env.skillResourceDefinitions.skill={unitBoost={attack=2},attackPhaseFallback=true,
    choices={{key="attack",attack=2}}}
ctx.skills={skill}
ctx.objects={unit=unit}
ctx.activations={unit={seatPos=1}}
ctx.records.unit={guid="unit",kind="unit",complete=true,resources={siegeFire=3},links={},status="green"}
ctx.totals.siegeFire=3
ctx.manaBySkill={}
ctx.skillLinksBySkill={}
ctx.calculateSkill=function(obj) return {guid=obj.guid,kind="skill",links={},resources=nil} end
ctx.chosenEffect=function(guid,powered,choices) return choices[1] end
ctx.choiceCategory=function(choice) return choice.key end
ctx.footprint=function(obj) return {} end
ctx.overlapArea=function() return 1 end
local coopLinks=require("PlayingGame.PlayerBoard.ResourceTracker.Experimental.CoopLinkCommitment")
local lock={coopLinks={objects={},boost={},discard={}},objectKeys={unit=true}}
ctx.committedLinkAllowed=function(source,target,mode) return coopLinks.allowsPhase(lock,source,target,mode) end
skillPass.process(ctx)
eq(ctx.records.unit.resources.siegeFire,3,"Committed Unit retains frozen Siege")
eq(ctx.records.unit.resources.attackFire,nil,"New Leadership link cannot modify committed Unit")
eq(ctx.records.skill,nil,"Rejected Skill does not publish a link")
lock=nil
skillPass.process(ctx)
eq(ctx.records.unit.resources.siegeFire,nil,"Leadership removes original Siege")
eq(ctx.records.unit.resources.attackFire,5,"Leadership converts and boosts actual element")
eq(ctx.totals.siegeFire,0,"Converted resource is removed from totals")
eq(ctx.totals.attackFire,5,"Converted Attack is counted once")
eq(ctx.records.unit.status,"green","Activated Unit remains green")
eq(ctx.records.skill.status,"purple","Linked Skill is purple")
eq(ctx.records.skill.links[1],"unit","Skill links to actual Unit")
-- Snapshot behavior is independent of the selected powered side and scan count.
local state={}
eq(played.woundCountForPlay(state,"inNeed",4,false),nil,"Sideways play does not capture")
eq(played.woundCountForPlay(state,"inNeed",4,true),4,"First upright play captures Wounds")
eq(played.woundCountForPlay(state,"inNeed",1,true),4,"Healing does not reduce stored Wounds")
eq(played.woundCountForPlay(state,"inNeed",6,true),4,"New Wounds do not increase stored Wounds")
eq(played.woundCountForPlay(state,"inNeed",nil,true),4,"Unavailable observation retains count")
eq(played.woundCountForPlay(state,"second",2,true),2,"Separate card has independent count")
state.resourceCardWoundSnapshots.inNeed.recount=true
eq(played.woundCountForPlay(state,"inNeed",nil,true),4,"Pending Recount waits for observation")
eq(played.woundCountForPlay(state,"inNeed",0,true),0,"Recount accepts zero Wounds")
eq(played.woundCountForPlay(state,"inNeed",3,true),0,"Zero snapshot survives subsequent scan")
eq(state.resourceCardWoundSnapshots.inNeed.recount,nil,"Recount is consumed once")
state.resourceCardWoundSnapshots.inNeed=nil
eq(played.woundCountForPlay(state,"inNeed",3,true),3,"Replay captures new count")
-- Exercise the actual played-card scan argument rather than only the helper.
env.cardResourceDefinitions.action={woundBonus={normal=1,powered=2}}
ctx.cards={action}
ctx.calculateCard=function(obj,powered,boost,linked,discarded,hasDiscard,skillLink,choices,repeated,discardBonus,count)
    return {guid=obj.guid,complete=true,powered=powered,resources={influence=(powered and 5 or 2)
        +count*(powered and 2 or 1)},links={},status="green"}
end
local function scanWounds(count,powered)
    ctx.woundCount=count
    ctx.powered.action=powered
    ctx.current,ctx.records,ctx.totals={},{},{}
    played.process(ctx)
    return ctx.totals.influence
end
eq(scanWounds(4,false),6,"Normal effect uses initial Wounds")
eq(scanWounds(1,true),13,"Powered effect uses stored Wounds")
eq(scanWounds(0,true),13,"Healing does not reduce generated Influence")
env.gStates.resourceCardWoundSnapshots.action.recount=true
eq(scanWounds(0,true),5,"Explicit Recount updates generated Influence")
print("Played card and linked Skill scan passes passed")
