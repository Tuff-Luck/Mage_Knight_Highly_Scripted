-- Mana Source-private helpers. Predeclared so forward references keep resolving locally.
local manaSourceDieGUID, mirrorSourceBusy, manaSourceZoneHasDie, scheduleReturnedSourceMirror, scheduleMirrorSourceUpdate
local mirrorSourceState, mirrorSourcePlayers, mirrorSourceTarget, mirrorSourceSyncExisting, mirrorSourceFaceSync

-- Mirrored Mana Source runtime.

--Keep every scripted mana crystal/token draw at the same display angle as a manual bag draw.
--Preserve any intentional X/Z rotation supplied by the caller, but normalize Y to 30 degrees.
function takeManaCrystal(bag,params)
	if bag==nil then return nil end
	params=params or {}
	local rotation=params.rotation or {0,0,0}
	params.rotation={rotation[1] or rotation.x or 0,30,rotation[3] or rotation.z or 0}
	return bag.takeObject(params)
end

-- Mana Source runtime state. These tables are owned entirely by this module.
local exitWaitID={}
local mirrorSpawnEnterIgnore={}
local mirrorDestroyIgnore={}
local mirrorSourceClaim={}
local mirrorFaceWaitID={}
local mirrorSourceRefreshWait=nil
local mirrorManualRandomize={}
local mirrorRepositionIgnore={}
local spentSourceDice={}
local scriptedSourceReturns={}
local sourcePickupSeats={}
local mirrorOwnerSeats={}
local coopMana=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.CoopManaCommitment")

-- A Source die spent this turn disallows Tovak's Who Needs Magic? +3.
-- Keep this on the player's saved turn state even if the die is returned.
-- Cache the acting seat before a die leaves its source; the delayed
-- collision/zone callbacks may run after the player has released it.
function manaSourceTrackPickup(color,obj)
    if not gStates or not obj or obj.type~="Dice" or not obj.guid then return end
    local guid=obj.guid
    if not manaSourceDieGUID(guid) and not (gStates.manaMirror or {})[guid] then return end
    sourcePickupSeats[guid]=nil
    for index,hero in ipairs(turnOrder or {}) do
        if hero.seatPos and hero.seatPos>=1 and hero.seatPos<=4
            and positionToColor(index)==color then
            sourcePickupSeats[guid]=hero.seatPos
            return
        end
    end
end
function manaSourceMarkDieUsedForCurrentTurn(dieGUID,sourceGUID)
    if gStates==nil or gStates.firstStarted~=true or dieGUID==nil then return end
    if scriptedSourceReturns[dieGUID] or coopMana.heldForReturn(gStates,dieGUID) then return end
    local mapped=(gStates.manaMirror or {})[dieGUID]
    -- Destruction of the real die by a successful mirror claim can emit a
    -- real-Source zone exit. That is not a second player's consumption.
    if not mapped then
        for physical,record in pairs(gStates.sourceDiceSpentByGUID or {}) do
            if physical~=dieGUID and record.source==dieGUID then return end
        end
    end
    if not manaSourceDieGUID(dieGUID) and not mapped then return end
    local active=turnOrder~=nil and turnOrder[gStates.turnNumber] or nil
    local seat=sourcePickupSeats[dieGUID] or mirrorOwnerSeats[dieGUID] or (active and active.seatPos)
    sourcePickupSeats[dieGUID]=nil
    if coopMana.recordSourceUse(gStates,turnOrder,seat,dieGUID,sourceGUID or mapped or dieGUID)
        and resourceCardsSourceChanged~=nil then resourceCardsSourceChanged() end
end

--Temporarily raise the Source fences while mana dice are being randomized so rolling dice stay contained.
local sourceRandomizeFences={{"7e09c6",7.40},{"0a7c95",3.60},{"ec49dd",7.40},{"c17ca2",3.60}}
local sourceRandomizePause=nil
function pulseSourceRandomizeFences()
	for _,fenceDetails in ipairs(sourceRandomizeFences) do
		local fence=getObjectFromGUID(fenceDetails[1])
		if fence~=nil then fence.setScale({0.10,20.00,fenceDetails[2]}) end
	end
	if sourceRandomizePause~=nil then Wait.stop(sourceRandomizePause) end
	sourceRandomizePause=safeWaitTime("ManaSource",function()
		sourceRandomizePause=nil
		for _,fenceDetails in ipairs(sourceRandomizeFences) do
			local fence=getObjectFromGUID(fenceDetails[1])
			if fence~=nil then fence.setScale({0.10,0.10,fenceDetails[2]}) end
		end
	end,3)
