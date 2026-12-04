-- Persistent visual links between generated combat resources and enemy objects.

local assignmentColors={
	armour={1.0,0.55,0.1},   -- Attack, Ranged, Siege
	attack={0.25,0.6,1.0},   -- Block and Influence used as Psychic Block
	damage={1.0,0.1,0.1},    -- Damage that an unblocked enemy attack assigns to a Unit
	other={0.95,0.18,0.78}}
local DAMAGE_BUTTON_LIMIT=6
-- Damage phase state is runtime-only: every unblocked attack starts on the Hero until the player targets Units.
local damageTargets={}   -- attack key -> ordered Unit GUIDs
local damagePending=nil  -- {key=,color=} while the player is choosing a Unit for an attack
local damageSpec={attacks={},units={},byOwner={},byKey={},reserved={}}
local damageButtonObjects={}
local damageOwnerSignatures={}
local damageTargetUnits={}
local damageSignature=""
local assignmentThickness=0.08
local damageThickness=0.045 -- Thinner red enemy-to-Unit damage links; other arrows unchanged.
local previewThickness=0.047
local assignmentHeight=1.1
local previewHeight=1.3
local arrowHeadLength=0.34
local arrowHeadAngle=0.55
local assignmentRegistry={}
-- Once Damage has been committed, older targets and their lines are historical.
-- Rewind Time (not moving a card) is the way to undo these assignments.
local function combatCommittedLock()
    local storage=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.WoundLedger")
    local ledger=storage.peek(gStates,storage.activeSeat(gStates,turnOrder))
    local lock=ledger~=nil and ledger.phaseLock or nil
    return lock~=nil and lock.turn==gStates.turnNumber and lock or nil
end

local function combatCommittedSource(key)
    local lock=combatCommittedLock~=nil and combatCommittedLock() or nil
    return lock~=nil and (lock.sourceKeys or {})[key]==true
end
local targetingByPlayer={}
local blockLinkPending={} -- Player colour -> Spirit Guides Skill GUID while selecting a Block source.
local readyUnitPending={} -- Player colour -> {sourceGUID,sourceKey,seat,limit}
local readyUnitTargetButtons={}
local targetButtonObjects={}
local assignmentCounter=0
local refreshScheduled=false
local scheduleRefresh
local renderedSignature=nil
local renderedAssignmentLineKeys={}

-- Seat-owned logical assignment state. The physical vector/overlay renderer
-- and the authoritative save/commit operations still belong to the live turn.
-- Bind only to the actual active hero, never to a caller-supplied seat.
local assignmentSeatRuntime={bySeat={}}
assignmentSeatRuntime.newDraft=function()
    return {
        assignmentRegistry={},
        assignmentCounter=0,
        targetingByPlayer={},
        blockLinkPending={},
        readyUnitPending={},
        damageTargets={},
        damagePending=nil,
        damageSpec={attacks={},units={},byOwner={},byKey={},reserved={}},
        damageSignature="",
        visualLines=nil,
    }
end
assignmentSeatRuntime.capture=function()
    local draft=assignmentSeatRuntime.active
    if draft==nil then return end
    draft.assignmentRegistry=assignmentRegistry
    draft.assignmentCounter=assignmentCounter
    draft.targetingByPlayer=targetingByPlayer
    draft.blockLinkPending=blockLinkPending
    draft.readyUnitPending=readyUnitPending
    draft.damageTargets=damageTargets
    draft.damagePending=damagePending
    draft.damageSpec=damageSpec
    draft.damageSignature=damageSignature
end
function attackAssignmentsBindActiveSeat()
    local current=gStates~=nil and turnOrder~=nil and turnOrder[gStates.turnNumber] or nil
    local seat=current~=nil and current.seatPos or nil
    if type(seat)~="number" or seat%1~=0 or seat<1 or seat>4 then seat=nil end
    local previous=assignmentSeatRuntime.active
    if previous~=nil and assignmentSeatRuntime.seat==seat then return end
    if previous~=nil then
        assignmentSeatRuntime.capture()
        -- Normal turn cleanup has already removed the outgoing physical
        -- overlays. Completed turns must not be resurrected next round.
        if assignmentSeatRuntime.seat~=nil then
            assignmentSeatRuntime.bySeat[assignmentSeatRuntime.seat]=nil
        end
    end
    local draft=seat~=nil and assignmentSeatRuntime.bySeat[seat] or nil
    if draft==nil then draft=assignmentSeatRuntime.newDraft() end
    if seat~=nil then assignmentSeatRuntime.bySeat[seat]=draft end
    assignmentSeatRuntime.active=draft
    assignmentSeatRuntime.seat=seat
    if previous==nil then
        -- Adopt initial aliases (including any restoration before binding).
        assignmentSeatRuntime.capture()
        return
    end
    assignmentRegistry=draft.assignmentRegistry
    assignmentCounter=draft.assignmentCounter
    targetingByPlayer=draft.targetingByPlayer
    blockLinkPending=draft.blockLinkPending
    readyUnitPending=draft.readyUnitPending
    damageTargets=draft.damageTargets
    damagePending=draft.damagePending
    damageSpec=draft.damageSpec
    damageSignature=draft.damageSignature
end

-- A split source (one card feeding two targets) is keyed "<card guid>#<part>"; the physical object is the card.
local function assignmentBaseGUID(key)
	return type(key)=="string" and key:match("^[^#]+") or key
end

local function assignmentKeyMatches(entryKey,wanted)
	if entryKey==wanted then return true end
	return type(wanted)=="string" and wanted:find("#",1,true)==nil and assignmentBaseGUID(entryKey)==wanted
end

-- Resource names/parts map to an arrow kind: Attack (orange), Block (blue)
-- or other effects and Move (purple). Persisted kind names stay unchanged.
function attackAssignmentsKindFor(resource)
	local text=tostring(resource or ""):lower()
    if text:find("reduction",1,true) or text:find("effect",1,true)
        or text:find("explosiveattack",1,true)
        or text:find("move",1,true) then return "other" end
	if text:find("attack",1,true) or text:find("siege",1,true) or text:find("ranged",1,true)
		or text:find("range",1,true) then return "armour" end
	if text:find("block",1,true) or text:find("influence",1,true) then return "attack" end
	return "other"
end

local function assignmentColorFor(kind)
	return assignmentColors[kind] or assignmentColors.other
end

local function colorComponentsMatch(color,wanted)
	local red=color[1] or color.r
	local green=color[2] or color.g
	local blue=color[3] or color.b
	if type(red)~="number" or type(green)~="number" or type(blue)~="number" then return false end
	if red>1 or green>1 or blue>1 then red,green,blue=red/255,green/255,blue/255 end
	return math.abs(red-wanted[1])<0.02
		and math.abs(green-wanted[2])<0.02
		and math.abs(blue-wanted[3])<0.02
end

local function assignmentColorMatches(color)
	if type(color)~="table" then return false end
	for _,wanted in pairs(assignmentColors) do
		if colorComponentsMatch(color,wanted) then return true end
	end
	return false
end

local function isAssignmentLine(line)
	return type(line)=="table" and assignmentColorMatches(line.color)
		and type(line.thickness)=="number"
		and (math.abs(line.thickness-assignmentThickness)<0.001
            or math.abs(line.thickness-damageThickness)<0.001
            or math.abs(line.thickness-previewThickness)<0.001)
end

local function vectorComponents(vector)
	if type(vector)~="table" then return nil end
	return vector[1] or vector.x,vector[2] or vector.y,vector[3] or vector.z
end

