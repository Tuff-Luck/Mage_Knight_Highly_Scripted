-- Sequential adventure-site encounter regression. Run from repo root with Lua 5.2.
package.path="src/?.lua;"..package.path
local function read(path)
    local f=assert(io.open(path,"r"))
    local s=f:read("*a")
    f:close()
    return s
end
local function isolate(source,first,last,env)
    local a=assert(source:find(first,1,true),first)
    local b=assert(source:find(last,a+#first,true),last)
    setmetatable(env,{__index=_G})
    assert(load(source:sub(a,b-1),"site regression","t",env))()
end
local function eq(actual,expected,label)
    assert(actual==expected,(label or "Mismatch")..": expected "..tostring(expected)..", got "..tostring(actual))
end
local combat=read("src/PlayingGame/Combat/Combat.lua")
local recognition=read("src/PlayingGame/PlayerBoard/CardRecognition.lua")
local objects,attributes,draws={},{},{}
local cleanupCalls,rewindStarts,rewindFinishes=0,0,0
local diagnosticMessages={}
local hero={seatPos=1,avatarLocation="ziggurat"}
local site={seat=1,turn=1,floor=1,phase="trap",claimed={},traps={},spent={},cleanedSkills={},history={}}
local env={
    print=function(message) diagnosticMessages[#diagnosticMessages+1]=message end,
    gStates={turnNumber=1,zigguratPyramidEncounter=site,monsterPerks={},monsterOffsetX=5,monsterOffsetZ=5},
    turnOrder={hero},
    getObjectFromGUID=function(guid) return objects[guid] end,
    playerCombatObjects=function()
        local list={}
        for _,obj in pairs(objects) do list[#list+1]=obj end
        return list
    end,
    UI={setAttribute=function(id,key,value) attributes[id..":"..key]=value end},
    joinLang=function(parts) local s="" for _,part in ipairs(parts) do s=s..tostring(part) end return s end,
    resourceCardsPlayerCanEdit=function() return true end,
    rewindTransactionCanStartFresh=function() return true end,
    rewindTransactionStart=function(fn,_label) rewindStarts=rewindStarts+1 fn() return true end,
    rewindTransactionFinish=function() rewindFinishes=rewindFinishes+1 end,
    safeWaitFrames=function(_,fn) fn() end,
    safeWaitCondition=function(_,fn,predicate) assert(predicate(),"deployment ready");fn() end,
    resourceCardsSourceChanged=function() end,
    monsterPiles={zigguratTrap="zTrap",pyramidTrap="pTrap",green="green",purple="purple",tan="tan",
        gray="gray",white="white",red="red",possessed="possessed"},
    skillStateReplacement={skill="skillAlt"},
}
-- The same isolated environment is deliberately reused across test phases.
-- Swap scenario-specific mocks through one setter rather than declaring
-- the same fields repeatedly (which LuaLS reports as duplicate definitions).
local function setMock(name,implementation)
    env[name]=implementation
end
local function trap(guid,down)
    local obj={guid=guid,is_face_down=down,resting=true,isSmoothMoving=function() return false end}
    objects[guid]=obj
    site.traps[guid]=true
    env.gStates.monsterPerks[guid]={attack={P={3}}}
    return obj
end
isolate(read("src/Shared.lua"),"playAreaCleanup={}","--Shared physical dice roller",env)
isolate(combat,"function zigguratPyramidState()","-- Public Fame/Reputation-integrated entry points.",env)
-- Encounter lookup must tolerate an uninitialized game and absent site.
local savedState=env.gStates
env.gStates=nil
eq(env.zigguratPyramidState(),nil,"No game state")
env.gStates=savedState
savedState.zigguratPyramidEncounter=nil
eq(env.zigguratPyramidState(),nil,"No active site")
savedState.zigguratPyramidEncounter=site
eq(env.zigguratPyramidState(),site,"Current hero's encounter")
local a,b,c=trap("a",false),trap("b",false),trap("c",false)
eq(env.zigguratPyramidTrapReady(),nil,"Multiple face-up traps are not resolved")
b.is_face_down=true c.is_face_down=true
eq(env.zigguratPyramidTrapReady(),"a","One selected trap")
a.is_face_down=true
eq(env.zigguratPyramidTrapReady(),nil,"No selected trap")
a.is_face_down=false
objects.c=nil
eq(env.zigguratPyramidTrapReady(),nil,"Missing rolled trap blocks commitment")
objects.c=c
env.zigguratPyramidRefresh()
eq(attributes["zigguratPyramidInteractClimb1:interactable"],"false","Ascend gated")
env.zigguratPyramidInteract({color="Red"},"-1","zigguratPyramidInteractClimb1")
eq(rewindStarts,0,"Unresolved direct callback cannot advance")
site.previewMana={die=true}
site.previewObjects={improvisation=true,rage=true}
env.zigguratPyramidCaptureCommit()
site.previewMana={}
site.previewObjects={}
env.zigguratPyramidTrapResolved("a")
eq(site.committedMana.die,true,"Committed mana survives subsequent scan")
eq(site.committedObjects.rage,true,"Tucked discard payment missing from zone is captured")
eq(site.committedObjects.improvisation,true,"Parent played card is captured")
eq(attributes["zigguratPyramidInteractClimb1:interactable"],"true","Resolved trap unlocks Ascend")
site.claimed["1"]=true
env.zigguratPyramidRefresh()
eq(attributes["zigguratPyramidInteractFight1:interactable"],"false","Claimed floor remains blocked")
eq(attributes["zigguratPyramidInteractFight1Image:color"],"Red","Claimed floor remains red")
site.spent.skillAlt=true
eq(env.zigguratPyramidSourceSpent("skill"),true,"Replacement skill GUID cannot be reused")
-- The transition coordinator must reset the board before each draw. The
-- cleanup's actual object disposal is covered below separately.
local realCleanup=env.zigguratPyramidCleanup
setMock("zigguratPyramidCleanup",function(s,onComplete)
    cleanupCalls=cleanupCalls+1
    eq(s.phase,"transition","Cleanup is guarded against re-entry")
    objects={}
    env.gStates.monsterOffsetX=0 env.gStates.monsterOffsetZ=0
    s.cleanupDiagnostics={{guid="successful",disposition="removed",reason="discard"}}
    onComplete(true)
end)
env.drawMonster=function(pile,player,id,faction)
    eq(player,hero,"Deployment remains on the current Hero mat")
    eq(env.gStates.monsterOffsetZ,0,"Every deployment uses the top row")
    draws[#draws+1]={pile=pile,id=id,faction=faction}
    local guid="draw"..#draws
    if pile=="zTrap" or pile=="pTrap" then trap(guid,false)
    else objects[guid]={guid=guid,resting=true,isSmoothMoving=function() return false end} end
    site.deployed[guid]=true
end
env.zigguratPyramidInteract({color="Red"},"-1","zigguratPyramidInteractClimb1")
eq(cleanupCalls,1,"First intermediate cleanup")
eq(site.floor,2,"Ascend to floor two")
eq(#draws,2,"Two floor-two traps")
eq(site.history["1"].trap,"a","Previous trap archived")
eq(site.history["1"].cleanup,nil,"Completed transfer diagnostics are not saved in floor history")
eq(site.cleanupDiagnostics,nil,"Settled cleanup releases temporary diagnostics")
eq(next(site.previewObjects),nil,"No previous-floor scan candidates leak into next encounter")
local selected=nil
for guid,obj in pairs(objects) do
    if selected==nil then selected=guid else obj.is_face_down=true end
end
-- A current preview enables direct continuation, but the transition
-- cannot start until the protected wound routine reports success.
local commitReady=false
local finishTrap
env.resourceCardsTrapCommitReady=function()
    return commitReady and env.zigguratPyramidTrapReady() or nil
end
setMock("resourceCardsRequestCombatWounds",function(_,onComplete)
    eq(cleanupCalls,1,"No cleanup before trap damage is committed")
    finishTrap=onComplete
end)
env.zigguratPyramidRefresh()
eq(attributes["zigguratPyramidInteractClimb2:interactable"],"false","Stale preview cannot advance")
commitReady=true
env.zigguratPyramidRefresh()
eq(attributes["zigguratPyramidInteractClimb2:interactable"],"true","Current trap preview enables Ascend")
env.zigguratPyramidInteract({color="Red"},"-1","zigguratPyramidInteractClimb2")
eq(site.floor,2,"Awaiting damage leaves floor unchanged")
eq(cleanupCalls,1,"Awaiting damage does not clean up")
assert(finishTrap,"Climb delegates to wound commitment")
env.rewindTransactionStart(function()
    env.zigguratPyramidTrapResolved(selected)
    finishTrap("Combat damage 1")
end,"Combat damage 1")
eq(site.floor,3,"Ascend to floor three")
eq(#draws,3,"Floor three deploys ONLY the final trap")
eq(draws[3].pile,"zTrap","No enemy deployed yet")
commitReady=false
env.zigguratPyramidRefresh()
eq(attributes["zigguratPyramidInteractFight3:interactable"],"false","Third Fight button waits for preview")
commitReady=true
env.zigguratPyramidRefresh()
eq(attributes["zigguratPyramidInteractFight3:interactable"],"true","Third Fight button enabled for current trap")
setMock("resourceCardsRequestCombatWounds",function(_,onComplete)
    eq(cleanupCalls,2,"Final trap damage precedes fight cleanup")
    env.rewindTransactionStart(function()
        env.zigguratPyramidTrapResolved("draw3")
        onComplete("Combat damage 1")
    end,"Combat damage 1")
end)
env.zigguratPyramidInteract({color="Red"},"-1","zigguratPyramidInteractFight3")
eq(site.phase,"fight","Final fight is a separate encounter")
eq(#draws,5,"Possessed pair deployed together")
eq(draws[4].pile,"possessed","Possessed modifier")
eq(draws[5].pile,"tan","Ziggurat floor three enemy")
eq(cleanupCalls,3,"Cleanup before all three transitions")
eq(rewindStarts,rewindFinishes,"Each transition closes its rewind transaction")
eq(env.gStates.playAreaCleanup,nil,"Encounter completion releases shared scope")
env.zigguratPyramidInteract({color="Red"},"-1","zigguratPyramidInteractFight3")
eq(#draws,5,"Duplicate Fight callback cannot deploy again")
-- Exercise real intermediate cleanup with the same physical object categories
-- used by the genuine end-turn routine, without a TTS runtime.
local removed,retained,cleaned,reset={},{},{},0
site.phase="transition" site.spent={} site.cleanedSkills={} site.traps={}
site.committedObjects={} site.committedMana={mana=true,die=true} site.previewMana={}
objects={}
env.gStates.mageSkills={turnSkill={1,1,1}}
env.gStates.turnForfeited=false
env.gStates.monsterOffsetX=10 env.gStates.monsterOffsetZ=5
local function object(guid,kind,notes)
    local obj={guid=guid,type=kind,getGMNotes=function() return notes or "" end,
        setRotation=function() end,isSmoothMoving=function() return false end}
    obj.destruct=function() removed[guid]=true objects[guid]=nil end
    objects[guid]=obj
    return obj
end
object("trap","Tile","Trap Reminder Token")
site.traps.trap=true env.gStates.monsterPerks.trap={attack={P={1}}}
object("ordinary","Card") object("deferred","Card") object("oldDiscard","Card")
object("improvisation","Card") object("rage","Card") object("unplayedHandCard","Card")
-- Simulate the real shallow zone omitting the tucked Rage, even though
-- the calculator had found it and consumed it as Improvisation's cost.
setMock("playerCombatObjects",function()
    local list={}
    for guid,obj in pairs(objects) do
        if guid~="rage" and guid~="unplayedHandCard" then list[#list+1]=obj end
    end
    return list
end)
site.phase="trap"
site.previewObjects={improvisation=true,rage=true}
env.zigguratPyramidCaptureCommit()
site.previewObjects={}
site.phase="transition"
object("turnSkill","Tile") object("coopSkill","Tile")
object("reward","Tile","Apocalypse Cult Reward")
object("mana","Figurine") object("die","Dice") object("unusedMana","Figurine")
local discard={guid="discard",getObjects=function() return {objects.oldDiscard} end}
env.deedDeckDiscardZones={[1]="discard"}
env.trashCan="trash"
env.combatRewardDiscardByNotes={["Apocalypse Cult Reward"]="rewardBag"}
local trash={putObject=function(obj) obj.destruct() end}
local oldLookup=env.getObjectFromGUID
env.getObjectFromGUID=function(guid)
    if guid=="discard" then return discard end
    if guid=="trash" or guid=="rewardBag" then return trash end
    return oldLookup(guid)
end
env.skillTokens={turnSkill={skillType="Turn"},coopSkill={skillType="Coop"}}
env.gameCards={}
env.resourceCardsMaximalEffectBeforeEndTurn=function() end
env.manaClaimRegisterForTurn=function() end
env.scriptObjectId=function() return "" end
env.isManaTokenFigurine=function(obj) return obj.type=="Figurine" end
env.cleanupPlayedSkillAtEndTurn=function(obj) cleaned[obj.guid]=true;objects[obj.guid]=nil end
setMock("cleanupPlayedCardAtEndTurn",function(obj,_,destination,intermediate)
    eq(intermediate,true,"Only intermediate card cleanup")
    if obj.guid=="deferred" then retained[obj.guid]=true return destination,"retained" end
    assert(obj.guid~="oldDiscard","Already discarded card is never put into itself")
    obj.destruct()
    return destination,"removed"
end)
env.resourceCardsResetZigguratEncounter=function() reset=reset+1 end
-- Simulate an asynchronous TTS transfer: each card disposal must have
-- its own frame window, rather than repeatedly merging into the same
-- newly created deck in a single engine frame.
local frame,previousTransfer=0,-3
local callbacks={}
setMock("safeWaitFrames",function(_,fn,count) callbacks[#callbacks+1]={fn=fn,count=count} end)
local originalDiscard=env.cleanupPlayedCardAtEndTurn
setMock("cleanupPlayedCardAtEndTurn",function(...)
    assert(frame-previousTransfer>=3,"Consecutive card transfers require at least three frames")
    previousTransfer=frame
    return originalDiscard(...)
end)
local completed=false
realCleanup(site,function(ok,problem) assert(ok,tostring(problem));completed=true end)
eq(completed,false,"Cleanup completion must wait for asynchronous transfers")
while #callbacks>0 do
    local nextCallback=table.remove(callbacks,1)
    frame=frame+nextCallback.count
    nextCallback.fn()
end
eq(completed,true,"Cleanup completes after the last transfer")
eq(removed.trap,true,"Trap removed")
eq(env.gStates.monsterPerks.trap,nil,"Trap perk cleared")
eq(removed.ordinary,true,"Normal card discarded")
eq(removed.improvisation,true,"Improvisation discarded")
eq(removed.rage,true,"Tucked Rage discarded despite missing zone membership")
local diagnostics={}
for _,entry in ipairs(site.cleanupDiagnostics) do diagnostics[entry.guid]=entry end
eq(diagnostics.rage.inZoneAtCleanup,false,"Diagnostics distinguish scan-only payment")
eq(diagnostics.rage.inCommittedScan,true,"Scan-only payment was committed")
eq(diagnostics.improvisation.inZoneAtCleanup,true,"Diagnostics identify in-zone parent")
eq(#diagnosticMessages,0,"Successful cleanup emits no per-card diagnostic messages")
eq(removed.unplayedHandCard,nil,"Unplayed hand card remains untouched")
eq(site.spent.rage,nil,"Discarded payment is not permanently marked spent")
eq(site.spent.ordinary,nil,"A legitimately recovered discarded card is not blocked")
eq(retained.deferred,true,"Deferred effect card retained")
eq(site.spent.deferred,true,"Deferred card cannot regenerate resources")
eq(cleaned.turnSkill,true,"Turn skill returned once")
eq(site.spent.turnSkill,true,"Turn skill remains spent")
eq(cleaned.coopSkill,nil,"Cooperative skill circulation deferred")
eq(site.spent.coopSkill,true,"Cooperative skill cannot regenerate resources")
eq(removed.reward,true,"Reward token discarded")
eq(removed.mana,true,"Used mana token removed")
eq(removed.die,nil,"Source die remains until actual turn ends")
eq(site.spent.die,true,"Source die cannot pay again")
eq(removed.unusedMana,nil,"Unused mana preserved")
eq(site.spent.unusedMana,nil,"Unused mana remains available")
eq(env.gStates.monsterOffsetX,0,"Cleanup resets horizontal offset")
eq(env.gStates.monsterOffsetZ,0,"Cleanup resets vertical offset")
eq(reset,1,"Calculator reset once")
eq(env.gStates.turnForfeited,false,"Cleanup does not change turn state")
-- Empty discard pile, then first loose card, then a Deck. Exercise the
-- real coordinator's fast transfers and its carried-forward destination.
objects={}
site.spent={} site.traps={} site.committedObjects={} site.committedMana={}
site.previewMana={} site.phase="transition"
local discardContents={}
discard.getObjects=function() return discardContents end
setMock("playerCombatObjects",function()
    local list={}
    for _,obj in pairs(objects) do if not obj.atDiscard then list[#list+1]=obj end end
    return list
end)
local transfers=0
for _,guid in ipairs({"improvisation","promise","determination"}) do
    local obj=object(guid,"Card")
    obj.resting=true
    obj.getPosition=function() return {0,1,0} end
    obj.putObject=function(other)
        local deck={guid="discardDeck",type="Deck",resting=true,isSmoothMoving=function() return false end}
        local entries={{guid=obj.guid},{guid=other.guid}}
        deck.getObjects=function() return entries end
        deck.putObject=function(nextCard)
            entries[#entries+1]={guid=nextCard.guid}
            objects[nextCard.guid]=nil
            discardContents={deck}
            return deck
        end
        objects[obj.guid]=nil objects[other.guid]=nil
        discardContents={deck}
        return deck
    end
end
setMock("cleanupPlayedCardAtEndTurn",function(obj,_,pile,intermediate)
    eq(intermediate,true,"Site discard path")
    transfers=transfers+1
    obj.atDiscard=true
    if transfers==1 then
        eq(pile,nil,"Empty discard before first card")
        discardContents={obj}
        return obj,"removed","discard"
    end
    assert(pile~=nil,"Carried-forward discard destination before next card")
    return pile.putObject(obj),"removed","discard"
end)
completed=false
setMock("safeWaitCondition",function() error("Fast cleanup must not wait for each card to settle") end)
realCleanup(site,function(ok,problem) assert(ok,tostring(problem));completed=true end)
while #callbacks>0 do local cb=table.remove(callbacks,1) cb.fn() end
eq(completed,true,"Three-card empty-pile cleanup finishes")
eq(transfers,3,"Every card transferred")
eq(#discardContents,1,"All discards form one pile")
eq(#discardContents[1].getObjects(),3,"Three GUIDs verified in discard deck")
-- Ensure the new zero-wound branch is executable without actually drawing
-- any cards, and the ordinary zero-wound case is still a no-op.
local woundEnv={
    gStates={turnNumber=1,combatWoundApplication={seat=1,phaseLock={}}},
    turnOrder={{seatPos=1}},combatConfig={},
    resourceCardsPanelOpen=function() return true end,
    resourceCardsPlayerCanEdit=function() return true end,
    resourceCardsSourceChanged=function() end,
    zigguratPyramidTrapReady=function() return "selected" end,
}
woundEnv.combatConfig.woundLedger=function() return woundEnv.gStates.combatWoundApplication end
woundEnv.combatConfig.woundPending=function() return {},0,0,false,{handDiscard=false,destroyCount=0,stagedDiscardCount=0,unitCommitPending=false} end
isolate(recognition,"function resourceCardsApplyCombatWounds(player,onComplete,transaction)","function combatWoundsEndTurnReminder(color)",woundEnv)
local completions=0
eq(woundEnv.resourceCardsApplyCombatWounds({color="Red"},function(ok) eq(ok,true);completions=completions+1 end),true,"Zero-wound trap commits")
eq(completions,1,"Zero-wound trap completes once")
woundEnv.zigguratPyramidTrapReady=function() return nil end
eq(woundEnv.resourceCardsApplyCombatWounds({color="Red"}),false,"Ordinary zero-wound commit remains a no-op")
assert(combat:find('drawID:sub(1,23)~="zigguratPyramidInteract"',1,true),"Interface-specific camera suppression")
assert(recognition:find('storage.clearSeat(gStates,seat)',1,true),"Encounter damage ledger reset")
-- Test the actual scan-to-commit handoff, not merely a hand-built GUID list.
local start=assert(recognition:find("    do\n        local site=zigguratPyramidState",assert(recognition:find("local function renderSeat",1,true)),true))
local finish=assert(recognition:find('    if scanStage~=nil then scanStage=trackerPrivate.profileCheckpoint("scan.payments"',start,true))
local snapshot={phase="trap"}
local scanEnv=setmetatable({
    zigguratPyramidState=function() return snapshot end,
    placements={improvisation="play",rage="play",inventory="crystal"},
    discarded={rage="improvisation"},
    usedMana={redDie="improvisation"},
},{__index=_G})
assert(load(recognition:sub(start,finish-1),"site scan snapshot","t",scanEnv))()
eq(snapshot.previewObjects.rage,true,"Actual scan exports tilted payment")
eq(snapshot.previewObjects.improvisation,true,"Actual scan exports played parent")
eq(snapshot.previewObjects.inventory,nil,"Unplayed inventory excluded")
eq(snapshot.previewMana.redDie,true,"Spent die remains recorded")
-- A settlement timeout must retain and emit the evidence, without archiving
-- the diagnostic payload on every successful floor.
site.phase="resolved" site.floor=1 site.selected="timeoutTrap"
site.committedObjects={} site.traps={} site.claimed={} site.cleanupFailed=nil
objects={}
local notices={}
env.safeBroadcastToColor=function(message,color,tint) notices[#notices+1]=message end
setMock("safeWaitFrames",function(scope,fn,frames) fn() end)
setMock("safeWaitCondition",function(scope,fn,predicate,timeout,onTimeout)
    assert(not predicate(),"Mock discard settlement should remain incomplete")
    onTimeout()
end)
env.playAreaCleanup.settled=function(seat,pending,expected) return false end
setMock("zigguratPyramidCleanup",function(s,onComplete)
    s.cleanupDiagnostics={{guid="stuckCard",name="Rage",disposition="removed",reason="discard",
        inZoneAtCommit=true,inZoneAtCleanup=true,inCommittedScan=true}}
    s.cleanupExpectedDiscards={stuckCard=true}
    onComplete(true)
end)
env.zigguratPyramidInteract({color="Red"},"-1","zigguratPyramidInteractClimb1")
eq(site.cleanupFailed,true,"Timeout remains a recoverable failure")
eq(#notices,1,"Timeout still warns the player")
eq(site.cleanupDiagnostics[1].guid,"stuckCard","Failed transition retains evidence")
eq(#diagnosticMessages,2,"Timeout emits card details and expected discard GUID")
assert(diagnosticMessages[1]:find("stuckCard Rage removed (discard)",1,true))
assert(diagnosticMessages[2]:find("expected discard GUID stuckCard",1,true))
print("Ziggurat/Pyramid sequential encounter regressions passed")
