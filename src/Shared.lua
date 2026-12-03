-- Module-private helpers. Predeclared so forward references keep resolving locally.
local joinLangParse

-- Shared-module private helpers. Predeclared so forward references keep resolving locally.
local rewindTransactionForceRelease

-- Shared helpers used by more than one Global source module.
-- Keep subsystem-owned game logic in its owning module.

-- Core runtime state. Current saved data replaces these tables during onLoad.
turnOrder={}
gStates={}
warningColor={1,0.8,0.2}

-- Shared setup-only staging grid. Recalculate from setup choices and the static grid
-- config, never from saved positions of enemies temporarily moved to player combat areas.
function scenarioDiscGridVolkareEnabled()
	return gStates~=nil and gStates.volkareCampAsCity==true and gStates.removeLostLegionExpansion~=true and
		gStates.gameScenario~="The War of Four" and gStates.gameScenario~="Volkare's Return" and
		gStates.gameScenario~="Volkare's Return Blitz" and gStates.gameScenario~="Volkare's Quest"
end

function scenarioDiscGridLeaderPresence()
	if gStates==nil or gStates.removeShadesOfTezlaMonsters==true then return false,false end
	local scenario=gStates.gameScenario
	local both=scenario=="Life and Death" or scenario=="The War of Four" or scenario=="Ultimate Conquest"
	return both or scenario=="The Realm of the Dead Blitz",
		both or scenario=="The Hidden Valley Blitz"
end

function scenarioDiscGridPosition(owner)
	if scenarioDiscGrid==nil or gStates==nil then return nil end
	local dark,elem=scenarioDiscGridLeaderPresence()
	local leaders=dark or elem
	local dragon=apocalypseDragonComponentsNeeded()==true
	local volkareNeeded=scenarioDiscGridVolkareEnabled()
	local cells={}
	local controlLeft=scenarioDiscGrid.controlSide~="right"
	if dragon then
		local core=leaders and 2 or (controlLeft and 3 or 1)
		cells.Death={core,1}
		cells.Pestilence={core+1,1}
		cells.Famine={core,2}
		cells.War={core+1,2}
		local outer=leaders and (controlLeft and 1 or 4) or (controlLeft and 2 or 3)
		cells.Control={outer,1}
		if volkareNeeded then cells.Volkare={outer,2} end
		if leaders then
			local col=controlLeft and 4 or 1
			if dark then cells.DarkCrusader={col,1} end
			if elem then cells.Elementalist={col,2} end
		end
	elseif leaders then
		if volkareNeeded then
			if dark then cells.DarkCrusader={4,1} end
			if elem then cells.Elementalist={4,2} end
			cells.Volkare={3,2}
		else
			-- A leader-only pair is horizontal; combined layouts stack them vertically.
			if dark then cells.DarkCrusader={elem and 3 or 4,1} end
			if elem then cells.Elementalist={4,1} end
		end
	elseif volkareNeeded then
		cells.Volkare={4,2}
	end
	local cell=cells[owner]
	if cell==nil then return nil end
	local o=scenarioDiscGrid.topRight
	return {o[1]-(4-cell[1])*scenarioDiscGrid.spacingX,o[2],o[3]-(cell[2]-1)*scenarioDiscGrid.spacingZ}
end

-- Army positions are one centred horizontal row outside the owning disc.
-- Keep the first slot at -2.5 even before the remainder of a leader's army is known.
-- Once total is known, distribute ALL pieces (including the leader) across the 5-unit span.
function scenarioDiscGridArmyPosition(owner,index,height,total)
	local disc=scenarioDiscGridPosition(owner)
	if disc==nil then return nil end
	local config=scenarioDiscGrid
	index=math.max(1,math.floor(tonumber(index) or 1))
	total=math.max(index,math.floor(tonumber(total) or index))
	local offsetX=-(config.armySpanX/2)
	if total>1 then offsetX=offsetX+((index-1)*config.armySpanX/(total-1)) end
	local outward=disc[3]==config.topRight[3] and 1 or -1
	return {disc[1]+offsetX,(height or 1.5)+((index-1)*config.armyRiseY),
		disc[3]+outward*config.armyOffsetZ}
end

-- A City scripting zone must cover both the disc and its outward army row.
-- Ordinary City zones retain their original transforms.
function scenarioDiscGridZoneTransform(owner)
	local disc=scenarioDiscGridPosition(owner)
	if disc==nil then return nil,nil end
	local config=scenarioDiscGrid
	local outward=disc[3]==config.topRight[3] and 1 or -1
	return {disc[1],1.4,disc[3]+outward*(config.armyOffsetZ/2)},
		{x=math.max(7.5,config.armySpanX+2.0),y=1,z=config.armyOffsetZ+6.7}
end

---@overload fun(scope: "SetupGame", container: any, params: table): any
function safeTakeObject(scope, container, params)
	local ref=type(params)=="table" and (params.guid or params.index) or "unknown"
	if container==nil then
		if scope=="SetupGame" then error("SetupGame missing required container while taking "..tostring(ref),2) end
		return nil
	end
	return container.takeObject(safeObjectCallbackParams(scope,params))
end

function safeSpawnObject(scope, params)
	return spawnObject(safeObjectCallbackParams(scope,params))
end


function safeWaitFrames(scope, callback, frames)
	local label=automaticLuaAsyncLabel(scope,"Wait.frames")
	return Wait.frames(safeAsyncCallback(label,callback),frames)
end

function safeWaitTime(scope, callback, seconds, repetitions)
	local label=automaticLuaAsyncLabel(scope,"Wait.time")
	if repetitions==nil then return Wait.time(safeAsyncCallback(label,callback),seconds) end
	return Wait.time(safeAsyncCallback(label,callback),seconds,repetitions)
end

function safeWaitCondition(scope, callback, condition, timeout, timeoutCallback)
	local label=automaticLuaAsyncLabel(scope,"Wait.condition")
	--Wait.condition predicates can run every frame while objects are moving. Keep that hot poll native;
	--only the one-shot success/timeout callbacks need the automatic error boundary.
	local safeCallbackRun=safeAsyncCallback(label,callback)
	local safeTimeout=timeoutCallback~=nil and safeAsyncCallback(label.." timeout",timeoutCallback) or nil
	if timeout==nil then return Wait.condition(safeCallbackRun,condition) end
	if safeTimeout==nil then return Wait.condition(safeCallbackRun,condition,timeout) end
	return Wait.condition(safeCallbackRun,condition,timeout,safeTimeout)
end

-- Shared play-area cleanup primitives. Callers own game-rule policy and
-- completion (turn rewards, encounter advancement), not the transfers.
playAreaCleanup={}

function playAreaCleanup.begin(seat,mode)
	local current=gStates.playAreaCleanup
	if current~=nil then
		if current.seat~=seat or current.mode~=mode then error("Another play-area cleanup is active") end
		return current
	end
	current={seat=seat,mode=mode}
	gStates.playAreaCleanup=current
	return current
end

function playAreaCleanup.finish(scope)
	if gStates~=nil and gStates.playAreaCleanup==scope then gStates.playAreaCleanup=nil end
end

function playAreaCleanup.active()
	if gStates==nil then return false end
	-- Keep existing locks on legacy transition saves and reward boundaries.
	local site=gStates.zigguratPyramidEncounter
	return gStates.playAreaCleanup~=nil or gStates.preEndTurn==true
		or (site~=nil and site.phase=="transition")
end

function playAreaCleanup.mergePermitted(destination,source)
	local permit=playAreaCleanup.mergePermit
	return permit~=nil and gStates~=nil and gStates.playAreaCleanup==permit.scope
		and ((permit.destination==destination and permit.source==source)
			or (permit.destination==source and permit.source==destination))
end

function playAreaCleanup.merge(destination,source,seat)
	local scope=gStates~=nil and gStates.playAreaCleanup or nil
	if scope==nil or scope.seat~=seat or gStates.preEndTurn==true or destination.type~="Card" then
		return destination.putObject(source)
	end
	-- Only this exact scripted transfer may bypass the stacking guard.
	-- Never persist the temporary permit in saved game state.
	local previous=playAreaCleanup.mergePermit
	playAreaCleanup.mergePermit={scope=scope,destination=destination.guid,source=source.guid}
	local ok,merged=pcall(destination.putObject,source)
	playAreaCleanup.mergePermit=previous
	if not ok then error(merged) end
	return merged
end

function playAreaCleanup.prepareCards(seat,alreadyPrepared)
	if not alreadyPrepared then resourceCardsMaximalEffectBeforeEndTurn(seat) end
end

function playAreaCleanup.findDiscard(seat,unfiltered)
	local zone=getObjectFromGUID(deedDeckDiscardZones[seat])
	if zone==nil then error("Cleanup discard destination missing") end
	local pile,seen=nil,{}
	local objects=unfiltered and zone.getObjects(true) or zone.getObjects()
	for _,obj in pairs(objects) do
		if obj.guid~=nil then seen[obj.guid]=true end
		if pile==nil and (obj.type=="Card" or obj.type=="Deck") then pile=obj end
	end
	return pile,seen
end

function playAreaCleanup.card(obj,playerIndex,destination,intermediate)
	return cleanupPlayedCardAtEndTurn(obj,playerIndex,destination,intermediate)
end

function playAreaCleanup.skill(obj,playerIndex)
	return cleanupPlayedSkillAtEndTurn(obj,playerIndex)
end

function playAreaCleanup.consumable(obj,wholeTurn)
	if wholeTurn then
		local notes=obj.getGMNotes()
		if notes=="Unit Wound" or notes=="Volkare Reminder Token" or notes=="Trap Reminder Token" or notes=="Oasis Reminder Token" then return true end
	end
	local id=scriptObjectId(obj)
	if id=="Green Shard" or id=="Red Shard" or id=="Blue Shard" or id=="White Shard" then return true end
	if id=="Green Potion" or id=="Red Potion" or id=="Blue Potion" or id=="White Potion" then
		if wholeTurn then return obj.is_face_down==false end
		return not obj.is_face_down
	end
	return wholeTurn and obj.getName()=="" and obj.type=="Tile" and monsterPugs[obj.guid]==nil
end

function playAreaCleanup.discardConsumable(obj)
	getObjectFromGUID(trashCan).putObject(obj)
end

function playAreaCleanup.discardReward(obj,bagGUID,strict)
	if bagGUID==nil then return false end
	local bag=getObjectFromGUID(bagGUID)
	if strict and bag==nil then error("Faction reward discard missing") end
	obj.setRotation({0,180,180})
	if bag~=nil then bag.putObject(obj) return true end
	return false
