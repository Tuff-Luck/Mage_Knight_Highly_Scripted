-- Module-private helpers. Predeclared so forward references keep resolving locally.
local unitLayoutSnapType, refreshUnitLayoutSnapPoints, unitLayoutCommandPriority, unitLayoutObjects
local unitLayoutIsCompanion, refreshUnitLayout, unitLayoutObjectInUnitArea

-- Runtime Unit/Command-slot layout and compression on player boards.

unitLayoutConfig={nativeSlots=6, firstOffset=-103.57, nativeSpacing=3.84, cardScale=1.5, associationRadius=2.05}
unitLayoutWait=unitLayoutWait or {}
unitLayoutExpanded=unitLayoutExpanded or {}

--Each native Unit slot has six attached player-board snap points:
--1 Banner, 2 Command (one also tagged Unit), and 3 Wound. When overflow compresses the
--Unit columns, rebuild only this snap family at the same dynamic X centres.
unitLayoutSnapType=function(point)
	if point==nil then return nil end
	local banner=false
	local wound=false
	local command=false
	local unit=false
	for _,tag in ipairs(point.tags or {}) do
		if tag=="Banner" then banner=true
		elseif tag=="Wound" then wound=true
		elseif tag=="Command" then command=true
		elseif tag=="Unit" then unit=true end
	end
	if banner then return "banner" end
	if wound then return "wound" end
	if command and unit then return "unitCommand" end
	if command then return "command" end
	return nil
end

