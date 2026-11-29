-- Events-private helpers. Predeclared so forward references keep resolving locally.
local saveZigguratPyramidUI, restoreZigguratPyramidUI, refreshCardEffectAfterRotation, normalizePlayerLiftHeight, __maintenanceTick_raw, startMaintenanceTick
-- TTS persistence, raw event handling, maintenance and runtime event dispatch.

-- Essential table pieces are player-delete/cut protected. Keep the registry derived from
-- existing GUID data and live turnOrder so it also works after saving/reloading.
-- Script destruction is only diagnosed; expected lifecycle removals are marked explicitly.
local protectedFixedObjectKind={
	[mapArea]="Map scripting zone",
	[turnOrderArea]="Turn-order scripting zone",
	[GUID.bag.spareDice]="Mana dice supply bag",
	[dummyBoard]="Dummy board",
	["3d4319"]="Table extension",
	["519f96"]="Table surface"
}
local function protectGUIDGroup(guids,label)
	for _,guid in pairs(guids or {}) do
		if type(guid)=="string" and guid~="" then protectedFixedObjectKind[guid]=label end
	end
end
protectGUIDGroup(GUID.zone,"Game scripting zone")
protectGUIDGroup(tacticCard,"Tactic card")
protectGUIDGroup(tacticZones,"Tactic scripting zone")
protectGUIDGroup(playerBoard,"Player board")
protectGUIDGroup(colorBand,"Player colour bar")
protectGUIDGroup(playerPlayAreas,"Player play-area zone")
protectGUIDGroup(playerUnitAreas,"Player unit zone")
protectGUIDGroup(playerCrystalAreas,"Player crystal zone")
protectGUIDGroup(deedDeckZones,"Player deed zone")
protectGUIDGroup(deedDeckDiscardZones,"Player discard zone")
protectGUIDGroup(handZones,"Player hand zone")
protectGUIDGroup(monsterPiles,"Monster supply bag")
-- Registry lookup returns whether an unexpected script destruction should be reported.
-- Mana dice are intentionally consumed/replaced by the Mana Source and are player-protected only.
local function protectedObjectKind(guid)
	if type(guid)~="string" then return nil,false end
	local fixed=protectedFixedObjectKind[guid]
	if fixed~=nil then return fixed,true end
	if type(turnOrder)=="table" then
		for _,details in pairs(turnOrder) do
			if type(details)=="table" then
				if details.turnOrderTokenGUID==guid then return "Round Order token",true end
				if details.fameGUID==guid then return "Fame shield",true end
				if details.reputationGUID==guid then return "Reputation shield",true end
			end
		end
	end
	if type(gStates)=="table" then
		if gStates.volkareModel==guid and type(gStates.positionMageKnight)=="table" and gStates.positionMageKnight[5]=="Volkare" then
			return "Volkare model",true
		end
		if type(gStates.manaMirror)=="table" and gStates.manaMirror[guid]~=nil then return "Mana mirror die",false end
		if type(gStates.manaSource)=="table" then
			for _,entry in pairs(gStates.manaSource) do
				if type(entry)=="table" and entry.manaDie==guid then return "Mana Source die",false end
			end
		end
	end
	return nil,false
end

local protectedExpectedScriptRemovals={}
local protectedUnexpectedDestroyReported={}
-- TTS has no Global onExit event. During menu teardown, permanent anchors
-- disappear in an unpredictable order. Losing two independent anchors signals
-- teardown; losing only one is NOT enough evidence (it may be an in-game bug).
-- Once teardown is confirmed, cancel pending Wait callbacks and avoid new cleanup.
local gameExitTeardown=false
local function eventsExitTeardown()
	if gameExitTeardown then return true end
	local missing=0
	for _,guid in ipairs({mapArea,"519f96",turnOrderArea}) do
		if type(guid)=="string" and guid~="" then
			local ok,obj=pcall(getObjectFromGUID,guid)
			if ok and obj==nil then missing=missing+1 end
		end
	end
	if missing>=2 then
		gameExitTeardown=true
		if Wait~=nil and type(Wait.stopAll)=="function" then Wait.stopAll() end
	end
	return gameExitTeardown
end
-- Keep a short, token-specific lifecycle trail. The generic recent-callback list
-- cannot tell whether a missing turn-order token fell, entered a bag, or was
-- deleted by setup/cleanup. This history exists only while this script runs.
local protectedTurnOrderTokenTrail={}
local protectedTurnOrderTokenSequence=0
local function protectedTurnOrderTokenObjectState(obj)
	if obj==nil then return "object=nil" end
	local ok,description=pcall(function()
		local p=obj.getPosition()
		local position=p~=nil and string.format("(%.2f,%.2f,%.2f)",
			tonumber(p.x or p[1]) or 0,tonumber(p.y or p[2]) or 0,
			tonumber(p.z or p[3]) or 0) or "unknown"
		return "type="..tostring(obj.type).." position="..position
			.." resting="..tostring(obj.resting).." faceDown="..tostring(obj.is_face_down)
			.." locked="..tostring(obj.locked)
	end)
	return ok and description or "object state unavailable: "..tostring(description)
