-- Player-board card-flow runtime.

--Deed/discard descriptions are informational and only need rebuilding when that physical pile changes.
--Key the debounce by scripting zone rather than Deck GUID because TTS can replace/collapse Deck objects as cards merge or are drawn.
local deckDescriptionWait={}
--Deed draws are always single-digit in normal play. TTS otherwise waits to see if another digit is coming before firing onObjectNumberTyped.
function setDeedDeckImmediateNumberTyping(seatPos)
	local zoneGUID=deedDeckZones[seatPos]
	local zone=zoneGUID~=nil and getObjectFromGUID(zoneGUID) or nil
	if zone==nil then return end
	for _,obj in pairs(zone.getObjects()) do
		if obj~=nil and obj.isDestroyed()~=true and obj.type=="Deck" then obj.max_typed_number=1 end
	end
end

local function refreshDeedPileDescription(seatPos, zoneType)
	local playerStats=nil
	for _, details in pairs(turnOrder) do if details.seatPos==seatPos then playerStats=details break end end
	if playerStats==nil then return end
	local zoneGUID=zoneType=="deed" and deedDeckZones[seatPos] or deedDeckDiscardZones[seatPos]
	local zone=zoneGUID~=nil and getObjectFromGUID(zoneGUID) or nil
	if zone==nil then return end
	for _, deck in pairs(zone.getObjects()) do
		if deck~=nil and deck.isDestroyed()~=true and (deck.type=="Deck" or deck.type=="Card") then
			if playerStats.mage~=gStates.positionMageKnight[5] then
				for color, playerZone in pairs(gStates.handColors) do if playerZone==seatPos then deck.setGMNotes(color) break end end
			end
			local deckStats={	["Red"]={0, "{en}Red Card(s){it}Carte Rosse{ru}Красная(ых) карточка(и){zh-tw}紅色卡{zh-cn}红色卡{ko}빨간색 카드{es}Tarjeta(s) Roja{fr}Carte(s) Rouge{pt-br}Cartas Vermelhas{de}Rote Karten"},
								["Green"]={0, "{en}Green Card(s){it}Carte Verdi{ru}Зеленая(ых) карточка(и){zh-tw}綠色卡{zh-cn}绿色卡{ko}녹색 카드{es}Tarjeta(s) Verde{fr}Carte(s) Verte{pt-br}Cartas Verdes{de}Grüne Karten"},
								["Blue"]={0, "{en}Blue Card(s){it}Carte Blu{ru}Синяя(ых) карточка(и){zh-tw}藍色卡{zh-cn}蓝色卡{ko}파란색 카드{es}Tarjeta(s) Azul{fr}Carte(s) Bleue{pt-br}Cartas Azuis{de}Blaue Karten"},
								["White"]={0, "{en}White Card(s){it}Carte Bianche{ru}Белая(ых) карточка(и){zh-tw}白色卡{zh-cn}白色卡{ko}흰색 카드{es}Tarjeta(s) Blanca{fr}Carte(s) Blanche{pt-br}Cartas Brancas{de}Weiße Karten"},
								["Starting"]={0, "{en}Basic Action(s){it}Azioni Base{ru}Базовое(ых) действие(я){zh-tw}基本行動卡{zh-cn}基本行动卡{ko}기본 액션 카드{es}Acciones Básicas{fr}Action(s) de Base{pt-br}Ações Básicas{de}Basis Aktionen"},
								["Advanced Action"]={0, "{en}Advanced Action(s){it}Azioni Avanzate{ru}Особое(ые) действие(я){zh-tw}高級行動卡{zh-cn}高级行动卡{ko}상급 액션 카드{es}Acciones Avanzadas{fr}Action(s) Avancée{pt-br}Ações Avançadas{de}Erweiterte Aktionen"},
								["Spell"]={0, "{en}Spell(s){it}Incantesimi{ru}Заклинание(я){zh-tw}法術卡{zh-cn}法术卡{ko}마법 카드{es}Hechizo(s){fr}Sort(s){pt-br}Feitiços{de}Zauber"},
								["Wound"]={0, "{en}Wound(s){it}Ferite{ru}Рана(ы){zh-tw}創傷卡{zh-cn}创伤卡{ko}부상{es}Herida(s){fr}Blessure(s){pt-br}Ferimentos{de}Wunde(n)"},
								["Artifact"]={0, "{en}Artifact(s){it}Artefatti{ru}Артефакт(а){zh-tw}神器卡{zh-cn}神器卡{ko}유물{es}Artefacto(s){fr}Artefact(s){pt-br}Artefatos{de}Artefakt(e)"},
								["Move"]={0, "{en}Card(s) are Move{it}Carte Movimento{ru}Карта(ы) - это Движение{zh-tw}移動類卡牌{zh-cn}移动类卡牌{ko}장의 이동 카드{es}Las Cartas se Mueven{fr}Les cartes sont Mouvements{pt-br}Cartas são Movimento{de}Karte(n) sind Bewegung"},
								["Combat"]={0, "{en}Card(s) are Combat{it}Carte Combattimento{ru}Карта(ы) - это Боевые{zh-tw}戰鬥類卡牌{zh-cn}战斗类卡牌{ko}장의 전투 카드{es}Las Cartas son de Combate{fr}Les cartes sont Combat{pt-br}Cartas são Combate{de}Karte(n) sind Angriff"},
								["Influence"]={0, "{en}Card(s) are Influence{it}Carte Influenza{ru}Карта(ы) - это Влияние{zh-tw}影響力卡牌{zh-cn}影响力卡牌{ko}장의 영향력 카드{es}Las Cartas tienen Influencia{fr}Les cartes sont Influence{pt-br}Cartas são Influência{de}Karte(n) sind Einfluss"},
								["Special"]={0, "{en}Card(s) are Special{it}Carte Speciali{ru}Карта(ы) - это Особая{zh-tw}特殊類卡牌{zh-cn}特殊类卡牌{ko}장의 특수효과 카드{es}Las Cartas son Especiales{fr}Les cartes sont Spéciales{pt-br}Cartas são Especiais{de}Karte(n) sind Spezial"},
								["Heal"]={0, "{en}Card(s) are Heal{it}Carte Guarigione{ru}Карта(ы) - это Лечение{zh-tw}治療類卡牌{zh-cn}治疗类卡牌{ko}장의 치유 카드{es}Las Cartas se Curan{fr}Les cartes sont Guéries{pt-br}Cartas são Cura{de}Karte(n) sind Heilung"},
								["Action"]={0, "{en}Card(s) are Action{it}Carte Azione{ru}Карта(ы) - это Действие{zh-tw}行動類卡牌{zh-cn}行动类卡牌{ko}장의 행동 카드{es}Las Cartas son Acción{fr}Les cartes sont des Actions{pt-br}Cartas são Ações{de}Karte(n) sind Aktionen"}}
			--count card types colours, and abilities
			local deedCards=deck.type=="Deck" and deck.getObjects() or {{guid=deck.guid}}
			local cardSearch={["deed"]=deedCards}
			deck.setName("{en}Deed Cards{it}Carte Gesta{ru}Колода Деяний{zh-tw}功能卡牌{zh-cn}功能卡牌{ko}행동 카드{es}Tarjetas de Escritura{fr}Cartes D'acte{pt-br}Cartas de Façanha{de}Handlungskarten")
			if zoneType=="deed" and playerStats.tactic==6 and gStates.dayRound==false and #gStates.powerStored>0 then
				cardSearch={["deed"]=deedCards, ["stored"]=gStates.powerStored}
				deck.setName(joinLang({"{en}Deed Cards +{it}Carte Gesta +{ru}Карты Деяний +{zh-tw}功能卡牌 +{zh-cn}功能卡牌 +{ko}행동 카드 +{es}Tarjetas de Escritura +{fr}Cartes D'acte +{pt-br}Cartas de Façanha +{de}Handlungskarten +", #gStates.powerStored, "{en} Stored{it} Conservate{ru} Сбережено{zh-tw} 已儲存{zh-cn} 已储存{ko} 장 저장됨{es} Almacenado{fr} Stockée{pt-br} Armazenada{de} Gelagert"}))
			end
			for _, cardpile in pairs(cardSearch) do
				for _, deedCard in pairs(cardpile) do
					if gameCards[deedCard.guid]~=nil and gameCards[deedCard.guid].cardType~="Regular Unit" and gameCards[deedCard.guid].cardType~="Elite Unit" then
						deckStats[gameCards[deedCard.guid].cardType][1]=deckStats[gameCards[deedCard.guid].cardType][1]+1
						for _, cardColor in pairs(gameCards[deedCard.guid].color) do deckStats[cardColor][1]=deckStats[cardColor][1]+1 end
						for _, cardAction in pairs(gameCards[deedCard.guid].action) do if cardAction~="Banner" then deckStats[cardAction][1]=deckStats[cardAction][1]+1 end end
					else
						deckStats["Wound"][1]=deckStats["Wound"][1]+1
					end
				end
			end
			--write a description
			local deckDescription=""
			for statName, statValue in pairs(deckStats) do
				if statValue[1]>0 then
					deckDescription=joinLang({deckDescription, statValue[1], " ", statValue[2], "\n"})
				end
				if statName=="White" or statName=="Artifact" then deckDescription=joinLang({deckDescription, "----------\n"}) end
			end
			deckDescription=joinLang({deckDescription, "----------"})
			deck.setDescription(deckDescription)
			break
		end
	end
end

function scheduleDeedPileDescriptionRefresh(seatPos, zoneType)
	local zoneGUID=zoneType=="deed" and deedDeckZones[seatPos] or deedDeckDiscardZones[seatPos]
	if zoneGUID==nil then return end
	if deckDescriptionWait[zoneGUID]~=nil then Wait.stop(deckDescriptionWait[zoneGUID]) end
	deckDescriptionWait[zoneGUID]=safeWaitTime("PlayerBoard.CardFlow",function()
		deckDescriptionWait[zoneGUID]=nil
		refreshDeedPileDescription(seatPos, zoneType)
	end, 0.75)
end

function containerInsideDeckZone(container, zone)
	if container==nil or zone==nil then return false end
	for _,zoneObj in pairs(zone.getObjects()) do
		if zoneObj~=nil and zoneObj.isDestroyed()~=true and zoneObj.guid==container.guid then return true end
	end
	--Zone membership can lag a deck merge by a frame, so use the zone bounds as a fallback.
	local pos=container.getPosition()
	local zonePos=zone.getPosition()
	local zoneScale=zone.getScale()
	return math.abs(pos[1]-zonePos[1])<=zoneScale[1]/2 and math.abs(pos[3]-zonePos[3])<=zoneScale[3]/2
end

local function containerDeedPileLocation(container)
	if container==nil or container.type~="Deck" then return nil,nil end
	for _, details in pairs(turnOrder) do
		local seatPos=details.seatPos
		local deedZone=getObjectFromGUID(deedDeckZones[seatPos])
		if containerInsideDeckZone(container, deedZone)==true then return seatPos,"deed" end
		local discardZone=getObjectFromGUID(deedDeckDiscardZones[seatPos])
		if containerInsideDeckZone(container, discardZone)==true then return seatPos,"discard" end
	end
	return nil,nil
end

function refreshContainerDeckDescription(container)
	local seatPos,zoneType=containerDeedPileLocation(container)
	if seatPos==nil then return false end
	refreshDeedPileDescription(seatPos,zoneType)
	return true
end

function scheduleContainerDeckDescriptionRefresh(container)
	local seatPos,zoneType=containerDeedPileLocation(container)
	if seatPos==nil then return end
	scheduleDeedPileDescriptionRefresh(seatPos,zoneType)
end

--Move cards visibly to a player's Deed deck without allowing two cards to converge on the same pile.
--Each seat owns its own queue, so different players can receive cards simultaneously.
deedTransferState={queues={},active={},transit={}}
function deedTransferBusy(seatPos)
	local queue=deedTransferState.queues[seatPos]
	return deedTransferState.active[seatPos]~=nil or (queue~=nil and #queue>0)
end

function deedTransferAnyBusy()
	for seatPos=1,4 do if deedTransferBusy(seatPos)==true then return true end end
	return false
end

function deedTransferPile(zone,ignoreGUID)
	if zone==nil then return nil end
	local single=nil
	for _,obj in pairs(zone.getObjects()) do
		if obj~=nil and obj.isDestroyed()~=true and obj.guid~=ignoreGUID then
			if obj.type=="Deck" then return obj end
			if obj.type=="Card" then single=obj end
		end
	end
	return single
end

function deedTransferHomePosition(seatPos)
	return {-74.19+(40*(seatPos-1)),1.50,-43.16}
end

function deedTransferComplete(seatPos,entry,placed)
	deedTransferState.transit[entry.guid]=nil
	deedTransferState.active[seatPos]=nil
	local queue=deedTransferState.queues[seatPos]
	local transferFinished=false
	if queue~=nil then
		for index, queued in ipairs(queue) do
			if queued.guid==entry.guid then table.remove(queue,index) break end
		end
		if #queue==0 then deedTransferState.queues[seatPos]=nil transferFinished=true end
	else
		transferFinished=true
	end
	if transferFinished==true then rewindTransactionFinish("Deed transfer "..tostring(seatPos)) end
	if placed==true and turnOrder[entry.playerIndex]~=nil then
		turnOrder[entry.playerIndex].deedCount=(turnOrder[entry.playerIndex].deedCount or 0)+1
	end
	safeWaitFrames("PlayerBoard.CardFlow",function() deedTransferProcess(seatPos) end,2)
end

function deedTransferFinishHover(seatPos,entry)
	local card=getObjectFromGUID(entry.guid)
	local zone=getObjectFromGUID(deedDeckZones[seatPos])
	if card==nil or zone==nil then deedTransferComplete(seatPos,entry,false) return end
	card.unlock()
	local pile=deedTransferPile(zone,entry.guid)
	if pile~=nil then
		local pilePos=pile.getPosition()
		local cardPos=card.getPosition()
		card.setPosition({pilePos[1],math.max(cardPos[2],pilePos[2]+1.0),pilePos[3]})
		pile.putObject(card)
		deedTransferComplete(seatPos,entry,true)
		return
	end
	--An empty Deed zone has no container to receive putObject. Smooth the first card down to the normal
	--deck home, then let the next queued card use that card as its pile.
	local home=deedTransferHomePosition(seatPos)
	card.setRotationSmooth({0,180,180},false,false)
	card.setPositionSmooth(home,false,false)
	safeWaitCondition("PlayerBoard.CardFlow",function()
		deedTransferComplete(seatPos,entry,true)
	end,function()
		local moving=getObjectFromGUID(entry.guid)
		if moving==nil then return true end
		local pos=moving.getPosition()
		return moving.resting==true and math.abs(pos[1]-home[1])<0.25 and math.abs(pos[2]-home[2])<0.35 and math.abs(pos[3]-home[3])<0.25
	end,2.5,function()
		local moving=getObjectFromGUID(entry.guid)
		if moving~=nil then moving.setPosition(home) moving.setRotation({0,180,180}) end
		deedTransferComplete(seatPos,entry,moving~=nil)
	end)
end

function deedTransferHoverPosition(seatPos,queueIndex)
	local home=deedTransferHomePosition(seatPos)
	return {home[1],home[2]+2.0+((queueIndex-1)*0.1),home[3]}
end

function deedTransferHoverReached(guid,target)
	local moving=getObjectFromGUID(guid)
	if moving==nil then return true end
	local pos=moving.getPosition()
	return math.abs(pos[1]-target[1])<0.18 and math.abs(pos[2]-target[2])<0.18 and math.abs(pos[3]-target[3])<0.18
end

function deedTransferSendToHover(seatPos,entry,queueIndex)
	if entry==nil or entry.hoverStarted==true then return end
	local card=getObjectFromGUID(entry.guid)
	local zone=getObjectFromGUID(deedDeckZones[seatPos])
	if card==nil or zone==nil then return end
	entry.hoverStarted=true
	entry.hover=deedTransferHoverPosition(seatPos,queueIndex)
	deedTransferState.transit[entry.guid]=zone.guid
	local pile=deedTransferPile(zone,entry.guid)
	local rotation=pile~=nil and pile.getRotation() or {0,180,180}
	card.setRotationSmooth(rotation,false,false)
	card.setPositionSmooth(entry.hover,false,false)
	safeWaitCondition("PlayerBoard.CardFlow",function()
		local moving=getObjectFromGUID(entry.guid)
		if moving~=nil then moving.lock() end
		entry.arrived=true
		deedTransferProcess(seatPos)
	end,function()
		return deedTransferHoverReached(entry.guid,entry.hover)
	end,4.0,function()
		local moving=getObjectFromGUID(entry.guid)
		if moving~=nil then moving.setPosition(entry.hover) moving.lock() end
		entry.arrived=true
		deedTransferProcess(seatPos)
	end)
end

function deedTransferProcess(seatPos)
	if deedTransferState.active[seatPos]~=nil then return end
	local queue=deedTransferState.queues[seatPos]
	if queue==nil or #queue==0 then return end
	local entry=queue[1]
	local card=getObjectFromGUID(entry.guid)
	local zone=getObjectFromGUID(deedDeckZones[seatPos])
	if card==nil or zone==nil then deedTransferComplete(seatPos,entry,false) return end
	if entry.hoverStarted~=true then deedTransferSendToHover(seatPos,entry,1) return end
	if entry.arrived~=true then return end
	deedTransferState.active[seatPos]=entry.guid
	deedTransferFinishHover(seatPos,entry)
end

function queueCardToDeedDeck(playerIndex,card,rewindReady)
	if card==nil or turnOrder[playerIndex]==nil then return false end
	local seatPos=turnOrder[playerIndex].seatPos
	if seatPos==nil or deedDeckZones[seatPos]==nil or getObjectFromGUID(deedDeckZones[seatPos])==nil then return false end
	local guid=card.guid
	local queue=deedTransferState.queues[seatPos]
	if deedTransferState.active[seatPos]==guid then return true end
	if queue~=nil then for _, entry in ipairs(queue) do if entry.guid==guid then return true end end end
	--The transfer queue is runtime-only, so take the rewind point before lifting the first card. Closely
	--spaced claims for the same seat share this owner and are all allowed to queue behind the same snapshot.
	if rewindReady~=true then
		rewindTransactionStart(function() queueCardToDeedDeck(playerIndex,card,true) end,"Deed transfer "..tostring(seatPos))
		return true
	end
	card.unlock()
	card.UI.setXmlTable({{}})
	card.setScale({1.5,1,1.5})
	--Lift vertically before any horizontal movement. This clears Quest cards and offer cards, and gives the
	--ordinary source-zone leave callback a chance to resolve before transit suppression begins.
	local pos=card.getPosition()
	card.setPosition({pos[1],pos[2]+3.0,pos[3]})
	deedTransferState.queues[seatPos]=deedTransferState.queues[seatPos] or {}
	local entry={guid=guid,playerIndex=playerIndex}
	deedTransferState.queues[seatPos][#deedTransferState.queues[seatPos]+1]=entry
	local queueIndex=#deedTransferState.queues[seatPos]
	--Every claimed Deed card starts its normal smooth move immediately after the source-zone leave settles.
	--Cards wait directly above the Deed deck, separated vertically by 0.1 so simultaneous claims stay visible
	--and cannot collide. They are then inserted into the deck in original claim order.
	safeWaitFrames("PlayerBoard.CardFlow",function()
		deedTransferSendToHover(seatPos,entry,queueIndex)
		deedTransferProcess(seatPos)
	end,2)
	return true
end

-- One settled Unit-claim path shared by a free slot and a confirmed
-- disband/replacement. A Command source is supplied explicitly so recruitment
-- can retire the previous Unit's spent flag even when it is still this Round.
local fillWait=false
function cardFlowUnitClaimBusy() return fillWait end

function cardFlowClaimUnitAtSlot(claimedCard,seatPos,unitX,layout,commandSource,onSettled)
    if fillWait or claimedCard==nil or seatPos==nil or unitX==nil or layout==nil then return false end
    local claimedGUID=claimedCard.guid
    fillWait=true
    if commandSource~=nil and resourceUnitsAdoptCommand~=nil then
        resourceUnitsAdoptCommand(commandSource.guid,claimedGUID,seatPos,true)
    end
    claimedCard.unlock()
    local scale=unitLayoutCardScale(#layout.commands)
    claimedCard.setScale({scale,1,scale})
    claimedCard.setPositionSmooth({unitX,2.0,-34.74},false,false)
    safeWaitFrames("PlayerBoard.CardFlow",function()
        local function finish(settled)
            fillWait=false
            -- Record only a completed claim in the player's Unit area.
            local success=settled and objectGUIDInZone(claimedGUID,playerUnitAreas[seatPos])==true
            if success and unitRecruitmentRecord~=nil then
                unitRecruitmentRecord(seatPos,claimedGUID)
            end
            scheduleUnitLayoutRefresh(seatPos)
            if type(onSettled)=="function" then onSettled(success) end
        end
        safeWaitCondition("PlayerBoard.CardFlow",function() finish(true) end,function()
            local live=getObjectFromGUID(claimedGUID)
            return live==nil or (live.resting and live.isSmoothMoving()==false)
        end,8,function() finish(false) end)
    end,5)
    local data=gameCards[claimedGUID]
    if data~=nil then
        broadcastToAll(joinLang({translateWord[turnOrder[gStates.turnNumber].mage],
            "{en} gained {it} ha ricevuto {ru} получает {zh-tw} 獲得 {zh-cn}增加了{ko}의 획득:  {es} ganó {fr} a subi {pt-br} ganhou {de} gewonnen ",
            data.name[1],"."}),positionToColor(gStates.turnNumber))
    end
    return true
end

--Move's an offer or tactic card to a player's location
function processCardClaim(player, mouseButton, id, rewindReady)
	if mouseButton~="-3" then
		if legalPlayerCheck(player.color, turnOrder[gStates.turnNumber].seatPos)==true and turnOrder[gStates.turnNumber].mage~=gStates.positionMageKnight[5] then
			local claimedCard=getObjectFromGUID(id:sub(1, 6))
			if claimedCard~=nil then
				local source=id:sub(7, string.len(id))
				if source=="offer" and ((trainingOfferReservedCard~=nil and trainingOfferReservedCard(claimedCard.guid))
					or (magicTalentReservedCard~=nil and magicTalentReservedCard(claimedCard.guid))) then return end
				local cardClaimRewindOwner="Card claim "..tostring(claimedCard.guid)
				--Left-click card claims can update offers/rewards immediately while the physical card then travels
				--through the Deed-transfer queue. Protect the whole claim so a failed rewind-store never applies
				--the bookkeeping without also starting the physical transfer.
				if source~="unit" and mouseButton=="-1" and rewindReady~=true then
					if rewindTransactionOwnerActive(cardClaimRewindOwner)==true then return end
					rewindTransactionStart(function() processCardClaim(player,mouseButton,id,true) end,cardClaimRewindOwner)
					return
				end
				--Unit cards remain locked in the offer until recruitment is actually approved.
				--Other claim types keep their existing behaviour.
				if source~="unit" then
					claimedCard.unlock()
					local tacticSource=source:sub(1, string.len(source)-1)=="tactic"
					if tacticSource==true then
						claimedCard.setPositionSmooth({(turnOrder[gStates.turnNumber].seatPos*40)-117.83 , 3.0, -43.16},false,false)
					elseif mouseButton=="-1" then
						queueCardToDeedDeck(gStates.turnNumber,claimedCard)
					else
						claimedCard.setPosition({claimedCard.getPosition()[1], claimedCard.getPosition()[2]+3, claimedCard.getPosition()[3]})
					end
					--Tactics go to the player board, not the Deed deck. Do not delay Great Start's
					--immediate draw behind the ordinary Deed-transfer claim pause.
					if tacticSource~=true then
						cardClaim=true
						safeWaitTime("PlayerBoard.CardFlow",function() cardClaim=false end, 2)
					end
					--add decal to tactic if playing Ultimate Conquest
					if gStates.gameScenario=="Ultimate Conquest" then
						for _, mage2 in pairs(mageKnights) do
							if mage2.mage==turnOrder[gStates.turnNumber].mage then
								local posX=-1*((turnOrder[gStates.turnNumber].seatPos*0.34)-0.85)
								safeWaitTime("PlayerBoard.CardFlow",function()
									claimedCard.addDecal({name="Used Already Shield", url=mage2.shieldImage,
									position={posX, 0.11, -0.9}, rotation={90.0, 180.0, 0.0}, scale={0.4, 0.4, 1}})
								end, 1)
							end
						end
					end
					--Left-click Deed claims are handled by the serialized smooth-transfer queue above. Preserve the
					--existing alternate claim action and tactic destination exactly as before.
					if mouseButton=="-2" and tacticSource~=true then
						claimedCard.setPositionSmooth({(turnOrder[gStates.turnNumber].seatPos*40)-105.0 , 4.59, -47.55},false,false)
					elseif mouseButton~="-1" and tacticSource~=true then
						claimedCard.flip()
						claimedCard.setPositionSmooth({(turnOrder[gStates.turnNumber].seatPos*40)-114.19 , 3.0, -43.16},false,false)
					end
					if source=="offer" and fillWait==false then fillWait=true safeWaitTime("PlayerBoard.CardFlow",function() compactAndRefillDeedOffer() fillWait=false end, 1.2) end
					if source=="artifactReward" then
						if turnOrder[gStates.turnNumber].avatarLocation:sub(1, 4)=="city" then gStates.theGauntletArtifactClaimed=true end
						gStates.dealtArtifacts[id:sub(1, 6)]=false
						claimedCard.UI.setXmlTable({{}})
						local remainingGUID={}
						for GUID, state in pairs(gStates.dealtArtifacts) do if state==true then remainingGUID[#remainingGUID+1]=GUID end end
						if #remainingGUID==1 then
							--Return the unclaimed Artifact through the shared physical bottom-deck helper.
							local artifactDeck=getObjectFromGUID(GUID.deck.artifact)
							local returnedArtifact=getObjectFromGUID(remainingGUID[1])
							if returnedArtifact~=nil then
								standardDeckCycleMarkReturned("Artifact",returnedArtifact)
								if artifactDeck~=nil then putCardAtBottom(artifactDeck,returnedArtifact) end
								returnedArtifact.UI.setXmlTable({{}})
							end
							--reset buttons
							artifactOfferControlsRestore()
							gStates.artifactRewards=1
							gStates.dealtArtifacts=nil
							artifactOfferRewardTextRefresh()
						end
					end
					if gameCards[claimedCard.guid]~=nil and source~="artifactReward" then
						broadcastToAll(joinLang({translateWord[turnOrder[gStates.turnNumber].mage], "{en} gained {it} ha ricevuto {ru} получает {zh-tw} 獲得 {zh-cn}增加了{ko}의 획득:  {es} ganó {fr} a subi {pt-br} ganhou {de} gewonnen ", gameCards[claimedCard.guid].name[1], "."}), positionToColor(gStates.turnNumber))
					else
						broadcastToAll(joinLang({translateWord[turnOrder[gStates.turnNumber].mage], "{en} gained {it} ha ricevuto {ru} получает {zh-tw} 獲得 {zh-cn}增加了{ko}의 획득:  {es} ganó {fr} a subi {pt-br} ganhou {de} gewonnen ", getObjectFromGUID(claimedCard.guid).getName(), "."}), positionToColor(gStates.turnNumber))
					end
				else
					if fillWait==false then
						local seatPos=turnOrder[gStates.turnNumber].seatPos
						-- A pending disband is a human choice, not a second claim.
						local pending=gStates.unitReplacementPending
						if pending~=nil then
							broadcastToColor("{en}Finish or cancel your Unit replacement before claiming another Unit.{it}Termina o annulla la sostituzione dell'Unità prima di reclutarne un'altra.{ru}Завершите или отмените замену отряда.",player.color,warningColor)
						else
							local slot, unitX, commandSource, layout=unitLayoutFirstFreeCommand(seatPos)
							if slot~=nil then
								cardFlowClaimUnitAtSlot(claimedCard,seatPos,unitX,layout,commandSource)
							elseif unitReplacementBegin~=nil
								and unitReplacementBegin(player,claimedCard.guid,seatPos)==true then
								-- Offer Unit remains in place until the player confirms a disband.
							else
								broadcastToAll("{en}You have no free Command tokens to enlist another Unit.{it}Non hai segnalini Comando liberi per reclutare un'altra Unità.{ru}Нет свободных жетонов Командования для набора отряда.",warningColor)
							end
						end
						--Warn only after the normal location rules plus conquered Camp-as-City proximity are checked.
						if gameCards[claimedCard.guid]~=nil and unitRecruitableAtCurrentLocation(gStates.turnNumber,claimedCard)~=true then
							broadcastToAll("{en}Claimed Unit normally isn't recruited from the location you're currently at.{it}Questa Unità normalmente non si recluta nel sito in cui ti trovi.{ru}Забранный Отряд обычно не нанимается из того места, где вы в данный момент находитесь.{zh-tw}你目前所在的位置通常不能招募這個單位{zh-cn}你所在的位置通常不能招募这个部队{ko}보통은, 그 유닛을 현재 장소에서 고용할 수 없습니다{es}La Unidad reclamada normalmente no se recluta en la ubicación en la que se encuentra actualmente.{fr}L'Unité réclamée n'est normalement pas recrutée à l'endroit où vous vous trouvez actuellement.{pt-br}Unidade Clamada normalmente não é recrutada da localização que você está agora.{de}Die beanspruchte Einheit wird normalerweise nicht von dem Ort rekrutiert, an dem Sie sich gerade befinden.", positionToColor(gStates.turnNumber))
						end
					else
						broadcastToAll("{en}Let the last card settle before claiming the next unit.{it}Aspetta che l'ultima carta si fermi prima di prendere la prossima Unità.{ru}Не спешите. Позвольте предыдущей карте переместиться, прежде чем брать следующую.{zh-tw}請等上一張卡片穩定後再招募下一個單位。{zh-cn}征召下一个部队前, 把上一个结算清{ko}이전 유닛이 완전히 놓일 때 까지 기다려주세요{es}Deje que la última carta se asiente antes de reclamar la siguiente unidad.{fr}Laissez la dernière carte s'installer avant de réclamer l'unité suivante.{pt-br}Deixe a última carta se encaixar antes de clamar a próxima unidade.{de}Lassen Sie die letzte Karte ruhen, bevor Sie die nächste Einheit beanspruchen.", warningColor)
					end
				end
				--activate some of the tactics effects.
				if source:sub(1, string.len(source)-1)=="tactic" then
					turnOrder[gStates.turnNumber].tactic=tonumber(source:sub(7, string.len(source)))
					if gStates.dayRound==true and turnOrder[gStates.turnNumber].tactic==5 then
						drawExactDeedCards(gStates.turnNumber, 2, "DrawOne")
					end
					if gStates.dayRound==true and turnOrder[gStates.turnNumber].tactic==2 then
						safeWaitTime("PlayerBoard.CardFlow",function() dayTactic2ButtonActivate() end, 2)--activate after the tactic card finishes moving to the player area
					end
					nextTurnMerged("incrementTurn")
				end
				if rewindReady==true then safeWaitTime("PlayerBoard.CardFlow",function() rewindTransactionFinish(cardClaimRewindOwner) end,1.5) end
			end
		else
			if turnOrder[gStates.turnNumber].mage==gStates.positionMageKnight[5] then
				if turnOrder[gStates.turnNumber].mage=="Volkare" then
					broadcastToAll("{en}Volkare doesn't claim cards{it}Volkare non prende carte{ru}Волкар не берет карты{zh-tw}沃卡爾不會取得卡牌{zh-cn}傻孩子, 沃里卡不选卡{ko}볼케어는 카드를 획득하지 않습니다{es}Volkare no reclama cartas{fr}Volkare ne réclame pas de cartes{pt-br}Volkare não clama cartas{de}Volkare beansprucht keine Karten", warningColor)
				else
					broadcastToAll("{en}Dummy doesn't claim cards this way{it}Il Fittizio non prende carte in questo modo{ru}Виртуальный игрок не получает карты таким образом{zh-tw}虛擬玩家不會以這種方式取得卡牌{zh-cn}虚拟玩家不会这样选卡{ko}가상 플레이어는 카드를 이런 방식으로 얻지 않습니다{es}El muñeco no reclama cartas de esta manera{fr}Le mannequin ne réclame pas les cartes de cette façon{pt-br}Jog. Fictício não clama cartas desta forma{de}Dummy beansprucht auf diese Weise keine Karten", warningColor)
				end
			end
		end
	end
end

function coralQuickWittedSetAside(playerIndex)
	local playerDetails=turnOrder[playerIndex]
	if playerDetails==nil or playerDetails.mage~="Coral" or playerDetails.mage==gStates.positionMageKnight[5] or playerDetails.dropoutState~=nil then return nil end
	local deedZone=getObjectFromGUID(deedDeckZones[playerDetails.seatPos])
	if deedZone==nil then return nil end
	for _, obj in pairs(deedZone.getObjects()) do
		if obj.type=="Deck" and obj.getQuantity()>1 then
			for _, cardData in pairs(obj.getObjects()) do if cardData.guid==GUID.card.quickWitted then return obj end end
		end
	end
	return nil
end

--Returns Quick Witted only when it has become Coral's lone physical Deed card.
function coralQuickWittedLastDeedCard(playerIndex)
	local playerDetails=turnOrder[playerIndex]
	if playerDetails==nil or playerDetails.mage~="Coral" or playerDetails.mage==gStates.positionMageKnight[5] or playerDetails.dropoutState~=nil then return nil end
	local deedZone=getObjectFromGUID(deedDeckZones[playerDetails.seatPos])
	if deedZone==nil then return nil end
	for _, obj in pairs(deedZone.getObjects()) do if obj.type=="Card" and obj.guid==GUID.card.quickWitted then return obj end end
	return nil
end

coralDrawPending=nil
local coralDrawBypass=false
local coralDrawExactCount=nil

--Quick Witted prompts can remain open while turnOrder is re-sorted. Resolve Coral by her fixed board seat instead of a stale turnOrder index.
local function coralDrawPlayerIndex(seatPos)
	for playerIndex, playerDetails in pairs(turnOrder) do
		if playerDetails.mage=="Coral" and playerDetails.seatPos==seatPos and playerDetails.mage~=gStates.positionMageKnight[5] and playerDetails.dropoutState==nil then return playerIndex end
	end
	return nil
end

function showCoralDrawChoice(playerIndex, drawCount, sourceId)
	if drawCount<1 or turnOrder[playerIndex]==nil then return end
	local seatPos=turnOrder[playerIndex].seatPos
	if coralDrawPending~=nil and coralDrawPending.seatPos==seatPos then
		coralDrawPending.remaining=coralDrawPending.remaining+drawCount
		drawCount=coralDrawPending.remaining
	else
		coralDrawPending={seatPos=seatPos, remaining=drawCount, sourceId=sourceId}
	end
	UI.setAttribute("CoralDrawChoiceQuestion", "text", joinLang({drawCount,"{en} card draw(s) remaining. Replace one draw with Quick Witted?{it} pescate rimanenti. Sostituire una pescata con Prontezza di Spirito?{ru} доборов карт осталось. Заменить один добор на Quick Witted?{zh-tw} 次抽牌剩餘。用 Quick Witted 取代其中一次抽牌？{zh-cn} 次抽牌剩余。用 Quick Witted 替代其中一次抽牌？{ko}번의 카드 뽑기가 남았습니다. 한 번을 Quick Witted로 대체하시겠습니까?{es} robos de carta restantes. ¿Reemplazar un robo por Quick Witted?{fr} pioches restantes. Remplacer une pioche par Quick Witted ?{pt-br} compras de carta restantes. Substituir uma compra por Quick Witted?{de} Kartenziehungen verbleiben. Einen Zug durch Quick Witted ersetzen?"}))
	UI.setAttribute("CoralDrawFullPanel", "active", drawCount>1 and "true" or "false")
	setUIVisibility("CoralDrawChoice",{positionToColor(playerIndex),"Black"})
	UI.show("CoralDrawChoice")
end

function clearCoralDrawChoice()
	coralDrawPending=nil
	UI.hide("CoralDrawChoice")
end

-- UI visibility alone does not persist the unfinished draw. Save the actual decision
-- separately so a reload cannot silently discard Coral's outstanding Quick Witted choice.
function coralDrawChoiceSaveState()
	local pending=coralDrawPending
	if pending==nil then return nil end
	return {seatPos=pending.seatPos, remaining=pending.remaining, sourceId=pending.sourceId}
end

function coralDrawChoiceRestoreState(savedPending)
	if type(savedPending)~="table" then return false end
	local seatPos=tonumber(savedPending.seatPos)
	local remaining=tonumber(savedPending.remaining)
	if seatPos==nil or seatPos<1 or seatPos>4 or remaining==nil or remaining<1 then return false end
	local playerIndex=coralDrawPlayerIndex(seatPos)
	-- Physical card state is authoritative. A stale prompt must never generate a second draw.
	if playerIndex==nil or coralQuickWittedSetAside(playerIndex)==nil then return false end
	coralDrawPending=nil
	showCoralDrawChoice(playerIndex, math.floor(remaining), type(savedPending.sourceId)=="string" and savedPending.sourceId or "DrawHand")
	return true
end

--A Coral draw can turn a Deck into a lone Card or rebuild it after a manual draw is intercepted.
--Refresh from the scripting zone after TTS has settled so hover text/counts describe the final physical pile.
local function coralScheduleDeedRefresh(seatPos, delayFrames)
	safeWaitFrames("PlayerBoard.CardFlow",function()
		scheduleDeedPileDescriptionRefresh(seatPos, "deed")
		scheduleEndRoundDeedStateRefresh(seatPos)
	end, delayFrames or 4)
end

--Returns Coral's player index only when this object is her physical Deed Deck and Quick Witted is still available inside it.
function coralManualQuickWittedDeck(object)
	if object==nil or object.type~="Deck" then return nil end
	for playerIndex, playerDetails in pairs(turnOrder) do
		if playerDetails.mage=="Coral" and playerDetails.mage~=gStates.positionMageKnight[5] and playerDetails.dropoutState==nil then
			local deedDeck=coralQuickWittedSetAside(playerIndex)
			if deedDeck~=nil and deedDeck.guid==object.guid then return playerIndex end
			return nil
		end
	end
	return nil
end

--A manual top-card draw creates a Card from the Deck; onPlayerAction therefore does not reliably see the Deck.
--Use the exact container-leave event instead, then check held_by_color a few frames later to distinguish a player drag from scripted draws.
function coralManualQuickWittedLeaveSource(container)
	if container==nil or container.type~="Deck" then return nil end
	for playerIndex, playerDetails in pairs(turnOrder) do
		if playerDetails.mage=="Coral" and playerDetails.mage~=gStates.positionMageKnight[5] and playerDetails.dropoutState==nil then
			local deedZone=getObjectFromGUID(deedDeckZones[playerDetails.seatPos])
			if deedZone==nil then return nil end
			local inDeedZone=false
			for _, zoneObj in pairs(deedZone.getObjects()) do
				if zoneObj.guid==container.guid then inDeedZone=true break end
			end
			if inDeedZone==false then return nil end
			for _, cardData in pairs(container.getObjects()) do
				if cardData.guid==GUID.card.quickWitted then return playerIndex end
			end
			if container.remainder~=nil and container.remainder.guid==GUID.card.quickWitted then return playerIndex end
			return nil
		end
	end
	return nil
end

function coralRestoreManualDraw(playerIndex, deckGuid, card, showChoice)
	if playerIndex==nil or card==nil or card.isDestroyed() then return end
	local seatPos=turnOrder[playerIndex].seatPos
	card.drop()
	safeWaitFrames("PlayerBoard.CardFlow",function()
		if card==nil or card.isDestroyed() then return end
		local destination=getObjectFromGUID(deckGuid)
		if destination==nil or destination.type~="Deck" then
			local deedZone=getObjectFromGUID(deedDeckZones[seatPos])
			if deedZone~=nil then
				for _, obj in pairs(deedZone.getObjects()) do
					if obj.guid~=card.guid and (obj.type=="Deck" or obj.type=="Card") then
						destination=obj
						if obj.guid==GUID.card.quickWitted then break end
					end
				end
			end
		end
		if destination==nil or destination.isDestroyed() then return end
		destination.putObject(card)
		coralScheduleDeedRefresh(seatPos, 3)
		if showChoice~=false then safeWaitFrames("PlayerBoard.CardFlow",function()
			local currentPlayerIndex=coralDrawPlayerIndex(seatPos)
			if currentPlayerIndex~=nil and coralDrawPending==nil then showCoralDrawChoice(currentPlayerIndex, 1, "DrawOne") end
		end, 5) end
	end, 1)
end

local function coralRunNormalDraw(playerIndex, id, exactCount)
	local previousTurn=gStates.turnNumber
	gStates.turnNumber=playerIndex
	coralDrawBypass=true
	coralDrawExactCount=exactCount
	drawUpTo({color="Black"}, "-1", id)
	coralDrawExactCount=nil
	coralDrawBypass=false
	gStates.turnNumber=previousTurn
end

--Object scripts such as Day Tactic 2 can route Coral draws through the same Quick Witted-aware draw path.
--Track the whole external draw flow, including the few frames where Draw One temporarily closes and then reopens the choice.
local coralExternalDrawSeat=nil
local coralExternalDrawFinishPause=nil
local function coralFinishExternalDraw(seatPos, delayFrames)
	if coralExternalDrawSeat~=seatPos then return end
	if coralExternalDrawFinishPause~=nil then Wait.stop(coralExternalDrawFinishPause) end
	coralExternalDrawFinishPause=safeWaitFrames("PlayerBoard.CardFlow",function()
		coralExternalDrawFinishPause=nil
		if coralExternalDrawSeat==seatPos then coralExternalDrawSeat=nil end
	end, delayFrames or 10)
end

function coralExternalQuickWittedDraw(params)
	if params==nil then return end
	local playerIndex=coralDrawPlayerIndex(params.seatPos)
	if playerIndex==nil then return end
	coralExternalDrawSeat=params.seatPos
	local previousTurn=gStates.turnNumber
	gStates.turnNumber=playerIndex
	coralDrawExactCount=tonumber(params.count) or 1
	drawUpTo({color="Black"}, "-1", params.sourceId or "DrawOne")
	coralDrawExactCount=nil
	gStates.turnNumber=previousTurn
	if coralDrawPending==nil or coralDrawPending.seatPos~=params.seatPos then coralFinishExternalDraw(params.seatPos, 10) end
end

function coralExternalDrawPending(params)
	return params~=nil and coralExternalDrawSeat==params.seatPos
end

--Run a scripted exact-count Deed draw as one operation. Coral uses the tracked external
--Quick Witted flow; every other Mage Knight uses the same exact-count draw engine without a prompt.
function drawExactDeedCards(playerIndex, count, sourceId)
	local details=turnOrder[playerIndex]
	count=tonumber(count) or 0
	if details==nil or count<1 then return end
	if details.mage=="Coral" and details.mage~=gStates.positionMageKnight[5] and details.dropoutState==nil then
		coralExternalQuickWittedDraw({seatPos=details.seatPos, count=count, sourceId=sourceId or "DrawOne"})
	else
		coralRunNormalDraw(playerIndex, sourceId or "DrawOne", count)
	end
end

--Night Tactic 4 needs a single multi-card draw request so Coral sees the normal Quick Witted choice,
--including Draw Full, instead of several one-card requests competing with the pending prompt.
function coralTactic4Draw(playerIndex, exactCount)
	local previousTurn=gStates.turnNumber
	gStates.turnNumber=playerIndex
	coralDrawExactCount=exactCount
	drawUpTo({color="Black"}, "-1", "DrawOne")
	coralDrawExactCount=nil
	gStates.turnNumber=previousTurn
end

local function coralTakeQuickWitted(playerIndex)
	local deedDeck=coralQuickWittedSetAside(playerIndex)
	if deedDeck==nil then return false end
	local playerPosition=turnOrder[playerIndex].seatPos
	safeTakeObject("PlayerBoard.CardFlow",deedDeck,{guid=GUID.card.quickWitted, position={(playerPosition*40)-105, 4.59, -47.55}, rotation={0, 180, 0}, smooth=false, callback_function=function(card) card.setScale({1.5, 1, 1.5}) end})
	turnOrder[playerIndex].deedCount=math.max(0,(turnOrder[playerIndex].deedCount or 0)-1)
	coralScheduleDeedRefresh(playerPosition, 4)
	return true
end

function coralDrawChoice(player, mouseButton, id)
	if mouseButton~="-1" or coralDrawPending==nil or player==nil then return end
	local pending=coralDrawPending
	local playerIndex=coralDrawPlayerIndex(pending.seatPos)
	local playerDetails=playerIndex~=nil and turnOrder[playerIndex] or nil
	if playerDetails==nil or legalPlayerCheck(player.color, pending.seatPos, "NoDummyException")~=true then return end
	if id=="CoralDrawQuickWitted" then
		UI.hide("CoralDrawChoice")
		coralDrawPending=nil
		if coralTakeQuickWitted(playerIndex)==true then
			pending.remaining=pending.remaining-1
			if pending.remaining>0 then safeWaitFrames("PlayerBoard.CardFlow",function()
				local currentIndex=coralDrawPlayerIndex(pending.seatPos)
				if currentIndex~=nil then coralRunNormalDraw(currentIndex, pending.sourceId, pending.remaining) end
			end, 2) end
		else
			coralRunNormalDraw(playerIndex, pending.sourceId, pending.remaining)
		end
		coralScheduleDeedRefresh(pending.seatPos, 4)
		if coralExternalDrawSeat==pending.seatPos then coralFinishExternalDraw(pending.seatPos, 10) end
	elseif id=="CoralDrawOne" then
		--Keep the choice visible while the single card is dealt; temporarily clear pending input so repeated clicks cannot queue extra draws.
		coralDrawPending=nil
		coralRunNormalDraw(playerIndex, "DrawOne", 1)
		pending.remaining=pending.remaining-1
		if pending.remaining>0 then
			--A few frames is enough for TTS to remove the drawn card from the Deck and update zone contents.
			safeWaitFrames("PlayerBoard.CardFlow",function()
				local currentIndex=coralDrawPlayerIndex(pending.seatPos)
				if currentIndex==nil then UI.hide("CoralDrawChoice") return end
				--If the last normal card was just drawn, Quick Witted has become the physical Deed Deck and the remaining draw is mandatory.
				if coralQuickWittedSetAside(currentIndex)==nil then
					UI.hide("CoralDrawChoice")
					coralRunNormalDraw(currentIndex, pending.sourceId, pending.remaining)
					if coralExternalDrawSeat==pending.seatPos then coralFinishExternalDraw(pending.seatPos, 10) end
				else
					showCoralDrawChoice(currentIndex, pending.remaining, pending.sourceId)
				end
			end, 4)
		else
			UI.hide("CoralDrawChoice")
			if coralExternalDrawSeat==pending.seatPos then coralFinishExternalDraw(pending.seatPos, 10) end
		end
		coralScheduleDeedRefresh(pending.seatPos, 5)
	elseif id=="CoralDrawFull" then
		UI.hide("CoralDrawChoice")
		coralDrawPending=nil
		coralRunNormalDraw(playerIndex, pending.sourceId, pending.remaining)
		coralScheduleDeedRefresh(pending.seatPos, 5)
		if coralExternalDrawSeat==pending.seatPos then coralFinishExternalDraw(pending.seatPos, 10) end
	end
end

--Night Tactic 2 resolves as three visible phases: shuffle/flip, refill, then resume the normal draw flow.
--The refill is launched as one batch; only the two deliberate presentation pauses remain.
function nightTacticTwoResolve(playerIndex, done)
	local details=turnOrder[playerIndex]
	if details==nil then if done~=nil then done(0) end return end
	local seatPos=details.seatPos
	local discardZone=getObjectFromGUID(deedDeckDiscardZones[seatPos])
	local deedZone=getObjectFromGUID(deedDeckZones[seatPos])
	if discardZone==nil or deedZone==nil then if done~=nil then done(0) end return end

	local discards=nil
	for _, obj in pairs(discardZone.getObjects()) do
		if obj.type=="Deck" or obj.type=="Card" then discards=obj break end
	end
	if discards==nil then if done~=nil then done(0) end return end

	local returnCount=discards.type=="Deck" and math.min(3,discards.getQuantity()) or 1
	if returnCount<1 then if done~=nil then done(0) end return end

	if discards.type=="Deck" then discards.shuffle() end
	local tactic=getObjectFromGUID("f6ad01")
	if tactic~=nil and tactic.is_face_down==false then tactic.flip() end

	local deckPos=deedZone.getPosition()
	local returnTarget={deckPos[1],2.40,deckPos[3]}

	local function finish(returned)
		turnOrder[playerIndex].deedCount=readDeedPileCardCount(seatPos)
		scheduleDeedPileDescriptionRefresh(seatPos,"deed")
		scheduleDeedPileDescriptionRefresh(seatPos,"discard")
		scheduleEndRoundDeedStateRefresh(seatPos)
		if done~=nil then done(returned) end
	end

	--Pause after the visible shuffle/tactic flip, then launch every returned card together.
	safeWaitTime("PlayerBoard.CardFlow",function()
		local pile=nil
		for _, obj in pairs(discardZone.getObjects()) do
			if obj.type=="Deck" or obj.type=="Card" then pile=obj break end
		end
		if pile==nil then finish(0) return end

		local returned=0
		if pile.type=="Card" then
			pile.setScale({1.5,1,1.5})
			pile.setRotationSmooth({0,180,180},false,false)
			pile.setPositionSmooth(returnTarget,false,false)
			returned=1
		else
			local quantity=pile.getQuantity()
			local drawCount=math.min(3,quantity)
			local deckTakes=drawCount
			local takeRemainder=drawCount==quantity
			if takeRemainder==true then deckTakes=math.max(0,drawCount-1) end

			local function moveRemainder()
				for _, remainder in pairs(discardZone.getObjects()) do
					if remainder.type=="Card" then
						remainder.setScale({1.5,1,1.5})
						remainder.setRotationSmooth({0,180,180})
						remainder.setPositionSmooth({returnTarget[1],returnTarget[2]+(deckTakes*0.08),returnTarget[3]})
						returned=returned+1
						break
					end
				end
			end

			for x=1, deckTakes do
				local params={
					position={returnTarget[1],returnTarget[2]+((x-1)*0.08),returnTarget[3]},
					rotation={0,180,180},
					smooth=true
				}
				--When this take collapses the discard Deck to its last Card, move that remainder
				--from the take callback instead of adding another timed step.
				if takeRemainder==true and x==deckTakes then params.callback_function=moveRemainder end
				local card=safeTakeObject("PlayerBoard.CardFlow",pile,params)
				if card~=nil then
					card.setScale({1.5,1,1.5})
					returned=returned+1
				end
			end
		end

		--One pause for the whole refill animation. After that pause, wait only for the rebuilt
		--Deed pile as a whole to contain every returned card; there are no per-card movement waits.
		local function deedPileCount()
			local count=0
			for _, obj in pairs(deedZone.getObjects()) do
				if obj.type=="Card" then count=count+1
				elseif obj.type=="Deck" then count=count+obj.getQuantity() end
			end
			return count
		end
		safeWaitTime("PlayerBoard.CardFlow",function()
			local function resume()
				local readyCount=deedPileCount()
				finish(math.min(returnCount,readyCount))
			end
			if deedPileCount()>=returnCount then resume() return end
			safeWaitCondition("PlayerBoard.CardFlow",resume,function()
				return deedPileCount()>=returnCount
			end,2.5,function()
				local readyCount=deedPileCount()
				if readyCount<returnCount then
					log("Night Tactic 2 refill only registered "..tostring(readyCount).." of "..tostring(returnCount).." returned cards.")
				end
				finish(math.min(returnCount,readyCount))
			end)
		end,1.0)
	end,0.75)
end

--Shared destination/animation for Deed cards entering a player's hand.
--Night Tactic 6 uses this too so stored cards visibly join the hand exactly like a normal draw.
function deedHandDrawPosition(seatPos, drawIndex)
	local index=drawIndex or 0
	return {(seatPos*40)-105-(index*0.2), 4.59, -47.55}
end

function animateDeedCardToHand(card, seatPos, drawIndex)
	if card==nil then return end
	card.setScale({1.5, 1, 1.5})
	card.setPositionSmooth(deedHandDrawPosition(seatPos, drawIndex),false,false)
	card.setRotationSmooth({0, 180, 0},false,false)
end

--Draw cards from a deed deck into that positions hand
cardClaim=false
function drawUpTo(player, mouseButton, id)
	if mouseButton=="-1" then
		local playerPosition=turnOrder[gStates.turnNumber].seatPos
		if legalPlayerCheck(player.color, playerPosition)==true then
			if deedTransferBusy(playerPosition)==true then
				safeWaitCondition("PlayerBoard.CardFlow",function() drawUpTo(player,mouseButton,id) end,function() return deedTransferBusy(playerPosition)~=true end,10,function() drawUpTo(player,mouseButton,id) end)
				return
			end
			local meditationBonus=0
			if id=="DrawHand" and gStates.meditationDrawBonus~=nil then
				meditationBonus=gStates.meditationDrawBonus[gStates.turnNumber] or 0
				if meditationBonus>0 then
					gStates.meditationDrawBonus[gStates.turnNumber]=nil
					safeWaitFrames("PlayerBoard.CardFlow",function() mainUIUpdate("Meditation Draw Bonus Used") end, 1)
				end
			end
			local deedZoneGUID=deedDeckZones[playerPosition]
			local deedZone=deedZoneGUID~=nil and getObjectFromGUID(deedZoneGUID) or nil
			if deedZone==nil then
				log("drawUpTo missing Deed Deck zone for seat "..tostring(playerPosition))
				safeBroadcastToColor("{en}Could not find your Deed Deck area. Draw to your hand manually and include the save with any bug report.{it}Area del mazzo Gesta non trovata. Pesca manualmente in mano e allega il salvataggio alla segnalazione del problema.{ru}Область колоды деяний не найдена. Возьмите карты в руку вручную и приложите сохранение к отчёту об ошибке.{zh-tw}找不到你的行動牌庫區域。請手動抽牌，回報錯誤時附上存檔。{zh-cn}找不到你的行动牌库区域。请手动抽牌，报告错误时附上存档。{ko}행동 덱 영역을 찾을 수 없습니다. 수동으로 카드를 뽑고 오류 보고 시 저장 파일을 첨부하십시오.{es}No se encontró la zona de tu mazo de Gesta. Roba manualmente e incluye la partida guardada al informar del error.{fr}Zone du deck d'Actions introuvable. Piochez manuellement et joignez la sauvegarde au rapport d'erreur.{pt-br}Área do baralho de Façanhas não encontrada. Compre manualmente e inclua o arquivo salvo no relato do erro.{de}Dein Handlungsdeckbereich wurde nicht gefunden. Ziehe manuell und füge dem Fehlerbericht den Spielstand bei.",player.color,warningColor)
				return
			end
			local deedDeck=nil
			for _, possibleDeck in pairs(deedZone.getObjects()) do
				if possibleDeck.type=="Deck" or possibleDeck.type=="Card" then deedDeck=possibleDeck break end
			end
			--Quick Witted is already physically in Coral's Deed Deck; when it is the final card it resolves as a normal single-card Deed Deck.
			if deedDeck~=nil or (id=="DrawHand" and turnOrder[gStates.turnNumber].tactic==2 and gStates.dayRound==false and gStates.tacticTwoState~="Used" and turnOrder[gStates.turnNumber].mage~=gStates.positionMageKnight[5]) then
				local cardsInHand=0
				local loreBonus=id=="DrawHand" and gStates.mountainLoreDrawBonus
					and (gStates.mountainLoreDrawBonus[playerPosition] or 0) or 0
				local handSize=turnOrder[gStates.turnNumber].hand+turnOrder[gStates.turnNumber].handBonus+gStates.tactic4HandBonus+meditationBonus+loreBonus
				if id=="DrawHand" then
					for _, possibleCards in pairs(getObjectFromGUID(handZones[playerPosition]).getObjects()) do if possibleCards.type=="Card" then cardsInHand=cardsInHand+1 end end
				else--Draw one
					cardsInHand=handSize-1
				end
				local drawNeeded=coralDrawExactCount or (handSize-cardsInHand)
				if drawNeeded>0 then
					local turnAffected=gStates.turnNumber
					--While normal Deed cards remain, Coral may replace any individual card draw with Quick Witted.
					if coralDrawBypass==false and deedDeck~=nil and coralQuickWittedSetAside(turnAffected)~=nil then
						showCoralDrawChoice(turnAffected, drawNeeded, id)
						return
					end
					local function drawCardstoHand()
						-- Consume Mountain Lore only when actual cards are drawn.
						-- In particular, Coral's pending choice must not consume it
						-- before the resumed draw, and an empty deck preserves it.
						if id=="DrawHand" and deedDeck~=nil and loreBonus>0 then
							gStates.mountainLoreDrawBonus[playerPosition]=nil
						end
						local excess=drawNeeded
						local deckPos={-74.19+(40*(turnOrder[turnAffected].seatPos-1)), 1.50, -43.16}
						if deedDeck~=nil then
							if deedDeck.type=="Deck" then
								-- Recover the normal deck size before any extracted card inherits it.
								deedDeck.setScale({1.5,1,1.5})
								local deckQuantity=deedDeck.getQuantity()
								local drawNow=math.min(drawNeeded, deckQuantity)
								excess=drawNeeded-drawNow
								local deckTakes=drawNow
								local takeRemainder=drawNow==deckQuantity
								if takeRemainder==true then deckTakes=math.max(0,deckQuantity-1) end
								for x=1, deckTakes do
									local drawn=deedDeck.takeObject({position=deedHandDrawPosition(playerPosition,x), rotation={0, 180, 0}, smooth=true})
									if drawn~=nil then
										drawn.setScale({1.5,1,1.5})
										turnOrder[turnAffected].deedCount=math.max(0,(turnOrder[turnAffected].deedCount or 0)-1)
									end
								end
								if takeRemainder==true then
									safeWaitFrames("PlayerBoard.CardFlow",function()
										local deedZone=getObjectFromGUID(deedDeckZones[turnOrder[turnAffected].seatPos])
										if deedZone==nil then return end
										for _, remainder in pairs(deedZone.getObjects()) do
											if remainder.type=="Card" then
												animateDeedCardToHand(remainder,playerPosition,drawNow)
												turnOrder[turnAffected].deedCount=math.max(0,(turnOrder[turnAffected].deedCount or 0)-1)
												break
											end
										end
										coralScheduleDeedRefresh(turnOrder[turnAffected].seatPos, 3)
									end, 2)
								end
							else
								excess=drawNeeded-1
								animateDeedCardToHand(deedDeck,playerPosition,0)
								turnOrder[turnAffected].deedCount=math.max(0,(turnOrder[turnAffected].deedCount or 0)-1)
							end
							coralScheduleDeedRefresh(turnOrder[turnAffected].seatPos, 4)
						end
						cardClaim=false
						safeWaitFrames("PlayerBoard.CardFlow",function()
							--Long Night may interrupt drawing as soon as the Deed deck becomes empty. Mark it
							--used before the visible refill starts so its manual button cannot race this resolver.
							if id=="DrawHand" and excess>0 and turnOrder[turnAffected].tactic==2 and gStates.dayRound==false and gStates.tacticTwoState~="Used" and turnOrder[turnAffected].mage~=gStates.positionMageKnight[5] then
								gStates.tacticTwoState="Used"
								mainUIUpdate("Night Tactic 2 Resolving")
									nightTacticTwoResolve(turnAffected,function(returned)
									if returned<1 then
										gStates.tacticTwoState="notUsed"
										mainUIUpdate("Night Tactic 2 Unused")
										return
									end
									broadcastToAll("{en}Night Tactic Two was used to refill the Deed Deck with up to 3 random discards{it}Tattica Notte Due usata per rifornire il mazzo Gesta con fino a 3 scarti casuali{ru}Ночная Тактика 2 была использована, чтобы вернуть до 3 случайных карт из сброса в Колоду деяний{zh-tw}夜間戰術 2 已用最多 3 張隨機棄牌補充行動牌庫{zh-cn}夜间战术 2 已用最多 3 张随机弃牌补充行动牌库{ko}밤 전략 2로 버린 카드 중 무작위로 최대 3장을 행동 덱에 되돌렸습니다{es}La Táctica Nocturna 2 se usó para devolver hasta 3 descartes aleatorios al mazo de Proezas{fr}La Tactique de Nuit 2 a remis jusqu'à 3 défausses aléatoires dans le paquet d'Actions{pt-br}A Tática Noturna 2 devolveu até 3 descartes aleatórios ao Baralho de Façanhas{de}Nachttaktik 2 hat bis zu 3 zufällige Ablagekarten in das Handlungskartendeck zurückgelegt", positionToColor(turnAffected))
									mainUIUpdate("Night Tactic 2 Used")
									--The refill pause has finished; resume the interrupted player's exact remaining draw.
									drawExactDeedCards(turnAffected, excess, "DrawHand")
								end)
							end
						end, 2)
					end
					if cardClaim==true then safeWaitTime("PlayerBoard.CardFlow",function() drawCardstoHand() end, 1.5) else drawCardstoHand() end--make sure the card has entered the deck
				end
		    end
		end
	end
end

--True once there is no real Coral player, or Quick Witted is physically back in Coral's Deed Deck.
function coralQuickWittedReadyForDraw()
	for _, playerDetails in pairs(turnOrder) do
		if playerDetails.mage=="Coral" and playerDetails.mage~=gStates.positionMageKnight[5] and playerDetails.dropoutState==nil then
			local deedZone=getObjectFromGUID(deedDeckZones[playerDetails.seatPos])
			if deedZone==nil then return false end
			for _, obj in pairs(deedZone.getObjects()) do
				if obj.type=="Card" and obj.guid==GUID.card.quickWitted then return true end
				if obj.type=="Deck" then for _, cardData in pairs(obj.getObjects()) do if cardData.guid==GUID.card.quickWitted then return true end end end
			end
			return false
		end
	end
	return true
end

--Starting Deed Decks are taken from bags and shuffled asynchronously. Deal only after every active
--Mage Knight's complete Deed pile is registered in its scripting zone and has finished moving.
function startingDeedDecksReadyForDraw()
	for playerIndex, playerDetails in ipairs(turnOrder) do
		if playerDetails.mage~=gStates.positionMageKnight[5] and playerDropoutInactive(playerIndex)==false then
			local deedZone=getObjectFromGUID(deedDeckZones[playerDetails.seatPos])
			if deedZone==nil then return false end
			local deedPileFound=false
			for _, obj in pairs(deedZone.getObjects()) do
				if obj.type=="Deck" or obj.type=="Card" then
					deedPileFound=true
					if obj.resting~=true then return false end
				end
			end
			if deedPileFound==false then return false end
		end
	end
	return true
end

--Replace the old four-second setup cushion with actual Deck readiness. Coral preparation runs once
--after all Deed Decks exist; the timeout retains a final fallback if TTS never reports a settled state.
function dealStartingHandsWhenReady()
	local coralPrepared=false
	local function finishStartingHandsDeal()
		dealAllHands()
		--Give the dealt cards a few frames to leave their Deck objects before automatic rewind snapshots resume.
		safeWaitFrames("PlayerBoard.CardFlow",function() rewindTransactionFinish("Game setup") end,15)
	end
	safeWaitCondition("PlayerBoard.CardFlow",finishStartingHandsDeal, function()
		if startingDeedDecksReadyForDraw()==false then return false end
		if coralPrepared==false then
			coralPrepared=true
			coralSetAsideQuickWitted()
			return false
		end
		return coralQuickWittedReadyForDraw()
	end, 10, function()
		coralSetAsideQuickWitted()
		safeWaitFrames("PlayerBoard.CardFlow",finishStartingHandsDeal, 5)
	end)
end

--Meditation / Trance card smarts. Actual casting payment determines the available side.
meditationTranceCardGUID="2eb8d0"
local function meditationPlayerIndex(card)
	if card==nil then return nil end
	for playerIndex, details in pairs(turnOrder) do
		local area=details.seatPos~=nil and getObjectFromGUID(playerPlayAreas[details.seatPos]) or nil
		if area~=nil then for _, obj in pairs(area.getObjects()) do if obj.guid==card.guid then return playerIndex end end end
	end
	return nil
end

local function meditationCastSide(playerIndex,card)
    if playerIndex==nil or card==nil or not cardEffectIsVertical(card) then return false,false end
    return resourceCardsBrowserSpellValid(turnOrder[playerIndex].seatPos,card.guid)
end

local function meditationDiscardSnapshot(playerIndex)
	local cards={}
	local zone=turnOrder[playerIndex]~=nil and getObjectFromGUID(deedDeckDiscardZones[turnOrder[playerIndex].seatPos]) or nil
	if zone==nil then return cards end
	for _, obj in pairs(zone.getObjects()) do
		if obj.type=="Card" then cards[obj.guid]=true
		elseif obj.type=="Deck" then for _, data in pairs(obj.getObjects()) do cards[data.guid]=true end end
	end
	return cards
end

local function meditationCardCount(cards)
	local count=0
	for _, _ in pairs(cards or {}) do count=count+1 end
	return count
end
--Card-effect controls are only shown while the card is face up and essentially
--vertical. Read the actual card orientation rather than inferring from Q/E keys;
--the 10-degree tolerance is below TTS's normal 15-degree rotation step.
function cardEffectIsVertical(card)
	if card==nil or card.is_face_down==true then return false end
	local rotation=card.getRotation()
	local y=((rotation~=nil and rotation[2]) or 0)%180
	return math.min(y,180-y)<=10
end

-- Permanently removed deeds no longer belong to any player's deck.
-- Hand/offer entry already establishes ownership for a deliberately
-- recovered card. Time Bending's temporary storage must retain ownership.
function deedInventoryForgetCard(guid)
    for _,player in pairs(turnOrder or {}) do
        local inventory=player.deadDeckInventory or {}
        for index=#inventory,1,-1 do
            if inventory[index]==guid then table.remove(inventory,index) end
        end
    end
end

-- Wounds come from an infinite bag. Permanent removal is destruction,
-- not a transfer to Trash. This helper is deliberately not a Heal-point
-- spender: the caller owns eligibility, timing and the reason for removal.
function deedRemoveWoundCard(card)
    if card==nil or card.type~="Card" or card.getGMNotes()~="Wound" then return false end
    local guid=card.guid
    if playAreaScaleForgetObject~=nil then playAreaScaleForgetObject(card) end
    card.destruct()
    deedInventoryForgetCard(guid)
    return true
end

--End-turn card cleanup belongs with deed/card flow rather than Combat. Return the current
--discard destination because the first loose card becomes the physical discard pile.
function cleanupPlayedCardAtEndTurn(card, playerIndex, cardDestination, intermediate)
	if card==nil or card.type~="Card" or turnOrder[playerIndex]==nil then return cardDestination,"retained","invalid" end
	-- Offer previews/loans remain owned by their browser, not the player's
	-- deed deck. The browser returns them during turn cleanup.
	if (trainingOfferReservedCard~=nil and trainingOfferReservedCard(card.guid))
		or (magicTalentReservedCard~=nil and magicTalentReservedCard(card.guid)) then return cardDestination,"retained","offerReserved" end
	local keepInPlay=false
	-- The decision belongs to the card state/link resolver, not its red X.
	local throwReason=resourceCardsThrowAwayReason(card)
	local linkedThrown=throwReason=="maximalEffect" or throwReason=="ritualAttack"

	--Banner cards remain attached/available for their own banner handling.
	if gameCards[card.guid]~=nil and gameCards[card.guid].full~=nil then
		gStates.bannercard[card.guid]="played"
		keepInPlay=true
	end

	--Steady Tempo stays in the play area while its explicit end-turn choice is unresolved.
	if throwReason==nil and isSteadyTempoGUID~=nil
		and isSteadyTempoGUID(card.guid)==true and cardEffectIsVertical(card)==true then
		keepInPlay=true
		gStates.turnForfeited=false
		if card.is_face_down==false and not intermediate then steadyTempoPrepare(card, playerIndex) end
	end

	--Mysterious Box and Crystal Joy both have an unresolved end-turn choice while upright and
	--face up. A sideways Mysterious Box was used as a generic card and is discarded normally;
	--a face-down copy follows the normal thrown-away cleanup path.
	local boxBroken=card.guid=="085e69" and resourceCardsArtifactBroken~=nil
		and resourceCardsArtifactBroken(card.guid,card)
	local manualEndTurnCard=(card.guid=="085e69" or card.guid=="7ebe5e")
		and card.is_face_down==false and cardEffectIsVertical(card)==true
		and not boxBroken
	if manualEndTurnCard and not linkedThrown then
		keepInPlay=true gStates.turnForfeited=false
	end

	if isQuestCardObject(card) then keepInPlay=true gStates.turnForfeited=false end
	if keepInPlay==true and not linkedThrown then return cardDestination,"retained","deferredEffect" end

	gStates.turnForfeited=false
	local trash=getObjectFromGUID(trashCan)
	local thrownWound=throwReason~=nil and card.getGMNotes~=nil and card.getGMNotes()=="Wound"
	-- Do not clear a saved THROW decision or its marker when the physical
	-- destination is missing. Leave the card available for manual recovery.
	if throwReason~=nil and not thrownWound and trash==nil then
		log("Unable to throw away card "..card.guid..": Trash chest missing.")
		return cardDestination,"retained","missingTrash"
	end
	local data=gameCards[card.guid]
	local playableArtifact=data~=nil and data.cardType=="Artifact" and data.full==nil
	-- A new play must start with no Golden Grail Heal-spend confirmation.
	if data~=nil and data.resourceKey=="artifactGoldenGrail"
		and gStates~=nil and gStates.artifactGrailHealingUsed~=nil then
		gStates.artifactGrailHealingUsed[card.guid]=nil
	end
	-- Clear even an explicit false toggle; each subsequent play is a new choice.
	if playableArtifact and resourceCardsArtifactBreakClear~=nil then
		resourceCardsArtifactBreakClear(card.guid)
	end
	-- Artifacts, linked Actions and manually face-down cards all share this
	-- verdict. Ordinary discard-payment links never enter the throw-away path.
	-- Thrown Wounds are deleted: the source Wound bag is infinite.
	if throwReason~=nil then
		if resourceCardsMaximalEffectMark~=nil then
			resourceCardsMaximalEffectMark(card,false)
		end
		local guid=card.guid
		if thrownWound then
			deedRemoveWoundCard(card)
		else
			if playAreaScaleForgetObject~=nil then playAreaScaleForgetObject(card) end
			card.setScale({1.5,1,1.5})
			trash.putObject(card)
			deedInventoryForgetCard(guid)
		end
		return cardDestination,"removed","throwAway"
	end

	for _, ownedGUID in ipairs(turnOrder[playerIndex].deadDeckInventory or {}) do
		if card.guid==ownedGUID then
			-- Time Bending returns cards only at the genuine turn boundary.
			if intermediate and gStates.timeBending=="Started" and playerIndex==gStates.realTurn then
				return cardDestination,"retained","timeBending"
			end
			-- Cards may be temporarily shrunk on the play mat. Remove that scale
			-- record before setting the fixed discard/hand size so a delayed zone
			-- exit cannot apply the old multiplier in reverse.
			if playAreaScaleForgetObject~=nil then playAreaScaleForgetObject(card) end
			card.setScale({1.5,1,1.5})
			if gStates.timeBending=="Started" and playerIndex==gStates.realTurn then
				if card.guid==(gStates.timeBendingRemovedGUID or timeBendingGUID) then
					gStates.timeBendingRemovedSeat=turnOrder[playerIndex].seatPos
					if trash~=nil then trash.putObject(card) end
					broadcastToAll("{en}Time Bend Left Play{it}Distorsione Temporale ha Lasciato il Gioco{ru}«Изгиб времени» покинул игру{zh-tw}「時間彎曲」離開遊戲區{zh-cn}“时间弯曲”离开游戏区{ko}시간 왜곡이 플레이 영역을 떠났습니다{es}Curvatura Temporal salió del juego{fr}Courbure du Temps a quitté le jeu{pt-br}Dobra Temporal saiu de jogo{de}Zeitkrümmung hat das Spiel verlassen", positionToColor(playerIndex))
				else
					card.setRotation({0.0,180.0,0.0})
					card.setPosition({(turnOrder[playerIndex].seatPos*40)-100,4,-48.40})
				end
			elseif cardDestination==nil then
				card.setRotation({0.0,180.0,0.0})
				card.setPosition({(turnOrder[playerIndex].seatPos*40)-110.54,1.12,-43.20})
				cardDestination=card
			else
				-- An already-shrunken discard Card/Deck must not seed the new pile.
				cardDestination.setScale({1.5,1,1.5})
				local cardPos=card.getPosition()
				card.setPosition({cardPos[1],1.9,cardPos[3]})
				cardDestination=playAreaCleanup.merge(cardDestination,card,turnOrder[playerIndex].seatPos)
			end
			return cardDestination,"removed","discard"
		end
	end
	return cardDestination,"retained","notInDeedInventory"
end

local MEDITATION_BUTTON_SUFFIXES={"meditationTop","meditationBot","tranceTop","tranceBot"}
local function meditationRemoveButtons(card)
	if card~=nil then objectUIRemoveSuffixes(card,MEDITATION_BUTTON_SUFFIXES) end
end

local function meditationAddButtons(card, tranceReady)
	if card==nil then return end
	if cardEffectIsVertical(card)==false then meditationRemoveButtons(card) return end
	--Replace only our two controls, preserving any unrelated object UI on the card.
	local xml=objectUIWithoutSuffixes(card,MEDITATION_BUTTON_SUFFIXES)
	if tranceReady==true then
		xml[#xml+1]=createClaimButton(card.guid, "tranceTop") xml[#xml+1]=createClaimButton(card.guid, "tranceBot")
	else
		xml[#xml+1]=createClaimButton(card.guid, "meditationTop") xml[#xml+1]=createClaimButton(card.guid, "meditationBot")
	end
	if not resourceObjectUiSameXML(resourceObjectUiXmlTable(card.UI),xml) then resourceObjectUiSetTable(card.UI,xml) end
end

local function meditationNewState(playerIndex)
	local discard=meditationDiscardSnapshot(playerIndex)
	local required=math.min(2, meditationCardCount(discard))
	return {player=playerIndex, mode="waiting", discard=discard, required=required, accepted={}, acceptedSet={}, resolved=false}
end

function resetMeditationTranceState()
	local card=getObjectFromGUID(meditationTranceCardGUID)
	if card~=nil then meditationRemoveButtons(card) end
	gStates.meditationTranceState=nil
end

function refreshMeditationTrance()
	local card=getObjectFromGUID(meditationTranceCardGUID)
	if card==nil then return end
	local playerIndex=meditationPlayerIndex(card)
	--Picking the card up can briefly move it outside the player zone. Hide its controls,
	--but keep the resolved/unresolved state until the next turn explicitly resets it.
	if playerIndex==nil or cardEffectIsVertical(card)==false then meditationRemoveButtons(card) return end
	local paid,strong=meditationCastSide(playerIndex,card)
    if not paid then meditationRemoveButtons(card) return end
	local state=gStates.meditationTranceState
	if state==nil or state.player~=playerIndex then gStates.meditationTranceState=meditationNewState(playerIndex) state=gStates.meditationTranceState end
	if state.resolved==true then meditationRemoveButtons(card) return end
    if strong then
        state.mode="trance"
        if #state.accepted>=(state.required or 2) then meditationAddButtons(card,true) else meditationRemoveButtons(card) end
    elseif #state.accepted==0 then
        state.mode="waiting"
        meditationAddButtons(card,false)
    else
        -- Do not turn already chosen Trance cards into a random basic cast.
        meditationRemoveButtons(card)
    end
end

-- The shared payment-change path also runs when the Resource Tracker is closed.
local meditationPaymentSerial=0
function meditationPaymentChanged(movedGUID,seatPos)
    if gStates==nil or gStates.firstStarted~=true then return end
    local player=turnOrder~=nil and turnOrder[gStates.turnNumber] or nil
    if player==nil or player.endCalled==true or (seatPos~=nil and seatPos~=player.seatPos) then return end
    local card=getObjectFromGUID(meditationTranceCardGUID)
    if card==nil or (gStates.meditationTranceState==nil
        and not objectGUIDInZone(card.guid,playerPlayAreas[player.seatPos])) then return end
    meditationPaymentSerial=meditationPaymentSerial+1
    local serial=meditationPaymentSerial
    safeWaitFrames("PlayerBoard.CardFlow",function()
        if serial~=meditationPaymentSerial then return end
        safeWaitCondition("PlayerBoard.CardFlow",function()
            if serial==meditationPaymentSerial and not player.endCalled
                and turnOrder[gStates.turnNumber]==player then refreshMeditationTrance() end
        end,function()
            if serial~=meditationPaymentSerial then return true end
            local moved=movedGUID~=nil and getObjectFromGUID(movedGUID) or nil
            return moved==nil or ((moved.held_by_color==nil or moved.held_by_color=="")
                and not moved.isSmoothMoving() and (moved.type=="Dice" or moved.resting==true))
        end,8)
    end,3)
end

local function meditationContainerIsDeedDeck(container, playerIndex)
	if container==nil or turnOrder[playerIndex]==nil then return false end
	local zone=getObjectFromGUID(deedDeckZones[turnOrder[playerIndex].seatPos])
	if zone==nil then return false end
	for _, obj in pairs(zone.getObjects()) do if obj.guid==container.guid then return true end end
	local a,b=container.getPosition(),zone.getPosition()
	return ((a[1]-b[1])^2)+((a[3]-b[3])^2)<6.25
end

local function meditationAcceptTranceCard(cardGUID)
	local state=gStates.meditationTranceState
	if state==nil or state.resolved==true or #state.accepted>=(state.required or 2) or state.discard==nil or state.discard[cardGUID]~=true or (state.acceptedSet~=nil and state.acceptedSet[cardGUID]==true) then return false end
	local paid,strong=meditationCastSide(state.player,getObjectFromGUID(meditationTranceCardGUID))
	if not paid or not strong or (state.required or 0)<1 then return false end
	if state.acceptedSet==nil then state.acceptedSet={} end
	state.mode="trance" state.accepted[#state.accepted+1]=cardGUID state.acceptedSet[cardGUID]=true
	broadcastToAll(joinLang({"{en}Trance Card Accepted ({it}Carta Trance Accettata ({ru}Карта Транса принята ({zh-tw}已接受入定卡（{zh-cn}已接受入定卡（{ko}트랜스 카드 승인 ({es}Carta de Trance aceptada ({fr}Carte de Transe acceptée ({pt-br}Carta de Transe aceita ({de}Trance-Karte akzeptiert (",#state.accepted,"/",state.required,")"}), positionToColor(state.player))
	safeWaitFrames("PlayerBoard.CardFlow",function() refreshMeditationTrance() end, 2)
	return true
end

function meditationTranceContainerEnter(container, obj)
	if obj==nil then return end
	if obj.guid==meditationTranceCardGUID then meditationRemoveButtons(obj) gStates.meditationTranceState=nil return end
	local state=gStates.meditationTranceState
	if state~=nil and state.resolved~=true and meditationContainerIsDeedDeck(container, state.player)==true then meditationAcceptTranceCard(obj.guid) end
end

function meditationTranceCheckLooseCard(cardGUID)
	local state=gStates.meditationTranceState
	if state==nil or state.resolved==true or state.discard==nil or state.discard[cardGUID]~=true then return end
	local card=getObjectFromGUID(cardGUID)
	if card==nil or turnOrder[state.player]==nil then return end
	local zone=getObjectFromGUID(deedDeckZones[turnOrder[state.player].seatPos])
	if zone==nil then return end
	for _, obj in pairs(zone.getObjects()) do if obj.guid==cardGUID then meditationAcceptTranceCard(cardGUID) return end end
end

local function meditationTakeCard(zone, cardGUID, position, callback)
	if zone==nil then return false end
	for _, pile in pairs(zone.getObjects()) do
		if pile.type=="Card" and pile.guid==cardGUID then pile.setPosition(position) pile.setRotation({0,180,0}) callback(pile) return true end
		if pile.type=="Deck" then
			for _, data in pairs(pile.getObjects()) do
				if data.guid==cardGUID then safeTakeObject("PlayerBoard.CardFlow",pile,{guid=cardGUID, position=position, rotation={0,180,0}, smooth=false, callback_function=callback}) return true end
			end
		end
	end
	return false
end

local function meditationInsertDeedCard(playerIndex, card, destination, callback)
	local zone=turnOrder[playerIndex]~=nil and getObjectFromGUID(deedDeckZones[turnOrder[playerIndex].seatPos]) or nil
	if zone==nil or card==nil then if callback~=nil then callback(false) end return end
	local pile=nil
	for _, obj in pairs(zone.getObjects()) do if obj.guid~=card.guid then if obj.type=="Deck" then pile=obj break elseif obj.type=="Card" then pile=obj end end end
	if pile==nil then
		local pos=zone.getPosition()
		if pos==nil then if callback~=nil then callback(false) end return end
		card.setRotation({0,180,180}) card.setPosition({pos[1],1.50,pos[3]})
		safeWaitFrames("PlayerBoard.CardFlow",function() if callback~=nil then callback(true) end end, 2) return
	end
	local pos=pile.getPosition()
	if pos==nil then if callback~=nil then callback(false) end return end
	if pile.type=="Deck" then
		card.setScale({1.5,1,1.5}) card.setRotation(pile.getRotation()) card.setPosition({pos[1]+3,pos[2]+(destination=="top" and 0.5 or -0.5),pos[3]})
		safeWaitFrames("PlayerBoard.CardFlow",function() if pile~=nil and not pile.isDestroyed() and card~=nil and not card.isDestroyed() then pile.putObject(card) end safeWaitFrames("PlayerBoard.CardFlow",function() if callback~=nil then callback(true) end end, 1) end, 1)
	else
		local rotation=pile.getRotation() card.setScale({1.5,1,1.5}) card.setRotation(rotation)
		if destination=="top" then card.setPosition({pos[1],pos[2]+0.28,pos[3]}) else pile.setPosition({pos[1],pos[2]+0.28,pos[3]}) card.setPosition({pos[1],pos[2],pos[3]}) end
		safeWaitFrames("PlayerBoard.CardFlow",function() if callback~=nil then callback(true) end end, 4)
	end
end

local function meditationMoveCards(playerIndex, sourceType, cardGUIDs, destination, done)
	local moved=0
	local function moveNext(index)
		if index>#cardGUIDs then if done~=nil then done(moved) end return end
		local sourceZone=getObjectFromGUID((sourceType=="discard" and deedDeckDiscardZones or deedDeckZones)[turnOrder[playerIndex].seatPos])
		local deckZone=getObjectFromGUID(deedDeckZones[turnOrder[playerIndex].seatPos])
		local deckPos=deckZone~=nil and deckZone.getPosition() or {turnOrder[playerIndex].seatPos*40-114,1.5,-43}
		local staging={deckPos[1]+4,3.0,deckPos[3]}
		local found=meditationTakeCard(sourceZone, cardGUIDs[index], staging, function(card)
			meditationInsertDeedCard(playerIndex, card, destination, function(success) if success==true then moved=moved+1 end safeWaitFrames("PlayerBoard.CardFlow",function() moveNext(index+1) end, 2) end)
		end)
		if found==false then safeWaitFrames("PlayerBoard.CardFlow",function() moveNext(index+1) end, 1) end
	end
	moveNext(1)
end

local function meditationGrantDrawBonus(playerIndex)
	if gStates.meditationDrawBonus==nil then gStates.meditationDrawBonus={} end
	gStates.meditationDrawBonus[playerIndex]=2
	if playerIndex==gStates.turnNumber then safeWaitFrames("PlayerBoard.CardFlow",function() if gStates.turnNumber==playerIndex then mainUIUpdate("Meditation Draw Bonus") end end, 1) end
end

local function meditationFinish(playerIndex, destination, moved, expected, name)
	turnOrder[playerIndex].deedCount=(turnOrder[playerIndex].deedCount or 0)+moved
	if moved~=expected then
		local effect=name=="Trance" and "{en}Trance{it}Trance{ru}Транс{zh-tw}入定{zh-cn}入定{ko}트랜스{es}Trance{fr}Transe{pt-br}Transe{de}Trance" or "{en}Meditation{it}Meditazione{ru}Медитация{zh-tw}冥想{zh-cn}冥想{ko}명상{es}Meditación{fr}Méditation{pt-br}Meditação{de}Meditation"
		broadcastToAll(joinLang({effect,"{en} could not find all selected discard cards.{it} non ha trovato tutte le carte scartate selezionate.{ru}: не удалось найти все выбранные карты сброса.{zh-tw}：找不到所有選定的棄牌。{zh-cn}：找不到所有选定的弃牌。{ko}: 선택한 버린 카드를 모두 찾지 못했습니다.{es}: no se pudieron encontrar todas las cartas de descarte seleccionadas.{fr} : impossible de trouver toutes les cartes de défausse sélectionnées.{pt-br}: não foi possível encontrar todas as cartas de descarte selecionadas.{de}: Nicht alle ausgewählten Ablagekarten konnten gefunden werden."}), positionToColor(playerIndex))
	end
	if destination=="bottom" and moved>0 and turnOrder[playerIndex].mage=="Coral" then safeWaitFrames("PlayerBoard.CardFlow",function() coralSetAsideQuickWitted() end, 8) end
end

local function meditationResolve(destination, buttonPlayerColor)
	local card=getObjectFromGUID(meditationTranceCardGUID)
	local playerIndex=meditationPlayerIndex(card)
	if card==nil or playerIndex==nil or cardEffectIsVertical(card)==false
		or legalPlayerCheck(buttonPlayerColor, turnOrder[playerIndex].seatPos)~=true then return end
	local state=gStates.meditationTranceState
	if state==nil or state.player~=playerIndex then refreshMeditationTrance() state=gStates.meditationTranceState end
	if state==nil or state.resolved==true then return end
    local paid,strong=meditationCastSide(playerIndex,card)
    if not paid or (strong and state.mode~="trance")
        or (not strong and state.mode=="trance") then return end
	if state.mode=="trance" then
		local required=state.required or math.min(2,#state.accepted)
		if #state.accepted<required then broadcastToAll(joinLang({"{en}Trance: add {it}Trance: aggiungi prima altre {ru}Транс: сначала добавьте ещё {zh-tw}入定：請先從棄牌堆再加入 {zh-cn}入定：请先从弃牌堆再加入 {ko}트랜스: 먼저 버린 카드 더미에서 {es}Trance: añade primero {fr}Transe : ajoutez d'abord {pt-br}Transe: primeiro adicione {de}Trance: Lege zuerst noch ",required-#state.accepted,"{en} more chosen card(s) from your discard pile to your Deed deck first.{it} carte scelte dagli scarti al mazzo Gesta.{ru} выбранных карт из сброса в Колоду деяний.{zh-tw} 張選定的卡到行動牌庫。{zh-cn} 张选定的卡到行动牌库。{ko}장의 선택한 카드를 행동 덱에 추가하세요.{es} carta(s) elegida(s) de tu descarte a tu mazo de Proezas.{fr} carte(s) choisie(s) de votre défausse dans votre paquet d'Actions.{pt-br} carta(s) escolhida(s) do descarte ao seu Baralho de Façanhas.{de} ausgewählte Karte(n) aus deinem Ablagestapel in dein Handlungskartendeck."}), positionToColor(playerIndex)) return end
		state.resolved=true meditationRemoveButtons(card) meditationGrantDrawBonus(playerIndex)
		local selected={}
		for a=1, required do selected[#selected+1]=state.accepted[a] end
		meditationMoveCards(playerIndex, "deed", selected, destination, function(moved) meditationFinish(playerIndex, destination, moved, required, "Trance") end)
		return
	end
	local discard=meditationDiscardSnapshot(playerIndex)
	local choices={}
	for guid, _ in pairs(discard) do choices[#choices+1]=guid end
	local amount=math.min(2,#choices)
	local selected={}
	for a=1, amount do selected[#selected+1]=table.remove(choices,math.random(#choices)) end
	state.resolved=true meditationRemoveButtons(card) meditationGrantDrawBonus(playerIndex)
	if amount==0 then
		broadcastToAll(joinLang({"{en}Meditation: no discard cards to return. Draw +2 over hand limit still applies.{it}Meditazione: nessuna carta scartata da recuperare. Puoi comunque pescare fino a 2 carte oltre il limite di mano.{ru}Медитация: в сбросе нет карт для возврата. Добор +2 сверх лимита руки всё равно действует.{zh-tw}冥想：棄牌堆沒有可返回的卡。仍可比手牌上限多抽 2 張。{zh-cn}冥想：弃牌堆没有可返回的卡。仍可比手牌上限多抽 2 张。{ko}명상: 되돌릴 버린 카드가 없습니다. 손패 제한보다 +2장 더 뽑는 효과는 그대로 적용됩니다.{es}Meditación: no hay cartas de descarte que devolver. Aún puedes robar +2 por encima del límite de mano.{fr}Méditation : aucune carte de défausse à remettre. La pioche de +2 au-dessus de la limite de main s'applique quand même.{pt-br}Meditação: não há cartas de descarte para devolver. Comprar +2 acima do limite de mão ainda se aplica.{de}Meditation: Keine Ablagekarten zum Zurücklegen. +2 Karten über das Handlimit hinaus ziehen gilt trotzdem."}), positionToColor(playerIndex))
		return
	end
	meditationMoveCards(playerIndex, "discard", selected, destination, function(moved)
		meditationFinish(playerIndex, destination, moved, amount, "Meditation")
		if moved==amount then
			local destinationText=destination=="top" and "{en}top{it}cima{ru}верх{zh-tw}頂部{zh-cn}顶部{ko}맨 위{es}parte superior{fr}dessus{pt-br}topo{de}oberste Ende" or "{en}bottom{it}fondo{ru}низ{zh-tw}底部{zh-cn}底部{ko}맨 아래{es}parte inferior{fr}dessous{pt-br}fundo{de}unterste Ende"
			broadcastToAll(joinLang({"{en}Meditation returned {it}Meditazione ha rimesso {ru}Медитация вернула {zh-tw}冥想將 {zh-cn}冥想将 {ko}명상으로 무작위 버린 카드 {es}Meditación devolvió {fr}Méditation a remis {pt-br}Meditação devolveu {de}Meditation hat ",amount,"{en} random discard card(s) to the {it} carte scartate casuali in {ru} случайных карт из сброса в {zh-tw} 張隨機棄牌放回行動牌庫的{zh-cn} 张随机弃牌放回行动牌库的{ko}장을 행동 덱의 {es} carta(s) de descarte aleatoria(s) a la {fr} carte(s) de défausse aléatoire(s) sur le {pt-br} carta(s) de descarte aleatória(s) ao {de} zufällige Ablagekarte(n) an das ",destinationText,"{en} of the Deed deck.{it} al mazzo Gesta.{ru} Колоды деяний.{zh-tw}。{zh-cn}。{ko}에 되돌렸습니다.{es} del mazo de Proezas.{fr} du paquet d'Actions.{pt-br} do Baralho de Façanhas.{de} des Handlungskartendecks zurückgelegt."}), positionToColor(playerIndex))
		end
	end)
end

function meditationTranceTop(player, mouseButton, id) if mouseButton~="-3" then meditationResolve("top", player.color) end end

function meditationTranceBot(player, mouseButton, id) if mouseButton~="-3" then meditationResolve("bottom", player.color) end end

--Steady Tempo end-of-turn choice. The card deliberately remains in the play area
--during cleanup, then these small card-attached buttons decide where it goes.
local steadyTempoGUIDs={ ["1f362f"]=true, ["6e506a"]=true }
function isSteadyTempoGUID(guid) return guid~=nil and steadyTempoGUIDs[guid]==true end
function steadyTempoPendingForSeat(seatPos)
	if seatPos==nil or gStates.steadyTempoPending==nil then return false end
	for _, pendingSeat in pairs(gStates.steadyTempoPending) do if pendingSeat==seatPos then return true end end
	return false
end

function steadyTempoUpdateRewardGate(seatPos)
	if seatPos==nil or gStates.preEndTurn~=true or turnOrder[gStates.turnNumber]==nil or turnOrder[gStates.turnNumber].seatPos~=seatPos then return end
	--Only asynchronous cleanup physically disables Rewards Claimed. Steady Tempo is a normal
	--Rewards Claimed soft lock: the button stays clickable, explains the problem, and times out.
	local blocked=rewardClaimDelayActive==true
	UI.setAttribute("PreEndTurn", "interactable", blocked and "false" or "true")
	UI.setAttribute("PreEndTurnImage", "image", blocked and "Sliced Button/Button New Deactive" or "Sliced Button/Button New Active")
end

local STEADY_TEMPO_BUTTON_SUFFIXES={"steadyTempoDiscard","steadyTempoBot","steadyTempoTop"}

local function steadyTempoPoweredForPlacement(card,seatPos)
	local snapshot=gStates.steadyTempoCleanupPower
	if snapshot~=nil and snapshot[card.guid]~=nil then return snapshot[card.guid] end
	return resourceCardsSteadyTempoPowered~=nil
		and resourceCardsSteadyTempoPowered(seatPos,card.guid)==true
end

-- Store the played side before end-turn cleanup removes spent mana. The
-- unresolved choice remains authoritative through save/load at Rewards Claimed.
function steadyTempoFreezePowerForSeat(seatPos)
	if gStates.steadyTempoPending==nil or seatPos==nil then return end
	gStates.steadyTempoCleanupPower=gStates.steadyTempoCleanupPower or {}
	local changed=false
	for guid,pendingSeat in pairs(gStates.steadyTempoPending) do
		if pendingSeat==seatPos then
			local card=getObjectFromGUID(guid)
			if card~=nil then
				gStates.steadyTempoCleanupPower[guid]=steadyTempoPoweredForPlacement(card,seatPos)
				changed=true
			end
		end
	end
	if changed then steadyTempoRefreshAll() end
end

function steadyTempoRemoveButtons(card)
	if card~=nil then objectUIRemoveSuffixes(card,STEADY_TEMPO_BUTTON_SUFFIXES) end
end

local function steadyTempoHasDeedPile(playerIndex)
	local details=turnOrder[playerIndex]
	local zone=details~=nil and getObjectFromGUID(deedDeckZones[details.seatPos]) or nil
	if zone==nil then return false end
	for _, obj in pairs(zone.getObjects()) do if obj.type=="Deck" or obj.type=="Card" then return true end end
	return false
end

local function steadyTempoCardInPlayArea(card, seatPos)
	local zone=card~=nil and getObjectFromGUID(playerPlayAreas[seatPos]) or nil
	if zone==nil then return false end
	for _, obj in pairs(zone.getObjects()) do if obj.guid==card.guid then return true end end
	return false
end

local function steadyTempoAddButtons(card, playerIndex)
	if card==nil or turnOrder[playerIndex]==nil then return end
	if cardEffectIsVertical(card)==false then steadyTempoRemoveButtons(card) return end
	local xml=objectUIWithoutSuffixes(card,STEADY_TEMPO_BUTTON_SUFFIXES)
	xml[#xml+1]=createClaimButton(card.guid, "steadyTempoDiscard")
	local powered=steadyTempoPoweredForPlacement(card,turnOrder[playerIndex].seatPos)
	-- Basic: bottom of a non-empty Deed deck. Strong: top of the Deed deck.
	if powered then
		xml[#xml+1]=createClaimButton(card.guid, "steadyTempoTop")
	elseif steadyTempoHasDeedPile(playerIndex)==true then
		xml[#xml+1]=createClaimButton(card.guid, "steadyTempoBot")
	end
	card.UI.setXmlTable(xml)
end

function steadyTempoPrepare(card, playerIndex)
	if card==nil or isSteadyTempoGUID(card.guid)==false or turnOrder[playerIndex]==nil then return end
	if cardEffectIsVertical(card)==false then steadyTempoRemoveButtons(card) return end
	if gStates.steadyTempoPending==nil then gStates.steadyTempoPending={} end
	local seatPos=turnOrder[playerIndex].seatPos
	gStates.steadyTempoPending[card.guid]=seatPos
	steadyTempoAddButtons(card, playerIndex)
	steadyTempoUpdateRewardGate(seatPos)
	if gStates.preEndTurn==true and mainUIUpdate~=nil then mainUIUpdate("Steady Tempo pending") end
end

function steadyTempoClearPending(cardGUID)
	local seatPos=gStates.steadyTempoPending~=nil and gStates.steadyTempoPending[cardGUID] or nil
	if gStates.steadyTempoPending~=nil then gStates.steadyTempoPending[cardGUID]=nil end
	if gStates.steadyTempoCleanupPower~=nil then
		gStates.steadyTempoCleanupPower[cardGUID]=nil
	end
	local card=getObjectFromGUID(cardGUID)
	if card~=nil then steadyTempoRemoveButtons(card) end
	if seatPos~=nil then steadyTempoUpdateRewardGate(seatPos) end
	if gStates.preEndTurn==true and mainUIUpdate~=nil then mainUIUpdate("Steady Tempo resolved") end
end

function steadyTempoRefreshCard(cardGUID)
	if gStates.steadyTempoPending==nil then return end
	local seatPos=gStates.steadyTempoPending[cardGUID]
	local card=seatPos~=nil and getObjectFromGUID(cardGUID) or nil
	local playerIndex=seatPos~=nil and turnOrderIndexAtSeat(seatPos) or nil
	if card==nil or playerIndex==nil then return end
	if steadyTempoCardInPlayArea(card, seatPos)==true and card.is_face_down==false and cardEffectIsVertical(card)==true then steadyTempoAddButtons(card, playerIndex) else steadyTempoRemoveButtons(card) end
end

function steadyTempoRefreshAll()
	if gStates.steadyTempoPending==nil then return end
	for cardGUID, _ in pairs(gStates.steadyTempoPending) do steadyTempoRefreshCard(cardGUID) end
end

local function steadyTempoMoveToDiscard(playerIndex, card)
	local details=turnOrder[playerIndex]
	local zone=details~=nil and getObjectFromGUID(deedDeckDiscardZones[details.seatPos]) or nil
	if zone==nil or card==nil then return false end
	local pile=nil
	for _, obj in pairs(zone.getObjects()) do if obj.type=="Deck" then pile=obj break elseif obj.type=="Card" then pile=obj end end
	local pos
	if pile==nil then pos=zone.getPosition() else pos=pile.getPosition() end
	if pos==nil then return false end
	card.setScale({1.5,1,1.5}) card.setRotation({0,180,0})
	if pile==nil then
		card.setPosition({pos[1],1.50,pos[3]})
	else
		card.setPosition({pos[1]+3,pos[2]+0.5,pos[3]})
		safeWaitFrames("PlayerBoard.CardFlow",function() if pile~=nil and not pile.isDestroyed() and card~=nil and not card.isDestroyed() then pile.putObject(card) end end, 1)
	end
	safeWaitFrames("PlayerBoard.CardFlow",function() scheduleDeedPileDescriptionRefresh(details.seatPos, "discard") end, 6)
	return true
end

function steadyTempoChoice(player, mouseButton, id)
	if mouseButton=="-3" or player==nil or id==nil then return end
	local cardGUID=id:sub(1,6)
	if isSteadyTempoGUID(cardGUID)==false or gStates.steadyTempoPending==nil then return end
	local seatPos=gStates.steadyTempoPending[cardGUID]
	local playerIndex=seatPos~=nil and turnOrderIndexAtSeat(seatPos) or nil
	local card=getObjectFromGUID(cardGUID)
	if playerIndex==nil or card==nil or cardEffectIsVertical(card)==false
		or legalPlayerCheck(player.color, seatPos)~=true then return end
	local choice=id:sub(7)
	local powered=steadyTempoPoweredForPlacement(card,seatPos)
	if (choice=="steadyTempoBot" and (powered or not steadyTempoHasDeedPile(playerIndex)))
		or (choice=="steadyTempoTop" and not powered)
		or (choice~="steadyTempoDiscard" and choice~="steadyTempoBot" and choice~="steadyTempoTop") then
		steadyTempoAddButtons(card,playerIndex)
		return
	end
	--Remove the controls immediately, but keep the pending flag until the card physically reaches its destination.
	--Rewards Claimed therefore cannot race a Top insertion and draw the old top card first.
	steadyTempoRemoveButtons(card)
	if choice=="steadyTempoDiscard" then
		if steadyTempoMoveToDiscard(playerIndex, card)==true then safeWaitFrames("PlayerBoard.CardFlow",function() steadyTempoClearPending(cardGUID) end, 2)
		else steadyTempoAddButtons(card, playerIndex) end
		return
	end
	local destination=choice=="steadyTempoBot" and "bottom" or "top"
	meditationInsertDeedCard(playerIndex, card, destination, function(success)
		if success~=true then steadyTempoAddButtons(card, playerIndex) return end
		turnOrder[playerIndex].deedCount=(turnOrder[playerIndex].deedCount or 0)+1
		scheduleDeedPileDescriptionRefresh(seatPos, "deed")
		scheduleEndRoundDeedStateRefresh(seatPos)
		--Quick Witted remains Coral's actual set-aside bottom card; Steady Tempo sits immediately above it.
		if destination=="bottom" and turnOrder[playerIndex].mage=="Coral" then
			scheduleCoralQuickWittedBottom(6)
			safeWaitFrames("PlayerBoard.CardFlow",function() steadyTempoClearPending(cardGUID) end, 8)
		else steadyTempoClearPending(cardGUID) end
	end)
end

--Keep Quick Witted Set Aside at the bottom of Coral's physical Deed Deck.
--Taking it out and putting it back at the Deck's resting elevation inserts it at the bottom.
function coralSetAsideQuickWitted()
	local cardGUID=GUID.card.quickWitted
	for _, playerDetails in pairs(turnOrder) do
		if playerDetails.mage=="Coral" and playerDetails.mage~=gStates.positionMageKnight[5] and playerDetails.dropoutState==nil then
			local deedZone=getObjectFromGUID(deedDeckZones[playerDetails.seatPos])
			if deedZone==nil then return end
			local deedDeck=nil
			for _, obj in pairs(deedZone.getObjects()) do
				if obj.type=="Deck" then
					deedDeck=obj
					for _, cardData in pairs(obj.getObjects()) do
						if cardData.guid==cardGUID then
							local deckPos=obj.getPosition()
							if deckPos==nil then return end
							safeTakeObject("PlayerBoard.CardFlow",obj,{guid=cardGUID, position={deckPos[1]+3, deckPos[2], deckPos[3]}, rotation={0, 180, 180}, smooth=false, callback_function=function(card)
								safeWaitFrames("PlayerBoard.CardFlow",function()
									local currentDeck=nil
									for _, currentObj in pairs(deedZone.getObjects()) do if currentObj.type=="Deck" then currentDeck=currentObj break end end
									if currentDeck~=nil then
										local currentPos=currentDeck.getPosition()
										card.setScale({1.5, 1, 1.5})
										card.setPosition({currentPos[1]+3, currentPos[2]-0.5, currentPos[3]})
										currentDeck.putObject(card)
									else
										card.setPosition({deckPos[1], deckPos[2], deckPos[3]})
									end
								end, 1)
							end})
							return
						end
					end
				end
			end
			return
		end
	end
end

--Deals all the hands by fast forwarding through the turns
function dealAllHands()
	local temp=gStates.turnNumber
	for a=1, #turnOrder, 1 do
		gStates.turnNumber=a
		-- The Planning bonus is calculated for the active player, not shared across seats.
		refreshTactic4HandBonus(false)
		if turnOrder[gStates.turnNumber].mage~=gStates.positionMageKnight[5] and playerDropoutInactive(gStates.turnNumber)==false then drawUpTo({color="Black"}, "-1", "DrawHand") end--color is only there to stop error
	end
	gStates.turnNumber=temp
	refreshTactic4HandBonus(false)
	safeWaitTime("PlayerBoard.CardFlow",function()
		for x=1, #turnOrder, 1 do
			--Records current amount of cards in deed deck
			turnOrder[x].deedCount=0
			for _, b in pairs(getObjectFromGUID(deedDeckZones[turnOrder[x].seatPos]).getObjects()) do
				if b.type=="Card" then turnOrder[x].deedCount=1 end
				if b.type=="Deck" then turnOrder[x].deedCount=b.getQuantity() end
			end
		end
	end, 0.5)
end

--Fill any gaps in the offer by sliding more cards down the line
local function compactAndRefillDeedOfferRaw(suppressAdjustUIRefresh,sourceOverrides)
	local offerSize=deedOfferBoundedSize(gStates.offerSize)
	gStates.offerSize=offerSize
	local offerList={{}, {}}
	local borrowedHomes=deedOfferReservedHomes~=nil and deedOfferReservedHomes() or {}
	local movedCards={}
	local offerZone=getObjectFromGUID(GUID.zone.offer)
	if offerZone==nil then return movedCards end

	local function lockOfferCardWhenResting(cardGUID)
		safeWaitCondition("PlayerBoard.CardFlow",function()
			local card=getObjectFromGUID(cardGUID)
			if card~=nil then safeWaitTime("PlayerBoard.CardFlow",function()
				local live=getObjectFromGUID(cardGUID)
				if live~=nil then live.lock() end
			end,1) end
		end,function()
			local card=getObjectFromGUID(cardGUID)
			return card==nil or card.resting==true
		end)
	end

	for _,obj in pairs(offerZone.getObjects()) do
		if obj.type=="Card" and borrowedHomes[obj.guid]==nil then
			local cardSpot=obj.getPosition()
			if cardSpot~=nil then
				local row=math.floor(((-cardSpot[3]-10.2)/6)+0.5)
				local column=math.floor(((cardSpot[1]-21.6)/4.8)+0.5)
				--The broad scripting zone can contain a manually dropped card near an edge. Only cards
				--that resolve to one of the two deed-offer rows and a real offer column belong in this grid.
				if row>=1 and row<=2 and column>=1 and column<=offerSize then offerList[row][column]=obj.guid end
			end
		end
	end

	-- A borrowed Spell is still a member of the public offer, even when
	-- its real card is on the play mat. Count its saved home in the grid.
	for guid,home in pairs(borrowedHomes) do
		local p=home.position
		local row=math.floor(((-p[3]-10.2)/6)+0.5)
		local column=math.floor(((p[1]-21.6)/4.8)+0.5)
		if row>=1 and row<=2 and column>=1 and column<=offerSize then offerList[row][column]=guid end
	end
	for column=1,offerSize do
		for row=1,2 do
			if offerList[row][column]==nil then
				local filled=false
				for replaceColumn=column+1,offerSize do
					local moveGUID=offerList[row][replaceColumn]
					if moveGUID~=nil then
						local cardMove=getObjectFromGUID(moveGUID)
						if cardMove~=nil then
							local target={(column*4.8)+21.6,1.5,-((row*6)+10.2)}
							local home=borrowedHomes[moveGUID]
							if home~=nil then
								home.position=target
								home.rotation={0,180,0}
							else
								cardMove.unlock()
								cardMove.setPositionSmooth(target,false,false)
								cardMove.setRotationSmooth({0,180,0},false,false)
								lockOfferCardWhenResting(moveGUID)
								movedCards[#movedCards+1]=moveGUID
							end
							offerList[row][column]=moveGUID
							offerList[row][replaceColumn]=nil
							filled=true
							break
						end
						offerList[row][replaceColumn]=nil
					end
				end
				if filled~=true then
					local deckName=row==1 and "Advanced Action" or "Spell"
					local source=sourceOverrides~=nil and sourceOverrides[deckName] or nil
					if source==nil or (source.type~="Deck" and source.type~="Card") then source=standardDeckCycleObject(deckName) end
					if source~=nil then
						standardDeckCycleShuffleIfReached(deckName,source)
						local target={(column*4.8)+21.6,1.5,-((row*6)+10.2)}
						local newCard=nil
						if source.type=="Deck" then
							newCard=safeTakeObject("PlayerBoard.CardFlow",source,{position=target,rotation={0,180,0},smooth=true})
						elseif source.type=="Card" then
							newCard=source
							newCard.unlock()
							newCard.setPositionSmooth(target,false,false)
							newCard.setRotationSmooth({0,180,0},false,false)
						end
						if newCard~=nil then
							--The resize arrows/table labels belong only to the live Spell source. TTS can carry object UI
							--onto an extracted Spell card, so strip that inherited UI before it becomes an offer card.
							if deckName=="Spell" then newCard.UI.setXmlTable({{}}) end
							offerList[row][column]=newCard.guid
							movedCards[#movedCards+1]=newCard.guid
							lockOfferCardWhenResting(newCard.guid)
						end
					end
				end
			end
		end
	end
	if suppressAdjustUIRefresh~=true and refreshDeedOfferAdjustUI~=nil then safeWaitFrames("PlayerBoard.CardFlow",refreshDeedOfferAdjustUI,2) end
	return movedCards
end

function compactAndRefillDeedOffer(suppressAdjustUIRefresh,sourceOverrides)
    if magicTalentOfferWillChange~=nil then magicTalentOfferWillChange() end
    local result=safeCallback("compactAndRefillDeedOffer",function()
        return compactAndRefillDeedOfferRaw(suppressAdjustUIRefresh,sourceOverrides)
    end)
    if magicTalentScheduleCheck~=nil then
        safeWaitFrames("PlayerBoard.CardFlow",magicTalentScheduleCheck,5)
    end
    return result
end

-- Cure rewards only Wounds actually healed from hand. The explicit button
-- lets the player claim those draws without guessing from card movements.
function cureDrawOne(player,mouseButton,id)
    if player==nil or mouseButton=="-3"
        or resourceCardsCureCanDraw==nil
        or not resourceCardsCureCanDraw(player.color) then return end
    drawUpTo(player,"-1","CureDraw")
end

-- Glade discard healing
local gladeDiscardHealButtonGUID=nil

function removeGladeDiscardHealButton(obj)
	if obj==nil then return end
	local remove={}
	for _, button in pairs(obj.getButtons() or {}) do if button.click_function=="gladeDiscardHeal" then remove[#remove+1]=button.index end end
	table.sort(remove, function(a,b) return a>b end)
	for _, index in ipairs(remove) do obj.removeButton(index) end
	local xml=obj.UI.getXmlTable() or {}
	local changed=false
	for i=#xml, 1, -1 do
		if xml[i].attributes~=nil and xml[i].attributes.id=="GladeDiscardHealButton" then table.remove(xml, i) changed=true end
	end
	if changed==true then
		if #xml>0 then obj.UI.setXmlTable(xml) else obj.UI.setXmlTable({{}}) end
	end
end
local function clearGladeDiscardHealButtons()
	if gladeDiscardHealButtonGUID~=nil then removeGladeDiscardHealButton(getObjectFromGUID(gladeDiscardHealButtonGUID)) gladeDiscardHealButtonGUID=nil end
	for _, details in pairs(turnOrder or {}) do
		if details.seatPos~=nil then
			local zone=getObjectFromGUID(deedDeckDiscardZones[details.seatPos])
			if zone~=nil then for _, obj in pairs(zone.getObjects()) do removeGladeDiscardHealButton(obj) end end
		end
	end
end
-- Read only the requested zone. Normal Heal effects must not use discard
-- or deck Wounds unless their printed rules explicitly allow that zone.
local function findWoundInZone(zone)
	if zone==nil then return nil, nil end
	for _, obj in pairs(zone.getObjects()) do
		if obj.type=="Card" and obj.getGMNotes()=="Wound" then return obj, obj.guid end
		if obj.type=="Deck" then
			for _, data in pairs(obj.getObjects()) do if data.gm_notes=="Wound" then return obj, data.guid end end
		end
	end
	return nil, nil
end
local function gladeDiscardWound(playerIndex)
	local details=turnOrder[playerIndex]
	local zone=details~=nil and getObjectFromGUID(deedDeckDiscardZones[details.seatPos]) or nil
	return findWoundInZone(zone)
end
function refreshGladeDiscardHealButton()
	clearGladeDiscardHealButtons()
	local playerIndex=gStates.turnNumber
	local details=turnOrder[playerIndex]
	if details==nil or details.mage==gStates.positionMageKnight[5] or playerDropoutInactive(playerIndex)==true then return end
	if gStates.preEndTurn~=true or gStates.coopAssaultPhase=="combat" or gameOver==true or UI.getAttribute("RewardCheck", "active")~="true" then return end
	if details.avatarLocation~="glade" and not (gStates.gameScenario=="The Hidden Valley Blitz" and details.avatarLocation=="hidden valley") then return end
	if scenarioRestLocationIsAvailable()~=true then return end
	if gStates.gladeDiscardHealUsed==nil then gStates.gladeDiscardHealUsed={} end
	if gStates.gladeDiscardHealUsed[details.seatPos]==true then return end
	local discardObj=gladeDiscardWound(playerIndex)
	if discardObj==nil then return end
	removeGladeDiscardHealButton(discardObj)
	local xml=discardObj.UI.getXmlTable() or {}
	xml[#xml+1]={tag="Button", attributes={id="GladeDiscardHealButton", onClick="global/gladeDiscardHealUI", width=100, height=100, position="0 0 -100", rotation="0 0 0", colors="#00000000|#00000000|#00000000|#00000000"},
		children={{tag="Image", attributes={image="Glade Heal Button", width=100, height=100, rotation="0 0 180", preserveAspect="true"}}}}
	discardObj.UI.setXmlTable(xml)
	gladeDiscardHealButtonGUID=discardObj.guid
end
function gladeDiscardHealUI(player, value, id)
	local obj=gladeDiscardHealButtonGUID~=nil and getObjectFromGUID(gladeDiscardHealButtonGUID) or nil
	if obj~=nil and player~=nil then gladeDiscardHeal(obj, player.color, false) end
end
function gladeDiscardHeal(obj, playerColor, altClick)
	local playerIndex=gStates.turnNumber
	local details=turnOrder[playerIndex]
	if details==nil or legalPlayerCheck(playerColor, details.seatPos)~=true then return end
	if gStates.preEndTurn~=true or gStates.coopAssaultPhase=="combat" or gameOver==true or UI.getAttribute("RewardCheck", "active")~="true" or
		(details.avatarLocation~="glade" and not (gStates.gameScenario=="The Hidden Valley Blitz" and details.avatarLocation=="hidden valley")) or scenarioRestLocationIsAvailable()~=true then refreshGladeDiscardHealButton() return end
	if gStates.gladeDiscardHealUsed==nil then gStates.gladeDiscardHealUsed={} end
	if gStates.gladeDiscardHealUsed[details.seatPos]==true then refreshGladeDiscardHealButton() return end
	local source, woundGUID=gladeDiscardWound(playerIndex)
	if source==nil or woundGUID==nil then refreshGladeDiscardHealButton() return end
	-- Reserve the click before moving anything; release it on failed
	-- extraction so the player can retry the same entitlement.
	gStates.gladeDiscardHealUsed[details.seatPos]=true
	clearGladeDiscardHealButtons()
	local playArea=getObjectFromGUID(playerPlayAreas[details.seatPos])
	local pos=playArea~=nil and playArea.getPosition() or {(details.seatPos*40)-100,1.5,-39.4}
	local destination={pos[1],2.7,pos[3]}
	local function finishHeal(wound)
		if wound==nil then return end
		wound.setScale({1.5,1,1.5})
	end
	if source.type=="Deck" then
		local extracted=safeTakeObject("CardFlow",source,{guid=woundGUID, position=destination, rotation={0,180,0}, smooth=true, callback_function=finishHeal})
		if extracted==nil then
			gStates.gladeDiscardHealUsed[details.seatPos]=nil
			refreshGladeDiscardHealButton()
			safeBroadcastToColor("Unable to extract the discard Wound. Try again.",playerColor,warningColor)
		end
	else
		source.setScale({1.5,1,1.5})
		source.setRotationSmooth({0,180,0},false,false)
		source.setPositionSmooth(destination,false,false)
		finishHeal(source)
	end
end

-- Coral Quick Witted scheduling
local coralQuickWittedShufflePause=nil
function scheduleCoralQuickWittedBottom(delayFrames)
	if coralQuickWittedShufflePause~=nil then Wait.stop(coralQuickWittedShufflePause) end
	coralQuickWittedShufflePause=safeWaitFrames("CardFlow",function() coralQuickWittedShufflePause=nil coralSetAsideQuickWitted() end, delayFrames or 5)
end

-- Shared physical Wound delivery for combat, printed costs and manual
-- Wound/Poison bag draws. Each successful card is acknowledged by GUID.
-- The selected manual bag retains its own template; calculated costs use
-- the player's normal Wound bag.
function combatDealCalculatedWounds(seat,allocations,onCard,onDone,sourceBag,canContinue)
    local bag=sourceBag
    if bag==nil then
        for _,obj in ipairs(getObjects()) do
            if obj.getGMNotes()=="Wound Cards"
                and math.ceil((obj.getPosition()[1]+80)/40)==seat then
                bag=obj break
            end
        end
    end
    if bag==nil then
        if onDone then onDone(false,"Wound Cards bag missing") end
        return
    end
    local queue={}
    for _,entry in ipairs(allocations or {}) do
        for _,destination in ipairs({"hand","discard"}) do
            local count=math.max(0,math.floor(tonumber(entry[destination]) or 0))
            for _=1,count do queue[#queue+1]={key=entry.key,to=destination} end
        end
    end
    local index=0
    local function dealNext()
        index=index+1
        local entry=queue[index]
        if entry==nil then if onDone then onDone(true) end return end
        if canContinue then
            local ok,allowed=pcall(canContinue)
            if not ok or allowed~=true then
                if onDone then onDone(false,"Wound delivery authorization changed") end
                return
            end
        end
        local hand=entry.to=="hand"
        local position=hand and {(seat*40)-91,2.98+0.08*((index-1)%5),-48.40}
            or {(seat*40)-110.54,2+0.08*((index-1)%5),-43.20}
        local card=safeTakeObject("PlayerBoard.CardFlow",bag,{position=position,smooth=true})
        if card==nil then
            if onDone then onDone(false,"Wound Cards bag failed to produce a card") end
            return
        end
        -- A Wound dealt directly to discard never crosses the hand zone.
        -- Register it immediately just like a newly acquired deed, before
        -- notifying the caller's combat or printed-cost ledger.
        for _,player in ipairs(turnOrder or {}) do
            if player.seatPos==seat then
                local inventory=player.deadDeckInventory or {}
                local found=false
                for _,guid in ipairs(inventory) do
                    if guid==card.guid then found=true break end
                end
                if not found then inventory[#inventory+1]=card.guid end
                player.deadDeckInventory=inventory
                break
            end
        end
        if onCard then onCard(entry.key,entry.to,card.guid) end
        -- The callback above records enemy-damage Wounds before the baseline
        -- observes this draw. Count only newly acquired hand Wounds.
        if gStates and gStates.coopAssaultPhase=="combat" and gStates.coopAssaultType=="city" then
            local storage=require("PlayingGame.PlayerBoard.ResourceTracker.Combat.WoundLedger")
            require("PlayingGame.PlayerBoard.ResourceTracker.Combat.CoopWoundBaseline").drawn(
                gStates,turnOrder,seat,card.guid,entry.to,storage.peek(gStates,seat))
        end
        safeWaitFrames("PlayerBoard.CardFlow",dealNext,3)
    end
    dealNext()
end

-- A Paralyzing hit discards the Hero's CURRENT non-Wound hand, not
-- already-played cards. Validate the zones and held objects before moving
-- anything. A mixed physical Deck can occur when hand cards are stacked;
-- extract only its non-Wound cards, leaving any Wounds behind.
function combatDiscardParalyzedHand(seat,ownerColor,coopOptions)
    local hand=getObjectFromGUID(handZones~=nil and handZones[seat] or nil)
    local discard=getObjectFromGUID(deedDeckDiscardZones~=nil and deedDeckDiscardZones[seat] or nil)
    if discard==nil then return false,"Discard zone is missing",0 end
    -- The physical scripting zone and TTS's native Player hand do not always
    -- report exactly the same objects (especially while cards are settling).
    -- Read both, so an empty scripting zone cannot silently acknowledge a
    -- Paralysis discard while the player still holds non-Wound cards.
    local handObjects,seen={},{}
    local getZoneObjects=hand~=nil and hand.getObjects or nil
    local hasHandSource=getZoneObjects~=nil
    local function include(obj)
        if obj~=nil and obj.guid~=nil and (obj.type=="Card" or obj.type=="Deck")
            and not seen[obj.guid] then
            seen[obj.guid]=true
            handObjects[#handObjects+1]=obj
        end
    end
    if getZoneObjects~=nil then
        -- Scripting zones with tag filters otherwise hide legitimate hand
        -- cards. The player's physical hand must be inspected unfiltered.
        local ok,objects=pcall(getZoneObjects,true)
        if not ok then
            ok,objects=pcall(getZoneObjects)
        end
        if not ok then return false,"Could not inspect the scripting hand zone",0 end
        for _,obj in ipairs(objects or {}) do include(obj) end
    end
    local current=turnOrder~=nil and gStates~=nil and turnOrder[gStates.turnNumber] or nil
    local coop=type(coopOptions)=="table"
    if coop and (not resourceCardsCoopPlanningIndex or not resourceCardsCoopPlanningIndex(seat,ownerColor)
        or not getZoneObjects or not Player or not Player[ownerColor]
        or not Player[ownerColor].getHandObjects) then
        return false,"Cooperative hand ownership unavailable",0
    end
    if ((current~=nil and current.seatPos==seat) or coop) and Player~=nil then
        -- The commit callback knows the real player colour. Prefer it to
        -- reconstructing ownership from an approximate hand transform, which
        -- can resolve to Black while the player still has cards in TTS's hand.
        local color=ownerColor
        if (color==nil or color=="Black" or color=="Grey")
            and positionToColor~=nil then
            color=positionToColor(gStates.turnNumber)
        end
        local player=color~=nil and color~="Black" and color~="Grey" and Player[color] or nil
        if player~=nil and player.getHandObjects~=nil then
            local ok,objects=pcall(player.getHandObjects)
            if not ok then return false,"Could not inspect the TTS hand",0 end
            hasHandSource=true
            for _,obj in ipairs(objects or {}) do include(obj) end
        end
    end
    -- A missing scripting zone is not evidence of an empty player hand.
    -- The TTS HandTrigger is authoritative when available; never silently
    -- mark the consequence applied if neither source could be inspected.
    if not hasHandSource then
        return false,"Neither a scripting hand zone nor TTS hand is available",0
    end
    local transfers={}
    local expectedGUIDs,seenCards={},{}
    local function addGUID(guid)
        if type(guid)~="string" or seenCards[guid] then return false end
        seenCards[guid]=true expectedGUIDs[#expectedGUIDs+1]=guid
        return true
    end
    for _,obj in ipairs(handObjects) do
        if obj.type=="Card" and obj.getGMNotes()~="Wound" then
            if obj.held_by_color~=nil and obj.held_by_color~="" then
                return false,"A hand card is being held",0
            end
            if coop and (not addGUID(obj.guid) or (obj.isSmoothMoving and obj.isSmoothMoving())) then
                return false,"Hand card not settled or duplicate",0
            end
            transfers[#transfers+1]={object=obj}
        elseif obj.type=="Deck" then
            if obj.held_by_color~=nil and obj.held_by_color~="" then
                return false,"A hand deck is being held",0
            end
            local contents=obj.getObjects() or {}
            local nonWounds={}
            for _,card in ipairs(contents) do
                if card.gm_notes~="Wound" then
                    if coop and not addGUID(card.guid) then return false,"Duplicate hand card",0 end
                    nonWounds[#nonWounds+1]=card.guid
                end
            end
            if coop and (obj.isSmoothMoving and obj.isSmoothMoving()) then return false,"Hand deck moving",0 end
            if #nonWounds>0 then
                if #nonWounds==#contents then
                    transfers[#transfers+1]={object=obj}
                else
                    transfers[#transfers+1]={deck=obj,guids=nonWounds}
                end
            end
        end
    end
    if coop then
        table.sort(expectedGUIDs)
        if coopOptions.inspect then return true,expectedGUIDs end
        local expected=coopOptions.expected
        if type(expected)~="table" or #expected~=#expectedGUIDs then return false,"Hand contents changed",0 end
        for i,guid in ipairs(expectedGUIDs) do if expected[i]~=guid then return false,"Hand contents changed",0 end end
    end
    local pos=discard.getPosition()
    local x,y,z=pos.x or pos[1],pos.y or pos[2],pos.z or pos[3]
    local moved=0
    local movedGUIDs={}
    for _,entry in ipairs(transfers) do
        if entry.object~=nil then
            -- IMPORTANT: TTS reclaims objects that start a smooth move
            -- inside a player's HandTrigger. The card appears to twitch,
            -- returns to the hand, and the prior code falsely committed
            -- the discard. Teleport directly OUT of the hand instead.
            local target={x,y+2+0.07*(moved%5),z}
            local obj=entry.object
            local usedHands=obj.use_hands==true
            if usedHands then obj.use_hands=false end
            local ok=obj.setPosition~=nil and pcall(obj.setPosition,target)
            -- Re-enable hand use only AFTER TTS has had time to release
            -- the card from the HandTrigger, so future draws still work.
            if usedHands then
                local function restoreHandUse()
                    pcall(function() obj.use_hands=true end)
                end
                if safeWaitFrames~=nil then
                    safeWaitFrames("PlayerBoard.CardFlow",restoreHandUse,3)
                else
                    restoreHandUse()
                end
            end
            if not ok then
                return false,"A hand card could not be moved to discard",moved,movedGUIDs
            end
            -- Verify the immediate world position. A successful Lua call
            -- alone does not prove the card escaped the HandTrigger.
            if entry.object.getPosition~=nil then
                local got,position=pcall(entry.object.getPosition)
                if not got or position==nil
                    or math.abs((position.x or position[1])-x)>1
                    or math.abs((position.z or position[3])-z)>1 then
                    return false,"A hand card is still in the hand",moved,movedGUIDs
                end
            end
            movedGUIDs[#movedGUIDs+1]=entry.object.guid
            moved=moved+1
        else
            for _,guid in ipairs(entry.guids) do
                -- Mixed decks always retain at least one Wound card, so the
                -- deck can safely provide every listed non-Wound by GUID.
                local ok,card=pcall(entry.deck.takeObject,{guid=guid,
                    position={x,y+2+0.07*(moved%5),z},smooth=false})
                if not ok or card==nil then
                    return false,"A stacked hand card could not be discarded",moved,movedGUIDs
                end
                movedGUIDs[#movedGUIDs+1]=card.guid
                moved=moved+1
            end
        end
    end
    return true,moved,movedGUIDs
end

-- Discard only the Attack-only GUIDs captured by the confirmed Damage
-- snapshot. Do not sweep the play zone or remove a mixed-effect card just
-- because it also has an Attack source. Validate *all* candidates first.
function combatDiscardStagedAttackCards(seat,guids,inspectOnly)
    if guids==nil or #guids==0 then return true,0,{} end
    local play=getObjectFromGUID(playerPlayAreas~=nil and playerPlayAreas[seat] or nil)
    local discard=getObjectFromGUID(deedDeckDiscardZones~=nil
        and deedDeckDiscardZones[seat] or nil)
    if play==nil or discard==nil then
        return false,"Play area or discard zone is missing",0,{}
    end
    local ok,objects=pcall(play.getObjects,true)
    if not ok then ok,objects=pcall(play.getObjects) end
    if not ok then return false,"Could not inspect the play area",0,{} end
    local inPlay={}
    for _,obj in ipairs(objects or {}) do
        if obj.type=="Card" and obj.guid~=nil then inPlay[obj.guid]=obj end
    end
    local queue,seen={},{}
    for _,guid in ipairs(guids) do
        if not seen[guid] then
            seen[guid]=true
            local card=inPlay[guid]
            if card==nil then
                return false,"Planned Attack card "..tostring(guid)
                    .." is no longer in the play area",0,{}
            end
            if card.held_by_color~=nil and card.held_by_color~="" then
                return false,"A staged Attack card is being held",0,{}
            end
            if card.is_face_down==true or card.getGMNotes==nil
                or card.getGMNotes()=="Wound" then
                return false,"A staged Attack card is no longer eligible",0,{}
            end
            if inspectOnly and card.isSmoothMoving and card.isSmoothMoving() then
                return false,"A staged Attack card is moving",0,{}
            end
            queue[#queue+1]=card
        end
    end
    if inspectOnly then return true,#queue,{} end
    local pos=discard.getPosition()
    local x,y,z=pos.x or pos[1],pos.y or pos[2],pos.z or pos[3]
    local moved,movedGUIDs=0,{}
    for _,card in ipairs(queue) do
        local target={x,y+2+0.07*(moved%5),z}
        local usedHands=card.use_hands==true
        if usedHands then card.use_hands=false end
        local movedOK=card.setPosition~=nil and pcall(card.setPosition,target)
        if usedHands then
            local function restore()
                pcall(function() card.use_hands=true end)
            end
            if safeWaitFrames~=nil then
                safeWaitFrames("PlayerBoard.CardFlow",restore,3)
            else
                restore()
            end
        end
        if not movedOK then
            return false,"Could not discard a staged Attack card",moved,movedGUIDs
        end
        if card.getPosition~=nil then
            local readOK,actual=pcall(card.getPosition)
            if not readOK or actual==nil
                or math.abs((actual.x or actual[1])-x)>1
                or math.abs((actual.z or actual[3])-z)>1 then
                return false,"A staged Attack card did not reach discard",moved,movedGUIDs
            end
        end
        moved=moved+1
        movedGUIDs[#movedGUIDs+1]=card.guid
    end
    return true,moved,movedGUIDs
end

-- Wound dealing helper
function DealWound(paramaters)
	local woundbag=getObjectFromGUID(paramaters.guid)
	if woundbag==nil or paramaters.player==nil then return end
	local notes=woundbag.getGMNotes()
	if notes~="Wound Cards" and notes~="Poison Cards" then return end
	local playerPosition=math.ceil((woundbag.getPosition()[1]+80)/40)
	if legalPlayerCheck(paramaters.player.color, playerPosition)==true then
		combatDealCalculatedWounds(playerPosition,{{key="manual",hand=1,
			discard=paramaters.id=="DealPoison" and 1 or 0}},nil,function(success,reason)
			if not success then
				safeBroadcastToColor(reason,paramaters.player.color,warningColor)
			end
		end,woundbag)
	end
end

-- Public UI callback ownership: publish protected TTS/XML entry points from the module that implements them.
publishPublicUICallbacks({
	coralDrawChoice=coralDrawChoice,
	drawUpTo=drawUpTo,
	gladeDiscardHealUI=gladeDiscardHealUI,
	processCardClaim=processCardClaim,
	steadyTempoChoice=steadyTempoChoice
})