end
manaSourceDieGUID=function(guid)
	if guid==nil or gStates.manaSource==nil then return false end
	for _, die in pairs(gStates.manaSource) do if die.manaDie==guid then return true end end
	return false
end
mirrorSourceBusy=function()
	for _, waitfunction in pairs(exitWaitID) do if waitfunction~=nil then return true end end
	for _, claim in pairs(mirrorSourceClaim) do if claim~=nil then return true end end
	for _, sourceGUID in pairs(mirrorManualRandomize) do if sourceGUID~=nil then return true end end
	return false
end
manaSourceZoneHasDie=function(guid)
	local zone=getObjectFromGUID(GUID.zone.mana)
	if zone==nil or guid==nil then return false end
	for _, obj in pairs(zone.getObjects()) do if obj.guid==guid then return true end end
	return false
end
-- Protect settled real-Source dice before a replacement is extracted from the bag.
-- Concurrent arrivals share the locks; never unlock a die that was already locked.
local sourceArrivalLocks={}
local sourceArrivalsPending=0
local sourceArrivalDice={}
local function beginSourceArrival(excludedGUID)
	local zone=getObjectFromGUID(GUID.zone.mana)
	for _,die in ipairs(zone~=nil and zone.getObjects() or {}) do
		if die.guid~=excludedGUID and die.type=="Dice" and die.resting==true and die.spawning~=true
			and sourceArrivalDice[die.guid]~=true and (die.held_by_color==nil or die.held_by_color=="") and die.getLock()==false then
			die.setLock(true)
			sourceArrivalLocks[die.guid]=true
		end
	end
	sourceArrivalsPending=sourceArrivalsPending+1
	local released=false
	return function()
		if released then return end
		released=true
		sourceArrivalsPending=sourceArrivalsPending-1
		if sourceArrivalsPending>0 then return end
		for guid in pairs(sourceArrivalLocks) do
			local die=getObjectFromGUID(guid)
			if die~=nil then die.setLock(false) end
		end
		sourceArrivalLocks={}
	end
end

local function watchSourceArrival(die,release,onFinish)
	if die==nil or die.guid==nil then release() return end
	local guid=die.guid
	sourceArrivalDice[guid]=true
	local function finish()
		sourceArrivalDice[guid]=nil
		release()
		if onFinish then onFinish() end
	end
	-- Extraction/relocation can report resting before physics starts.
	safeWaitFrames("ManaSource",function()
		safeWaitCondition("ManaSource",finish,function()
			local current=getObjectFromGUID(guid)
			return current==nil or (current.spawning~=true and current.resting==true)
		end,10,finish)
	end,2)
end

local function spawnReturnedSourceDie(spareDice,params)
	local release=beginSourceArrival()
	local ok,die=pcall(function() return spareDice.takeObject(params) end)
	if not ok then release() error(die,0) end
	watchSourceArrival(die,release)
	return die
end

-- End-turn cleanup returns the original die rather than spawning a replacement.
-- Use the same protection before teleporting it and starting the roll.
-- During the new-round reset every Source die will intentionally be rerolled.
-- Safe to call on reload: only observe, never move or randomize a die.
function manaSourceCoopReturnsSettled()
    return coopMana.sourceArrivalsReady(gStates,function(guid)
        if scriptedSourceReturns[guid] then return false end
        local die=getObjectFromGUID(guid)
        return die~=nil and die.type=="Dice" and die.spawning~=true
            and die.resting==true and (die.held_by_color==nil or die.held_by_color=="")
            and (die.isSmoothMoving==nil or not die.isSmoothMoving())
            and manaSourceZoneHasDie(guid)
    end)
end

