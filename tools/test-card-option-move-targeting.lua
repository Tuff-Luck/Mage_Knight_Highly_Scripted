package.path="src/?.lua;"..package.path
-- Selecting ordinary Movement must clear any previous Attack/Block target.
-- Combat Move has a distinct, deliberately chosen role and may auto-target
-- a nearest eligible Cumbersome enemy on the next scan.
-- Run from the repository root: lua5.2 tools/test-card-option-move-targeting.lua
local function read(path)
    local f=assert(io.open(path,"r"))
    local source=f:read("*a")
    f:close()
    return source
end
local function slice(source,first,last)
    local a=assert(source:find(first,1,true),"Missing "..first)
    local b=assert(source:find(last,a+#first,true),"Missing "..last)
    return source:sub(a,b-1)
end

local reader=read("src/PlayingGame/PlayerBoard/CardRecognition.lua")
local allocation=read("src/PlayingGame/PlayerBoard/ResourceTracker/Combat/SourceTargetAllocation.lua")
local arrows=read("src/PlayingGame/Combat/AttackAssignments.lua")
local data=read("src/Data.lua")
assert(data:find('resourceKey="pureMagic"',1,true),"Pure Magic mapping missing")
assert(data:find('resourceKey="oneWithTheLand"',1,true),"One with the Land mapping missing")
assert(allocation:find("local autoCombatMove=moveOnly and source.move>0 and combatCumbersomeActive",1,true),
    "Combat Move alone must qualify for the new nearest-Cumbersome default")
assert(allocation:find("if targetIndex==nil and (autoRole",1,true)
    and allocation:find("(not moveOnly and not influenceOnly and not (roleOnly and source.autoPsychic))",1,true),
    "Movement-role Move must not be auto-targeted by the Combat Calculator")
assert(reader:find('if moveAmount>0 and resourceCardsMoveRole(guid,true)=="combat" then',1,true),
    "Movement-role Move must never enter the calculator's auto-target source list")

local forgetCode=slice(reader,
    "local function combatForgetPhysicalSourceTargets(unitGUID,exactSource)",
    "function resourceCardsCombatAssignmentClick(")
local choiceCode=slice(reader,
    "function resourceCardsChoiceClicked(player,value,id)",
    "-- Regeneration gives Heal and an independent Ready")
local clearCode=slice(arrows,
    "function attackAssignmentsClearForObject(objectOrGUID,exactSource)",
    "function attackAssignmentsObjectMoved(")

local chosen={}
local expanded={}
local shown={}
local registered={}
local pending={}
local targetState={targets={},explicit={},selected=nil}
local state={turnNumber=1,attackAssignments={},resourceCardMoveRoles={}}
local scans={[1]={cards={}}}
local cards={}
local redraws=0
local rescanCount=0
local recordsCleared=0
local rules={
    pureMagic={
        poweredChoices={{key="move",move=7},{key="influence",influence=7},
            {key="block",block=7},{key="attack",attack=7}}},
    oneWithTheLand={
        normalChoices={{move=2},{healing=1},{block=2}}}
}
local zone={getObjects=function()
    local result={}
    for _,card in pairs(cards) do result[#result+1]=card end
    return result
end}
local function categoryOf(choice)
    if type(choice.key)=="string" then return choice.key end
    for key in pairs(choice) do return key end
end
local function choiceFor(guid,options)
    for _,choice in ipairs(options or {}) do
        if categoryOf(choice)==chosen[guid].effect then
            return choice,chosen[guid].effect
        end
    end
    local first=options[1]
    return first,categoryOf(first)
end
local env={
    selectedResourceByGUID=chosen,choiceExpandedByGUID=expanded,
    choiceButtonShown=shown,combatAssignmentState=targetState,
    assignmentRegistry=registered,targetingByPlayer=pending,
    gameCards={},cardResourceDefinitions=rules,
    skillResourceDefinitions={},skillTokens={},
    resourceCardScanBySeat=scans,gStates=state,
    turnOrder={{seatPos=1}},playerPlayAreas={[1]="zone"},
    combatConfig={sourceFields={{key="attack"},{key="block"},
        {key="ranged"},{key="siege"}}},
    resourceCardsPanelOpen=function() return true end,
    resourceCardsMoveRole=function(guid)
        return state.resourceCardMoveRoles and state.resourceCardMoveRoles[guid]
            or "combat"
    end,
    resourceCardsDetailsOpen=function() return true end,
    resourceCardsPlayerCanEdit=function() return true end,
    getObjectFromGUID=function(guid)
        if guid=="zone" then return zone end
        return cards[guid]
    end,
    cardPosture=function() return "upright" end,
    factionRewardForObject=function() return nil end,
    cardCanPlaySideways=function() return false end,
    choiceAvailable=function(options,key)
        for _,option in ipairs(options or {}) do
            if categoryOf(option)==key then return true end
        end
        return false
    end,
    currentChoice=function(guid,_,options) return choiceFor(guid,options) end,
    choiceCategory=categoryOf,
    showChoiceButtons=function() redraws=redraws+1 end,
    queueSeat=function() rescanCount=rescanCount+1 end,
    syncTargetButtons=function() end,
    refreshRenderedLines=function() end,
    reconcileRemainingSourceTarget=function() end,
    resourceCardsSourceChanged=function() rescanCount=rescanCount+1 end,
    persistAssignments=function()
        recordsCleared=recordsCleared+1
        state.attackAssignments={}
        for _,entry in pairs(registered) do
            state.attackAssignments[#state.attackAssignments+1]=entry
        end
    end,
    assignmentKeyMatches=function(entry,wanted)
        return entry==wanted or type(entry)=="string"
            and entry:sub(1,#wanted+1)==wanted.."#"
    end
}
setmetatable(env,{__index=_G})
env.trackerPrivate={combatInteraction=assert(loadfile("src/PlayingGame/PlayerBoard/ResourceTracker/Combat/CombatInteraction.lua","t",env))(),
    cardInteraction=assert(loadfile("src/PlayingGame/PlayerBoard/ResourceTracker/Cards/CardCallbacks.lua","t",env))()}
assert(load(clearCode,"Target clearing","t",env))()
local click=assert(load(forgetCode.."\n"..choiceCode.."\nreturn resourceCardsChoiceClicked",
    "Card choice change","t",env))()

local enemyGUID="994ee9"
local function prepare(guid,resourceKey,options,powered,previous)
    cards[guid]={guid=guid,getGMNotes=function() return "" end}
    env.gameCards[guid]={resourceKey=resourceKey,cardType="Advanced Action"}
    scans[1].cards[guid]={powered=powered,choices=options,
        resources=previous=="attack" and {attack=7} or {block=2}}
    chosen[guid]={effect=previous}
    expanded[guid]="base"
    targetState.targets[guid]=enemyGUID
    targetState.explicit[guid]=false
    registered[guid]={sourceGUID=guid,targetGUID=enemyGUID,resource=previous}
    env.persistAssignments()
end
local function clickMove(guid)
    click({color="Blue"},"-1","ResourceCardChoice_"..guid.."_move")
end

-- Gold-powered Pure Magic: Attack -> Move clears the auto Attack arrow/lock.
local pure="878d89"
prepare(pure,"pureMagic",rules.pureMagic.poweredChoices,true,"attack")
expanded[pure]=nil
clickMove(pure)
assert(registered[pure]~=nil and targetState.targets[pure]==enemyGUID,
    "Opening an option row must never remove an assignment")
assert(chosen[pure].effect=="attack","Opening the option row is not selection")
clickMove(pure)
assert(chosen[pure].effect=="move","Pure Magic Move selection not stored")
assert(registered[pure]==nil and targetState.targets[pure]==nil
    and targetState.explicit[pure]==nil,
    "Pure Magic Attack arrow and calculator lock must disappear on selecting Move")
assert(#state.attackAssignments==0,
    "Removed Pure Magic target must also disappear from saved assignments")

-- The same gold-powered Pure Magic must drop its old Block target too.
prepare(pure,"pureMagic",rules.pureMagic.poweredChoices,true,"block")
clickMove(pure)
assert(registered[pure]==nil and targetState.targets[pure]==nil
    and targetState.explicit[pure]==nil,
    "Pure Magic Block arrow and calculator lock must disappear on selecting Move")

-- Another card with a Move alternative must obey the same rule; dependent
-- split keys must be cleared without deleting other cards' assignments.
local other="c137e0"
prepare(other,"oneWithTheLand",rules.oneWithTheLand.normalChoices,false,"block")
registered["split"]={sourceGUID=other.."#block",targetGUID=enemyGUID,resource="block"}
registered["unrelated"]={sourceGUID="abc123",targetGUID=enemyGUID,resource="attack"}
targetState.targets[other.."#block"]=enemyGUID
targetState.explicit[other.."#block"]=true
clickMove(other)
assert(chosen[other].effect=="move","One with the Land Move selection not stored")
assert(registered[other]==nil and registered.split==nil
    and targetState.targets[other]==nil and targetState.targets[other.."#block"]==nil,
    "Other Move cards must clear both ordinary and split target locks")
assert(registered.unrelated~=nil,"Other cards' targets must be preserved")

-- Re-selecting Move after the player has deliberately targeted Cumbersome
-- must NOT silently remove that manual target.
registered.manual={sourceGUID=other,targetGUID=enemyGUID,resource="move"}
targetState.targets[other]=enemyGUID
targetState.explicit[other]=true
expanded[other]="base"
clickMove(other)
assert(registered.manual~=nil and targetState.targets[other]==enemyGUID
    and targetState.explicit[other]==true,
    "Selecting an already-active Move choice must preserve manual targeting")
assert(rescanCount>0 and redraws>0 and recordsCleared>0,
    "Changing Move choices should update the card and calculator")
-- Agility uses the same physical card for three independent target sources.
local agility="878d92"
rules.agility={combatConversion="agility",normal={move=2}}
prepare(agility,"agility",{{move=2}},false,"move")
scans[1].cards[agility].resources={move=2}
scans[1].cards[agility].combatConversion="agility"
state.resourceCardMoveRoles[agility]="combat"
env.combatConfig.moveRoleAvailable=function() return true end
local melee,ranged=agility.."#convertAttack",agility.."#convertRanged"
registered.melee={sourceGUID=melee,targetGUID=enemyGUID,resource="attack@convertAttack"}
registered.ranged={sourceGUID=ranged,targetGUID=enemyGUID,resource="ranged@convertRanged"}
targetState.targets[melee]=enemyGUID targetState.explicit[melee]=true
targetState.targets[ranged]=enemyGUID targetState.explicit[ranged]=true
pending.Blue={sourceGUID=melee,resource="attack@convertAttack"}
-- The real allocation callback clears only ordinary Move, not either permission.
local allocator=dofile("src/PlayingGame/PlayerBoard/ResourceTracker/Combat/SourceTargetAllocation.lua")(
    function() return {} end,function(key) return env.attackAssignmentsClearForObject(key,true) end)
assert(allocator.clearUnavailableMoveTarget({key=agility,move=2},targetState))
assert(registered[agility]==nil and targetState.targets[agility]==nil)
assert(registered.melee~=nil and registered.ranged~=nil and pending.Blue~=nil,
    "Default Combat Move cleanup must not cancel Agility targeting")
assert(targetState.targets[melee]==enemyGUID and targetState.targets[ranged]==enemyGUID)
registered[agility]={sourceGUID=agility,targetGUID=enemyGUID,resource="move"}
targetState.targets[agility]=enemyGUID targetState.explicit[agility]=true
clickMove(agility)
assert(state.resourceCardMoveRoles[agility]=="movement" and registered[agility]==nil)
assert(registered.melee~=nil and registered.ranged~=nil and targetState.targets[melee]==enemyGUID
    and targetState.targets[ranged]==enemyGUID and pending.Blue~=nil,"Move role switch preserves conversion permissions")
expanded[agility]="base"
click({color="Blue"},"-1","ResourceCardChoice_"..agility.."_combatMovemove")
assert(state.resourceCardMoveRoles[agility]=="combat" and registered.melee~=nil and registered.ranged~=nil)
env.attackAssignmentsClearForObject(agility)
assert(registered.melee==nil and registered.ranged==nil and pending.Blue==nil,
    "Physical card removal still clears every associated permission")

-- A queued/stale target button cannot clear a Block source that has
-- already been committed by the Damage phase.
local lockedArrow={id="lock",sourceGUID="cafe01",targetGUID=enemyGUID}
local lockedRegistry={lock=lockedArrow}
local mutations=0
local lockedEnv={
    assignmentRegistry=lockedRegistry,
    Player={Red={}},
    safeCallback=function(_,fn) return fn() end,
    resourceCardsPlayerCanEdit=function() return true end,
    resourceCardsPanelOpen=function() return true end,
    getObjectFromGUID=function() return {guid="cafe01"} end,
    combatCommittedSource=function(key) return key=="cafe01" end,
    persistAssignments=function() mutations=mutations+1 end,
    resourceCardsCombatForgetSource=function() mutations=mutations+1 end,
    attackAssignmentsBegin=function() mutations=mutations+1 end,
    resourceCardsSourceChanged=function() mutations=mutations+1 end
}
setmetatable(lockedEnv,{__index=_G})
local lockedClick=assert(load(slice(arrows,
    "function attackAssignmentSourceClicked(player,value,id)",
    "-- The Ambush button is reusable")..
    "\nreturn attackAssignmentSourceClicked","Committed targeting guard","t",lockedEnv))()
lockedClick({color="Red"},"-1","AttackAssignmentSource_cafe01_0_block")
assert(lockedRegistry.lock==lockedArrow and mutations==0,
    "A locked combat source must not lose its arrow or calculator assignment")


-- Real physical targeting callbacks: Attack -> Ranged -> Attack on one
-- enemy must replace the other permission without discarding other enemies.
do
    local registry,waiting,locks,committed={},{},{},{}
    local a,b,c="enemyA","enemyB","enemyC"
    local objects={}
    for _,guid in ipairs({agility,a,b,c}) do
        objects[guid]={guid=guid,isDestroyed=function() return false end}
    end
    local current={attackAssignments={}}
    local scans=0
    local ctx=setmetatable({
        assignmentRegistry=registry,targetingByPlayer=waiting,blockLinkPending={},
        assignmentCounter=0,gStates=current,Player={Blue={}},
        safeCallback=function(_,fn) return fn() end,
        resourceCardsPlayerCanEdit=function() return true end,
        resourceCardsPanelOpen=function() return true end,
        getObjectFromGUID=function(guid) return objects[guid] end,
        resourceCardsCombatTargetObjects=function() return {[a]=objects[a],[b]=objects[b],[c]=objects[c]} end,
        resourceCardsCombatTargetAcceptsSource=function(_,guid) return guid~=c end,
        combatCommittedSource=function(key) return committed[key]==true end,
        resourceCardsCombatAdditionalTargetLimit=function() return math.huge,"auto" end,
        resourceCardsCombatPrimaryTarget=function(key) return locks[key] end,
        resourceCardsCombatForgetSource=function(key,target) locks[key]=target end,
        resourceCardsCombatAssignSource=function(key,target) locks[key]=target scans=scans+1 end,
        resourceCardsSourceChanged=function() scans=scans+1 end,
        assignmentBaseGUID=function(key) return key:match("^[^#]+") end,
        attackAssignmentsKindFor=function() return "armour" end,
        safeBroadcastToColor=function() end,broadcastToColor=function() end,
        syncTargetButtons=function() end,refreshRenderedLines=function() end,
        scheduleRefresh=function() end
    },{__index=_G})
    local callbacks=slice(arrows,"local function persistAssignments()","-- Explicitly link Spirit Guides")
    local counts=slice(arrows,"function attackAssignmentsTargetGUIDs(sourceGUID)","function attackAssignmentsRemove(id)")
    assert(load(callbacks.."\n"..counts,"Agility target switching","t",ctx))()
    local function target(mode,enemy,additional)
        local key=mode=="Attack" and melee or ranged
        ctx.attackAssignmentSourceClicked({color="Blue"},additional and "-2" or "-1",
            "AttackAssignmentSource_"..agility.."_0_"..mode:lower().."@convert"..mode)
        assert(waiting.Blue~=nil and waiting.Blue.sourceGUID==key,"Agility targeting starts")
        ctx.attackAssignmentTargetClicked(objects[enemy],"Blue")
    end
    local function has(key,enemy)
        return ctx.attackAssignmentsTargetGUIDs(key)[enemy]==true
    end
    target("Attack",a)
    assert(has(melee,a) and locks[melee]==a)
    target("Ranged",a)
    assert(has(ranged,a) and not has(melee,a) and locks[melee]==nil)
    target("Attack",a)
    assert(has(melee,a) and not has(ranged,a) and locks[ranged]==nil,
        "Attack must take back the same enemy from Ranged")
    target("Ranged",b)
    target("Ranged",a,true)
    assert(has(ranged,a) and has(ranged,b) and not has(melee,a) and locks[ranged]==b,
        "Right-click switches only the selected enemy")
    target("Attack",a,true)
    assert(has(melee,a) and not has(ranged,a) and has(ranged,b) and locks[ranged]==b)
    target("Attack",a,true)
    assert(not has(melee,a) and locks[melee]==nil and has(ranged,b),"Right-click removes own permission")
    -- Opposite primary moves to its surviving secondary rather than a stale lock.
    target("Ranged",a)
    target("Ranged",b,true)
    target("Attack",a)
    assert(has(ranged,b) and not has(ranged,a) and locks[ranged]==b)
    -- An illegal target must not clear an opposing permission.
    target("Attack",b,true)
    target("Ranged",c,true)
    assert(has(melee,b) and not has(ranged,c))
    waiting.Blue=nil
    -- Committed early-phase history cannot be removed by a later Attack.
    target("Ranged",b)
    committed[ranged]=true
    target("Attack",b)
    assert(has(melee,b) and has(ranged,b),"Committed Ranged history must survive")
    assert(scans>0 and #current.attackAssignments>0,"Switches persist and rescan")
end

print("Generic Move-option and Agility targeting regression passed")