local function vectorLineKey(line)
	if type(line)~="table" or type(line.points)~="table" then return nil end
	local parts={}
	for _,point in ipairs(line.points) do
		local x,y,z=vectorComponents(point)
		if type(x)~="number" or type(y)~="number" or type(z)~="number" then return nil end
		parts[#parts+1]=string.format("%.3f,%.3f,%.3f",x,y,z)
	end
	if #parts<2 or type(line.thickness)~="number" then return nil end
	return table.concat(parts,";")..":"..string.format("%.3f",line.thickness)
end

local function assignmentLineKeys(lines)
	local keys={}
	for _,line in ipairs(lines) do
		local key=vectorLineKey(line)
		if key~=nil then keys[key]=true end
	end
	return keys
end

function attackAssignmentsWithoutVectorLines(lines)
	local result={}
	for _,line in pairs(lines or {}) do
		local key=vectorLineKey(line)
		if not isAssignmentLine(line) and (key==nil or renderedAssignmentLineKeys[key]~=true) then
			result[#result+1]=line
		end
	end
	return result
end

local function positionAtHeight(position,height)
	return {position[1],height or assignmentHeight,position[3]}
end

local function assignmentLines(sourcePosition,targetPosition,color,noHead)
	color=color or assignmentColors.other
	local from=positionAtHeight(sourcePosition)
	local to=positionAtHeight(targetPosition)
	local dx,dz=to[1]-from[1],to[3]-from[3]
	local distance=math.sqrt(dx*dx+dz*dz)
	if distance<0.01 then return nil end
	if noHead then return {{points={from,to},color=color,
        thickness=color==assignmentColors.damage and damageThickness or assignmentThickness,
        rotation={0,0,0}}} end
	local dirX,dirZ=dx/distance,dz/distance
	local pullBack=math.min(arrowHeadLength*3,distance*0.5)
	to={to[1]-dirX*pullBack,assignmentHeight,to[3]-dirZ*pullBack}
	local sideX,sideZ=-dirZ,dirX
	local lines={{points={from,to},color=color,thickness=assignmentThickness,rotation={0,0,0}}}
	for _,side in ipairs({-1,1}) do
		local backX=dirX*math.cos(arrowHeadAngle)+sideX*side*math.sin(arrowHeadAngle)
		local backZ=dirZ*math.cos(arrowHeadAngle)+sideZ*side*math.sin(arrowHeadAngle)
		local wing={to[1]-backX*arrowHeadLength,assignmentHeight,to[3]-backZ*arrowHeadLength}
		lines[#lines+1]={points={to,wing},color=color,thickness=assignmentThickness,rotation={0,0,0}}
	end
	return lines
end

-- Only the previous pass's static geometry is retained. Positions and live
-- object validity are sampled anew every pass; no userdata is cached.
local previousArrowGeometry={}
local function activeVisualLines()
	local lines={}
    local positions,nextGeometry={},{}
    local function positionOf(guid)
        if guid==nil then return nil end
        local position=positions[guid]
        if position~=nil then return position or nil end
        local obj=getObjectFromGUID(guid)
        if obj~=nil and not obj.isDestroyed() then
            local live=obj.getPosition()
            position={live[1],0,live[3]}
        else
            position=false
        end
        positions[guid]=position
        return position or nil
    end
    local function appendStatic(sourceGUID,targetGUID,color,noHead,frozen,dedupe)
        local from=frozen or positionOf(sourceGUID)
        local to=positionOf(targetGUID)
        if from==nil or to==nil then return end
        local key=sourceGUID.."\0"..targetGUID.."\0"..tostring(color)
            .."\0"..tostring(noHead==true).."\0"..tostring(frozen~=nil)
        if dedupe and nextGeometry[key]~=nil then return end
        local cached=nextGeometry[key] or previousArrowGeometry[key]
        -- Exact X/Z comparisons preserve the original geometry for even tiny
        -- changes. Y is deliberately irrelevant at the fixed arrow height.
        if cached==nil or cached.sx~=from[1] or cached.sz~=from[3]
            or cached.tx~=to[1] or cached.tz~=to[3] then
            cached={sx=from[1],sz=from[3],tx=to[1],tz=to[3],
                lines=assignmentLines(from,to,color,noHead) or {}}
        end
        nextGeometry[key]=cached
        for _,line in ipairs(cached.lines) do lines[#lines+1]=line end
    end
    local lock=combatCommittedLock~=nil and combatCommittedLock() or nil
	for _,entry in pairs(assignmentRegistry) do
        local frozen=lock~=nil and (lock.sourceKeys or {})[entry.sourceGUID]==true
            and (lock.positions or {})[entry.sourceGUID] or nil
        -- Frozen sources use the saved play-area position; targets remain live.
        appendStatic(assignmentBaseGUID(entry.sourceGUID),entry.targetGUID,
            assignmentColorFor(entry.kind),false,frozen)
	end
    -- Readying links remain visible even after their Command token returns to
    -- the ready slot. They identify the specific effect that authorised reuse.
    if resourceCardsPanelOpen~=nil and resourceCardsPanelOpen() then
        for sourceKey,link in pairs(gStates~=nil and gStates.unitReadyLinks or {}) do
            appendStatic(unitHistorySourceBase(sourceKey),link.unitGUID,assignmentColors.other)
        end
    end
    for color,pending in pairs(readyUnitPending) do
        local source=getObjectFromGUID(pending.sourceGUID)
        local player=Player[color]
        local pointer=player~=nil and player.getPointerPosition() or nil
        if source~=nil and pointer~=nil then
            lines[#lines+1]={points={
                positionAtHeight(source.getPosition(),previewHeight),
                positionAtHeight(pointer,previewHeight)},
                color=assignmentColors.other,thickness=previewThickness,
                rotation={0,0,0}}
        end
    end
    -- Spirit Guides may link to a Block source anywhere in the play area.
    -- Its purple arrow is separate from enemy Attack/Block assignments.
    for skillGUID,targetGUID in pairs(gStates~=nil and gStates.blockSourceLinks or {}) do
        appendStatic(skillGUID,targetGUID,assignmentColors.other)
    end
    -- Ambush's card buff is independent of its blue Cumbersome Move arrow.
    -- Only the tracker shows this purple, card-to-card targeting link.
    if resourceCardsPanelOpen~=nil and resourceCardsPanelOpen() then
        for sourceGUID,targetGUID in pairs(gStates~=nil and gStates.ambushCombatLinks or {}) do
            appendStatic(sourceGUID,targetGUID,assignmentColors.other)
        end
    end
	for key,guids in pairs(damageTargets) do
		local attack=damageSpec.byKey[key]
		if attack~=nil then
            for _,guid in ipairs(guids) do
                appendStatic(attack.owner,guid,assignmentColors.damage,true)
            end
        end
	end
	-- A forced first recipient is also a real damage assignment and should be visible
	-- without making the player click an additional control.
	for _,attack in ipairs(damageSpec.attacks) do
		local guid=attack.firstDamageUnit
		if guid~=nil and damageSpec.units[guid]==true then
			local manuallyLinked=false
			for _,manual in ipairs(damageTargets[attack.key] or {}) do
				if manual==guid then manuallyLinked=true break end
			end
			if not manuallyLinked then
                appendStatic(attack.owner,guid,assignmentColors.damage,true)
			end
		end
	end
	if damagePending~=nil then
		local attack=damageSpec.byKey[damagePending.key]
		local owner=attack~=nil and getObjectFromGUID(attack.owner) or nil
		local player=Player[damagePending.color]
		local pointer=player~=nil and player.getPointerPosition() or nil
		if owner~=nil and pointer~=nil then
			lines[#lines+1]={points={positionAtHeight(owner.getPosition(),previewHeight),positionAtHeight(pointer,previewHeight)},
				color=assignmentColors.damage,thickness=previewThickness,rotation={0,0,0}}
		end
	end
    for color,skillGUID in pairs(blockLinkPending) do
        local player=Player[color]
        local source=getObjectFromGUID(skillGUID)
        local pointer=player~=nil and player.getPointerPosition() or nil
        if source~=nil and pointer~=nil then
            lines[#lines+1]={points={positionAtHeight(source.getPosition(),previewHeight),
                positionAtHeight(pointer,previewHeight)},color=assignmentColors.other,
                thickness=previewThickness,rotation={0,0,0}}
        end
    end
	for color,pending in pairs(targetingByPlayer) do
		local player=Player[color]
		local pointer=player~=nil and player.getPointerPosition() or nil
		local source=getObjectFromGUID(assignmentBaseGUID(pending.sourceGUID))
		if pointer~=nil and source~=nil and not source.isDestroyed() then
			local from=positionAtHeight(source.getPosition(),previewHeight)
			local to=positionAtHeight(pointer,previewHeight)
			lines[#lines+1]={points={from,to},color=assignmentColorFor(pending.kind),thickness=previewThickness,rotation={0,0,0}}
		end
	end
    -- Disposable planning probe only. These are visual specifications, not
    -- authoritative targets: do not add them to assignmentRegistry or persist.
    -- The normal renderer, geometry cache and vector ownership remain shared.
    if resourceTrackerExperimentVisualSpecs~=nil then
        for seat=1,4 do
            for _,spec in ipairs(resourceTrackerExperimentVisualSpecs[seat] or {}) do
                local damage=spec.resource=="damage"
                appendStatic(spec.sourceGUID,spec.targetGUID,
                    damage and assignmentColors.damage or assignmentColorFor(attackAssignmentsKindFor(spec.resource)),damage,nil,true)
            end
        end
    end
    -- Removed assignments and missing objects are pruned automatically.
    previousArrowGeometry=nextGeometry
	return lines
end

-- Only one owner publishes its newly calculated geometry. A Global redraw
-- must contain every published seat, plus any non-combat vector lines.
-- The solo path returns the original list without copying or concatenating.
local function composeSeatVisualLines(runtime,activeLines)
    if runtime==nil or runtime.active==nil then return activeLines end
    runtime.active.visualLines=activeLines
    local combined
    for seat=1,4 do
        local draft=runtime.bySeat[seat]
        if draft~=nil and draft~=runtime.active and draft.visualLines~=nil
            and #draft.visualLines>0 then
            if combined==nil then
                combined={}
                for _,line in ipairs(activeLines) do combined[#combined+1]=line end
            end
            for _,line in ipairs(draft.visualLines) do combined[#combined+1]=line end
        end
    end
    return combined or activeLines
end

local function composedVisualLines()
    return composeSeatVisualLines(assignmentSeatRuntime,activeVisualLines())
end

function attackAssignmentsAppendVectorLines(lines,prepared)
	local assignmentLinesNow=prepared or composedVisualLines()
	local result=attackAssignmentsWithoutVectorLines(lines)
	for _,line in ipairs(assignmentLinesNow) do result[#result+1]=line end
	renderedAssignmentLineKeys=assignmentLineKeys(assignmentLinesNow)
	return result
end

local function vectorLineSignature(lines)
	local parts={}
	for _,line in ipairs(lines) do
		for _,point in ipairs(line.points or {}) do
			parts[#parts+1]=string.format("%.2f,%.2f,%.2f",point[1],point[2],point[3])
		end
		parts[#parts+1]=tostring(line.thickness)
		local color=line.color or {}
		parts[#parts+1]=tostring(color[1])..tostring(color[2])..tostring(color[3])
	end
	return table.concat(parts,";")
end

-- Share the exact eligibility test between the Ruthless Coercion control
-- and the physical Unit click targets. A Command spent on an earlier turn
-- may have no current activation history, but can still be readied.
local function readyUnitCandidates(seat,levelLimit)
    local candidates={}
    if seat==nil then return candidates end
    local state=unitLayoutResourceState(seat)
    local layout=nil
    for _,entry in ipairs(state~=nil and state.units or {}) do
        local data=gameCards~=nil and gameCards[entry.guid] or nil
        if not entry.ready and entry.unwounded
            and (levelLimit==nil
                or (data~=nil and (tonumber(data.level) or math.huge)<=levelLimit)) then
            local spent=unitHistoryUses(entry.guid)[1]~=nil
            if not spent and resourceUnitsCommandSpent~=nil then
                layout=layout or unitLayoutSnapshot(seat)
                for _,token in ipairs(layout~=nil and layout.commands or {}) do
                    if resourceUnitsCommandSpent(token.guid) then
                        local unit=unitLayoutCommandTarget(token,seat)
                        if unit~=nil and unit.guid==entry.guid then
                            spent=true
                            break
                        end
                    end
                end
            end
            if spent then candidates[entry.guid]=entry.unit end
        end
    end
    return candidates
end

function attackAssignmentsHasReadyTarget(seat,levelLimit)
    return next(readyUnitCandidates(seat,levelLimit))~=nil
end

local function syncReadyUnitButtons()
    local candidates={}
    for _,pending in pairs(readyUnitPending) do
        for guid,obj in pairs(readyUnitCandidates(pending.seat,pending.limit)) do
            candidates[guid]=obj
        end
    end
    for guid,obj in pairs(candidates) do
        if readyUnitTargetButtons[guid]==nil and obj~=nil and not obj.isDestroyed() then
            local bounds=obj.getBounds()
            local scale=obj.getScale()
            local size=bounds~=nil and bounds.size~=nil and bounds.size[1] or 1.5
            obj.createButton({click_function="attackAssignmentReadyUnitClicked",
                function_owner=Global,label="",position={0,0.28,0},rotation={0,0,0},
                width=size/((scale~=nil and scale.x) or 1)*450,
                height=size/((scale~=nil and scale.z) or 1)*650,
                color={0,0,0,0}})
            readyUnitTargetButtons[guid]=true
        end
    end
    for guid in pairs(readyUnitTargetButtons) do
        if candidates[guid]==nil then
            local obj=getObjectFromGUID(guid)
            if obj~=nil then
                for _,button in ipairs(obj.getButtons() or {}) do
                    if button.click_function=="attackAssignmentReadyUnitClicked" then
                        obj.removeButton(button.index)
                    end
                end
            end
            readyUnitTargetButtons[guid]=nil
        end
    end
end

local function syncTargetButtons(monsters)
    syncReadyUnitButtons()
	local shouldShow=next(targetingByPlayer)~=nil or next(blockLinkPending)~=nil
	local live={}
	if shouldShow then
        local candidates={}
        if next(targetingByPlayer)~=nil then
            for _,pending in pairs(targetingByPlayer) do
                if pending.resource=="ambush" then
                    -- One Ambush control can aim at either an Action card or a
                    -- Cumbersome enemy. Both target classes use the same
                    -- invisible object button, but retain independent links.
                    if resourceCardsAmbushLinkTargets~=nil then
                        for guid,obj in pairs(resourceCardsAmbushLinkTargets(pending.sourceGUID)) do
                            candidates[guid]=obj
                        end
                    end
                    if resourceCardsCombatTargetObjects~=nil
                        and resourceCardsAmbushCombatMoveActive~=nil
                        and resourceCardsAmbushCombatMoveActive(pending.sourceGUID) then
                        for guid,obj in pairs(resourceCardsCombatTargetObjects(monsters)) do
                            if resourceCardsCombatTargetAcceptsMove~=nil
                                and resourceCardsCombatTargetAcceptsMove(guid) then
                                candidates[guid]=obj
                            end
                        end
                    end
                elseif resourceCardsCombatTargetObjects~=nil then
                    for guid,obj in pairs(resourceCardsCombatTargetObjects(monsters)) do
                        candidates[guid]=obj
                    end
                end
            end
        end
        if next(blockLinkPending)~=nil and resourceCardsBlockLinkTargets~=nil then
            for guid,obj in pairs(resourceCardsBlockLinkTargets()) do candidates[guid]=obj end
        end
        for guid,obj in pairs(candidates) do
            if obj~=nil and not obj.isDestroyed() then
                live[guid]=obj
                if targetButtonObjects[guid]==nil then
                    local bounds=obj.getBounds()
                    local diameter=bounds~=nil and bounds.size~=nil and bounds.size[1] or 1.5
                    local scale=obj.getScale()
                    local size=diameter/((scale~=nil and scale.x) or 1)*500
                    obj.createButton({
                        click_function="attackAssignmentTargetClicked",function_owner=Global,
                        label="",position={0,0.25,0},rotation={0,0,0},
                        width=size,height=size,color={0,0,0,0},
                    })
                    targetButtonObjects[guid]=obj
                end
            end
        end
    end
	for guid,obj in pairs(targetButtonObjects) do
		if live[guid]==nil then
			local liveObject=getObjectFromGUID(guid)
			if liveObject~=nil then
				for _,button in pairs(liveObject.getButtons() or {}) do
					if button.click_function=="attackAssignmentTargetClicked" then
						liveObject.removeButton(button.index)
					end
				end
			end
			targetButtonObjects[guid]=nil
		end
	end
end

-- Called by the event-driven combat scan; polling is reserved for pointer lines.
function attackAssignmentsRefreshTargetButtons(monsters)
    if next(targetingByPlayer)~=nil or next(blockLinkPending)~=nil
        or next(readyUnitPending)~=nil then syncTargetButtons(monsters) end
end

-- Compare the actual assignment geometry and colour as a multiset. Other
-- vector owners may replace the table's lines between calculator refreshes.
local function assignmentLinesIntact(desired,current)
    local function key(line)
        local geometry=vectorLineKey(line)
        local r,g,b=vectorComponents(line.color)
        if geometry==nil or r==nil or g==nil or b==nil then return nil end
        return geometry..string.format(":%.3f,%.3f,%.3f",r,g,b)
    end
    local counts={}
    for _,line in ipairs(desired) do
        local k=key(line)
        if k==nil then return false end
        counts[k]=(counts[k] or 0)+1
    end
    for _,line in pairs(current) do
        local geometry=vectorLineKey(line)
        if isAssignmentLine(line) or (geometry~=nil and renderedAssignmentLineKeys[geometry]) then
            local k=key(line)
            if k==nil or (counts[k] or 0)==0 then return false end
            counts[k]=counts[k]-1
        end
    end
    for _,count in pairs(counts) do if count~=0 then return false end end
    return true
end

local function refreshRenderedLines(force,verify)
	local lines=(composedVisualLines or activeVisualLines)()
	local signature=vectorLineSignature(lines)
    local current
    if not force and signature==renderedSignature then
        if not verify then return end
        current=Global.getVectorLines() or {}
        if assignmentLinesIntact(lines,current) then return end
    end
	Global.setVectorLines(attackAssignmentsAppendVectorLines(current or Global.getVectorLines() or {},lines))
    if resourceCardsTraceMutation~=nil then resourceCardsTraceMutation("arrow.redraw",#lines.." lines") end
	renderedSignature=signature
end

-- Explicit probe publish/clear, including when the live tracker is closed.
function attackAssignmentsRefreshExperimentVisuals()
    refreshRenderedLines(false,true)
end

function attackAssignmentsRefreshReadyUI()
    syncTargetButtons()
    refreshRenderedLines()
    scheduleRefresh()
end

-- A settled card scan may grant, invalidate or re-point an Ambush buff.
-- The line renderer already caches its signature to avoid unnecessary writes.
function attackAssignmentsRefreshAmbushLinks()
    refreshRenderedLines()
end

-- An explicit targeting control on Rejuvenate/Herbalists selects the Unit to
-- ready. This is separate from enemy-targeting and damage assignment.
function attackAssignmentsBeginUnitReady(sourceGUID,sourceKey,playerColor,limit)
    if not resourceCardsPlayerCanEdit(playerColor)
        or (resourceCardsReadySourceValid~=nil
            and not resourceCardsReadySourceValid(sourceKey)) then return false end
    local active=turnOrder~=nil and gStates~=nil and turnOrder[gStates.turnNumber] or nil
    if active==nil then return false end
    local pending=readyUnitPending[playerColor]
    if pending~=nil and pending.sourceKey==sourceKey then
        readyUnitPending[playerColor]=nil
    else
        readyUnitPending[playerColor]={sourceGUID=sourceGUID,sourceKey=sourceKey,
            seat=active.seatPos,limit=limit}
    end
    syncTargetButtons()
    refreshRenderedLines()
    scheduleRefresh()
    return true
end

function attackAssignmentReadyUnitClicked(unit,playerColor)
    return safeCallback("attackAssignmentReadyUnitClicked",function()
        if not resourceCardsPlayerCanEdit(playerColor) then return end
        local pending=readyUnitPending[playerColor]
        if pending==nil or unit==nil then return end
        local state=unitLayoutResourceState(pending.seat)
        local eligible=false
        for _,entry in ipairs(state~=nil and state.units or {}) do
            if entry.guid==unit.guid and not entry.ready and entry.unwounded then
                eligible=true break
            end
        end
        if not eligible or not unitHistoryReadyLink(pending.sourceKey,
            unit.guid,pending.seat,pending.limit) then return end
        readyUnitPending[playerColor]=nil
        syncTargetButtons()
        refreshRenderedLines()
        if resourceCardsSourceChanged~=nil then resourceCardsSourceChanged() end
    end)
end

-- Static arrows are refreshed by object/assignment events. Only live pointer previews
-- need the repeating refresh loop.
local function hasRuntimeWork()
    return next(targetingByPlayer)~=nil or next(blockLinkPending)~=nil
        or next(readyUnitPending)~=nil
        or damagePending~=nil
end

scheduleRefresh=function()
	if refreshScheduled or not hasRuntimeWork() then return end
	refreshScheduled=true
	safeWaitTime("PlayingGame.Combat.AttackAssignments",function()
		refreshScheduled=false
		refreshRenderedLines()
		if hasRuntimeWork() then scheduleRefresh() end
	end,0.2)
end

-- Enemy attack -> Unit damage assignment marker (not the Unit -> Enemy resource target).
-- Registered as MKDamageTargetIcon in UIAssets.lua for TTS preload.
local DAMAGE_DECAL_URL="https://steamusercontent-a.akamaihd.net/ugc/16695628476303620030/8C3369792E242542F0F8F489F12A4CABFA278F98/"
local damageButtonX={}
local damageBaseX={} -- Stable physical footprint, captured before target overlays are added.

local function removeDamageButtons(obj)
	local buttons=obj.getButtons() or {}
	for i=#buttons,1,-1 do
		if tostring(buttons[i].click_function):find("^attackAssignmentDamage")~=nil then obj.removeButton(buttons[i].index) end
	end
	local decals,kept,found=obj.getDecals() or {},{},false
	for _,decal in ipairs(decals) do
		if tostring(decal.name):find("^DamageTarget")~=nil then found=true else kept[#kept+1]=decal end
	end
	if found then obj.setDecals(kept) end
end

local function damageUsedBy(guid,exceptKey)
	for key,guids in pairs(damageTargets) do
		if key~=exceptKey then
			for _,used in ipairs(guids) do
				if used==guid then return key end
			end
		end
	end
	return nil
end

-- A full-size transparent classic button turns a Unit card into the
-- click target. Shared with Unit replacement so no visible DISBAND button is
-- needed; both flows use the same card-sized hit area as damage assignment.
function attackAssignmentsAddInvisibleUnitTargetButton(obj,clickFunction)
	if obj==nil or obj.isDestroyed() then return false end
	for _,button in ipairs(obj.getButtons() or {}) do
		if button.click_function==clickFunction then return true end
	end
	local bounds=obj.getBounds()
	local scale=obj.getScale() or {x=1,y=1,z=1}
	if bounds==nil or bounds.size==nil then return false end
	obj.createButton({click_function=clickFunction,function_owner=Global,label="",
		position={0,bounds.size[2]/(scale.y or 1)/2+0.2,0},rotation={0,0,0},
		width=bounds.size[1]/(scale.x or 1)*500,height=bounds.size[3]/(scale.z or 1)*500,color={0,0,0,0}})
	return true
end

function attackAssignmentsRemoveInvisibleUnitTargetButton(obj,clickFunction)
	if obj==nil then return false end
	local changed=false
	local buttons=obj.getButtons() or {}
	for i=#buttons,1,-1 do
		if buttons[i].click_function==clickFunction then
			obj.removeButton(buttons[i].index)
			changed=true
		end
	end
	return changed
end

local function addDamageTargetButton(obj,clickFunction)
	if attackAssignmentsAddInvisibleUnitTargetButton(obj,clickFunction) then
		damageButtonObjects[obj.guid]=obj
	end
end

-- Decals are mirrored across local X from native click buttons (the
-- DamageTarget decal sits at -buttonX). Only decals on that visual LEFT
-- edge and near the target marker's centre row need horizontal clearance.
-- Blue City's Elemental (+Attack) and AllAttack+ are here; the right-side
-- Poison/Brutal icons and high Fortified icon should not shift the marker.
local function damageTargetButtonX(obj)
    -- Avoid a feedback loop from our own buttons/decals (or transient
    -- colliders during movement): cache the token's original footprint
    -- before drawing the first target. Only actual other decals can
    -- subsequently add clearance.
    local x=damageBaseX[obj.guid]
    if x==nil then
        local bounds=obj.getBoundsNormalized()
        local scale=obj.getScale()
        local size=bounds~=nil and bounds.size or nil
        local radius=(size~=nil and (size.x or size[1]) or 1.5)
            /((scale~=nil and (scale.x or scale[1])) or 1)/2
        x=-(radius+0.35)
        damageBaseX[obj.guid]=math.floor(x*1000+0.5)/1000
        x=damageBaseX[obj.guid]
    end
    for _,decal in ipairs(obj.getDecals() or {}) do
        local p=decal.position
        if (type(p)=="table" or type(p)=="userdata")
            and not tostring(decal.name or ""):find("^DamageTarget") then
            local px,pz=p.x or p[1],p.z or p[3]
            if type(px)=="number" and type(pz)=="number"
                and px>0.8 and math.abs(pz)<0.55 then
                -- Keep the same clearance as the original design, but on
                -- the correct mirrored side of the object.
                x=math.min(x,-px-0.66)
            end
        end
    end
    -- Avoid re-creating decals/buttons for insignificant float drift when
    -- the same token is handled, moved or rotated.
    return math.floor(x*1000+0.5)/1000
end

local function rebuildDamageButtons()
    -- Change only owners whose attack buttons have changed. A Block adjustment
    -- often changes damage values but not the physical buttons/decals.
    local desiredOwners={}
    for owner,list in pairs(next(damageSpec.units)~=nil and damageSpec.byOwner or {}) do
        local obj=getObjectFromGUID(owner)
        if obj~=nil and not obj.isDestroyed() then
            local keys={}
            for _,attack in ipairs(list) do keys[#keys+1]=attack.key end
            local signature=table.concat(keys,"|")
            desiredOwners[owner]=signature
            local x=damageTargetButtonX(obj)
            -- A City bonus can be added or removed after the damage button
            -- already exists. Reposition only when its actual clearance
            -- changes, without redrawing it on every calculator refresh.
            if damageOwnerSignatures[owner]~=signature or damageButtonX[owner]~=x then
                if damageOwnerSignatures[owner]~=nil then removeDamageButtons(obj) end
                damageButtonX[owner]=x
                local decals=obj.getDecals() or {}
                for index in ipairs(list) do
                    local z=(index-(#list+1)/2)*0.65
                    obj.createButton({click_function="attackAssignmentDamageClick"..index,
                        function_owner=Global,label="",position={x,0.25,z},rotation={0,0,0},
                        width=300,height=300,color={0,0,0,0}})
                    decals[#decals+1]={name="DamageTarget"..index,url=DAMAGE_DECAL_URL,
                        position={-x,0.15,z},rotation={90,180,0},scale={0.5,0.5,1}}
                end
                obj.setDecals(decals)
                damageOwnerSignatures[owner]=signature
            end
            damageButtonObjects[owner]=obj
        end
    end
    for owner in pairs(damageOwnerSignatures) do
        if desiredOwners[owner]==nil then
            local obj=getObjectFromGUID(owner)
            if obj~=nil then removeDamageButtons(obj) end
            damageOwnerSignatures[owner]=nil
            damageButtonX[owner]=nil
            damageBaseX[owner]=nil
            damageButtonObjects[owner]=nil
        end
    end
    -- Unit click overlays are separately reconciled, so a changed enemy does
    -- not touch every Unit card in the player's command row.
    local wanted={}
    if damagePending~=nil then
        local own={}
        for _,guid in ipairs(damageTargets[damagePending.key] or {}) do own[guid]=true end
        for guid in pairs(damageSpec.units) do
            if damageSpec.reserved[guid]==nil or damageSpec.reserved[guid]==damagePending.key then
                if own[guid] or damageUsedBy(guid,nil)==nil then wanted[guid]=true end
            end
        end
    end
    for guid in pairs(damageTargetUnits) do
        if wanted[guid]~=true then
            local obj=getObjectFromGUID(guid)
            if obj~=nil then removeDamageButtons(obj) end
            damageTargetUnits[guid]=nil
            damageButtonObjects[guid]=nil
        end
    end
    for guid in pairs(wanted) do
        if damageTargetUnits[guid]~=true then
            local obj=getObjectFromGUID(guid)
            if obj~=nil then
                addDamageTargetButton(obj,"attackAssignmentDamageUnitClicked")
                damageTargetUnits[guid]=true
            end
        end
    end
end
-- spec: attacks={{key,owner,damage,assassination,firstDamageUnit}} in token order, units={guid=true} for Units that can still be assigned
-- damage. Drops targets that no longer apply. An attack keeps its button only while it still has legal Units to pick
-- or an assignment to undo.
function attackAssignmentsDamageSync(spec)
    if resourceCardsPanelOpen~=nil and not resourceCardsPanelOpen() then return end
    local lock=combatCommittedLock~=nil and combatCommittedLock() or nil
    if lock~=nil then
        -- Preserve red damage links but remove enemy and Unit click targets;
        -- their allocation was already resolved by the committed snapshot.
        local firstLock=damageSignature~="#COMMITTED"
        local frozen=lock.damage or {}
        damageTargets={}
        for key,targets in pairs(frozen.targets or {}) do
            damageTargets[key]={}
            for _,guid in ipairs(targets) do
                damageTargets[key][#damageTargets[key]+1]=guid
            end
        end
        damageSpec={attacks=frozen.attacks or {},units=frozen.units or {},
            byOwner={},byKey={},reserved={}}
        for _,attack in ipairs(damageSpec.attacks) do
            damageSpec.byKey[attack.key]=attack
        end
        damagePending=nil
        for guid in pairs(damageButtonObjects) do
            local obj=getObjectFromGUID(guid)
            if obj~=nil then removeDamageButtons(obj) end
        end
        if firstLock then
            damageButtonObjects={}
            damageOwnerSignatures={}
            damageTargetUnits={}
            damageSignature="#COMMITTED"
            refreshRenderedLines(true)
        end
        if assignmentSeatRuntime~=nil then assignmentSeatRuntime.capture() end
        return
    end
	damageSpec={attacks=spec.attacks,units=spec.units or {},byOwner={},byKey={},reserved={}}
	for _,attack in ipairs(spec.attacks) do
		damageSpec.byKey[attack.key]=attack
		local guid=attack.firstDamageUnit
		if guid~=nil and damageSpec.units[guid]==true then
			damageSpec.reserved[guid]=attack.key
		end
	end
    -- No eligible Units, no red links and no targeting overlays: there is
    -- nothing to reconcile. Retain the fresh attack index for snapshots,
    -- but avoid building signatures or forcing a vector redraw on each Block.
    -- The first transition to this state still runs normal cleanup below.
    if damageSignature=="#NO_UNITS" and next(damageSpec.units)==nil
        and next(damageTargets)==nil and damagePending==nil
        and next(damageButtonObjects)==nil and next(damageOwnerSignatures)==nil
        and next(damageTargetUnits)==nil then
        if hasRuntimeWork() then scheduleRefresh() end
        if assignmentSeatRuntime~=nil then assignmentSeatRuntime.capture() end
        return
    end
	for key,guids in pairs(damageTargets) do
		local kept={}
		for _,guid in ipairs(damageSpec.byKey[key]~=nil and guids or {}) do
			if damageSpec.units[guid] and (damageSpec.reserved[guid]==nil
				or damageSpec.reserved[guid]==key) then kept[#kept+1]=guid end
		end
		damageTargets[key]=#kept>0 and kept or nil
	end
	local freeUnit=false
	for guid in pairs(damageSpec.units) do
		-- A Unit required by Shocktroops' effect is not free for other attacks.
		if damageSpec.reserved[guid]==nil and damageUsedBy(guid,nil)==nil then
			freeUnit=true
			break
		end
	end
	for _,attack in ipairs(spec.attacks) do
		if damageTargets[attack.key]~=nil or (freeUnit and not attack.assassination) then
			local list=damageSpec.byOwner[attack.owner] or {}
			damageSpec.byOwner[attack.owner]=list
			if #list<DAMAGE_BUTTON_LIMIT then list[#list+1]=attack end
		end
	end
	if damagePending~=nil then
		local visible=false
		for _,attack in ipairs(damageSpec.byOwner[damageSpec.byKey[damagePending.key] and damageSpec.byKey[damagePending.key].owner or ""] or {}) do
			if attack.key==damagePending.key then visible=true end
		end
		if not visible then damagePending=nil end
	end
	local parts={damagePending~=nil and damagePending.key or "-",tostring(freeUnit)}
	for _,attack in ipairs(spec.attacks) do
		local assigned=damageTargets[attack.key]
		parts[#parts+1]=attack.key.."="..tostring(attack.damage)..":"..(assigned~=nil and table.concat(assigned,",") or "")
			..":"..tostring(attack.firstDamageUnit or "")
	end
	local unitGUIDs={}
	for guid in pairs(damageSpec.units) do unitGUIDs[#unitGUIDs+1]=guid end
	table.sort(unitGUIDs)
	parts[#parts+1]=table.concat(unitGUIDs,",")
	local signature=table.concat(parts,";")
    -- Bonus decals may appear/disappear after the attack buttons are created.
    -- Recheck their lateral clearance while retaining the cheap signature path.
    local clearanceChanged=false
    if signature==damageSignature then
        for owner in pairs(damageSpec.byOwner) do
            local obj=getObjectFromGUID(owner)
            if obj~=nil and not obj.isDestroyed()
                and damageButtonX[owner]~=damageTargetButtonX(obj) then
                clearanceChanged=true
                break
            end
        end
    end
    if signature~=damageSignature or clearanceChanged then
        damageSignature=signature
        rebuildDamageButtons()
        -- Damage amounts do not themselves change line geometry. Verify the
        -- actual lines on the table instead of forcing an identical redraw.
        refreshRenderedLines(false,true)
	end
    if next(damageSpec.units)==nil and next(damageTargets)==nil and damagePending==nil
        and next(damageButtonObjects)==nil and next(damageOwnerSignatures)==nil
        and next(damageTargetUnits)==nil then
        damageSignature="#NO_UNITS"
    end
	if hasRuntimeWork() then scheduleRefresh() end
    if assignmentSeatRuntime~=nil then assignmentSeatRuntime.capture() end
end

-- Plain data only: the lock is JSON-persisted across TTS saves.
function attackAssignmentsDamageSnapshot()
    local result={attacks={},units={},targets={}}
    for _,attack in ipairs(damageSpec.attacks or {}) do
        local copy={}
        for key,value in pairs(attack) do
            if type(value)=="string" or type(value)=="number"
                or type(value)=="boolean" then copy[key]=value end
        end
        result.attacks[#result.attacks+1]=copy
    end
    for guid,value in pairs(damageSpec.units or {}) do
        if value==true then result.units[guid]=true end
    end
    for key,guids in pairs(damageTargets) do
        result.targets[key]={}
        for _,guid in ipairs(guids) do result.targets[key][#result.targets[key]+1]=guid end
    end
    return result
end

-- Uncommitted Unit allocations cannot be reconstructed from the physical table.
-- Persist the player's ordered targets only; enemy damage and eligible Units are
-- recalculated from the live combat area and validated on the first tracker scan.
function attackAssignmentsDamageSave()
    if gStates==nil then return end
    if combatCommittedLock()~=nil then
        gStates.combatDamageDraft=nil -- Committed damage already lives in the phase lock.
        return
    end
    local snapshot=attackAssignmentsDamageSnapshot()
    gStates.combatDamageDraft=next(snapshot.targets)~=nil
        and {turn=gStates.turnNumber,targets=snapshot.targets} or nil
end

function attackAssignmentsDamageRestore()
    damageTargets={}
    damagePending=nil -- Pointer-targeting is transient, not a saved player decision.
    damageSignature=""
    if assignmentSeatRuntime~=nil then assignmentSeatRuntime.capture() end
    local draft=gStates~=nil and gStates.combatDamageDraft or nil
    if type(draft)~="table" or draft.turn~=gStates.turnNumber
        or type(draft.targets)~="table" or combatCommittedLock()~=nil then return end
    for key,guids in pairs(draft.targets) do
        if type(key)=="string" and type(guids)=="table" then
            local targets,seen={},{}
            for _,guid in ipairs(guids) do
                if type(guid)=="string" and seen[guid]~=true
                    and getObjectFromGUID(guid)~=nil then
                    targets[#targets+1]=guid
                    seen[guid]=true
                end
            end
            if #targets>0 then damageTargets[key]=targets end
        end
    end
end

function attackAssignmentsDamageTargetsOf(key)
	return damageTargets[key] or {}
end


-- Provisional Unit damage is a physical overlay, never a real Unit Wound until End Turn.
-- The tag/GM Notes deliberately prevent Resource Tracker scans and scoring from treating
-- these tokens as wounds. Keeping the live token GUIDs also makes recalculation idempotent.
local PREVIEW_WOUND_TAG="CombatPreviewWound"
local PREVIEW_WOUND_HEIGHT=1.16
local PREVIEW_WOUND_ALPHA=150/255
local previewWoundsByUnit={}
local previewSnapCache={}
local previewUnitBags={}
local previewBagWarnings={}
local previewOrphansScanned=false
local previewParalysisClick="attackAssignmentParalysisMarkerNoop"

function attackAssignmentParalysisMarkerNoop() end

local function previewUnitMarker(unit,show)
    if unit==nil then return end
    local found={}
    for _,button in ipairs(unit.getButtons() or {}) do
        if button.click_function==previewParalysisClick then found[#found+1]=button.index end
    end
    if #found>0 then
        for i=#found,1,-1 do unit.removeButton(found[i]) end
    end
    if show~=true then return end
    -- Same free-floating red X convention as defeated enemy tokens.
    local bounds=unit.getBoundsNormalized()
    local scale=unit.getScale()
    local height=bounds~=nil and bounds.size~=nil and (bounds.size.y or bounds.size[2]) or 0
    local scaleY=scale~=nil and (scale.y or scale[2]) or 1
    unit.createButton({click_function=previewParalysisClick,function_owner=Global,label="X",
        position={0,math.max(0.12,height/(2*math.max(0.01,scaleY))+0.08),0},
        rotation={0,0,0},width=0,height=0,font_size=640,
        font_color={1,0.04,0.04}})
end

-- The Unit layout changes snap points when extra Command slots compress the board.
-- Rebuild the cached world coordinates only then, or when the physical mat moves.
function attackAssignmentsPreviewSnapInvalidate(seat)
    if seat~=nil then previewSnapCache[seat]=nil else previewSnapCache={} end
end

local function previewWoundPosition(unit,seat,slot)
    local board=playerBoard~=nil and getObjectFromGUID(playerBoard[seat]) or nil
    local candidates={}
    local pos=unit.getPosition()
    local unitX,unitZ=pos.x or pos[1],pos.z or pos[3]
    if board~=nil then
        local origin=board.getPosition()
        local rotation=board.getRotation~=nil and board.getRotation() or nil
        local scale=board.getScale~=nil and board.getScale() or nil
        local key=table.concat({tostring(origin.x or origin[1]),
            tostring(origin.y or origin[2]),tostring(origin.z or origin[3]),
            tostring(rotation~=nil and (rotation.x or rotation[1]) or 0),
            tostring(rotation~=nil and (rotation.y or rotation[2]) or 0),
            tostring(rotation~=nil and (rotation.z or rotation[3]) or 0),
            tostring(scale~=nil and (scale.x or scale[1]) or 1),
            tostring(scale~=nil and (scale.y or scale[2]) or 1),
            tostring(scale~=nil and (scale.z or scale[3]) or 1)},":")
        local cached=previewSnapCache[seat]
        if cached==nil or cached.board~=board or cached.key~=key then
            local points={}
            for _,point in ipairs(board.getSnapPoints() or {}) do
                local wound=false
                for _,tag in ipairs(point.tags or {}) do
                    if tag=="Wound" then wound=true break end
                end
                if wound then
                    local world=board.positionToWorld(point.position)
                    points[#points+1]={x=world.x or world[1],z=world.z or world[3]}
                end
            end
            cached={board=board,key=key,points=points}
            previewSnapCache[seat]=cached
        end
        for _,point in ipairs(cached.points) do
            local dx=math.abs(point.x-unitX)
            local dz=math.abs(point.z-unitZ)
            if dx<1.6 and dz<2.5 then
                candidates[#candidates+1]={x=point.x,z=point.z,distance=dx+dz*0.1}
            end
        end
    end
    -- The three nearest Wound snaps belong to the Unit even after layout compression.
    if #candidates>=3 then
        table.sort(candidates,function(a,b) return a.distance<b.distance end)
        local three={candidates[1],candidates[2],candidates[3]}
        table.sort(three,function(a,b) return a.x<b.x end)
        local selected=three[slot]
        return {selected.x,PREVIEW_WOUND_HEIGHT,selected.z}
    end
    -- For a custom mat without snaps, derive the Wound row from the Unit.
    -- The local Unit Command/Wound offsets are -0.398/-0.574 on standard mats.
    local zOffset=1.45
    if board~=nil then
        local command=board.positionToWorld({0,0,-0.398})
        local wound=board.positionToWorld({0,0,-0.574})
        zOffset=(wound.z or wound[3])-(command.z or command[3])
    end
    return {unitX+(slot-2)*0.57,PREVIEW_WOUND_HEIGHT,unitZ+zOffset}
end

local function previewWoundBag(seat)
    local guid=previewUnitBags[seat]
    local cached=guid~=nil and getObjectFromGUID(guid) or nil
    if cached~=nil then return cached end
    local board=playerBoard~=nil and getObjectFromGUID(playerBoard[seat]) or nil
    if board==nil then return nil end
    local boardPosition=board.getPosition()
    local centerX=boardPosition.x or boardPosition[1]
    local best,bestDistance=nil,math.huge
    for _,obj in ipairs(getObjects()) do
        if obj.getGMNotes()=="Unit Wounds" then
            local candidatePos=obj.getPosition()
            local distance=math.abs((candidatePos.x or candidatePos[1])-centerX)
            if distance<bestDistance then best,bestDistance=obj,distance end
        end
    end
    if best~=nil and bestDistance<20 then
        previewUnitBags[seat]=best.guid
        return best
    end
    if previewBagWarnings[seat]~=true then
        previewBagWarnings[seat]=true
        print("COMBAT PREVIEW: Missing Unit Wounds infinite bag for player mat "..tostring(seat))
    end
    return nil
end

local function previewDiscardWounds(entry)
    for _,guid in pairs(entry.guids or {}) do
        local obj=getObjectFromGUID(guid)
        if obj~=nil and obj.hasTag(PREVIEW_WOUND_TAG) then obj.destruct() end
    end
    if entry.kind=="destroyed" then previewUnitMarker(getObjectFromGUID(entry.unitGUID),false) end
end

-- Existing previews from a saved table may have no Lua registry. Sweep only marked
-- temporary objects; ordinary, permanent Unit Wounds must never be touched.
local function previewSweepOrphans()
    -- The production API always supplies getObjects; pure Lua targeting tests may not.
    if previewOrphansScanned or getObjects==nil then return end
    previewOrphansScanned=true
    -- A startup/rewind sweep is global, but never remove a tracked live ghost
    -- or marker if another seat has already established its preview.
    local liveTokens={}
    for _,entry in pairs(previewWoundsByUnit) do
        for _,guid in pairs(entry.guids or {}) do liveTokens[guid]=true end
    end
    for _,obj in ipairs(getObjects()) do
        if obj.hasTag(PREVIEW_WOUND_TAG) or obj.getGMNotes()=="Combat Preview Wound" then
            if not liveTokens[obj.guid] then obj.destruct() end
        elseif obj.type=="Card" and unitLayoutIsUnit~=nil and unitLayoutIsUnit(obj)
            and previewWoundsByUnit[obj.guid]==nil then
            -- A saved Paralysis X can outlive the unsaved runtime registry.
            previewUnitMarker(obj,false)
        end
    end
end

function attackAssignmentsUnitPreviewClear(seat)
    -- nil is reserved for whole-table cleanup, not an individual turn.
    for guid,entry in pairs(previewWoundsByUnit) do
        if seat==nil or entry.seat==seat then
            if not entry.committed then previewDiscardWounds(entry) end
            previewWoundsByUnit[guid]=nil
        end
    end
    previewSweepOrphans()
end

local function previewMakePermanent(token)
    if token==nil then return end
    token.setGMNotes("Unit Wound")
    if token.hasTag(PREVIEW_WOUND_TAG) then token.removeTag(PREVIEW_WOUND_TAG) end
    token.setColorTint({r=1,g=1,b=1,a=1})
    -- Preview wounds remain locked while planning; official wounds are movable
    -- for normal play/healing as soon as End Turn makes them permanent.
    token.unlock()
end

local function previewSpawnWound(entry,slot,position)
    if entry.guids[slot]~=nil or entry.pending[slot] then return end
    local bag=previewWoundBag(entry.seat)
    if bag==nil then return end
    entry.pending[slot]=true
    local function finish(token)
        if token==nil then return end
        -- TTS may invoke the callback after a previous recalculation has deleted it.
        token=getObjectFromGUID(token.guid)
        if token==nil then return end
        entry.pending[slot]=nil
        if entry.committed then
            previewMakePermanent(token)
            local unit=getObjectFromGUID(entry.unitGUID)
            token.setPosition(unit~=nil and previewWoundPosition(unit,entry.seat,slot) or position)
            return
        end
        if previewWoundsByUnit[entry.unitGUID]~=entry or
            (resourceCardsPanelOpen~=nil and not resourceCardsPanelOpen()) then
            token.destruct()
            return
        end
        -- This is a ghost, not a gameplay Wound until the End Turn boundary.
        token.setGMNotes("Combat Preview Wound")
        if not token.hasTag(PREVIEW_WOUND_TAG) then token.addTag(PREVIEW_WOUND_TAG) end
        token.setColorTint(entry.kind=="poison"
            and {r=0.32,g=1,b=0.38,a=PREVIEW_WOUND_ALPHA}
            or {r=1,g=1,b=1,a=PREVIEW_WOUND_ALPHA})
        local unit=getObjectFromGUID(entry.unitGUID)
        token.setPosition(unit~=nil and previewWoundPosition(unit,entry.seat,slot) or position)
        token.lock()
        entry.guids[slot]=token.guid
    end
    -- Spawn beside the source bag and classify immediately, before moving into the Unit zone.
    local bagPos=bag.getPosition()
    local token=bag.takeObject({position={bagPos.x or bagPos[1],(bagPos.y or bagPos[2])+2,bagPos.z or bagPos[3]},smooth=false,callback_function=finish})
    -- Mark it immediately as well as in the callback, before zone-entry scans.
    if token~=nil then finish(token) end
end

-- Called after damage is calculated, so full resistance creates no wound.
-- Paralysis is a destroyed Unit: show a red X rather than drawing Wounds.
function attackAssignmentsUnitPreviewSync(seat,results,selfWounds)
    if seat==nil or (resourceCardsPanelOpen~=nil and not resourceCardsPanelOpen())
        or (gStates~=nil and gStates.preEndTurn==true) then return end
    previewSweepOrphans()
    local wanted={}
    local storage=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.WoundLedger")
    local ledger=storage.peek(gStates,seat)
    local committed=ledger and ledger.coopCommit and ledger.coopCommit.unitApplied or {}
    for _,result in pairs(results or {}) do
        for _,entry in ipairs(result.units or {}) do
            if entry.wounded==true and entry.unit~=nil and not committed[entry.unit.guid] then
                local guid=entry.unit.guid
                wanted[guid]={kind=entry.destroyed and "destroyed" or
                    ((entry.wounds or 1)>1 and "poison" or "normal"),seat=seat}
            end
        end
    end
    -- Some Units wound themselves when their selected ability is used.
    -- Enemy damage takes precedence: one Unit never receives duplicate ghosts.
    for guid in pairs(selfWounds or {}) do
        if wanted[guid]==nil and not committed[guid] then wanted[guid]={kind="normal",seat=seat} end
    end
    for guid,entry in pairs(previewWoundsByUnit) do
        local desired=wanted[guid]
        if entry.seat==seat and (desired==nil or desired.kind~=entry.kind) then
            previewDiscardWounds(entry)
            previewWoundsByUnit[guid]=nil
        end
    end
    for guid,desired in pairs(wanted) do
        local unit=getObjectFromGUID(guid)
        if unit~=nil then
            local entry=previewWoundsByUnit[guid]
            -- Another seat may own an existing preview for this GUID during
            -- a relocation. Never overwrite it or move its physical tokens.
            if entry==nil then
                entry={unitGUID=guid,seat=seat,kind=desired.kind,guids={},pending={}}
                previewWoundsByUnit[guid]=entry
                if desired.kind=="destroyed" then previewUnitMarker(unit,true) end
            end
            if entry.seat==seat and desired.kind~="destroyed" then
                local slots=desired.kind=="poison" and {1,3} or {2}
                for _,slot in ipairs(slots) do
                    local position=previewWoundPosition(unit,seat,slot)
                    local tokenGUID=entry.guids[slot]
                    local token=tokenGUID~=nil and getObjectFromGUID(tokenGUID) or nil
                    if token~=nil then
                        local old=token.getPosition()
                        if math.abs(old.x-position[1])>0.025 or math.abs(old.z-position[3])>0.025
                            or math.abs(old.y-PREVIEW_WOUND_HEIGHT)>0.025 then token.setPosition(position) end
                    else
                        entry.guids[slot]=nil
                        previewSpawnWound(entry,slot,position)
                    end
                end
            end
        end
    end
end

-- Physical destruction is separate from planning. Only the explicit Apply
-- action (or End Turn fallback) may remove a Paralyzed Unit. Return a failure
-- instead of trashing an unexpected Unit or leaving its accessories behind.
function attackAssignmentsUnitPreviewApplyDestroyed(seat,guid)
    if seat==nil or guid==nil then return false,"Missing Unit or seat" end
    local preview=previewWoundsByUnit[guid]
    if preview~=nil and (preview.seat~=seat or preview.kind~="destroyed") then
        return false,"Unit preview no longer indicates Paralysis"
    end
    local unit=getObjectFromGUID(guid)
    if unit==nil then
        if preview~=nil then previewWoundsByUnit[guid]=nil end
        return true -- Already removed physically (manual correction / reload).
    end
    local layout=unitLayoutSnapshot~=nil and unitLayoutSnapshot(seat) or nil
    local slot=layout~=nil and layout.unitSlotByGuid~=nil and layout.unitSlotByGuid[guid] or nil
    if slot==nil then return false,"Paralyzed Unit is no longer in its Unit slot" end
    local trash=getObjectFromGUID(trashCan)
    if trash==nil then return false,"Unit Trash is missing" end
    if unitReplacementDetachAccessories==nil then
        return false,"Unit accessory cleanup is unavailable"
    end
    -- Reuse the replacement/disband cleanup: return attached Wounds, discard
    -- Banners, and stage miscellaneous tokens while preserving Command state.
    local movedGUIDs=unitReplacementDetachAccessories(layout,unit,seat)
    if resourceUnitsRetireUnit~=nil then resourceUnitsRetireUnit(guid) end
    previewUnitMarker(unit,false)
    protectedObjectAllowScriptRemoval(unit.guid,trashCan,"Paralysis destroyed Unit")
    trash.putObject(unit)
    if preview~=nil then preview.committed=true previewWoundsByUnit[guid]=nil end
    if scheduleUnitLayoutRefresh~=nil then scheduleUnitLayoutRefresh(seat) end
    return true,movedGUIDs
end

-- Verify an off-turn Unit from its actual slot, not the active preview
-- registry. Never allow an existing ghost to become a second wound.
local function coopUnitPhysical(seat,decision,proof)
    local guid=decision.guid
    local expected=proof and proof.units and proof.units[guid]
    if not expected or not expected.unwounded or expected.attached then return nil,"Invalid Unit proof" end
    if previewWoundsByUnit[guid]~=nil then return nil,"Unit already has a damage preview" end
    local layout=unitLayoutSnapshot(seat)
    if not layout or not layout.unitSlotByGuid or not layout.unitSlotByGuid[guid] then return nil,"Unit slot changed" end
    local state=unitLayoutResourceState(seat)
    for _,entry in ipairs(state and state.units or {}) do
        if entry.guid==guid then
            local unit=entry.unit
            local banners=(state.bannersByUnit or {})[guid]
            if not unit or entry.ready~=expected.ready or not entry.unwounded
                or (entry.woundCount or 0)~=expected.woundCount or (banners and next(banners))
                or (unit.held_by_color and unit.held_by_color~="")
                or (unit.isSmoothMoving and unit.isSmoothMoving()) then return nil,"Unit state changed" end
            return unit
        end
    end
    return nil,"Unit not owned by participant"
end

function attackAssignmentsCoopUnitPreflight(seat,decisions,proof)
    local seen={}
    for _,decision in ipairs(decisions or {}) do
        if seen[decision.guid] or type(decision.wounds)~="number" or decision.wounds%1~=0
            or decision.wounds<0 or decision.wounds>2 or (decision.destroyed and decision.wounds==0) then
            return false,"Invalid Unit consequence"
        end
        seen[decision.guid]=true
        local unit,reason=coopUnitPhysical(seat,decision,proof)
        if not unit then return false,reason end
        if decision.destroyed then
            if not getObjectFromGUID(trashCan) or not unitReplacementDetachAccessories then return false,"Unit cleanup unavailable" end
        elseif decision.wounds>0 and not previewWoundBag(seat) then return false,"Unit Wound bag missing" end
    end
    return true
end

-- The transaction records successful GUIDs immediately. An exception during
-- physical mutation is deliberately not retryable without rewind/reconcile.
function attackAssignmentsCoopUnitApply(seat,decision,proof,onTouched)
    local unit,reason=coopUnitPhysical(seat,decision,proof)
    if not unit then return false,reason end
    if decision.destroyed then
        local ok,moved=attackAssignmentsUnitPreviewApplyDestroyed(seat,decision.guid)
        if not ok then return false,moved end
        for _,guid in ipairs(type(moved)=="table" and moved or {}) do onTouched(guid) end
        local zone=getObjectFromGUID(playerUnitAreas and playerUnitAreas[seat])
        for _,obj in ipairs(zone and zone.getObjects() or {}) do
            if obj.guid then onTouched(obj.guid) end
        end
        return true
    end
    if decision.wounds==0 then return true end
    local bag=previewWoundBag(seat)
    if not bag then return false,"Unit Wound bag missing" end
    local slots=decision.wounds==2 and {1,3} or {2}
    for _,slot in ipairs(slots) do
        local pos=previewWoundPosition(unit,seat,slot)
        local token=safeTakeObject("Combat.CoopUnitWounds",bag,{position=pos,smooth=false})
        if not token or not token.guid then return false,"Unit Wound draw failed" end
        onTouched(token.guid)
        previewMakePermanent(token)
        token.setPosition(pos)
    end
    return true
end

-- Normal Unit Wound ghosts still become official at End Turn. A Paralyzed
-- Unit is also destroyed here if the player skipped the explicit Apply action.
function attackAssignmentsUnitPreviewCommit(seat)
    if seat==nil then return end
    for guid,entry in pairs(previewWoundsByUnit) do
        if entry.seat==seat then
            if entry.kind=="destroyed" then
                local ok,reason=attackAssignmentsUnitPreviewApplyDestroyed(seat,guid)
                if not ok then
                    print("COMBAT PARALYSIS: "..tostring(reason).." ("..tostring(guid)..")")
                end
            else
                entry.committed=true
                for _,tokenGUID in pairs(entry.guids) do
                    local token=getObjectFromGUID(tokenGUID)
                    if token~=nil then previewMakePermanent(token) end
                end
                previewWoundsByUnit[guid]=nil
            end
        end
    end
end

function attackAssignmentsDamageClear()
    local seat=assignmentSeatRuntime~=nil and assignmentSeatRuntime.seat or nil
	attackAssignmentsUnitPreviewClear(seat)
    attackAssignmentsPreviewSnapInvalidate(seat)
    if resourceCardsCombatClearOneUnit~=nil then resourceCardsCombatClearOneUnit(seat) end
	damageTargets={}
	damagePending=nil
	damageSpec={attacks={},units={},byOwner={},byKey={},reserved={}}
	damageSignature=""
	for guid in pairs(damageButtonObjects) do
		local obj=getObjectFromGUID(guid)
		if obj~=nil then removeDamageButtons(obj) end
	end
	damageButtonObjects={}
    damageOwnerSignatures={}
    damageTargetUnits={}
	damageButtonX={}
	damageBaseX={}
    if assignmentSeatRuntime~=nil then assignmentSeatRuntime.capture() end
	refreshRenderedLines()
end

local function damageChanged()
	damageSignature=""
    if assignmentSeatRuntime~=nil then assignmentSeatRuntime.capture() end
	if resourceCardsRefreshCombatEnemies~=nil then resourceCardsRefreshCombatEnemies() end
end

local function damageAttackClicked(obj,playerColor,index,altClick)
    if (combatCommittedLock~=nil and combatCommittedLock()~=nil)
        or not resourceCardsPlayerCanEdit(playerColor) then return end
	local list=obj~=nil and damageSpec.byOwner[obj.guid] or nil
	local attack=list~=nil and list[index] or nil
	if attack==nil then return end
	-- Another player must not steal an in-progress Unit assignment.
	if damagePending~=nil and damagePending.color~=playerColor then return end
	if altClick then
		-- Right click returns the whole attack to the Hero.
		damageTargets[attack.key]=nil
		damagePending=nil
	elseif damagePending~=nil and damagePending.key==attack.key then
		-- Clicking the same damage target button twice returns all of this
		-- attack's manually assigned Unit wounds to the Hero.
		damageTargets[attack.key]=nil
		damagePending=nil
	else
		damagePending={key=attack.key,color=playerColor}
	end
	damageChanged()
end

for index=1,DAMAGE_BUTTON_LIMIT do
	_G["attackAssignmentDamageClick"..index]=function(obj,playerColor,altClick)
		return safeCallback("attackAssignmentDamageClick"..index,function() damageAttackClicked(obj,playerColor,index,altClick==true) end)
	end
end

-- Clicking a free Unit adds it to the attack in order; clicking one already on the attack returns its share to the Hero.
function attackAssignmentDamageUnitClicked(unit,playerColor)
	return safeCallback("attackAssignmentDamageUnitClicked",function()
        if (combatCommittedLock~=nil and combatCommittedLock()~=nil)
        or not resourceCardsPlayerCanEdit(playerColor) then return end
		if damagePending==nil or unit==nil or damagePending.color~=playerColor then return end
		local key=damagePending.key
		local list=damageTargets[key] or {}
		for position,guid in ipairs(list) do
			if guid==unit.guid then
				table.remove(list,position)
				damageTargets[key]=#list>0 and list or nil
				damagePending=nil
				damageChanged()
				return
			end
		end
		if not damageSpec.units[unit.guid] then
			broadcastToColor("That Unit is Wounded and cannot be assigned damage.",playerColor,{1,0.6,0.2})
		elseif damageSpec.reserved[unit.guid]~=nil and damageSpec.reserved[unit.guid]~=key then
			broadcastToColor("This Unit must receive its protected enemy's damage first.",playerColor,{1,0.6,0.2})
		elseif damageUsedBy(unit.guid,key)~=nil then
			broadcastToColor("That Unit already takes damage from another attack this combat.",playerColor,{1,0.6,0.2})
		else
            -- Maze/Labyrinth may use only one Unit for the entire site
            -- action. A damage-target click is an explicit companion choice.
            if resourceCardsCombatSelectOneUnit~=nil then
                resourceCardsCombatSelectOneUnit(unit.guid)
            end
			list[#list+1]=unit.guid
			damageTargets[key]=list
			damagePending=nil
			damageChanged()
		end
	end)
end

local function persistAssignments()
    if assignmentSeatRuntime~=nil then assignmentSeatRuntime.capture() end
	if gStates==nil then return end
	local saved={}
	for id,entry in pairs(assignmentRegistry) do
		saved[#saved+1]={id=id,sourceGUID=entry.sourceGUID,targetGUID=entry.targetGUID,
			resource=entry.resource,playerColor=entry.playerColor,kind=entry.kind}
	end
	table.sort(saved,function(a,b) return a.id<b.id end)
	gStates.attackAssignments=saved
end

-- Auto-assignment changes remain visible to the allocation registry immediately,
-- but persistence and vector rendering are coalesced until the pass completes.
local sourceTargetBatch
local function publishSourceTargetChange(schedule)
    if sourceTargetBatch~=nil then
        sourceTargetBatch.changed=true
        sourceTargetBatch.schedule=sourceTargetBatch.schedule or schedule
    else
        persistAssignments()
        refreshRenderedLines()
        if schedule then scheduleRefresh() end
    end
end

function attackAssignmentsWithTargetBatch(callback,...)
    if sourceTargetBatch~=nil then return callback(...) end
    local batch={}
    sourceTargetBatch=batch
    local ok,result=pcall(callback,...)
    sourceTargetBatch=nil
    -- Flush even on a failed pass so the registry and persisted arrows agree.
    if batch.changed then publishSourceTargetChange(batch.schedule) end
    if not ok then error(result,0) end
    return result
end

-- A source can own several arrows (one primary plus point allocations). Keep
-- the calculator's primary while it still has an arrow. If that arrow is
-- removed, promote the oldest remaining assignment, never a random pairs()
-- entry. This changes only calculator locks, not the surviving arrow registry.
local function reconcileRemainingSourceTarget(sourceGUID)
    if sourceGUID==nil or resourceCardsCombatForgetSource==nil then return end
    local primary=resourceCardsCombatPrimaryTarget~=nil
        and resourceCardsCombatPrimaryTarget(sourceGUID) or nil
    local primarySurvives=false
    local firstId,firstGUID=nil,nil
    for id,entry in pairs(assignmentRegistry) do
        if entry.sourceGUID==sourceGUID then
            if entry.targetGUID==primary then primarySurvives=true end
            local rank=tonumber(id) or math.huge
            local firstRank=tonumber(firstId) or math.huge
            if firstId==nil or rank<firstRank
                or (rank==firstRank and tostring(id)<tostring(firstId)) then
                firstId,firstGUID=id,entry.targetGUID
            end
        end
    end
    if primary~=nil and primarySurvives then return end
    resourceCardsCombatForgetSource(sourceGUID,firstGUID)
end

-- Agility's two conversion modes share Move, but only one uncommitted
-- mode may target a given enemy. Keep other enemies and historical Ranged
-- assignments intact. Reconcile the opposite calculator lock before refresh.
local function replaceAgilityTarget(sourceGUID,targetGUID)
    local opposite=sourceGUID=="878d92#convertAttack" and "878d92#convertRanged"
        or sourceGUID=="878d92#convertRanged" and "878d92#convertAttack" or nil
    if opposite==nil or (combatCommittedSource~=nil and combatCommittedSource(opposite)) then
        return false
    end
    local removed=false
    for id,entry in pairs(assignmentRegistry) do
        if entry.sourceGUID==opposite and entry.targetGUID==targetGUID then
            assignmentRegistry[id]=nil
            removed=true
        end
    end
    if removed then reconcileRemainingSourceTarget(opposite) end
    return removed
end

local function removeAssignment(id)
	if assignmentRegistry[id]==nil then return false end
	local sourceGUID=assignmentRegistry[id].sourceGUID
	assignmentRegistry[id]=nil
    reconcileRemainingSourceTarget(sourceGUID)
	persistAssignments()
	refreshRenderedLines()
	if resourceCardsSourceChanged~=nil then resourceCardsSourceChanged() end
	return true
end

function attackAssignmentsBegin(source,resource,playerColor,additional,sourceKey,part)
    if not resourceCardsPlayerCanEdit(playerColor) then return false end
    if resourceCardsPanelOpen~=nil and not resourceCardsPanelOpen() then return false end
    -- Illusionists affect exactly one enemy. A right click retargets rather
    -- than adding a second effect, even if that enemy is also unfortified.
    if resourceCardsUnitTargetRequiresUnfortified~=nil
        and resourceCardsUnitTargetRequiresUnfortified(sourceKey or (source~=nil and source.guid))
        then additional=false end
	if source==nil or source.guid==nil or source.isDestroyed()
		or type(resource)~="string" or resource=="" or type(playerColor)~="string"
		or Player[playerColor]==nil then return false end
	sourceKey=sourceKey or source.guid
    if combatCommittedSource~=nil and combatCommittedSource(sourceKey) then return false end
    if additional==true then
        local maximum=resourceCardsCombatAdditionalTargetLimit~=nil
            and resourceCardsCombatAdditionalTargetLimit(sourceKey) or 1
        if maximum<=1 then
            broadcastToColor("This resource can target only one enemy. Left-click to retarget.",
                playerColor,{1,0.6,0.2})
            return false
        end
    end
	local pending=targetingByPlayer[playerColor]
	if pending~=nil and pending.sourceGUID==sourceKey and pending.resource==resource then
		targetingByPlayer[playerColor]=nil
	else
		local kind=resourceCardsCombatEffectArrowKind~=nil
            and resourceCardsCombatEffectArrowKind(sourceKey) or nil
		targetingByPlayer[playerColor]={source=source,sourceGUID=sourceKey,resource=resource,
			additional=additional==true,kind=kind or attackAssignmentsKindFor(resource)}
	end
	syncTargetButtons()
	refreshRenderedLines()
	scheduleRefresh()
	return true
end

function attackAssignmentSourceClicked(player,value,id)
	return safeCallback("attackAssignmentSourceClicked",function()
        if not resourceCardsPlayerCanEdit(player~=nil and player.color or nil) then return end
        if resourceCardsPanelOpen~=nil and not resourceCardsPanelOpen() then return end
		if type(id)~="string" then return end
		local guid,rowIndex,category=id:match("^AttackAssignmentSource_([0-9a-f]+)_(%d+)_(.+)$")
		if guid==nil then return end
		-- "category@part" targets one resource of a card that splits its targets.
		local baseCategory,part=category:match("^(.-)@(.+)$")
		if baseCategory~=nil then category=baseCategory end
		rowIndex=tonumber(rowIndex)
        -- Replicated numeric resources have ONE composite target. Only
        -- effect-only target buttons have independent per-use source keys.
        local repeatIndex,repeatCategory=category:match("^rep(%d+):(.+)$")
        if repeatIndex~=nil then
            local seat=turnOrder~=nil and gStates~=nil
                and turnOrder[gStates.turnNumber] or nil
            local scan=seat~=nil and resourceCardScanBySeat[seat.seatPos] or nil
            local record=scan~=nil and scan.cards~=nil and scan.cards[guid] or nil
            repeatIndex=tonumber(repeatIndex)
            if record==nil or record.repeatLink==nil
                or repeatIndex<1 or repeatIndex>record.repeatLink.count then return end
            category=repeatCategory
            if part=="rep"..repeatIndex and category~="effect" then return end
        end
		local resource=rowIndex>0 and ("set"..rowIndex..":"..category) or category
        -- Each copied Diplomacy counter owns its own converted point pool.
        if category=="move" and part=="block"
            and (resourceCardsSplitMoveActive==nil or not resourceCardsSplitMoveActive(guid)) then return end
        local sourcePart=part
		local sourceKey=sourcePart~=nil and (guid.."#"..sourcePart) or guid
        -- A stale TTS button must not erase a committed arrow before
        -- attackAssignmentsBegin gets its own phase-lock check.
        if combatCommittedSource(sourceKey) then return end
		if part~=nil then resource=resource.."@"..part end
		local color=player~=nil and player.color or nil
		local source=guid~=nil and getObjectFromGUID(guid) or nil
		if source==nil then return end
		local pending=type(color)=="string" and targetingByPlayer[color] or nil
		-- Left click moves the whole source to a single new target; right click keeps the
		-- existing arrow so one source can feed a second enemy.
		local additional=tostring(value)=="-2"
        -- Each Forked Lightning bolt has exactly one enemy target.
        if sourceKey:match("^d01b70#fork%d+$") then additional=false end
		local replacingTarget=not additional and pending==nil
		if replacingTarget then
			local removed=false
			for entryId,entry in pairs(assignmentRegistry) do
				if entry.sourceGUID==sourceKey then
					assignmentRegistry[entryId]=nil
					removed=true
				end
			end
			if removed then persistAssignments() end
			-- Removing an arrow must remove the calculator's independent target
			-- lock too. Otherwise cancelling the pending retarget leaves Move
			-- silently blocking a Cumbersome enemy with no visible arrow.
			if resourceCardsCombatForgetSource~=nil then
				resourceCardsCombatForgetSource(sourceKey)
			end
		end
		attackAssignmentsBegin(source,resource,color,additional,sourceKey,part)
		if replacingTarget and resourceCardsSourceChanged~=nil then
			resourceCardsSourceChanged()
		end
	end)
end

-- The Ambush button is reusable: targeting an Action changes only its
-- combat bonus; targeting a Cumbersome enemy changes only its Move allocation.
function attackAssignmentAmbushSourceClicked(player,value,id)
    return safeCallback("attackAssignmentAmbushSourceClicked",function()
        local color=player~=nil and player.color or nil
        local guid=type(id)=="string"
            and id:match("^AttackAssignmentSource_([0-9a-f]+)_0_ambush$") or nil
        local source=guid~=nil and getObjectFromGUID(guid) or nil
        if source==nil or resourceCardsAmbushSourceActive==nil
            or not resourceCardsAmbushSourceActive(guid) then return end
        attackAssignmentsBegin(source,"ambush",color,false,guid)
    end)
end

function attackAssignmentTargetClicked(target,playerColor)
	return safeCallback("attackAssignmentTargetClicked",function()
        if not resourceCardsPlayerCanEdit(playerColor) then return end
        if resourceCardsPanelOpen~=nil and not resourceCardsPanelOpen() then return end
		local skillGUID=type(playerColor)=="string" and blockLinkPending[playerColor] or nil
        if skillGUID~=nil then
            local eligible=resourceCardsBlockLinkTargets~=nil and resourceCardsBlockLinkTargets() or {}
            if target==nil or eligible[target.guid]==nil then return end
            gStates.blockSourceLinks=gStates.blockSourceLinks or {}
            gStates.blockSourceLinks[skillGUID]=target.guid
            blockLinkPending[playerColor]=nil
            syncTargetButtons()
            refreshRenderedLines()
            resourceCardsSourceChanged()
            return
        end
		local pending=type(playerColor)=="string" and targetingByPlayer[playerColor] or nil
        if pending~=nil and pending.resource=="ambush" and target~=nil then
            local cards=resourceCardsAmbushLinkTargets~=nil
                and resourceCardsAmbushLinkTargets(pending.sourceGUID) or {}
            if cards[target.guid]~=nil then
                gStates.ambushCombatLinks=gStates.ambushCombatLinks or {}
                -- Reassigning the buff never drops the separate Move arrow.
                gStates.ambushCombatLinks[pending.sourceGUID]=target.guid
                targetingByPlayer[playerColor]=nil
                syncTargetButtons()
                refreshRenderedLines()
                if resourceCardsSourceChanged~=nil then resourceCardsSourceChanged() end
                return
            end
            if resourceCardsAmbushCombatMoveActive==nil
                or not resourceCardsAmbushCombatMoveActive(pending.sourceGUID)
                or resourceCardsCombatTargetAcceptsMove==nil
                or not resourceCardsCombatTargetAcceptsMove(target.guid) then return end
            -- The normal enemy assignment path owns Move points/purple arrows.
            -- It must not touch the stored purple card-buff assignment.
            pending.resource="move"
            pending.kind="other"
        end
        local eligible=resourceCardsCombatTargetObjects~=nil and resourceCardsCombatTargetObjects() or {}
        if pending==nil or target==nil or target.guid==nil or eligible[target.guid]==nil then return end
        -- Summoned tokens redirect to their face-up owner in the same combat.
        local summoned=gStates~=nil and gStates.attackedMonsters~=nil
            and gStates.attackedMonsters[target.guid] or nil
        if summoned~=nil and summoned[3]=="summoned" and summoned[4]~=nil
            and pending.sourceGUID~="4ac9f6" and pending.sourceGUID~="19daf9" then
            target=eligible[summoned[4]]
            if target==nil then return end
        end
        -- Damage may have been committed while a targeting line was pending.
        if combatCommittedSource~=nil and combatCommittedSource(pending.sourceGUID) then return end
        local currentSource=getObjectFromGUID(assignmentBaseGUID(pending.sourceGUID))
        if target.isDestroyed() or currentSource==nil or currentSource.isDestroyed() then return end
        if resourceCardsCombatTargetAcceptsSource~=nil
            and not resourceCardsCombatTargetAcceptsSource(pending.sourceGUID,target.guid) then
            local message=resourceCardsCombatTargetRejectMessage~=nil
                and resourceCardsCombatTargetRejectMessage(pending.sourceGUID,target.guid)
                or "Only Block/Move or attack reductions can target a reminder."
            safeBroadcastToColor(message,playerColor,{1,0.6,0.2})
            return
        end
        -- Split Move uses move@block, and repeated Unit Move uses move@useN.
        -- The resource family, not its source suffix, determines eligibility.
        local pendingResource=tostring(pending.resource):match("^[^@]+") or ""
        if pendingResource:match("move$") and pending.sourceGUID:match("#block$")
            and (resourceCardsSplitMoveActive==nil
                or not resourceCardsSplitMoveActive(assignmentBaseGUID(pending.sourceGUID))) then return end
		if pendingResource:find("move$")~=nil and resourceCardsCombatTargetAcceptsMove~=nil
			and not resourceCardsCombatTargetAcceptsMove(target.guid) then
			broadcastToColor("Move can only be assigned to a Cumbersome enemy.",playerColor,{1,0.6,0.2})
			return
		end
        -- Extra arrows are legal only for independently divisible points or
        -- explicitly multi-target enemy effects. The limit is resolved from
        -- the *current* card/skill option, not just the printed card name.
        local extraMode=nil
        if pending.additional then
            local maximum,mode=1,nil
            if resourceCardsCombatAdditionalTargetLimit~=nil then
                maximum,mode=resourceCardsCombatAdditionalTargetLimit(pending.sourceGUID)
            end
            extraMode=mode
            if mode=="auto" then
                local removed=false
                for id,existing in pairs(assignmentRegistry) do
                    if existing.sourceGUID==pending.sourceGUID and existing.targetGUID==target.guid then
                        assignmentRegistry[id]=nil
                        removed=true
                    end
                end
                if removed then
                    targetingByPlayer[playerColor]=nil
                    reconcileRemainingSourceTarget(pending.sourceGUID)
                    persistAssignments()
                    syncTargetButtons()
                    refreshRenderedLines()
                    if resourceCardsSourceChanged~=nil then resourceCardsSourceChanged() end
                    return
                end
            end
            if maximum<=1 then
                targetingByPlayer[playerColor]=nil
                syncTargetButtons()
                broadcastToColor("This resource can target only one enemy. Left-click to retarget.",
                    playerColor,{1,0.6,0.2})
                return
            end
            -- The first arrow is the primary allocation. Effect-only sources
            -- may have a saved arrow without a numeric calculator target.
            local primary=resourceCardsCombatPrimaryTarget~=nil
                and resourceCardsCombatPrimaryTarget(pending.sourceGUID) or nil
            if primary==nil then
                for guid in pairs(attackAssignmentsTargetGUIDs(pending.sourceGUID)) do
                    primary=guid
                    break
                end
            end
            if primary==nil then
                -- Right-click before any assignment is a first target, not
                -- a duplicate allocation or a split into two invisible pools.
                pending.additional=false
            elseif (mode=="influence" or mode=="movePoints" or mode=="points")
                and target.guid==primary then
                targetingByPlayer[playerColor]=nil
                syncTargetButtons()
                broadcastToColor("The primary enemy already receives the remaining resource points.",
                    playerColor,{1,0.6,0.2})
                return
            end
            if pending.additional and mode~="move" then
                local distinct,total={},0
                for _,existing in pairs(assignmentRegistry) do
                    if existing.sourceGUID==pending.sourceGUID then
                        distinct[existing.targetGUID]=true
                        total=total+1
                    end
                end
                if mode=="targets" then
                    total=0
                    for _ in pairs(distinct) do total=total+1 end
                end
                if total>=maximum and (mode~="targets" or not distinct[target.guid]) then
                    broadcastToColor(mode=="targets"
                        and ("This effect can target at most "..tostring(maximum).." enemies.")
                        or "All resource points are already assigned.",
                        playerColor,{1,0.6,0.2})
                    return
                end
            end
        end
        -- Only after validation and right-click toggle handling: switch the
        -- opposing Agility permission on this enemy, not the whole card.
        local replaced=false
        if pending.sourceGUID=="878d92#convertAttack" or pending.sourceGUID=="878d92#convertRanged" then
            replaced=replaceAgilityTarget(pending.sourceGUID,target.guid)
        end
		local duplicate=false
		if not pending.additional then
			for entryId,entry in pairs(assignmentRegistry) do
				if entry.sourceGUID==pending.sourceGUID then assignmentRegistry[entryId]=nil end
			end
		end
		for _,entry in pairs(assignmentRegistry) do
			if entry.sourceGUID==pending.sourceGUID and entry.targetGUID==target.guid
				and entry.resource==pending.resource then duplicate=true break end
		end
        -- Divisible Influence, Move and converted combat points use repeated
        -- secondary arrows, each transferring one point from the primary.
        if pending.additional and (extraMode=="influence" or extraMode=="movePoints" or extraMode=="points") then
            duplicate=false
        end
		if not duplicate then
			assignmentCounter=assignmentCounter+1
			local id=tostring(assignmentCounter)
			assignmentRegistry[id]={id=id,source=currentSource,target=target,
				sourceGUID=pending.sourceGUID,targetGUID=target.guid,
				resource=pending.resource,playerColor=playerColor,kind=pending.kind}
		end
        if not duplicate or replaced then persistAssignments() end
		targetingByPlayer[playerColor]=nil
		syncTargetButtons()
		refreshRenderedLines()
		if not pending.additional and resourceCardsCombatAssignSource~=nil then
			resourceCardsCombatAssignSource(pending.sourceGUID,target.guid)
		elseif pending.additional and resourceCardsSourceChanged~=nil then
			resourceCardsSourceChanged()
		end
	end)
end

-- Explicitly link Spirit Guides to a Block-generating object, with no overlap requirement.
-- The target buttons are shared with enemy targeting, but this link never
-- enters the combat enemy-assignment registry.
function resourceCardsBlockSourceLinkClicked(player,value,id)
    return safeCallback("resourceCardsBlockSourceLinkClicked",function()
        local color=player~=nil and player.color or nil
        if type(color)~="string" or not resourceCardsPlayerCanEdit(color) or not resourceCardsPanelOpen() then return end
        local guid=type(id)=="string" and id:match("^AttackAssignmentSource_([0-9a-f]+)_0_blockSource$") or nil
        if guid==nil or resourceCardsBlockLinkSkillActive==nil
            or not resourceCardsBlockLinkSkillActive(guid) then return end
        if blockLinkPending[color]==guid then
            blockLinkPending[color]=nil
        else
            blockLinkPending[color]=guid
            if gStates~=nil and gStates.blockSourceLinks~=nil then
                gStates.blockSourceLinks[guid]=nil
            end
        end
        syncTargetButtons()
        refreshRenderedLines()
        scheduleRefresh()
        resourceCardsSourceChanged()
    end)
end

function attackAssignmentsForgetBlockLink(skillGUID)
    if gStates~=nil and gStates.blockSourceLinks~=nil
        and gStates.blockSourceLinks[skillGUID]~=nil then
        gStates.blockSourceLinks[skillGUID]=nil
        refreshRenderedLines()
    end
    for color,pendingGUID in pairs(blockLinkPending) do
        if pendingGUID==skillGUID then blockLinkPending[color]=nil end
    end
    syncTargetButtons()
end

-- Called by the Attack Assignment panel so both interfaces show the same single target.
function attackAssignmentsSetSourceTarget(sourceGUID,targetGUID,kind,manual)
    if combatCommittedSource~=nil and combatCommittedSource(sourceGUID) then return end
    if resourceCardsPanelOpen~=nil and not resourceCardsPanelOpen() then return end
	local source,target=getObjectFromGUID(assignmentBaseGUID(sourceGUID)),getObjectFromGUID(targetGUID)
	if source==nil or target==nil then return end
    if monsterPugs[targetGUID]==nil
        and (resourceCardsCombatTargetObjects==nil
            or resourceCardsCombatTargetObjects()[targetGUID]==nil) then return end
    if resourceCardsCombatTargetAcceptsSource~=nil
        and not resourceCardsCombatTargetAcceptsSource(sourceGUID,targetGUID) then return end
    -- Recovery/automatic arrows are not a fresh player decision.
    if manual and (sourceGUID=="878d92#convertAttack" or sourceGUID=="878d92#convertRanged") then
        replaceAgilityTarget(sourceGUID,targetGUID)
    end
	for entryId,entry in pairs(assignmentRegistry) do
		if entry.sourceGUID==sourceGUID then assignmentRegistry[entryId]=nil end
	end
	assignmentCounter=assignmentCounter+1
	local id=tostring(assignmentCounter)
	assignmentRegistry[id]={id=id,source=source,target=target,sourceGUID=sourceGUID,
		targetGUID=targetGUID,resource="panel",playerColor=nil,kind=kind}
    publishSourceTargetChange(true)
end

-- Auto-targeted sources get the same arrow a manual assignment would draw.
function attackAssignmentsEnsureTarget(sourceGUID,targetGUID,kind)
    if combatCommittedSource(sourceGUID) then return end
    local found,changes=false,nil
    for _,entry in pairs(assignmentRegistry) do
        if entry.sourceGUID==sourceGUID then
            if entry.targetGUID==targetGUID then found=true end
            if kind~=nil and entry.kind~=kind then
                changes=changes or {}
                changes[#changes+1]=entry
            end
        end
    end
    if not found then
        attackAssignmentsSetSourceTarget(sourceGUID,targetGUID,kind)
    elseif changes~=nil and not attackAssignmentsIsTargeting(sourceGUID) then
        -- Preserve all split Move/Influence arrows; recolour in one registry pass.
        for _,entry in ipairs(changes) do entry.kind=kind end
        publishSourceTargetChange(false)
    end
end

-- Recolour a live effect's existing arrows without changing their identity,
-- primary lock, additional targets, counts, or committed combat history.
function attackAssignmentsReconcileEffectTarget(sourceGUID,targetGUID,kind)
    if combatCommittedSource(sourceGUID) or attackAssignmentsIsTargeting(sourceGUID) then return end
    local found,changed=false,false
    for _,entry in pairs(assignmentRegistry) do
        if entry.sourceGUID==sourceGUID then
            found=true
            if entry.kind~=kind then entry.kind=kind changed=true end
        end
    end
    if not found then
        attackAssignmentsEnsureTarget(sourceGUID,targetGUID,kind)
    elseif changed then
        publishSourceTargetChange(false)
    end
end

-- Removes arrows of sources that still exist on the table but no longer offer that target
-- (for example when a card's choice stops splitting its resources).
function attackAssignmentsPruneInactive(activeKeys,activeObjects,keepsLock)
    local lock=combatCommittedLock~=nil and combatCommittedLock() or nil
    if lock~=nil then
        for key in pairs(lock.sourceKeys or {}) do activeKeys[key]=true end
    end
	local remove={}
	for id,entry in pairs(assignmentRegistry) do
		if activeKeys[entry.sourceGUID]~=true and (activeObjects[assignmentBaseGUID(entry.sourceGUID)]==true
			or (keepsLock~=nil and not keepsLock(entry.sourceGUID))) then
			remove[#remove+1]=id
		end
	end
    -- Clear legacy phantom arrows created when right-clicking an ordinary
    -- Attack/Block source. Keep its first arrow; split sources already have
    -- separate keys and legal multi-target effects have an explicit limit.
    local bySource={}
    for id,entry in pairs(assignmentRegistry) do
        if activeKeys[entry.sourceGUID]==true
            and not combatCommittedSource(entry.sourceGUID) then
            local entries=bySource[entry.sourceGUID] or {}
            entries[#entries+1]=id
            bySource[entry.sourceGUID]=entries
        end
    end
    for key,ids in pairs(bySource) do
        if #ids>1 and resourceCardsCombatAdditionalTargetLimit~=nil
            and resourceCardsCombatAdditionalTargetLimit(key)<=1 then
            table.sort(ids,function(a,b)
                return (tonumber(a) or 0)<(tonumber(b) or 0)
            end)
            for i=2,#ids do remove[#remove+1]=ids[i] end
        end
    end
    local affected={}
	for _,id in ipairs(remove) do
        if assignmentRegistry[id]~=nil then
            affected[assignmentRegistry[id].sourceGUID]=true
            assignmentRegistry[id]=nil
        end
    end
	if #remove>0 then
        for sourceGUID in pairs(affected) do reconcileRemainingSourceTarget(sourceGUID) end
		persistAssignments()
		refreshRenderedLines()
	end
end

-- Keep a restricted effect's persistent arrows in sync with its live legal
-- targets. Removing an obsolete arrow here is intentionally silent and does
-- not rescan: CardRecognition is already resolving this combat scan.
function attackAssignmentsPruneSourceTargets(sourceGUID,eligible)
    local changed=false
    for id,entry in pairs(assignmentRegistry) do
        if entry.sourceGUID==sourceGUID and eligible[entry.targetGUID]~=true then
            assignmentRegistry[id]=nil
            changed=true
        end
    end
    if changed then
        reconcileRemainingSourceTarget(sourceGUID)
        persistAssignments()
        refreshRenderedLines()
    end
    return changed
end

-- When a Unit changes its chosen ability, retire only the target keys that
-- no longer belong to a selected ability. Preserve other paid Unit effects
-- (Delphana Masters can have several) and explicit retargets for unchanged keys.
-- The caller schedules the Resource Tracker scan after changing the choice.
function attackAssignmentsPruneUnitChoiceSources(unitGUID,activeKeys)
    if type(unitGUID)~="string" then return end
    activeKeys=activeKeys or {}
    local changed=false
    local affected={}
    for id,entry in pairs(assignmentRegistry) do
        if assignmentBaseGUID(entry.sourceGUID)==unitGUID
            and activeKeys[entry.sourceGUID]~=true then
            affected[entry.sourceGUID]=true
            assignmentRegistry[id]=nil
            changed=true
        end
    end
    for sourceGUID in pairs(affected) do reconcileRemainingSourceTarget(sourceGUID) end
    local cancelled=false
    for color,pending in pairs(targetingByPlayer) do
        if assignmentBaseGUID(pending.sourceGUID)==unitGUID
            and activeKeys[pending.sourceGUID]~=true then
            targetingByPlayer[color]=nil
            cancelled=true
        end
    end
    if changed then persistAssignments() end
    if cancelled then syncTargetButtons() end
    if changed or cancelled then refreshRenderedLines() end
end

-- Preserve held/moving targets but prune arrows left on enemies outside combat.
function attackAssignmentsPruneTargets(eligible)
    local changed=false
    local affected={}
    for id,entry in pairs(assignmentRegistry) do
        if eligible[entry.targetGUID]~=true and not
            (combatCommittedSource~=nil and combatCommittedSource(entry.sourceGUID)) then
            local target=getObjectFromGUID(entry.targetGUID)
            local inTransit=target~=nil
                and ((target.held_by_color~=nil and target.held_by_color~="")
                    or target.isSmoothMoving() or target.resting==false)
            if not inTransit then
                affected[entry.sourceGUID]=true
                assignmentRegistry[id]=nil
                changed=true
            end
        end
    end
    if changed then
        for sourceGUID in pairs(affected) do reconcileRemainingSourceTarget(sourceGUID) end
        persistAssignments()
        refreshRenderedLines()
    end
end

function attackAssignmentsIsTargeting(sourceGUID)
	for _,pending in pairs(targetingByPlayer) do
		if pending.sourceGUID==sourceGUID then return true end
	end
	return false
end

function attackAssignmentsHasAny()
	return next(assignmentRegistry)~=nil or next(targetingByPlayer)~=nil or next(damageTargets)~=nil or damagePending~=nil
end

function attackAssignmentsTargetGUIDs(sourceGUID)
	local targets={}
	for _,entry in pairs(assignmentRegistry) do
		if entry.sourceGUID==sourceGUID then targets[entry.targetGUID]=true end
	end
	return targets
end

-- Counts preserve repeated Influence arrows. A normal source uses the set
-- version above; a Psychic Influence source can spend more than one point
-- on a secondary enemy without duplicating any points in the calculator.
-- Stable user targeting order. Repeated legacy arrows are deduplicated by
-- the automatic pool planner, not by changing Cumbersome's point counts.
function attackAssignmentsOrderedTargets()
    local result={}
    for id,entry in pairs(assignmentRegistry) do
        result[#result+1]={sourceKey=entry.sourceGUID,targetGUID=entry.targetGUID,
            order=tonumber(id) or math.huge,id=tostring(id)}
    end
    table.sort(result,function(a,b)
        if a.order~=b.order then return a.order<b.order end
        return a.id<b.id
    end)
    return result
end

function attackAssignmentsTargetCounts(sourceGUID)
    local targets={}
    for _,entry in pairs(assignmentRegistry) do
        if entry.sourceGUID==sourceGUID then
            targets[entry.targetGUID]=(targets[entry.targetGUID] or 0)+1
        end
    end
    return targets
end

function attackAssignmentsRemove(id)
    local entry=assignmentRegistry[tostring(id)]
    if entry~=nil and combatCommittedSource~=nil
        and combatCommittedSource(entry.sourceGUID) then return false end
	return removeAssignment(tostring(id))
end

-- An exact source cleanup must not cancel another permission on the same card.
function attackAssignmentsClearForObject(objectOrGUID,exactSource)
	local guid=type(objectOrGUID)=="string" and objectOrGUID
		or (objectOrGUID~=nil and objectOrGUID.guid or nil)
	if guid==nil then return 0 end
    local function matches(sourceKey)
        if exactSource then return sourceKey==guid end
        return assignmentKeyMatches(sourceKey,guid)
    end
	local remove={}
	for id,entry in pairs(assignmentRegistry) do
        if not (combatCommittedSource~=nil and combatCommittedSource(entry.sourceGUID))
            and (matches(entry.sourceGUID)
                or (not exactSource and entry.targetGUID==guid)) then remove[#remove+1]=id end
	end
    local affected={}
	for _,id in ipairs(remove) do
        affected[assignmentRegistry[id].sourceGUID]=true
        assignmentRegistry[id]=nil
    end
    for sourceGUID in pairs(affected) do reconcileRemainingSourceTarget(sourceGUID) end
	local pendingRemoved=false
	for color,pending in pairs(targetingByPlayer) do
		if matches(pending.sourceGUID) then
			targetingByPlayer[color]=nil
			pendingRemoved=true
		end
	end
	if #remove>0 then persistAssignments() end
	if #remove>0 or pendingRemoved then
		syncTargetButtons()
		refreshRenderedLines()
		if resourceCardsSourceChanged~=nil then resourceCardsSourceChanged() end
	end
	return #remove
end

function attackAssignmentsObjectMoved(object)
    if resourceCardsPanelOpen~=nil and not resourceCardsPanelOpen() then return end
	if object==nil or object.guid==nil then return end
	local guid=object.guid
	local relevant=false
	for _,entry in pairs(assignmentRegistry) do
		if assignmentBaseGUID(entry.sourceGUID)==guid or entry.targetGUID==guid then relevant=true break end
	end
	if not relevant then
		for _,pending in pairs(targetingByPlayer) do
			if assignmentBaseGUID(pending.sourceGUID)==guid then relevant=true break end
		end
	end
    if not relevant then
        for skillGUID,targetGUID in pairs(gStates~=nil and gStates.blockSourceLinks or {}) do
            if skillGUID==guid or targetGUID==guid then relevant=true break end
        end
    end
    if not relevant then
        for sourceGUID,targetGUID in pairs(gStates~=nil and gStates.ambushCombatLinks or {}) do
            if sourceGUID==guid or targetGUID==guid then relevant=true break end
        end
    end
	if not relevant then
		for key,guids in pairs(damageTargets) do
			local attack=damageSpec.byKey[key]
			if attack~=nil and attack.owner==guid then relevant=true break end
			for _,targetGUID in ipairs(guids) do
				if targetGUID==guid then relevant=true break end
			end
			if relevant then break end
		end
	end
	if not relevant then
		-- Forced recipients (e.g. Shocktroops) have red arrows without a
		-- manual damageTargets entry, so they need movement refreshes too.
		for _,attack in ipairs(damageSpec.attacks) do
			local forced=attack.firstDamageUnit
			if forced~=nil and damageSpec.units[forced]==true
				and (attack.owner==guid or forced==guid) then
				relevant=true
				break
			end
		end
	end
	if relevant then
		refreshRenderedLines()
		scheduleRefresh()
	end
end

function attackAssignmentsClearAll()
	attackAssignmentsDamageClear()
	assignmentRegistry={}
	targetingByPlayer={}
    blockLinkPending={}
    readyUnitPending={}
    if gStates~=nil then gStates.blockSourceLinks={} end
	assignmentCounter=0
	persistAssignments()
	syncTargetButtons()
	refreshRenderedLines()
end

function attackAssignmentsRestore()
    if resourceCardsPanelOpen~=nil and not resourceCardsPanelOpen() then
        attackAssignmentsClearAll()
        return
    end
	assignmentRegistry={}
	assignmentCounter=0
	-- Attack-only reminders and co-op Leader previews are valid combat targets
	-- even though they are not registered in monsterPugs.
	local eligible={}
	if resourceCardsCombatTargetObjects~=nil and gStates~=nil and turnOrder~=nil
		and playerUnitAreas~=nil and playerPlayAreas~=nil then
		eligible=resourceCardsCombatTargetObjects()
	end
	for _,saved in ipairs(gStates~=nil and gStates.attackAssignments or {}) do
		local source=getObjectFromGUID(assignmentBaseGUID(saved.sourceGUID))
		local target=getObjectFromGUID(saved.targetGUID)
        local lock=combatCommittedLock~=nil and combatCommittedLock() or nil
        local frozen=lock~=nil and (lock.positions or {})[saved.sourceGUID]~=nil
		if (source~=nil or frozen) and target~=nil
			and (monsterPugs[target.guid]~=nil or eligible[target.guid]~=nil)
			and type(saved.resource)=="string" then
			local id=tostring(saved.id or "")
			if id=="" then
				assignmentCounter=assignmentCounter+1
				id=tostring(assignmentCounter)
			else
				assignmentCounter=math.max(assignmentCounter,tonumber(id) or 0)
			end
			assignmentRegistry[id]={id=id,source=source,target=target,
				sourceGUID=saved.sourceGUID,targetGUID=target.guid,
				resource=saved.resource,playerColor=saved.playerColor,kind=saved.kind}
		end
	end
	persistAssignments()
	refreshRenderedLines()
	scheduleRefresh()
end