function manaSourceReturnDie(die,position,protect)
	if die==nil then return end
	local guid=die.guid
	local release=protect~=false and beginSourceArrival(guid) or nil
	-- Set before teleport/randomize: collision callbacks can fire immediately.
	if release then
		scriptedSourceReturns[guid]=true
		if exitWaitID[guid]~=nil then Wait.stop(exitWaitID[guid]) exitWaitID[guid]=nil end
	end
	local ok,err=pcall(function()
		die.setPosition(position)
		die.randomize()
	end)
	if not ok then
		if release~=nil then scriptedSourceReturns[guid]=nil release() end
		error(err,0)
	end
	if release~=nil then
		watchSourceArrival(die,release,function()
			scriptedSourceReturns[guid]=nil
			manaSourceCoopReturnsSettled()
			scheduleMirrorSourceUpdate("scripted Source return",0.05)
		end)
	end
end

scheduleReturnedSourceMirror=function(sourceDie)
	if sourceDie==nil or sourceDie.guid==nil then return end
	local sourceGUID=sourceDie.guid
	--Do not make mirror restoration depend solely on the generic zone-enter callback. As soon as this exact
	--returned die is physically inside the real Source, rebuild the missing copies; correct its face again after settling.
	--Both waits are bounded so a displaced/non-resting die cannot leave a permanent per-frame condition running.
	local function settleTimeout()
		if getObjectFromGUID(sourceGUID)~=nil then mirrorSourceUpdate("returned die settle timeout") end
	end
	local function enteredSource()
		local die=getObjectFromGUID(sourceGUID)
		if die==nil then return end
		mirrorSourceUpdate("returned die entered real Source")
		safeWaitCondition("ManaSource",function()
			if getObjectFromGUID(sourceGUID)~=nil then mirrorSourceUpdate("returned die settled in real Source") end
		end,function()
			local current=getObjectFromGUID(sourceGUID)
			return current==nil or current.resting
		end,10,settleTimeout)
	end
	safeWaitCondition("ManaSource",enteredSource,function()
		return getObjectFromGUID(sourceGUID)==nil or manaSourceZoneHasDie(sourceGUID)==true
	end,10,function()
		--A timeout means the physical die never reached the real Source. Refresh from the actual zone contents and stop polling.
		mirrorSourceUpdate("returned die source-entry timeout")
	end)
end
scheduleMirrorSourceUpdate=function(from, delay)
	if mirrorSourceRefreshWait~=nil then Wait.stop(mirrorSourceRefreshWait) end
	mirrorSourceRefreshWait=safeWaitTime("ManaSource",function()
		mirrorSourceRefreshWait=nil
		if mirrorSourceBusy()==true then
			mirrorSourceRefreshWait=safeWaitCondition("ManaSource",function()
				mirrorSourceRefreshWait=nil
				mirrorSourceUpdate(from)
			end, function() return mirrorSourceBusy()==false end)
		else
			mirrorSourceUpdate(from)
		end
	end, delay or 0.1)