end

function playAreaCleanup.consumeMana(guids,spent,pending)
	for guid in pairs(guids or {}) do
		spent[guid]=true
		local mana=getObjectFromGUID(guid)
		if mana~=nil and isManaTokenFigurine(mana) then
			pending[guid]=true
			mana.destruct()
		end
	end
end

-- Preserve the normal absolute three-frame schedule. Callers requiring a
-- completion boundary can stop remaining callbacks after an error.
function playAreaCleanup.schedule(queue,process,onComplete,isCurrent)
	local stopped=false
	local function complete(ok,problem)
		if stopped then return end
		stopped=true
		if onComplete~=nil then onComplete(ok,problem) end
	end
	for index,guid in ipairs(queue) do
		local currentGUID=guid
		safeWaitFrames("Combat",function()
			if stopped then return end
			if isCurrent~=nil and not isCurrent() then complete(false,"Cleanup state changed") return end
			if onComplete==nil then process(currentGUID) return end
			local ok,problem=pcall(process,currentGUID)
			if not ok then complete(false,problem) end
		end,index*3)
	end
	local frames=#queue*3
	if onComplete~=nil then
		safeWaitFrames("Combat",function()
			if isCurrent~=nil and not isCurrent() then complete(false,"Cleanup state changed") return end
			complete(true)
		end,frames+3)
	end
	return frames
end

function playAreaCleanup.settled(seat,pending,expected)
	local present={}
	for _,obj in ipairs(playerCombatObjects(seat)) do present[obj.guid]=true end
	for guid in pairs(pending or {}) do
		local obj=getObjectFromGUID(guid)
		if obj~=nil and (present[guid] or obj.isSmoothMoving()) then return false end
	end
	if next(expected or {})==nil then return true end
	local zone=getObjectFromGUID(deedDeckDiscardZones[seat])
	if zone==nil then return false end
	local found={}
	for _,obj in ipairs(zone.getObjects(true)) do
		if obj.type=="Card" then found[obj.guid]=true
		elseif obj.type=="Deck" then
			for _,entry in ipairs(obj.getObjects()) do found[entry.guid]=true end
		end
	end
	for guid in pairs(expected) do if not found[guid] then return false end end
	return true
end

--Shared physical dice roller, extracted from the working Quest crystal-reward roll.
--Let creation/fall physics settle before randomize(), then let the throw start before reading resting.
function rollPhysicalDice(scope,dieGUIDs,onSettled,onFailure)
	local guids=type(dieGUIDs)=="table" and dieGUIDs or {dieGUIDs}
	local started=false
	local finished=false
	local function failRoll()
		if finished==true then return end
		finished=true
		if onFailure~=nil then onFailure() end
	end
	local function allResting()
		for _,guid in ipairs(guids) do
			local die=getObjectFromGUID(guid)
			if die==nil then return true end
			if die.resting~=true then return false end
		end
		return true
	end
	local function throwDice()
		if started==true or finished==true then return end
		started=true
		for _,guid in ipairs(guids) do
			local die=getObjectFromGUID(guid)
			if die==nil then failRoll() return end
			die.unlock()
			die.randomize()
		end
		--resting can remain true for the first frame of a randomize impulse. Give the R-style throw time
		--to start before testing for the final resting state.
		safeWaitFrames(scope,function()
			safeWaitCondition(scope,function()
				if finished==true then return end
				finished=true
				if onSettled~=nil then onSettled() end
			end,allResting,10,failRoll)
		end,3)
	end
	--A freshly cloned die may still be in its creation/fall physics. Roll from rest when possible; the
	--timeout still throws it rather than ever leaving the roll stuck.
	safeWaitFrames(scope,function() safeWaitCondition(scope,throwDice,allResting,1.5,throwDice) end,2)
	return true
end

--Clear transient runtime state when an enemy token returns to a pool/container. This is shared by
--scripted combat/city returns and manual corrections so a reused GUID cannot inherit old combat/map state.
function clearReturnedMonsterRuntimeState(monsterGUID)
	if monsterGUID==nil or gStates==nil then return end
	if gStates.monsterPerks~=nil then gStates.monsterPerks[monsterGUID]=nil end
	if gStates.monsterPlayLocation~=nil then gStates.monsterPlayLocation[monsterGUID]=nil end
	if gStates.rampagingMonsters~=nil then gStates.rampagingMonsters[monsterGUID]=nil end
	for _,monsters in pairs(gStates.pursuingMonsters or {}) do monsters[monsterGUID]=nil end
	if gStates.ambushingMonsters~=nil then gStates.ambushingMonsters[monsterGUID]=nil end
	if gStates.ruinMonsters~=nil then gStates.ruinMonsters[monsterGUID]=nil end
end

-- Shared Offer navigation helpers. Preserve TTS Vector/array and zone membership semantics.
function ttsVectorArray(value)
    return {value.x or value[1],value.y or value[2],value.z or value[3]}
end

function objectGUIDInZone(guid,zoneGUID)
    local zone=zoneGUID~=nil and getObjectFromGUID(zoneGUID) or nil
    if zone==nil then return false end
    for _,obj in ipairs(zone.getObjects()) do
        if obj.guid==guid then return true end
    end
    return false
end

local UI_BUTTON_ACTIVE_IMAGE="Sliced Button/Button New Active"
local UI_BUTTON_DEACTIVE_IMAGE="Sliced Button/Button New Deactive"

--Keep a button's input state and standard Active/Deactive presentation in sync.
function setUIButtonEnabled(id,enabled,imageId)
	UI.setAttribute(id,"interactable",enabled and "true" or "false")
	UI.setAttribute(imageId or id.."Image","image",enabled and UI_BUTTON_ACTIVE_IMAGE or UI_BUTTON_DEACTIVE_IMAGE)
end

--Shared object-UI surgery. Callers supply only the IDs/patterns they own; unrelated object UI is preserved.
local function objectUIApplyXml(obj,xml)
	if obj==nil or obj.UI==nil then return false end
	if #xml>0 then obj.UI.setXmlTable(xml) else obj.UI.setXml("") end
	return true
end

local function objectUIFilteredXml(obj,removeId)
	local xml=obj~=nil and obj.UI~=nil and (obj.UI.getXmlTable() or {}) or {}
	if type(removeId)~="function" then return xml,false end
	local changed=false
	for i=#xml,1,-1 do
		local attributes=xml[i].attributes
		local id=attributes~=nil and tostring(attributes.id or "") or ""
		if removeId(id,xml[i])==true then table.remove(xml,i) changed=true end
	end
	return xml,changed
end

local function objectUIRemoveMatching(obj,removeId)
	local xml,changed=objectUIFilteredXml(obj,removeId)
	if changed==true then objectUIApplyXml(obj,xml) end
	return changed,xml
end

function objectUIWithoutSuffixes(obj,suffixes)
	if obj==nil then return {},false end
	local ids={}
	for _,suffix in ipairs(suffixes or {}) do ids[tostring(obj.guid or "")..tostring(suffix)]=true end
	return objectUIFilteredXml(obj,function(id) return ids[id]==true end)
end

function objectUIRemoveSuffixes(obj,suffixes)
	local xml,changed=objectUIWithoutSuffixes(obj,suffixes)
	if changed==true then objectUIApplyXml(obj,xml) end
	return changed,xml
end

function objectUIRemoveIdContaining(obj,marker)
	if marker==nil or marker=="" then return false end
	return objectUIRemoveMatching(obj,function(id) return id:find(marker,1,true)~=nil end)
end

--Centralize Global UI visibility so late-joining/seating players receive a fresh, consistent runtime state.
--nil means public. A viewer table must contain at least one valid entry because an empty TTS visibility
--string means "visible to everyone".
local GLOBAL_UI_PUBLIC_VISIBILITY_IDS={
	"MainGame","NoticeBoard","topButtons","Mage1LevelBoard","Mage2LevelBoard","Mage3LevelBoard","Mage4LevelBoard",
	"LevelUpRules","PlayerSeating","ObjectRotating","Setup","GameReminder","EndReminder","welcome",
	"CoopAssault","cameraControl","zigguratPyramidInteract",
}
local GLOBAL_UI_RUNTIME_VISIBILITY_IDS={
	"ScoreBoard","ExtraTurnChoice","WallAssaultChoice","CoralDrawChoice","MineClaimChoice","CombatDamageConfirm","cameraControlDetail",
	"ResourceTracker","CombatEnemyPanel","CombatCalculatorHelp","ResourceTrackerObserverHeader",
}