end
local function protectedTurnOrderTokenRecord(guid,event,obj)
	if type(guid)~="string" or protectedObjectKind(guid)~="Round Order token" then return end
	protectedTurnOrderTokenSequence=protectedTurnOrderTokenSequence+1
	local history=protectedTurnOrderTokenTrail[guid] or {}
	history[#history+1]=tostring(protectedTurnOrderTokenSequence)..". ["..os.date("!%H:%M:%S",os.time()).." UTC] "..event.." "
		..protectedTurnOrderTokenObjectState(obj)
	if #history>12 then table.remove(history,1) end
	protectedTurnOrderTokenTrail[guid]=history
end
function protectedTurnOrderTokenSetup(obj,sourceBag,position)
	if obj==nil then return end
	local intended=position~=nil and table.concat(position,",") or "unknown"
	protectedTurnOrderTokenRecord(obj.guid,
		"Setup took token from cloned bag="..tostring(sourceBag and sourceBag.guid)
			.." intended position=("..intended..")",obj)
end
-- Record only assigned tokens, without changing their movement or identity.
function protectedTurnOrderTokenScriptMove(obj,position,reason)
	if obj==nil then return end
	pcall(function()
		protectedTurnOrderTokenRecord(obj.guid,"Script move ("..tostring(reason)
			..") target=("..table.concat(position,",")..")",obj)
	end)
end

function protectedTurnOrderTokenStateChanged(obj,oldGUID)
	pcall(function()
		local newGUID=obj~=nil and obj.guid or nil
		if type(oldGUID)=="string" then
			protectedTurnOrderTokenRecord(oldGUID,"State changed: "..oldGUID.." -> "..tostring(newGUID),obj)
		end
		if newGUID~=oldGUID then
			protectedTurnOrderTokenRecord(newGUID,"State changed from "..tostring(oldGUID),obj)
		end
	end)
end

-- The game intentionally moves certain protected pieces into Trash: tactics at round end,
-- and Volkare when his scenario ends. The permit is scoped to that destination and expires.
function protectedObjectAllowScriptRemoval(guid,containerGUID,reason)
	if protectedObjectKind(guid)==nil then return end
	local permit={destination=containerGUID,reason=reason or "scripted cleanup"}
	protectedExpectedScriptRemovals[guid]=permit
	safeWaitFrames("ProtectedObjects",function()
		if protectedExpectedScriptRemovals[guid]==permit then protectedExpectedScriptRemovals[guid]=nil end
	end,30)
end

local function protectedObjectCanEnterContainer(container,obj)
	if container==nil or obj==nil or type(gStates)~="table" or gStates.firstStarted~=true then return true end
	local kind=protectedObjectKind(obj.guid)
	if kind==nil then return true end
	local permit=protectedExpectedScriptRemovals[obj.guid]
	return permit~=nil and permit.destination==container.guid
end

function __onPlayerAction_raw(player,action,targets)
    -- U/Place Under is a native TTS action and may not emit a normal Drop
    -- or Zone event. Capture existing choices before it moves the object,
    -- then reconcile after TTS applies the new stacking position.
    if action==Player.Action.Under then
        if gStates~=nil and gStates.firstStarted==true
            and resourceCardsUnderAction~=nil then resourceCardsUnderAction(targets) end
        return true
    end
	if action~=Player.Action.Delete and action~=Player.Action.Cut then return true end
	for _,obj in ipairs(targets or {}) do
		local kind=obj~=nil and protectedObjectKind(obj.guid) or nil
		if kind~=nil then
			protectedTurnOrderTokenRecord(obj.guid,"Blocked player action "..tostring(action)
				.." color="..tostring(player and player.color),obj)
			if player~=nil and player.color~=nil then
				broadcastToColor(kind.." is protected against player deletion.",player.color,{1,0.72,0.35})
			end
			return false -- Cancel the whole multi-object action, not just one selected piece.
		end
	end
	return true
end

local protectedDestroyAuditPending={}
-- Cheap aggregate of *all* onObjectDestroy callbacks, not only protected tokens.
-- 15 one-second buckets avoid allocating a new history entry for every destroyed
-- TTS object (important on slower machines and during mass scene teardown).
local protectedDestroyEvidence={total=0,buckets={},trail={},turnCommits=0,followups={}}
-- Keep only strings and a fixed-size rolling window, never dying TTS userdata.
function protectedDestroyEvidence.recordObject(guid,obj)
	local ok,description=pcall(function()
		local p=obj.getPosition()
		return "type="..tostring(obj.type).." position="..string.format("(%.2f,%.2f,%.2f)",
			tonumber(p.x or p[1]) or 0,tonumber(p.y or p[2]) or 0,tonumber(p.z or p[3]) or 0)
	end)
	local trail=protectedDestroyEvidence.trail
	trail[#trail+1]=os.date("!%H:%M:%S",os.time()).." UTC "..tostring(guid)
		.." "..(ok and description or "object state unavailable")
	if #trail>20 then table.remove(trail,1) end
end
function protectedDestroyEvidence.trailSnapshot()
	return #protectedDestroyEvidence.trail>0 and table.concat(protectedDestroyEvidence.trail,"\n") or "none"
end
function protectedDestroyEvidence.observe()
	local second=math.floor(os.time())
	local index=(second%15)+1
	local bucket=protectedDestroyEvidence.buckets[index]
	if bucket==nil or bucket.second~=second then
		bucket={second=second,count=0}
		protectedDestroyEvidence.buckets[index]=bucket
	end
	bucket.count=bucket.count+1
	protectedDestroyEvidence.total=protectedDestroyEvidence.total+1
end
function protectedDestroyEvidence.recent(at)
	local second=math.floor(at)
	local count=0
	for _,bucket in pairs(protectedDestroyEvidence.buckets) do
		if bucket.second<=second and second-bucket.second<15 then count=count+bucket.count end
	end
	return count
end

-- These lookups are deliberately protected: a TTS object can expire while
-- the report is being constructed, especially during scene teardown.
function protectedDestroyEvidence.objectStatus(guid)
	if type(guid)~="string" or guid=="" then return "UNSET" end
	local ok,obj=pcall(getObjectFromGUID,guid)
	if not ok then return "LOOKUP ERROR" end
	return obj==nil and "MISSING" or "FOUND"
end
function protectedDestroyEvidence.anchorSnapshot()
	return "map zone="..protectedDestroyEvidence.objectStatus(mapArea)
		..", table surface="..protectedDestroyEvidence.objectStatus("519f96")
		..", turn-order zone="..protectedDestroyEvidence.objectStatus(turnOrderArea)
end
function protectedDestroyEvidence.otherTokensSnapshot(excludedGUID)
	local entries={}
	local found,missing=0,0
	for index,details in pairs(turnOrder or {}) do
		if type(details)=="table" and details.turnOrderTokenGUID~=excludedGUID then
			local guid=details.turnOrderTokenGUID
			local status=protectedDestroyEvidence.objectStatus(guid)
			if status=="FOUND" then found=found+1 else missing=missing+1 end
			entries[#entries+1]=tostring(index)..":"..tostring(guid).."="..status
		end
	end
	table.sort(entries)
	return "found="..tostring(found).." missing/unavailable="..tostring(missing)
		.." ["..(#entries>0 and table.concat(entries,", ") or "none").."]"
end
-- When TTS unloads a scene, its table may disappear before the scripting
-- zones and other turn-order tokens. A missing table together with a large
-- destruction burst is an indicator, not a global teardown event.
-- Only the token audit uses this signal by itself, AFTER confirming that its
-- specific token is still missing at the delayed verification.
function protectedDestroyEvidence.probableMassTableTeardown()
	return protectedDestroyEvidence.objectStatus("519f96")=="MISSING"
		and protectedDestroyEvidence.recent(os.time())>=50
end

-- Scoring remains stricter: it has no already-confirmed missing token, so it
-- must independently find at least two distinct missing assigned tokens.
function protectedDestroyEvidence.probableTurnOrderTeardown(excludedGUID)
	if not protectedDestroyEvidence.probableMassTableTeardown() then return false end
	if type(turnOrder)~="table" then return false end
	-- A token already verified as missing by the destroy audit counts once.
	-- Other callers (such as scoring) must independently find two missing
	-- assigned tokens. Never count a duplicated saved GUID twice.
	local missing=(type(excludedGUID)=="string" and excludedGUID~="") and 1 or 0
	local seen={}
	for _,details in pairs(turnOrder) do
		local guid=type(details)=="table" and details.turnOrderTokenGUID or nil
		if type(guid)=="string" and guid~="" and guid~=excludedGUID and seen[guid]~=true then
			seen[guid]=true
			if protectedDestroyEvidence.objectStatus(guid)=="MISSING" then
				missing=missing+1
				if missing>=2 then return true end
			end
		end
	end
	return false
end

-- Scoring can be invoked by a late UI callback after the physical table has
-- started unloading. Expose only the same strong, observational teardown signal;
-- never set the global shutdown flag or change normal score calculations.
function protectedTableTeardownLikely()
	return protectedDestroyEvidence.probableTurnOrderTeardown(nil)
end
-- Let TTS finish unloading before treating a destroy event as a real in-game loss.
-- A save alone is not proof of exit; genuine losses still report after this grace.
local PROTECTED_DESTROY_AUDIT_GRACE_FRAMES=120
local function protectedObjectDestroyAudit(guid)
	if eventsExitTeardown() then return end
	if type(gStates)~="table" or gStates.firstStarted~=true then return end
	local kind,diagnose=protectedObjectKind(guid)
	if kind==nil or diagnose~=true or protectedExpectedScriptRemovals[guid]~=nil
		or protectedUnexpectedDestroyReported[guid]==true or protectedDestroyAuditPending[guid]~=nil then return end
	-- Capture a before/after snapshot for turn-order tokens only. Keep the
	-- lifecycle and reporting behaviour unchanged for other protected pieces.
	local startedAt=os.time()
	local evidence=kind=="Round Order token" and {
		destroyedAt=startedAt,
		destroyCount=protectedDestroyEvidence.total,
		recentCount=protectedDestroyEvidence.recent(startedAt),
		anchors=protectedDestroyEvidence.anchorSnapshot(),
		otherTokens=protectedDestroyEvidence.otherTokensSnapshot(guid),
		trail=protectedDestroyEvidence.trailSnapshot(),
		turnCommits=protectedDestroyEvidence.turnCommits
	} or true
	-- Shutdown destroys objects in stages; the old two-frame check could run while
	-- anchors were still present and dispatch a spurious remote error report.
	protectedDestroyAuditPending[guid]=evidence
	safeWaitFrames("ProtectedObjects",function()
		protectedDestroyAuditPending[guid]=nil
		if eventsExitTeardown() or type(gStates)~="table" or gStates.firstStarted~=true then return end
		if getObjectFromGUID(guid)~=nil or protectedExpectedScriptRemovals[guid]~=nil then return end
		if protectedUnexpectedDestroyReported[guid]==true then return end
		-- For this token the 120-frame verification above already confirmed loss.
		-- Do not wait for another token to disappear: the table may unload first.
		-- Scoring still requires two missing tokens. Never set global teardown.
		if kind=="Round Order token" and protectedDestroyEvidence.probableMassTableTeardown() then return end
		protectedUnexpectedDestroyReported[guid]=true
		log("PROTECTED OBJECT MISSING: "..kind.." ["..guid.."] in scenario "..tostring(gStates.gameScenario)
			..", round "..tostring(gStates.currentRound)..", turn "..tostring(gStates.turnNumber)
			..". Check unexpected script destruction/container cleanup.")
		-- A vanished turn-order token is especially serious. Report its destroy
		-- callback independently from any later tactic-sort lookup failure.
		if kind=="Round Order token" and reportAutomaticLuaDiagnostic~=nil then
			local owner="unknown"
			for index,details in pairs(turnOrder or {}) do
				if type(details)=="table" and details.turnOrderTokenGUID==guid then
					owner="index="..tostring(index).." seat="..tostring(details.seatPos)
						.." mage="..tostring(details.mage).." tactic="..tostring(details.tactic)
					break
				end
			end
			if protectedDestroyEvidence.turnCommits==evidence.turnCommits then
				protectedDestroyEvidence.followups[guid]={destroyedAt=evidence.destroyedAt,owner=owner}
			end
			reportAutomaticLuaDiagnostic("protectedObjectDestroyAudit",
				"Round Order token disappeared after destroy callback GUID="..tostring(guid),
				"Owner at destroy audit: "..owner
					.."\nScenario="..tostring(gStates.gameScenario)
					.." round="..tostring(gStates.currentRound)
					.." turn="..tostring(gStates.turnNumber)
					.."\nProtected removal permit: none"
					.."\nLookup after "..tostring(PROTECTED_DESTROY_AUDIT_GRACE_FRAMES).." frames: NOT FOUND"
					.."\nToken destroyed (UTC): "..os.date("!%Y-%m-%d %H:%M:%S UTC",math.floor(evidence.destroyedAt))
					.."\nElapsed since destroy callback: "..tostring(math.max(0,math.floor(os.time()-evidence.destroyedAt))).."s"
					.."\nDestruction callbacks last 15s at destroy: "..tostring(evidence.recentCount)
					.."\nDestruction callbacks since token destroy: "
						..tostring(math.max(0,protectedDestroyEvidence.total-evidence.destroyCount))
					.."\nDestruction callbacks last 15s at verification: "
						..tostring(protectedDestroyEvidence.recent(os.time()))
					.."\nShutdown anchors at destroy: "..evidence.anchors
					.."\nShutdown anchors at verification: "..protectedDestroyEvidence.anchorSnapshot()
					.."\nOther turn-order tokens at destroy: "..evidence.otherTokens
					.."\nOther turn-order tokens at verification: "..protectedDestroyEvidence.otherTokensSnapshot(guid)
					.."\nGameplay turn commits since destroy: "..tostring(protectedDestroyEvidence.turnCommits-evidence.turnCommits)
					.."\nLast 20 destruction callbacks at token destroy:\n"..evidence.trail
					.."\nLast 20 destruction callbacks at verification:\n"..protectedDestroyEvidence.trailSnapshot()
					.."\nToken lifecycle:\n"..(protectedTurnOrderTokenTrail[guid]~=nil
						and table.concat(protectedTurnOrderTokenTrail[guid],"\n") or "No token events captured"))
		end
	end,PROTECTED_DESTROY_AUDIT_GRACE_FRAMES)
end

-- One positive follow-up per incident, only if a gameplay turn actually commits
-- in the same script session. No follow-up is not evidence of a stopped game.
function protectedTurnOrderTurnCommitted()
	protectedDestroyEvidence.turnCommits=protectedDestroyEvidence.turnCommits+1
	for guid,evidence in pairs(protectedDestroyEvidence.followups) do
		protectedDestroyEvidence.followups[guid]=nil
		if not eventsExitTeardown() and protectedDestroyEvidence.objectStatus(guid)=="MISSING"
			and protectedObjectKind(guid)=="Round Order token" and reportAutomaticLuaDiagnostic~=nil then
			reportAutomaticLuaDiagnostic("protectedTurnOrderTurnCommitted",
				"Gameplay continued with missing Round Order token GUID="..guid,
				"Original destroy (UTC): "..os.date("!%Y-%m-%d %H:%M:%S UTC",evidence.destroyedAt)
				.."\nOwner: "..evidence.owner.."\nRound="..tostring(gStates.currentRound)
				.." turn="..tostring(gStates.turnNumber)
				.."\nOther tokens: "..protectedDestroyEvidence.otherTokensSnapshot(guid)
				.."\nShutdown anchors: "..protectedDestroyEvidence.anchorSnapshot())
		end
	end
end

function __tryObjectEnterContainer_raw(container, object)
	if protectedObjectCanEnterContainer(container,object)==false then return false end
    if gStates.preEndTurn==false and container.type=="Card" and object.type=="Card" then
		local site=gStates.zigguratPyramidEncounter
		local permit=site~=nil and site.phase=="transition" and site.cleanupCardMerge or nil
		if permit~=nil and ((permit.destination==container.guid and permit.source==object.guid)
			or (permit.destination==object.guid and permit.source==container.guid)) then
			print("Site cleanup: permitted Card-to-Card merge "..container.guid.." / "..object.guid)
			return true
		end
		for _, turnDetails in pairs(turnOrder) do
			if turnDetails.seatPos~=nil then
				for _, c in pairs(getObjectFromGUID(playerPlayAreas[turnDetails.seatPos]).getObjects()) do --players Play Areas
					if c.guid==container.guid or c.guid==object.guid then return false end
				end
				for _, c in pairs(getObjectFromGUID(playerUnitAreas[turnDetails.seatPos]).getObjects()) do --players Unit Areas
					if c.guid==container.guid or c.guid==object.guid then return false end
				end
			end
		end
	end
    return true -- Allows object to enter.
end

--TTS can serialize runtime Unity rich-text into malformed Global XML for late joiners.
--Normalize the complete runtime tree, including Text node inner values, before restoring live UI state.
local RUNTIME_RICH_TEXT_TAGS={size=true,color=true,i=true,b=true,voffset=true,["line-height"]=true}

local function runtimeRichTextTag(raw)
	if type(raw)~="string" or #raw<3 or raw:sub(1,1)~="<" or raw:sub(-1)~=">" then return false end
	local inner=raw:sub(2,-2):lower()
	local index=1
	while index<=#inner and (inner:sub(index,index)==" " or inner:sub(index,index)=="\t" or inner:sub(index,index)=="\r" or inner:sub(index,index)=="\n") do index=index+1 end
	if inner:sub(index,index)=="/" then index=index+1 end
	while index<=#inner and (inner:sub(index,index)==" " or inner:sub(index,index)=="\t" or inner:sub(index,index)=="\r" or inner:sub(index,index)=="\n") do index=index+1 end
	local nameStart=index
	while index<=#inner do
		local ch=inner:sub(index,index)
		local byte=string.byte(ch)
		local alpha=byte~=nil and ((byte>=97 and byte<=122) or (byte>=48 and byte<=57))
		if alpha or ch=="-" then index=index+1 else break end
	end
	if index==nameStart then return false end
	return RUNTIME_RICH_TEXT_TAGS[inner:sub(nameStart,index-1)]==true
end

local function stripRuntimeRichText(value)
	if type(value)~="string" or value:find("<",1,true)==nil then return value,false end
	local pieces={}
	local cursor=1
	local changed=false
	while cursor<=#value do
		local open=value:find("<",cursor,true)
		if open==nil then
			pieces[#pieces+1]=value:sub(cursor)
			break
		end
		if open>cursor then pieces[#pieces+1]=value:sub(cursor,open-1) end
		local close=value:find(">",open+1,true)
		if close==nil then
			pieces[#pieces+1]=value:sub(open)
			break
		end
		local raw=value:sub(open,close)
		if runtimeRichTextTag(raw)==true then changed=true else pieces[#pieces+1]=raw end
		cursor=close+1
	end
	return table.concat(pieces),changed
end
local function sanitizeRuntimeGlobalUI()
	local xml=UI.getXmlTable()
	if type(xml)~="table" or #xml==0 then return 0,nil end
	local changed=0
	local translatedText={}

	local function walk(node)
		if type(node)~="table" then return end
		if type(node.attributes)=="table" then
			for key,value in pairs(node.attributes) do
				local clean,didChange=stripRuntimeRichText(value)
				if didChange then
					node.attributes[key]=clean
					changed=changed+1
				end
			end
		end
		if node.value~=nil then
			local clean,didChange=stripRuntimeRichText(node.value)
			if didChange then
				node.value=clean
				changed=changed+1
			end
		end
		if node.content~=nil then
			local clean,didChange=stripRuntimeRichText(node.content)
			if didChange then
				node.content=clean
				changed=changed+1
			end
		end
		local attributes=node.attributes
		if (node.tag=="Text" or node.tag=="Toggle") and type(attributes)=="table" and attributes.id~=nil then
			local value=attributes.text
			if value==nil then value=node.value end
			if value==nil then value=node.content end
			if type(value)=="string" and value:find("{en}",1,true)~=nil then
				translatedText[#translatedText+1]={id=attributes.id,value=value}
			end
		end
		for _,child in ipairs(node.children or {}) do walk(child) end
	end

	for _,node in ipairs(xml) do walk(node) end
	if changed>0 then UI.setXmlTable(xml) end
	return changed,translatedText
end

local function reapplyCollectedXmlText(translatedText)
	if type(translatedText)~="table" or #translatedText==0 then return false end
	for _,entry in ipairs(translatedText) do UI.setAttribute(entry.id,"text",entry.value) end
	return true
end

-- Event Handling functions
---------------
--Save and load settings
local function loadPersistedGameState(saved_data,loaded_data)
    if type(saved_data)~="string" or saved_data=="" then return end
    if type(loaded_data)~="table" or type(loaded_data.turnOrder)~="table"
        or type(loaded_data.gStates)~="table" then
        error("Saved game is missing its turn order or game state.",2)
    end
    turnOrder=loaded_data.turnOrder
    gStates=loaded_data.gStates
    if type(gStates.positionMageKnight)~="table" then
        error("Saved game is missing Mage Knight seat configuration.",2)
    end
    -- Older saves may predate optional scenario maps and tracking metadata.
    -- Do not replace false/zero flags or invent any historical game decisions.
    for _,field in ipairs({"hexOverideSave","ambushingMonsters","pursuingMonsters"}) do
        if gStates[field]==nil then gStates[field]={} end
    end
    gStates.seatTeams=gStates.seatTeams or {0,0,0,0}
end

function eventsOnLoadRawBase(saved_data, loaded_data)
	automaticLuaSetLoadStage("Events: scenario defaults")
	cacheScenarioTweakDefaults()
	automaticLuaSetLoadStage("Events: table and hand transforms")
	local megaFreeze=  {"3d4319", "519f96",	playerBoard[1], playerBoard[2], playerBoard[3], playerBoard[4], dummyBoard, "a02b0f"}--player mats
	for i=1, #megaFreeze, 1 do
		local obj=getObjectFromGUID(megaFreeze[i])
		if obj~=nil then obj.interactable=false end --some boards may be missing depending on their states
	end
	--fix hand positions
	for _, seat in pairs(Player.getAvailableColors()) do
		Player[seat].setHandTransform({position={Player[seat].getHandTransform().position[1], 3.1, -48.4}, scale={18, 3.8, 1}}, 1)
	end
	-- Recover deliberate player choices before any UI/Combat restoration runs.
	automaticLuaSetLoadStage("Events: restore saved game state")
	loadPersistedGameState(saved_data,loaded_data)
	automaticLuaSetLoadStage("Events: restore resource and combat choices")
	resourceCardsChoicesRestore()
	attackAssignmentsDamageRestore()
	gStates.seatTeams=gStates.seatTeams or {0,0,0,0}
	automaticLuaSetLoadStage("Events: reset global UI")
	resetGlobalUIVisibility()
	automaticLuaSetLoadStage("Events: schedule runtime restoration")
	--Refresh saved Puppets so presentation changes (decal/hover data) also apply to existing accepted Puppets.
	safeWaitFrames("Events",function() for guid,record in pairs(gStates.puppetMasterPuppets or {}) do puppetMasterRefreshPresentation(getObjectFromGUID(guid),record) end end,2)
	--Goblin Warrens enemies come from an Infinite Bag and therefore receive new GUIDs. Restore their
	--runtime monster registration before a saved mid-combat game can inspect or clean them up.
	safeWaitFrames("Events",function() apocalypseQuestRestoreGoblinEnemies() end,2)
	--Restore any saved live Proxy choice, including terrain, offer-card, enemy, and Source-mana controls.
	safeWaitFrames("Events",function() proxyRestorePendingChoiceUI() end,4)
	safeWaitFrames("Events",function() refreshMineClaimPanel() end, 1)
	--Reapply explicit ALT zoom directions to any City/avatar objects already out on the table.
	safeWaitFrames("Events",function() refreshAltViewAngles() end, 2)
	--Remove TTS's multi-digit typing delay from existing player Deed Decks after load.
	safeWaitFrames("Events",function() for seatPos, _ in pairs(deedDeckZones) do setDeedDeckImmediateNumberTyping(seatPos) end end, 1)
	if gStates.finalTurnReason~=nil then ensureFinalTurnBoundary() end
	safeWaitFrames("Events",function() horsemanRestoreRuntimeState() end,2)
	startMaintenanceTick()
	automaticLuaSetLoadStage("Events: sanitize and translate global UI")
	--Clean the serialized runtime tree before normal load-time UI state is restored.
	--Collect translated Text/Toggle values during that same traversal so the translation repair does not
	--need to serialize and rescan the complete Global UI a second time.
	local _,translatedText=sanitizeRuntimeGlobalUI()
	if reapplyCollectedXmlText(translatedText)~=true then reapplyXmlText() end
	--Object XML is loaded independently of Global XML. Initialize the Table Extension once its UI exists,
	--so its translated labels render immediately and saved offer/table positions are restored without a toggle.
	safeWaitCondition("Events",function() refreshTableExtensionUI() end,function() return tableExtensionUIReady()==true end,5)
	-----------
	automaticLuaSetLoadStage("Events: resource tracker and offer UI")
	refreshResourceTrackerText()--Refresh the tracker from saved values so TTS resolves its language tags on load.
    safeWaitFrames("Events",function() resourceCardsOnLoad(true) end,4)
    safeWaitFrames("Events",function() callOfferRestoreOnLoad() end,4)
    safeWaitFrames("Events",function() trainingOfferRestoreOnLoad() end,4)
    safeWaitFrames("Events",function() magicTalentRestoreOnLoad() end,5)
    safeWaitFrames("Events",function() unitReplacementRestoreOnLoad() end,4)
	UI.setAttribute("CoopAssaultMainTableText3", "active", "false")
	--The wall assault interface is only shown when the assault entry side cannot be determined automatically.
	UI.hide("WallAssaultChoice")
	UI.hide("ExtraTurnChoice")
	refreshProxySetupLabel()
	UI.setAttribute("followEnemyView", "isOn", gStates.cameraFollowEnemy and "true" or "false")
	--Restore the visible setup selections from saved state. Previously these labels were always reset to "nobody" on load,
	--which could make a saved Mage Knight appear missing because the dropdown correctly hides already-selected characters.
	local setupMageText={"firstMKSelectionText", "secondMKSelectionText", "thirdMKSelectionText", "fourthMKSelectionText"}
	for a=1, 4, 1 do
		local savedMage=(gStates.positionMageKnight~=nil and gStates.positionMageKnight[a]) or "nobody"
		UI.setAttribute(setupMageText[a], "text", translateWord[savedMage] or translateWord["nobody"])
	end
	local savedDummy=(gStates.positionMageKnight~=nil and gStates.positionMageKnight[5]) or "nobody"
	if savedDummy=="Volkare" then savedDummy=gStates.volkareSkills or "Random" end
	UI.setAttribute("dummyMKSelectionText", "text", translateWord[savedDummy] or translateWord["nobody"])
	--Dynamic object UIs are refreshed by PlayingGame.Lifecycle after the complete Global load path returns.
	UI.show("ScoreButton")
	UI.show("HelpButton")
	UI.show("AutoFlipButton")
	UI.show("sendBugReportButton")
	UI.show("TableButton")
	UI.show("MonsterButton")
	UI.hide("welcome")
	UI.setAttribute("currentTurnButtonRealText", "text", gStates.turnCount)
	automaticLuaSetLoadStage("Events: restore setup or game panel")
	if gStates.firstStarted~=true then
		if gStates.mageKnightLevels==true then
			for a=1, 4, 1 do
				for _, mageDetails in pairs(turnOrder) do
					if mageDetails.seatPos==a and mageDetails.mage~=gStates.positionMageKnight[5] then
					 	if mageDetails.poolCreated~=nil then
							UI.setAttribute("Mage"..a.."CompleteButton", "onClick", "startHigherLevel")
							UI.setAttribute("Mage"..a.."CompleteText", "text", "{en}Complete{it}Completa{ru}Завершить{zh-tw}完成{zh-cn}完成{ko}완료{es}Completo{fr}Compléter{pt-br}Completo{de}Fertig")
							setUIButtonEnabled("Mage"..a.."CompleteButton",true)
							UI.setAttribute("Mage"..a.."levelDown", "interactable", "false")
							UI.setAttribute("Mage"..a.."levelUp", "interactable", "false")
						end
						UI.show("Mage"..a.."LevelBoard")
						break
					end
				end
			end
			refreshHigherLevelSetupUI()
			UI.show("LevelUpRules")
		else
			UI.setAttribute("Setup", "active", "true")
			--Restore the saved setup exactly as it was without firing setup callbacks or dismissing the welcome screen.
			restoreSetupScenarioState()
			restoreSetupUI()
			restoreMageKnightSetupSection()
			refreshSetupStartButton()
		end
	else
		setUIButtonEnabled("helpButtonReal",true)
		setUIButtonEnabled("MonsterButtonReal",true)
		UI.setAttribute("ResourceTracker", "active", "true")
		UI.setAttribute("cameraControl", "active", "true")
		refreshResourceTracker()
		refreshDeedOfferAdjustUI()
		if gStates.preEndTurn==true then UI.show("EndGameButton") end
		UI.setAttribute("helpButtonRealText", "Text", "{en}Help{it}Aiuto{ru}Помощь{zh-tw}帮  助{zh-cn}帮  助{ko}도움말{es}Ayudar{fr}Aider{pt-br}Ajuda{de}Hilfe")
		UI.setAttribute("helpButtonReal", "onClick", "DisplayHelp")
		if gStates.gameScenario=="One to Return" then UI.hide("ScoreButton") end
		refreshAutoFlipButton()
		if gStates.tacticShown==true or gStates.tacticRemove==true then
		 	UI.show("NoticeBoard")
		 	setUIButtonEnabled("DrawOne",false)
			-- Score is safe during tactic selection: it does not reorder live players.
			setUIButtonEnabled("ScoreButtonReal",true)
		 	setUIButtonEnabled("EndTurnButton",false)
		else
			setUIButtonEnabled("ScoreButtonReal",true)
		end
		--Restore the centre panel through the same owner/state renderer used during live play.
		automatedMainPanelRefresh()
		automaticLuaSetLoadStage("Events: active-game terrain and encounter state")
		for terrainGUID, hexOveride in pairs(gStates.hexOverideSave) do
			for location, hexFeature in pairs(hexOveride) do
				runtimeMapSetHexFeature(terrainGUID,location,hexFeature)
			end
		end
		--Apocalypse is Here derives the destroyed City's Plains terrain from durable scenario state;
		--do not save a second digital-map copy just to preserve this one logical terrain override.
		apocalypseIsHereApplyDragonCityTerrainOverride()
		if apocalypseDragonCityVariantApplyTerrainOverride~=nil then apocalypseDragonCityVariantApplyTerrainOverride() end
		if getObjectFromGUID(GUID.card.bannerOfCommandToken)~=nil then bannerOfCommandDecal() end
		--Add decals back to Pursuing and Ambushing tokens
		if gStates.rampageAmbush==true and gStates.rampagePursuit==false then
			for monsterGUID, _ in pairs(gStates.ambushingMonsters) do
				if getObjectFromGUID(monsterGUID)~=nil and getObjectFromGUID(monsterGUID).getPosition()[3]>-20.5 then
					local existingButtons=getObjectFromGUID(monsterGUID).UI.getXmlTable()
					for xmlKey, xmlParent in pairs(existingButtons) do
						if xmlParent.attributes~=nil and xmlParent.attributes.id=="Ambush Circle" then table.remove(existingButtons, xmlKey) end
					end
					existingButtons[#existingButtons+1]={tag="Image", attributes={id="Ambush Circle", height=1100, width=1100, position="0 0 -1", rotation="0 0 0", image="Ambush Circle"}}
					setTrackedMapObjectUI(getObjectFromGUID(monsterGUID),existingButtons)
				end
			end
		end
		if gStates.rampagePursuit==true then
			for mage1, monsters in pairs(gStates.pursuingMonsters) do
				for monsterGUID, _ in pairs(monsters) do
					if getObjectFromGUID(monsterGUID)~=nil and getObjectFromGUID(monsterGUID).getPosition()[3]>-20.5 then
						for _, mage2 in pairs(mageKnights) do
							if mage2.mage==mage1 then
								local existingButtons=getObjectFromGUID(monsterGUID).UI.getXmlTable()
								for xmlKey=#existingButtons, 1, -1 do
									local xmlParent=existingButtons[xmlKey]
									if xmlParent.attributes~=nil and (xmlParent.attributes.id=="Pursue Shield" or xmlParent.attributes.id=="Ambush Circle" or xmlParent.attributes.id=="Pursuit Stunned") then table.remove(existingButtons, xmlKey) end
								end
								if gStates.ambushingMonsters[monsterGUID]~=nil then existingButtons[#existingButtons+1]={tag="Image", attributes={id="Ambush Circle", height=1100, width=1100, position="0 0 -1", rotation="0 0 0", image="Ambush Circle"}} end
								existingButtons[#existingButtons+1]={tag="Image", attributes={id="Pursue Shield", height=90, width=90, position="0 0 -15", rotation="0 0 180", image="Shield Button "..mage1}}
								local pursuit=monsters[monsterGUID]
								if pursuit.stunned==true or pursuit.state=="Stunned" then existingButtons[#existingButtons+1]={tag="Image", attributes={id="Pursuit Stunned", height=110, width=110, position="0 0 -15", rotation="0 0 180", image=pursuitStunnedImageAsset}} end
								setTrackedMapObjectUI(getObjectFromGUID(monsterGUID),existingButtons)
								break
							end
						end
					end
				end
			end
		end
		if gStates.darkCrusaderLevel~=nil and gStates.darkCrusaderLevel>0 then monsterPugs[darkCrusader.token]=leaderData[darkCrusader.terrainHex][gStates.darkCrusaderLevel].abilities end
		if gStates.elementalistLevel~=nil and gStates.elementalistLevel>0 then monsterPugs[elementalist.token]=leaderData[elementalist.terrainHex][gStates.elementalistLevel].abilities end
		for horsemanName,horsemanState in pairs(gStates.horsemen or {}) do
			local data=horsemanData[horsemanName]
			if data~=nil and horsemanState.level~=nil then monsterPugs[data.tokenGUID]=horsemanMonsterData(horsemanName,horsemanState.level) end
		end
		safeWaitFrames("Events",function() againstHorsemenRefreshReveals() end,4)
		--Rewind/load restores the Leader token and saved overkill value, but not its object UI.
		safeWaitFrames("Events",function() refreshLeaderOverkillButtons() end, 3)
		refreshTerrainExploreOptions(false)
		skillButtonActivate()
		refreshCoopCompSkillWarnings()
		claimButtonRefresh()
		if refreshUnitOfferHighlights~=nil then refreshUnitOfferHighlights() end
		dayTactic2ButtonActivate()
		safeWaitFrames("Events",function() refreshMeditationTrance() steadyTempoRefreshAll() end, 3)
		automaticLuaSetLoadStage("Events: active-game scoring and UI")
		refreshCityScriptZones()
		refreshAllPlayerFameReputationFromShields()
		refreshTactic4HandBonus(false)
		mainUIUpdate("Save Loaded")
		--Delayed Combat callbacks do not survive a TTS reload. Restore any open wall question and
		--resume only the unfinished parts of a persisted pre-end-turn cleanup checkpoint.
		safeWaitFrames("Events",function()
			restoreWallAssaultChoice()
			combatRecoverPreEndTurn()
		end,4)
		restoreZigguratPyramidUI()
		addAvatarButtons()
		addCityButtons()
		applyColorBarButtons()
		for seat=1,4 do schedulePlayAreaScale(seat) end
		syncMageKnightSeatTeams()
		refreshPlayerSeatColors()
		for _, mirrorGUID in pairs(gStates.mirrorSource or {}) do
			local mirrorObj=getObjectFromGUID(mirrorGUID)
			if mirrorObj~=nil then mirrorObj.registerCollisions() end
		end
		normalizeSetupTableObjects()
		for seatPos=1,4 do scheduleUnitLayoutRefresh(seatPos) end

		automaticLuaSetLoadStage("Events: active-game Unit and Wound positions")
		-- Keep existing Unit/Wound position repairs without moving objects already correct.
		for _, obj in pairs(getObjects()) do
			local card=gameCards[obj.guid]
			if obj.getGMNotes()=="Unit Wound" then
				local pos=obj.getPosition()
				if math.abs(pos[3]+33.29)>0.005 then
					obj.setPosition({pos[1],pos[2],-33.29})
				end
			elseif card~=nil and (card.cardType=="Regular Unit" or card.cardType=="Elite Unit") then
				local pos=obj.getPosition()
				if math.abs(pos[2]-1.09)>0.005 then
					obj.setPosition({pos[1],1.09,pos[3]})
				end
			end
		end
		--A rewind taken immediately before the round reset restores this checkpoint, but not the callback
		--that originally entered endRound(). Resume it once the loaded table and UI have finished rebuilding.
		if gStates.endRoundResetPending==true then
			safeWaitFrames("Events",function() if gStates.endRoundResetPending==true then endRound() end end,10)
		end
	end

end

function onSave()
	-- onSave commonly precedes teardown, but also occurs during ordinary saves.
	-- Record it for diagnostics without treating a save as evidence of shutdown.
	automaticLuaRecordModSave()
	return safeCallback("onSave",function()
		saveZigguratPyramidUI()
		saveSetupState()
		resourceCardsChoicesSave()
		attackAssignmentsDamageSave()
		local data_to_save={
			turnOrder=turnOrder,
			gStates=gStates,
			rollerDice=rollerOnSave(),
			coralDrawPending=coralDrawChoiceSaveState()}
		saved_data=JSON.encode(data_to_save)
		return saved_data
	end)
end


local zigguratPyramidUISaveAttributes={
    {id="zigguratPyramidInteract", attribute="active"},
    {id="zigguratPyramidInteractClimb1", attribute="interactable"},
    {id="zigguratPyramidInteractClimb2", attribute="interactable"},
    {id="zigguratPyramidInteractFight1", attribute="interactable"},
    {id="zigguratPyramidInteractFight2", attribute="interactable"},
    {id="zigguratPyramidInteractFight3", attribute="interactable"},
    {id="zigguratPyramidInteractClimb1Image", attribute="color"},
    {id="zigguratPyramidInteractClimb2Image", attribute="color"},
    {id="zigguratPyramidInteractFight1Image", attribute="color"},
    {id="zigguratPyramidInteractFight2Image", attribute="color"},
    {id="zigguratPyramidInteractFight3Image", attribute="color"},
	{id="zigguratPyramidInteractFight1Text", attribute="text"},
	{id="zigguratPyramidInteractFight2Text", attribute="text"},
	{id="zigguratPyramidInteractFight3Text", attribute="text"},
	{id="zigguratPyramidInteractText1", attribute="text"},
	{id="zigguratPyramidInteractText2", attribute="text"},
	{id="zigguratPyramidInteractClimb1Text", attribute="text"},
	{id="zigguratPyramidInteractClimb2Text", attribute="text"}}
saveZigguratPyramidUI=function()
    if gStates==nil then return end
    gStates.zigguratPyramidUI={}
    for _, details in ipairs(zigguratPyramidUISaveAttributes) do
        gStates.zigguratPyramidUI[details.id.."|"..details.attribute]=UI.getAttribute(details.id, details.attribute)
    end
end
restoreZigguratPyramidUI=function()
    if gStates==nil or gStates.zigguratPyramidUI==nil then return end
    for _, details in ipairs(zigguratPyramidUISaveAttributes) do
        local value=gStates.zigguratPyramidUI[details.id.."|"..details.attribute]
        if value~=nil then UI.setAttribute(details.id, details.attribute, value)
        end
    end
    if zigguratPyramidRefresh~=nil then zigguratPyramidRefresh() end
end

--city pickup warning.
local function eventsLiveObject(object)
	-- TTS can dispatch a hover/zone event with a reference to a Deck it just
	-- collapsed. Such userdata is not nil, but its properties are invalid.
	if object==nil or object.isDestroyed()==true then return nil end
	local guid=object.guid
	local live=guid~=nil and getObjectFromGUID(guid) or nil
	return live~=nil and live.isDestroyed()~=true and live or nil
end

function __onObjectPickUp_raw(player_color, picked_up_object)
	picked_up_object=eventsLiveObject(picked_up_object)
	if picked_up_object==nil then return end
	protectedTurnOrderTokenRecord(picked_up_object.guid,"Player picked up token: "..tostring(player_color),picked_up_object)
    if picked_up_object.guid=="2eb8e8" then callOfferSpellPickedUp() end
    trainingOfferCardPickedUp(player_color,picked_up_object)
    magicTalentCardPickedUp(player_color,picked_up_object)
    resourceCardsObjectPickedUp(picked_up_object)
	attackAssignmentsObjectMoved(picked_up_object)
	if picked_up_object~=nil and mapTokenNeedsArrangement~=nil and mapTokenNeedsArrangement(picked_up_object)==true then
		mapTokenReleaseObject(picked_up_object)
	end
	puppetMasterTrackPickup(player_color,picked_up_object)
	resourceUnitsCommandPickedUp(player_color,picked_up_object)
	--Unlocking and lifting an active Destroyed token undoes that placement without awarding a restoration.
	if player_color~=nil and picked_up_object.getGMNotes()=="Destroyed" and gStates.destroyedSites~=nil and gStates.destroyedSites[picked_up_object.guid]~=nil then
		if undoDestroyedSitePlacement(picked_up_object)==true then
			broadcastToAll("{en}Destroyed Site placement undone.{it}Posizionamento del Sito Distrutto annullato.{ru}Размещение жетона разрушенного места отменено.{zh-tw}已撤銷「被摧毀地點」標記的放置。{zh-cn}已撤销“被摧毁地点”标记的放置。{ko}파괴된 장소 토큰 배치를 취소했습니다.{es}Se deshizo la colocación del Sitio Destruido.{fr}Le placement du Site Détruit a été annulé.{pt-br}A colocação do Local Destruído foi desfeita.{de}Die Platzierung des zerstörten Ortes wurde rückgängig gemacht.")
			scheduleAvatarDropRefresh()
		end
	end
	if 	picked_up_object.guid==cityModel.blue or
		picked_up_object.guid==cityModel.red or
		picked_up_object.guid==cityModel.green or
		picked_up_object.guid==cityModel.white or
		picked_up_object.guid==volkare.terrainHex or
		picked_up_object.guid==darkCrusader.terrainHex or
		picked_up_object.guid==elementalist.terrainHex then
		broadcastToAll("{en}City Models are placed by the script. There is really no reason for a player to be manipulating them.\nInteract with the cities by using the city cards{it}I modelli delle Città vengono posizionati dallo script. Non serve manipolarli.\nInteragisci con le città usando le rispettive carte.{ru}Модели городов размещаются по скрипту. Игрокам нет смысла их трогать.\nВзаимодействуйте с городами, используя карты городов{zh-tw}城市模型由脚本自动放置, 玩家不需手动干预{zh-cn}城市模型由脚本自动放置, 玩家不需手动干预{ko}도시 피규어는 스크립트에 의해 자동으로 처리됩니다. 직접 조작할 필요는 없습니다.\n도시 카드를 통해 상호작용 하시면 됩니다. {es}Los modelos de ciudad son colocados por el guión. Realmente no hay ninguna razón para que un jugador los manipule.\nInteractuar con las ciudades usando las tarjetas de la ciudad{fr}Les modèles de ville sont placés par le script. Il n'y a vraiment aucune raison pour qu'un joueur les manipule.\nInteragissez avec les villes en utilisant les cartes de ville{pt-br}Modelo das Cidades são colocadas no mapa pelo Script. Não há motivo para um jogador manipulá-las.\nInteraja com as cidades usando as cartas de cidade.{de}Die Stadtmodelle werden durch das Skript platziert. Es gibt wirklich keinen Grund für einen Spieler, sie zu manipulieren.\nInteragieren Sie mit den Städten, indem Sie die Stadtkarten benutzen", {1,1,0.5})
	end

	--Record where the current player's avatar was picked up. Cleanup waits until a human actually drops it on a new hex.
	for _, avatar in pairs(mageKnights) do
		if player_color~=nil and (picked_up_object.guid==avatar.model or picked_up_object.guid==avatar.standee or picked_up_object.guid==avatar.token) and turnOrder[gStates.turnNumber].mage==avatar.mage then
			playerPickedUpPos=picked_up_object.getPosition()
			playerPickedUpHex=avatarHexIdentity(playerPickedUpPos)
			--Avatar buttons describe the current hex. Remove them while the avatar is in transit so
			--the previous hex's controls cannot briefly reappear at the new location. Keep the XML
			--signature cache in sync with that physical clear so the settled drop is allowed to restore
			--an otherwise-identical button layout on the same hex.
			applyAvatarButtonXml(picked_up_object, {{}}, "empty")
			break
		end
	end
end

--Blank private Deed deck summaries for other players, then restore the real summary when
--the owner (or Black) hovers it again. TTS descriptions are shared, so the latest hover still wins.
local privateDeckHoverDescription="{en}Deck contents are only visible for this player.{it}Il contenuto del mazzo è visibile solo a questo giocatore.{ru}Содержимое колоды видно только этому игроку.{zh-tw}牌庫內容僅此玩家可見。{zh-cn}牌库内容仅此玩家可见。{ko}덱 내용은 이 플레이어에게만 보입니다.{es}El contenido del mazo solo es visible para este jugador.{fr}Le contenu du paquet n’est visible que par ce joueur.{pt-br}O conteúdo do baralho só é visível para este jogador.{de}Der Inhalt des Decks ist nur für diesen Spieler sichtbar."
local privateDeckHoverApplied={}
function __onObjectHover_raw(player_color, hover_object)
	hover_object=eventsLiveObject(hover_object)
	if hover_object==nil then return end
	if hover_object~=nil and hover_object.type=="Deck" then
		local ownerColor=hover_object.getGMNotes()
		if ownerColor~=nil and ownerColor~="" then
			local unauthorized=ownerColor~=player_color and player_color~="Black" and gStates.coop==0
			if unauthorized==true then
				if privateDeckHoverApplied[hover_object.guid]~=true or hover_object.getDescription()~=privateDeckHoverDescription then
					hover_object.setDescription(privateDeckHoverDescription)
					privateDeckHoverApplied[hover_object.guid]=true
				end
			elseif privateDeckHoverApplied[hover_object.guid]==true or hover_object.getDescription()==privateDeckHoverDescription then
				if refreshContainerDeckDescription(hover_object)==true then privateDeckHoverApplied[hover_object.guid]=nil end
			end
		end
	end

	refreshMonsterHoverDescription(hover_object)
end

--Cache the static GUID routing used by onObjectDrop. The old callback walked every Mage Knight and
--every progress marker for every object dropped anywhere on the table.
local eventsAvatarDropByGUID=nil
local eventsProgressMarkerDropByGUID=nil

local function eventsAvatarDropDetails(guid)
	if guid==nil then return nil end
	if eventsAvatarDropByGUID==nil then
		eventsAvatarDropByGUID={}
		for _,avatar in pairs(mageKnights or {}) do
			if avatar.model~=nil then eventsAvatarDropByGUID[avatar.model]=avatar end
			if avatar.standee~=nil then eventsAvatarDropByGUID[avatar.standee]=avatar end
			if avatar.token~=nil then eventsAvatarDropByGUID[avatar.token]=avatar end
		end
	end
	return eventsAvatarDropByGUID[guid]
end

local function eventsProgressMarkerDropDetails(guid)
	if guid==nil then return nil end
	if eventsProgressMarkerDropByGUID==nil then
		eventsProgressMarkerDropByGUID={}
		for _,details in pairs(turnOrder or {}) do
			--Turn order is re-sorted between rounds, so cache the stable seat rather than a mutable array index.
			local seatPos=details.seatPos
			if seatPos~=nil then
				if details.fameGUID~=nil then eventsProgressMarkerDropByGUID[details.fameGUID]={seatPos=seatPos,kind="fame"} end
				if details.reputationGUID~=nil then eventsProgressMarkerDropByGUID[details.reputationGUID]={seatPos=seatPos,kind="reputation"} end
				if details.questScoreGUID~=nil then eventsProgressMarkerDropByGUID[details.questScoreGUID]={seatPos=seatPos,kind="quest"} end
			end
		end
	end
	return eventsProgressMarkerDropByGUID[guid]
end

--Update skill Locations, Update Players Location details, and Update the UI and trigger a Level up if a mage shield was moved manually
function __onObjectDrop_raw(player_color, dropped_object)
	dropped_object=eventsLiveObject(dropped_object)
	if dropped_object==nil then return end
	protectedTurnOrderTokenRecord(dropped_object.guid,"Player dropped token: "..tostring(player_color),dropped_object)
	-- Start a carried crystal's burst before more expensive drop processing.
	-- Position-sensitive tracker work still waits for physics to settle.
	if dropped_object.guid~=nil then
        playerBoardCrystalDropped(dropped_object)
        playerBoardObjectDropped(dropped_object)
    end
	attackAssignmentsObjectMoved(dropped_object)
	if dropped_object==nil or dropped_object.guid==nil then return end
	local droppedGUID=dropped_object.guid
	playAreaScaleObjectDropped(dropped_object)
    unitLayoutCommandDropped(dropped_object)
    -- Reconcile Banner of Command only after the dropped Unit/Banner settles.
    -- Until then a lifted card is not evidence of disbanding or theft.
    if droppedGUID==GUID.card.bannerOfCommandToken or droppedGUID=="98681f"
        or unitLayoutIsUnit(dropped_object) then
        safeWaitTime("Events",function()
            safeWaitCondition("Events.bannerCommandDrop",function()
                for seat=1,4 do unitLayoutReconcileBannerCommand(seat) end
            end,function()
                local live=getObjectFromGUID(droppedGUID)
                return live==nil or (live.held_by_color==nil and live.resting==true
                    and live.isSmoothMoving()==false)
            end,8)
        end,0.35)
    end
    resourceUnitsCommandDropped(player_color,dropped_object)
    resourceCardsObjectMoved(dropped_object)
    callOfferObjectDropped(dropped_object,player_color)
    trainingOfferObjectDropped(player_color,dropped_object)
    magicTalentObjectDropped(player_color,dropped_object)
    resourceCardsMaximalEffectOffDrop(dropped_object)
    if droppedGUID=="2eb8e8" then
        callOfferScheduleSpellCheck()
    end
	if terrainTiles[droppedGUID]~=nil then
		runtimeMapInvalidateTerrain()
		--EXPLORE legality is derived from the settled physical map. onObjectEnterZone can fire while a
		--dragged tile is still crossing the map zone, so rebuild only after the final drop has settled.
		safeWaitCondition("Events.terrainDrop",function() requestTerrainExploreOptionsRefresh() end,function()
			local tile=getObjectFromGUID(droppedGUID)
			return tile==nil or (tile.held_by_color==nil and tile.resting==true and tile.isSmoothMoving()==false)
		end,5,function() requestTerrainExploreOptionsRefresh() end)
	end
	local droppedHorseman=horsemanTokenToName~=nil and horsemanTokenToName[droppedGUID] or nil
	if gStates.gameScenario=="Against the Horsemen Blitz" and (terrainTiles[droppedGUID]~=nil or droppedHorseman~=nil) then
		safeWaitFrames("Events",function() againstHorsemenRefreshReveals() end,2)
	end
	if mapTokenNeedsArrangement~=nil and mapTokenNeedsArrangement(dropped_object)==true then
		--The map scripting zone is intentionally short. A token dropped from high enough can still be
		--above it three frames later, so do not gamble on a later zone-entry callback. Claim the manual
		--drop now; the shared settle helper waits for the real physics landing before arranging the hex.
		mapTokenSettleArrival(droppedGUID,nil,{force=true})
	end
	if puppetMasterPickup~=nil and puppetMasterPickup[droppedGUID]~=nil then puppetMasterDropped(dropped_object) end
	if puppetMasterManualCopyDropEligible~=nil and puppetMasterManualCopyDropEligible(dropped_object)==true then puppetMasterCheckManualCopyWhenResting(dropped_object) end
	if dropped_object~=nil and monsterPugs[dropped_object.guid]~=nil and monsterPugs[dropped_object.guid].pugType=="possessed" then
		attachEnemy(nil,nil,"attach",dropped_object,nil)
	end
	if dropped_object~=nil and isShieldObject(dropped_object) and apocalypseQuestsUsed()==true then
		safeWaitFrames("Events",function() apocalypseQuestRefreshOfferButtons() end, 2)
	end
	if dropped_object~=nil and gStates.apocalypseQuestTokenGUIDs~=nil and gStates.apocalypseQuestTokenGUIDs[droppedGUID]==true then
		safeWaitFrames("Events",function() apocalypseQuestRefreshOfferButtons() end, 2)
	end
	if droppedGUID~=nil and gStates.apocalypseQuestGoblinEnemies~=nil and gStates.apocalypseQuestGoblinEnemies[droppedGUID]~=nil then
		safeWaitFrames("Events",function() apocalypseQuestRefreshOfferButtons() end,2)
	end
	--Avatar Quest eligibility is refreshed after the avatar has settled and its new hex has been
	--recorded by the Map avatar-location handler. Do not do an earlier full-offer refresh against the old hex.
	if dropped_object~=nil and dropped_object.type=="Card" then
		safeWaitFrames("Events",function() local card=getObjectFromGUID(droppedGUID) if card~=nil then refreshCardRemoveDecal(card) end end, 2)
	end
	if droppedGUID==meditationTranceCardGUID or gStates.meditationTranceState~=nil then
		safeWaitFrames("Events",function() if droppedGUID~=nil then meditationTranceCheckLooseCard(droppedGUID) end refreshMeditationTrance() end, 2)
	end
	if droppedGUID~=nil and isSteadyTempoGUID(droppedGUID)==true and gStates.steadyTempoPending~=nil and gStates.steadyTempoPending[droppedGUID]~=nil then
		safeWaitFrames("Events",function() steadyTempoRefreshCard(droppedGUID) end, 2)
	end
	-- Other card/mana drops can change Steady Tempo\'s side before cleanup.
	if gStates.steadyTempoPending~=nil and next(gStates.steadyTempoPending)~=nil
		and gStates.preEndTurn~=true then
		safeWaitFrames("Events",function() steadyTempoRefreshAll() end,2)
	end
	--Update skill Locations
	if skillTokens[dropped_object.guid]~=nil then
		--During Start at a Higher Level, dragging one of the two offered skills into that player's skill
		--column counts exactly like clicking its Claim button. Keep its original row so the paired skill
		--can still be found and moved to the communal/co-op area if the chosen token was shifted vertically.
		if gStates.firstStarted~=true and gStates.mageKnightLevels==true and gStates.magesSetup==true then
			local originalSkillPos=gStates.mageSkills[dropped_object.guid]
			local wasAlreadyClaimed=higherLevelSkillAreaPlayer(originalSkillPos)~=nil
			safeWaitFrames("Events",function() safeWaitCondition("Events.higherLevelSkillDrop",function()
				local skill=getObjectFromGUID(dropped_object.guid)
				if skill~=nil then
					local playerPosition=higherLevelSkillAreaPlayer(skill.getPosition())
					local originalPlayer=originalSkillPos~=nil and math.ceil((originalSkillPos[1]+95)/40) or nil
					if player_color~=nil and playerPosition~=nil and wasAlreadyClaimed==false and originalPlayer==playerPosition and originalSkillPos[3]<-35 then
						higherLevelSkill({color=player_color}, "-1", dropped_object.guid.."higherLevelSkill", originalSkillPos)
					else
						refreshHigherLevelSkillClaimButtons()
					end
				end
			end, function() return getObjectFromGUID(dropped_object.guid)==nil or getObjectFromGUID(dropped_object.guid).resting end) end, 5)
			return
		end
		tomeSkillDropped(dropped_object.guid, dropped_object.getPosition())
		local coopCompSkill=(skillTokens[dropped_object.guid].skillType=="Coop" or skillTokens[dropped_object.guid].skillType=="Comp")
		if coopCompSkill==true then coopCompSkillDropped(dropped_object.guid, dropped_object.getPosition()) end
		safeWaitFrames("Events",function() safeWaitCondition("Events.skillDrop",function()
			if getObjectFromGUID(dropped_object.guid)~=nil then
				local objPos=getObjectFromGUID(dropped_object.guid).getPosition()
				if 	(objPos[3]>-25 or
					(objPos[3]<-35 and objPos[1]>-68 and objPos[1]<-66) or
					(objPos[3]<-35 and objPos[1]>-28 and objPos[1]<-26) or
					(objPos[3]<-35 and objPos[1]>12 and objPos[1]<14) or
					(objPos[3]<-35 and objPos[1]>52 and objPos[1]<54)) then
					if gStates.mageSkills[dropped_object.guid]~=nil then
						if objPos[3]<-35 then
							if gStates.skillButtons>0 then skillMove({color="Black"}, "-1", dropped_object.guid..((math.ceil((gStates.mageSkills[dropped_object.guid][1]-12.85)/3.7)*8)+math.ceil((gStates.mageSkills[dropped_object.guid][3]+24.625)/1.35))) return end
							if gStates.motivationSkill[dropped_object.guid]~=nil and dropped_object.is_face_down==false then gStates.motivationSkill[dropped_object.guid].state="active" end
							if gStates.motivationSkill[dropped_object.guid]~=nil and dropped_object.is_face_down==true then gStates.motivationSkill[dropped_object.guid].state="used" end
						end
					--else
						--gStates.mageSkills[dropped_object.guid]={}
					end
					gStates.mageSkills[dropped_object.guid]={objPos[1], objPos[2], objPos[3]}
					skillButtonActivate()
				end
			end
		end, function() return getObjectFromGUID(dropped_object.guid)==nil or getObjectFromGUID(dropped_object.guid).resting end) end, 5)
		return
	end

	--Quest tokens that become permanent sites update the terrain database as soon as the player places them.
	if apocalypseQuestSiteTokenDropped(dropped_object)==true then return end

	--A human-dropped Destroyed Site token uses the same state change as scripted destruction.
	if player_color~=nil and dropped_object.getGMNotes()=="Destroyed" and (gStates.destroyedSites==nil or gStates.destroyedSites[dropped_object.guid]==nil) then
		local terrain, bearing=terrainHexAtPosition(dropped_object.getPosition())
		if terrain~=nil then
			if destroySite(dropped_object, terrain, bearing)==true then scheduleAvatarDropRefresh()
			else broadcastToAll("{en}That location cannot be destroyed.{it}Questa posizione non può essere distrutta.{ru}Это место нельзя уничтожить.{zh-tw}該地點不能被摧毀。{zh-cn}该地点不能被摧毁。{ko}그 장소는 파괴할 수 없습니다.{es}Ese lugar no puede ser destruido.{fr}Ce lieu ne peut pas être détruit.{pt-br}Esse local não pode ser destruído.{de}Dieser Ort kann nicht zerstört werden.", {1,1,0.5}) end
		end
		return
	end

	--Update Players Location details.
	local avatar=eventsAvatarDropDetails(droppedGUID)
	if avatar~=nil then
		local avatarPlayerIndex=nil
		for playerIndex, playerDetails in pairs(turnOrder) do if playerDetails.mage==avatar.mage then avatarPlayerIndex=playerIndex break end end
		local currentMage=turnOrder[gStates.turnNumber]~=nil and turnOrder[gStates.turnNumber].mage or nil
		--A human may correct the Proxy Hero's physical location. Track that drop, but never run the
		--normal player's assault/site/hand-size machinery for the automated Proxy.
		if player_color~=nil and gStates.firstStarted==true and proxyPlayerIsActive()==true and avatar.mage==gStates.positionMageKnight[5] and avatarPlayerIndex~=nil then
			local function finishProxyManualDrop()
				local liveAvatar=getObjectFromGUID(droppedGUID)
				if liveAvatar~=nil then
					refreshAvatarLocationOnly(avatarPlayerIndex,liveAvatar)
					--Do not infer off-map status from avatarLocation: featureless terrain legitimately has no
					--location label. Record whether the physical figure is actually on a revealed map hex.
					local proxyHexes,proxyMapObjects=runtimeMapHexesAndObjects()
					gStates.proxyAvatarOffMap=runtimeMapHexForPosition(proxyHexes,liveAvatar.getPosition(),proxyMapObjects)==nil
				end
			end
			safeWaitCondition("Events.proxyDrop",finishProxyManualDrop,function()
				local liveAvatar=getObjectFromGUID(droppedGUID)
				return liveAvatar==nil or liveAvatar.resting
			end,1.5,finishProxyManualDrop)
			return
		end
		if player_color~=nil and gStates.firstStarted==true and avatar.mage~="Volkare" and avatarPlayerIndex~=nil and currentMage~=avatar.mage then
			local function refreshOutOfTurnAvatar()
				local liveAvatar=getObjectFromGUID(droppedGUID)
				if liveAvatar~=nil and coopAssaultVirtualPlayer(avatarPlayerIndex)==false then refreshAvatarLocationOnly(avatarPlayerIndex,liveAvatar) end
			end
			safeWaitCondition("Events.outOfTurnAvatarDrop",refreshOutOfTurnAvatar,function()
				local liveAvatar=getObjectFromGUID(droppedGUID)
				return liveAvatar==nil or liveAvatar.resting
			end,1.5,refreshOutOfTurnAvatar)
			return
		end
		local avatarGUID=droppedGUID
		local function updateAvatarLocation()
			local liveAvatar=getObjectFromGUID(avatarGUID)
			if liveAvatar~=nil then mapAvatarLocationDetails(player_color,avatar,liveAvatar) end
		end
		safeWaitCondition("Events.avatarDrop",updateAvatarLocation,function()
			local liveAvatar=getObjectFromGUID(avatarGUID)
			return liveAvatar==nil or liveAvatar.resting
		end,1.5,updateAvatarLocation)
		return
	end

	--Update the UI and trigger a Level up if a mage shield was moved manually
	if gStates.firstStarted==true then
		--Fame, Reputation and Quest Score are cached values. If a player manually corrects a physical
		--marker, read the settled marker position back into the same state used by scoring/reporting.
		local marker=eventsProgressMarkerDropDetails(droppedGUID)
		if marker~=nil then
			local markerSeatPos=marker.seatPos
			local markerKind=marker.kind
			local markerGUID=droppedGUID
			safeWaitCondition("Events.progressMarkerDrop",function()
				if getObjectFromGUID(markerGUID)==nil then return end
				local playerIndex=turnOrderIndexAtSeat(markerSeatPos)
				if playerIndex==nil then return end
				if markerKind=="fame" then refreshPlayerFameFromShield(playerIndex)
				elseif markerKind=="reputation" then refreshPlayerReputationFromShield(playerIndex)
				else refreshPlayerQuestScoreFromMarker(playerIndex) end
				mainUIUpdate(markerKind=="quest" and "Quest Score Marker Dropped" or "Fame and Rep Shield Dropped")
			end, function()
				local markerObj=getObjectFromGUID(markerGUID)
				return markerObj==nil or markerObj.resting
			end)
		end
	end

	--delete a crystal dropped over the crystal area
	if dropped_object.type=="Figurine" then
		local pos=dropped_object.getPosition()
		if pos[3]>=-33 and pos[3]<=-30 and ((pos[1]>=-69 and pos[1]<=-65.5) or (pos[1]>=-29 and pos[1]<=-25.5) or (pos[1]>=11 and pos[1]<=14.5) or (pos[1]>=51 and pos[1]<=54.5)) then
			dropped_object.destruct()
		end
	end
end

--fix for new objects getting existing GUID, and update competative skill location
function __onObjectSpawn_raw(spawn_object)
	if spawn_object==nil or spawn_object.isDestroyed() or spawn_object.guid==nil then return end
	protectedTurnOrderTokenRecord(spawn_object.guid,"onObjectSpawn",spawn_object)
	applyAltViewAngle(spawn_object)
	if puppetMasterManualCopyDropEligible~=nil and puppetMasterManualCopyDropEligible(spawn_object)==true then puppetMasterCheckManualCopyWhenResting(spawn_object) end
	--code stops objects getting a GUID of a registered object.
	if spawn_object.getGMNotes()=="Wound" or spawn_object.type=="Figurine" or spawn_object.type=="Deck" then
		if gameCards[spawn_object.guid]~=nil or terrainTiles[spawn_object.guid]~=nil or monsterPugs[spawn_object.guid]~=nil or skillTokens[spawn_object.guid]~=nil then
			local spawnGUID=spawn_object.guid
			safeWaitFrames("Events",function()
				-- Do not capture a spawn userdata across 50 frames: a card or
				-- Deck can be replaced before this GUID-conflict repair fires.
				local liveSpawn=getObjectFromGUID(spawnGUID)
				if liveSpawn==nil or liveSpawn.isDestroyed()==true then return end
				local pos=liveSpawn.getPosition()
				liveSpawn.clone({position={pos[1],pos[2]+1,pos[3]}})
				safeWaitFrames("Events",function()
					local original=getObjectFromGUID(spawnGUID)
					if original~=nil and original.isDestroyed()~=true then original.destruct() end
				end,2)
			end,50)
		end
	end

	--Update icons on state changing Avatar
	if gStates.firstStarted==true then
		for a, details in pairs(mageKnights) do
			if details.model==spawn_object.guid or details.token==spawn_object.guid or details.standee==spawn_object.guid then
				avatarButtonXmlState[spawn_object.guid]=nil
				addAvatarButtons()
				break
			end
		end
	end

	--add volkare's arrows and update GUID used in script
	if spawn_object.guid==mageKnights[#mageKnights-2].model or spawn_object.guid==mageKnights[#mageKnights-2].token or spawn_object.guid==mageKnights[#mageKnights-2].standee then
		gStates.volkareModel=spawn_object.guid
		local scale=spawn_object.getScale()
		if gStates.gameScenario=="Volkare's Return" or gStates.gameScenario=="Volkare's Return Blitz" then
			local volkareGUID=gStates.volkareModel
			safeWaitFrames("Events",function()
				local volkareObj=getObjectFromGUID(volkareGUID)
				if volkareObj~=nil then volkareObj.addDecal({name="Volkare's Return Guide", url="https://steamusercontent-a.akamaihd.net/ugc/1617311764022517379/17F0D137572FE6672A880B1865AF9D7B66D8061F/",
					position={-1.7, 0.05, 0.0}, rotation={90, 180, 0}, scale={3.24/scale[1], 5.508/scale[3], 1}}) end
			end, 20)
		end
		if gStates.gameScenario=="Volkare's Quest" or gStates.gameScenario=="The War of Four" then
			local volkareGUID=gStates.volkareModel
			safeWaitFrames("Events",function()
				local volkareObj=getObjectFromGUID(volkareGUID)
				if volkareObj~=nil then volkareObj.addDecal({name="Volkare's Quest Guide", url="https://steamusercontent-a.akamaihd.net/ugc/1617311764022517042/4160839B27C5F84E3D4D860408AE19780E48AEC4/",
					position={1.6, 0.05, 1.4}, rotation={90, 180, 0}, scale={3.6/scale[1], 3.5/scale[3], 1}}) end
			end, 20)
		end
		--Setup owns Volkare's initial lock. Locking from onObjectSpawn races map construction because
		--the model is spawned/reloaded before the starting terrain exists beneath it.
		spawn_object.setRotation({0, 180, 0})
		cityLevelButtons(gStates.volkareModel, "Volkar")
	end

	--Update competitive-state skills from the canonical skill metadata.
	if skillTokens[spawn_object.guid]~=nil and skillTokens[spawn_object.guid].competitiveState==true then
		gStates.mageSkills[spawn_object.guid]={spawn_object.getPosition()[1], spawn_object.getPosition()[2], spawn_object.getPosition()[3]}
		if gStates.firstStarted==true then skillButtonActivate() else refreshHigherLevelSkillClaimButtons() end
	end
	if skillTokens[spawn_object.guid]~=nil and (skillTokens[spawn_object.guid].skillType=="Coop" or skillTokens[spawn_object.guid].skillType=="Comp") and coopCompSkillBoundaryActive()==true then safeWaitFrames("Events",function() refreshCoopCompSkillWarnings() end, 2) end
end

--Alter Fame board Values, Skill register, and Add icons when changing avatar **This script runs when exiting the game**
function __onObjectDestroy_raw(destroyedObj)
	if destroyedObj==nil or eventsExitTeardown() then return end
	-- A TTS destroy event can provide userdata whose underlying Unity object is already gone.
	-- Read its GUID once, defensively; pass only the GUID to cleanup that does not need the object.
	local guidOK,destroyedGuid=pcall(function() return destroyedObj.guid end)
	if not guidOK or type(destroyedGuid)~="string" or destroyedGuid=="" then return end
	protectedDestroyEvidence.observe()
	protectedDestroyEvidence.recordObject(destroyedGuid,destroyedObj)
	-- Combat cleanup refreshes target buttons/lines. Run it after TTS finishes retiring the
	-- object, rather than recalculating while the dying object is still in physics/zone lists.
	safeWaitFrames("Events",function() attackAssignmentsClearForObject(destroyedGuid) end,1)
	protectedTurnOrderTokenRecord(destroyedGuid,"onObjectDestroy",destroyedObj)
    -- A deliberately destroyed Unit must not leave old activation and Ready
    -- links behind. Do not erase its Command's spent state until a NEW Unit
    -- is recruited into that capacity.
    -- A destroy callback can fire before the card registry finishes loading.
    -- Keep GUID-based cleanup working even when this optional lookup is unavailable.
    local destroyedData=destroyedGuid~=nil and type(gameCards)=="table" and gameCards[destroyedGuid] or nil
    if destroyedData~=nil and (destroyedData.cardType=="Regular Unit"
        or destroyedData.cardType=="Elite Unit") and resourceUnitsRetireUnit~=nil then
        resourceUnitsRetireUnit(destroyedGuid)
    end
	protectedObjectDestroyAudit(destroyedGuid)
	if runtimeMapContainsGUID(destroyedGuid)==true then
		if terrainTiles[destroyedGuid]~=nil then runtimeMapInvalidateTerrain() else runtimeMapInvalidateObjects() end
	end
	-- This callback can receive an object already flagged for destruction.
	-- Avoid reading its .type: use the slower, guarded marker classification.
	local destroyMetadata={destroying=true}
	if mapTokenNeedsArrangement~=nil then
		-- Even classification can cross the native-object boundary. Map release is best-effort:
		-- a destroyed object must not prevent the remaining GUID-based cleanup from running.
		local classified,needsArrangement=pcall(mapTokenNeedsArrangement,destroyedObj,destroyMetadata)
		if classified and needsArrangement==true then
			-- MapTokens.lua declares (obj, metadata); the second argument enables safe access during destruction.
			---@diagnostic disable-next-line: redundant-parameter
			local released,reason=pcall(mapTokenReleaseObject,destroyedObj,destroyMetadata)
			if not released then log("Destroyed map token release failed ["..destroyedGuid.."]: "..tostring(reason)) end
		elseif not classified then
			log("Destroyed map token classification failed ["..destroyedGuid.."]: "..tostring(needsArrangement))
		end
	end
	local questScorePlayer=apocalypseQuestScoreMarkerPlayerIndex(destroyedGuid)
	if questScorePlayer~=nil then
		if apocalypseQuestScoresRequired()==true then
			broadcastToAll("{en}This scenario can't be run without Quest Scores.{it}Questo scenario richiede il Punteggio Missioni.{ru}Этот сценарий нельзя запустить без очков заданий.{zh-tw}此劇本必須啟用任務分數。{zh-cn}此剧本必须启用任务分数。{ko}이 시나리오는 퀘스트 점수 없이 진행할 수 없습니다.{es}Este escenario no puede jugarse sin Puntuación de Misiones.{fr}Ce scénario ne peut pas être joué sans Scores de Quête.{pt-br}Este cenário não pode ser jogado sem Pontuação de Missões.{de}Dieses Szenario kann nicht ohne Quest-Punkte gespielt werden.",{1,1,0.5})
			safeWaitFrames("Events",function() apocalypseQuestRestoreScoreMarker(questScorePlayer,false) end,1)
		elseif gStates.apocalypseQuestScoringDisabled~=true then
			if gStates.apocalypseQuestScoringChoiceLocked==true then
				safeWaitFrames("Events",function() apocalypseQuestRestoreScoreMarker(questScorePlayer,false) end,1)
			else
				apocalypseQuestDisableScoring()
			end
		end
	end
	if destroyedGuid~=nil then
		avatarButtonXmlState[destroyedGuid]=nil
		local puppetPickup=puppetMasterPickup[destroyedGuid]
		if puppetMasterUndoFreshClaim(destroyedGuid,puppetPickup~=nil and puppetPickup.color or nil)~=true then
			if gStates.puppetMasterPuppets~=nil and gStates.puppetMasterPuppets[destroyedGuid]~=nil then
				gStates.puppetMasterPuppets[destroyedGuid]=nil
				if gStates.monsterPerks~=nil then gStates.monsterPerks[destroyedGuid]=nil end
			end
			puppetMasterPickup[destroyedGuid]=nil
		end

		-- During startup or after a failed load, the saved Skill registry may not exist yet.
		-- Do not let a routine destruction turn into a second Lua error.
		if type(gStates)=="table" and type(gStates.mageSkills)=="table"
			and gStates.mageSkills[destroyedGuid]~=nil and getObjectFromGUID(destroyedGuid)==nil then
			gStates.mageSkills[destroyedGuid]=nil
		end
	end

	--Check if a shield has been removed
	-- Pursuit identification reads GM Notes, which may already be inaccessible.
	-- The saved GUID registry can still be cleared without invoking object methods.
	local pursuitRecord=destroyedGuid~=nil and gStates.volkarePursuitShields~=nil
		and gStates.volkarePursuitShields[destroyedGuid] or nil
	local pursuitOK,destroyedPursuit=pcall(volkarePursuitShieldRegistered,destroyedObj)
	if destroyedGuid~=nil and gStates.volkarePursuitShields~=nil
		and (pursuitRecord~=nil or (pursuitOK and destroyedPursuit==true)) then
		gStates.volkarePursuitShields[destroyedGuid]=nil
	end
	-- TTS may deliver an already-expired object. The GUID above remains usable, but
	-- method calls on the destroyed object may fail even when it is non-nil.
	local metadataOK,needsShieldCleanup=pcall(function()
		local objectID=scriptObjectId(destroyedObj)
		return isShieldObject(destroyedObj) or destroyedObj.getGMNotes()=="Burned Monastery"
			or objectID=="Secret Dungeon" or objectID=="Secret Tomb"
	end)
	if metadataOK and needsShieldCleanup==true then
		local cleanupOK,reason=pcall(shieldLocation,destroyedObj,{guid=mapArea},"remove")
		if not cleanupOK then
			log("Destroyed shield/site cleanup skipped ["..tostring(destroyedGuid).."]: "..tostring(reason))
		end
	end
end

--Plays pugs for terrain tiles, Disables end turn button, Reduces monastery offer
local skillOfferEntrySerial={}--Per-object pass-through guard for the Skill Offer zone.
dieRollEnterPause=nil
workingOnTerrain={}
local shieldLocationWait={}--Per-object debounce so simultaneous shield/site moves cannot cancel each other.
masterOfChaosWait=nil

local function scheduleShieldLocation(obj, zone, status)
	local guid=obj~=nil and obj.guid or nil
	local zoneGUID=zone~=nil and zone.guid or nil
	if guid==nil or zoneGUID==nil then return end
	--Debounce churn within one zone, but do not let entering a new meaningful zone cancel the leave
	--bookkeeping for the previous one (for example moving a City Shield onto the map).
	local waitKey=guid.."|"..zoneGUID
	if shieldLocationWait[waitKey]~=nil then Wait.stop(shieldLocationWait[waitKey]) end
	shieldLocationWait[waitKey]=safeWaitFrames("Events",function()
		shieldLocationWait[waitKey]=nil
		local liveObj=getObjectFromGUID(guid)
		local liveZone=getObjectFromGUID(zoneGUID)
		if liveObj==nil or liveZone==nil then return end
		shieldLocation(liveObj, liveZone, status)
		mainUIUpdate(status=="enter" and "Shield Dropped" or "Shield Removed")
		if status=="enter" and apocalypseQuestsUsed()==true then apocalypseQuestRefreshOfferButtons() end
	end,2)
end

local function mapMarkerTrackingZone(zoneGUID)
	return zoneGUID==mapArea or zoneGUID==GUID.zone.blueCity or zoneGUID==GUID.zone.redCity or
		zoneGUID==GUID.zone.greenCity or zoneGUID==GUID.zone.whiteCity or zoneGUID==volkare.discZone or
		zoneGUID==darkCrusader.discZone or zoneGUID==elementalist.discZone
end
local function zoneEventContext(zone, obj)
	if zone==nil or obj==nil then return nil end
	-- A disappearing Deck (or a game quitting to the menu) can deliver an
	-- onObjectLeaveZone event whose Lua userdata is non-nil but already expired.
	-- Property reads on that userdata can raise a Unity object-reference error.
	local readable,zoneGUID,objGUID,objType=pcall(function()
		return zone.guid,obj.guid,obj.type
	end)
	if not readable or type(zoneGUID)~="string" or type(objGUID)~="string" then return nil end
	local zoneInfo=playerZoneLookup[zoneGUID]
	return {
		zone=zone,
		obj=obj,
		zoneGUID=zoneGUID,
		objGUID=objGUID,
		zoneInfo=zoneInfo,
		objType=objType,
		isMap=zoneGUID==mapArea,
		playerZoneKind=zoneInfo~=nil and zoneInfo.kind or nil
	}
end

local function zoneEventObjectName(ctx)
	if ctx.objName==nil then ctx.objName=scriptObjectId(ctx.obj) end
	return ctx.objName
end

local function zoneEventObjectNotes(ctx)
	if ctx.objNotes==nil then ctx.objNotes=ctx.obj.getGMNotes() end
	return ctx.objNotes
end

local function zoneObjectCanBeMapMarker(ctx)
	if ctx==nil or ctx.objGUID==nil then return false end
	if terrainTiles[ctx.objGUID]~=nil or monsterPugs[ctx.objGUID]~=nil then return false end
	local objType=ctx.objType
	return objType~="Card" and objType~="Deck" and objType~="Dice" and objType~="Bag" and objType~="Infinite_Bag"
end

local settledZoneEntrySerial={}
local settledZoneNextSerial=0
--Track only live map-zone boundary membership so deferred presentation work can validate an entry/exit
--without asking the scripting zone for its entire object list again.
local mapZoneMembership={}

local function settledZoneContainsGUID(zone,objGUID)
	if zone==nil or objGUID==nil then return false end
	--Map entry/exit is already cached on the hot zone boundary path. Reuse it here instead of scanning
	--the large map scripting zone after every deferred presentation callback.
	if zone.guid==mapArea then return mapZoneMembership[objGUID]==true end
	for _,candidate in ipairs(zone.getObjects()) do
		if candidate~=nil and candidate.guid==objGUID then return true end
	end
	return false
end

local function scheduleSettledZoneEntry(ctx,callback,channel,positionOnly)
	if ctx==nil or callback==nil then return end
	local zoneGUID=ctx.zoneGUID
	local objGUID=ctx.objGUID
	if zoneGUID==nil or objGUID==nil then return end
	local key=tostring(channel or "default").."|"..zoneGUID.."|"..objGUID
	settledZoneNextSerial=settledZoneNextSerial+1
	local serial=settledZoneNextSerial
	settledZoneEntrySerial[key]=serial
	local function dispatchSettled()
		if settledZoneEntrySerial[key]~=serial then return end
		settledZoneEntrySerial[key]=nil
		local liveZone=getObjectFromGUID(zoneGUID)
		local liveObj=getObjectFromGUID(objGUID)
		if liveZone==nil or liveObj==nil or settledZoneContainsGUID(liveZone,objGUID)~=true then return end
		local liveCtx=zoneEventContext(liveZone,liveObj)
		if liveCtx~=nil then callback(liveCtx) end
	end
	safeWaitCondition("Events.zoneSettle."..tostring(channel or "default"),dispatchSettled,function()
		if settledZoneEntrySerial[key]~=serial then return true end
		local liveObj=getObjectFromGUID(objGUID)
		if liveObj==nil then return true end
		if positionOnly==true then
			-- X/Z placement is meaningful after release, even while falling.
			-- Dice and scripted smooth movement remain deferred.
			return (liveObj.held_by_color==nil or liveObj.held_by_color=="")
				and liveObj.isSmoothMoving()==false
				and (liveObj.type~="Dice" or liveObj.resting==true)
		end
		return liveObj.resting==true and liveObj.isSmoothMoving()==false
	end,10,function()
		if settledZoneEntrySerial[key]~=serial then return end
		local liveObj=getObjectFromGUID(objGUID)
		-- Allow a harmless physics jitter, but never resolve a held or travelling token early.
		if liveObj==nil or (liveObj.held_by_color==nil and liveObj.isSmoothMoving()==false) then
			dispatchSettled()
		else
			settledZoneEntrySerial[key]=nil
			log("Zone entry did not settle ["..tostring(objGUID).."]")
		end
	end)
end

-- Invalidate settling callbacks as soon as an object leaves the zone that scheduled them.
-- Wait.condition cannot be cancelled individually, so its condition observes this serial map.
local function cancelSettledZoneEntries(zoneGUID,objGUID)
	if zoneGUID==nil or objGUID==nil then return end
	local suffix="|"..zoneGUID.."|"..objGUID
	for key in pairs(settledZoneEntrySerial) do
		if type(key)=="string" and key:sub(-#suffix)==suffix then
			settledZoneEntrySerial[key]=nil
		end
	end
end

local function handleZoneEnterPrelude(ctx)
	local zone=ctx.zone
	local obj=ctx.obj
	local zoneGUID=ctx.zoneGUID
	local objGUID=ctx.objGUID
	if ctx.isMap and terrainTiles[objGUID]==nil and mapTokenNeedsArrangement~=nil and mapTokenNeedsArrangement(obj,ctx)==true then
		--A held object will be handled once by onObjectDrop; retries here are only for scripted arrivals.
		if obj.held_by_color==nil then mapTokenScheduleObject(objGUID) end
	end
	if gStates.apocalypseDragonGroundCombat~=nil and apocalypseDragonGroundCombatToken~=nil then
		local active,headName,owner=apocalypseDragonGroundCombatToken(objGUID)
		if active==true and headName~="Control" and owner~=nil then safeWaitFrames("Events",function() apocalypseDragonRefreshGroundFameGain(owner) end,1) end
	end
	--A scripted Deed transfer may physically cross unrelated scripting zones. Only its destination Deed zone
	--is allowed to react while the card is travelling.
	if deedTransferState~=nil and deedTransferState.transit[objGUID]~=nil and zoneGUID~=deedTransferState.transit[objGUID] then return true end
	--Fractured Lands holds a new tile above the map scripting zone while it is being oriented.
	--Done only unlocks it. Its actual fall into this zone clears the orientation controls/state,
	--then continues through the ordinary terrain-entry handler below.
	if ctx.isMap and gStates.fracturedLandsOrientation~=nil and gStates.fracturedLandsOrientation.guid==objGUID then
		if obj.getLock()==true then return true end
		obj.clearButtons()
		obj.UI.setXmlTable({{}})
		gStates.fracturedLandsOrientation=nil
		explorePause=false
	end
	--A pending Steady Tempo may be picked up while the player is deciding. Rebuild its controls
	--when it returns to that player's play area, or accept a manual move to Deed/discard as resolution.
	if gStates.steadyTempoPending~=nil and gStates.steadyTempoPending[objGUID]~=nil and isSteadyTempoGUID(objGUID)==true then
		local seatPos=gStates.steadyTempoPending[objGUID]
		if zoneGUID==playerPlayAreas[seatPos] then safeWaitFrames("Events",function() steadyTempoRefreshCard(objGUID) end, 2)
		elseif zoneGUID==deedDeckZones[seatPos] or zoneGUID==deedDeckDiscardZones[seatPos] then steadyTempoClearPending(objGUID) end
	end
	--Meditation / Trance needs its object UI as soon as the played card reaches a player area.
	if objGUID==meditationTranceCardGUID and ctx.playerZoneKind=="play" then
		safeWaitFrames("Events",function() refreshMeditationTrance() end, 2)
	end
	return false
end

local function handleStartedZoneEnterPrelude(ctx)
	local objGUID=ctx.objGUID
	if ctx.playerZoneKind=="play" and (gStates.apocalypseQuestUnderSiegeReady~=nil or skillTokens[objGUID]~=nil) then
		scheduleSettledZoneEntry(ctx,function(liveCtx)
			local liveGUID=liveCtx.objGUID
			if gStates.apocalypseQuestUnderSiegeReady~=nil then apocalypseQuestUnderSiegeCardPlayed(liveCtx.zone,liveCtx.obj) end
			local enteredSkill=skillTokens[liveGUID]
			if enteredSkill~=nil and liveCtx.zoneInfo~=nil and liveCtx.zoneInfo.kind=="play"
				and (zigguratPyramidSourceSpent==nil or not zigguratPyramidSourceSpent(liveGUID)) then
				local playerIndex=turnOrderIndexAtSeat(liveCtx.zoneInfo.seatPos)
				if playerIndex~=nil then
					tomeSkillEnteredPlay(liveGUID, playerIndex)
					if enteredSkill.skillType=="Coop" or enteredSkill.skillType=="Comp" then activateCoopCompSkill(liveGUID, playerIndex) end
				end
			end
		end,"started",true)
	end
end

local function handleTurnOrderZoneEnter(ctx)
	local obj=ctx.obj
	local zoneGUID=ctx.zoneGUID
	local objGUID=ctx.objGUID
	--Check if a turn marker has been flipped
	if zoneGUID==turnOrderArea then
		for c, d in pairs(turnOrder) do
			if objGUID==d.turnOrderTokenGUID then
				local turnOrderTokenGUID=objGUID
				safeWaitFrames("Events",function() safeWaitCondition("Events.turnOrderEnter",function()
					local turnOrderZone=getObjectFromGUID(turnOrderArea)
					if turnOrderZone==nil then return end
					local turnOrderTokens=turnOrderZone.getObjects()
					table.sort(turnOrderTokens, function (k1, k2) return k1.getPosition()[3]>k2.getPosition()[3] end)
					--check if all turn order tokens are present
					if #turnOrderTokens==gStates.playerCount+gStates.coop then
						local posOne=-19.4
						local inOrder=true
						--check turn order tokens fill from 1st to last position
						for a, b in ipairs(turnOrderTokens) do
							if b.getPosition()[3]>posOne-0.5 and b.getPosition()[3]<posOne+0.6 then
								posOne=posOne-1.4
								for c, d in pairs(turnOrder) do
									if b.guid==d.turnOrderTokenGUID then turnOrder[c].customSort=a break end
								end
							else
								inOrder=false break
							end
						end
						--update turnorder sequence to match token order
						if inOrder==true then
							if gStates.turnOrderHelpDismissed~=true then table.sort(turnOrder, function (k1, k2) return k1.customSort < k2.customSort end) end
							broadcastToAll("{en}Turn order updated{it}Ordine dei turni aggiornato{ru}Порядок хода обновлен{zh-tw}回合顺序更新了{zh-cn}回合顺序更新了{ko}라운드 순서가 업데이트되었습니다{es}Orden de giro actualizado{fr}Ordre de rotation mis à jour{pt-br}Ordem de Turno atualizada{de}Zugreihenfolge aktualisiert", {1,1,0.5})
							mainUIUpdate("Turn marker entered it's zone")
						end
					end
				end, function()
					local turnOrderToken=getObjectFromGUID(turnOrderTokenGUID)
					return turnOrderToken==nil or turnOrderToken.resting
				end) end, 2)
				break
			end
		end
	end

end

local function handleMapLocationZoneEnter(ctx)
	local zone=ctx.zone
	local obj=ctx.obj
	local zoneGUID=ctx.zoneGUID
	local objGUID=ctx.objGUID
		--Check if a shield, avatar, secret Dungeon, or Secret Tomb has been played to cities or board
	if mapMarkerTrackingZone(zoneGUID)==true then
		if monsterPugs[objGUID]~=nil then return end
		if zoneObjectCanBeMapMarker(ctx)~=true and mageKnightAvatarGUIDs[objGUID]~=true then return end
		local objectName=zoneEventObjectName(ctx)
		local objectNotes=zoneEventObjectNotes(ctx)
		if (isShieldObject(obj) or objectNotes=="Burned Monastery" or objectName=="Secret Dungeon" or objectName=="Secret Tomb") and obj.getLock()==false then
			scheduleShieldLocation(obj, zone, "enter")
		else
			if zoneGUID==GUID.zone.blueCity or zoneGUID==GUID.zone.redCity or zoneGUID==GUID.zone.greenCity or zoneGUID==GUID.zone.whiteCity or zoneGUID==volkare.discZone then
				--Record if avatar is dropped on city card
				for b, mageSearch in pairs(turnOrder) do
					if mageSearch.mage==objectName then
						local found=false
						if gStates.cityMonsterQty[cityScriptZones[zoneGUID].cityGUID]~=nil then
							for cityguid, monsters in pairs(gStates.cityMonsterQty[cityScriptZones[zoneGUID].cityGUID]) do
								if monsters=="alive" then found=true end
							end
						end
						if found==false then
							if zoneGUID~=volkare.discZone then
								broadcastToAll(joinLang({translateWord[mageSearch.mage], "{en} has entered the City.{it} è entrato nella Città.{ru} заходит в Город.{zh-tw}已经进入城市了{zh-cn}已经进入城市了{ko}: 도시에 입장했습니다.{es} ha entrado en la Ciudad.{fr} est entré dans la Ville.{pt-br} entrou na Cidade.{de} hat die Stadt betreten."}), positionToColor(b))
							else
								broadcastToAll(joinLang({translateWord[mageSearch.mage], "{en} has entered the Camp.{it} è entrato nell'Accampamento.{ru} заходит в Лагерь.{zh-tw}已经进入营地了{zh-cn}已经进入营地了{ko}: 볼케어 진영에 입장했습니다.{es} ha entrado en el Campamento.{fr} est entré dans le Camp.{pt-br} entrou no Acampamento.{de} hat das Lager betreten."}), positionToColor(b))
							end
						else
							if zoneGUID~=volkare.discZone then
								broadcastToAll(joinLang({translateWord[mageSearch.mage], "{en} is Assaulting the City.{it} sta Assaltando la Città.{ru} штурмует Город.{zh-tw}正在突袭城市{zh-cn}正在突袭城市{ko}: 도시를 강습합니다.{es} está Asaltando la Ciudad.{fr} est à l'assaut de la Ville.{pt-br} invadiu a Cidade.{de} greift die Stadt an."}), positionToColor(b))
							else
								broadcastToAll(joinLang({translateWord[mageSearch.mage], "{en} is Assaulting the Camp.{it} sta Assaltando l'Accampamento.{ru} штурмует Лагерь.{zh-tw}正在突袭营地{zh-cn}正在突袭营地{ko}: 볼케어 진영을 강습합니다.{es} está Asaltando el Campamento.{fr} est à l'assaut du Camp.{pt-br} invadiu o Acampamento.{de} greift das Lager an."}), positionToColor(b))
							end
						end
						break
					end
				end
			end
		end
		if isShieldObject(obj) then gStates.shieldsDropped[objGUID]=true end
	end

end

function refreshRampagerMapVisual(obj)
	if obj==nil or monsterPugs[obj.guid]==nil or (gStates.rampageAmbush~=true and gStates.rampagePursuit~=true) then return end
	local objGUID=obj.guid
	local existingButtons=obj.UI.getXmlTable() or {}
	local keptButtons={}
	local uiChanged=false
	for _, xmlParent in pairs(existingButtons) do
		if xmlParent.tag=="Image" then uiChanged=true else keptButtons[#keptButtons+1]=xmlParent end
	end
	existingButtons=keptButtons
	--Ambushing Circle
	if gStates.ambushingMonsters[objGUID]~=nil then
		uiChanged=true
		existingButtons[#existingButtons+1]={tag="Image", attributes={id="Ambush Circle", height=1100, width=1100,
			position="0 0 -1", rotation="0 0 0", image="Ambush Circle"}}
	end
	--pursuit Shield
	for mage1, monsters in pairs(gStates.pursuingMonsters) do
		if monsters[objGUID]~=nil then
			for _, mage2 in pairs(mageKnights) do
				if mage2.mage==mage1 then
					uiChanged=true
					existingButtons[#existingButtons+1]={tag="Image", attributes={id="Pursue Shield", height=90, width=90,
						position="0 0 -15", rotation="0 0 180", image="Shield Button "..mage1}}
					local pursuit=monsters[objGUID]
					if pursuit.stunned==true or pursuit.state=="Stunned" then existingButtons[#existingButtons+1]={tag="Image", attributes={id="Pursuit Stunned", height=110, width=110, position="0 0 -15", rotation="0 0 180", image=pursuitStunnedImageAsset}} end
				end
			end
		end
	end
	if uiChanged==true then
		if #existingButtons==0 then existingButtons={{}} end
		setTrackedMapObjectUI(obj,existingButtons)
	end
end

local transientMapDecalNames={WallFortified=true,NoUnits=true,OneUnit=true}
local function cleanupMapTransientDecals(obj)
	if obj==nil or obj.guid==gStates.volkareModel then return end
	local existingDecals=obj.getDecals() or {}
	local decalTable={}
	local decalsChanged=false
	for _, decalDetails in pairs(existingDecals) do
		--Remove only decals known to belong to a temporary combat context. Unknown/scenario decals
		--must survive map-zone churn (for example the persistent "Portal Closed" scenario marker).
		if transientMapDecalNames[decalDetails.name]==true then decalsChanged=true
		else decalTable[#decalTable+1]=decalDetails end
	end
	if decalsChanged==true then obj.setDecals(decalTable) end
end

local function handleMapVisualZoneEnterNow(ctx)
	local obj=ctx.obj
	local zoneGUID=ctx.zoneGUID
	local objGUID=ctx.objGUID
	--Map entry normally restores Rampager UI. Scripted deployment can register Ambush/Pursuit
	--state just after this event, so playRampagingTokens() also calls the same helper once registered.
	if zoneGUID==mapArea then
		refreshRampagerMapVisual(obj)
		cleanupMapTransientDecals(obj)
		--reset wallFortified
		if gStates.monsterPerks[objGUID]~=nil and gStates.monsterPerks[objGUID].wallFortified~=nil then gStates.monsterPerks[objGUID].wallFortified=nil end
	end

	--Add decals to monster tokens
	if (zoneGUID==mapArea or zoneGUID==GUID.zone.blueCity or zoneGUID==GUID.zone.redCity or zoneGUID==GUID.zone.greenCity or zoneGUID==GUID.zone.whiteCity) and gStates.monsterPlayLocation[objGUID]~=nil then
		--fortified
		if monsterPugs[objGUID]~=nil and monsterPugs[objGUID].unfortified==nil then
			local target=gStates.monsterPlayLocation[objGUID]
			local targetHex, _, terTile, monsterhexBearing=runtimeMapHexAtPosition(target)
			if targetHex~=nil and terTile~=nil and monsterhexBearing~=nil then
				--Add Fortified Site Icon
				if targetHex.feature=="mage tower" or targetHex.feature=="keep" then
					local found=false
					local existingDecals=obj.getDecals() or {}
					for _, decalDetails in pairs(existingDecals) do
						if decalDetails.name=="Fortified" then found=true break end
					end
					if found==false then
						obj.addDecal({name="Fortified", url="https://steamusercontent-a.akamaihd.net/ugc/15769941683634999180/45D8BF9859C1F2C026A3B40DA634B74286E2C3EB/", position={0.7, 0.15, -0.9}, rotation={90, 180, 0}, scale={0.72, 0.72, 1}})
						if gStates.monsterPerks[objGUID]==nil then gStates.monsterPerks[objGUID]={fortified=true} else gStates.monsterPerks[objGUID].fortified=true end
					end
				end
			end
		end
		--City Bonus
		cityBonusDecals(obj, obj)
		safeWaitFrames("Events",function() addAvatarButtons() end, 5)
	end
end

local function handleMapVisualZoneEnter(ctx)
	if ctx.zoneGUID~=mapArea then
		handleMapVisualZoneEnterNow(ctx)
		return
	end
	-- Temporary combat decals, Rampager overlays and city bonuses are all
	-- enemy-owned. Ordinary tiles, reference objects and other map entrants
	-- need no delayed UI/decal inspection at all.
	local guid=ctx.objGUID
	if monsterPugs[guid]==nil and gStates.monsterPlayLocation[guid]==nil and gStates.monsterPerks[guid]==nil then return end
	--Object UI/decal inspection crosses the TTS engine boundary and was visible as a hitch on the exact
	--map-zone entry frame. It is presentation-only, so defer it one frame and verify the object stayed in the map.
	local objGUID=ctx.objGUID
	safeWaitFrames("Events",function()
		local liveObj=getObjectFromGUID(objGUID)
		local liveZone=getObjectFromGUID(mapArea)
		if liveObj==nil or liveZone==nil or mapZoneMembership[objGUID]~=true then return end
		local liveCtx=zoneEventContext(liveZone,liveObj)
		if liveCtx~=nil then handleMapVisualZoneEnterNow(liveCtx) end
	end,1)
end

local function handleHandZoneEnter(ctx)
	local zoneGUID=ctx.zoneGUID
	local objGUID=ctx.objGUID
	local zoneInfo=ctx.zoneInfo
	local objType=ctx.objType
	--Day Tactic 4 hand bonus only changes when the current player's hand changes.
	if objType=="Card" and gStates.turnNumber>0 and turnOrder[gStates.turnNumber]~=nil and zoneGUID==handZones[turnOrder[gStates.turnNumber].seatPos] then scheduleTactic4HandBonusRefresh() end

	--Record Cards in hand as part of a players deed deck
	if objType=="Card" and zoneInfo~=nil and zoneInfo.kind=="hand" then
		scheduleSettledZoneEntry(ctx,function(liveCtx)
			resourceCardsReturnedToHand(liveCtx.obj,liveCtx.zoneInfo.seatPos)
			local handPlayerIndex=turnOrderIndexAtSeat(liveCtx.zoneInfo.seatPos)
			local cardType=gameCardType(liveCtx.obj)
			if handPlayerIndex~=nil and cardType~="Regular Unit" and cardType~="Elite Unit" then
				for b=1, #turnOrder, 1 do
					local found=false
					for cc=1, #turnOrder[b].deadDeckInventory, 1 do
						if liveCtx.objGUID==turnOrder[b].deadDeckInventory[cc] then table.remove(turnOrder[b].deadDeckInventory, cc) found=true break end
					end
					if found==true then break end
				end
				turnOrder[handPlayerIndex].deadDeckInventory[#turnOrder[handPlayerIndex].deadDeckInventory+1]=liveCtx.objGUID
				mainUIUpdate("Card Entered Hand")
			end
		end,"hand")
	end

end

local function handleClaimZoneEnter(ctx)
	local obj=ctx.obj
	local zoneGUID=ctx.zoneGUID
	local objGUID=ctx.objGUID
	--Offer cards can enter a broad zone while still moving toward their final row. Wait until the
	--card is resting before deciding whether it is a Unit, Monastery AA, normal AA, or Spell.
	if cardClaimingZones[zoneGUID]~=nil and ctx.objType=="Card" then
		local offerZoneGUID=zoneGUID
		local offerCardGUID=objGUID
		safeWaitCondition("Events.offerEnter",function()
			local offerZone=getObjectFromGUID(offerZoneGUID)
			local offerCard=getObjectFromGUID(offerCardGUID)
			if offerZone==nil or offerCard==nil then return end
			local stillInZone=false
			for _,zoneObj in pairs(offerZone.getObjects()) do
				if zoneObj.guid==offerCardGUID then stillInZone=true break end
			end
			if stillInZone~=true then return end
			local cardSource=offerClaimSource(offerZoneGUID,offerCard)
			if gameCards[offerCardGUID]==nil or cardSource==nil then return end
			--Remove card ownership if returned to an offer.
			for b=1,#turnOrder do
				local found=false
				for c=1,#turnOrder[b].deadDeckInventory do
					if offerCardGUID==turnOrder[b].deadDeckInventory[c] then table.remove(turnOrder[b].deadDeckInventory,c) found=true break end
				end
				if found==true then break end
			end
			if gStates.tacticShown==false and gStates.tacticRemove==false then
				offerCard.UI.setXmlTable({createClaimButton(offerCardGUID,cardSource)})
			end
			if cardSource=="unit" and refreshUnitOfferHighlights~=nil then refreshUnitOfferHighlights() end
		end,function()
			local offerCard=getObjectFromGUID(offerCardGUID)
			return offerCard==nil or offerCard.resting
		end)
	end

	--protect skill zone from passing through objects
	if zoneGUID==GUID.zone.skillOffer then
		local serial=(skillOfferEntrySerial[objGUID] or 0)+1
		skillOfferEntrySerial[objGUID]=serial
		safeWaitFrames("Events",function()
			if skillOfferEntrySerial[objGUID]==serial then skillOfferEntrySerial[objGUID]=nil end
		end,50)
	end

	--A tactic returned to its slot only needs its own claim button restored. Wait until the card
	--has settled so a card merely crossing the zone cannot acquire a claim button mid-move.
	local tacticSource=tacticClaimingZones[zoneGUID]
	if tacticSource~=nil and isTacticCard(obj) then
		local tacticZoneGUID=zoneGUID
		local tacticCardGUID=objGUID
		safeWaitCondition("Events.tacticEnter",function()
			local tacticZone=getObjectFromGUID(tacticZoneGUID)
			local tacticCardObj=getObjectFromGUID(tacticCardGUID)
			if tacticZone==nil or tacticCardObj==nil then return end
			local stillInZone=false
			for _,zoneObj in pairs(tacticZone.getObjects()) do
				if zoneObj.guid==tacticCardGUID then stillInZone=true break end
			end
			if stillInZone~=true then return end
			if gStates.tacticShown==true then
				if turnOrder[gStates.turnNumber].mage~=gStates.positionMageKnight[5] then
					tacticCardObj.UI.setXmlTable({createClaimButton(tacticCardGUID,tacticSource)})
				end
			elseif gStates.tacticRemove==true and gStates.discardTactics~=2 then
				tacticCardObj.UI.setXmlTable({createClaimButton(tacticCardGUID,"removeTactic"..tacticSource:sub(7,8))})
			end
		end,function()
			local tacticCardObj=getObjectFromGUID(tacticCardGUID)
			return tacticCardObj==nil or tacticCardObj.resting
		end)
	end

end

-- Avoid spawning a 10-second physics watcher for ordinary played cards,
-- crystals and scenery when the only required reactions ran on entry.
local function playerBoardSettledEntryNeeded(ctx)
    local info=ctx.zoneInfo
    if info==nil then return true end
    local guid=ctx.objGUID
    local card=gameCards[guid]
    local enemy=monsterPugs[guid]~=nil
    local ruinDefender=gStates.ruinMonsters~=nil and gStates.ruinMonsters[guid]~=nil
    local avatar=mageKnightAvatarGUIDs[guid]==true
    if info.kind=="play" then
        return enemy or ruinDefender or avatar
            or (card~=nil and card.half~=nil)
            or guid==GUID.card.bannerOfCommandToken
            or guid==GUID.skill.masterOfChaos
    elseif info.kind=="unit" then
        return ctx.objType=="Card" or ctx.objType=="Deck"
            or enemy or ruinDefender or avatar
            or unitLayoutIsCommand(ctx.obj) or unitLayoutIsWound(ctx.obj)
    elseif info.kind=="crystal" then
        return ruinDefender or avatar or (ctx.objType~="Dice"
            and scriptObjectId(ctx.obj):sub(-6)=="Potion")
    end
    return true
end

local function handlePlayerBoardZoneEnter(ctx)
	local zoneInfo=ctx.zoneInfo
	if ctx.settledPlayerZoneEntry~=true and zoneInfo~=nil and (zoneInfo.kind=="play" or zoneInfo.kind=="unit" or zoneInfo.kind=="crystal") then
		--Play-area UI only depends on zone membership, not the object's final transform. Update it as
		--soon as TTS reports entry; keep position-sensitive player-board effects on the settled path.
		if zoneInfo.kind=="play" then
			playerBoardPlayAreaZoneEnterImmediate(ctx)
			-- Mana crystals have no settled player-board work after their visual
			-- effect was moved to the immediate path. The Resource Tracker has its
			-- own settle check when its open calculations need the final position.
			if isManaTokenFigurine(ctx.obj) then return false end
		elseif zoneInfo.kind=="unit" then
			playAreaScaleApplyObject(zoneInfo.seatPos,ctx.obj)
			schedulePlayAreaScale(zoneInfo.seatPos)
		end
        if playerBoardSettledEntryNeeded(ctx) then
            scheduleSettledZoneEntry(ctx,function(liveCtx)
                liveCtx.settledPlayerZoneEntry=true
                playerBoardZoneEnterSettled(liveCtx)
            end,"playerBoard",ctx.objType~="Deck"
                and ctx.objType~="Dice"
                and zoneInfo.kind~="crystal"
                and ctx.objGUID~=GUID.card.bannerOfCommandToken
                and ctx.objGUID~=GUID.skill.masterOfChaos
                and not (gameCards[ctx.objGUID]~=nil
                    and gameCards[ctx.objGUID].half~=nil))
        end
		return false
	end
	return playerBoardZoneEnterSettled(ctx)
end

local function handlePreGameZoneEnter(ctx)
	local zoneInfo=ctx.zoneInfo
	--Update Mage Level Boards before the game starts.
	if gStates.mageKnightLevels==true then
		if zoneInfo~=nil and (zoneInfo.kind=="play" or zoneInfo.kind=="unit" or zoneInfo.kind=="crystal") then refreshHigherLevelSetupUI() end
	end
end

local function manaSourceDiceResting()
    local manaZone=getObjectFromGUID(GUID.zone.mana)
    if manaZone==nil then return true end
    for _,manaDie in pairs(manaZone.getObjects()) do
        if manaDie.type=="Dice" and manaDie.resting==false then return false end
    end
    return true
end

local function handleManaZoneEnter(ctx)
    -- Mirror dice in the Source, and correct the initial black/gold mix.
    if ctx.zoneGUID~=GUID.zone.mana or ctx.objType~="Dice" then return end
    if dieRollEnterPause~=nil then Wait.stop(dieRollEnterPause) end

    local function finish()
        dieRollEnterPause=nil
        local safe=true
        if gStates.tacticRemove==true or gStates.tacticShown==true or gStates.firstStarted~=true then
            local bad={}
            local manaZone=getObjectFromGUID(GUID.zone.mana)
            for _,manaDie in pairs(manaZone~=nil and manaZone.getObjects() or {}) do
                if manaDie.type=="Dice" and (manaDie.getRotationValue()=="Black Mana" or manaDie.getRotationValue()=="Gold Mana") then
                    bad[#bad+1]=manaDie
                end
            end
            local diceNeeded=tonumber(gStates.diceNeeded)
            if (diceNeeded~=nil and #bad>diceNeeded/2) or (gStates.startAtNight==true and gStates.currentRound==1) then
                for _,badManaDie in pairs(bad) do badManaDie.randomize() end
                pulseSourceRandomizeFences()
                if #bad>0 then safe=false end
            end
        end
        if gStates.firstStarted==true and safe==true then
            mirrorSourceUpdate("dice entered zone")
        end
    end

    -- Condition predicates run every frame. Give a stubbornly unsettled die
    -- a finite window, then stop polling. A later Source move/randomize will
    -- perform the next authoritative refresh rather than reading a rolling face.
    dieRollEnterPause=safeWaitCondition("Events.manaEnter",finish,manaSourceDiceResting,10,function()
        dieRollEnterPause=nil
        if manaSourceDiceResting() then finish()
        else log("Mana Source settle timeout: postponed mirror refresh until the next dice event.") end
    end)
end

-- Keep offer highlights in sync with enemy arrivals/removals even when
-- Resource Tracker scanning is disabled. Wait a frame for zone membership.
local function refreshUnitOfferForEnemyZoneChange(ctx)
    local info=ctx.zoneInfo
    if gStates.firstStarted~=true or info==nil
        or (info.kind~="play" and info.kind~="unit")
        or monsterPugs[ctx.objGUID]==nil then return end
    local current=turnOrder~=nil and turnOrder[gStates.turnNumber] or nil
    if current==nil or info.seatPos~=current.seatPos then return end
    safeWaitFrames("Events",function()
        if refreshUnitOfferHighlights~=nil then refreshUnitOfferHighlights() end
    end,1)
end

function __onObjectEnterZone_raw(zone, obj)
	-- onObjectDestroy has already confirmed table teardown; ignore later zone churn.
	if gameExitTeardown then return end
	local ctx=zoneEventContext(zone,obj)
	if ctx==nil then return end
	if ctx.isMap then
		mapZoneMembership[ctx.objGUID]=true
		if terrainTiles[ctx.objGUID]~=nil then runtimeMapInvalidateTerrain() else runtimeMapInvalidateObjects() end
	end
	if handleZoneEnterPrelude(ctx)==true then return end
    if gameCards[ctx.objGUID]~=nil and (gameCards[ctx.objGUID].resourceKey=="magicTalent" or gameCards[ctx.objGUID].resourceKey=="bloodOfAncients" or ctx.objGUID=="085e68") and ctx.playerZoneKind=="play" then
        magicTalentScheduleCheck()
    end
    if ctx.objGUID=="2eb8e8" and ctx.playerZoneKind=="play" then
        local seat=ctx.zoneInfo~=nil and ctx.zoneInfo.seatPos or nil
        if seat~=nil then
            safeWaitCondition("Events.CallOffer",function()
                callOfferSpellEntered(ctx.objGUID,seat)
            end,function()
                local spell=getObjectFromGUID("2eb8e8")
                return spell==nil or ((spell.held_by_color==nil or spell.held_by_color=="")
                    and spell.isSmoothMoving()==false)
            end,8)
        end
    end
    if gStates.firstStarted==true then resourceCardsZoneEntered(ctx) end
    refreshUnitOfferForEnemyZoneChange(ctx)
	if gStates.firstStarted==true then
		handleStartedZoneEnterPrelude(ctx)
		handleTurnOrderZoneEnter(ctx)
		if mapHandleTerrainZoneEnter(ctx)==true then return end
		handleMapLocationZoneEnter(ctx)
		handleMapVisualZoneEnter(ctx)
		handleHandZoneEnter(ctx)
		handleClaimZoneEnter(ctx)
		if handlePlayerBoardZoneEnter(ctx)==true then return end
	else
		handlePreGameZoneEnter(ctx)
	end
	handleManaZoneEnter(ctx)
end

--Undo a monastery & re-enable end turn button
dieRollExitPause=nil
local function handleZoneLeavePrelude(ctx)
	local zoneGUID=ctx.zoneGUID
	local objGUID=ctx.objGUID
	if apocalypseDragonGroundCombatToken~=nil then
		local active,headName,owner=apocalypseDragonGroundCombatToken(objGUID)
		if active==true and headName~="Control" and owner~=nil then safeWaitFrames("Events",function() apocalypseDragonRefreshGroundFameGain(owner) end,1) end
	end
	--Ignore unrelated zone exits caused solely by a scripted Deed transfer crossing the table.
	if deedTransferState~=nil and deedTransferState.transit[objGUID]~=nil and zoneGUID~=deedTransferState.transit[objGUID] then return true end
	return false
end


local function handleClaimZoneLeave(ctx)
	local zone=ctx.zone
	local obj=ctx.obj
	--Remove offer claim buttons from actual offer cards only. The resizable deed-offer zone can
	--briefly sweep over the AA/Spell source Decks while its boundary moves; clearing a Deck here
	--would erase the persistent resize controls/table labels hosted on the Spell source.
	if obj.type=="Card" and offerClaimSource(zone.guid,obj)~=nil
        and (magicTalentReservedCard==nil or not magicTalentReservedCard(obj.guid))
        and (trainingOfferReservedCard==nil or not trainingOfferReservedCard(obj.guid)) then
        obj.UI.setXml("")
    end

	if zone.guid==GUID.zone.unitOffer and refreshUnitOfferHighlights~=nil then
		refreshUnitOfferHighlights()
	end

	--Remove tactic claim buttons
	if tacticClaimingZones[zone.guid]~=nil then obj.UI.setXmlTable({{}}) end

	--Remove Skill claim buttons
	if zone.guid==GUID.zone.skillOffer and skillOfferEntrySerial[obj.guid]==nil and gStates.mageSkills[obj.guid]~=nil then
		for skillGUID, _ in pairs(gStates.mageSkills) do
			local skillObj=getObjectFromGUID(skillGUID)
			if skillObj~=nil then skillObj.UI.setXmlTable({{}}) end
		end
	end
end

local function handleMapZoneLeave(ctx)
	local zone=ctx.zone
	local obj=ctx.obj
	local objGUID=ctx.objGUID

	if zone.guid==mapArea then
		--Decal reads and Object-UI writes are presentation cleanup. Move them off the boundary frame;
		--if the object immediately re-enters the map, leave its newly-restored presentation alone.
		safeWaitFrames("Events",function()
			local liveObj=getObjectFromGUID(objGUID)
			if liveObj==nil or mapZoneMembership[objGUID]==true then return end
			cleanupMapTransientDecals(liveObj)
			if objGUID~=volkare.model and objGUID~=elementalist.terrainHex and objGUID~=darkCrusader.terrainHex then
				clearMapObjectUIOnExit(liveObj)
			end
		end,1)
	end

	--Check if a shield/site marker has been removed. Known cards/decks/dice/terrain/enemies skip
	--Name/GM Notes entirely; only marker-like objects cross those TTS properties.
	if mapMarkerTrackingZone(zone.guid)==true and zoneObjectCanBeMapMarker(ctx)==true and obj.getLock()==false then
		local objectName=zoneEventObjectName(ctx)
		local marker=isShieldObject(obj)
		if zone.guid==mapArea then
			marker=marker or objectName=="Secret Dungeon" or objectName=="Secret Tomb"
			if marker~=true then marker=zoneEventObjectNotes(ctx)=="Burned Monastery" end
		end
		if marker==true then scheduleShieldLocation(obj, zone, "remove") end
	end

	--Remove the red placement warning when lifting a tile, respecting the No Tint toggle.
	if zone.guid==mapArea and terrainTiles[objGUID]~=nil then
		if startingMapSetup==true then
			if gStates.startAtNight==true then obj.setColorTint({r=0.6, g=0.6, b=0.6}) else obj.setColorTint({r=1.0, g=1.0, b=1.0}) end
		elseif gStates.nightTint==true then
			obj.setColorTint({r=0.6, g=0.6, b=0.6})
		else
			obj.setColorTint({r=1.0, g=1.0, b=1.0})
		end
	end
end

local function handleManaZoneLeave(ctx)
	local zone=ctx.zone
	local obj=ctx.obj
	--updata Mirrored source
	if zone.guid==GUID.zone.mana and obj.type=="Dice" then
		-- Direct use of the real Source bypasses the mirrored-die handler.
		if manaSourceMarkDieUsedForCurrentTurn~=nil then
			manaSourceMarkDieUsedForCurrentTurn(obj.guid)
		end
		if dieRollEnterPause~=nil then Wait.stop(dieRollEnterPause) end
		dieRollEnterPause=safeWaitTime("Events",function()
			mirrorSourceUpdate("object left zone")
		end, 0.5)
	end
end

local function handlePreGameZoneLeave(ctx)
	local zoneInfo=ctx.zoneInfo
	--Update Mage Level Boards before the game starts.
	if gStates.mageKnightLevels==true and zoneInfo~=nil and (zoneInfo.kind=="play" or zoneInfo.kind=="unit" or zoneInfo.kind=="crystal") then
		refreshHigherLevelSetupUI()
	end
end

function __onObjectLeaveZone_raw(zone, obj)
	-- Check the cached teardown flag only: scanning table anchors on every zone
	-- event would be unnecessarily expensive during normal gameplay.
	if gameExitTeardown then return end
	local ctx=zoneEventContext(zone,obj)
	if ctx==nil then return end
	if ctx.isMap then
		mapZoneMembership[ctx.objGUID]=nil
		if terrainTiles[ctx.objGUID]~=nil then runtimeMapInvalidateTerrain() else runtimeMapInvalidateObjects() end
	end
	-- No player is moving these during shutdown: TTS is dismantling the table.
	-- Disposed objects and zones must not trigger gameplay/offer/UI side effects.
	-- Do not use deletion counts or skip live zone exits, which also occur at setup.
	local valid,disposed=pcall(function()
		return (zone.isDestroyed~=nil and zone.isDestroyed()==true)
			or (obj.isDestroyed~=nil and obj.isDestroyed()==true)
	end)
	if not valid or disposed then return end
    if ctx.objGUID=="2eb8e8" and ctx.playerZoneKind=="play" then
        callOfferSpellLeft(ctx.objGUID,ctx.zoneInfo~=nil and ctx.zoneInfo.seatPos or nil)
    end
    if gameCards[ctx.objGUID]~=nil and (gameCards[ctx.objGUID].resourceKey=="training" or gameCards[ctx.objGUID].resourceKey=="artifactBookOfWisdom") and ctx.playerZoneKind=="play" then
        trainingOfferScheduleCardCheck()
    end
    if gameCards[ctx.objGUID]~=nil and (gameCards[ctx.objGUID].resourceKey=="magicTalent" or gameCards[ctx.objGUID].resourceKey=="bloodOfAncients" or ctx.objGUID=="085e68") and ctx.playerZoneKind=="play" then
        magicTalentScheduleCheck()
    end
    if ctx.objType=="Card" and ctx.zoneInfo~=nil and ctx.zoneInfo.kind=="hand" then
        trainingOfferHandLeft(ctx.objGUID,ctx.zoneInfo.seatPos)
        magicTalentHandLeft(ctx.objGUID,ctx.zoneInfo.seatPos)
    end
	cancelSettledZoneEntries(ctx.zoneGUID,ctx.objGUID)
	if handleZoneLeavePrelude(ctx)==true then return end
    if gStates.firstStarted==true then resourceCardsZoneLeft(ctx) end
    refreshUnitOfferForEnemyZoneChange(ctx)
	if gStates.firstStarted==true then
		playerBoardZoneLeave(ctx)
		handleClaimZoneLeave(ctx)
		handleMapZoneLeave(ctx)
		handleManaZoneLeave(ctx)
	else
		handlePreGameZoneLeave(ctx)
	end
end

--dice changed or added to mirrored source.
function __onObjectCollisionEnter_raw(registered_object, info)
	if (info==nil or info.collision_object.type==nil) then return end
	if info.collision_object.type=="Dice" then diceResting(info.collision_object, "enter") end
end

--dice removed from mirrored source
function __onObjectCollisionExit_raw(registered_object, info)
	if (info==nil or info.collision_object.type==nil) then return end
	if info.collision_object.type=="Dice" then
		--Return forgotten Mana steal dice.
		if registered_object.guid=="fbd7fd" then
			info.collision_object.setPosition({-12.5+(math.random()*7), 1.5 , -24.0+(math.random()*3.5)})
			return
		end

		--Mirror Source update
		diceResting(info.collision_object, "exit")
	end
end

--Container Shuffling, Image Updating and size changing
local shuffleOnContainerEnter=nil
local function containerShufflesOnEntry(guid)
	if shuffleOnContainerEnter==nil then
		shuffleOnContainerEnter={}
		local shuffleGUIDs={
			GUID.bag.skill.arythea,GUID.bag.skill.goldyx,GUID.bag.skill.norowas,GUID.bag.skill.tovak,
			GUID.bag.skill.krang,GUID.bag.skill.braevalar,GUID.bag.skill.ymirgh,GUID.bag.skill.wolfhawk,
			GUID.bag.skill.jormund,"8c8a04","46f93a",GUID.bag.terrain.leftCity,GUID.bag.terrain.leftCore,
			GUID.bag.terrain.leftCountry,GUID.bag.allSkills,"8929f0","3e1fdf",GUID.bag.skill.malek,
			GUID.bag.skill.zirtae,GUID.bag.skill.coral
		}
		for _, bagGUID in pairs(shuffleGUIDs) do if bagGUID~=nil then shuffleOnContainerEnter[bagGUID]=true end end
	end
	return shuffleOnContainerEnter[guid]==true
end

function __onObjectEnterContainer_raw(bag, obj)
	if obj~=nil then protectedTurnOrderTokenRecord(obj.guid,
		"Entered container="..tostring(bag and bag.guid),obj) end
	attackAssignmentsClearForObject(obj)
	if obj~=nil and runtimeMapContainsGUID(obj.guid)==true then
		if terrainTiles[obj.guid]~=nil then runtimeMapInvalidateTerrain() else runtimeMapInvalidateObjects() end
	end
	if obj~=nil and mapTokenNeedsArrangement~=nil and mapTokenNeedsArrangement(obj)==true then mapTokenReleaseObject(obj) end
    -- Manual permanent deed removal has the same ownership consequence
    -- as linked throws and Artifact breaks. Time Bending is only stored
    -- in Trash until round end, so its owner must remain recorded.
    if bag~=nil and obj~=nil and bag.guid==trashCan and obj.type=="Card"
        and gStates.firstStarted==true then
        local data=gameCards[obj.guid]
        local temporary=gStates.timeBendingRemovedSeat~=nil
            and obj.guid==(gStates.timeBendingRemovedGUID or timeBendingGUID)
        if not temporary and ((data~=nil and data.full==nil
            and (data.cardType=="Starting" or data.cardType=="Advanced Action"
                or data.cardType=="Spell" or data.cardType=="Artifact"))
            or obj.getGMNotes()=="Wound") then
            deedInventoryForgetCard(obj.guid)
        end
    end
    -- Manual Unit disband is just as meaningful as the scripted full-board
    -- replacement. Retire its activation/Ready history, but keep the Command
    -- token spent until a different Unit actually claims its old slot.
    if bag~=nil and obj~=nil and bag.guid==trashCan then
        local data=gameCards~=nil and gameCards[obj.guid] or nil
        if data~=nil and (data.cardType=="Regular Unit" or data.cardType=="Elite Unit")
            and resourceUnitsRetireUnit~=nil then
            resourceUnitsRetireUnit(obj.guid)
        end
    end
	--Putting a just-created Puppet in the Trash chest is the physical undo gesture for Puppet Master.
	if bag~=nil and obj~=nil and bag.guid==trashCan then
		local puppetPickup=puppetMasterPickup[obj.guid]
		puppetMasterUndoFreshClaim(obj.guid,puppetPickup~=nil and puppetPickup.color or nil)
	end
	if bag~=nil and obj~=nil and bag.guid==GUID.bag.apocalypseQuestTokens then
		if gStates.apocalypseQuestTokenGUIDs==nil or gStates.apocalypseQuestTokenInBag==nil then apocalypseQuestTokenBagSetup() end
		if gStates.apocalypseQuestTokenGUIDs[obj.guid]==true then
			gStates.apocalypseQuestTokenInBag[obj.guid]=true
			safeWaitFrames("Events",function() apocalypseQuestRefreshReminderCards() end,2)
		end
	end
	if obj~=nil and monsterPugs[obj.guid]~=nil and monsterPugs[obj.guid].pugType=="possessed" and gStates.apocalypsePossessedEnemyByToken~=nil then
		gStates.apocalypsePossessedEnemyByToken[obj.guid]=nil
	end
	if obj~=nil and isSteadyTempoGUID(obj.guid)==true and gStates.steadyTempoPending~=nil and gStates.steadyTempoPending[obj.guid]~=nil then steadyTempoClearPending(obj.guid) end
	meditationTranceContainerEnter(bag, obj)
	refreshTokenContainerPresentation(bag, obj, "enter")
	scheduleContainerDeckDescriptionRefresh(bag)
	scheduleContainerEndRoundStateRefresh(bag)

	--Shuffle bags whose contents are randomized whenever an object returns.
	local found=gStates.firstStarted==true and containerShufflesOnEntry(bag.guid)
	if found==true then bag.shuffle() end

	--removes location data from monster pugs
	if found==false then
		local fracturedRampagePos=nil
		if obj~=nil and gStates.rampagingMonsters[obj.guid]==true and gStates.monsterPlayLocation[obj.guid]~=nil then
			local p=gStates.monsterPlayLocation[obj.guid]
			fracturedRampagePos={p[1],p[2],p[3]}
		end
		if fracturedRampagePos~=nil then fracturedLandsTeleportRecordDefeatedRampager(fracturedRampagePos) end
		clearReturnedMonsterRuntimeState(obj.guid)
		if fracturedRampagePos~=nil then safeWaitFrames("Events",function() refreshFracturedLandsTeleportHighlights() end, 1) end
	end
	if gStates.firstStarted==true then
		mainUIUpdate("Object entered container or formed Deck")
	end
end

local soloDescription={
							["3fba07"]="{en}Once a round (Except during combat):\n\nThrow away up to two Wound cards from your hand. (Put this skill token in your Play Area to activated it)\n\nNext turn only:\n\nYou may play a Wound card sideways for +3.{it}Una volta per round (fuori dal combattimento):\n\nElimina fino a due Ferite dalla mano. Metti il segnalino Abilità nell'Area di Gioco per attivarlo.\n\nSolo nel prossimo turno:\n\nPuoi giocare una Ferita di lato per +3.{ru}Один раз в раунд (не в битве):\n\nУдалите до двух карт раны с руки. (Положите навык в вашу игровую зону для активации эффекта)\n\nТолько в следующий ход:\n\nМожете сыграть карту раны боком, получив бонус +3.{zh-tw}每轮一次，非战斗中使用\n\n从手牌中去除最多两张创伤卡。将本技能标记放在桌子中央。\n\n仅下回合： 你可以横置打出一张创伤卡，效果+3{zh-cn}每轮一次，非战斗中使用\n\n从手牌中去除最多两张创伤卡。将本技能标记放在桌子中央。\n\n仅下回合： 你可以横置打出一张创伤卡，效果+3{ko}라운드에 한번, 전투에서 제외:\n\n손에 든 부상을 2개까지 제거한다. (스킬을 플레이 영역에 놓아 활성화)\n\n다음 차례에 한번,\n\n부상 하나를 다른 행동 카드처럼 가로로 시용해, +1 대신 +3을 받는다.{es}Una vez por Ronda (excepto durante el combate):\n\nTira hasta dos cartas de Herida de tu mano. (Pon esta ficha de habilidad en tu Área de juego para activarla)\n\nSólo en el próximo turno:\n\nPuedes jugar una carta de Herida de lado por +3.{fr}Une fois par Rounde (Sauf pendant le combat):\n\nJetez jusqu'à deux cartes Blessure de votre main. (Mettez ce jeton de compétence dans votre zone de jeu pour l'activer)\n\nTour suivant uniquement:\n\nVous pouvez jouer une carte Blessure latéralement pour +3.{pt-br}Uma vez por rodada (Exceto durante combate):\n\nJogue fora 2 cartas de ferimento da sua mão. (Coloque esta habilidade na sua área de jogo para ativá-la)\n\nPróximo turno turno apenas:\n\nVocê pode jogar uma carta de Ferimento de lado como +3.{de}Einmal pro Runde (außer im Kampf):\n\nWirf bis zu zwei Wundenkarten aus deiner Hand weg. (Lege dieses Fertigkeitsplättchen in deinen Spielbereich, um es zu aktivieren)\n\nNur im nächsten Zug:\n\nDu darfst eine Wundenkarte seitwärts für +3 ausspielen.",
							["4ac9f6"]="{en}Once a Round:\n\nReduce one attack of an enemy by 1. That enemy gains Cumbersome this turn. (Put this skill token in your Play Area to activated it)\n\nNext turn only:\n\nYou may reduce one attack of an enemy by 1. That enemy gains Cumbersome.{it}Una volta per round:\n\nRiduci di 1 un attacco nemico. Quel nemico ottiene Ingombrante per questo turno. Metti il segnalino Abilità nell'Area di Gioco per attivarlo.\n\nSolo nel prossimo turno:\n\nPuoi ridurre di 1 un attacco nemico. Quel nemico ottiene Ingombrante.{ru}Один раз в раунд:\n\nУменьшите значение одной Атаки врага на 1. Этот враг становится Неповоротливым до конца хода. (Положите навык в вашу игровую зону для активации эффекта)\n\nТолько в следующий ход:\n\nУменьшите значение одной Атаки врага на 1. Этот враг становится Неповоротливым до конца хода.{zh-tw}每轮一次：\n\n将敌人的一次攻击减少1。该敌人在本回合变得笨重（将此标记放在桌子中央以激活它）\n\n仅下一回合：\n\n您可以将敌人的一次攻击减少1。该敌人变得笨重。{zh-cn}每轮一次：\n\n将敌人的一次攻击减少1。该敌人在本回合变得笨重（将此标记放在桌子中央以激活它）\n\n仅下一回合：\n\n您可以将敌人的一次攻击减少1。该敌人变得笨重。{ko}라운드에 한번:\n\n적 공격 하나를 1 줄인다. 이번 차례에 그 적의 공격은 육중함을 얻는다.  (스킬을 플레이 영역에 놓아 활성화)\n\n다음 자기 차례에:\n\n적 공격 하나를 1 줄인다. 이번 차례에 그 적의 공격은 육중함을 얻는다.{es}Una vez por Ronda:\n\nReduce un ataque de un enemigo en 1. Ese enemigo gana Engorroso este turno. (Pon esta ficha de habilidad en tu área de juego para activarla)\n\nSolo en el próximo turno:\n\nPuedes reducir un ataque de un enemigo en 1. Ese enemigo se vuelve engorroso.{fr}Une fois par Rounde:\n\nRéduisez une attaque d'un ennemi de 1. Cet ennemi devient Encombrant ce tour-ci. (Mettez ce jeton de compétence dans votre zone de jeu pour l'activer)\n\nTour suivant uniquement:\n\nVous pouvez réduire une attaque d'un ennemi de 1. Cet ennemi devient Encombrant.{pt-br}Uma vez por Rodada:\n\nReduz um ataque de um inimigo em 1.Este inimigo ganha Corpulento este turno. (Coloque esta habilidade na sua área de jogo para ativá-la)\n\nPróximo Turno apenas:\n\nVocê pode reduzir um ataque de 1 inimigo em 1. Este inimigo ganha Corpulento.{de}Einmal pro Runde:\n\nReduziere einen Angriff eines Feindes um 1. Dieser Feind wird in diesem Zug schwerfällig. (Lege dieses Fertigkeitsplättchen in deinen Spielbereich, um es zu aktivieren)\n\nNur im nächsten Zug:\n\nDu kannst einen Angriff eines Gegners um 1 reduzieren. Dieser Gegner wird schwerfällig.",
							["3b3273"]="{en}Once a Round:\n\nYou may Reroll a mana die in the source. (Put this skill token in your Play Area to activated it)\n\nNext turn only:\n\nYou may use an extra die from the source. Also gain a crystal of the same color. You may decide whether to reroll that die or not at the end of your turn.{it}Una volta per round:\n\nPuoi ritirare un dado mana nella Fonte. Metti il segnalino Abilità nell'Area di Gioco per attivarlo.\n\nSolo nel prossimo turno:\n\nPuoi usare un dado aggiuntivo dalla Fonte e ottenere un cristallo dello stesso colore. A fine turno puoi decidere se ritirare quel dado.{ru}Один раз в раунд:\n\nМожете перебросить кубик маны в источнике. (Положите навык в вашу игровую зону для активации эффекта)\n\nТолько в следующий ход:\n\nМожете использовать дополнительный кубик маны основного цвета и взять кристалл этого цвета. Вы решаете, перебрасывать взятый кубик или нет.{zh-tw}每回合一次:\n\n你可以重掷来源中的一个法力骰子. (将此技能令牌放入你的游戏区域以激活它).\n\n仅限下一回合:\n\n你可以使用一个额外的法力骰子, 同时获得一个相同颜色的水晶. 在你的回合结束时, 你可以决定是否重掷该骰子.{zh-cn}每回合一次:\n\n你可以重掷来源中的一个法力骰子. (将此技能令牌放入你的游戏区域以激活它).\n\n仅限下一回合:\n\n你可以使用一个额外的法力骰子, 同时获得一个相同颜色的水晶. 在你的回合结束时, 你可以决定是否重掷该骰子.{ko}1라운드에 한 번:\n\n당신은 소스의 마나 주사위를 다시 굴릴 수 있습니다. (이 스킬 토큰을 자신의 플레이 영역에 놓아 활성화합니다).\n\n다음 턴에만 가능합니다:\n\n당신은 소스에서 주사위 한 개를 추가로 사용할 수 있습니다. 또한 같은 색의 수정 하나를 얻습니다. 자신의 턴이 끝날 때 주사위를 다시 굴릴지 여부를 결정할 수 있습니다.{es}Una vez por Ronda:\n\nPuedes volver a lanzar un dado de maná en la fuente. (Pon esta ficha de habilidad en tu Área de Juego para activarla)\n\nSólo en el siguiente turno:\n\nPuedes usar un dado extra de la fuente. También ganas un cristal del mismo color. Puedes decidir si volver a lanzar ese dado o no al final de tu turno.{fr}Une fois par round :\n\nVous pouvez relancer un dé de mana dans la source. (Placez ce jeton de compétence dans votre zone de jeu pour l'activer).\n\nAu prochain tour seulement :\n\nVous pouvez utiliser un dé supplémentaire de la source. Vous gagnez également un cristal de la même couleur. Vous pouvez décider de relancer ou non ce dé à la fin de votre tour.{pt-br}Uma vez por rodada:\n\nVocê pode fazer o Reroll de um dado de mana na fonte. (Coloque esse token de habilidade em sua Área de Jogo para ativá-lo).\n\nSomente no próximo turno:\n\nVocê pode usar um dado extra da fonte. Também ganha um cristal da mesma cor. Você pode decidir se quer rolar novamente esse dado ou não no final do seu turno.{de}Einmal pro Runde:\n\nDu darfst einen Manawürfel in der Quelle neu würfeln. (Lege dieses Fertigkeitsplättchen in deinen Spielbereich, um es zu aktivieren)\n\nNur in der nächsten Runde:\n\nDu darfst einen zusätzlichen Würfel aus der Quelle verwenden. Außerdem erhältst du einen Kristall der gleichen Farbe. Am Ende deines Zuges darfst du entscheiden, ob du diesen Würfel neu würfelst oder nicht.",
							["725de9"]="{en}Once a Round:\n\nWhen you spend a mana of a basic color, gain a Crystal of that color. (Put this skill token in your Play Area to activated it, and place another crystal of the same color on it)\n\nNext turn only:\n\nYou may gain the mana token on this skill.{it}Una volta per round:\n\nQuando spendi mana di un colore base, ottieni un Cristallo di quel colore. Metti il segnalino Abilità nell'Area di Gioco e un altro cristallo dello stesso colore su di esso.\n\nSolo nel prossimo turno:\n\nPuoi ottenere il segnalino mana su questa abilità.{ru}Один раз в раунд:\n\nПотратив ману основного цвета, возьмите кристалл того же цвета. (Положите навык в вашу игровую зону для активации эффекта, и положите на него жетон маны того же цвета из резерва)\n\nТолько в следующий ход:\n\nМожете использовать ману, лежащую на этом навыке.{zh-tw}每轮一次：\n\n当你花费一个基本颜色的魔力时，获得一个该颜色的魔晶（将此技能标记放置在桌子中央以激活它，并在其上放置另一个相同颜色的水晶）\n\n仅下一回合：\n\n您可以获得此技能上的魔力标记。{zh-cn}每轮一次：\n\n当你花费一个基本颜色的魔力时，获得一个该颜色的魔晶（将此技能标记放置在桌子中央以激活它，并在其上放置另一个相同颜色的水晶）\n\n仅下一回合：\n\n您可以获得此技能上的魔力标记。{ko}라운드에 한번:\n\n기본 색상 마나 1개를 지불할 때,  이 스킬을 사용하여 해당 색상 수정 1개를 얻는다.(같은 색의 마나 토큰으로 스킬 위에 표시하고 플레이 영역에 놓아 활성화)\n\n다음 차례에:\n\n이 마나 토큰을 얻을 수 있다.{es}Una vez por Ronda:\n\nCuando gastas un maná de un color básico, obtienes un cristal de ese color. (Pon esta ficha de habilidad en tu Área de juego para activarla y coloca otro cristal del mismo color sobre ella)\n\nSolo en el próximo turno:\n\nPuedes obtener la ficha de maná en esta habilidad.{fr}Une fois par Rounde:\n\nLorsque vous dépensez un mana d'une couleur de base, gagnez un cristal de cette couleur. (Mettez ce jeton de compétence dans votre zone de jeu pour l'activer et placez-y un autre cristal de la même couleur)\n\nTour suivant uniquement:\n\nVous pouvez gagner le jeton mana de cette compétence.{pt-br}Uma vez por Rodada:\n\nQuando você gastar uma mana de cor básica, ganhe um cristal daquela cor. (coloque essa habilidade na sua área de jogo para ativá-la e coloque outro cristal da mesma cor nela)\n\nPróximo Turno apenas:\n\nVocê pode ganhar o marcador de mana desta habilidade.{de}Einmal pro Runde:\n\nWenn du ein Mana einer Grundfarbe ausgibst, erhältst du einen Kristall dieser Farbe (lege dieses Fertigkeitsplättchen in deinen Spielbereich, um es zu aktivieren, und lege einen weiteren Kristall derselben Farbe darauf).\n\nNur im nächsten Zug:\n\nDu darfst das Mana-Token für diese Fähigkeit erhalten.",
							["55e5e5"]="{en}Once a Round:\n\nReduce the Move cost of all terrains by 2 (to a minimum of 1). (Put this skill token in your Play Area to activated it)\n\nNext turn only:\n\nYou may reduce the move cost of all terrains by 1 (to a minimum of 1).{it}Una volta per round:\n\nRiduci di 2 il costo di Movimento di tutti i terreni (minimo 1). Metti il segnalino Abilità nell'Area di Gioco per attivarlo.\n\nSolo nel prossimo turno:\n\nPuoi ridurre di 1 il costo di Movimento di tutti i terreni (minimo 1).{ru}Один раз в раунд:\n\nВаш герой двигается по любой местности, тратя на 2 очка Движения меньше (но не меньше 1) в этот ход. (Положите навык в вашу игровую зону для активации эффекта)\n\nТолько в следующий ход:\n\nВаш герой двигается по любой местности, тратя на 1 очко Движения меньше (но не меньше 1) в этот ход.{zh-tw}每轮一次: \n\n将本技能标记放在桌子中央以激活效果. \n将所有地形移动消耗减少2 (最少至1)\n\n仅下回合: \n将所有地形移动消耗减少1 (最低至1){zh-cn}每轮一次: \n\n将本技能标记放在桌子中央以激活效果. \n将所有地形移动消耗减少2 (最少至1)\n\n仅下回合: \n将所有地形移动消耗减少1 (最低至1){ko}라운드에 한번:\n\n이번 차례에 당신에게 모든 지형의 이동 비용은 2(최하 1) 감소한다.(스킬을 플레이 영역에 놓아 활성화)\n\n다음 차례에 한번만:\n\n이번 차례에 모든 지형의 이동 비용이 1 감소한다.{es}Una vez por Ronda:\n\nReduce el coste de movimiento de todos los terrenos en 2 (hasta un mínimo de 1). (Pon esta ficha de habilidad en tu Área de juego para activarla)\n\nSolo en el próximo turno:\n\nPuedes reducir el costo de movimiento de todos los terrenos en 1 (hasta un mínimo de 1).{fr}Une fois par Rounde:\n\nRéduisez le coût de déplacement de tous les terrains de 2 (jusqu'à un minimum de 1). (Mettez ce jeton de compétence dans votre zone de jeu pour l'activer)\n\nTour suivant uniquement :\n\nVous pouvez réduire le coût de déplacement de tous les terrains de 1 (jusqu'à un minimum de 1).{pt-br}Uma vez por Rodada:\n\nReduz o custo de movimento de todos os terrenos em 2 (a um mínimo de 1). (Coloque esta Habilidade na sua área de jogo para ativá-la).\n\nPróximo Turno apenas:\n\nVocê pode reduzir o custo de movimento de todos os terrenos em 1 (a um mínimo de 1).{de}Einmal pro Runde:\n\nVerringere die Bewegungskosten aller Terrains um 2 (auf ein Minimum von 1). (Lege dieses Fertigkeitsplättchen in deinen Spielbereich, um es zu aktivieren)\n\nNur in der nächsten Runde:\n\nDu darfst die Bewegungskosten aller Geländefelder um 1 reduzieren (auf ein Minimum von 1).",
							["818aea"]="{en}Once a Round:\n\nGain a mana token of any color except Gold. (Put this skill token in your Play Area to activated it, and place another crystal of the same color on it)\n\nNext turn only:\n\nIf you use a Mana of this same Color to power a Deed Card that gives Move, Influence, or any type of Attack or Block, it gets +4 from that card.{it}Una volta per round:\n\nOttieni un segnalino mana di qualsiasi colore tranne Oro. Metti il segnalino Abilità nell'Area di Gioco e un altro cristallo dello stesso colore su di esso.\n\nSolo nel prossimo turno:\n\nSe usi mana dello stesso colore per potenziare una carta Gesta che fornisce Movimento, Influenza, Attacco o Blocco di qualsiasi tipo, quell'effetto ottiene +4.{ru}Один раз в раунд:\n\nВозьмите жетон маны любого цвета, кроме золотого. (Положите навык в вашу игровую зону для активации эффекта, и положите на него жетон маны того же цвета из резерва)\n\nТолько в следующий ход:\n\nЕсли вы используете ману этого цвета для усиления карты с очками Движения, Влияния, любой Атаки или Блока, вы получаете +4 к значению этого эффекта.{zh-tw}每回合一次：\n\n获得一个任意颜色的法力令牌，金色除外。（将此技能令牌放入你的游戏区域以激活它，并在其上放置另一个相同颜色的水晶）。\n\n仅限下一回合：\n\n如果你使用一张同色的法力牌为一张可提供移动、影响或任何类型的攻击或格挡的契约牌提供能量，它将从该牌中获得 +4。{zh-cn}每回合一次：\n\n获得一个任意颜色的法力令牌，金色除外。（将此技能令牌放入你的游戏区域以激活它，并在其上放置另一个相同颜色的水晶）。\n\n仅限下一回合：\n\n如果你使用一张同色的法力牌为一张可提供移动、影响或任何类型的攻击或格挡的契约牌提供能量，它将从该牌中获得 +4。{ko}라운드에 한 번:\n\n금색이 아닌 색상 마나 토큰 1개를 선택해 받는다.(같은 색의 마나 토큰으로 스킬 위에 표시하고 플레이 영역에 놓아 활성화)\n\n다음 차례에 한번:\n\n이동, 영향력, 또는 아무 종류의 공격이나 방어를 제공하는 카드 하나를, 표시돤 색상과 동일한 색의 마나로 강화 사용한다면 해당 수치에 +4를 추가로 얻는다.{es}Una vez por ronda:\n\nGana una ficha de maná de cualquier color excepto oro. (Pon esta ficha de habilidad en tu Área de juego para activarla y coloca otro cristal del mismo color sobre ella)\n\nSolo en el próximo turno:\n\nSi usas un Mana de este mismo Color para potenciar una Carta de Escritura que otorga Movimiento, Influencia o cualquier tipo de Ataque o Bloqueo, obtiene +4 de esa carta.{fr}Une fois par Rounde:\n\nGagnez un jeton de mana de n'importe quelle couleur à l'exception de l'or. (Mettez ce jeton de compétence dans votre zone de jeu pour l'activer et placez-y un autre cristal de la même couleur)\n\nTour suivant uniquement:\n\nSi vous utilisez un mana de cette même couleur pour alimenter une carte d'action qui donne un mouvement, une influence ou tout type d'attaque ou de blocage, elle obtient +4 de cette carte.{pt-br}Uma vez por rodada:\n\nGanhe uma ficha de mana de qualquer cor, exceto ouro. (Coloque esta ficha de habilidade em sua área de jogo para ativá-la e coloque outro cristal da mesma cor sobre ela)\n\nPróxima curva apenas:\n\nSe você usar um Mana desta mesma Cor para energizar uma Carta de Ação que conceda Movimento, Influência ou qualquer tipo de Ataque ou Bloqueio, ela recebe +4 daquela carta.{de}Einmal pro Runde:\n\nErhalte ein Mana-Token einer beliebigen Farbe außer Gold. (Lege dieses Fertigkeitsplättchen in deinen Spielbereich, um es zu aktivieren, und lege einen weiteren Kristall derselben Farbe darauf)\n\nNur in der nächsten Zug:\n\nWenn du Mana dieser Farbe nutzt, um eine Handlungs­karte mit Bewegung, Einfluss, Angriff oder Block zu aktivieren, erhält +4 von dieser Karte.",
							["564392"]="{en}Once a Round (Except during Interactions): (Put this skill token in your Play Area to activated it)\n\nOne card played sideways is worth +4. For each command token without a Unit gain an extra +1.\n\nNext turn only:\n\nYou may reduce the Armor of an enemy by 1, and one attack of the same or another enemy by 1{it}Una volta per round (fuori dalle Interazioni): metti il segnalino Abilità nell'Area di Gioco per attivarlo.\n\nUna carta giocata di lato vale +4. Ottieni un ulteriore +1 per ogni segnalino Comando senza Unità.\n\nSolo nel prossimo turno:\n\nPuoi ridurre di 1 l'Armatura di un nemico e di 1 un attacco dello stesso nemico o di un altro.{ru}Один раз в раунд (не при взаимодействии): (Положите навык в вашу игровую зону для активации эффекта)\n\nОдна карта, сыгранная боком, дает бонус +4 вместо +1. Каждый свободной жетон командования увеличивает бонус еще на +1.\n\nТолько в следующий ход:\n\nВы можете уменьшить Броню одного врага на 1 и значение одной Атаки на 1 (этого или другого врага).{zh-tw}每轮一次，交涉中除外：\n\n一张横置打出的卡牌效果+4而非+1。你没有一个未分配给部队的指挥标记额外+1。将本技能放在桌子中间。\n仅下回合： 你的一个敌人护甲-1，同时同一个或另一个敌人的攻击-1{zh-cn}每轮一次，交涉中除外：\n\n一张横置打出的卡牌效果+4而非+1。你没有一个未分配给部队的指挥标记额外+1。将本技能放在桌子中间。\n仅下回合： 你的一个敌人护甲-1，同时同一个或另一个敌人的攻击-1{ko}라운드에 한번, 교류에서 제외:\n\n가로로 사용한 카드 1장은 +1 대신 +4를 준다. 이 수치는 유닛이 배정되지 않은 지휘 토큰 하나당 +1씩 증가한다. (스킬을 플레이 영역에 놓아 활성화)\n\n다음 차례에 한 번:\n\n선택한 적 하나의 방어구를 1 감소시키고, 같은 적이나 다른 적 공격 하나도 1 감소시킨다.{es}Una vez por Ronda (excepto durante las interacciones): (Pon esta ficha de habilidad en tu Área de juego para activarla)\n\nUna carta jugada de lado vale +4. Por cada ficha de Mando sin una Unidad, obtienes un +1 extra.\n\nSolo en el próximo turno:\n\nPuedes reducir la armadura de un enemigo en 1 y un ataque del mismo u otro enemigo en 1{fr}Une fois par Rounde (sauf pendant les interactions): (Mettez ce jeton de compétence dans votre zone de jeu pour l'activer)\n\nUne carte jouée de côté vaut +4. Pour chaque jeton de commandement sans Unité, gagnez un +1 supplémentaire.\n\nTour suivant uniquement:\n\nVous pouvez réduire l'armure d'un ennemi de 1 et une attaque du même ennemi ou d'un autre de 1{pt-br}Uma vez por Rodada (Exceto durante interações): (Coloque esta habilidade na sua área de jogo para ativá-la)\n\nUma carta jogada de lado vale +4. Para cada Ficha de Comando sem uma unidade ganhe +1 extra.\n\nNo Próximo Turno apenas:\n\nVocê pode reduzir a armadura de um inimigo em 1 e um ataque do mesmo inimigo em 1.{de}Einmal pro Runde (außer bei Interaktionen): (Lege dieses Fertigkeitsplättchen in deinen Spielbereich, um es zu aktivieren)\n\nEine seitwärts gespielte Karte ist +4 wert. Für jedes Befehlsplättchen ohne Einheit erhältst du zusätzlich +1.\n\nNur in der nächsten Zug:\n\nDu kannst die Rüstung eines Gegners um 1 und einen Angriff desselben oder eines anderen Gegners um 1 reduzieren.",
							["ebbbfc"]="{en}Once a Round:\n\nChoose one card from your discard pile and place it on top  of your deed deck.\n\nIf the dummy hasn't called end of round, place the top card from the Advanced Action Deck in his deck.{it}Una volta per round:\n\nScegli una carta dagli scarti e mettila in cima al mazzo Gesta.\n\nSe il Fittizio non ha dichiarato Fine Round, metti la prima carta del mazzo Azioni Avanzate nel suo mazzo.{ru}Один раз за раунд:\n\nВыберите одну карту из своей стопки сброса и положите её на верх колоды действий.\n\nЕсли виртуальный игрок не объявил конец раунда, положите верхнюю карту колоды Продвинутых действий в его колоду.{zh-tw}每轮一次：\n\n你和其他所有玩家从弃牌堆中选择一张牌，将这张牌放到功能牌库顶。单人游戏时，再将高级行动牌堆顶部的1张牌放到虚拟玩家的功能牌库顶，即使虚拟玩家的 功能牌库没有牌也可以这样做。\n如果虚拟玩家已经声明本轮结束，则忽略此效果。{zh-cn}每轮一次：\n\n你和其他所有玩家从弃牌堆中选择一张牌，将这张牌放到功能牌库顶。单人游戏时，再将高级行动牌堆顶部的1张牌放到虚拟玩家的功能牌库顶，即使虚拟玩家的 功能牌库没有牌也可以这样做。\n如果虚拟玩家已经声明本轮结束，则忽略此效果。{ko}라운드에 한번:\n\n이 토큰을 뒤집어 버린 더미에서 카드 한장을 선택해 더미 위에 올려둔다.\n\n가상 플레이어가 라운드 종료를 선언Cards하지 않았다면, 가장 아래 위치한 상급 액션을 그의 더미에 추가한다.{es}Una vez por Ronda:\n\nElige una carta de tu pila de descarte y colócala encima de tu mazo de escrituras.\n\nSi el muerto no ha dicho fin de ronda, coloca la carta superior del Mazo de Acción Avanzada en su mazo.{fr}Une fois par Rounde:\n\nChoisissez une carte de votre défausse et placez-la au-dessus de votre deck d'actes.\n\nSi le mannequin n'a pas appelé à la fin du tour, placez la première carte du paquet d'action avancée dans son paquet.{pt-br}Uma vez por Rodada:\n\nEscolha uma carta de sua pilha de descarte e coloque-a no topo de seu baralho de ações.\n\nSe o morto não tiver chamado o final da rodada, coloque a carta do topo do Baralho de Ação Avançada em seu baralho.{de}Einmal pro Runde:\n\nWähle eine Karte aus deinem Ablagestapel und lege sie oben auf dein Aktionsdeck.\n\nFalls der Dummy das Rundenende noch nicht ausgerufen hat, lege die oberste Karte des Decks der Fortgeschrittenen Aktionen in sein Deck.",
							["a598f6"]="{en}Once a round (Except during combat):\\n\\nGain a Potion. (Put this skill token in your Play Area to activate it).\\n\\nNext turn only:\\n\\nYou may add +3 to any Move, Influence, or any type of Attack or Block provided by your next card or Unit ability that requires no mana.{it}Una volta per round (fuori dal combattimento):\n\nOttieni una Pozione. Metti il segnalino Abilità nell'Area di Gioco per attivarlo.\n\nSolo nel prossimo turno:\n\nPuoi aggiungere +3 a Movimento, Influenza, Attacco o Blocco di qualsiasi tipo fornito dalla prossima carta o abilità di Unità che non richieda mana.{ru}Один раз за раунд (кроме боя):\\n\\nПолучите Зелье. (Положите этот жетон навыка в свою игровую зону, чтобы активировать его.)\\n\\nТолько в следующий ход:\\n\\nВы можете добавить +3 к Движению, Влиянию или любому типу Атаки или Блока от следующей карты или способности Отряда, не требующей маны.{zh-tw}每輪一次（戰鬥期間除外）：\\n\\n獲得一瓶藥劑。（將此技能標記放入你的遊戲區以啟動它。）\\n\\n僅限下一回合：\\n\\n你的下一張牌或不需要魔力的部隊能力所提供的移動、影響力或任何類型的攻擊／格擋可獲得 +3。{zh-cn}每轮一次（战斗期间除外）：\\n\\n获得一瓶药剂。（将此技能标记放入你的游戏区以启动它。）\\n\\n仅限下一回合：\\n\\n你的下一张牌或不需要魔力的部队能力所提供的移动、影响力或任何类型的攻击／格挡可获得 +3。{ko}라운드당 한 번(전투 중 제외):\\n\\n물약 1개를 얻습니다. (이 스킬 토큰을 자신의 플레이 영역에 놓아 활성화합니다.)\\n\\n다음 턴에만:\\n\\n마나가 필요하지 않은 다음 카드 또는 유닛 능력이 제공하는 이동, 영향력, 모든 종류의 공격 또는 방어 중 하나에 +3을 더할 수 있습니다.{es}Una vez por ronda (excepto durante el combate):\\n\\nGana una Poción. (Pon esta ficha de habilidad en tu Área de Juego para activarla).\\n\\nSolo durante tu próximo turno:\\n\\nPuedes añadir +3 a cualquier Movimiento, Influencia o tipo de Ataque o Bloque proporcionado por tu próxima carta o habilidad de Unidad que no requiera maná.{fr}Une fois par manche (sauf pendant un combat) :\\n\\nGagnez une Potion. (Placez ce jeton de compétence dans votre Zone de Jeu pour l’activer.)\\n\\nAu prochain tour uniquement :\\n\\nVous pouvez ajouter +3 à un Mouvement, une Influence ou tout type d’Attaque ou de Bloc fourni par votre prochaine carte ou capacité d’Unité ne nécessitant aucun mana.{pt-br}Uma vez por rodada (exceto durante combate):\\n\\nGanhe uma Poção. (Coloque esta ficha de habilidade na sua Área de Jogo para ativá-la.)\\n\\nApenas no próximo turno:\\n\\nVocê pode adicionar +3 a qualquer Movimento, Influência ou tipo de Ataque ou Bloqueio fornecido pela sua próxima carta ou habilidade de Unidade que não exija mana.{de}Einmal pro Runde (außer während eines Kampfes):\\n\\nErhalte einen Trank. (Lege diesen Fähigkeitsmarker in deinen Spielbereich, um ihn zu aktivieren.)\\n\\nNur im nächsten Zug:\\n\\nDu darfst +3 zu Bewegung, Einfluss oder einer beliebigen Angriffs- oder Blockart deiner nächsten Karte oder Einheitenfähigkeit addieren, sofern dafür kein Mana benötigt wird.",
							["3d8336"]="{en}Once a Round:\n\nFlip this to draw two cards, and gain a Red mana token.\n\nYou cannot use another Motivation Skill until the end of your next turn.{it}Una volta per round:\n\nGira questo segnalino per pescare due carte e ottenere un mana Rosso.\n\nNon puoi usare altre Abilità Motivazione fino alla fine del prossimo turno.{ru}Один раз в раунд:\n\nПереверните навык и возьмите 2 карты и жетон красной маны.\n\nНельзя использовать другие навыки Мотивации до конца вашего следующего хода.{zh-tw}每轮一次：\n\n使用此技能抽两张牌，并获得一个红色魔力标记。\n\n在下一回合结束之前，您不能使用其他激励技能。{zh-cn}每轮一次：\n\n使用此技能抽两张牌，并获得一个红色魔力标记。\n\n在下一回合结束之前，您不能使用其他激励技能。{ko}라운드에 한번:\n\n이 토큰을 뒤집어 카드 2장을 뽑는다. 그리고 적색 마나 토큰을 얻는다.\n\n다음 차례를 마칠 때 까지 다른 동기 부여를 사용할 수 없다.{es}Una vez por Ronda:\n\nDale la vuelta para robar dos cartas y ganar una ficha de maná roja.\n\nNo puedes usar otra habilidad de motivación hasta el final de tu próximo turno.{fr}Une fois par Rounde :\n\nRetournez-le pour piocher deux cartes et gagner un jeton de mana rouge.\n\nVous ne pouvez pas utiliser une autre compétence de motivation jusqu'à la fin de votre prochain tour.{pt-br}Uma vez por Rodada:\n\nVire esta para comprar duas cartas e ganhar um marcador de mana Vermelha.\n\nVocê não pode usar habilidades Motivacionais até o fim do seu próximo turno.{de}Einmal pro Runde:\n\nDrehe dies um, um zwei Karten zu ziehen und einen roten Mana-Token zu erhalten.\n\nDu kannst bis zum Ende deines nächsten Zuges keine weitere Motivationsfähigkeit nutzen.",
							["171244"]="{en}Once a Round:\n\nFlip this to draw two cards, and gain a Green mana token.\n\nYou cannot use another Motivation Skill until the end of your next turn.{it}Una volta per round:\n\nGira questo segnalino per pescare due carte e ottenere un mana Verde.\n\nNon puoi usare altre Abilità Motivazione fino alla fine del prossimo turno.{ru}Один раз в раунд:\n\nПереверните навык и возьмите 2 карты и жетон зеленой маны.\n\nНельзя использовать другие навыки Мотивации до конца вашего следующего хода.{zh-tw}每轮一次：\n\n使用此技能抽两张牌，并获得一个绿色魔力标记。\n\n在下一回合结束之前，您不能使用其他激励技能。{zh-cn}每轮一次：\n\n使用此技能抽两张牌，并获得一个绿色魔力标记。\n\n在下一回合结束之前，您不能使用其他激励技能。{ko}라운드에 한번:\n\n이 토큰을 뒤집어 카드 2장을 뽑는다. 그리고 녹색 마나 토큰을 얻는다.\n\n다음 차례를 마칠 때 까지 다른 동기 부여를 사용할 수 없다.{es}Una vez por Ronda:\n\nDale la vuelta para robar dos cartas y ganar una ficha de maná verde.\n\nNo puedes usar otra habilidad de motivación hasta el final de tu próximo turno.{fr}Une fois par Rounde:\n\nRetournez-le pour piocher deux cartes et gagner un jeton de mana vert.\n\nVous ne pouvez pas utiliser une autre compétence de motivation jusqu'à la fin de votre prochain tour.{pt-br}Uma vez por Rodada:\n\nVire esta para comprar duas cartas e ganhar um marcador de mana Verde.\n\nVocê não pode usar habilidades Motivacionais até o fim do seu próximo turno.{de}Einmal pro Runde:\n\nDrehe dies um, um zwei Karten zu ziehen und einen grünen Mana-Token zu erhalten.\n\nDu kannst bis zum Ende deines nächsten Zuges keine weitere Motivationsfähigkeit nutzen.",
							["14399f"]="{en}Once a Round:\n\nFlip this to draw two cards, and gain a White mana token.\n\nYou cannot use another Motivation Skill until the end of your next turn.{it}Una volta per round:\n\nGira questo segnalino per pescare due carte e ottenere un mana Bianco.\n\nNon puoi usare altre Abilità Motivazione fino alla fine del prossimo turno.{ru}Один раз в раунд:\n\nПереверните навык и возьмите 2 карты и жетон белой маны.\n\nНельзя использовать другие навыки Мотивации до конца вашего следующего хода.{zh-tw}每轮一次：\n\n将本标记翻面以抽取两张卡牌。获得一个白色魔力标记。你的下回合结束前无法使用其他激励技能{zh-cn}每轮一次：\n\n将本标记翻面以抽取两张卡牌。获得一个白色魔力标记。你的下回合结束前无法使用其他激励技能{ko}라운드에 한번:\n\n이 토큰을 뒤집어 카드 2장을 뽑는다. 그리고 백색 마나 토큰을 얻는다.\n\n다음 차례를 마칠 때 까지 다른 동기 부여를 사용할 수 없다.{es}Una vez por Ronda:\n\nDale la vuelta para robar dos cartas y ganar una ficha de maná blanca.\n\nNo puedes usar otra habilidad de motivación hasta el final de tu próximo turno.{fr}Une fois par Rounde:\n\nRetournez-le pour piocher deux cartes et gagner un jeton de mana blanc.\n\nVous ne pouvez pas utiliser une autre compétence de motivation jusqu'à la fin de votre prochain tour.{pt-br}Uma vez por Rodada:\n\nVire esta para comprar duas cartas e ganhar um marcador de mana Branca.\n\nVocê não pode usar habilidades Motivacionais até o fim do seu próximo turno.{de}Einmal pro Runde:\n\nDrehe dies um, um zwei Karten zu ziehen und ein weißes Mana-Token zu erhalten.\n\nDu kannst bis zum Ende deines nächsten Zuges keine weitere Motivationsfähigkeit nutzen.",
							["527b47"]="{en}Once a Round:\n\nFlip this to draw two cards, and gain Fame 1.\n\nYou cannot use another Motivation Skill until the end of your next turn.{it}Una volta per round:\n\nGira questo segnalino per pescare due carte e ottenere 1 Fama.\n\nNon puoi usare altre Abilità Motivazione fino alla fine del prossimo turno.{ru}Один раз в раунд:\n\nПереверните навык и возьмите 2 карты и 1 очко Славы.\n\nНельзя использовать другие навыки Мотивации до конца вашего следующего хода.{zh-tw}每轮一次：\n\n使用此技能抽两张牌，并获得声望1。\n\n在下一回合结束之前，您不能使用其他激励技能。{zh-cn}每轮一次：\n\n使用此技能抽两张牌，并获得声望1。\n\n在下一回合结束之前，您不能使用其他激励技能。{ko}라운드에 한번:\n\n이 토큰을 뒤집어 카드 2장을 뽑는다. 그리고 명성 1을 얻는다.\n\n다음 차례를 마칠 때 까지 다른 동기 부여를 사용할 수 없다.{es}Una vez por Ronda:\n\nDale la vuelta para robar dos cartas y ganar Fama 1.\n\nNo puedes usar otra habilidad de motivación hasta el final de tu próximo turno.{fr}Une fois par Rounde:\n\nRetournez-le pour piocher deux cartes et gagner de la renommée 1.\n\nVous ne pouvez pas utiliser une autre compétence de motivation jusqu'à la fin de votre prochain tour.{pt-br}Uma vez por Rodada:\n\nVire esta para comprar duas cartas e ganhar 1 de fama.\n\nVocê não pode usar habilidades Motivacionais até o fim do seu próximo turno.{de}Einmal pro Runde:\n\nDrehe dies um, um zwei Karten zu ziehen und 1 Ruhm zu erhalten.\n\nDu kannst bis zum Ende deines nächsten Zuges keine weitere Motivationsfähigkeit nutzen.",
							["ba4df5"]="{en}Once a Round:\n\nFlip this to draw two cards, and gain a Blue mana token.\n\nYou cannot use another Motivation Skill until the end of your next turn.{it}Una volta per round:\n\nGira questo segnalino per pescare due carte e ottenere un mana Blu.\n\nNon puoi usare altre Abilità Motivazione fino alla fine del prossimo turno.{ru}Один раз в раунд:\n\nПереверните навык и возьмите 2 карты и жетон синей маны.\n\nНельзя использовать другие навыки Мотивации до конца вашего следующего хода.{zh-tw}每轮一次：\n\n使用此技能抽两张牌，并获得蓝色魔力标记。\n下回合结束前，你不能使用其他激励技能。{zh-cn}每轮一次：\n\n使用此技能抽两张牌，并获得蓝色魔力标记。\n下回合结束前，你不能使用其他激励技能。{ko}라운드에 한번:\n\n이 토큰을 뒤집어 카드 2장을 뽑는다. 그리고 청색 마나 토큰을 얻는다.\n\n다음 차례를 마칠 때 까지 다른 동기 부여를 사용할 수 없다.{es}Una vez por Ronda:\n\nDale la vuelta para robar dos cartas y ganar una ficha de maná azul.\n\nNo puedes usar otra habilidad de motivación hasta el final de tu próximo turno.{fr}Une fois par Rounde:\n\nRetournez-le pour piocher deux cartes et gagner un jeton de mana bleu.\n\nVous ne pouvez pas utiliser une autre compétence de motivation jusqu'à la fin de votre prochain tour.{pt-br}Uma vez por Rodada:\n\nVire esta para comprar duas cartas e ganhar um marcador de mana Azul.\n\nVocê não pode usar habilidades Motivacionais até o fim do seu próximo turno.{de}Einmal pro Runde:\n\nDrehe dies um, um zwei Karten zu ziehen und ein blaues Mana-Token zu erhalten.\n\nDu kannst bis zum Ende deines nächsten Zuges keine weitere Motivationsfähigkeit nutzen.",
							["48fd35"]="{en}Once a turn:\n\nPay a mana of any color and throw away a Wound from your hand. Also draw a card.{it}Una volta per turno:\n\nPaga un mana di qualsiasi colore ed elimina una Ferita dalla mano. Pesca anche una carta.{ru}Один раз в ход:\n\nПотратьте ману любого цвета и удалите карту раны с руки. Возьмите одну карту.{zh-tw}每回合一次：\n\n支付一点任意颜色的魔力，从手牌中去除一张创伤卡，抽一张卡牌。{zh-cn}每回合一次：\n\n支付一点任意颜色的魔力，从手牌中去除一张创伤卡，抽一张卡牌。{ko}차례에 한번:\n\n아무 색상 마나를 지불하고 손에 든 부상 하나를 제거한다. 추가로 카드 1장을 뽑는다.{es}Una vez por Turno:\n\nPaga un maná de cualquier color y tira una herida de tu mano. También roba una carta.{fr}Une fois par Tour:\n\nPayez un mana de n'importe quelle couleur et jetez une Blessure de votre main. Piochez également une carte.{pt-br}Uma vez por Turno:\n\nPague uma mana de qualquer cor e jogue fora um Ferimento da sua mão. Também compre uma carta.{de}Einmal pro Zug:\n\nBezahle ein Mana beliebiger Farbe und wirf eine Wundenkarte aus deiner Hand ab. Ziehe außerdem eine Karte.",
							["b13d5f"]="{en}Change up to 4 Black Mana Tokens or Dice into unique Basic Mana colours, even during the day. Place this skill in the Source until Mevok’s next turn. This allows a friendly Knight to reroll Black (day) or Gold (night) mana in the Source. If any Black (day) or Gold (night) mana remains after rolling, return this skill face down to Mevok.{it}Trasforma fino a 4 segnalini o dadi Mana Neri in colori base tutti diversi, anche di giorno. Metti l'abilità nella Fonte fino al prossimo turno di Mevok. Un Cavaliere amico può così ritirare mana Nero (giorno) o Oro (notte) nella Fonte. Se dopo il tiro ne rimane, restituisci l'abilità coperta a Mevok.{ru}Измените до 4 жетонов или кубиков чёрной маны на разные основные цвета маны, даже днём. Поместите этот навык в Источник до следующего хода Мевока. Дружественный Рыцарь-маг может перебросить чёрную ману днём или золотую ночью в Источнике. Если после броска остаётся чёрная мана днём или золотая ночью, верните этот навык Мевоку лицом вниз.{zh-tw}將最多 4 個黑色魔力標記或骰子改為彼此不同的基本魔力顏色，即使在白天也可以。將此技能放入魔力源，直到梅沃克的下一回合。友方魔法騎士可重擲魔力源中的黑色（白天）或金色（夜晚）魔力。若重擲後仍有黑色（白天）或金色（夜晚）魔力，將此技能面朝下歸還梅沃克。{zh-cn}将最多 4 个黑色魔力标记或骰子改为彼此不同的基本魔力颜色，即使在白天也可以。将此技能放入魔力源，直到梅沃克的下一回合。友方魔法骑士可重掷魔力源中的黑色（白天）或金色（夜晚）魔力。若重掷后仍有黑色（白天）或金色（夜晚）魔力，将此技能面朝下归还梅沃克。{ko}검은색 마나 토큰이나 주사위를 최대 4개까지 서로 다른 기본 마나 색으로 바꿉니다. 낮에도 사용할 수 있습니다. 이 스킬을 메복의 다음 차례까지 마나 원천에 놓습니다. 아군 마법기사는 원천의 검은색(낮) 또는 금색(밤) 마나를 다시 굴릴 수 있습니다. 굴린 뒤에도 검은색(낮) 또는 금색(밤) 마나가 남아 있다면 이 스킬을 뒷면으로 메복에게 돌려놓습니다.{es}Cambia hasta 4 fichas o dados de Maná Negro a colores básicos de Maná distintos, incluso durante el día. Coloca esta habilidad en la Fuente hasta el próximo turno de Mevok. Esto permite a un Caballero aliado volver a tirar Maná Negro (día) o Dorado (noche) de la Fuente. Si queda Maná Negro (día) o Dorado (noche) después de tirar, devuelve esta habilidad boca abajo a Mevok.{fr}Transformez jusqu’à 4 jetons ou dés de Mana Noir en couleurs de Mana de base différentes, même pendant le jour. Placez cette compétence dans la Source jusqu’au prochain tour de Mevok. Un Chevalier allié peut relancer le Mana Noir (jour) ou Or (nuit) de la Source. S’il reste du Mana Noir (jour) ou Or (nuit) après le lancer, rendez cette compétence face cachée à Mevok.{pt-br}Mude até 4 fichas ou dados de Mana Preto para cores básicas de Mana diferentes, mesmo durante o dia. Coloque esta habilidade na Fonte até o próximo turno de Mevok. Um Cavaleiro aliado pode rolar novamente Mana Preto (dia) ou Dourado (noite) da Fonte. Se restar Mana Preto (dia) ou Dourado (noite) após a rolagem, devolva esta habilidade virada para baixo a Mevok.{de}Ändere bis zu 4 schwarze Mana-Marker oder -Würfel in unterschiedliche Grundmanafarben, sogar am Tag. Lege diese Fertigkeit bis zu Mevoks nächstem Zug in die Quelle. Ein verbündeter Ritter darf schwarzes Mana (Tag) oder goldenes Mana (Nacht) in der Quelle neu würfeln. Bleibt danach schwarzes Mana (Tag) oder goldenes Mana (Nacht) übrig, gib diese Fertigkeit verdeckt an Mevok zurück.",
							["68f864"]="{en}Once a Round:\\n\\nFlip this token to ignore all Attack effects of one enemy token (Put this skill token in your Play Area to activate it).\\n\\nNext turn only:\\n\\nYou may use this skill to ignore one Attack effect of one enemy token.{it}Una volta per round:\n\nGira questo segnalino per ignorare tutti gli effetti di Attacco di un nemico. Mettilo nell'Area di Gioco per attivarlo.\n\nSolo nel prossimo turno:\n\nPuoi usare questa abilità per ignorare un effetto di Attacco di un nemico.{ru}Один раз за раунд:\\n\\nПереверните этот жетон, чтобы игнорировать все эффекты Атаки одного жетона врага. (Положите этот жетон навыка в свою игровую зону, чтобы активировать его.)\\n\\nТолько в следующий ход:\\n\\nВы можете использовать этот навык, чтобы игнорировать один эффект Атаки одного жетона врага.{zh-tw}每輪一次：\\n\\n翻轉此標記以忽略一個敵人標記的所有攻擊效果。（將此技能標記放入你的遊戲區以啟動它。）\\n\\n僅限下一回合：\\n\\n你可以使用此技能忽略一個敵人標記的一項攻擊效果。{zh-cn}每轮一次：\\n\\n翻转此标记以忽略一个敌人标记的所有攻击效果。（将此技能标记放入你的游戏区以启动它。）\\n\\n仅限下一回合：\\n\\n你可以使用此技能忽略一个敌人标记的一项攻击效果。{ko}라운드당 한 번:\\n\\n이 토큰을 뒤집어 적 토큰 하나의 모든 공격 효과를 무시합니다. (이 스킬 토큰을 자신의 플레이 영역에 놓아 활성화합니다.)\\n\\n다음 턴에만:\\n\\n이 스킬을 사용해 적 토큰 하나의 공격 효과 하나를 무시할 수 있습니다.{es}Una vez por ronda:\\n\\nVoltea esta ficha para ignorar todos los efectos de Ataque de una ficha enemiga. (Pon esta ficha de habilidad en tu Área de Juego para activarla.)\\n\\nSolo durante tu próximo turno:\\n\\nPuedes usar esta habilidad para ignorar un efecto de Ataque de una ficha enemiga.{fr}Une fois par manche :\\n\\nRetournez ce jeton pour ignorer tous les effets d’Attaque d’un jeton ennemi. (Placez ce jeton de compétence dans votre Zone de Jeu pour l’activer.)\\n\\nAu prochain tour uniquement :\\n\\nVous pouvez utiliser cette compétence pour ignorer un effet d’Attaque d’un jeton ennemi.{pt-br}Uma vez por rodada:\\n\\nVire esta ficha para ignorar todos os efeitos de Ataque de uma ficha inimiga. (Coloque esta ficha de habilidade na sua Área de Jogo para ativá-la.)\\n\\nApenas no próximo turno:\\n\\nVocê pode usar esta habilidade para ignorar um efeito de Ataque de uma ficha inimiga.{de}Einmal pro Runde:\\n\\nDrehe diesen Marker um, um alle Angriffseffekte eines gegnerischen Markers zu ignorieren. (Lege diesen Fähigkeitsmarker in deinen Spielbereich, um ihn zu aktivieren.)\\n\\nNur im nächsten Zug:\\n\\nDu darfst mit dieser Fähigkeit einen Angriffseffekt eines gegnerischen Markers ignorieren.",
							["784a07"]="{en}Once a round:\n\nFlip this Token to draw a card.\n\nYou may also discard a card and draw a card.\n\nNext turn only:\n\nYou may use this skill to draw a card.{it}Una volta per round:\n\nGira questo segnalino per pescare una carta.\n\nPuoi anche scartare una carta e pescarne una.\n\nSolo nel prossimo turno:\n\nPuoi usare questa abilità per pescare una carta.{ru}Один раз за раунд:\n\nПереверните этот жетон, чтобы взять карту.\n\nВы также можете сбросить карту и взять карту.\n\nТолько в следующем ходу:\n\nВы можете использовать этот навык, чтобы взять карту.{zh-tw}每輪一次：\n\n將此技能翻面來抽一張卡牌。\n\n你可以再棄一張牌來抽一張卡牌。\n\n僅下回合：\n\n你可以使用此技能來抽一張卡牌。{zh-cn}每轮一次：\n\n将此技能翻面来抽一张卡牌。\n\n你可以再弃一张牌来抽一张卡牌。\n\n仅下回合：\n\n你可以使用此技能来抽一张卡牌。{ko}매 턴마다 한 번:\n\n이 토큰을 뒤집어 카드를 한 장 뽑을 수 있습니다.\n\n카드를 버리고 한 장 뽑을 수도 있습니다.\n\n다음 턴에만:\n\n이 능력을 사용하여 카드를 한 장 뽑을 수 있습니다.{es}Una vez por ronda:\n\nVoltea esta ficha para robar una carta.\n\nTambién puedes descartar una carta y robar una carta.\n\nSolo en el siguiente turno:\n\nPuedes usar esta habilidad para robar una carta.{fr}Une fois par tour :\n\nRetournez ce jeton pour piocher une carte.\n\nVous pouvez également défausser une carte et en piocher une.\n\nAu prochain tour uniquement :\n\nVous pouvez utiliser cette capacité pour piocher une carte.{pt-br}Uma vez por rodada:\n\nVire este marcador para comprar uma carta.\n\nVocê também pode descartar uma carta e comprar uma carta.\n\nSomente no próximo turno:\n\nVocê pode usar esta habilidade para comprar uma carta.{de}Einmal pro Runde:\n\nDrehe diesen Spielstein um, um eine Karte zu ziehen.\n\nDu kannst auch eine Karte ablegen und eine Karte ziehen.\n\nNur im nächsten Zug:\n\nDu kannst diese Fähigkeit nutzen, um eine Karte zu ziehen.",
							["b66704"]="{en}Once a Round:\\n\\nYou may play a Wound as a sideways card for +3.\\n\\nIf your reputation is negative, add half your reputation score rounded up (x=7).\\n\\nNext turn only:\\n\\nGain +1 on the Reputation Track.{it}Una volta per round:\n\nPuoi giocare una Ferita di lato per +3.\n\nSe la tua Reputazione è negativa, aggiungi metà del suo valore arrotondato per eccesso (x=7).\n\nSolo nel prossimo turno:\n\nOttieni +1 sul tracciato Reputazione.{ru}Один раз за раунд:\\n\\nВы можете сыграть Рану боком как карту со значением +3.\\n\\nЕсли ваша репутация отрицательная, добавьте половину значения репутации, округляя вверх (x=7).\\n\\nТолько в следующий ход:\\n\\nПолучите +1 на шкале Репутации.{zh-tw}每輪一次：\\n\\n你可以將一張創傷牌橫置打出，視為 +3。\\n\\n若你的聲望為負數，加入你聲望值的一半並向上取整（x=7）。\\n\\n僅限下一回合：\\n\\n聲望軌提升 +1。{zh-cn}每轮一次：\\n\\n你可以将一张创伤牌横置打出，视为 +3。\\n\\n若你的声望为负数，加入你声望值的一半并向上取整（x=7）。\\n\\n仅限下一回合：\\n\\n声望轨提升 +1。{ko}라운드당 한 번:\\n\\n부상 카드 한 장을 옆으로 내어 +3으로 사용할 수 있습니다.\\n\\n평판이 음수라면 평판 수치의 절반을 올림하여 더합니다(x=7).\\n\\n다음 턴에만:\\n\\n평판 트랙에서 +1을 얻습니다.{es}Una vez por ronda:\\n\\nPuedes jugar una Herida de lado como una carta de +3.\\n\\nSi tu reputación es negativa, añade la mitad de tu puntuación de reputación redondeando hacia arriba (x=7).\\n\\nSolo durante tu próximo turno:\\n\\nGana +1 en la Pista de Reputación.{fr}Une fois par manche :\\n\\nVous pouvez jouer une Blessure de côté comme une carte valant +3.\\n\\nSi votre réputation est négative, ajoutez la moitié de votre valeur de réputation, arrondie au supérieur (x=7).\\n\\nAu prochain tour uniquement :\\n\\nGagnez +1 sur la Piste de Réputation.{pt-br}Uma vez por rodada:\\n\\nVocê pode jogar um Ferimento de lado como uma carta de +3.\\n\\nSe sua reputação for negativa, adicione metade do valor de reputação, arredondado para cima (x=7).\\n\\nApenas no próximo turno:\\n\\nGanhe +1 na Trilha de Reputação.{de}Einmal pro Runde:\\n\\nDu darfst eine Wunde seitlich als Karte mit +3 spielen.\\n\\nIst dein Ruf negativ, addiere die Hälfte deines Rufwerts, aufgerundet (x=7).\\n\\nNur im nächsten Zug:\\n\\nErhalte +1 auf der Rufleiste.",
							["9d866a"]="{en}Double your Armor when assigning damage. Gain 1 extra Wound per damage source to your hand and 2 to the discard pile. Knock Out requires 1 extra Wound. After combat, throw out Wounds equal to defeated enemies. Place this skill into the Source. A friendly Knight gains 1 Block or Block equal to your unsigned Reputation. Return face down at the start of next turn.{it}Raddoppia l'Armatura nell'assegnazione dei danni. Per ogni fonte di danno, ricevi 1 Ferita extra in mano e 2 negli scarti. Per lo Svenimento serve 1 Ferita extra. Dopo il combattimento, elimina tante Ferite quanti nemici hai sconfitto. Metti l'abilità nella Fonte. Un Cavaliere amico ottiene Blocco 1 o Blocco pari al valore assoluto della tua Reputazione. Restituiscila coperta all'inizio del prossimo turno.{ru}Удвойте свою Броню при распределении урона. За каждый источник урона получите дополнительно 1 Рану в руку и 2 в сброс. Для нокаута требуется на 1 Рану больше. После боя удалите столько Ран, сколько врагов было побеждено. Поместите этот навык в Источник. Дружественный Рыцарь-маг получает 1 Блок или Блок, равный абсолютному значению вашей Репутации. В начале следующего хода верните навык лицом вниз.{zh-tw}分配傷害時，你的護甲加倍。每個傷害來源額外獲得 1 張創傷到手牌、2 張創傷到棄牌堆。被擊倒需要多 1 張創傷。戰鬥後，移除等同於被擊敗敵人數量的創傷。將此技能放入魔力源。友方魔法騎士獲得 1 點格擋，或等同於你聲望絕對值的格擋。下一回合開始時將此技能面朝下歸還。{zh-cn}分配伤害时，你的护甲加倍。每个伤害来源额外获得 1 张创伤到手牌、2 张创伤到弃牌堆。被击倒需要多 1 张创伤。战斗后，移除等同于被击败敌人数量的创伤。将此技能放入魔力源。友方魔法骑士获得 1 点格挡，或等同于你声望绝对值的格挡。下一回合开始时将此技能面朝下归还。{ko}피해를 배정할 때 방어력을 두 배로 계산합니다. 피해 원천마다 손에 부상 1장을 추가로 받고 버린 카드 더미에 2장을 받습니다. 쓰러지려면 부상 1장이 더 필요합니다. 전투 후 처치한 적 수만큼 부상을 제거합니다. 이 스킬을 마나 원천에 놓습니다. 아군 마법기사는 방어 1 또는 당신의 평판 절댓값만큼 방어를 얻습니다. 다음 차례 시작에 뒷면으로 되돌립니다.{es}Duplica tu Armadura al asignar daño. Recibe 1 Herida adicional en tu mano y 2 en el descarte por cada fuente de daño. Quedar Inconsciente requiere 1 Herida adicional. Después del combate, elimina tantas Heridas como enemigos derrotados. Coloca esta habilidad en la Fuente. Un Caballero aliado obtiene 1 Bloqueo o Bloqueo igual al valor absoluto de tu Reputación. Devuélvela boca abajo al comienzo del siguiente turno.{fr}Doublez votre Armure lors de l’attribution des dégâts. Pour chaque source de dégâts, gagnez 1 Blessure supplémentaire en main et 2 dans la défausse. Être Assommé nécessite 1 Blessure supplémentaire. Après le combat, retirez autant de Blessures que d’ennemis vaincus. Placez cette compétence dans la Source. Un Chevalier allié gagne 1 Blocage ou un Blocage égal à la valeur absolue de votre Réputation. Remettez-la face cachée au début du prochain tour.{pt-br}Dobre sua Armadura ao atribuir dano. Para cada fonte de dano, receba 1 Ferimento extra na mão e 2 na pilha de descarte. Ser Nocauteado exige 1 Ferimento extra. Após o combate, remova Ferimentos em quantidade igual aos inimigos derrotados. Coloque esta habilidade na Fonte. Um Cavaleiro aliado ganha 1 Bloqueio ou Bloqueio igual ao valor absoluto da sua Reputação. Devolva-a virada para baixo no início do próximo turno.{de}Verdopple deine Rüstung beim Zuweisen von Schaden. Erhalte pro Schadensquelle 1 zusätzliche Wunde auf die Hand und 2 in den Ablagestapel. Für das K.-o.-Gehen ist 1 zusätzliche Wunde nötig. Entferne nach dem Kampf so viele Wunden, wie Gegner besiegt wurden. Lege diese Fertigkeit in die Quelle. Ein verbündeter Ritter erhält 1 Block oder Block in Höhe des Absolutwerts deines Rufs. Lege sie zu Beginn des nächsten Zuges verdeckt zurück.",
							["adf8ab"]="{en}Once a turn:\n\nPay a mana of any color and throw away a Wound from your hand. Also draw a card.{it}Una volta per turno:\n\nPaga un mana di qualsiasi colore ed elimina una Ferita dalla mano. Pesca anche una carta.{ru}Один раз в ход:\n\nПотратьте ману любого цвета и удалите карту раны с руки. Возьмите одну карту.{zh-tw}每回合一次：\n\n支付一点任意颜色的魔力，从手牌中去除一张创伤卡，抽一张卡牌。{zh-cn}每回合一次：\n\n支付一点任意颜色的魔力，从手牌中去除一张创伤卡，抽一张卡牌。{ko}차례에 한번:\n\n아무 색상 마나를 지불하고 손에 든 부상 하나를 제거한다. 추가로 카드 1장을 뽑는다.{es}Una vez por Turno:\n\nPaga un maná de cualquier color y tira una herida de tu mano. También roba una carta.{fr}Une fois par Tour:\n\nPayez un mana de n'importe quelle couleur et jetez une Blessure de votre main. Piochez également une carte.{pt-br}Uma vez por Turno:\n\nPague uma mana de qualquer cor e jogue fora um Ferimento da sua mão. Também compre uma carta.{de}Einmal pro Zug:\n\nBezahle ein Mana beliebiger Farbe und wirf eine Wundenkarte aus deiner Hand ab. Ziehe außerdem eine Karte."}

local competitiveSkillStateTargetByGUID={
	["3fba07"]="d90de4", --Arythea: Ritual of Pain -> Healing Ritual
	["4ac9f6"]="19daf9", --Braevalar: Nature's Vengeance
	["3b3273"]="3bd08e", --Goldyx: Source Opening -> Source Freeze
	["725de9"]="958209", --Krang: Mana Enhancement -> Mana Suppression
	["55e5e5"]="676856", --Norowas: Calming the Weather -> Prayer of the Weather
	["818aea"]="c4546c", --Tovak: Mana Overload -> Mana Exploit
	["564392"]="a92d73", --Wolfhawk: Howl of the Pack -> Wolf's Howl
	["784a07"]="6f8b36", --Coral
	["ebbbfc"]="335290", --Ymirgh
	["a598f6"]="e68fed", --Jormund: Serenity of the Elements -> Fury of the Elements
	["b13d5f"]="676855", --Mevok: Abysal Mana Growth -> Reverant Protector
	["b66704"]="6133e1", --Malek: Blood Moon Wane -> Blood Moon Rise
	["9d866a"]="c82406", --Duscenia: Hidden in Foliage -> Organic Defence
	["68f864"]="036e6b"  --Zirtae: Athena's Guile -> Hade's Resentment
}

-- Static trap art in die-result order; Data is loaded before Events.
local TRAP_IMAGES_BY_BAG={
	[monsterPiles.pyramidTrap]={
		"https://steamusercontent-a.akamaihd.net/ugc/9508097467808968985/1AD863210453EFF576A15527777E7C5E31F9EC93/", -- Gold
		"https://steamusercontent-a.akamaihd.net/ugc/13810202743907142900/76AF5A7290CA73D540748F724C7BE2B2E5A777C5/", -- Black
		"https://steamusercontent-a.akamaihd.net/ugc/14739918052302431123/46BE9CE8E240D292A486F5A7CCD623D9880626D6/", -- Red
		"https://steamusercontent-a.akamaihd.net/ugc/13951722604068836390/C3578979A8A14BF4F10ACC0A49B0EF95B171BBD9/", -- Green
		"https://steamusercontent-a.akamaihd.net/ugc/10610671779031444146/6E1CFD8561A99C833C63A96110899BBA3267275E/", -- Blue
		"https://steamusercontent-a.akamaihd.net/ugc/12287773203439696041/71B8553A65F222526279CD17461A9EBA9657154C/" -- White
	},
	[monsterPiles.zigguratTrap]={
		"https://steamusercontent-a.akamaihd.net/ugc/10191292085001539923/E38D99F821EA897C948D77925F4D7651A8BA9F8F/", -- Gold
		"https://steamusercontent-a.akamaihd.net/ugc/17636661188554526922/7DC7714EA95B3B4517E3105CAD85A111C2878B63/", -- Black
		"https://steamusercontent-a.akamaihd.net/ugc/11039385731712809880/156DE139292E6D662CD5549B6053DA4326DF2836/", -- Red
		"https://steamusercontent-a.akamaihd.net/ugc/10752341567973322991/65535F357B15C26D51E62C3C8A39DBE4D26EE9A6/", -- Green
		"https://steamusercontent-a.akamaihd.net/ugc/17579437605089059358/89A6345E965E798021FA181063DE02FF79B9C7A5/", -- Blue
		"https://steamusercontent-a.akamaihd.net/ugc/9254811815622642090/26E41B4769CC5BDBF5B22A14B31295C35106B8B1/" -- White
	}
}

function __onObjectLeaveContainer_raw(bag, obj)
	obj=eventsLiveObject(obj)
	if obj==nil then return end
	bag=eventsLiveObject(bag)
	protectedTurnOrderTokenRecord(obj.guid,"Left container="..tostring(bag and bag.guid),obj)
	if bag~=nil and obj~=nil and bag.guid==GUID.bag.apocalypseQuestTokens then
		if gStates.apocalypseQuestTokenGUIDs==nil or gStates.apocalypseQuestTokenInBag==nil then apocalypseQuestTokenBagSetup() end
		if gStates.apocalypseQuestTokenGUIDs[obj.guid]==true then gStates.apocalypseQuestTokenInBag[obj.guid]=false end
	end
	applyAltViewAngle(obj)
	scheduleContainerDeckDescriptionRefresh(bag)
	scheduleContainerEndRoundStateRefresh(bag)
	--Manual Coral draw: a player-dragged card is held immediately after it leaves the Deed Deck.
	--Scripted takeObject/deal calls also leave the Deck, but are not held, so they pass through untouched.
	if bag~=nil and obj.type=="Card" and obj.guid~=GUID.card.quickWitted and coralDrawPending==nil and bagSearch~=bag.guid then
		local playerIndex=coralManualQuickWittedLeaveSource(bag)
		if playerIndex~=nil then
			local seatPos=turnOrder[playerIndex].seatPos
			local deckGuid=bag.guid
			local objectGUID=obj.guid
			safeWaitFrames("Events",function()
				local currentObject=getObjectFromGUID(objectGUID)
				if currentObject==nil then return end
				local playerColor=currentObject.held_by_color
				if playerColor~=nil and playerColor~="" and coralDrawPending==nil then
					local authorized=legalPlayerCheck(playerColor, seatPos, "NoDummyException")==true
					coralRestoreManualDraw(playerIndex, deckGuid, currentObject, authorized)
				end
			end, 3)
		end
	end
	--Swap stateful Co-op skills to their competitive face when drawn in a competitive game.
	--Keep the expected replacement GUID in one lookup so additions are explicit and state wiring is auditable.
	local expectedCompetitiveGUID=competitiveSkillStateTargetByGUID[obj.guid]
	if expectedCompetitiveGUID~=nil and (gStates.coop==0 or gStates.WarOfFourComp==true) and gStates.firstStarted==true then
		local coopGUID=obj.guid
		--A player may hold the token as long as they like. Wait without a timeout and re-acquire by GUID
		--so the conversion cannot expire or dereference stale Object userdata.
		safeWaitFrames("Events",function() safeWaitCondition("Events.coopSkillState",function()
			local coopSkill=getObjectFromGUID(coopGUID)
			if coopSkill==nil then return end
			local locking=coopSkill.setState(2)
			if locking~=nil then
				--setState destroys the old Coop object and creates the competitive-state GUID. Combat cleanup
				--may already have captured the old GUID, so retain the live replacement for that delayed callback.
				skillStateReplacement=skillStateReplacement or {}
				skillStateReplacement[coopGUID]=locking.guid
				if locking.guid~=expectedCompetitiveGUID then
					log("Competitive Skill state mismatch for "..tostring(coopGUID)..": expected "..tostring(expectedCompetitiveGUID)..", got "..tostring(locking.guid))
				end
			end
			if locking~=nil and gStates.mageSkills~=nil and gStates.mageSkills[coopGUID]~=nil then
				gStates.mageSkills[locking.guid]=gStates.mageSkills[coopGUID]
				gStates.mageSkills[coopGUID]=nil
			end
			local replacementGUID=locking~=nil and locking.guid or nil
			safeWaitFrames("Events",function()
				local replacement=replacementGUID~=nil and getObjectFromGUID(replacementGUID) or nil
				if replacement~=nil then replacement.lock() end
				--setState replaces the object/GUID and clears its object UI. Rebuild reward Claim buttons on the live state.
				if gStates.skillButtons~=nil and gStates.skillButtons>0 then skillButtonActivate() end
				if coopCompSkillBoundaryActive()==true then refreshCoopCompSkillWarnings() end
			end, 2)
		end, function()
			local coopSkill=getObjectFromGUID(coopGUID)
			return coopSkill==nil or coopSkill.resting
		end) end, 10)
	end
	if gStates.playerCount==1 and soloDescription[obj.guid]~=nil then
		obj.setDescription(soloDescription[obj.guid])
	end

	--randomizes Volker's Reminder Token
	if bag~=nil and bag.guid==GUID.bag.volkareReminder then
		volkareTokenRandomize(obj)
	end

	--randomizes Pyramid and Ziggurat Trap Tokens
	if bag~=nil and (bag.guid==monsterPiles.pyramidTrap or bag.guid==monsterPiles.zigguratTrap) then
		local trapGUID=obj.guid
		local trapBagGUID=bag.guid
		--roll volkares dice and read result
		local randomTrap=math.random(6)
		local damageAdjust=0
		if trapBagGUID==monsterPiles.pyramidTrap then damageAdjust=1 end
		safeWaitFrames("Events",function() safeWaitCondition("Events.trapEnter",function()
			local trap=getObjectFromGUID(trapGUID)
			if trap~=nil then
				trap.setCustomObject({image=TRAP_IMAGES_BY_BAG[trapBagGUID][randomTrap]})
				if gStates.monsterPerks[trapGUID]==nil then gStates.monsterPerks[trapGUID]={} end
				if randomTrap==1 then gStates.monsterPerks[trapGUID].attack={M={4+damageAdjust}} end
				if randomTrap==2 then gStates.monsterPerks[trapGUID].brutal=true gStates.monsterPerks[trapGUID].cumbersome=true	gStates.monsterPerks[trapGUID].attack={P={4+damageAdjust}} end
				if randomTrap==3 then gStates.monsterPerks[trapGUID].attack={F={2+damageAdjust}} end
				if randomTrap==4 then gStates.monsterPerks[trapGUID].poison=true gStates.monsterPerks[trapGUID].attack={P={3+damageAdjust}} end
				if randomTrap==5 then gStates.monsterPerks[trapGUID].attack={I={2+damageAdjust}} end
				if randomTrap==6 then gStates.monsterPerks[trapGUID].swiftness=true gStates.monsterPerks[trapGUID].attack={P={3+damageAdjust}} end
				trap.reload()
				if resourceCardsSourceChanged~=nil then resourceCardsSourceChanged() end
			end
		end, function()
			local trap=getObjectFromGUID(trapGUID)
			return trap==nil or trap.resting
		end) end, 2)
	end

	--Give warning when drawing Terain tiles from the reserve.
	if bag~=nil and (bag.guid==GUID.bag.terrain.leftCountry or bag.guid==GUID.bag.terrain.leftCore) and gStates.firstStarted==true then
		obj.setName("excess")
		if getObjectFromGUID(GUID.bag.terrain.stack).getQuantity()>0 then
			broadcastToAll("{en}The Rules say you should only access these when the main pile is empty.{it}Le regole consentono di accedere a questi solo quando la pila principale è vuota.{ru}Правила гласят, что к ним можно обращаться только тогда, когда основная стопка пуста.{zh-tw}规则说只有当菜单是空的时才能访问这些{zh-cn}规则说只有当菜单是空的时才能访问这些{ko}메인 더미가 비어있을 때만 접근 가능합니다{es}Las Reglas dicen que solo debes acceder a ellas cuando la pila principal esté vacía.{fr}Les règles disent que vous ne devez y accéder que lorsque la pile principale est vide.{pt-br}As Regras dizem que você deveria apenas acessar estas quando a pilha principal está vazia.{de}Die Regeln besagen, dass man auf diese nur zugreifen darf, wenn der Hauptstapel leer ist.", positionToColor(gStates.turnNumber))
		end
	end

	--Use new monster pug images
	if gStates.useAlternatePugs==true and monsterPugs[obj.guid]~=nil and monsterPugs[obj.guid].alternate~=nil and monsterPugs[obj.guid].alternate~="" then
		obj.setCustomObject({image=monsterPugs[obj.guid].alternate})
	end

	--Use original monster pug images
	if gStates.useAlternatePugs==false and monsterPugs[obj.guid]~=nil and monsterPugs[obj.guid].original~=nil and monsterPugs[obj.guid].original~="" then
		obj.setCustomObject({image=monsterPugs[obj.guid].original})
	end

	--refreshTokenContainerPresentation reapplies monster-bag ALT orientation after setting the final scale.
	refreshTokenContainerPresentation(bag, obj, "exit")
end

local bagSearchGeneration={}
function __onObjectSearchStart_raw(object, player_color)
	if object==nil or object.guid==nil then return end
	local guid=object.guid
	local serial=(bagSearchGeneration[guid] or 0)+1
	bagSearchGeneration[guid]=serial
	--Keep the delayed handoff: when a player opens a second bag without closing the first,
	--the first bag's SearchEnd may arrive after this SearchStart. The later commit lets the new bag win.
	safeWaitFrames("Events",function()
		if bagSearchGeneration[guid]~=serial then return end
		bagSearch=guid
	end, 5)
end
function __onObjectSearchEnd_raw(object, player_color)
	local guid=object~=nil and object.guid or nil
	if guid==nil then
		bagSearchGeneration={}
		bagSearch=nil
		return
	end
	--Advance the generation so a delayed start for this bag cannot commit after the search has ended.
	bagSearchGeneration[guid]=(bagSearchGeneration[guid] or 0)+1
	--An old bag ending must not clear a newer bag that has already become the active search.
	if bagSearch==guid then bagSearch=nil end
end

function __onObjectRandomize_raw(randomize_object, player_color)
	if randomize_object.type=="Bag" or randomize_object.type=="Deck" then safeWaitFrames("Events",function() refreshTokenContainerPresentation(randomize_object, "dud", "shuffle") end, 5) end
	if randomize_object.type=="Deck" and gStates~=nil and gStates.firstStarted==true then standardDeckCycleClearIfDeckShuffled(randomize_object) end
	--If Coral's Deed Deck is manually shuffled, restore Quick Witted to the bottom after the shuffle settles.
	if randomize_object.type=="Deck" then
		for _, playerDetails in pairs(turnOrder) do
			if playerDetails.mage=="Coral" and playerDetails.mage~=gStates.positionMageKnight[5] and playerDetails.dropoutState==nil then
				local deedZone=getObjectFromGUID(deedDeckZones[playerDetails.seatPos])
				if deedZone~=nil then
					local coralDeck=false
					for _, obj in pairs(deedZone.getObjects()) do if obj.guid==randomize_object.guid then coralDeck=true break end end
					if coralDeck==true then
						for _, cardData in pairs(randomize_object.getObjects()) do
							if cardData.guid==GUID.card.quickWitted then
								scheduleCoralQuickWittedBottom(5)
								break
							end
						end
					end
				end
				break
			end
		end
	end

	if randomize_object.type=="Dice" and gStates~=nil and gStates.apocalypseQuestRollDice~=nil and gStates.apocalypseQuestRollDice[randomize_object.guid]==true then return end
	if randomize_object.type=="Dice" then
		--R/shake waits for the final resting face, then updates existing mirrors in place when possible.
		if scheduleMirrorRandomizeSync(randomize_object, "mirrored Source die randomized")~=true then scheduleRealSourceRefresh(randomize_object, "real Source die randomized", true) end
		pulseSourceRandomizeFences()
	end
end

cardEffectRotationGeneration={}
-- Claim/remove buttons come from the shared card button builder. Face changes
-- should update their visibility without rebuilding other object UI (notably
-- Resource Tracker choices or pending Quest decisions).
local function refreshCardClaimFaceVisibility(card)
	if card==nil or card.type~="Card" then return end
	local active=card.is_face_down==true and "false" or "true"
	for _,node in ipairs(card.UI.getXmlTable() or {}) do
		local attrs=node.attributes
		if node.tag=="Button" and attrs~=nil and type(attrs.id)=="string"
			and attrs.id:sub(1,#card.guid)==card.guid
			and (attrs.onClick=="global/processCardClaim"
				or attrs.onClick=="global/removeTactic") then
			card.UI.setAttribute(attrs.id,"active",active)
		end
	end
end

refreshCardEffectAfterRotation=function(cardGUID)
	if cardGUID==nil then return end
	cardEffectRotationGeneration[cardGUID]=(cardEffectRotationGeneration[cardGUID] or 0)+1
	local generation=cardEffectRotationGeneration[cardGUID]
	--onObjectRotate can fire before TTS has finished applying a Q/E rotation. Give the
	--transform a frame to start, then read the actual card angle once the object is resting.
	safeWaitFrames("Events",function()
		local card=getObjectFromGUID(cardGUID)
		if card==nil or cardEffectRotationGeneration[cardGUID]~=generation then return end
		safeWaitCondition("Events.cardRotate",function()
			if cardEffectRotationGeneration[cardGUID]~=generation then return end
			local settledCard=getObjectFromGUID(cardGUID)
			if settledCard==nil then return end
			if cardGUID==GUID.card.bannerOfCommandToken then bannerOfCommandDecal() end
			if cardGUID==meditationTranceCardGUID then
				refreshMeditationTrance()
			elseif isSteadyTempoGUID(cardGUID)==true then
				steadyTempoRefreshCard(cardGUID)
			elseif cardGUID==tacticCard[2] and cardInPlayerPlayArea(cardGUID)==true then
				dayTactic2ButtonActivate()
			end
		end, function()
			local settlingCard=getObjectFromGUID(cardGUID)
			return cardEffectRotationGeneration[cardGUID]~=generation or settlingCard==nil or settlingCard.resting==true
		end, 2, function()
			--If physics never reports resting, still refresh from the card's current real angle.
			if cardEffectRotationGeneration[cardGUID]~=generation then return end
			local settledCard=getObjectFromGUID(cardGUID)
			if settledCard==nil then return end
			if cardGUID==GUID.card.bannerOfCommandToken then bannerOfCommandDecal() end
			if cardGUID==meditationTranceCardGUID then refreshMeditationTrance()
			elseif isSteadyTempoGUID(cardGUID)==true then steadyTempoRefreshCard(cardGUID)
			elseif cardGUID==tacticCard[2] and cardInPlayerPlayArea(cardGUID)==true then dayTactic2ButtonActivate() end
		end)
	end, 1)
end

--TTS calls this before a player's Q/E/F rotation; returning false cancels an unwanted flip.
function __tryObjectRotate_raw(object,spin,flip,player_color,old_spin,old_flip)
	return combatDefeatRejectManualFlip(object,flip,old_flip)
end

function __onObjectRotate_raw(object, spin, flip, player_color, old_spin, old_flip)
	if object==nil then return end
    resourceCardsObjectMoved(object)
	if terrainTiles[object.guid]~=nil then runtimeMapInvalidateTerrain() end
	if apocalypseDragonGroundHeadToken~=nil and select(1,apocalypseDragonGroundHeadToken(object.guid))==true then
		local _,dragonHeadName=apocalypseDragonGroundHeadToken(object.guid)
		local dragonHeadOwner=dragonHeadName~=nil and apocalypseDragonGroundHeadOwner(dragonHeadName) or nil
		safeWaitFrames("Events",function()
			apocalypseDragonRefreshGroundAttackSuppression()
			if dragonHeadOwner~=nil then apocalypseDragonRefreshGroundFameGain(dragonHeadOwner) end
			mainUIUpdate("Dragon Head Flipped")
		end,1)
	end
	if gStates.gameScenario=="Against the Horsemen Blitz" and terrainTiles[object.guid]~=nil then
		safeWaitFrames("Events",function() againstHorsemenRefreshReveals() end,2)
	end
	--Quest enemy tokens can be manually flipped while waiting on a Quest card. Refresh only
	--an existing Quest Attack control after TTS has applied the new face.
	if monsterPugs[object.guid]~=nil then
		combatDefeatGuardManualFlip(object,flip,old_flip)
		apocalypseQuestScheduleEnemyAttackButtonOrientation(object.guid)
		refreshCityRevealForMonster(object.guid)
	end
	if object.guid=="02f996" or object.guid=="a4777c" or object.guid=="963031" then
		local tokenGUID=object.guid
		safeWaitFrames("Events",function()
			local token=getObjectFromGUID(tokenGUID)
			if token~=nil then apocalypseQuestSiteTokenDropped(token) end
		end, 2)
		return
	end
	if object.type=="Dice" then
		--Q/E-style player rotation does not cause a collision event, so mirror it explicitly after TTS applies the new face.
		if scheduleMirrorFaceSync(object, "mirrored Source die rotated")~=true then scheduleRealSourceRefresh(object, "real Source die rotated", false) end
		return
	end
	if object.type~="Card" then return end
	local cardGUID=object.guid
    if cardGUID=="2eb8e8" then
        -- The new face may not yet be applied when onObjectRotate fires.
        callOfferScheduleSpellCheck()
    end
    if gameCards[cardGUID]~=nil and (gameCards[cardGUID].resourceKey=="training" or gameCards[cardGUID].resourceKey=="artifactBookOfWisdom") then trainingOfferScheduleCardCheck() end
    if gameCards[cardGUID]~=nil and (gameCards[cardGUID].resourceKey=="magicTalent" or gameCards[cardGUID].resourceKey=="bloodOfAncients" or cardGUID=="085e68") then magicTalentScheduleCheck() end
	if cardGUID==meditationTranceCardGUID or isSteadyTempoGUID(cardGUID)==true
		or cardGUID==tacticCard[2] or cardGUID==GUID.card.bannerOfCommandToken then
		refreshCardEffectAfterRotation(cardGUID)
	end
	-- The face state is settled after the rotate callback, including Q/E flips
	-- while the card is being held. Preserve buttons' ownership and state.
	safeWaitFrames("Events",function()
		local card=getObjectFromGUID(cardGUID)
		if card~=nil then
			refreshCardClaimFaceVisibility(card)
			-- The rotate event can precede the actual flip. Reconcile Artifact
			-- controls and red-X markers only after the new face is applied.
			local data=gameCards~=nil and gameCards[cardGUID] or nil
			if data~=nil and data.cardType=="Artifact" and data.full==nil then
				resourceCardsObjectMoved(card,true)
				resourceCardsMaximalEffectOffDrop(card)
			end
		end
	end,2)
	if gStates~=nil and gStates.apocalypseQuestCardGUIDs~=nil
		and gStates.apocalypseQuestCardGUIDs[cardGUID]==true then
		-- Quest action choices have their own guarded refresh; regenerate them
		-- only on a face-up card without changing its unresolved Quest state.
		safeWaitFrames("Events",function() apocalypseQuestRefreshOfferButtons() end,2)
	end
end

function __onPlayerConnect_raw(player)
	syncMageKnightSeatTeams()
	--Late joiners/color changes can lose Global UI visibility. Reassert the current runtime filters only.
	safeWaitFrames("Events",function() reassertGlobalUIVisibility() end,2)
end

function __onPlayerChangeColor_raw(color)
	syncMageKnightSeatTeams()
	if gStates.firstStarted==true then
		refreshPlayerSeatColors()
		outOfTurnUIStateKey=nil
		mainUIUpdate("Player Changed Colour")
	end
	--Seating is the other point where TTS has historically lost XML visibility for a client.
	safeWaitFrames("Events",function() reassertGlobalUIVisibility() end,2)
end

function __onObjectNumberTyped_raw(object, player_color, number, alt)
	--Number keys directly choose a die face without a collision event.
	if object~=nil and object.type=="Dice" then
		if scheduleMirrorFaceSync(object, "mirrored Source die number-selected")~=true then scheduleRealSourceRefresh(object, "real Source die number-selected", false) end
	end
	--Typing a number over Coral's Deed Deck is also a manual draw. Suppress the native action and use the same Quick Witted choice.
	local playerIndex=coralManualQuickWittedDeck(object)
	if playerIndex~=nil and number~=nil and number>0 then
		if legalPlayerCheck(player_color, turnOrder[playerIndex].seatPos, "NoDummyException")~=true then return true end
		local drawCount=math.min(number, object.getQuantity())
		if drawCount>0 and coralDrawPending==nil then showCoralDrawChoice(playerIndex, drawCount, "DrawOne") end
		return true
	end
	if object.getGMNotes()=="Wound Cards" or object.getGMNotes()=="Poison Cards" then
		local conversion={["Poison Cards"]="DealPoison", ["Wound Cards"]="DealWound"}
		for a=1, number, 1 do
			safeWaitTime("Events",function() DealWound({guid=object.guid, player={color=player_color}, id=conversion[object.getGMNotes()]}) end, a/10)
		end
		return true
	end
end

local maintenanceWait=nil
local minimumSafeLiftHeight=0.1

normalizePlayerLiftHeight=function()
	--Player.lift_height is a writable TTS Player member. Correct only unsafe values so the mod does not
	--fight a player's preferred setting once it already clears the scripting zones.
	for _, color in pairs(Player.getAvailableColors()) do
		local player=Player[color]
		if player~=nil and player.lift_height~=-1 and player.lift_height<minimumSafeLiftHeight then
			player.lift_height=minimumSafeLiftHeight
		end
	end
end

__maintenanceTick_raw=function()
	refreshCityRevealControls()
	normalizePlayerLiftHeight()
end

function maintenanceTick()
	safeCallback("maintenanceTick", function() __maintenanceTick_raw() end)
	maintenanceWait=safeWaitTime("Events",maintenanceTick, 2)
end

startMaintenanceTick=function()
	if maintenanceWait~=nil then Wait.stop(maintenanceWait) end
	maintenanceWait=safeWaitTime("Events",maintenanceTick, 2)
end

--stop crystal entering command token bag
function __filterObjectEnterContainer_raw(container, enter_object)
	if protectedObjectCanEnterContainer(container,enter_object)==false then return false end
	if container.getGMNotes()=="Command Tokens" and enter_object.getGMNotes()~="Command Token" then return false end
	if container.getGMNotes()=="Skills" and skillTokens[enter_object.guid]==nil then return false end
	return true -- Allows object to enter.
end

-- Final load composition includes Fame/Reputation recovery after the base table/UI restoration.
function __onLoad_raw(saved_data, loaded_data)
	return fameReputationOnLoadRaw(saved_data,loaded_data)
end