end
mirrorSourceState=function(sourceZone)
	local colorConvert={["Blue Mana"]=1, ["White Mana"]=2, ["Green Mana"]=3, ["Red Mana"]=4, ["Gold Mana"]=5, ["Black Mana"]=6}
	if gStates.dayRound==false then colorConvert["Gold Mana"]=6 colorConvert["Black Mana"]=5 end
	local colorRotate={{0,0,0},{0,0,270},{0,0,90},{0,0,180},{90,0,0},{270,0,0}}
	if gStates.dayRound==false then colorRotate[5]={270,0,0} colorRotate[6]={90,0,0} end
	local sourceDice={}
	local separate=0
	sourceZone=sourceZone or getObjectFromGUID(GUID.zone.mana)
	if sourceZone==nil then return sourceDice,colorRotate,separate end
	for _,manaDie in ipairs(sourceZone.getObjects()) do
		local color=manaDie.type=="Dice" and not scriptedSourceReturns[manaDie.guid]
			and not coopMana.heldForReturn(gStates,manaDie.guid)
			and colorConvert[manaDie.getRotationValue()] or nil
		if color~=nil then
			sourceDice[#sourceDice+1]={manaDie=manaDie.guid,color=color}
			if color==6 then separate=0.25 end
		end
	end
	--Keep equal-colour dice deterministic so harmless zone enumeration changes do not reshuffle mirror ownership.
	table.sort(sourceDice,function(a,b)
		if a.color==b.color then return tostring(a.manaDie)<tostring(b.manaDie) end
		return a.color<b.color
	end)
	return sourceDice,colorRotate,separate
end

mirrorSourcePlayers=function()
	local players={}
	for playerIndex,playerDetails in ipairs(turnOrder) do
		if playerDetails.mage~=gStates.positionMageKnight[5] and playerDropoutInactive(playerIndex)==false then players[#players+1]=playerDetails end
	end
	table.sort(players,function(a,b) return (a.seatPos or 99)<(b.seatPos or 99) end)
	return players
end

mirrorSourceTarget=function(playerDetails,pos,spacing,separate)
	return {-105+(40*playerDetails.seatPos)+((1.5*pos)+spacing)+(((8-gStates.diceNeeded)/2)*1.5)-separate,1.57,-28.1}
end

--Face changes do not need new physical dice. Reuse the existing copies, update their faces and
--slide them into the same sorted positions a rebuild would have produced. If the Source set changed,
--return false so mirrorSourceUpdate can fall back to the structural rebuild.
mirrorSourceSyncExisting=function(sourceDice,colorRotate,separate)
	if gStates.manaMirror==nil then return false end
	local players=mirrorSourcePlayers()
	local expected=#sourceDice*#players
	local sourceSet={}
	local mirrorsBySource={}
	for _, die in ipairs(sourceDice) do sourceSet[die.manaDie]=true mirrorsBySource[die.manaDie]={} end
	local mirrorCount=0
	for mirrorGUID, sourceGUID in pairs(gStates.manaMirror) do
		local mirror=getObjectFromGUID(mirrorGUID)
		if mirror==nil or sourceSet[sourceGUID]~=true then return false end
		mirrorCount=mirrorCount+1
		mirrorsBySource[sourceGUID][#mirrorsBySource[sourceGUID]+1]=mirror
	end
	if mirrorCount~=expected then return false end
	for _, die in ipairs(sourceDice) do if #mirrorsBySource[die.manaDie]~=#players then return false end end
	if expected==0 then gStates.manaSource=sourceDice return true end

	local used={}
	for _, playerDetails in ipairs(players) do
		local spacing=0
		local first=false
		local localSeparate=separate
		for pos, die in ipairs(sourceDice) do
			if die.color==6 and first==false then
				spacing=0.5 first=true
				if pos==1 then localSeparate=0 spacing=0 end
			end
			local target=mirrorSourceTarget(playerDetails,pos,spacing,localSeparate)
			local best=nil
			local bestDist=99999
			for _, mirror in ipairs(mirrorsBySource[die.manaDie]) do
				if used[mirror.guid]~=true then
					local p=mirror.getPosition()
					local dist=math.abs(p[1]-target[1])
					if dist<bestDist then best=mirror bestDist=dist end
				end
			end
			if best==nil then return false end
			used[best.guid]=true
			mirrorOwnerSeats[best.guid]=playerDetails.seatPos
			mirrorRepositionIgnore[best.guid]=true
			best.setRotation(colorRotate[die.color])
			local p=best.getPosition()
			if math.abs(p[1]-target[1])>0.02 or math.abs(p[2]-target[2])>0.08 or math.abs(p[3]-target[3])>0.02 then best.setPosition(target) end
			local mirrorGUID=best.guid
			safeWaitFrames("ManaSource",function() mirrorRepositionIgnore[mirrorGUID]=nil end, 3)
		end
	end
	gStates.manaSource=sourceDice
	return true
end

function mirrorSourceUpdate(from)
	manaSourceCoopReturnsSettled()
	--Never alter mirror dice while a player is physically resolving one.
	if mirrorSourceBusy()==true then scheduleMirrorSourceUpdate(from,0.05) return end
	local sourceZone=getObjectFromGUID(GUID.zone.mana)
	local spareDice=getObjectFromGUID(GUID.bag.spareDice)
	if sourceZone==nil or spareDice==nil then return end
	local sourceDice,colorRotate,separate=mirrorSourceState(sourceZone)
	--A die physically taken from the real Source remains a valid shared-Source die if the player
	--changes their mind and returns it through a mirror. Track real-Source removals here as well as
	--mirror removals, and clear the marker whenever that exact physical die is back in the real Source.
	local currentSourceGUIDs={}
	for _, die in ipairs(sourceDice) do
		currentSourceGUIDs[die.manaDie]=true
		spentSourceDice[die.manaDie]=nil
		if gStates.sourceDiceSpentByGUID then gStates.sourceDiceSpentByGUID[die.manaDie]=nil end
	end
	for guid in pairs(gStates.sourceDiceSpentByGUID or {}) do
		if getObjectFromGUID(guid)==nil then gStates.sourceDiceSpentByGUID[guid]=nil end
	end
	if gStates.manaSource~=nil then
		for _, previousDie in pairs(gStates.manaSource) do
			local previousGUID=previousDie.manaDie
			if previousGUID~=nil and currentSourceGUIDs[previousGUID]~=true and getObjectFromGUID(previousGUID)~=nil then
				spentSourceDice[previousGUID]=true
			end
		end
	end
	--The normal fast path: same Source GUIDs, so only update/re-sort the existing physical copies.
	if mirrorSourceSyncExisting(sourceDice,colorRotate,separate)==true then
        if resourceCardsSourceChanged~=nil then resourceCardsSourceChanged() end
        return
    end

	--Structural change (die spent/returned/added, player set changed, stale save): rebuild the mirror set.
	if gStates.manaMirror~=nil then
		for dieDel, _ in pairs(gStates.manaMirror) do
			sourcePickupSeats[dieDel]=nil
			mirrorOwnerSeats[dieDel]=nil
			mirrorSpawnEnterIgnore[dieDel]=nil
			mirrorRepositionIgnore[dieDel]=nil
			mirrorDestroyIgnore[dieDel]=true
			mirrorManualRandomize[dieDel]=nil
			if mirrorFaceWaitID[dieDel]~=nil then Wait.stop(mirrorFaceWaitID[dieDel]) mirrorFaceWaitID[dieDel]=nil end
			if exitWaitID~=nil and exitWaitID[dieDel]~=nil then Wait.stop(exitWaitID[dieDel]) exitWaitID[dieDel]=nil end
			local oldDie=getObjectFromGUID(dieDel)
			if oldDie~=nil then oldDie.destruct() end
			local oldGUID=dieDel
			safeWaitFrames("ManaSource",function() mirrorDestroyIgnore[oldGUID]=nil end, 3)
		end
	end
	gStates.manaMirror={}
	gStates.manaSource=sourceDice
	mirrorSourceClaim={}
	local players=mirrorSourcePlayers()
	for _, playerDetails in ipairs(players) do
		local spacing=0
		local first=false
		local localSeparate=separate
		for pos, die in ipairs(sourceDice) do
			if die.color==6 and first==false then
				spacing=0.5 first=true
				if pos==1 then localSeparate=0 spacing=0 end
			end
			local mirrorDie=spareDice.takeObject({position=mirrorSourceTarget(playerDetails,pos,spacing,localSeparate),rotation=colorRotate[die.color],smooth=false})
			gStates.manaMirror[mirrorDie.guid]=die.manaDie
			mirrorOwnerSeats[mirrorDie.guid]=playerDetails.seatPos
			if gStates.sourceDiceSpentByGUID then gStates.sourceDiceSpentByGUID[mirrorDie.guid]=nil end
			mirrorSpawnEnterIgnore[mirrorDie.guid]=true
			local mirrorGUID=mirrorDie.guid
			safeWaitFrames("ManaSource",function() mirrorSpawnEnterIgnore[mirrorGUID]=nil end, 3)
		end
	end
    if resourceCardsSourceChanged~=nil then resourceCardsSourceChanged() end
end

mirrorSourceFaceSync=function(diceGUID, sourceGUID, from)
	mirrorFaceWaitID[diceGUID]=nil
	local dice=getObjectFromGUID(diceGUID)
	local source=getObjectFromGUID(sourceGUID)
	if dice==nil or source==nil or gStates.manaMirror==nil or gStates.manaMirror[diceGUID]~=sourceGUID then return end
	source.setRotation(dice.getRotation())
	mirrorSourceUpdate(from)
end
function scheduleMirrorFaceSync(dice, from)
	if dice==nil or dice.guid==nil or gStates.manaMirror==nil then return false end
	if mirrorRepositionIgnore[dice.guid]==true then return true end
	local sourceGUID=gStates.manaMirror[dice.guid]
	if sourceGUID==nil then return false end
	--Once a physical copy has started taking this shared die, face-change shortcuts on any copy must not alter the Source.
	if mirrorSourceClaim[sourceGUID]~=nil then return true end
	if mirrorFaceWaitID[dice.guid]~=nil then Wait.stop(mirrorFaceWaitID[dice.guid]) end
	local diceGUID=dice.guid
	mirrorFaceWaitID[diceGUID]=safeWaitFrames("ManaSource",function() mirrorSourceFaceSync(diceGUID, sourceGUID, from) end, 2)
	return true
end
function scheduleMirrorRandomizeSync(dice, from)
	if dice==nil or dice.guid==nil or gStates.manaMirror==nil then return false end
	local sourceGUID=gStates.manaMirror[dice.guid]
	if sourceGUID==nil then return false end
	--If this Source die is already being physically taken, R applies only to that held copy; do not cancel the spend.
	if mirrorSourceClaim[sourceGUID]~=nil then return true end
	local diceGUID=dice.guid
	mirrorManualRandomize[diceGUID]=sourceGUID
	if exitWaitID[diceGUID]~=nil then Wait.stop(exitWaitID[diceGUID]) exitWaitID[diceGUID]=nil end
	if mirrorFaceWaitID[diceGUID]~=nil then Wait.stop(mirrorFaceWaitID[diceGUID]) end
	local function finishRandomize()
		mirrorFaceWaitID[diceGUID]=nil
		mirrorManualRandomize[diceGUID]=nil
		mirrorSourceFaceSync(diceGUID, sourceGUID, from)
	end
	mirrorFaceWaitID[diceGUID]=safeWaitFrames("ManaSource",function()
		mirrorFaceWaitID[diceGUID]=safeWaitCondition("ManaSource",finishRandomize, function()
			local die=getObjectFromGUID(diceGUID)
			return die==nil or die.resting
		end, 10, finishRandomize)
	end, 2)
	return true
end
function scheduleRealSourceRefresh(dice, from, waitForRest)
	if dice==nil or dice.guid==nil or manaSourceDieGUID(dice.guid)~=true then return false end
	local diceGUID=dice.guid
	if mirrorFaceWaitID[diceGUID]~=nil then Wait.stop(mirrorFaceWaitID[diceGUID]) end
	local function refresh()
		mirrorFaceWaitID[diceGUID]=nil
		if getObjectFromGUID(diceGUID)~=nil then mirrorSourceUpdate(from) end
	end
	if waitForRest==true then
		mirrorFaceWaitID[diceGUID]=safeWaitFrames("ManaSource",function()
			mirrorFaceWaitID[diceGUID]=safeWaitCondition("ManaSource",refresh, function()
				local die=getObjectFromGUID(diceGUID)
				return die==nil or die.resting
			end, 10, refresh)
		end, 2)
	else
		mirrorFaceWaitID[diceGUID]=safeWaitFrames("ManaSource",refresh, 2)
	end
	return true
end
function diceResting(dice, state)
	if dice==nil or dice.type~="Dice" or dice.guid==nil then return end
	if scriptedSourceReturns[dice.guid] or coopMana.heldForReturn(gStates,dice.guid)
		or coopMana.reserved(gStates,dice.guid) then return end
	if gStates~=nil and gStates.apocalypseQuestRollDice~=nil and gStates.apocalypseQuestRollDice[dice.guid]==true then return end
	--Script-driven mirror destruction can emit collision exits; never interpret those as spending Source mana.
	if mirrorDestroyIgnore[dice.guid]==true then return end
	--In-place mirror face/order synchronization may briefly cross the collision surface.
	if mirrorRepositionIgnore[dice.guid]==true then return end
	--A mirror being randomized can leave/re-enter the collision surface while it rolls. That is a face change, not spending the die.
	if mirrorManualRandomize[dice.guid]~=nil then return end
	--New mirror dice naturally fire one collision-enter as they land. Ignore only that event.
	if state=="enter" and mirrorSpawnEnterIgnore[dice.guid]==true then return end
	if exitWaitID[dice.guid]~=nil then Wait.stop(exitWaitID[dice.guid]) exitWaitID[dice.guid]=nil end
	local sourceGUID=gStates.manaMirror~=nil and gStates.manaMirror[dice.guid] or nil
	--Only a die that was actually taken from either physical view of the shared Source may be
	--returned here. A freshly removed real-Source die can still be present in gStates.manaSource
	--until the structural refresh runs, so accept either that identity or the runtime spent marker.
	if sourceGUID==nil then
		local returningSourceDie=spentSourceDice[dice.guid]==true or manaSourceDieGUID(dice.guid)==true
		if state~="enter" or returningSourceDie~=true then return end
		local diceGUID=dice.guid
		local function returnDieToSource()
			exitWaitID[diceGUID]=nil
			if scriptedSourceReturns[diceGUID] or coopMana.heldForReturn(gStates,diceGUID)
				or coopMana.reserved(gStates,diceGUID) then return end
			local currentDice=getObjectFromGUID(diceGUID)
			local spareDice=getObjectFromGUID(GUID.bag.spareDice)
			if currentDice==nil or spareDice==nil then return end
			local returnedSource=spawnReturnedSourceDie(spareDice,{position={-12.5+(math.random()*7), 1.5 , -24.0+(math.random()*3.5)}, rotation=currentDice.getRotation(), smooth=false})--Mana Dice Container
			if returnedSource==nil then return end
			spentSourceDice[diceGUID]=nil
			if gStates.sourceDiceSpentByGUID then gStates.sourceDiceSpentByGUID[diceGUID]=nil end
			scheduleReturnedSourceMirror(returnedSource)
			pulseSourceRandomizeFences()
			currentDice.destruct()
		end
		exitWaitID[diceGUID]=safeWaitCondition("ManaSource",returnDieToSource, function()
			local currentDice=getObjectFromGUID(diceGUID)
			return currentDice==nil or currentDice.resting
		end, 10, returnDieToSource)
		return
	end
	--Only one physical mirror may be taking a shared Source die at a time. A second simultaneous copy stays stale until the first action resolves/rebuilds.
	if state=="exit" then
		if mirrorSourceClaim[sourceGUID]~=nil and mirrorSourceClaim[sourceGUID]~=dice.guid then return end
		mirrorSourceClaim[sourceGUID]=dice.guid
	elseif state=="enter" then
		if mirrorSourceClaim[sourceGUID]~=nil and mirrorSourceClaim[sourceGUID]~=dice.guid then return end
		if mirrorSourceClaim[sourceGUID]==dice.guid then mirrorSourceClaim[sourceGUID]=nil end
	end
	local diceGUID=dice.guid
	local function updateDice()
		exitWaitID[diceGUID]=nil
		local currentDice=getObjectFromGUID(diceGUID)
		local mappedSource=gStates.manaMirror~=nil and gStates.manaMirror[diceGUID] or nil
		if mappedSource~=sourceGUID then return end
		--Removed a die from a mirrored Source: spend the one shared real Source die.
		if state=="exit" then
			local source=getObjectFromGUID(sourceGUID)
			-- Direct removal may win the race against a mirror exit.
			-- Leave a losing copy mapped (unpayable) for structural rebuild.
			if currentDice~=nil and source~=nil and manaSourceZoneHasDie(sourceGUID)
				and mirrorSourceClaim[sourceGUID]==diceGUID
				and not (gStates.sourceDiceSpentByGUID or {})[sourceGUID]
				and (source.held_by_color==nil or source.held_by_color=="") then
				manaSourceMarkDieUsedForCurrentTurn(diceGUID,sourceGUID)
				source.destruct()
				spentSourceDice[diceGUID]=true
				gStates.manaMirror[diceGUID]=nil
				mirrorOwnerSeats[diceGUID]=nil
			end
			if mirrorSourceClaim[sourceGUID]==diceGUID then mirrorSourceClaim[sourceGUID]=nil end
		else--Returned/changed a die while still on a mirrored Source.
			local source=getObjectFromGUID(sourceGUID)
			if source~=nil and currentDice~=nil then source.setRotation(currentDice.getRotation()) end
		end
		local moreDice=false
		for _, waitfunction in pairs(exitWaitID) do if waitfunction~=nil then moreDice=true break end end
		if moreDice==false then exitWaitID={} scheduleMirrorSourceUpdate("last dice resting in mirror", 0.05) end
	end
	exitWaitID[diceGUID]=safeWaitCondition("ManaSource",updateDice, function()
		local currentDice=getObjectFromGUID(diceGUID)
		return currentDice==nil or currentDice.resting
	end, 10, updateDice)
end