function setUIVisibility(id,viewers)
	local visibility=""
	if viewers~=nil then
		if type(viewers)=="table" then
			local clean={}
			local seen={}
			for _,viewer in ipairs(viewers) do
				if type(viewer)=="string" and viewer~="" and seen[viewer]~=true then
					seen[viewer]=true
					clean[#clean+1]=viewer
				end
			end
			if #clean<1 then return false end
			visibility=table.concat(clean,"|")
		else
			visibility=tostring(viewers)
		end
	end
	UI.setAttribute(id,"visibility",visibility)
	return true
end

--A load starts from source XML, so clear all non-admin runtime visibility filters before restoring UI state.
function resetGlobalUIVisibility()
	for _,id in ipairs(GLOBAL_UI_PUBLIC_VISIBILITY_IDS) do setUIVisibility(id) end
	for _,id in ipairs(GLOBAL_UI_RUNTIME_VISIBILITY_IDS) do setUIVisibility(id) end
end

--Late joiners/color changes have historically been fragile in TTS XML visibility. Reassert public roots and
--the current runtime filter for player-specific panels without changing who is allowed to see an open choice.
function reassertGlobalUIVisibility()
	for _,id in ipairs(GLOBAL_UI_PUBLIC_VISIBILITY_IDS) do setUIVisibility(id) end
	for _,id in ipairs(GLOBAL_UI_RUNTIME_VISIBILITY_IDS) do
		local visibility=UI.getAttribute(id,"visibility")
		UI.setAttribute(id,"visibility",visibility or "")
	end
	if resourceTrackerRefreshViewerVisibility~=nil then resourceTrackerRefreshViewerVisibility() end
end

--Used to join a table of strings with translation brackets
local JOIN_LANG_ORDER={"en", "ru", "zh-tw", "zh-cn", "ko", "es", "fr", "pt-br", "de", "it"}
local JOIN_LANG_TAGS={"{en}", "{ru}", "{zh-tw}", "{zh-cn}", "{ko}", "{es}", "{fr}", "{pt-br}", "{de}", "{it}"}
local joinLangParseCache={}
local joinLangCacheCount=0
local JOIN_LANG_CACHE_LIMIT=2048

joinLangParse=function(text)
	local cached=joinLangParseCache[text]
	if cached~=nil then return cached end
	local firstStart, firstEnd, firstLang=text:find("{([%a%-]+)}", 1)
	if firstStart==nil then return text end
	local parsed={}
	local tagStart, tagEnd, lang=firstStart, firstEnd, firstLang
	while tagStart~=nil do
		local nextStart, nextEnd, nextLang=text:find("{([%a%-]+)}", tagEnd+1)
		parsed[lang]=text:sub(tagEnd+1, (nextStart or (#text+1))-1)
		tagStart, tagEnd, lang=nextStart, nextEnd, nextLang
	end
	if joinLangCacheCount>=JOIN_LANG_CACHE_LIMIT then joinLangParseCache={} joinLangCacheCount=0 end
	joinLangParseCache[text]=parsed
	joinLangCacheCount=joinLangCacheCount+1
	return parsed
end

-- Append a language-specific clause to a completed sentence. The parser stays
-- module-private; callers must use this public helper instead of joinLangParse.
function joinLangAppendSentenceSuffix(text, suffixes)
	local parsed=joinLangParse(tostring(text or ""))
	suffixes=type(suffixes)=="table" and suffixes or {}
	local function withoutFullStop(sentence)
		return tostring(sentence or ""):gsub("%.$",""):gsub("。$","")
	end
	if type(parsed)~="table" then
		return withoutFullStop(parsed)..tostring(suffixes.en or "")
	end
	local output={}
	for _,lang in ipairs(JOIN_LANG_ORDER) do
		local sentence=withoutFullStop(parsed[lang] or parsed.en or "")
		output[#output+1]="{"..lang.."}"..sentence..tostring(suffixes[lang] or suffixes.en or "")
	end
	return table.concat(output)
end

--Tooltips cannot resolve translation tags. Keep the parser private and expose only the
--plain-English fragment needed by other modules.
function joinLangEnglish(text)
	local parsed=joinLangParse(tostring(text or ""))
	if type(parsed)=="table" then return tostring(parsed.en or "") end
	return tostring(parsed or "")
end

--Join strings/numbers while preserving TTS translation tags. Tagged strings are parsed once and cached.
function joinLang(full_string)
	local parts={}
	for i=1, #full_string do parts[i]=joinLangParse(tostring(full_string[i])) end
	local output={}
	for langIndex, lang in ipairs(JOIN_LANG_ORDER) do
		output[#output+1]=JOIN_LANG_TAGS[langIndex]
		for i=1, #parts do
			local part=parts[i]
			if type(part)=="string" then output[#output+1]=part
			else
				local translated=part[lang] or part.en
				if translated~=nil then output[#output+1]=translated end
			end
		end
	end
	return table.concat(output)
end

--Reapply translated static UI text once at load so TTS resolves language tags.
--Do not use UI.getXmlTable() here. The parsed tree includes <Defaults>, and walking that complete
--runtime tree is a poor fit for late-joining clients. Read the raw XML instead and deliberately
--start after </Defaults> so only real rendered controls are ever considered.
--Tooltips stay plain English because TTS does not resolve translation tags in tooltip attributes.
local function decodeXmlUiText(value)
	--UI.setAttribute() text is replicated to late joiners and TTS can serialize Unity rich-text
	--markup back into the Global XML without escaping it. A value such as <size=6> is then parsed
	--as XML and fails at the '=' character when a client joins. Keep the language tags/content,
	--but strip escaped rich-text formatting on this runtime reapply path. The source XML still
	--contains the formatting for its initial build.
	value=value
		:gsub("&lt;/?[%a][^&]-&gt;", "")
		:gsub("&#60;/?[%a][^&]-&#62;", "")
	return value
		:gsub("&#10;", "\n")
		:gsub("&#13;", "\r")
		:gsub("&quot;", '"')
		:gsub("&#34;", '"')
		:gsub("&apos;", "'")
		:gsub("&#39;", "'")
		:gsub("&amp;", "&")
end

local function xmlOpeningTagEnd(xml,startPos)
	local quote=nil
	for i=startPos, #xml do
		local ch=xml:sub(i,i)
		if quote~=nil then
			if ch==quote then quote=nil end
		elseif ch=='"' or ch=="'" then
			quote=ch
		elseif ch==">" then
			return i
		end
	end
	return nil
end

local function xmlAttribute(openingTag,name)
	local value=openingTag:match(name..'%s*=%s*"([^"]*)"')
	if value==nil then value=openingTag:match(name.."%s*=%s*'([^']*)'") end
	return value
end

local function reapplyXmlTextToUI(ui)
	if ui==nil then return 0 end
	local xml=ui.getXml()
	if type(xml)~="string" or xml=="" then return 0 end
	local defaultsEnd=xml:find("</Defaults>",1,true)
	local scanStart=defaultsEnd~=nil and defaultsEnd+#"</Defaults>" or 1
	local reapplied=0

	local function reapplyTag(tag)
		local opening="<"..tag
		local closing="</"..tag..">"
		local pos=scanStart
		while true do
			local startPos=xml:find(opening,pos,true)
			if startPos==nil then break end
			local nameEnd=startPos+#opening
			local following=xml:sub(nameEnd,nameEnd)
			if following~=" " and following~="\t" and following~="\r" and following~="\n" and following~=">" and following~="/" then
				pos=nameEnd
			else
				local openEnd=xmlOpeningTagEnd(xml,nameEnd)
				if openEnd==nil then break end
				local openingTag=xml:sub(startPos,openEnd)
				local id=xmlAttribute(openingTag,"id")
				local value=xmlAttribute(openingTag,"text")
				local selfClosing=openingTag:match("/%s*>$")~=nil
				local nextPos=openEnd+1
				if selfClosing~=true then
					local closeStart,closeEnd=xml:find(closing,openEnd+1,true)
					if closeStart==nil then break end
					if value==nil then value=xml:sub(openEnd+1,closeStart-1) end
					nextPos=closeEnd+1
				end
				if id~=nil and type(value)=="string" and value:find("{en}",1,true)~=nil then
					ui.setAttribute(id,"text",decodeXmlUiText(value))
					reapplied=reapplied+1
				end
				pos=nextPos
			end
		end
	end

	reapplyTag("Text")
	reapplyTag("Toggle")
	return reapplied
end

function reapplyXmlText()
	return reapplyXmlTextToUI(UI)
end

function reapplyObjectXmlText(obj)
	if obj==nil then return 0 end
	return reapplyXmlTextToUI(obj.UI)
end

-- Turn / seat helpers
--work out which color hand has the current turns mage
function positionToColor(turnNumber)
	local color="Black"
	local turnDetails=turnOrder[turnNumber]
	if turnDetails==nil then return color end
	local dummyMage=gStates~=nil and gStates.positionMageKnight~=nil and gStates.positionMageKnight[5] or nil
	if turnDetails.mage~=dummyMage then
		for _, handColor in pairs(Player.getAvailableColors()) do
			local handPlayer=Player[handColor]
			local handTransform=handPlayer~=nil and handPlayer.getHandTransform() or nil
			if handTransform~=nil and handTransform.position~=nil and turnDetails.seatPos==math.ceil((handTransform.position[1]+97.59)/40) then color=handColor break end
		end
	end
	return color
end

-- A seat owns its preference, while the current turn still owns the single
-- calculation engine. Only visibility changes when an observer clicks.
-- Keep this routing separate from tracker state so independent seat panels
-- can replace the shared viewer later without changing game permissions.
local function resourceTrackerViewerSeat(color)
    if gStates==nil or gStates.firstStarted~=true or (gStates.playerCount or 0)<2
        or color==nil or color=="Black" or color=="Grey" then return nil end
    for index,entry in ipairs(turnOrder or {}) do
        if entry.seatPos~=nil and entry.seatPos>=1 and entry.seatPos<=4
            and positionToColor(index)==color then return entry.seatPos end
    end
    return nil
end

function resourceTrackerRefreshViewerVisibility()
    if gStates==nil or gStates.firstStarted~=true then return end
    local current=turnOrder~=nil and turnOrder[gStates.turnNumber] or nil
    if current==nil then return end
    local modes=resourceTrackerExperimentSyncLive~=nil and resourceTrackerExperimentSyncLive() or {}
    local hidden,shown,hiddenSet,observerHidden={},{"Black","Grey"},{},{}
    if (gStates.playerCount or 0)>1 then
        for index,entry in ipairs(turnOrder) do
            local seat=entry.seatPos
            if seat~=nil and seat~=current.seatPos and seat>=1 and seat<=4
                then
                local color=positionToColor(index)
                local mode=modes[color]
                if color~="Black" and color~="Grey" and not hiddenSet[color]
                    and (mode=="own" or (mode==nil and not resourceCardsSeatEnabled(seat))) then
                    hiddenSet[color]=true
                    hidden[#hidden+1]=color
                    if mode==nil then observerHidden[#observerHidden+1]=color end
                end
            end
        end
    end
    if #hidden==0 then
        UI.setAttribute("ResourceTrackerObserverHeader","active","false")
        for _,id in ipairs({"ResourceTracker","CombatEnemyPanel","CombatCalculatorHelp"}) do
            setUIVisibility(id)
        end
        return
    end
    for _,color in ipairs(Player.getAvailableColors()) do
        if not hiddenSet[color] then shown[#shown+1]=color end
    end
    -- Never pass an empty visibility list: TTS interprets that as public.
    for _,id in ipairs({"ResourceTracker","CombatEnemyPanel","CombatCalculatorHelp"}) do
        setUIVisibility(id,shown)
    end
    if #observerHidden>0 then
        setUIVisibility("ResourceTrackerObserverHeader",observerHidden)
        UI.setAttribute("ResourceTrackerObserverHeader","active","true")
    else
        UI.setAttribute("ResourceTrackerObserverHeader","active","false")
    end
end

function resourceTrackerToggleObserver(player,mouseButton,id)
    if id~="DisplayResourceTrackerDetails" and id~="ResourceTrackerObserverRestore" then return false end
    if mouseButton~="-1" then return id=="ResourceTrackerObserverRestore" end
    local color=player~=nil and player.color or nil
    local seat=resourceTrackerViewerSeat(color)
    local current=turnOrder~=nil and gStates~=nil and turnOrder[gStates.turnNumber] or nil
    if seat==nil or current==nil or seat==current.seatPos then
        return id=="ResourceTrackerObserverRestore" -- stale observer click: never change the active seat
    end
    if Player[color]==nil or Player[color].seated~=true then return true end
    -- A live off-turn viewer uses its dedicated view switch, not the active tracker toggle.
    if resourceTrackerExperimentViewerMode~=nil and resourceTrackerExperimentViewerMode(color)~=nil then return true end
    -- Explicit open/close rather than invert: repeated/stale UI clicks are idempotent.
    local enabled=id=="ResourceTrackerObserverRestore"
    if resourceCardsSeatEnabled(seat)~=enabled then
        resourceCardsSetSeatEnabled(enabled,seat)
        resourceTrackerRefreshViewerVisibility()
    end
    return true
end

--TTS team assignments are the source of truth. Do not mirror them into gStates: players may
--change suit/team at any point and score/rules checks should see the live assignment immediately.
function playerTtsTeam(color)
	if color==nil or color=="" or color=="Grey" then return nil end
	if color=="Black" then
		local black=Player["Black"]
		return black~=nil and black.seated==true and "Black" or nil
	end
	local player=Player[color]
	if player==nil or player.seated~=true then return nil end
	local team=player.team
	if team==nil or team=="" or team=="None" then return nil end
	return team
end

function areTtsTeammates(colorA,colorB)
	local teamA=playerTtsTeam(colorA)
	return teamA~=nil and teamA==playerTtsTeam(colorB)
end

--Shared turn-order/scenario identity. Keep scenario membership in one place so setup and runtime cannot drift.
function turnOrderIndexAtSeat(seatPos,predicate)
	if seatPos==nil then return nil end
	for playerIndex,details in pairs(turnOrder or {}) do
		if details.seatPos==seatPos and (predicate==nil or predicate(playerIndex,details)==true) then return playerIndex end
	end
	return nil
end

function scenarioUsesApocalypseDragon()
	local scenario=gStates~=nil and gStates.gameScenario or nil
	return scenario=="Against the Dragon Blitz" or scenario=="Apocalypse is Here" or scenario=="Fury of the Apocalypse Dragon"
end

--The City-replacement variant uses the Dragon combat pieces without becoming a Dragon scenario.
--Keep component/setup and combat-presence predicates separate from scenario identity so the variant
--never inherits Against/Fury/Apocalypse-is-Here turn or end-game rules.
function apocalypseDragonCityVariantEnabled()
	return gStates~=nil and (tonumber(gStates.apocalypseDragonCityMode) or 0)>0
end

function apocalypseDragonComponentsNeeded()
	return scenarioUsesApocalypseDragon()==true or apocalypseDragonCityVariantEnabled()==true
end

function apocalypseDragonCombatEnabled()
	return gStates~=nil and gStates.apocalypseDragonLairRevealed==true and gStates.apocalypseDragonDefeated~=true and
		(scenarioUsesApocalypseDragon()==true or gStates.apocalypseDragonCityPlaced==true)
end

function scenarioUsesHorsemen()
	local scenario=gStates~=nil and gStates.gameScenario or nil
	return scenario=="Against the Horsemen Blitz" or scenario=="Apocalypse is Here"
end

function scenarioUsesVolkareArmyLevel(scenario)
	scenario=scenario or (gStates~=nil and gStates.gameScenario or nil)
	return scenario=="Volkare's Return" or scenario=="Volkare's Return Blitz" or
		scenario=="Volkare's Quest" or scenario=="The War of Four"
end

--Classify each setup level once so Setup UI and in-game Help use the same scenario semantics.
function scenarioSetupLevelRole(scenario,setup,index,removeShadesOfTezlaMonsters,megapolis)
	if setup==nil or index==nil then return nil end
	scenario=scenario or (gStates~=nil and gStates.gameScenario or nil)
	local cityTiles=tonumber(setup.cityTiles) or 0
	local levels=setup.cityLevels or {}
	if index<1 or index>#levels then return nil end
	if removeShadesOfTezlaMonsters==nil and gStates~=nil then removeShadesOfTezlaMonsters=gStates.removeShadesOfTezlaMonsters end
	if scenario=="Custom" and cityTiles==0 and removeShadesOfTezlaMonsters~=true and index==1 then return "leader" end
	if (scenario=="Life and Death" and (index==1 or index==2)) or
		((scenario=="The Realm of the Dead Blitz" or scenario=="The Hidden Valley Blitz") and index==1) or
		(scenario=="The War of Four" and (index==1 or index==2)) then return "leader" end
	if scenarioUsesVolkareArmyLevel(scenario) and index==cityTiles+1 then return "volkare" end
	if index>cityTiles then return nil end
	if scenario=="The Lost Relic Blitz" and tonumber(levels[index])==0 then return "destroyed" end
	if tonumber(levels[index])==0 then return "friendly" end
	megapolis=tonumber(megapolis) or (gStates~=nil and tonumber(gStates.megapolis) or 0) or 0
	if megapolis>=2 and cityTiles==2 and index<=2 then return "megapolis" end
	if megapolis>=1 and index==cityTiles then return "megapolis" end
	return "city"
end

--Rewards Claimed soft locks are player reminders, not hard disables. They share one short window
--from the moment the Rewards Claimed stage begins, then allow the player to continue manually.
local REWARD_CLAIM_SOFT_LOCK_SECONDS=30

function rewardClaimSoftLockStart()
	if gStates==nil then return end
	gStates.rewardClaimSoftLockStartedAt=os.time()
	gStates.rewardClaimSoftLockGeneration=(gStates.rewardClaimSoftLockGeneration or 0)+1
	local generation=gStates.rewardClaimSoftLockGeneration
	--Apply the soft-lock tint immediately at the reward boundary. Combat removes its short hard
	--lock in this same callback, so a genuinely soft-locked button never renders one white frame first.
	if rewardClaimSoftLockTintRefresh~=nil and gStates.turnNumber~=nil then rewardClaimSoftLockTintRefresh(gStates.turnNumber) end
	--Refresh once on the next frame for the full checklist/state presentation, and once at expiry so
	--the tint clears even if the player is still reading the reward checklist.
	if mainUIUpdate~=nil then safeWaitFrames("Shared",function() mainUIUpdate("Rewards Claimed soft lock started") end,1) end
	safeWaitTime("Shared",function()
		if gStates~=nil and gStates.rewardClaimSoftLockGeneration==generation and gStates.preEndTurn==true and mainUIUpdate~=nil then
			mainUIUpdate("Rewards Claimed soft lock expired")
		end
	end,REWARD_CLAIM_SOFT_LOCK_SECONDS)
end

function rewardClaimSoftLockActive()
	if gStates==nil or gStates.preEndTurn~=true then return false end
	local started=tonumber(gStates.rewardClaimSoftLockStartedAt)
	return started~=nil and os.time()<started+REWARD_CLAIM_SOFT_LOCK_SECONDS
end

function rewardClaimSoftLockClear()
	if gStates~=nil then gStates.rewardClaimSoftLockStartedAt=nil end
end

-- Rewind transaction helpers
--Short scripted transactions can span several delayed/physics callbacks. Store one known-good rewind point
--before the first mutation, then suppress TTS automatic rewind snapshots until every nested transaction is stable.
--Owners make the guard nestable: a Quest refill can safely run inside End of Round, and several queued card claims
--for one seat can share the same rewind transaction without releasing the outer transaction early.
--TTS storeRewindState captures a full engine rewind snapshot before protected scripted actions.
--Keep the transaction ownership/sequencing and store the safe rewind point before mutations begin.
local rewindTransactionStorePending=false
local rewindTransactionBlocked=false
local rewindTransactionGeneration=0
local rewindTransactionOwners={}
local rewindTransactionPending={}
local rewindTransactionPendingOwners={}

function rewindTransactionOwnerActive(owner)
	owner=owner or "Automated turn"
	return rewindTransactionOwners[owner]==true or rewindTransactionPendingOwners[owner]==true
end

-- The combat damage commit requires its OWN checkpoint, not a nested
-- transaction's older snapshot. Reject the click while another scripted
-- operation is recording or holding a rewind point.
function rewindTransactionCanStartFresh()
	return rewindTransactionBlocked~=true and rewindTransactionStorePending~=true
		and next(rewindTransactionOwners)==nil
end

function rewindTransactionStart(andThen,owner,onFailure)
	owner=owner or "Automated turn"
	if type(andThen)~="function" then return false end
	if rewindTransactionBlocked==true then
		rewindTransactionOwners[owner]=true
		andThen()
		return true
	end
	if type(storeRewindState)~="function" then
		rewindTransactionOwners[owner]=true
		andThen()
		return true
	end
	rewindTransactionPending[#rewindTransactionPending+1]={owner=owner,run=andThen,fail=onFailure}
	rewindTransactionPendingOwners[owner]=true
	if rewindTransactionStorePending==true then return true end
	rewindTransactionStorePending=true
	storeRewindState(function(success,didSave)
		local pending=rewindTransactionPending
		rewindTransactionPending={}
		rewindTransactionPendingOwners={}
		rewindTransactionStorePending=false
		if success~=true then
			for _,entry in ipairs(pending) do if type(entry.fail)=="function" then entry.fail() end end
			broadcastToAll("{en}Could not store a safe rewind point. The scripted action was not started.{it}Impossibile salvare un punto di riavvolgimento sicuro. L'azione automatica non è stata avviata.{ru}Не удалось сохранить безопасную точку перемотки. Скриптовое действие не было запущено.{zh-tw}無法儲存安全的回溯點。腳本動作未開始。{zh-cn}无法储存安全的回溯点。脚本动作未开始。{ko}안전한 되돌리기 지점을 저장하지 못했습니다. 스크립트 동작이 시작되지 않았습니다.{es}No se pudo guardar un punto de rebobinado seguro. La acción del script no se inició.{fr}Impossible d’enregistrer un point de retour sûr. L’action scriptée n’a pas été lancée.{pt-br}Não foi possível salvar um ponto de retorno seguro. A ação do script não foi iniciada.{de}Es konnte kein sicherer Rückspulpunkt gespeichert werden. Die Skriptaktion wurde nicht gestartet.",{1,0.25,0.25})
			return
		end
		rewindTransactionBlocked=true
		rewindTransactionGeneration=(rewindTransactionGeneration or 0)+1
		local rewindGeneration=rewindTransactionGeneration
		for _,entry in ipairs(pending) do rewindTransactionOwners[entry.owner]=true end
		--TTS automatically lifts block_further_stores after 60 seconds. Mirror that expiry so the Lua
		--owner table cannot remain stuck if a protected sequence hands control to a long human decision.
		safeWaitTime("Shared",function()
			if rewindTransactionBlocked==true and rewindTransactionGeneration==rewindGeneration then rewindTransactionForceRelease() end
		end,59)
		for _,entry in ipairs(pending) do entry.run() end
	end,true)
	return true
end

function rewindTransactionFinish(owner)
	owner=owner or "Automated turn"
	rewindTransactionOwners[owner]=nil
	if next(rewindTransactionOwners)~=nil then return end
	if rewindTransactionBlocked==true and type(allowRewindStore)=="function" then allowRewindStore() end
	rewindTransactionBlocked=false
	rewindTransactionGeneration=(rewindTransactionGeneration or 0)+1
end

rewindTransactionForceRelease=function()
	rewindTransactionOwners={}
	rewindTransactionPending={}
	rewindTransactionPendingOwners={}
	rewindTransactionStorePending=false
	if rewindTransactionBlocked==true and type(allowRewindStore)=="function" then allowRewindStore() end
	rewindTransactionBlocked=false
	rewindTransactionGeneration=(rewindTransactionGeneration or 0)+1
end

--Return one loose card to the bottom of a live deck using the same physical drop used by
--Artifact cleanup: lift the deck, move the card into its old resting position, and let the deck fall
--back onto it. A one-card source has no Deck to lift, so use putObject for that edge case.
function putCardAtBottom(container,card,onComplete)
	if container==nil or card==nil or container.guid==card.guid or (container.type~="Deck" and container.type~="Card") then return nil end
	local pos=container.getPosition()
	card.unlock()
	card.setRotation(container.getRotation())
	if container.type=="Card" then
		card.setPosition({pos[1]+3.0,math.max(0.2,pos[2]-0.6),pos[3]})
		local merged=container.putObject(card)
		if onComplete~=nil then safeWaitFrames("Shared",function() onComplete(merged) end,1) end
		return merged
	end

	local deckGUID=container.guid
	-- A precombined Quest stack contributes all its cards, not just one.
	local expectedQuantity=container.getQuantity()+(card.type=="Deck" and card.getQuantity() or 1)
	container.setPositionSmooth({pos[1],pos[2]+2.0,pos[3]},false,false)
	card.setPositionSmooth({pos[1],pos[2],pos[3]},false,false)
	if onComplete~=nil then
		local function finish()
			onComplete(getObjectFromGUID(deckGUID))
		end
		safeWaitCondition("Shared",finish,function()
			local live=getObjectFromGUID(deckGUID)
			return live==nil or (live.type=="Deck" and live.getQuantity()>=expectedQuantity and live.isSmoothMoving()==false and live.resting==true)
		end,5,finish)
	end
	return container
end

-- Map geometry helpers
--used to workout the offset for each hex on a terrain tile
function angleToXY(obj, ang, cachedPos, cachedRotation)
	local pos=cachedPos or obj.getPosition()
	if ang=="center" then return {pos[1], pos[3]} end
	local rotation=cachedRotation or obj.getRotation()
	local hexRotationRad=math.rad(360-rotation[2]+tonumber(ang))
	return {pos[1]+(math.cos(hexRotationRad)*2.39), pos[3]+(math.sin(hexRotationRad)*2.39)}
end

--Find a world position's bearing on one terrain tile. This is also used when a wall needs both bearings relative to the same tile.
function terrainHexBearing(terrain, pos, cachedTerrainPos, cachedTerrainRotation)
	if terrain==nil or pos==nil or terrainTiles[terrain.guid]==nil then return end
	local tilePos=cachedTerrainPos or terrain.getPosition()
	local dist=math.sqrt(((pos[1]-tilePos[1])^2)+((pos[3]-tilePos[3])^2))
	if dist>=3.1 then return end
	local bearing="center"
	if dist>1 then
		local rotation=cachedTerrainRotation or terrain.getRotation()
		local temp=60*math.floor((math.deg(math.atan2(pos[3]-tilePos[3], pos[1]-tilePos[1]))+rotation[2]+30)/60)
		if temp>=360 then temp=temp-360 end
		if temp<0 then temp=temp+360 end
		bearing=tostring(temp)
	end
	return bearing
end

--Find the terrain tile, bearing, exact centre, feature and terrain type under a world position.
--Cached map object, position and rotation tables can be supplied by callers already scanning the map.
function terrainHexAtPosition(pos, objectsInPlay, cachedPositions, cachedRotations)
	if pos==nil then return end
	if objectsInPlay==nil then
		local snapshot=runtimeMapSnapshot()
		objectsInPlay=snapshot.terrainObjects or {}
		cachedPositions=snapshot.terrainPositions
		cachedRotations=snapshot.terrainRotations
	end
	for _, terrain in pairs(objectsInPlay) do
		local terrainPos=cachedPositions~=nil and cachedPositions[terrain.guid] or nil
		local terrainRotation=cachedRotations~=nil and cachedRotations[terrain.guid] or nil
		local bearing=terrainHexBearing(terrain, pos, terrainPos, terrainRotation)
		if bearing~=nil then
			local hexPos=angleToXY(terrain, bearing, terrainPos, terrainRotation)
			local details=terrainTiles[terrain.guid]
			local feature=details.hexFeature~=nil and details.hexFeature[bearing] or nil
			local hexType=details.hexType~=nil and details.hexType[bearing] or nil
			return terrain, bearing, {hexPos[1], pos[2], hexPos[2]}, feature, hexType
		end
	end
end


--Static terrain-data query shared by setup systems.
function terrainTileHasFeature(terrainGUID,feature)
	local data=terrainGUID~=nil and terrainTiles[terrainGUID] or nil
	if data==nil or data.hexFeature==nil then return false end
	for _,candidate in pairs(data.hexFeature) do if candidate==feature then return true end end
	return false
end

--Capture the common pre-assault avatar origin used by Dragon/Horsemen assaults.
function assaultOriginFromPosition(approachPosition)
	local origin={avatarLocation="",avatarSharedHex=nil,avatarSwapCity=nil,position=nil}
	if approachPosition~=nil then
		origin.position={approachPosition[1],approachPosition[2],approachPosition[3]}
		local terrain,bearing,_,feature=terrainHexAtPosition(approachPosition)
		if terrain~=nil and bearing~=nil then origin.avatarLocation=feature or "" end
	end
	return origin
end

-- Shared runtime map snapshots. The physical TTS table is authoritative; these are only derived
-- in-memory indexes and must never be persisted in gStates. Ordinary map membership changes invalidate
-- only the cheap object list. Terrain membership/transform/face changes also invalidate the expensive
-- terrain hex topology.
local runtimeMapObjectCache=nil
local runtimeMapTerrainCache=nil
local runtimeMapPreviousTerrainCache=nil
local runtimeMapSnapshotCache=nil

function runtimeMapInvalidateObjects()
	runtimeMapObjectCache=nil
	runtimeMapSnapshotCache=nil
end

function runtimeMapInvalidateTerrain()
	-- Retain the last geometry only until the next rebuild. Incoming terrain or
	-- face/transform changes can then reconnect just the affected hexes.
	if runtimeMapTerrainCache~=nil then runtimeMapPreviousTerrainCache=runtimeMapTerrainCache end
	runtimeMapObjectCache=nil
	runtimeMapTerrainCache=nil
	runtimeMapSnapshotCache=nil
end

--Logical terrain changes are topology changes too. Keep every runtime consumer coherent whenever a
--scenario/Quest replaces a printed feature or terrain type without physically moving the tile.
function runtimeMapSetHexFeature(terrainGUID,bearing,feature)
	if terrainGUID==nil or bearing==nil or terrainTiles[terrainGUID]==nil then return false end
	local details=terrainTiles[terrainGUID]
	details.hexFeature=details.hexFeature or {}
	local key=tostring(bearing)
	local value=feature or ""
	if details.hexFeature[key]==value then return false end
	details.hexFeature[key]=value
	runtimeMapInvalidateTerrain()
	return true
end

function runtimeMapSetHexType(terrainGUID,bearing,hexType)
	if terrainGUID==nil or bearing==nil or terrainTiles[terrainGUID]==nil then return false end
	local details=terrainTiles[terrainGUID]
	details.hexType=details.hexType or {}
	local key=tostring(bearing)
	local value=hexType or ""
	if details.hexType[key]==value then return false end
	details.hexType[key]=value
	runtimeMapInvalidateTerrain()
	return true
end

function runtimeMapContainsGUID(guid)
	if guid==nil then return false end
	if runtimeMapObjectCache~=nil and runtimeMapObjectCache.objectGUIDs~=nil and runtimeMapObjectCache.objectGUIDs[guid]==true then return true end
	--Object-only invalidation deliberately retains the expensive terrain cache. If that terrain is
	--destroyed or put in a container before the object list is rebuilt, the retained topology must
	--still be invalidated by the destroy/container fallback.
	return runtimeMapTerrainCache~=nil and runtimeMapTerrainCache.terrainPositions~=nil and runtimeMapTerrainCache.terrainPositions[guid]~=nil
end

local RUNTIME_MAP_HEX_X_STEP=2.4
local RUNTIME_MAP_HEX_Z_STEP=2.0785

function runtimeMapHexKey(hexOrTerrainGUID,bearing)
	if hexOrTerrainGUID==nil then return nil end
	if type(hexOrTerrainGUID)=="table" then
		if hexOrTerrainGUID.terrainGUID==nil or hexOrTerrainGUID.bearing==nil then return nil end
		return tostring(hexOrTerrainGUID.terrainGUID).."|"..tostring(hexOrTerrainGUID.bearing)
	end
	if bearing==nil then return nil end
	return tostring(hexOrTerrainGUID).."|"..tostring(bearing)
end

function runtimeMapHexesAdjacent(a,b)
	if a==nil or b==nil or a.position==nil or b.position==nil then return false end
	local dx=a.position[1]-b.position[1]
	local dz=a.position[3]-b.position[3]
	local distanceSquared=(dx*dx)+(dz*dz)
	return distanceSquared>4.2 and distanceSquared<7.4
end

function runtimeMapWorldToAxial(position,origin)
	if position==nil or origin==nil then return nil,nil end
	local r=math.floor(((position[3]-origin[3])/RUNTIME_MAP_HEX_Z_STEP)+0.5)
	local q=math.floor(((position[1]-origin[1])/RUNTIME_MAP_HEX_X_STEP)+(r/2)+0.5)
	return q,r
end

function runtimeMapAxialToWorld(q,r,origin,y)
	if q==nil or r==nil or origin==nil then return nil end
	return {
		origin[1]+(RUNTIME_MAP_HEX_X_STEP*(q-(r/2))),
		y or origin[2],
		origin[3]+(RUNTIME_MAP_HEX_Z_STEP*r)
	}
end

function runtimeMapAxialDistance(q,r)
	if q==nil or r==nil then return nil end
	return math.max(math.abs(q),math.abs(r),math.abs(q-r))
end

function runtimeMapWorldHexDistance(fromPos,toPos)
	if fromPos==nil or toPos==nil then return nil end
	local function nearest(value)
		if value>=0 then return math.floor(value+0.5) end
		return math.ceil(value-0.5)
	end
	local r=nearest((toPos[3]-fromPos[3])/RUNTIME_MAP_HEX_Z_STEP)
	local q=nearest(((toPos[1]-fromPos[1])/RUNTIME_MAP_HEX_X_STEP)+(r/2))
	return runtimeMapAxialDistance(q,r)
end

-- Adjustable vertical gap above the highest token/shield in an AI map-choice hex.
-- Measured in Tabletop Simulator world units. Increase to raise the buttons.
local TERRAIN_HEX_CHOICE_CLEARANCE = 0.14
local TERRAIN_HEX_CHOICE_PIECE_TOP_OFFSET = 0.06
local TERRAIN_HEX_CHOICE_MIN_HEIGHT = 0.08

local function terrainHexChoiceDepth(hexPos,tileY,uiFactor,spatial)
	local highestTop=nil
	if spatial~=nil then
		-- Use the same 1.5-squared hex footprint as the map token arranger; do not let
		-- tokens on adjacent hexes determine this button's height.
		for _,obj in ipairs(runtimeMapSpatialNearbyObjects(spatial,hexPos,1.25)) do
			local pos=spatial.positions[obj.guid] or obj.getPosition()
			local dx,dz=pos[1]-hexPos[1],pos[3]-hexPos[3]
			if dx*dx+dz*dz<1.5 and (mapTokenIsSpreadEnemy(obj) or mapTokenIsShield(obj) or mapTokenIsBaseSite(obj)) then
				local top=pos[2]+TERRAIN_HEX_CHOICE_PIECE_TOP_OFFSET
				if highestTop==nil or top>highestTop then highestTop=top end
			end
		end
	end
	-- The UI's 110 coordinate units per world unit match its X/Y map placement.
	local height=math.max(TERRAIN_HEX_CHOICE_MIN_HEIGHT,(highestTop or tileY)+TERRAIN_HEX_CHOICE_CLEARANCE-tileY)
	return -height*110*uiFactor
end

local function terrainHexChoiceUIPlacement(key,buttonScale,splitIndex,splitCount,referenceScale,spatial)
	if key==nil then return nil,nil end
	local terrainGUID,bearing=tostring(key):match("^([^|]+)|(.+)$")
	local terrain=terrainGUID~=nil and getObjectFromGUID(terrainGUID) or nil
	if terrain==nil or bearing==nil then return nil,nil end
	local hexXY=angleToXY(terrain,bearing)
	local tilePos=terrain.getPosition()
	local localHex=terrain.positionToLocal({hexXY[1],tilePos[2],hexXY[2]})
	local tileScale=terrain.getScale()
	local scaleX=tileScale.x or tileScale[1] or 2.25
	local scaleZ=tileScale.z or tileScale[3] or 2.25
	buttonScale=tonumber(buttonScale) or 0.38
	referenceScale=tonumber(referenceScale) or buttonScale
	local uiFactor=referenceScale~=0 and buttonScale/referenceScale or 1
	local uiX=(localHex.x or localHex[1])*scaleX*110*uiFactor
	local uiY=(localHex.z or localHex[3])*scaleZ*110*uiFactor
	local count=math.max(1,tonumber(splitCount) or 1)
	local slot=math.max(1,tonumber(splitIndex) or 1)
	local height=320/count
	if count>1 then uiY=uiY+(((count+1)/2)-slot)*height*buttonScale end
	return terrain,{
		x=uiX,y=uiY,depth=terrainHexChoiceDepth({hexXY[1],tilePos[2],hexXY[2]},tilePos[2],uiFactor,spatial),
		rotation=terrain.getRotation()[2] or 180,
		height=height,count=count,scale=buttonScale
	}
end

--Build the common transparent choice button used directly on terrain hexes.
function appendTerrainHexChoiceButton(key,index,xml,splitIndex,splitCount,spec,spatial)
	spec=spec or {}
	if key==nil or spec.idPrefix==nil or spec.onClick==nil then return nil,xml end
	local terrain,placement=terrainHexChoiceUIPlacement(key,spec.buttonScale or 0.38,splitIndex,splitCount,spec.referenceScale or spec.buttonScale or 0.38,spatial or runtimeMapSpatialSnapshot())
	if terrain==nil or placement==nil then return nil,xml end
	local id=terrain.guid..tostring(spec.idPrefix)..tostring(index)
	local split=placement.count>1
	local fontSize=tostring(split and (spec.splitFontSize or 60) or (spec.fontSize or 72))
	xml=xml or terrain.UI.getXmlTable() or {}
	xml[#xml+1]={tag="Button",attributes={id=id,onClick=spec.onClick,onMouseDown="global/ButtonClickDown",onMouseUp="global/ButtonClickUp",
		height=(split and placement.height or spec.height or placement.height),width=spec.width or 320,color="rgba(0,0,0,0.0)",position=placement.x.." "..placement.y.." "..placement.depth,rotation="0 0 "..tostring(placement.rotation),scale=placement.scale.." "..placement.scale},
		children={{tag="Image",attributes={id=id.."Image",image=spec.image or "Sliced Button/Button Object Active",type="Sliced"}},
			{tag="HorizontalLayout",attributes={padding=spec.padding or "20 20 12 12"},children={{tag="Text",attributes={id=id.."Text",font=spec.font or "Fonts/MKCardText",offsetXY=spec.offsetXY or "0 1",fontSize=fontSize,fontStyle="Normal",alignment="MiddleCenter",resizeTextForBestFit="true",resizeTextMaxSize=fontSize,text=spec.text or ""}}}}}}
	return terrain,xml
end

--Build and apply a full set of hex-choice buttons, including multiple options on one hex.
-- Callers retain their own labels/onClick handlers; grouping and XML writes happen once per tile.
function applyTerrainHexChoiceButtons(options,buttonBuilder)
	if type(buttonBuilder)~="function" then return false end
	local spatial=runtimeMapSpatialSnapshot()
	local byTerrain,sameHexCounts,sameHexSeen={},{},{}
	for _,option in ipairs(options or {}) do
		local key=option~=nil and option.key or nil
		if key~=nil then sameHexCounts[key]=(sameHexCounts[key] or 0)+1 end
	end
	for index,option in ipairs(options or {}) do
		local key=option~=nil and option.key or nil
		local terrainGUID=key~=nil and tostring(key):match("^([^|]+)|") or nil
		local terrain=terrainGUID~=nil and getObjectFromGUID(terrainGUID) or nil
		if key~=nil and terrain~=nil then
			local group=byTerrain[terrainGUID]
			if group==nil then group={terrain=terrain,xml=terrain.UI.getXmlTable() or {}} byTerrain[terrainGUID]=group end
			local seen=sameHexSeen[key] or 0
			sameHexSeen[key]=seen+1
			local _,xml=buttonBuilder(option,index,group.xml,seen+1,sameHexCounts[key],spatial)
			group.xml=xml or group.xml
		end
	end
	for _,group in pairs(byTerrain) do group.terrain.UI.setXmlTable(group.xml) end
	return true
end

--Remove one subsystem's terrain-attached choice controls without disturbing other terrain UI.
function clearTerrainChoiceButtons(marker,terrainGUIDs)
	if marker==nil or marker=="" then return false end
	local objects={}
	if terrainGUIDs~=nil then
		local seen={}
		for _,guid in pairs(terrainGUIDs) do
			if seen[guid]~=true then
				seen[guid]=true
				local terrain=getObjectFromGUID(guid)
				if terrain~=nil then objects[#objects+1]=terrain end
			end
		end
	else
		objects=runtimeMapSnapshot().terrainObjects or {}
	end
	local changed=false
	for _,terrain in ipairs(objects) do
		if terrainTiles[terrain.guid]~=nil and objectUIRemoveIdContaining(terrain,marker)==true then changed=true end
	end
	return changed
end

local function runtimeMapObjectSnapshot()
	if runtimeMapObjectCache~=nil then return runtimeMapObjectCache end
	local map=getObjectFromGUID(mapArea)
	if map==nil then
		runtimeMapObjectCache={objects={},objectGUIDs={}}
		return runtimeMapObjectCache
	end
	local objects=map.getObjects()
	local validObjects={}
	local objectGUIDs={}
	for _,obj in pairs(objects) do
		local guid=obj~=nil and obj.guid or nil
		if guid~=nil then
			validObjects[#validObjects+1]=obj
			objectGUIDs[guid]=true
		end
	end
	runtimeMapObjectCache={objects=validObjects,objectGUIDs=objectGUIDs}
	return runtimeMapObjectCache
end

local function runtimeMapTerrainSnapshot()
	if runtimeMapTerrainCache~=nil then return runtimeMapTerrainCache end
	local objectSnapshot=runtimeMapObjectSnapshot()
	local terrainObjects={}
	local terrainPositions={}
	local terrainRotations={}
	local terrainEntries={}
	local hexes={}
	local signatureParts={}
	local previous=runtimeMapPreviousTerrainCache
	local bearings={"center","0","60","120","180","240","300"}
	for _,obj in pairs(objectSnapshot.objects or {}) do
		local details=terrainTiles[obj.guid]
		if details~=nil then
			local position=obj.getPosition()
			local rotation=obj.getRotation()
			terrainObjects[#terrainObjects+1]=obj
			terrainPositions[obj.guid]=position
			terrainRotations[obj.guid]=rotation
			if obj.is_face_down~=true then
				local rotationAdjust=math.floor(((rotation[2]-180)/60)+0.5)*60
				if rotationAdjust<0 then rotationAdjust=rotationAdjust+360 end
				local printed={}
				for _,bearing in ipairs(bearings) do
					local hexType=details.hexType~=nil and details.hexType[bearing] or ""
					local feature=details.hexFeature~=nil and details.hexFeature[bearing] or ""
					printed[#printed+1]=tostring(hexType)..":"..tostring(feature)
				end
				signatureParts[#signatureParts+1]=obj.guid.."@"..string.format("%.3f,%.3f,%d",position[1],position[3],rotationAdjust).."@"..table.concat(printed,",")
				terrainEntries[#terrainEntries+1]={guid=obj.guid,object=obj,details=details,position=position,rotation=rotation,rotationAdjust=rotationAdjust}

				if details.tileType~="tilePile" and details.hexType~=nil and details.hexFeature~=nil then
					for _,bearing in ipairs(bearings) do
						local hexType=details.hexType[bearing]
						if hexType~=nil and hexType~="" and hexType~="ocean" then
							local xy=angleToXY(obj,bearing,position,rotation)
							local key=obj.guid.."|"..bearing
							local feature=details.hexFeature[bearing] or ""
							local old=previous~=nil and previous.hexByKey[key] or nil
							if old~=nil and old.terrain==obj and old.hexType==hexType and
								old.feature==feature and old.position[1]==xy[1] and old.position[3]==xy[2] then
								-- Keep stable hex identities: unchanged graph lists can be shared.
								hexes[#hexes+1]=old
							else
								hexes[#hexes+1]={
									key=key,terrain=obj,terrainGUID=obj.guid,bearing=bearing,
									position={xy[1],1.30,xy[2]},hexType=hexType,feature=feature
								}
							end
						end
					end
				end
			end
		end
	end
	local hexByKey,hexOrderByKey={},{}
	local changed,geometryChanged,affected,changedHexes={},{},{},{}
	local changedCount,removedCount=0,0
	local oldOrder=previous~=nil and previous.hexOrderByKey or nil
	local lastOldIndex,orderChanged=0,false
	for index,hex in ipairs(hexes) do
		local key=hex.key
		hexByKey[key]=hex
		hexOrderByKey[key]=index
		if previous==nil or previous.hexByKey[key]~=hex then
			local old=previous~=nil and previous.hexByKey[key] or nil
			if old==nil or old.position[1]~=hex.position[1] or old.position[3]~=hex.position[3] then
				geometryChanged[key]=true
			end
			changed[key]=true
			affected[key]=true
			changedHexes[#changedHexes+1]=hex
			changedCount=changedCount+1
		elseif oldOrder~=nil then
			local oldIndex=oldOrder[key]
			if oldIndex==nil or oldIndex<=lastOldIndex then orderChanged=true end
			lastOldIndex=oldIndex or lastOldIndex
		end
	end
	if previous~=nil then
		for key in pairs(previous.hexByKey) do
			if hexByKey[key]==nil then removedCount=removedCount+1 end
			if changed[key] or hexByKey[key]==nil then
				for _,oldNeighbor in ipairs(previous.neighbors[key] or {}) do
					if hexByKey[oldNeighbor.key]~=nil then affected[oldNeighbor.key]=true end
				end
			end
		end
	end
	-- If map.getObjects() reordered the old terrain, rebuild to retain the
	-- same deterministic neighbour order for movement/pathfinding tie breaks.
	local incremental=previous~=nil and oldOrder~=nil and not orderChanged and
		(changedCount+removedCount)*3<#hexes
	local neighbors,neighborSet={},{}
	if previous~=nil and incremental and changedCount==0 and removedCount==0 then
		-- Terrain callbacks occasionally invalidate without changing geometry.
		neighbors=previous.neighbors
		neighborSet=previous.neighborSet
	else
		local cellSize=3
		local buckets={}
		for _,hex in ipairs(hexes) do
			local x,z=math.floor(hex.position[1]/cellSize),math.floor(hex.position[3]/cellSize)
			local row=buckets[x]
			if row==nil then row={} buckets[x]=row end
			local cell=row[z]
			if cell==nil then cell={} row[z]=cell end
			cell[#cell+1]=hex
		end
		local newEdges={}
		if previous~=nil and incremental then
			-- Find only new edges, then copy-on-write just the lists they
			-- affect; stable graph arrays remain untouched and reusable.
			for _,hex in ipairs(changedHexes) do
				if geometryChanged[hex.key]~=true then
					-- A printed feature/type changed, but the hex stayed put.
					-- Carry over the exact former edges without any distance tests.
					for _,oldNeighbor in ipairs(previous.neighbors[hex.key] or {}) do
						local other=hexByKey[oldNeighbor.key]
						if other~=nil and geometryChanged[other.key]~=true and
							(changed[other.key]~=true or hexOrderByKey[other.key]<hexOrderByKey[hex.key]) then
							newEdges[#newEdges+1]={other,hex}
							affected[other.key]=true
						end
					end
				else
					local x,z=math.floor(hex.position[1]/cellSize),math.floor(hex.position[3]/cellSize)
					for bx=x-1,x+1 do
						local row=buckets[bx]
						if row~=nil then
							for bz=z-1,z+1 do
								for _,other in ipairs(row[bz] or {}) do
									if other~=hex and
										(geometryChanged[other.key]~=true or hexOrderByKey[other.key]<hexOrderByKey[hex.key]) and
										runtimeMapHexesAdjacent(other,hex)==true then
										newEdges[#newEdges+1]={other,hex}
										affected[other.key]=true
									end
								end
							end
						end
					end
				end
			end
		end
		for _,hex in ipairs(hexes) do
			local key=hex.key
			if previous~=nil and incremental and not affected[key] then
				neighbors[key]=previous.neighbors[key]
				neighborSet[key]=previous.neighborSet[key]
			else
				local list,set={},{}
				if previous~=nil and incremental and previous.hexByKey[key]==hex then
					for _,neighbor in ipairs(previous.neighbors[key] or {}) do
						if hexByKey[neighbor.key]==neighbor then
							list[#list+1]=neighbor
							set[neighbor.key]=true
						end
					end
				end
				neighbors[key]=list
				neighborSet[key]=set
			end
		end
		local function link(a,b)
			local ak,bk=a.key,b.key
			if neighborSet[ak][bk]==true then return end
			neighbors[ak][#neighbors[ak]+1]=b
			neighbors[bk][#neighbors[bk]+1]=a
			neighborSet[ak][bk]=true
			neighborSet[bk][ak]=true
		end
		if incremental then
			for _,edge in ipairs(newEdges) do link(edge[1],edge[2]) end
		else
			for _,hex in ipairs(hexes) do
				local x,z=math.floor(hex.position[1]/cellSize),math.floor(hex.position[3]/cellSize)
				for bx=x-1,x+1 do
					local row=buckets[bx]
					if row~=nil then
						for bz=z-1,z+1 do
							for _,other in ipairs(row[bz] or {}) do
								if hexOrderByKey[other.key]<hexOrderByKey[hex.key] and
									runtimeMapHexesAdjacent(other,hex)==true then link(other,hex) end
							end
						end
					end
				end
			end
		end
		for _,hex in ipairs(hexes) do
			local key=hex.key
			if not incremental or affected[key] then
				table.sort(neighbors[key],function(a,b) return hexOrderByKey[a.key]<hexOrderByKey[b.key] end)
			end
		end
	end
	if incremental then
	else
	end

	table.sort(signatureParts)
	runtimeMapTerrainCache={
		terrainObjects=terrainObjects,terrainPositions=terrainPositions,terrainRotations=terrainRotations,
		terrainEntries=terrainEntries,hexes=hexes,hexByKey=hexByKey,hexOrderByKey=hexOrderByKey,neighbors=neighbors,neighborSet=neighborSet,
		terrainSignature=table.concat(signatureParts,"|")
	}
	runtimeMapPreviousTerrainCache=nil
	return runtimeMapTerrainCache
end

function runtimeMapSnapshot()
	if runtimeMapSnapshotCache~=nil then return runtimeMapSnapshotCache end
	local objectSnapshot=runtimeMapObjectSnapshot()
	local terrainSnapshot=runtimeMapTerrainSnapshot()
	runtimeMapSnapshotCache={
		objects=objectSnapshot.objects,objectGUIDs=objectSnapshot.objectGUIDs,
		terrainObjects=terrainSnapshot.terrainObjects,terrainPositions=terrainSnapshot.terrainPositions,
		terrainRotations=terrainSnapshot.terrainRotations,terrainEntries=terrainSnapshot.terrainEntries,
		hexes=terrainSnapshot.hexes,hexByKey=terrainSnapshot.hexByKey,neighbors=terrainSnapshot.neighbors,
		neighborSet=terrainSnapshot.neighborSet,terrainSignature=terrainSnapshot.terrainSignature
	}
	return runtimeMapSnapshotCache
end

function runtimeMapHexByKey(hexes,key)
	if key==nil or hexes==nil then return nil end
	local terrainCache=runtimeMapTerrainCache
	if terrainCache~=nil and hexes==terrainCache.hexes then return terrainCache.hexByKey[key] end
	for _,hex in ipairs(hexes) do if runtimeMapHexKey(hex)==key then return hex end end
	return nil
end

function runtimeMapHexDistanceMap(hexes,starts)
	local distances={}
	local queue={}
	local terrainCache=runtimeMapTerrainCache
	local useCachedTopology=terrainCache~=nil and hexes==terrainCache.hexes
	for _,startHex in ipairs(starts or {}) do
		local key=runtimeMapHexKey(startHex)
		if key~=nil and distances[key]==nil then
			distances[key]=0
			queue[#queue+1]=startHex
		end
	end
	local head=1
	while queue[head]~=nil do
		local current=queue[head]
		head=head+1
		local currentKey=runtimeMapHexKey(current)
		local currentDistance=distances[currentKey] or 0
		if useCachedTopology==true then
			local neighbors=terrainCache~=nil and terrainCache.neighbors[currentKey] or nil
			for _,candidate in ipairs(neighbors or {}) do
				local key=runtimeMapHexKey(candidate)
				if key~=nil and distances[key]==nil then
					distances[key]=currentDistance+1
					queue[#queue+1]=candidate
				end
			end
		else
			for _,candidate in ipairs(hexes or {}) do
				local key=runtimeMapHexKey(candidate)
				if key~=nil and distances[key]==nil and runtimeMapHexesAdjacent(current,candidate)==true then
					distances[key]=currentDistance+1
					queue[#queue+1]=candidate
				end
			end
		end
	end
	return distances
end

function runtimeMapHexesAndObjects()
	local snapshot=runtimeMapSnapshot()
	return snapshot.hexes or {},snapshot.objects or {}
end

--Build a live spatial view on top of the shared runtime map. Object membership comes from the
--invalidated runtime map cache, while positions are intentionally sampled fresh so ordinary movement
--inside the map zone is immediately authoritative without persisting another map copy in gStates.
local runtimeMapSpatialCell=3
function runtimeMapSpatialSnapshot(cellSize)
	cellSize=cellSize or runtimeMapSpatialCell
	local snapshot=runtimeMapSnapshot()
	local positions={}
	local terrainObjects={}
	local terrainRotations={}
	local buckets={}
	for _, obj in pairs(snapshot.objects or {}) do
		local pos=obj.getPosition()
		positions[obj.guid]=pos
		if terrainTiles[obj.guid]~=nil then
			terrainObjects[#terrainObjects+1]=obj
			terrainRotations[obj.guid]=obj.getRotation()
		end
		local key=tostring(math.floor(pos[1]/cellSize))..":"..tostring(math.floor(pos[3]/cellSize))
		if buckets[key]==nil then buckets[key]={} end
		buckets[key][#buckets[key]+1]=obj
	end
	return {
		objects=snapshot.objects or {},positions=positions,buckets=buckets,cellSize=cellSize,
		terrainObjects=terrainObjects,terrainRotations=terrainRotations,
		terrainPositions=positions,topology=snapshot
	}
end

--Return objects from the spatial buckets around a world position. Callers still apply their exact
--distance/rules test; this only avoids rescanning unrelated map objects.
function runtimeMapSpatialNearbyObjects(spatial,pos,radius,includeObject)
	local result={}
	local seen={}
	if spatial==nil or pos==nil then return result end
	if includeObject~=nil then result[#result+1]=includeObject seen[includeObject.guid]=true end
	local cellSize=spatial.cellSize or runtimeMapSpatialCell
	local cellRadius=math.max(1,math.ceil((radius or cellSize)/cellSize))
	local baseX=math.floor(pos[1]/cellSize)
	local baseZ=math.floor(pos[3]/cellSize)
	for x=baseX-cellRadius,baseX+cellRadius do
		for z=baseZ-cellRadius,baseZ+cellRadius do
			local bucket=spatial.buckets[tostring(x)..":"..tostring(z)]
			if bucket~=nil then
				for _, obj in ipairs(bucket) do
					if seen[obj.guid]~=true then result[#result+1]=obj seen[obj.guid]=true end
				end
			end
		end
	end
	return result
end

--Resolve a world position against the same revealed-hex topology used by Movement, Proxy and Quests.
function runtimeMapHexAtPosition(pos,snapshot)
	snapshot=snapshot or runtimeMapSnapshot()
	local terrain,bearing,hexPos,feature,hexType=terrainHexAtPosition(pos,snapshot.terrainObjects,snapshot.terrainPositions,snapshot.terrainRotations)
	if terrain==nil or bearing==nil then return nil,nil,terrain,bearing,hexPos,feature,hexType end
	local key=runtimeMapHexKey(terrain.guid,bearing)
	return snapshot.hexByKey[key],key,terrain,bearing,hexPos,feature,hexType
end

--Resolve a position against a supplied revealed-hex list. Quests can pass their synchronous refresh
--cache; ordinary callers can omit both collections and use the shared runtime snapshot directly.
function runtimeMapHexForPosition(hexes,position,mapObjects)
	if position==nil then return nil end
	if hexes==nil then return runtimeMapHexAtPosition(position,runtimeMapSnapshot()) end
	local terrainCache=runtimeMapTerrainCache
	local objectCache=runtimeMapObjectCache
	if terrainCache~=nil and hexes==terrainCache.hexes and
		(mapObjects==nil or (objectCache~=nil and mapObjects==objectCache.objects)) then
		return runtimeMapHexAtPosition(position,terrainCache)
	end
	local terrain,bearing=terrainHexAtPosition(position,mapObjects)
	if terrain==nil or bearing==nil then return nil end
	local key=runtimeMapHexKey(terrain.guid,bearing)
	for _,hex in ipairs(hexes) do
		if runtimeMapHexKey(hex)==key then return hex end
	end
	return nil
end

-- TTS lets the Black Game Master and Grey spectators trigger permitted UI actions,
-- but broadcastToColor cannot address those colours. Keep their feedback visible
-- without interrupting the action or changing who is allowed to click.
function safeBroadcastToColor(message,color,tint)
	if color=="Black" or color=="Grey" then
		broadcastToAll(message,tint)
		return
	end
	local recipient=type(color)=="string" and Player[color] or nil
	if recipient==nil or recipient.seated~=true then
		broadcastToAll(message,tint)
		return
	end
	broadcastToColor(message,color,tint)
end

-- Player permission helpers
--checks the clicking player matches the current turn
function legalPlayerCheck(clickingPlayersColor, playerPosExpected, rule, quiet)
	-- Passive object events may need a permission result without a button-click warning.
	--Grey is TTS spectator, not a Player[] seat. Reject it before touching the Player userdata,
	--and never allow the dummy-turn exception below to turn a spectator click into a legal action.
	if clickingPlayersColor=="Grey" then return false end
	--converts player color in to a posiion value
	local playerPosition=0
	local clickingPlayer=nil
	if type(clickingPlayersColor)=="string" and clickingPlayersColor~="Black" then clickingPlayer=Player[clickingPlayersColor] end
	if clickingPlayersColor~="Black" and clickingPlayer~=nil and clickingPlayer.seated==true then
		local handTransform=clickingPlayer.getHandTransform()
		if handTransform~=nil and handTransform.position~=nil then playerPosition=math.ceil((handTransform.position[1]+97.59)/40) end
	end
	local currentTurn=gStates~=nil and gStates.turnNumber~=nil and turnOrder[gStates.turnNumber] or nil
	local dummyMage=gStates~=nil and gStates.positionMageKnight~=nil and gStates.positionMageKnight[5] or nil
	if playerPosition==playerPosExpected or clickingPlayersColor=="Black" or
		(rule==nil and currentTurn~=nil and dummyMage~=nil and currentTurn.mage==dummyMage) then
		return true
	else
		for a=1, #turnOrder, 1 do
			local details=turnOrder[a]
			if quiet~=true and details~=nil and details.seatPos==playerPosExpected then
				broadcastToAll(joinLang({"{en}Only player sitting at {it}Solo il giocatore seduto al posto di {ru}Только игрок, сидящий на месте {zh-tw}只有{zh-cn}只有{ko}오직 플레이어 {es}Solo el jugador sentado en {fr}Seul le joueur assis à {pt-br}Único jogador sentando em {de}Nur Spieler, die auf ", translateWord[details.mage], "{en} or Game Master(Black) may press this.\n(Change seats by left clicking your Name found in the upper right corner){it} o il Game Master (Nero) può premere questo pulsante.\n(Per cambiare posto, fai clic con il tasto sinistro sul tuo nome in alto a destra){ru} или на месте Game Master (Черный) может нажать сюда.\n(Чтобы сменить место, щелкните ЛКМ по своему имени, указанному в правом верхнем углу){zh-tw}和黑色玩家可以操作(你可以单击右上角你的名字更改颜色){zh-cn}和黑色玩家可以操作(你可以单击右上角你的名字更改颜色){ko}본인이나 게임 마스터(검정)만이 클릭할 수 있습니다.\n(자리를 바꾸려면 우상단의 버튼에서 닉네임을 클릭하세요){es} o Game Master (Negro) puede presionar esto.\n(Cambie de asiento haciendo clic izquierdo en su nombre que se encuentra en la esquina superior derecha){fr} ou au Game Master (Black) peut appuyer dessus.\n(Changez de siège en cliquant avec le bouton gauche sur votre nom trouvé dans le coin supérieur droit){pt-br} Jogador Mestre (Preto) pode pressionar isto.\nMude assentos apertando no seu nome no canto superior direito{de} oder Game Master(Black) kann dies drücken.\n(Wechseln Sie den Sitzplatz, indem Sie mit der linken Maustaste auf Ihren Namen in der oberen rechten Ecke klicken)"}), warningColor)
				break
			end
		end
		return false
	end
end

-- Stable physical-object identity helpers. Nicknames/Descriptions are display text and may be translated;
--GM Notes stay English-only and are the preferred script-facing identity when GUID/data lookup is not practical.
local SCRIPT_MANA_COLORS={Red=true,Blue=true,Green=true,White=true,Gold=true,Black=true}

function scriptObjectId(obj)
	if obj==nil then return "" end
	local notes=obj.getGMNotes~=nil and tostring(obj.getGMNotes() or "") or ""
	if notes~="" then return notes end
	if obj.getName~=nil then return joinLangEnglish(tostring(obj.getName() or "")) end
	return ""
end

function isShieldObject(obj)
	local id=scriptObjectId(obj)
	return id=="Shield" or id:sub(1,7)=="Shield|"
end

function shieldOwner(obj)
	local id=scriptObjectId(obj)
	local owner=id:match("^Shield|(.+)$")
	if owner~=nil and owner~="" then return owner end
	if id=="Shield" and obj~=nil and obj.getDescription~=nil then
		local description=joinLangEnglish(tostring(obj.getDescription() or ""))
		if description~="" then return description end
	end
	return nil
end

function manaTokenColor(obj)
	if obj==nil then return nil end
	local notes=obj.getGMNotes~=nil and tostring(obj.getGMNotes() or "") or ""
	if SCRIPT_MANA_COLORS[notes]==true then return notes end
	if obj.getDescription~=nil then
		local description=joinLangEnglish(tostring(obj.getDescription() or ""))
		if SCRIPT_MANA_COLORS[description]==true then return description end
	end
	if obj.getName~=nil then
		local name=joinLangEnglish(tostring(obj.getName() or ""))
		local color=name:match("^([%a]+) Mana$")
		if SCRIPT_MANA_COLORS[color]==true then return color end
	end
	return nil
end

function isManaTokenFigurine(obj)
	return obj~=nil and obj.type=="Figurine" and manaTokenColor(obj)~=nil
end

function isQuestCardObject(obj)
	if obj==nil then return false end
	if scriptObjectId(obj)=="Quest" then return true end
	if obj.getDescription~=nil then return joinLangEnglish(tostring(obj.getDescription() or ""))=="Quest" end
	return false
end

function gameCardPrimaryColor(obj)
	if obj==nil then return nil end
	local details=gameCards~=nil and gameCards[obj.guid] or nil
	if details~=nil and details.color~=nil then
		if type(details.color)=="table" then return details.color[1] end
		return details.color
	end
	if obj.getDescription~=nil then
		local description=joinLangEnglish(tostring(obj.getDescription() or ""))
		if SCRIPT_MANA_COLORS[description]==true then return description end
	end
	return nil
end

-- Stable card identity helpers
--Card identity helpers. Object Nicknames are display/search text and may be translated,
--so script logic must use stable GUID-backed card data instead.
function gameCardType(obj)
	if obj==nil or gameCards[obj.guid]==nil then return nil end
	return gameCards[obj.guid].cardType
end
function isTacticCard(obj)
	if obj==nil then return false end
	for i=1, #tacticCard do if obj.guid==tacticCard[i] then return true end end
	return false
end