refreshUnitLayoutSnapPoints=function(seatPos,commandCount)
	if seatPos==nil then return end
	local board=getObjectFromGUID(playerBoard[seatPos])
	if board==nil then return end
	local slotCount=math.max(unitLayoutConfig.nativeSlots,commandCount or 0)
	local snaps=board.getSnapPoints() or {}
	local kept={}
	local counts={banner=0,wound=0,unitCommand=0,command=0}
	for _,point in ipairs(snaps) do
		local snapType=unitLayoutSnapType(point)
		if snapType~=nil then counts[snapType]=counts[snapType]+1 else kept[#kept+1]=point end
	end

	--The stock board has 6/18/6/6 of these points. Dynamic versions preserve the same 1:3:1:1 ratio.
	--If a future board asset changes that family, leave it untouched rather than deleting unknown snaps.
	local currentSlots=counts.banner
	if currentSlots<1 or counts.wound~=currentSlots*3 or counts.unitCommand~=currentSlots or counts.command~=currentSlots then
		print("UNIT LAYOUT SNAP ERROR: Player "..tostring(seatPos).." board snap family was not recognised.")
		return
	end
	if currentSlots==slotCount then return end

	local boardPos=board.getPosition()
	for slot=1,slotCount do
		--positionToLocal automatically accounts for each board's 180 degree rotation and 8.2 scale.
		local localCenter=board.positionToLocal({unitLayoutX(seatPos,slot,slotCount),boardPos[2],boardPos[3]})
		local centerX=localCenter.x or localCenter[1]
		kept[#kept+1]={position={centerX,0,-0.155},tags={"Banner"}}
		kept[#kept+1]={position={centerX,0,-0.398},tags={"Unit","Command"}}
		kept[#kept+1]={position={centerX+0.070,0,-0.574},tags={"Wound"}}
		kept[#kept+1]={position={centerX,0,-0.574},tags={"Wound"}}
		kept[#kept+1]={position={centerX-0.070,0,-0.574},tags={"Wound"}}
		kept[#kept+1]={position={centerX,0,-0.830},tags={"Command"}}
	end
	board.setSnapPoints(kept)
    -- Combat previews must see new Wound snaps after a compressed Unit layout.
    if attackAssignmentsPreviewSnapInvalidate~=nil then
        attackAssignmentsPreviewSnapInvalidate(seatPos)
    end
end

function unitLayoutIsUnit(obj)
	if obj==nil then return false end
	local cardType=gameCardType(obj)
	return cardType=="Regular Unit" or cardType=="Elite Unit"
end

function unitLayoutIsCommand(obj)
	if obj==nil then return false end
	--Bonds of Loyalty is physically a Skill token, but while claimed in Norowas' Unit Area it provides
	--an extra Command slot exactly like Banner of Command. Its asset does not reliably carry the GM Note.
	return obj.getGMNotes()=="Command Token" or obj.getGMNotes()=="Bonds of Loyalty"
        or obj.guid==GUID.skill.bondsOfLoyalty or obj.guid==GUID.card.bannerOfCommandToken
        or obj.hasTag("Command")
end

unitLayoutCommandPriority=function(obj)
	if obj==nil then return 9 end
	if obj.getGMNotes()=="Command Token" then return 1 end
	if obj.getGMNotes()=="Bonds of Loyalty" or obj.guid==GUID.skill.bondsOfLoyalty then return 2 end
	if obj.guid==GUID.card.bannerOfCommandToken then return 3 end
	return 9
end

unitLayoutX=function(seatPos, slot, commandCount)
	local displayCount=math.max(unitLayoutConfig.nativeSlots, commandCount or unitLayoutConfig.nativeSlots)
	local width=unitLayoutConfig.nativeSpacing*(unitLayoutConfig.nativeSlots-1)
	local spacing=width/(displayCount-1)
	return (seatPos*40)+unitLayoutConfig.firstOffset+((slot-1)*spacing)
end

function unitLayoutCardScale(commandCount)
	if commandCount==nil or commandCount<=unitLayoutConfig.nativeSlots then return unitLayoutConfig.cardScale end
	return unitLayoutConfig.cardScale*((unitLayoutConfig.nativeSlots-1)/(commandCount-1))
end

-- A stacked Command and mana crystal can raise the card above the thin Unit
-- scripting zone. Its horizontal footprint is still authoritative once the
-- physical card is released. Never recover held cards or objects off the mat.
local function unitLayoutObjectOnMat(obj,zone)
    if obj==nil or zone==nil or (obj.held_by_color~=nil and obj.held_by_color~="")
        or obj.isSmoothMoving() then return false end
    local bounds=zone.getBounds()
    local center=bounds~=nil and bounds.center or nil
    local size=bounds~=nil and bounds.size or nil
    if center==nil or size==nil then return false end
    local p=obj.getPosition()
    local x,z=p.x or p[1],p.z or p[3]
    local cx,cz=center.x or center[1],center.z or center[3]
    local width,depth=size.x or size[1],size.z or size[3]
    return x~=nil and z~=nil and width~=nil and depth~=nil
        and math.abs(x-cx)<width*0.5 and math.abs(z-cz)<depth*0.5
end

function unitLayoutActiveUnitOnMat(unit,seatPos)
    if not unitLayoutIsUnit(unit) or seatPos==nil then return false end
    local zoneGUID=playerUnitAreas~=nil and playerUnitAreas[seatPos] or nil
    return unitLayoutObjectOnMat(unit,zoneGUID~=nil and getObjectFromGUID(zoneGUID) or nil)
end

-- The scripting zone normally owns Unit capacity. Only a Unit activated this
-- turn (and its Command) may be recovered when stacking makes zone membership
-- temporarily inaccurate. A removed or held card is never recovered.
unitLayoutObjects=function(seatPos)
    local zoneGUID=playerUnitAreas~=nil and playerUnitAreas[seatPos] or nil
    local unitZone=zoneGUID~=nil and getObjectFromGUID(zoneGUID) or nil
    if unitZone==nil then return {} end
    local objects,seen={},{}
    for _,obj in ipairs(unitZone.getObjects() or {}) do
        objects[#objects+1]=obj
        seen[obj.guid]=true
    end
    for unitGUID,activation in pairs(gStates~=nil and gStates.unitResourceActivations or {}) do
        if activation.seatPos==seatPos then
            local unit=not seen[unitGUID] and getObjectFromGUID(unitGUID) or nil
            if unit~=nil and unitLayoutActiveUnitOnMat(unit,seatPos) then
                objects[#objects+1]=unit
                seen[unitGUID]=true
            end
            local tokenGUID=activation.tokenGUID
            local token=tokenGUID~=nil and not seen[tokenGUID]
                and getObjectFromGUID(tokenGUID) or nil
            if token~=nil and unitLayoutIsCommand(token)
                and unitLayoutObjectOnMat(token,unitZone) then
                objects[#objects+1]=token
                seen[tokenGUID]=true
            end
        end
    end
    return objects
end

unitLayoutSnapshot=function(seatPos)
	local objects=unitLayoutObjects(seatPos)
	local commands={}
	local units={}
	local unitByGuid={}
	local objectX={}
    -- A Call offer loan is not owned until its recruitment is accepted.
    -- In particular an over-capacity drop must not displace another Unit
    -- or accidentally change the dependent Banner of Command Unit.
    local preview=gStates~=nil and gStates.callOfferPreview or nil
    local borrowedGUID=preview~=nil and preview.seatPos==seatPos and preview.unitGUID or nil
	for _, obj in pairs(objects) do
		if unitLayoutIsCommand(obj) then commands[#commands+1]=obj objectX[obj.guid]=obj.getPosition()[1] end
		if unitLayoutIsUnit(obj) and obj.guid~=borrowedGUID then units[#units+1]=obj unitByGuid[obj.guid]=obj objectX[obj.guid]=obj.getPosition()[1] end
	end
	-- Cache each object's X coordinate once. TTS object calls inside sort comparators
	-- multiply quickly as the Unit/Command count grows.
	table.sort(commands, function(a,b)
		local ax=objectX[a.guid]
		local bx=objectX[b.guid]
		if math.abs(ax-bx)<0.05 then
			local ap=unitLayoutCommandPriority(a)
			local bp=unitLayoutCommandPriority(b)
			if ap==bp then return a.guid<b.guid end
			return ap<bp
		end
		return ax<bx
	end)
	table.sort(units, function(a,b)
		local ax=objectX[a.guid]
		local bx=objectX[b.guid]
		if math.abs(ax-bx)<0.05 then return a.guid<b.guid end
		return ax<bx
	end)

	local unitBySlot={}
	local unitSlotByGuid={}
	local usedCommand={}
	for _, unit in ipairs(units) do
		local unitX=objectX[unit.guid]
		local bestSlot=nil
		local bestDistance=nil
		for slot, command in ipairs(commands) do
			if usedCommand[slot]~=true then
				local distance=math.abs(unitX-objectX[command.guid])
				if bestDistance==nil or distance<bestDistance then bestDistance=distance bestSlot=slot end
			end
		end
		if bestSlot~=nil then
			usedCommand[bestSlot]=true
			unitBySlot[bestSlot]=unit
			unitSlotByGuid[unit.guid]=bestSlot
		end
	end

	local expanded=unitLayoutExpanded[seatPos]==true or #commands>unitLayoutConfig.nativeSlots
	if expanded==false and #commands<=unitLayoutConfig.nativeSlots then
		for _, unit in ipairs(units) do
			local scale=unit.getScale()
			local sx=scale.x or scale[1]
			if sx~=nil and sx<unitLayoutConfig.cardScale-0.02 then expanded=true break end
		end
	end
	local slotX={}
	for slot, command in ipairs(commands) do
		if #commands>unitLayoutConfig.nativeSlots or expanded==true then slotX[slot]=unitLayoutX(seatPos, slot, #commands)
		else slotX[slot]=command.getPosition()[1] end
	end
	return {objects=objects, commands=commands, units=units, unitByGuid=unitByGuid, unitBySlot=unitBySlot, unitSlotByGuid=unitSlotByGuid, slotX=slotX, expanded=expanded}
end

-- Unit condition is a reusable physical-board observation, not an effect of
-- any particular Skill. The Wound models have GM Notes "Unit Wound"; the
-- Apocalypse quest Command token uses the "Command" tag.
function unitLayoutIsWound(obj)
    if obj==nil then return false end
    -- Physical combat previews are not actual wounds until End Turn commits them.
    if obj.hasTag("CombatPreviewWound") or obj.getGMNotes()=="Combat Preview Wound" then return false end
    return obj.getGMNotes()=="Unit Wound"
        or (obj.type=="Custom_Model" and obj.hasTag("Wound"))
end

local function unitLayoutTokenOnUnit(token,unit)
    -- The used Command token / Wound sits *on* the Unit card. A ready
    -- Command token below the card must not count as spent. Use live card
    -- bounds so compressed/expanded Unit columns behave identically.
    local bounds=unit.getBounds()
    local size=bounds~=nil and bounds.size or nil
    local center=bounds~=nil and bounds.center or unit.getPosition()
    local position=token.getPosition()
    local halfX=size~=nil and (size.x or size[1])*0.46 or 1.0
    local halfZ=size~=nil and (size.z or size[3])*0.46 or 1.5
    return math.abs(position.x-center.x)<halfX
        and math.abs(position.z-center.z)<halfZ
end

-- Find the Unit directly under a newly played Command token. The Unit's
-- current bounds work for both native and compressed player-board columns.
function unitLayoutCommandTarget(token,seatPos)
    if token==nil or seatPos==nil then return nil end
    for _,unit in ipairs(unitLayoutSnapshot(seatPos).units) do
        if unitLayoutTokenOnUnit(token,unit) then return unit end
    end
    return nil
end

-- Resolve an attached Banner from the actual Unit-zone card state, never from a
-- remembered owner or from the banner's translated name. Banners are parked at
-- the front edge of the Unit mat (different Z from the Unit card), so associate
-- by closest column and reject cards outside the Unit's X footprint.
local function unitLayoutBannersForUnits(layout)
    local byUnit={}
    for _,obj in ipairs(layout.objects) do
        local data=gameCards~=nil and gameCards[obj.guid] or nil
        -- Only the physical half-card is attached. A full Banner in transit
        -- must not grant any Unit bonuses until TTS finishes state conversion.
        if data~=nil and data.cardType=="Artifact" and data.full~=nil
            and type(data.name)=="table" and data.name[1]~="Banner of Command" then
            local x=obj.getPosition().x
            local nearest,distance=nil,math.huge
            for _,unit in ipairs(layout.units) do
                local delta=math.abs(unit.getPosition().x-x)
                if delta<distance then nearest,distance=unit,delta end
            end
            if nearest~=nil then
                local bounds=nearest.getBounds()
                local size=bounds~=nil and bounds.size or nil
                local halfX=size~=nil and (size.x or size[1])*0.46 or 1.0
                if distance<math.max(0.85,halfX) then
                    byUnit[nearest.guid]=byUnit[nearest.guid] or {}
                    byUnit[nearest.guid][data.name[1]]={
                        guid=obj.guid,faceDown=obj.is_face_down==true}
                end
            end
        end
    end
    return byUnit
end

-- Shared by Skills that count ready/unwounded Units or empty Command slots.
-- One zone snapshot per tracker scan; no name/translation-based identification.
function unitLayoutResourceState(seatPos)
    if seatPos==nil then return nil end
    local layout=unitLayoutSnapshot(seatPos)
    local commandTokens,woundTokens={},{}
    local nativeCommandCount=0
    for _,obj in ipairs(layout.objects) do
        if unitLayoutIsCommand(obj) then
            -- Native Command tokens gained at odd levels also imply the Hero's
            -- matching Armor increase. Banner/Bonds provide slots but not Armor.
            if obj.getGMNotes()=="Command Token" then nativeCommandCount=nativeCommandCount+1 end
            local p=obj.getPosition()
            if p~=nil then commandTokens[#commandTokens+1]={x=p.x or p[1],z=p.z or p[3]} end
        elseif unitLayoutIsWound(obj) then
            local p=obj.getPosition()
            if p~=nil then woundTokens[#woundTokens+1]={x=p.x or p[1],z=p.z or p[3]} end
        end
    end
    local bondsUnitGUID=nil
    for slot,command in ipairs(layout.commands) do
        if command.guid==GUID.skill.bondsOfLoyalty then
            local bonded=layout.unitBySlot[slot]
            bondsUnitGUID=bonded~=nil and bonded.guid or nil
            break
        end
    end
    local units={}
    for _,unit in ipairs(layout.units) do
        local bounds=unit.getBounds()
        local size=bounds~=nil and bounds.size or nil
        local center=bounds~=nil and bounds.center or unit.getPosition()
        local halfX=size~=nil and (size.x or size[1])*0.46 or 1.0
        local halfZ=size~=nil and (size.z or size[3])*0.46 or 1.5
        local cx,cz=center.x or center[1],center.z or center[3]
        local state={guid=unit.guid,unit=unit,ready=true,unwounded=true,woundCount=0}
        -- Retain the native slot's actual command identity for a later
        -- cooperative Ready -> activated observation.
        local slot=layout.unitSlotByGuid[unit.guid]
        local command=slot and layout.commands[slot]
        if command then
            state.commandGUID=command.guid
            state.commandOnUnit=unitLayoutTokenOnUnit(command,unit)==true
            state.commandSettled=(command.held_by_color==nil or command.held_by_color=="")
                and not command.isSmoothMoving()
        end
        for _,token in ipairs(commandTokens) do
            if math.abs(token.x-cx)<halfX and math.abs(token.z-cz)<halfZ then
                state.ready=false
                break
            end
        end
        for _,token in ipairs(woundTokens) do
            if math.abs(token.x-cx)<halfX and math.abs(token.z-cz)<halfZ then
                state.unwounded=false
                state.woundCount=state.woundCount+1
            end
        end
        units[#units+1]=state
    end
    local woundCount=0
    for _,state in ipairs(units) do woundCount=woundCount+state.woundCount end
    return {units=units,woundCount=woundCount,nativeCommandCount=nativeCommandCount,
        bannersByUnit=unitLayoutBannersForUnits(layout),
        bondsUnitGUID=bondsUnitGUID,
        emptyCommandSlots=math.max(0,#layout.commands-#layout.units)}
end

function unitLayoutFirstFreeCommand(seatPos)
	local layout=unitLayoutSnapshot(seatPos)
	if #layout.commands>unitLayoutConfig.nativeSlots then refreshUnitLayout(seatPos) end
	for slot, command in ipairs(layout.commands) do
		if layout.unitBySlot[slot]==nil then return slot, layout.slotX[slot], command, layout end
	end
	return nil, nil, nil, layout
end

-- The board's Command-only snap is the Ready position, distinct from
-- the Command/Unit snap on the Unit card. Use live transformed snap points
-- so native and expanded player boards, including rotated boards, agree.
function unitLayoutReadyCommandPosition(seatPos,slot,layout)
    layout=layout or unitLayoutSnapshot(seatPos)
    local board=playerBoard~=nil and getObjectFromGUID(playerBoard[seatPos]) or nil
    local token=layout~=nil and layout.commands[slot] or nil
    if board==nil or token==nil or board.positionToWorld==nil then return nil end
    local targetX=layout.slotX[slot]
    local nearest,distance=nil,nil
    for _,snap in ipairs(board.getSnapPoints() or {}) do
        if unitLayoutSnapType(snap)=="command" then
            local pos=board.positionToWorld(snap.position)
            local x=pos.x or pos[1]
            local delta=math.abs(x-targetX)
            if distance==nil or delta<distance then
                nearest,distance=pos,delta
            end
        end
    end
    if nearest==nil or distance>unitLayoutConfig.associationRadius then return nil end
    local tokenPos=token.getPosition()
    return {targetX,tokenPos.y or tokenPos[2],nearest.z or nearest[3]}
end

--Before overflow, new Command sources fill an unused printed column. From the seventh onward they enter at the right edge and trigger a reflow.
function unitLayoutNextCommandX(seatPos)
	local layout=unitLayoutSnapshot(seatPos)
	local count=#layout.commands
	if count>=unitLayoutConfig.nativeSlots or layout.expanded==true then
		local newCount=count+1
		return unitLayoutX(seatPos, newCount, newCount), newCount
	end
	local used={}
	for _, command in ipairs(layout.commands) do
		local commandX=command.getPosition()[1]
		local bestSlot=1
		local bestDistance=math.abs(commandX-unitLayoutX(seatPos,1,unitLayoutConfig.nativeSlots))
		for slot=2, unitLayoutConfig.nativeSlots do
			local distance=math.abs(commandX-unitLayoutX(seatPos,slot,unitLayoutConfig.nativeSlots))
			if distance<bestDistance then bestDistance=distance bestSlot=slot end
		end
		used[bestSlot]=true
	end
	for slot=1, unitLayoutConfig.nativeSlots do
		if used[slot]~=true then return unitLayoutX(seatPos,slot,unitLayoutConfig.nativeSlots), count+1 end
	end
	return unitLayoutX(seatPos,count+1,count+1), count+1
end

function unitLayoutNearestUnit(objects, x)
	local nearest=nil
	local nearestDistance=nil
	for _, obj in pairs(objects or {}) do
		if unitLayoutIsUnit(obj) then
			local distance=math.abs(x-obj.getPosition()[1])
			if nearestDistance==nil or distance<nearestDistance then nearest=obj nearestDistance=distance end
		end
	end
	return nearest, nearestDistance
end

unitLayoutIsCompanion=function(obj)
	if obj==nil or unitLayoutIsUnit(obj) or unitLayoutIsCommand(obj) then return false end
	if obj.getGMNotes()=="Unit Wound" or obj.type=="Dice" or obj.type=="Figurine" then return true end
	if skillTokens[obj.guid]~=nil or monsterPugs[obj.guid]~=nil then return true end
	if gameCards[obj.guid]~=nil and gameCards[obj.guid].full~=nil then return true end
	return false
end

function unitLayoutObjectInAnyUnitArea(guid)
	for seatPos=1,4 do
		local zone=getObjectFromGUID(playerUnitAreas[seatPos])
		if zone~=nil then for _, obj in pairs(zone.getObjects()) do if obj.guid==guid then return true end end end
	end
	return false
end

refreshUnitLayout=function(seatPos)
	if seatPos==nil then return end
	local layout=unitLayoutSnapshot(seatPos)
    -- Remember which Unit depends on Banner of Command. Do not replace a
    -- remembered owner while a card is in flight; the settled drop reconciles it.
    if gStates~=nil then
        gStates.bannerCommandOwnerBySeat=gStates.bannerCommandOwnerBySeat or {}
        if gStates.bannerCommandOwnerBySeat[seatPos]==nil then
            for slot,command in ipairs(layout.commands) do
                if command.guid==GUID.card.bannerOfCommandToken
                    and layout.unitBySlot[slot]~=nil then
                    gStates.bannerCommandOwnerBySeat[seatPos]=layout.unitBySlot[slot].guid
                    break
                end
            end
        end
    end
	local commandCount=#layout.commands
	if commandCount<=unitLayoutConfig.nativeSlots and layout.expanded~=true then return end
	refreshUnitLayoutSnapPoints(seatPos,commandCount)
	local targetScale=unitLayoutCardScale(commandCount)
	local unitMoves={}

	for slot, command in ipairs(layout.commands) do
		local targetX=unitLayoutX(seatPos,slot,commandCount)
		local pos=command.getPosition()
		if math.abs(pos[1]-targetX)>0.02 and (command.held_by_color==nil or command.held_by_color=="") then command.setPositionSmooth({targetX,pos[2],pos[3]}) end
	end

	for _, unit in ipairs(layout.units) do
		local slot=layout.unitSlotByGuid[unit.guid]
		local scale=unit.getScale()
		local sx=scale.x or scale[1]
		local sz=scale.z or scale[3]
		if sx==nil or sz==nil or math.abs(sx-targetScale)>0.01 or math.abs(sz-targetScale)>0.01 then unit.setScale({targetScale,1,targetScale}) end
		if slot~=nil then
			local pos=unit.getPosition()
			local targetX=unitLayoutX(seatPos,slot,commandCount)
			unitMoves[#unitMoves+1]={oldX=pos[1], targetX=targetX}
			if math.abs(pos[1]-targetX)>0.02 and (unit.held_by_color==nil or unit.held_by_color=="") then unit.setPositionSmooth({targetX,pos[2],pos[3]}) end
		end
	end

	--Keep wounds, Mana, Unit reminders, combat tokens and attached Banner cards with the Unit column they were sitting on.
	for _, obj in pairs(layout.objects) do
		if unitLayoutIsCompanion(obj) then
			local pos=obj.getPosition()
			if pos~=nil then
				local bestMove=nil
				local bestDistance=nil
				for _, move in ipairs(unitMoves) do
					local distance=math.abs(pos[1]-move.oldX)
					if bestDistance==nil or distance<bestDistance then bestDistance=distance bestMove=move end
				end
				if bestMove~=nil and bestDistance<=unitLayoutConfig.associationRadius and (obj.held_by_color==nil or obj.held_by_color=="") then
					--Preserve the object's offset from its Unit (notably the three left/centre/right Wound snaps)
					--while moving the whole Unit column to its compressed position.
					local targetX=bestMove.targetX+(pos[1]-bestMove.oldX)
					if math.abs(pos[1]-targetX)>0.02 then obj.setPositionSmooth({targetX,pos[2],pos[3]}) end
				end
			end
		end
	end
	unitLayoutExpanded[seatPos]=commandCount>unitLayoutConfig.nativeSlots
end

-- Banner of Command is the Unit's actual Command source, not a spare token.
-- A moved/stolen Banner removes its former Unit; if the Unit was manually
-- disbanded instead, its Banner returns to discard. Only settled drops reconcile.
function unitLayoutReconcileBannerCommand(seatPos)
    if seatPos==nil or gStates==nil then return end
    local owners=gStates.bannerCommandOwnerBySeat or {}
    local previous=owners[seatPos]
    local heldBanner=getObjectFromGUID(GUID.card.bannerOfCommandToken)
    local previousUnit=previous~=nil and getObjectFromGUID(previous) or nil
    -- Picking up either card must not be mistaken for permanent loss.
    if (heldBanner~=nil and heldBanner.held_by_color~=nil
        and heldBanner.held_by_color~="")
        or (previousUnit~=nil and previousUnit.held_by_color~=nil
            and previousUnit.held_by_color~="") then return end
    local layout=unitLayoutSnapshot(seatPos)
    local current=nil
    for slot,command in ipairs(layout.commands) do
        if command.guid==GUID.card.bannerOfCommandToken then
            current=layout.unitBySlot[slot]~=nil and layout.unitBySlot[slot].guid or nil
            break
        end
    end
    if previous~=nil and previous~=current then
        local old=getObjectFromGUID(previous)
        if old~=nil and unitLayoutObjectInUnitArea(previous,seatPos) then
            local trash=getObjectFromGUID(trashCan)
            if trash==nil then return end
            -- Disbanding a dependent Unit follows the same accessory cleanup
            -- as a confirmed replacement: Wounds, attached Banners and mana
            -- must not be inherited by the next occupant of this column.
            if unitReplacementDetachAccessories~=nil then
                unitReplacementDetachAccessories(layout,old,seatPos)
            end
            if resourceUnitsRetireUnit~=nil then resourceUnitsRetireUnit(previous) end
            trash.putObject(old)
        else
            -- A manually removed/destroyed dependent Unit loses the Banner.
            local banner=getObjectFromGUID(GUID.card.bannerOfCommandToken)
            local discard=getObjectFromGUID(deedDeckDiscardZones[seatPos])
            if banner~=nil and discard~=nil
                and unitLayoutObjectInUnitArea(banner.guid,seatPos) then
                local pos=discard.getPosition()
                banner.unlock()
                banner.setPositionSmooth({(pos.x or pos[1]),
                    (pos.y or pos[2])+2,(pos.z or pos[3])},false,false)
            end
        end
    end
    owners[seatPos]=current
    gStates.bannerCommandOwnerBySeat=owners
    if previous~=current then scheduleUnitLayoutRefresh(seatPos) end
end

function scheduleUnitLayoutRefresh(seatPos)
	if seatPos==nil then return end
	if unitLayoutWait[seatPos]~=nil then Wait.stop(unitLayoutWait[seatPos]) end
	unitLayoutWait[seatPos]=safeWaitTime("SetupGame",function()
		unitLayoutWait[seatPos]=nil
		refreshUnitLayout(seatPos)
	end,0.2)
end

unitLayoutObjectInUnitArea=function(guid,seatPos)
	local zone=seatPos~=nil and getObjectFromGUID(playerUnitAreas[seatPos]) or nil
	if zone~=nil then for _,obj in pairs(zone.getObjects()) do if obj.guid==guid then return true end end end
	return false
end

--Players routinely lift Command tokens to place them on Units. Defer held tokens
--until their drop event rather than polling a held object every frame.
--Scripted moves still receive a bounded smooth-movement check.
local unitLayoutCommandReleaseWatch={}

function scheduleUnitLayoutRefreshAfterCommandRelease(seatPos,commandGUID)
    if seatPos==nil or commandGUID==nil then return end
    local existing=unitLayoutCommandReleaseWatch[commandGUID]
    if existing~=nil then
        -- One in-flight check per Command token. A later zone event can still
        -- replace the old seat's check if the token is moved between boards.
        if existing.seat==seatPos then return end
        if existing.wait~=nil then Wait.stop(existing.wait) end
    end
    local watch={seat=seatPos}
    unitLayoutCommandReleaseWatch[commandGUID]=watch
    local command=getObjectFromGUID(commandGUID)
    if command~=nil and command.held_by_color~=nil and command.held_by_color~="" then
        watch.awaitingDrop=true
        return
    end

    local function finish()
        if unitLayoutCommandReleaseWatch[commandGUID]~=watch then return end
        watch.wait=nil
        local current=getObjectFromGUID(commandGUID)
        if current~=nil and current.held_by_color~=nil and current.held_by_color~="" then
            -- Even on a timeout, never compress the remaining Units while
            -- someone is still holding their Command token.
            watch.awaitingDrop=true
            return
        end
        unitLayoutCommandReleaseWatch[commandGUID]=nil
        safeWaitFrames("SetupGame",function()
            local token=getObjectFromGUID(commandGUID)
            local zone=getObjectFromGUID(playerUnitAreas[seatPos])
            -- A falling Command may cover the mat in X/Z before crossing
            -- the shallow scripting zone's Y extent.
            if not unitLayoutObjectInUnitArea(commandGUID,seatPos)
                and not unitLayoutObjectOnMat(token,zone) then
                scheduleUnitLayoutRefresh(seatPos)
            end
        end,2)
    end
    watch.wait=safeWaitCondition("SetupGame",finish,function()
        local current=getObjectFromGUID(commandGUID)
        if current==nil then return true end
        local released=current.held_by_color==nil or current.held_by_color==""
        return released and current.isSmoothMoving()==false
    end,5,finish)
end

-- A player may keep a Command token in hand longer than any timeout. Resume
-- the deferred check on the actual drop; leave existing active waits alone.
function unitLayoutCommandDropped(obj)
    if obj==nil or obj.guid==nil then return end
    local watch=unitLayoutCommandReleaseWatch[obj.guid]
    if watch==nil or watch.awaitingDrop~=true then return end
    local guid,seatPos=obj.guid,watch.seat
    unitLayoutCommandReleaseWatch[guid]=nil
    safeWaitFrames("SetupGame",function()
        scheduleUnitLayoutRefreshAfterCommandRelease(seatPos,guid)
    end,1)
end
