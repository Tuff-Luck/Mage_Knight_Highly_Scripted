-- UI directly depends on the authoritative seat-team helpers; keep the dependency in the module so incremental bundles cannot omit it.
require("PlayingGame.GameFlow.Teams")

-- Gameplay presentation, cached interface state and camera/object UI helpers.

local volkarePursuitButtonImageAsset="Volkare Pursuit Button"

--Repair the saved home locations for live skill tokens. This is skill bookkeeping, not UI bookkeeping,
--so only run it when skill state is being initialized/refreshed rather than on every main UI update.
--Cache play-area membership from zone enter/leave events so mainUIUpdate never has to rescan the physical zone just to count cards/skills.
local playAreaObjectState={}
local function syncPlayAreaObjectState(seatPos)
	local state={}
	local zone=seatPos~=nil and getObjectFromGUID(playerPlayAreas[seatPos]) or nil
	if zone~=nil then
		for _, obj in pairs(zone.getObjects()) do state[obj.guid]={wound=obj.getGMNotes()=="Wound"} end
	end
	playAreaObjectState[seatPos]=state
	return state
end
function updatePlayAreaObjectState(seatPos, obj, entered)
	if seatPos==nil or obj==nil then return end
	local state=playAreaObjectState[seatPos] or syncPlayAreaObjectState(seatPos)
	if entered==true then state[obj.guid]={wound=obj.getGMNotes()=="Wound"}
	else state[obj.guid]=nil end
end
function cachedPlayAreaCounts(seatPos)
	local state=playAreaObjectState[seatPos] or syncPlayAreaObjectState(seatPos)
	local cardCount=0
	local skillCount=0
	for guid, details in pairs(state) do
		local card=gameCards[guid]
		if (card~=nil and card.full==nil) or (card~=nil and gStates.bannercard[guid]==nil) or details.wound==true then cardCount=cardCount+1 end
		if skillTokens[guid]~=nil and gStates.doingTheRounds[guid]==nil then skillCount=skillCount+1 end
	end
	return cardCount, skillCount
end

--Use the same action gate for End Turn's image and click callback. Only a growing
--discard pile counts as a discard; rebuilding/shuffling the pile is not an action.
--When called without a count (on click), recheck the physical play area rather
--than trusting a possibly stale entry/exit cache.
function endTurnPlayerHasAction(playerIndex,playAreaCardCount)
	local current=turnOrder[playerIndex]
	if current==nil then return false end
	if playAreaCardCount==nil then
		syncPlayAreaObjectState(current.seatPos)
		playAreaCardCount=cachedPlayAreaCounts(current.seatPos)
	end
	if playAreaCardCount>0 then return true end
	local discardZoneGUID=deedDeckDiscardZones[current.seatPos]
	local discardZone=discardZoneGUID~=nil and getObjectFromGUID(discardZoneGUID) or nil
	if discardZone==nil then return false end
	local discardAreaCards=0
	for _,obj in pairs(discardZone.getObjects()) do
		if obj.type=="Card" then discardAreaCards=1 break end
		if obj.type=="Deck" then discardAreaCards=obj.getQuantity() break end
	end
	local discardAtTurnStart=tonumber(current.discardCount)
	return discardAtTurnStart~=nil and discardAreaCards>discardAtTurnStart
end

--End-round availability only changes when the deed pile, current play area, turn/round state, or tactic state changes.
--Track deed-pile emptiness from Card/Deck zone/container events so ordinary main UI refreshes never rescan the pile.
endRoundDeedHasCards={}
deedPileCardCount={}
local endRoundDeedStateWait={}
endRoundUIStateKey=nil
outOfTurnUIStateKey=nil
local outOfTurnHotStateKey=nil
function readDeedPileCardCount(seatPos)
	local zone=seatPos~=nil and getObjectFromGUID(deedDeckZones[seatPos]) or nil
	if zone==nil then return 0 end
	local count=0
	for _, obj in pairs(zone.getObjects()) do
		if obj.type=="Deck" then count=count+obj.getQuantity()
		elseif obj.type=="Card" then count=count+1 end
	end
	return count
end
local function countEndRoundPlayAreaCards(seatPos)
	local cardCount=cachedPlayAreaCounts(seatPos)
	return cardCount
end
function refreshEndRoundState(playerAreaCardCount)
	if gStates.turnNumber==nil or gStates.turnNumber<1 or turnOrder[gStates.turnNumber]==nil then return end
	local playerStats=turnOrder[gStates.turnNumber]
	local seatPos=playerStats.seatPos
	local hasDeedCards=endRoundDeedHasCards[seatPos]
	if hasDeedCards==nil then
		local deedCount=readDeedPileCardCount(seatPos)
		deedPileCardCount[seatPos]=deedCount
		hasDeedCards=deedCount>0
	end
	endRoundDeedHasCards[seatPos]=hasDeedCards
	if playerAreaCardCount==nil then playerAreaCardCount=countEndRoundPlayAreaCards(seatPos) end
	local turnToken=getObjectFromGUID(playerStats.turnOrderTokenGUID)
	local tokenFaceDown=turnToken~=nil and turnToken.is_face_down==true
	local stateKey=table.concat({gStates.turnNumber, seatPos, tostring(hasDeedCards), playerAreaCardCount, gStates.currentRound, gStates.rounds, tostring(gStates.endRoundCalled), tostring(gStates.endGameAchieved), tostring(gStates.finalTurnReason), tostring(gStates.tacticShown), tostring(gStates.tacticRemove), tostring(tokenFaceDown), tostring(playerStats.mage), tostring(playerStats.dummyProcessedThisTurn), tostring(gStates.positionMageKnight[5]), tostring(gStates.volkareWon), tostring(gStates.volkareFrenzied), tostring(gStates.volkareState), tostring(gStates.proxyState)}, "|")
	if endRoundUIStateKey==stateKey then return end
	endRoundUIStateKey=stateKey

	setUIButtonEnabled("EndRoundButton",false)
	UI.setAttribute("EndRoundButtonText", "text", joinLang({"{en}Call End of Round {it}Dichiara Fine Round {ru}Объявить конец Раунда {zh-tw}聲明結束輪次 {zh-cn}声明结束轮次 {ko}라운드 종료 선언 {es}Llamar a Fin de Ronda {fr}Appel fin de Round{pt-br}Fim da Rodada {de}Ende der Runde Einläuten ", gStates.currentRound, "{en} of {it} di {ru} из {zh-tw} / {zh-cn} / {ko} / {es} / {fr} de {pt-br} de {de} von ", gStates.rounds}))
	if gStates.currentRound>=gStates.rounds then UI.setAttribute("EndRoundButtonText", "text", "{en}Call End of Game{it}Dichiara Fine Partita{ru}Объявить конец игры{zh-tw}宣告遊戲結束{zh-cn}宣布游戏结束{ko}게임 종료 선언{es}Declarar Fin del Juego{fr}Déclarer la Fin de la Partie{pt-br}Declarar Fim do Jogo{de}Spielende Ausrufen") end
	if hasDeedCards==false and playerStats.mage~=gStates.positionMageKnight[5] and tokenFaceDown==false and gStates.tacticShown==false and gStates.tacticRemove==false and gStates.endRoundCalled==false and gStates.endGameAchieved=="false" and playerAreaCardCount<1 then
		setUIButtonEnabled("EndRoundButton",true)
	end
	if gStates.endRoundCalled==true then
		UI.setAttribute("EndRoundButtonText", "text", joinLang({"{en}Ending Round {it}Fine del Round {ru}Завершение Раунда {zh-tw}正在結束輪次 {zh-cn}正在结束轮次 {ko}라운드 종료 중 {es}Terminando Ronda {fr}Fin du Round {pt-br}Terminando Rodada {de}Runde wird beendet ", gStates.currentRound, "{en} of {it} di {ru} из {zh-tw} / {zh-cn} / {ko} / {es} de {fr} sur {pt-br} de {de} von ", gStates.rounds}))
		if gStates.currentRound>=gStates.rounds then UI.setAttribute("EndRoundButtonText", "text", "{en}Ending Game{it}Fine della Partita{ru}Завершение игры{zh-tw}正在結束遊戲{zh-cn}正在结束游戏{ko}게임 종료 중{es}Terminando Juego{fr}Fin de la Partie{pt-br}Fim do Jogo{de}Spiel wird beendet") end
	end
end
function scheduleEndRoundDeedStateRefresh(seatPos)
	if seatPos==nil or deedDeckZones[seatPos]==nil then return end
	if endRoundDeedStateWait[seatPos]~=nil then Wait.stop(endRoundDeedStateWait[seatPos]) end
	endRoundDeedStateWait[seatPos]=safeWaitTime("UI",function()
		endRoundDeedStateWait[seatPos]=nil
		local oldCount=deedPileCardCount[seatPos]
		local newCount=readDeedPileCardCount(seatPos)
		deedPileCardCount[seatPos]=newCount
		endRoundDeedHasCards[seatPos]=newCount>0
		if gStates.turnNumber~=nil and turnOrder[gStates.turnNumber]~=nil and turnOrder[gStates.turnNumber].seatPos==seatPos then
			endRoundUIStateKey=nil
			refreshEndRoundState()
		end
		if oldCount~=newCount and gStates.firstStarted==true then
			outOfTurnUIStateKey=nil
			mainUIUpdate("Deed pile state changed")
		end
	end, 0.2)
end
function scheduleContainerEndRoundStateRefresh(container)
	if container==nil or container.type~="Deck" then return end
	for _, details in pairs(turnOrder) do
		local deedZone=getObjectFromGUID(deedDeckZones[details.seatPos])
		if containerInsideDeckZone(container, deedZone)==true then scheduleEndRoundDeedStateRefresh(details.seatPos) return end
	end
end

local function buildOutOfTurnUIStateKey(playerAreaCardCount, playerAreaSkillCount)
	if gStates.turnNumber==nil or turnOrder[gStates.turnNumber]==nil then return "no-turn" end
	local current=turnOrder[gStates.turnNumber]
	local parts={gStates.turnNumber, tostring(gStates.tacticRemove), tostring(gStates.tacticShown), tostring(gStates.dayRound), tostring(gStates.tacticTwoState), tostring(gStates.tacticFourState), tostring(gStates.tacticSixState), tostring(gStates.skippedMove), tostring(gStates.preEndTurn), tostring(#gStates.powerStored), playerAreaCardCount or 0, playerAreaSkillCount or 0, tostring(gStates.positionMageKnight[5])}

	--Pursuit availability depends on whether a pursuer exists and whether the current avatar is still at its turn-start location.
	local pursuitFound=false
	if gStates.pursuingMonsters[current.mage]~=nil then
		for _, state in pairs(gStates.pursuingMonsters[current.mage]) do if state~=nil and state.state=="Pursuing" then pursuitFound=true break end end
	end
	local pursuitAtStart=false
	if pursuitFound==true and current.turnStartLoc~=nil then
		local playerPos=mageKnightAvatarPositionByName(current.mage)
		if playerPos~=nil then pursuitAtStart=math.sqrt(((current.turnStartLoc.x-playerPos[1])^2)+((current.turnStartLoc.z-playerPos[3])^2))<1.5 end
	end
	parts[#parts+1]=tostring(pursuitFound)
	parts[#parts+1]=tostring(pursuitAtStart)

	--Master of Chaos availability depends on the physical skill token's player-board position.
	local chaosSeat=0
	local chaos=getObjectFromGUID(GUID.skill.masterOfChaos)
	if chaos~=nil then
		local pos=chaos.getPosition()
		if pos[3]<-25 then chaosSeat=math.floor(((pos[1]+107.3)/40)+0.5) end
	end
	parts[#parts+1]=chaosSeat

	for a=1, #turnOrder do
		local player=turnOrder[a]
		local seatPos=player.seatPos
		local deedCount=deedPileCardCount[seatPos]
		if deedCount==nil then
			deedCount=readDeedPileCardCount(seatPos)
			deedPileCardCount[seatPos]=deedCount
			endRoundDeedHasCards[seatPos]=deedCount>0
		end
		parts[#parts+1]=table.concat({a, seatPos, tostring(player.dropoutState), tostring(player.mage), tostring(player.avatarLocation), tostring(player.pillagedVillage), tostring(player.tactic), deedCount, tostring(player.deedCount), tostring(player.masterOfChaos), tostring(player.fame)}, ":")
	end

	--Motivation buttons depend on skill owner/state and the lowest-fame comparison.
	local motivationGUIDs={}
	for skillGUID in pairs(gStates.motivationSkill) do motivationGUIDs[#motivationGUIDs+1]=skillGUID end
	table.sort(motivationGUIDs)
	for _, skillGUID in ipairs(motivationGUIDs) do
		local stats=gStates.motivationSkill[skillGUID]
		parts[#parts+1]=table.concat({skillGUID, tostring(stats.pos), tostring(stats.state), tostring(stats.bonus)}, ":")
	end
	return table.concat(parts, "|")
end

local function currentOutOfTurnPlayAreaCounts()
	if gStates.turnNumber==nil or turnOrder[gStates.turnNumber]==nil then return 0, 0 end
	return cachedPlayAreaCounts(turnOrder[gStates.turnNumber].seatPos)
end
function refreshOutOfTurnActions(playerAreaCardCount, playerAreaSkillCount, force, hotPlayAreaOnly)
	if gStates.firstStarted~=true or gStates.turnNumber==nil or turnOrder[gStates.turnNumber]==nil then return false end
	if playerAreaCardCount==nil or playerAreaSkillCount==nil then playerAreaCardCount, playerAreaSkillCount=currentOutOfTurnPlayAreaCounts() end
	--Ordinary play-area enter/leave only matters to this menu when the current area crosses empty/non-empty.
	--Use a cheap signature first; all other UI sources still build the full safety key below.
	local playAreaEmpty=(playerAreaCardCount+playerAreaSkillCount)<1
	local hotStateKey=table.concat({gStates.turnNumber, tostring(gStates.tacticRemove), tostring(gStates.tacticShown), tostring(gStates.dayRound), tostring(gStates.tacticTwoState), tostring(gStates.tacticFourState), tostring(gStates.tacticSixState), tostring(gStates.skippedMove), tostring(gStates.preEndTurn), tostring(#gStates.powerStored), tostring(gStates.positionMageKnight[5]), tostring(playAreaEmpty)}, "|")
	if force~=true and hotPlayAreaOnly==true and outOfTurnUIStateKey~=nil and outOfTurnHotStateKey==hotStateKey then return false end
	local newOutOfTurnUIStateKey=buildOutOfTurnUIStateKey(playerAreaCardCount, playerAreaSkillCount)
	outOfTurnHotStateKey=hotStateKey
	if force~=true and outOfTurnUIStateKey==newOutOfTurnUIStateKey then return false end
	outOfTurnUIStateKey=newOutOfTurnUIStateKey
		UI.setAttribute("OutOfTurnActions", "active", "false")
	local count=0
	if gStates.tacticRemove==false and gStates.tacticShown==false then
		local currentPlayerHasPursuingMonster=false
		local pursuingStates=gStates.pursuingMonsters[turnOrder[gStates.turnNumber].mage]
		if pursuingStates~=nil then
			for _, state in pairs(pursuingStates) do
				if state~=nil and state.state=="Pursuing" then currentPlayerHasPursuingMonster=true break end
			end
		end
		local masterOfChaosObj=getObjectFromGUID(GUID.skill.masterOfChaos)
		local masterOfChaosPos=masterOfChaosObj~=nil and masterOfChaosObj.getPosition() or nil
		for a=1, #turnOrder, 1 do
			UI.setAttribute("Plunder"..tostring(turnOrder[a].seatPos), "active", "false")
			UI.setAttribute("Pursuit"..tostring(turnOrder[a].seatPos), "active", "false")
			UI.setAttribute("NightTactic2-"..tostring(turnOrder[a].seatPos), "active", "false")
			UI.setAttribute("NightTactic4-"..tostring(turnOrder[a].seatPos), "interactable", "false")
			UI.setAttribute("NightTactic4-"..tostring(turnOrder[a].seatPos), "active", "false")
			UI.setAttribute("NightTactic6Store"..tostring(turnOrder[a].seatPos), "active", "false")
			UI.setAttribute("NightTactic6Claim"..tostring(turnOrder[a].seatPos), "active", "false")
			UI.setAttribute("MasterOfChaos"..tostring(turnOrder[a].seatPos), "active", "false")
			for skillGUID, stats in pairs(gStates.motivationSkill) do
				UI.setAttribute(skillGUID.."-Motivation"..tostring(turnOrder[a].seatPos), "active", "false")
			end

			--Plunder Village Buttons
			if playerDropoutInactive(a)==false and turnOrder[a].mage~=gStates.positionMageKnight[5] and turnOrder[a].avatarLocation~=nil and turnOrder[a].avatarLocation=="village" and (deedPileCardCount[turnOrder[a].seatPos] or 0)>0 and (a~=gStates.turnNumber or (a==gStates.turnNumber and playerAreaCardCount+playerAreaSkillCount<1 and gStates.preEndTurn~=true)) and turnOrder[a].pillagedVillage~=true and apocalypseQuestVillagePlunderBlocked(a)~=true then
				UI.setAttribute("Plunder"..tostring(turnOrder[a].seatPos), "active", "true")
				UI.setAttribute("Plunder"..tostring(turnOrder[a].seatPos.."Text"), "text", joinLang({translateWord[turnOrder[a].mage], "{en} Plunders the Village{it} Saccheggia il Villaggio{ru} разграбляет деревню{zh-tw} 洗劫村莊{zh-cn} 洗劫村庄{ko} 마을약탈{es} Saquea la Aldea{fr} Pille le Village{pt-br} saqueia a Vila{de} Plündert das Dorf"}))
				UI.setAttribute("Plunder"..tostring(turnOrder[a].seatPos.."Image"), "color", positionToColor(a))
				count=count+1
			end

			--skip movement button.
			if playerDropoutInactive(a)==false and currentPlayerHasPursuingMonster==true and a==gStates.turnNumber and gStates.skippedMove==false and gStates.preEndTurn==false then
				local playerPos=mageKnightAvatarPosition(gStates.turnNumber) or {}
				if math.sqrt(((turnOrder[gStates.turnNumber].turnStartLoc.x-playerPos[1])^2)+((turnOrder[gStates.turnNumber].turnStartLoc.z-playerPos[3])^2))<1.5 then
					UI.setAttribute("Pursuit"..tostring(turnOrder[gStates.turnNumber].seatPos), "active", "true")
					UI.setAttribute("Pursuit"..tostring(turnOrder[gStates.turnNumber].seatPos.."Text"), "text", joinLang({translateWord[turnOrder[gStates.turnNumber].mage], "{en} skips their Move Phase{it} salta la fase di Movimento{ru} пропускает свою фазу движения{zh-tw} 跳過移動階段{zh-cn} 跳过移动阶段{ko} 이동 단계 건너뛰기{es} se salta su Fase de Movimiento{fr} saute sa Phase de Mouvement{pt-br} Pula sua fase de movimentação{de} überspringt seine Bewegungsphase"}))
					UI.setAttribute("Pursuit"..tostring(turnOrder[gStates.turnNumber].seatPos.."Image"), "color", positionToColor(a))
					count=count+1
				end
			end

			--Night tactic 2 buttons
			if playerDropoutInactive(a)==false and turnOrder[a].tactic==2 and gStates.dayRound==false and gStates.tacticTwoState~="Used" and turnOrder[a].mage~=gStates.positionMageKnight[5] then
				local found=(deedPileCardCount[turnOrder[a].seatPos] or 0)>0
				if found==false then
					UI.setAttribute("NightTactic2-"..tostring(turnOrder[a].seatPos), "active", "true")
					UI.setAttribute("NightTactic2-"..tostring(turnOrder[a].seatPos.."Text"), "text", joinLang({translateWord[turnOrder[a].mage], "{en} Uses Night Tactic 2{it} Usa la Tattica Notte 2{ru} Использует ночную Тактику 2{zh-tw} 使用戰術卡 2{zh-cn} 使用战术卡 2{ko} 밤 전략 2 사용{es} Usa Táctica de Noche 2{fr} Utilise de nuit 2{pt-br} Usa Tática da Noite 2{de} Benutzt Nacht-Taktik 2"}))
					UI.setAttribute("NightTactic2-"..tostring(turnOrder[a].seatPos.."Image"), "color", positionToColor(a))
					count=count+1
				end
			end

			--Night Tactic 4 Buttons
			if playerDropoutInactive(a)==false and turnOrder[a].tactic==4 and (a~=gStates.turnNumber or (a==gStates.turnNumber and playerAreaCardCount+playerAreaSkillCount<1)) and gStates.dayRound==false and gStates.tacticFourState~="Used" and turnOrder[a].mage~=gStates.positionMageKnight[5] then
				local deedDeckSize=deedPileCardCount[turnOrder[a].seatPos] or 0
				if deedDeckSize>0 then
					UI.setAttribute("NightTactic4-"..tostring(turnOrder[a].seatPos), "active", "true")
					UI.setAttribute("NightTactic4-"..tostring(turnOrder[a].seatPos.."Text"), "text", joinLang({translateWord[turnOrder[a].mage], "{en} Tactic 4 ReDraw {it} Tattica 4 - Ripesca {ru} Тактика 4 - Вытянуть {zh-tw} 戰術卡 4 - 重抽 {zh-cn} 战术卡 4 - 重抽 {ko} 전략 4 사용 {es} Táctica 4 Volver a Robar {fr} Tactique 4 Redessiner {pt-br} Tatica 4 Re-Compre {de} Taktik 4 Nachziehen ", deedDeckSize-turnOrder[a].deedCount, "{en} Card(s){it} Carte{ru} Карт(у/ы){zh-tw} 張卡{zh-cn} 张卡{ko} 장의 카드 {es} Carta(s){fr} Cartes){pt-br} Carta(s){de} Karte(n)"}))
					UI.setAttribute("NightTactic4-"..tostring(turnOrder[a].seatPos.."Image"), "color", positionToColor(a))
					count=count+1
					if turnOrder[a].deedCount<deedDeckSize and deedDeckSize-turnOrder[a].deedCount>0 and deedDeckSize-turnOrder[a].deedCount<6 then UI.setAttribute("NightTactic4-"..tostring(turnOrder[a].seatPos), "interactable", "true") end
				end
			end

			--Night Tactic 6 Buttons - and a~=gStates.turnNumber
			if playerDropoutInactive(a)==false and turnOrder[a].tactic==6 and (a~=gStates.turnNumber or (a==gStates.turnNumber and playerAreaCardCount+playerAreaSkillCount<1)) and gStates.dayRound==false and gStates.tacticSixState~="Stored" and gStates.tacticSixState~="Claiming" and gStates.tacticSixState~="Used" and turnOrder[a].mage~=gStates.positionMageKnight[5] then
				local found=(deedPileCardCount[turnOrder[a].seatPos] or 0)>0
				if found==true then
					UI.setAttribute("NightTactic6Store"..tostring(turnOrder[a].seatPos), "active", "true")
					UI.setAttribute("NightTactic6Store"..tostring(turnOrder[a].seatPos).."Text", "text", joinLang({translateWord[turnOrder[a].mage], "{en} Tactic 6 - Store a Card{it} Tattica 6 - Conserva una Carta{ru} Тактика 6 — Сберечь карту{zh-tw} 戰術卡 6 - 儲存一張卡牌{zh-cn} 战术卡 6 - 储存一张卡牌{ko} 전략 6 - 카드 비축{es} Táctica 6 - Almacenar Carta{fr} Tactique 6 - Stocker une Carte{pt-br} Tática 6 - Guardar uma Carta{de} Taktik 6 - Eine Karte aufbewahren"}))
					UI.setAttribute("NightTactic6Store"..tostring(turnOrder[a].seatPos).."Image", "color", positionToColor(a))
					count=count+1
				else nightTactic6({color="Black"}, "-1", "NightTactic6Claim"..tostring(turnOrder[a].seatPos)) end
				if #gStates.powerStored>0 then
					UI.setAttribute("NightTactic6Claim"..tostring(turnOrder[a].seatPos), "active", "true")
					UI.setAttribute("NightTactic6Claim"..tostring(turnOrder[a].seatPos).."Text", "text", joinLang({translateWord[turnOrder[a].mage], "{en} Tactic 6 - Claim {it} Tattica 6 - Prendi {ru} Тактика 6 - Забрать {zh-tw} 戰術卡 6 - 拿取 {zh-cn} 战术卡 6 - 拿取 {ko} 전략 6 사용 - {es} Táctica 6 - Reclamar {fr} Tactique 6 - Réclamation {pt-br} Tática 6 - Clamar {de} Taktik 6 – Anspruch ", tostring(#gStates.powerStored), "{en} Card(s){it} Carte{ru} Карт(у/ы){zh-tw} 張卡{zh-cn} 张卡{ko} 장의 카드 {es} Carta(s){fr} Cartes){pt-br} Carta(s){de} Karte(n)"}))
					UI.setAttribute("NightTactic6Claim"..tostring(turnOrder[a].seatPos).."Image", "color", positionToColor(a))
					count=count+1
				end
			end

			--Motivation Skills
			for skillGUID, stats in pairs(gStates.motivationSkill) do
				if playerDropoutInactive(a)==false and motivationSkillCanActivate(skillGUID,turnOrder[a].seatPos) then
						UI.setAttribute(skillGUID.."-Motivation"..tostring(turnOrder[a].seatPos), "active", "true")
						UI.setAttribute(skillGUID.."-Motivation"..tostring(turnOrder[a].seatPos).."Text", "text", joinLang({"{en}Use {it}Usa {ru}{zh-tw}使用{zh-cn}使用{ko}{es}Usa la Habilidad Motivación de {fr}Utilisez la compétence de motivation de {pt-br}Habilidade Motivacional de {de}Verwenden ", translateWord[skillTokens[skillGUID].mage], "{en}'s Motivation Skill{it}: Abilità Motivazione{ru} использует навык Мотивация{zh-tw}的激勵技能{zh-cn}的激励技能{ko}의 동기부여 스킬 사용{es}.{fr}.{pt-br}.{de}'s Motivations Fähigkeit"}))
						UI.setAttribute(skillGUID.."-Motivation"..tostring(turnOrder[a].seatPos), "tooltip", "Draw two cards")
						if a==motivationUniqueLowestFamePlayerIndex() then
							UI.setAttribute(skillGUID.."-Motivation"..tostring(turnOrder[a].seatPos).."Text", "text", joinLang({"{en}Use {it}Usa {ru}{zh-tw}使用{zh-cn}使用{ko}{es}Usa la Habilidad Motivación de {fr}Utilisez la compétence de motivation de {pt-br}Habilidade Motivacional de {de}Verwenden ", translateWord[skillTokens[skillGUID].mage], "{en}'s Motivation Skill (+){it}: Abilità Motivazione (+){ru} использует навык Мотивация (+){zh-tw}的激勵技能（+）{zh-cn}的激励技能（+）{ko}의 동기부여 스킬 사용 (+){es}. (+){fr}. (+){pt-br}. (+){de}'s Motivations Fähigkeit (+)"}))
							local motivationBonus=joinLangEnglish(stats.bonus)
							UI.setAttribute(skillGUID.."-Motivation"..tostring(turnOrder[a].seatPos), "tooltip", "Draw 2 Cards"..motivationBonus)
						end
						UI.setAttribute(skillGUID.."-Motivation"..tostring(turnOrder[a].seatPos).."Image", "color", positionToColor(a))
						count=count+1
				end
			end

			--Master of Chaos
			if playerDropoutInactive(a)==false and masterOfChaosPos~=nil and masterOfChaosPos[3]<-25 and math.floor(((masterOfChaosPos[1]+107.3)/40)+0.5)==turnOrder[a].seatPos and (a~=gStates.turnNumber or (a==gStates.turnNumber and playerAreaCardCount+playerAreaSkillCount<1)) and turnOrder[a].masterOfChaos=="available" and turnOrder[a].mage~=gStates.positionMageKnight[5] then
				UI.setAttribute("MasterOfChaos"..tostring(turnOrder[a].seatPos).."Text", "text", "{en}Increment 'Master of Chaos' Skill{it}Avanza l'Abilità Maestro del Caos{ru}Передвинуть навык «Мастер магии Хаоса»{zh-tw} 推進“混亂大師”技能{zh-cn} 推进“混乱大师”技能{ko} '혼돈의 달인' 스킬 한 칸 이동{es}Incrementa la Habilidad 'Maestro del Caos'{fr}Augmenter la Compétence 'Maître du Chaos'{pt-br}Incrementar a Habilidade 'Mestre do Caos'{de}Erhöht die Fertigkeit 'Meister des Chaos'")
				UI.setAttribute("MasterOfChaos"..tostring(turnOrder[a].seatPos), "active", "true")
				UI.setAttribute("MasterOfChaos"..tostring(turnOrder[a].seatPos).."Image", "color", positionToColor(a))
				count=count+1
			end
		end
	end
		if count>0 then
			UI.setAttribute("OutOfTurnActions", "active", "true")
			UI.setAttribute("OutOfTurnActions", "height", 35+(count*30))
			UI.setAttribute("OutOfTurnActionsSub", "height", 5+(count*30))
			UI.setAttribute("OutOfTurnActions", "offsetXY", "0 "..tostring(55+(count*30)))
		end
	return true
end

--Fame and reputation are cached in turnOrder and resynchronised only when their physical shields actually move.
function refreshPlayerFameFromShield(playerIndex)
	local player=turnOrder[playerIndex]
	if player==nil or player.mage==gStates.positionMageKnight[5] then return false end
	local shield=getObjectFromGUID(player.fameGUID)
	if shield==nil then return false end
	local position=shield.getPosition()
	local fameVerticle=math.ceil((topOfFameBoard-position[3])/heightOfFameBoard*gStates.rowsOnBoard)
	local levelRowFameQuantity=(((fameVerticle-1)*cellGainPerLevel)+normalCellAmount)
	local levelRowLength=(((fameVerticle-1)*gStates.rowLengthGainPerLevel)+gStates.normalRowLength)
	local fameHorizontal=math.ceil((position[1]-leftOfFameBoard)/levelRowLength*levelRowFameQuantity)
	local fameValue=(3*(fameVerticle-1)+2*(fameVerticle-2)*(fameVerticle-1)/2-1+fameHorizontal)+(gStates.scoreIfLooped*player.scoreLoop)
	local difference=fameValue-player.fame
	player.fame=fameValue
	if difference<-20 then player.scoreLoop=player.scoreLoop+1 player.fame=fameValue+gStates.scoreIfLooped end
	if difference>80 then player.scoreLoop=player.scoreLoop-1 player.fame=fameValue-gStates.scoreIfLooped end
	if player.scoreLoop>0 then shield.highlightOn({1, 0.9, 0}) end
	return true
end
function refreshPlayerReputationFromShield(playerIndex)
	local player=turnOrder[playerIndex]
	if player==nil or player.mage==gStates.positionMageKnight[5] then return false end
	for repValue, repDetail in pairs(reputationTable) do
		local zone=getObjectFromGUID(repDetail.repZone)
		if zone~=nil then
			for _, obj in pairs(zone.getObjects()) do
				if obj.guid==player.reputationGUID then player.reputation=repValue return true end
			end
		end
	end
	return false
end
function refreshAllPlayerFameReputationFromShields()
	for a=1, #turnOrder do
		if turnOrder[a].mage~=gStates.positionMageKnight[5] then
			refreshPlayerFameFromShield(a)
			refreshPlayerReputationFromShield(a)
		end
	end
end
function recordPlayerFameChange(playerIndex, amount)
	local player=turnOrder[playerIndex]
	if player==nil or amount==nil then return end
	player.fame=player.fame+amount
	player.scoreLoop=math.max(0, math.floor(player.fame/gStates.scoreIfLooped))
	local shield=getObjectFromGUID(player.fameGUID)
	if player.scoreLoop>0 and shield~=nil then shield.highlightOn({1, 0.9, 0}) end
end

function unitRecruitableAtCurrentLocation(playerIndex,card)
	local player=turnOrder[playerIndex]
	local data=card~=nil and gameCards[card.guid] or nil
	if player==nil or data==nil or data.recruit==nil then return true end
	local location=player.avatarLocation or ""
	if gStates.gameScenario=="The Hidden Valley Blitz" and location=="hidden valley" and hiddenValleyLiberated()~=true then return false end
	if gStates.gameScenario=="The Lost Relic Blitz" and (location:sub(1,4)=="city" or location=="Volkare's Camp") then return false end
	local campInteraction=volkareCampPlayerHexInfo(playerIndex)~=nil
	for _,recruitLocation in pairs(data.recruit) do
		if recruitLocation==location then return true end
		if recruitLocation==location:sub(1,4) or location=="city white" then return true end
		if gStates.gameScenario=="The Chaos Rift" and location=="keep" and recruitLocation=="village" then return true end
		if campInteraction==true and (recruitLocation=="keep" or recruitLocation=="village") then return true end
	end
	return false
end

local mainUIPause=nil
levelUpcalled=false
gameOver=false
local handMainTextCache=nil
local endTurnFameRepCache=nil
--City influence is only relevant while standing on a conquered city. Keep this lookup local to that case
--so normal Main UI refreshes do not add another map scan. Megapolis linked zones are de-duplicated.
local function currentCityShieldInfluence(player)
	if player==nil or player.mage==nil or player.defeatedCities==nil then return 0 end
	local shields=0
	local location=player.avatarLocation or ""
	if location:sub(1,4)=="city" or location:sub(1,6)=="raised" then
		local cityByLocation={["city blue"]=cityModel.blue,["raised blue"]=cityModel.blue,["city red"]=cityModel.red,["raised red"]=cityModel.red,
			["city green"]=cityModel.green,["raised green"]=cityModel.green,["city white"]=cityModel.white,["raised white"]=cityModel.white}
		local cityGUID=player.avatarSwapCity or cityByLocation[location]
		if cityGUID~=nil and player.defeatedCities[cityGUID]~=nil then
			local cityGUIDs={cityGUID}
			local cityData=gStates.cityMonsterQty~=nil and gStates.cityMonsterQty[cityGUID] or nil
			local pair=cityData~=nil and cityData.extra~=nil and cityData.extra.megapolisPair or nil
			if pair~=nil then
				if pair~=cityGUID then cityGUIDs[#cityGUIDs+1]=pair
				else
					for otherCity,otherData in pairs(gStates.cityMonsterQty) do if otherCity~=cityGUID and otherData.extra~=nil and otherData.extra.megapolisPair==cityGUID then cityGUIDs[#cityGUIDs+1]=otherCity break end end
				end
			end
			local seen={}
			for _,targetCity in ipairs(cityGUIDs) do
				for zoneGUID,details in pairs(cityScriptZones) do
					if details.cityGUID==targetCity then
						local zone=getObjectFromGUID(zoneGUID)
						if zone~=nil then for _,obj in pairs(zone.getObjects()) do if seen[obj.guid]~=true and isShieldObject(obj) and shieldOwner(obj)==player.mage then seen[obj.guid]=true shields=shields+1 end end end
						break
					end
				end
			end
		end
	end
	local playerIndex=nil
	for index,details in pairs(turnOrder) do if details==player then playerIndex=index break end end
	if playerIndex~=nil and volkareCampPlayerHexInfo(playerIndex)~=nil then shields=shields+volkareCampContributionShieldCount(playerIndex) end
	return shields
end

local function signedBonus(value)
	if value>0 then return "+"..tostring(value) end
	return tostring(value)
end

--Only inspect a Unit Area when that area actually changes; routine UI refreshes no longer scan it.
function separateCombinedUnitsInArea(seatPos)
	local zoneGUID=playerUnitAreas[seatPos]
	local unitArea=zoneGUID~=nil and getObjectFromGUID(zoneGUID) or nil
	if unitArea==nil then return end
	for _, unitObj in pairs(unitArea.getObjects()) do
		if unitObj.type=="Deck" and unitObj.getQuantity()==2 then
			local pos=unitObj.getPosition()
			if pos~=nil then
				unitObj.takeObject({position={pos[1]+0.8, pos[2]+0.1, pos[3]+0.8}})
			end
		end
	end
end

--Shared presentation layer for every scripted/non-player turn that borrows the centre Dummy panel.
--Gameplay stays in the owning system; these helpers only decide and render the current UI state.
local function automatedAttackResponseButton(id,textId,imageId,spec)
	if spec==nil then UI.setAttribute(id,"active","false") return end
	local visible=spec.active~=false
	local enabled=visible and spec.interactable~=false
	UI.setAttribute(id,"active",visible and "true" or "false")
	if spec.onClick~=nil then UI.setAttribute(id,"onClick",spec.onClick) end
	if spec.text~=nil then UI.setAttribute(textId,"text",spec.text) end
	UI.setAttribute(id,"tooltip",spec.tooltip or "")
	setUIButtonEnabled(id,enabled,imageId)
end

function automatedAttackResponseUI(spec)
	if spec==nil then UI.setAttribute("VolkareAttacked","active","false") return false end
	if spec.visible~=nil then UI.setAttribute("VolkareAttacked","active",spec.visible and "true" or "false") end
	automatedAttackResponseButton("VolkareAttackedFull","VolkareAttackedFullText","VolkareAttackedFullImage",spec.full)
	automatedAttackResponseButton("VolkareAttackedPartial","VolkareAttackedPartialText","VolkareAttackedPartialImage",spec.partial)
	automatedAttackResponseButton("VolkareRetreat","VolkareRetreatText","VolkareRetreatImage",spec.retreat)
	return spec.visible~=false
end

local function automatedPanelHasDeedCards(stats)
	if stats==nil or stats.seatPos==nil then return false end
	local cached=endRoundDeedHasCards[stats.seatPos]
	if cached~=nil then return cached end
	local count=readDeedPileCardCount(stats.seatPos)
	deedPileCardCount[stats.seatPos]=count
	endRoundDeedHasCards[stats.seatPos]=count>0
	return count>0
end

local function automatedPanelEndRoundText()
	if gStates.currentRound>=gStates.rounds then return "{en}Call End of Game{it}Dichiara Fine Partita{ru}Объявить конец игры{zh-tw}宣告遊戲結束{zh-cn}宣布游戏结束{ko}게임 종료 선언{es}Declarar Fin del Juego{fr}Déclarer la Fin de la Partie{pt-br}Declarar Fim do Jogo{de}Spielende Ausrufen" end
	return joinLang({"{en}Call End of Round {it}Dichiara Fine Round {ru}Объявить конец Раунда {zh-tw}聲明結束輪次 {zh-cn}声明结束轮次 {ko}라운드 종료 선언 {es}Llamar a Fin de Ronda {fr}Appel fin de Round{pt-br}Fim da Rodada {de}Ende der Runde Einläuten ",gStates.currentRound,"{en} of {it} di {ru} из {zh-tw} / {zh-cn} / {ko} / {es} / {fr} de {pt-br} de {de} von ",gStates.rounds})
end

function automatedProxyPanelSpec(stats,stateOverride)
	local state=stateOverride or gStates.proxyState or "Start"
	local spec={actor="proxy",onClick="proxyTurn",interactable=true,label="{en}Process Proxy{it}Esegui Proxy{ru}Ход прокси{zh-tw}代理玩家行動{zh-cn}代理玩家行动{ko}프록시 진행{es}Procesar Proxy{fr}Traiter le Proxy{pt-br}Processar Proxy{de}Proxy aktivieren"}
	local atStart=stateOverride==nil and stats.dummyProcessedThisTurn~=true
	if atStart and automatedPanelHasDeedCards(stats)==false and gStates.endRoundCalled==false and gStates.endGameAchieved=="false" then
		spec.onClick="PreEndRound"
		spec.label=automatedPanelEndRoundText()
		spec.notes="{en}The Proxy's Deed deck is empty. Call End of Round.{it}Il mazzo Gesta del Proxy è vuoto. Dichiara Fine Round.{ru}Колода действий Прокси пуста. Объявите конец Раунда.{zh-tw}代理玩家的行動牌庫已空。請宣告輪次結束。{zh-cn}代理玩家的行动牌库已空。请宣布轮次结束。{ko}프록시의 액션 덱이 비었습니다. 라운드 종료를 선언하세요.{es}El mazo de acciones del Proxy está vacío. Llama al Fin de Ronda.{fr}Le deck d'actions du Proxy est vide. Appelez la Fin du Round.{pt-br}O baralho de ações do Proxy está vazio. Declare o Fim da Rodada.{de}Das Aktionsdeck des Proxy ist leer. Ruft das Rundenende aus."
		return spec
	end
	if state=="Processing" then
		spec.label="{en}Processing Proxy...{it}Proxy in elaborazione...{ru}Обработка прокси...{zh-tw}代理玩家行動處理中...{zh-cn}代理玩家行动处理中...{ko}프록시 처리 중...{es}Procesando Proxy...{fr}Traitement du Proxy...{pt-br}Processando Proxy...{de}Proxy wird verarbeitet..."
		if stateOverride==nil then
			if gStates.proxyTurnReport~=nil then
				spec.notes=proxyTurnReportText("headline")
				spec.details=proxyTurnReportText("details")
			else
				spec.notes="Proxy is preparing their movement."
			end
		end
		spec.interactable=false
	elseif state=="PickDestination" or state=="PickRoute" or state=="PickCard" or state=="PickEnemy" or state=="PickMana" then
		local pending=gStates.proxyPendingChoice
		spec.label=proxyChoiceWaitingText~=nil and proxyChoiceWaitingText(pending~=nil and pending.type or nil) or "{en}Make Proxy Choice{it}Scegli per il Proxy{ru}Сделать выбор за Прокси{zh-tw}進行代理玩家選擇{zh-cn}进行代理玩家选择{ko}프록시 선택하기{es}Elegir por el Proxy{fr}Faire le choix du Proxy{pt-br}Fazer escolha do Proxy{de}Proxy-Auswahl treffen"
		spec.notes=proxyTurnReportText~=nil and proxyTurnReportText("headline") or ""
		spec.details=proxyTurnReportText~=nil and proxyTurnReportText("details") or nil
		spec.interactable=false
		if pending~=nil and pending.type=="mana" then spec.proxyManaChoice=pending end
	elseif state=="ReadyToEnd" then
		spec.label="{en}Proxy Processed{it}Proxy Completato{ru}Прокси обработан{zh-tw}代理玩家行動結束{zh-cn}代理玩家行动结束{ko}프록시 처리 완료{es}Proxy Procesado{fr}Proxy traité{pt-br}Proxy Processado{de}Proxy verarbeitet"
		spec.notes=proxyTurnReportText~=nil and proxyTurnReportText("headline") or ""
		spec.details=proxyTurnReportText~=nil and proxyTurnReportText("details") or nil
	else
		if stats.dummyProcessedThisTurn==true then
			spec.label="{en}Dummy Processed{it}Fittizio Completato{ru}Виртуальный игрок сходил{zh-tw}虛擬玩家行動結束{zh-cn}虚拟玩家行动结束{ko}진행 완료{es}Jugador Virtual Procesado{fr}Fantôme préparé{pt-br}Jog.Fictício Processado{de}Dummy verarbeitet"
			spec.interactable=false
		else
			spec.notes="{en}Proxy reveals its objective, calculates movement, then moves across the map and resolves its action.{it}Il Proxy rivela l'obiettivo, calcola il movimento, attraversa la mappa e risolve l'azione.{ru}Прокси раскрывает цель, рассчитывает движение, затем перемещается по карте и выполняет действие.{zh-tw}代理玩家會揭示目標、計算移動，然後在地圖上移動並執行行動。{zh-cn}代理玩家会揭示目标、计算移动，然后在地图上移动并执行行动。{ko}프록시는 목표를 공개하고 이동력을 계산한 뒤 지도에서 이동하고 행동을 해결합니다.{es}El Proxy revela su objetivo, calcula el movimiento, se desplaza por el mapa y resuelve su acción.{fr}Le Proxy révèle son objectif, calcule son déplacement, se déplace sur la carte puis résout son action.{pt-br}O Proxy revela seu objetivo, calcula o movimento, percorre o mapa e resolve sua ação.{de}Der Proxy deckt sein Ziel auf, berechnet seine Bewegung, bewegt sich über die Karte und führt seine Aktion aus."
		end
	end
	if gStates.tacticRemove==true or gStates.tacticShown==true then
		spec.details=nil -- Tactic instructions replace the turn report entirely.
		spec.notes="{en}Click the button in the Center to claim a random tactic.{it}Premi il pulsante al Centro per prendere una tattica casuale.{ru}Нажмите кнопку в центре, чтобы выбрать случайную Тактику.{zh-tw}點擊中間的按鈕來隨機選擇戰術卡。{zh-cn}点击中间的按钮来随机选择战术卡。{ko}중앙에 있는 버튼을 클릭하여 무작위 전략 카드를 고르세요.{es}Pulsar el Botón del Centro para Robar una Táctica al Azar.{fr}Cliquez sur le bouton dans le Centre pour réclamer une tactique aléatoire.{pt-br}Clique no botão no centro para pegar uma tática aleatória.{de}Klicken Sie auf die Schaltfläche in der Mitte, um eine zufällige Taktik zu fordern."
		if gStates.tacticRemove==true then spec.interactable=false end
	end
	return spec
end

local function automatedDummyPanelSpec(stats)
	local spec={actor="dummy",onClick="dummyTurn",interactable=true,label="{en}Process Dummy{it}Esegui Fittizio{ru}Ход виртуального игрока{zh-tw}虛擬玩家行動{zh-cn}虚拟玩家行动{ko}가상 플레이어 진행{es}Procesar Jugador Virtual{fr}Processus fantôme{pt-br}Processar Jog.Fictício{de}Dummy aktivieren"}
	if stats.dummyProcessedThisTurn~=true and automatedPanelHasDeedCards(stats)==false and gStates.endRoundCalled==false and gStates.endGameAchieved=="false" then
		spec.onClick="PreEndRound"
		spec.label=automatedPanelEndRoundText()
		spec.notes="{en}The Dummy's Deed deck is empty. Call End of Round.{it}Il mazzo Gesta del Fittizio è vuoto. Dichiara Fine Round.{ru}Колода действий виртуального игрока пуста. Объявите конец Раунда.{zh-tw}虛擬玩家的行動牌庫已空。請宣告輪次結束。{zh-cn}虚拟玩家的行动牌库已空。请宣布轮次结束。{ko}가상 플레이어의 액션 덱이 비었습니다. 라운드 종료를 선언하세요.{es}El mazo de acciones del Jugador Virtual está vacío. Llama al Fin de Ronda.{fr}Le deck d'actions du fantôme est vide. Appelez la Fin du Round.{pt-br}O baralho de ações do Jogador Fictício está vazio. Declare o Fim da Rodada.{de}Das Aktionsdeck des Dummys ist leer. Ruft das Rundenende aus."
		return spec
	end
	if stats.dummyProcessedThisTurn==true then
		spec.label="{en}Dummy Processed{it}Fittizio Completato{ru}Виртуальный игрок сходил{zh-tw}虛擬玩家行動結束{zh-cn}虚拟玩家行动结束{ko}진행 완료{es}Jugador Virtual Procesado{fr}Fantôme préparé{pt-br}Jog.Fictício Processado{de}Dummy verarbeitet"
		spec.interactable=false
	else
		spec.notes="{en}Dummy will draw three cards.\nHe then draws cards up to the amount of Crystals that match the third card.{it}Il Fittizio pesca tre carte.\nPoi pesca tante carte quanti sono i Cristalli del colore della terza carta.{ru}Виртуальный игрок вытащит три карты.\nЗатем он вытащит дополнительно столько карт, сколько он имеет Кристаллов цвета последней перевернутой карты.{zh-tw}虛擬玩家將抽三張牌。\n\n如果它有與第三張牌相同顏色的\n魔晶，則會再抽取等同於該顏色\n魔晶數量的卡牌。{zh-cn}虚拟玩家将抽三张牌。\n\n如果它有与第三张牌相同颜色的\n魔晶，则会再抽取等同于该颜色\n魔晶数量的卡牌。{ko}가상 플레이어의 더미에서\n카드 세 장을 뒤집습니다.\n가상 플레이어의 저장 칸에서, 마지막으로 뒤집힌 카드 색상과 동일한 수정의 개수 만큼 더 뒤집습니다.{es}El Jugador Virtual robará tres cartas\nDespués robará una carta más por cada cristal del color de la última carta robada.{fr}Le fantôme piochera trois cartes.\nIl pioche ensuite des cartes jusqu'à concurrence du nombre de cristaux correspondant à la troisième carte.{pt-br}Jog. Fictício comprará 3 cartas.\nEle então compra cartas equivalentes ao número de cristais que possui da cor da terceira carta.{de}Der Dummy zieht drei Karten.\nEr zieht dann Karten bis zu der Menge an Kristallen, die zur dritten Karte passen."
	end
	if gStates.tacticRemove==true or gStates.tacticShown==true then
		spec.notes="{en}Click the button in the Center to claim a random tactic.{it}Premi il pulsante al Centro per prendere una tattica casuale.{ru}Нажмите кнопку в центре, чтобы выбрать случайную Тактику.{zh-tw}點擊中間的按鈕來隨機選擇戰術卡。{zh-cn}点击中间的按钮来随机选择战术卡。{ko}중앙에 있는 버튼을 클릭하여 무작위 전략 카드를 고르세요.{es}Pulsar el Botón del Centro para Robar una Táctica al Azar.{fr}Cliquez sur le bouton dans le Centre pour réclamer une tactique aléatoire.{pt-br}Clique no botão no centro para pegar uma tática aleatória.{de}Klicken Sie auf die Schaltfläche in der Mitte, um eine zufällige Taktik zu fordern."
		if gStates.tacticRemove==true then spec.interactable=false end
	end
	return spec
end

local function automatedVolkarePanelSpec(stats)
	local state=gStates.volkareState or "Start"
	local spec={actor="volkare",onClick="volkareTurn",interactable=true,preserveResponse=true,label="{en}Process Volkare{it}Esegui Volkare{ru}Ход Волкара{zh-tw}沃卡里行動{zh-cn}沃卡里行动{ko}볼케어 진행{es}Procesar Volkare{fr}Processus Volkare{pt-br}Processar Volkare{de}Volkare Aktivieren"}
	if state=="Start" then
		spec.notes="{en}Volkare is close to fully programmed.<size=6>\n\n</size>If you feel he has moved incorrectly, unlock and move him where he should have gone.{it}Volkare è quasi completamente automatizzato.<size=6>\n\n</size>Se ritieni che si sia mosso male, sbloccalo e spostalo nella posizione corretta.{ru}Волкар почти полностью заскриптован.<size=6>\n\n</size>Если вы считаете, что он двигается неправильно, разблокируйте его и переместите туда, куда он должен был пойти.{zh-tw}沃卡里會完全按照腳本移動。<size=6>\n\n</size>如果你發現他走錯位置的話，\n將他解鎖並移動到正確的位置。{zh-cn}沃卡里会完全按照脚本移动。<size=6>\n\n</size>如果你发现他走错位置的话，\n将他解锁并移动到正确的位置。{ko}볼케어의 스크립트는 거의 문제을 일으키지 않으나,<size=6>\n\n</size>만약 잘못된다면 볼케어의 고정을 풀고 직접 원하는 곳에 놓으세요.{es}Volkare está cerca de estar completamente programado.\nSi crees que se ha movido incorrectamente, desbloquealo y muévelo a donde debería haberse movido.{fr}Volkare est presque entièrement programmé.<size=6>\n\n</size>Si vous pensez qu'il a mal bougé, déverrouillez-le et déplacez-le là où il aurait dû aller.{pt-br}Volkare está perto de ser completamente programado.<size=6>\n\n</size>Se você sentir que ele está morrendo de forma incorreta, desbloqueie-o e o mova para aonde ele deveria ter ido.{de}Volkare ist so gut wie fertig programmiert.<size=6>\n\n</size>Wenn Sie das Gefühl haben, dass er sich falsch bewegt hat, entsperren Sie ihn und bewegen Sie ihn dorthin, wo er hingehört."
	elseif state=="ReadyToEnd" then
		spec.label="{en}Volkare Processed{it}Volkare Completato{ru}Волкар сходил{zh-tw}沃卡里行動結束{zh-cn}沃卡里行动结束{ko}진행 완료{es}Volkare Procesado{fr}Volkare Traité{pt-br}Volkare Processado{de}Volkare Verarbeitet"
		spec.notes=gStates.blurb
	else
		spec.label="{en}Processing Volkare...{it}Volkare in elaborazione...{ru}Обработка Волкара...{zh-tw}沃卡里行動處理中...{zh-cn}沃卡里行动处理中...{ko}볼케어 처리 중...{es}Procesando Volkare...{fr}Traitement de Volkare...{pt-br}Processando Volkare...{de}Volkare wird verarbeitet..."
		spec.notes=gStates.blurb
		spec.interactable=false
	end
	if automatedPanelHasDeedCards(stats)==false and gStates.volkareWon==false and gStates.volkareFrenzied==true then
		if state=="Start" then
			spec.label="{en}Process Frenzied Volkare{it}Esegui Volkare Furioso{ru}Ход Волкара в состоянии Ярости{zh-tw}狂暴沃卡里行動{zh-cn}狂暴沃卡里行动{ko}볼케어(광폭) 진행{es}Procesar Volkare en Frenesí{fr}Processus Volkare Frénétique{pt-br}Processar Volkare em Frenesi{de}Rasender Volkare wird verarbeitet"
			spec.notes="{en}Volkare's Deck is Empty.\n-< FRENZY >-\nVolkare acts as if he drew a Blue Spell and doesn't Reroll any Die.{it}Il mazzo di Volkare è vuoto.\n-< FURIA >-\nVolkare agisce come se avesse pescato un Incantesimo Blu e non ritira alcun dado.{ru}Колода Волкара пуста.\n-< ЯРОСТЬ >-\nВолкар действует так, как будто он вытащил Синее Заклинание, и не перебрасывает кубики.{zh-tw}沃卡里牌的牌庫已空。\n-<狂暴>-\n接下來的每一回合，\n沃卡里視為翻開一張藍色法術卡\n來行動。（即移動或攻擊兩次）\n此次行動不重擲任何骰子。{zh-cn}沃卡里牌的牌库已空。\n-<狂暴>-\n接下来的每一回合，\n沃卡里视为翻开一张蓝色法术卡\n来行动。（即移动或攻击两次）\n此次行动不重掷任何骰子。{ko}볼케어의 더미가 비었습니다.\n-< 광폭 >-\n이제 볼케어는 파란색 마법을 뽑은 것처럼 행동하며, 주사위를 굴리지 않습니다.{es}El mazo de Volkare está vacío.\n-< FRENESÍ >-\nVolkare actúa como si hubiera robado un Hechizo Azul, y no vuelve a lanzar ningún dado.{fr}Le Deck de Volkare est vide.\n-< FRÈSIE >-\nVolkare agit comme s'il avait pioché un sort bleu et ne relance aucun dé.{pt-br}Deck do Volkare está vazio.\n-< FRENESI >-\nVolkare age como se ele tirasse um Feitiço azul e não re-rola nenhum dado.{de}Volkare Deck ist leer.\n-< FRENZY >-\nVolkare tut so, als ob er einen blauen Zauberspruch gezogen hätte und würfelt nicht neu."
		else
			spec.label="{en}Frenzied Volkare Processed{it}Volkare Furioso Completato{ru}Волкар в состоянии Ярости сходил{zh-tw}狂暴沃卡里行動結束{zh-cn}狂暴沃卡里行动结束{ko}진행 완료{es}Volkare en Frenesí Procesado{fr}Volkare Frénétique Traité{pt-br}Volkare em Frenesi Processado{de}Rasender Volkare verarbeitet"
		end
	end
	if gStates.tacticRemove==true or gStates.tacticShown==true then
		spec.notes="{en}Click the button in the Center to claim a random tactic.{it}Premi il pulsante al Centro per prendere una tattica casuale.{ru}Нажмите кнопку в центре, чтобы выбрать случайную Тактику.{zh-tw}點擊中間的按鈕來隨機選擇戰術卡。{zh-cn}点击中间的按钮来随机选择战术卡。{ko}중앙에 있는 버튼을 클릭하여 무작위 전략 카드를 고르세요.{es}Pulsar el Botón del Centro para Robar una Táctica al Azar.{fr}Cliquez sur le bouton dans le Centre pour réclamer une tactique aléatoire.{pt-br}Clique no botão no centro para pegar uma tática aleatória.{de}Klicken Sie auf die Schaltfläche in der Mitte, um eine zufällige Taktik zu fordern."
		if gStates.tacticRemove==true then spec.interactable=false end
	end
	if ((gStates.endRoundCalled==true and gStates.currentRound>=gStates.rounds) or gStates.volkareWon==true) and state=="Start" then
		spec.notes="{en}Final round of turns is complete. For most players this would have meant just flipping your Turn Order token back upright.{it}L'ultimo giro di turni è concluso. Per la maggior parte dei giocatori bastava rimettere scoperto il segnalino Ordine di Turno.{ru}Завершен последний круг ходов. Для большинства игроков это означало бы просто перевернуть жетон очередности хода обратно в вертикальное положение.{zh-tw}最後一輪的最終回合已結束。\n對於大多數玩家只需將你的順位\n標記翻轉回來即可。{zh-cn}最后一轮的最终回合已結束。\n對於大多数玩家只需将你的順位\n标记翻转回来即可。{ko}차례의 마지막 순서가 끝났습니다. 대부분의 플레이어들은 라운드 순서 토큰을 앞면으로 뒤집었을겁니다.{es}La Última Ronda de Turnos se ha completado. Para la mayoría de jugadores esto significa simplemente poner boca arriba el marcador de turno.{fr}Le dernier tour est terminé. Pour la plupart des joueurs, cela aurait signifié simplement retourner votre jeton Ordre du tour à la verticale.{pt-br}Rodada Final de turnos está completa. Para a maioria dos jogadores isso significa apenas virar sua ficha de ordem de turno de volta para cima.{de}Die letzte Zugrundelegung ist abgeschlossen. Für die meisten Spieler würde dies bedeuten, dass sie ihr Zugreihenfolgeplättchen einfach wieder umdrehen."
		if gStates.volkareReturnTimeoutLoss==true then spec.notes=gStates.blurb end
	end
	return spec
end

local function automatedCurrentPlayerPanelSpec()
	if gStates==nil or gStates.turnNumber==nil or turnOrder[gStates.turnNumber]==nil or gStates.positionMageKnight==nil then return nil end
	local stats=turnOrder[gStates.turnNumber]
	if stats.mage~=gStates.positionMageKnight[5] then return nil end
	if gStates.positionMageKnight[5]=="Volkare" then return automatedVolkarePanelSpec(stats) end
	if proxyPlayerIsActive~=nil and proxyPlayerIsActive()==true then return automatedProxyPanelSpec(stats) end
	return automatedDummyPanelSpec(stats)
end

function automatedMainPanelApply(spec)
	if spec==nil then
		UI.setAttribute("DummyTurn","active","false")
		UI.setAttribute("DummyChoiceButtons","active","false")
		automatedAttackResponseUI(nil)
		return false
	end
	if spec.preserveResponse~=true then
		if spec.responseSpec~=nil then automatedAttackResponseUI(spec.responseSpec) else automatedAttackResponseUI(nil) end
	end
	UI.setAttribute("ExtraTurnTactic","active","false")
	if spec.panelActive==false then
		UI.setAttribute("DummyTurn","active","false")
		UI.setAttribute("DummyChoiceButtons","active","false")
		return true
	end
	UI.setAttribute("DummyTurn","active","true")
	if spec.mainText~=nil then UI.setAttribute("MainGameNotes","text",spec.mainText) UI.setAttribute("MainGameNotes","color","white") end
	if spec.notes~=nil then UI.setAttribute("DummyNotes","Text",spec.notes) end
	-- Only Proxy reports split their objective and Move breakdown into a
	-- smaller dedicated label. Dummy and Volkare notes keep their old layout.
	local details=spec.actor=="proxy" and spec.details or nil
	UI.setAttribute("DummyDetails","active",details~=nil and details~="" and "true" or "false")
	if details~=nil and details~="" then UI.setAttribute("DummyDetails","Text",details) end
	if spec.actor=="proxy" and proxyManaChoiceUI~=nil then proxyManaChoiceUI(nil) else UI.setAttribute("DummyChoiceButtons","active","false") end
	UI.setAttribute("DummyButton","active",spec.buttonVisible==false and "false" or "true")
	if spec.onClick~=nil then UI.setAttribute("DummyButton","onClick",spec.onClick) end
	if spec.label~=nil then UI.setAttribute("DummyButtonText","Text",spec.label) end
	local enabled=spec.interactable~=false
	setUIButtonEnabled("DummyButton",enabled)
	if spec.proxyManaChoice~=nil and proxyManaChoiceUI~=nil then proxyManaChoiceUI(spec.proxyManaChoice) end
	return true
end

function automatedMainPanelRefresh(overrideSpec)
	local spec=overrideSpec
	--Against the Horsemen uses the same Automated Turn panel as Volkare's timeout loss.
	--Unlike Volkare, the final-turn owner may be a normal Mage Knight, so force the panel visible
	--instead of depending on the automated seat being the current turn when the loss is registered.
	if spec==nil and gStates~=nil and gStates.againstHorsemenTimeoutLoss==true then
		spec={
			actor="horsemen",
			onClick="layoutClaimedCards",
			interactable=true,
			label="{en}Game Over - Show Score{it}Partita Finita - Punteggio{ru}Игра окончена — показать счёт{zh-tw}遊戲結束－顯示分數{zh-cn}游戏结束－显示分数{ko}게임 종료 - 점수 보기{es}Fin de Partida - Mostrar Puntuación{fr}Partie Terminée - Afficher le Score{pt-br}Fim de Jogo - Mostrar Pontuação{de}Spiel Beendet - Wertung Anzeigen",
			notes=gStates.blurb,
			mainText="{en}<size=25>Against the Horsemen</size>{it}<size=25>Contro i Cavalieri</size>{ru}<size=25>Против Всадников</size>{zh-tw}<size=25>對抗四騎士</size>{zh-cn}<size=25>对抗四骑士</size>{ko}<size=25>묵시록의 기사들에 맞서</size>{es}<size=25>Contra los Jinetes</size>{fr}<size=25>Contre les Cavaliers</size>{pt-br}<size=25>Contra os Cavaleiros</size>{de}<size=25>Gegen die Reiter</size>"
		}
	end
	if spec==nil and gStates~=nil and gStates.apocalypseDragonTurnActive==true and apocalypseDragonMainUIPanelSpec~=nil then spec=apocalypseDragonMainUIPanelSpec() end
	if spec==nil and gStates~=nil and gStates.apocalypseHereHorsemenTurnActive==true and apocalypseIsHereMainUIPanelSpec~=nil then spec=apocalypseIsHereMainUIPanelSpec() end
	if spec==nil then spec=automatedCurrentPlayerPanelSpec() end
	return automatedMainPanelApply(spec)
end

-- Main UI refresh domains. mainUIUpdate remains coalesced through one delayed scheduler, but
-- each domain now owns one kind of presentation/state work instead of one monolithic renderer.
-- Unknown sources always take the full path; only sources known not to alter combat-area monsters
-- skip the expensive Fame/Reputation combat-object reconciliation.
local mainUINonCombatAccountingSources={
	["Card Entered Hand"]=true,
	-- Dealing calculated Wounds only changes hand/discard, never enemy rewards.
	["Combat Wounds applied"]=true,
	["Object entered into deed deck or discard"]=true,
	["Deed pile state changed"]=true,
	["Tactic 4 Hand Bonus Changed"]=true,
	["Value Adjusted"]=true,
	["Quest Score Marker Dropped"]=true,
	["Fame and Rep Shield Dropped"]=true,
	["Player Changed Colour"]=true,
	["Skill Claimed"]=true,
	["Motivation Skill activated"]=true,
	["Village Pillaged"]=true,
	["Quest Reputation loss"]=true,
	["Quest Reputation reward"]=true,
	["Rich Merchant Fame"]=true,
	["Quest Fame reward"]=true,
	["Quest reward gate cleared"]=true,
	["Quest Fame/Reputation reward"]=true,
	["Noble Warrior Black Fame"]=true,
	["The Execution Black Fame"]=true,
	["Guard Duty Black Fame"]=true,
	["Mine crystal pending"]=true,
	["Mine crystal claimed"]=true,
	["Need Token"]=true,
	["Tactic Togle"]=true,
	["Day Tactic 2 Used"]=true,
	["Night Tactic 2 Used"]=true,
	["night Tactic 4 Used"]=true,
	["Night Tactic 6 Stored"]=true,
	["Night Tactic 6 Claimed"]=true,
	["Fame Gain from exploring"]=true
}
local function setEndTurnText(text)
	UI.setAttribute("EndTurnButtonText","text",text)
	UI.setAttribute("EndTurnButtonAltText","text",text)
end

local function setEndTurnTooltip(text)
	UI.setAttribute("EndTurnButton","tooltip",text)
	UI.setAttribute("EndTurnButtonAlt","tooltip",text)
end

local function mainUIBuildRefreshContext(source)
	local currentPlayer=turnOrder[gStates.turnNumber]
	if currentPlayer==nil then return nil end
	local nextPlayer=nextTurnMerged("nextMage")
	local nextPlayerDetails=nextPlayer~=nil and turnOrder[nextPlayer] or nil
	--Seat/colour changes can arrive while TTS is between player registrations. A delayed UI refresh
	--must not dereference a transiently missing turn-order entry; the next normal refresh will rebuild it.
	if nextPlayerDetails==nil then return nil end
	local nextPlayerEndCalled=nextPlayerDetails.endCalled
	if nextPlayerEndCalled~=true and nextPlayerDetails.mage==gStates.positionMageKnight[5] then
		local nextNonDummy=nextTurnMerged("nextMageSkipDummy")
		local nextNonDummyDetails=nextNonDummy~=nil and turnOrder[nextNonDummy] or nil
		if nextNonDummyDetails~=nil then nextPlayerEndCalled=nextNonDummyDetails.endCalled end
	end

	--Normal final-turn completion is promoted to gStates.gameOver by nextTurnMerged("incrementTurn"),
	--after Rewards Claimed has finished the last player's cleanup.
	gameOver=gStates.gameOver==true or gStates.volkareWon==true
	--A new turn must not inherit stale membership from the previous cleanup.
	if source=="New Turn" then syncPlayAreaObjectState(currentPlayer.seatPos) end
	local playerAreaCardCount,playerAreaSkillCount=cachedPlayAreaCounts(currentPlayer.seatPos)
	return {
		source=source,
		currentPlayer=currentPlayer,
		nextPlayer=nextPlayer,
		nextPlayerEndCalled=nextPlayerEndCalled,
		gameOver=gameOver,
		currentPlayerGameEnder=currentPlayer.gameEnder==true,
		playerAreaCardCount=playerAreaCardCount,
		playerAreaSkillCount=playerAreaSkillCount,
		refreshCombatAccounting=mainUINonCombatAccountingSources[source]~=true
	}
end

local function mainUIRefreshOutOfTurn(context)
	local hot=context.source=="Object entered into play area" or context.source=="Object removed from zone"
	refreshOutOfTurnActions(context.playerAreaCardCount,context.playerAreaSkillCount,false,hot)
end

local function mainUIRefreshTurnControls(context)
	local nextPlayer=context.nextPlayer
	local nextPlayerEndCalled=context.nextPlayerEndCalled
	local currentPlayerGameEnder=context.currentPlayerGameEnder
	--change End turn button to say End Round on the last player turn
	setUIButtonEnabled("EndTurnButton",true)
	setEndTurnTooltip("At least one card must be played or discarded to 'End Your Turn'.")
	setUIButtonEnabled("EndTurnButtonAlt",true)
	setUIButtonEnabled("ExtraTurnTacticButton",true)
	UI.setAttribute("PreEndTurnText", "text", "{en}Rewards Claimed{it}Ricompense Prese{ru}Награды получены{zh-tw}獲得獎勵{zh-cn}获得奖励{ko}보상 처리 완료{es}Recompensas Reclamadas{fr}Récompenses réclamées{pt-br}Recompensas Coletadas{de}Belohnungen Beansprucht")
	local endText="{en}End Turn{it}Fine Turno{ru}Конец хода{zh-tw}結束回合{zh-cn}结束回合{ko}차례 종료{es}Fin de Turno{fr}Fin de Tour{pt-br}Fim de Turno{de}Zug Beenden"
	if nextPlayerEndCalled==true then
		endText="{en}End Turn and Round{it}Fine Turno e Round{ru}Конец хода и Раунда{zh-tw}結束回合及本輪次{zh-cn}结束回合及本轮次{ko}차례 및 라운드 종료{es}Fin de Turno y Ronda{fr}Fin du Tour et du Round{pt-br}Fim de Turno e Rodada{de}Zug und Runde Beenden" end
	if gStates.endGameAchieved=="true" and ((gStates.finalTurnReason=="victory" and currentPlayerGameEnder==true) or (gStates.finalTurnReason=="endRound" and nextPlayerEndCalled==true))==true then
		endText="{en}End Game{it}Fine Partita{ru}Конец игры{zh-tw}結束遊戲{zh-cn}结束游戏{ko}게임 종료{es}Fin del Juego{fr}Fin du Jeu{pt-br}Fim de Jogo{de}Spiel Beenden" end
	local nextIsCoopAssaulter=gStates.coopAssaultPhase=="combat" and gStates.coopAssaultParticipants~=nil and gStates.coopAssaultParticipants[nextPlayer]~=nil
	local nextTurnToken=nextIsCoopAssaulter and getObjectFromGUID(turnOrder[nextPlayer].turnOrderTokenGUID) or nil
	if nextIsCoopAssaulter and turnOrder[nextPlayer].mage~=gStates.positionMageKnight[5] and nextTurnToken~=nil and nextTurnToken.is_face_down==true then
		endText="{en}Next Assaulter{it}Prossimo Assaltante{ru}Следующий штурмующий{zh-tw}換下一個襲擊者{zh-cn}换下一个袭击者{ko}다음 강습자{es}Siguiente Asaltante{fr}Prochain Agresseur{pt-br}Próximo Invasor{de}Nächster Spieler" end
	setEndTurnText(endText)
end

local function mainUIRefreshPlayerState(context)
	local fameForUp=0
	if turnOrder[gStates.turnNumber].mage==gStates.positionMageKnight[5] then
		if scenarioList[gStates.scenarioRef][gStates.playersRef].dummyTacticSelection=="F" then turnOrder[gStates.turnNumber].fame=-1 else turnOrder[gStates.turnNumber].fame=999 end
		return {automated=true,currentPlayer=turnOrder[gStates.turnNumber],fameForUp=0}
	end

	if againstDragonAttendanceUIRefresh==nil or againstDragonAttendanceUIRefresh()~=true then UI.setAttribute("VolkareAttacked", "active", "false") end
	--Reputation is cached when its shield moves; no reputation-track zone scan is needed here.
	--Resource Tracker is manually controlled by the player; mainUIUpdate does not redraw it.

	--Work out how much more fame is needed until a level up is required.
	--Fame is already cached when the shield moves, so derive its board row instead of rereading the physical shield.
	local currentPlayer=turnOrder[gStates.turnNumber]
	local boardFame=currentPlayer.fame-(gStates.scoreIfLooped*currentPlayer.scoreLoop)
	if boardFame<0 then boardFame=0 end
	local fameVerticle=math.floor(math.sqrt(boardFame+1))
	if fameVerticle>gStates.rowsOnBoard then fameVerticle=gStates.rowsOnBoard end
	if currentPlayer.level==nil then currentPlayer.level=0 end
	if currentPlayer.level<gStates.rowsOnBoard then
		local fameToLevel=math.floor(math.sqrt(currentPlayer.fame+1))
		if fameToLevel>gStates.rowsOnBoard then fameToLevel=gStates.rowsOnBoard end
		if fameVerticle<gStates.rowsOnBoard then fameForUp=((fameToLevel+1)*(fameToLevel+1))-1-currentPlayer.fame end
		--see if the current fame value would cause a level up
		currentPlayer.levelUp=0
		if fameToLevel>currentPlayer.level then
			if fameToLevel==2 or fameToLevel==4 or fameToLevel==6 or fameToLevel==8 or fameToLevel==10 or fameToLevel==12 or fameToLevel-currentPlayer.level>1 then gStates.levelingUp=true end
			currentPlayer.levelUp=fameToLevel-currentPlayer.level
			if gStates.preEndTurn==true and gStates.coopAssaultPhase~="combat" and levelUpcalled==false then levelUpcalled=true processPlayerLevelUps(gStates.turnNumber) end
		end
	end


	--Read all objects found in play area. Used to decide on off states of "End.." buttons, plus fame and rep gains
	local avatarLocation=turnOrder[gStates.turnNumber].avatarLocation
	if context.refreshCombatAccounting==true then
		for a, b in pairs(gStates.gainList) do b.exists=false end
	if gStates.preEndTurn==false then
		local hiddenValleyKeep=false
		for _, obj in pairs(playerCombatObjects(turnOrder[gStates.turnNumber].seatPos)) do
			--Read Monster tokens in the current player's Play/Unit areas and update fame and reputation gain values.
			if monsterPugs[obj.guid]~=nil and gStates.summonStates[obj.guid]~="summoned" and monsterPugs[obj.guid].pugType~="possessed" then
				local doMath=false
				local cityRepLoss=false
				for cityguid, monsters in pairs(gStates.cityMonsterQty) do
					if monsters[obj.guid]=="alive" then cityRepLoss=true break end
				end
				--If no entry found create a new entry for this token
				if gStates.gainList[obj.guid]==nil then
					--record token orientation and do the math if face up.
					gStates.gainList[obj.guid]={exists=true, siteRepLoss=0, keepHalfFame=false}
					local dragonPerks=gStates.monsterPerks[obj.guid]
					gStates.gainList[obj.guid].dragonCustomFame=dragonPerks~=nil
						and (dragonPerks.dragonAirborne==true or dragonPerks.dragonGround==true)
					if combatEnemyTokenDefeated(obj) or combatBossPartialRewardEligible(obj.guid) then
						gStates.gainList[obj.guid].tokenDirection=1
						doMath=true
					else
						gStates.gainList[obj.guid].tokenDirection=-1
					end
					--store leader overkil value
					if obj.guid==darkCrusader.token or obj.guid==elementalist.token then gStates.gainList[obj.guid].overkill=0 end
					--just existing is enough orientation has no effect
					--city rep loss
					for cityguid, monsters in pairs(gStates.cityMonsterQty) do
						if cityguid~=darkCrusader.terrainHex and cityguid~=elementalist.terrainHex and cityguid~=volkare.model and cityguid~=volkare.terrainHex and monsters[obj.guid]=="alive" and gStates.gainList[cityguid]==nil then
							gStates.gainList[cityguid]={exists=true}
							fameReputationSetReversiblePending(gStates.turnNumber,gStates.gainList[cityguid],"cityAssault",-1)
							if monsters.extra.megapolisPair~=nil and monsters.extra.megapolisPair~=cityguid then gStates.gainList[monsters.extra.megapolisPair]={exists=true} end
							break
						end
					end
					--Mage Tower and keep rep loss
					local count=0
					for c, d in pairs(gStates.gainList) do
						if c==gStates.hiddenValleyKeep[1] or c==gStates.hiddenValleyKeep[2] then count=count+1 end
					end
					if count==2 then hiddenValleyKeep=true end
					if cityRepLoss==false and gStates.gameScenario~="Conquer and Hold" and
					   ((monsterPugs[obj.guid].pugType=="gray" and avatarLocation=="keep") or
						   (monsterPugs[obj.guid].pugType=="purple" and avatarLocation=="mage tower") or
					   ((obj.guid==gStates.hiddenValleyKeep[1] or obj.guid==gStates.hiddenValleyKeep[2]) and hiddenValleyKeep==false)) then
						local siteApplied=fameReputationSetReversiblePending(gStates.turnNumber,gStates.gainList[obj.guid],"siteAssault",-1)
						gStates.gainList[obj.guid].siteRepLoss=math.max(0,-siteApplied)
						if obj.guid==gStates.hiddenValleyKeep[1] or obj.guid==gStates.hiddenValleyKeep[2] then hiddenValleyKeep=true end
					end
					--monastery rep loss
					if avatarLocation~=nil then
						if monsterPugs[obj.guid].pugType=="purple" and gStates.monsterPlayLocation[obj.guid]==nil and avatarLocation=="monastery" then
							local monasteryApplied=fameReputationSetReversiblePending(gStates.turnNumber,gStates.gainList[obj.guid],"siteAssault",-3)
							gStates.gainList[obj.guid].siteRepLoss=math.max(0,-monasteryApplied)
						end
					end
					--Keep defenders use half Fame; remember this so reset does not depend on the avatar still being on the Keep.
					gStates.gainList[obj.guid].keepHalfFame=
                        (gStates.monsterPlayLocation[obj.guid]==nil and monsterPugs[obj.guid].pugType=="gray" and avatarLocation=="keep")
                        or (gStates.gameScenario=="The Council versus the Apocalypse" and avatarLocation=="mage tower"
                            and monsterPugs[obj.guid].pugType=="purple"
                            and councilApocalypseSiteOwnerAt(mageKnightAvatarPosition(gStates.turnNumber))~=nil)
				end
				--existing token found, but it has been flipped
				local defeatedNow=combatEnemyTokenDefeated(obj)
					or combatBossPartialRewardEligible(obj.guid)
				if (defeatedNow and gStates.gainList[obj.guid].tokenDirection==-1)
				or (not defeatedNow and gStates.gainList[obj.guid].tokenDirection==1) then
					gStates.gainList[obj.guid].tokenDirection=gStates.gainList[obj.guid].tokenDirection*-1
					doMath=true
				end
				--mines liberation corect fame and rep
				local minesLibMonster=false
				for terrainguid, monsters in pairs(gStates.mineMonsterQty) do
					if monsters[obj.guid]~=nil and gStates.gameScenario~="The Hidden Valley Blitz" then
						minesLibMonster=true--current monster has come from a mine
						if gStates.gameScenario~="The Realm of the Dead Blitz" then
							for monsterGUID, state in pairs(monsters) do
								if monsterGUID~=obj.guid then--found second mine monster
									if (state=="alive" and gStates.gainList[monsterGUID]~=nil) or state=="dead" then
										local x=1
										if terrainTiles[terrainguid].tileType=="core" then x=2 end--and gStates.gameScenario~="Mines Liberation"
										if gStates.gainList[terrainguid]==nil then
											gStates.gainList[terrainguid]={exists=true}
											gStates.gainList[terrainguid].tokenDirection=-1
											if gStates.gainList[obj.guid].tokenDirection==1 and (state=="dead" or gStates.gainList[monsterGUID].tokenDirection==1) then
												gStates.gainList[terrainguid].tokenDirection=1
												local mineRep=gStates.gainList[terrainguid].tokenDirection==1 and x or 0
												fameReputationSetReversiblePending(gStates.turnNumber,gStates.gainList[terrainguid],"mineLiberation",mineRep)
											end
										else
											gStates.gainList[terrainguid].exists=true
											if (gStates.gainList[obj.guid].tokenDirection==1 and (state=="dead" or gStates.gainList[monsterGUID].tokenDirection==1) and gStates.gainList[terrainguid].tokenDirection==-1)
											or ((gStates.gainList[obj.guid].tokenDirection==-1 or (state=="alive" and gStates.gainList[monsterGUID].tokenDirection==-1)) and gStates.gainList[terrainguid].tokenDirection==1) then
												gStates.gainList[terrainguid].tokenDirection=gStates.gainList[terrainguid].tokenDirection*-1
												local mineRep=gStates.gainList[terrainguid].tokenDirection==1 and x or 0
												fameReputationSetReversiblePending(gStates.turnNumber,gStates.gainList[terrainguid],"mineLiberation",mineRep)
											end
										end
										break
									end
								end
							end
						end
						break
					end
				end
				--Check if leader Overkill Changed
				if gStates.gainList[obj.guid].overkill~=nil and gStates.gainList[obj.guid].overkill~=gStates.leaderOverkill and defeatedNow then doMath=true end
				--if allowed add or subtract fame and reputation
				if doMath==true then
					--All tokens Fame
					if gStates.gainList[obj.guid].keepHalfFame==true then
						turnOrder[gStates.turnNumber].fameGain=turnOrder[gStates.turnNumber].fameGain+(math.ceil((tonumber(monsterPugs[obj.guid].fame) or 0)/2)*gStates.gainList[obj.guid].tokenDirection)
					else
						local multiple=1
						if obj.guid==darkCrusader.token or obj.guid==elementalist.token then
							if gStates.gainList[obj.guid].overkill~=gStates.leaderOverkill then turnOrder[gStates.turnNumber].fameGain=turnOrder[gStates.turnNumber].fameGain-((tonumber(monsterPugs[obj.guid].fame) or 0)*gStates.gainList[obj.guid].overkill) end
							multiple=gStates.leaderOverkill
							gStates.gainList[obj.guid].overkill=gStates.leaderOverkill
						end
						if gStates.druidNightsSummon~=nil then multiple=2 end
						local perks=0
						if gStates.monsterPerks[obj.guid]~=nil and gStates.monsterPerks[obj.guid].fame~=nil then perks=gStates.monsterPerks[obj.guid].fame end
						local questFame=(tonumber(monsterPugs[obj.guid].fame) or 0)+perks
						--Dragon heads use custom reward resolution: airborne gives Round Fame once, while
						--landed heads give 1 Fame for each selected level reduction at combat cleanup.
						if gStates.monsterPerks[obj.guid]~=nil and (gStates.monsterPerks[obj.guid].dragonAirborne==true or gStates.monsterPerks[obj.guid].dragonGround==true) then questFame=0 end
						if gStates.monsterPerks[obj.guid]~=nil and gStates.monsterPerks[obj.guid].questHalfFame==true then questFame=math.ceil(questFame/2) end
						turnOrder[gStates.turnNumber].fameGain=turnOrder[gStates.turnNumber].fameGain+(questFame*multiple*gStates.gainList[obj.guid].tokenDirection)
					end
					local rewardPug,rewardPerk=monsterFactionRewardFameFallback(obj.guid)
					if rewardPug>0 or rewardPerk>0 then
						turnOrder[gStates.turnNumber].fameGain=turnOrder[gStates.turnNumber].fameGain+((rewardPug+rewardPerk)*gStates.gainList[obj.guid].tokenDirection)
						if gStates.druidNightsSummon~=nil then turnOrder[gStates.turnNumber].fameGain=turnOrder[gStates.turnNumber].fameGain+(rewardPug*gStates.gainList[obj.guid].tokenDirection) end
					end
					--Rampaging Reputation
					if gStates.rampagingMonsters~=nil and gStates.rampagingMonsters[obj.guid]==true and minesLibMonster==false and cityRepLoss==false and (gStates.ruinMonsters==nil or gStates.ruinMonsters[obj.guid]==nil) and
						(gStates.volkarePursuitEnemies==nil or gStates.volkarePursuitEnemies[obj.guid]~=true) and
						obj.guid~=gStates.hiddenValleyKeep[1] and obj.guid~=gStates.hiddenValleyKeep[2] then
						local rampageRep=0
						if monsterPugs[obj.guid].pugType=="green" or monsterPugs[obj.guid].pugType=="tan" then rampageRep=1 end --More Rampage! can add tan rampagers.
						if monsterPugs[obj.guid].pugType=="red" and gStates.gameScenario~="The Lost Relic Blitz" then rampageRep=2 end
						fameReputationSetReversiblePending(gStates.turnNumber,gStates.gainList[obj.guid],"rampaging",gStates.gainList[obj.guid].tokenDirection==1 and rampageRep or 0)
					end
					--add hero and thug reputation
					if monsterPugs[obj.guid].reputation~=nil and (gStates.volkarePursuitEnemies==nil or gStates.volkarePursuitEnemies[obj.guid]~=true) then
						local printedRep=gStates.gainList[obj.guid].tokenDirection==1 and monsterPugs[obj.guid].reputation or 0
						fameReputationSetReversiblePending(gStates.turnNumber,gStates.gainList[obj.guid],"printed",printedRep)
					end
				end
				gStates.gainList[obj.guid].exists=true
			end
		end
		--if a token has been removed subtract it's values
		hiddenValleyKeep=false
		for a, b in pairs(gStates.gainList) do
			if b.exists==false and monsterPugs[a]~=nil then
				local cityRepLoss=false
				for cityguid, monsters in pairs(gStates.cityMonsterQty) do
					if monsters[a]=="alive" then cityRepLoss=true break end
				end
				if b.tokenDirection==1 then
					--fame
					if b.keepHalfFame==true then
						turnOrder[gStates.turnNumber].fameGain=turnOrder[gStates.turnNumber].fameGain-math.ceil((tonumber(monsterPugs[a].fame) or 0)/2)
					else
						local multiple=1
						if a==darkCrusader.token or a==elementalist.token then
							multiple=b.overkill or gStates.leaderOverkill
						end
						if gStates.druidNightsSummon~=nil then multiple=2 end
						local perks=0
						if gStates.monsterPerks[a]~=nil and gStates.monsterPerks[a].fame~=nil then perks=gStates.monsterPerks[a].fame end
						local questFame=(tonumber(monsterPugs[a].fame) or 0)+perks
						--Dragon rewards are owned by their custom combat tracker. Mirror the add-side suppression
						--here so removing a Dragon head cannot subtract ordinary monster Fame behind its back.
						if b.dragonCustomFame==true or
							(gStates.monsterPerks[a]~=nil and (gStates.monsterPerks[a].dragonAirborne==true or gStates.monsterPerks[a].dragonGround==true)) then questFame=0 end
						if gStates.monsterPerks[a]~=nil and gStates.monsterPerks[a].questHalfFame==true then questFame=math.ceil(questFame/2) end
						turnOrder[gStates.turnNumber].fameGain=turnOrder[gStates.turnNumber].fameGain-(questFame*multiple)
					end
					local rewardPug,rewardPerk=monsterFactionRewardFameFallback(a)
					if rewardPug>0 or rewardPerk>0 then
						turnOrder[gStates.turnNumber].fameGain=turnOrder[gStates.turnNumber].fameGain-rewardPug-rewardPerk
						if gStates.druidNightsSummon~=nil then turnOrder[gStates.turnNumber].fameGain=turnOrder[gStates.turnNumber].fameGain-rewardPug end
					end
					--Mine Liberation Reputation gStates.gameScenario=="Mines Liberation"
					local minesLibMonster=false
					for terrainguid, monsters in pairs(gStates.mineMonsterQty) do
						if monsters[a]~=nil then
							minesLibMonster=true--current monster has come from a mine
							if gStates.gainList[terrainguid]~=nil and gStates.gainList[terrainguid].tokenDirection==1 then
								local x=1
								if terrainTiles[terrainguid].tileType=="core" then x=2 end
								fameReputationSetReversiblePending(gStates.turnNumber,gStates.gainList[terrainguid],"mineLiberation",0)
								gStates.gainList[terrainguid]=nil
							end
							break
						end
					end
					--Rampaging reputation
					if gStates.rampagingMonsters~=nil and gStates.rampagingMonsters[a]==true and minesLibMonster==false and cityRepLoss==false and (gStates.ruinMonsters==nil or gStates.ruinMonsters[a]==nil) and
						(gStates.volkarePursuitEnemies==nil or gStates.volkarePursuitEnemies[a]~=true) and
						a~=gStates.hiddenValleyKeep[1] and a~=gStates.hiddenValleyKeep[2] then
						fameReputationSetReversiblePending(gStates.turnNumber,b,"rampaging",0)
					end
					--Hero and thug reputation
					if monsterPugs[a].reputation~=nil and (gStates.volkarePursuitEnemies==nil or gStates.volkarePursuitEnemies[a]~=true) then fameReputationSetReversiblePending(gStates.turnNumber,b,"printed",0) end
				end
				--City monsters
				for cityguid, monsters in pairs(gStates.cityMonsterQty) do
					if cityguid~=darkCrusader.terrainHex and cityguid~=elementalist.terrainHex and monsters[a]=="alive" and gStates.gainList[cityguid]~=nil then
						local found=false
						for monsterGUID, state in pairs(monsters) do
							if gStates.gainList[monsterGUID]~=nil then
								if gStates.gainList[monsterGUID].exists==true then found=true end
							end
						end
						if found==false then
							fameReputationSetReversiblePending(gStates.turnNumber,gStates.gainList[cityguid],"cityAssault",0)
							gStates.gainList[cityguid]=nil
							if monsters.extra.megapolisPair~=nil and monsters.extra.megapolisPair~=cityguid then gStates.gainList[monsters.extra.megapolisPair]=nil end
						end
						break
					end
				end
				--Refund a cancelled site's temporary penalty only while combat accounting is still pending.
				--After pre-end-turn begins (or Fame/Reputation has committed), removing defeated
				--enemies is cleanup, not a cancellation; refunding would undo an earned loss.
				--The avatar may already have moved when a pending assault is cancelled.
				local sitePenaltyCommitted=gStates.fameRepCommitted~=nil and gStates.fameRepCommitted[gStates.turnNumber]~=nil
				if (b.siteRepLoss or 0)>0 and gStates.preEndTurn~=true and sitePenaltyCommitted~=true then
					turnOrder[gStates.turnNumber].repGain=turnOrder[gStates.turnNumber].repGain+b.siteRepLoss
				end
				gStates.gainList[a]=nil
			end
		end
		--Cap the gain values if exceeding limits
		if turnOrder[gStates.turnNumber].fameGain<0 then turnOrder[gStates.turnNumber].fameGain=0 end
	end
	end

	return {
		automated=false,currentPlayer=currentPlayer,fameForUp=fameForUp,
		fameVerticle=fameVerticle,avatarLocation=avatarLocation
	}
end

local function mainUIRefreshLevelUpTurnText(context,playerState)
	if playerState.automated==true then return end
	local fameForUp=playerState.fameForUp or 0
	local fameVerticle=playerState.fameVerticle or 0
	local nextPlayerEndCalled=context.nextPlayerEndCalled
	--Change End turn button text if level up expected
	if gStates.coopAssaultPhase~="combat" and (fameForUp<=turnOrder[gStates.turnNumber].fameGain or turnOrder[gStates.turnNumber].levelUp>0) and turnOrder[gStates.turnNumber].fame<gStates.scoreIfLooped and fameVerticle<gStates.rowsOnBoard then
		setEndTurnText("{en}End Turn & Level Up{it}Fine Turno e Livello Su{ru}Конец хода и Повышение уровня{zh-tw}結束回合並升級{zh-cn}结束回合并升级{ko}차례 종료 & 레벨 업{es}Fin de turno y Subir Nivel{fr}Fin du Tour et Level Up{pt-br}Finalizar Turno e Subir Nível{de}Zug beenden und aufleveln")
		local expectedFame=turnOrder[gStates.turnNumber].fame+turnOrder[gStates.turnNumber].fameGain
		local excessLevels=math.floor(math.sqrt(expectedFame+1))-turnOrder[gStates.turnNumber].level
		expectedFame=expectedFame+(1*excessLevels*gStates.blitz)
		excessLevels=math.floor(math.sqrt(expectedFame+1))-turnOrder[gStates.turnNumber].level
		if excessLevels>1 then
			setEndTurnText(joinLang({"{en}End Turn & {it}Fine Turno e {ru}Конец хода и {zh-tw}結束回合 & {zh-cn}结束回合 & {ko}차례 종료 & {es}Fin de Turno & {fr}Fin du tour & {pt-br}Fim do turno & {de}Zug beenden & ", excessLevels, "{en} Level Ups{it} Avanzamenti{ru} Повышения уровня{zh-tw} 等提升{zh-cn} 等提升{ko} 레벨 업{es} Subidas de nivel{fr} Montée en niveau{pt-br} Subidas de nível{de}Stufenaufstiege"}))
		end
		if nextPlayerEndCalled==true then
			setEndTurnText("{en}End Turn, Rnd & Lev Up{it}Fine Turno, Round e Livello{ru}Завершить ход, раунд и повысить уровень{zh-tw}結束回合、回合輪並升級{zh-cn}结束回合、回合轮并升级{ko}턴·라운드 종료 및 레벨업{es}Fin de Turno, Ronda y Subir Nivel{fr}Fin du Tour, de la Manche et Niveau +{pt-br}Fim do Turno, Rodada e Subir Nível{de}Zug & Runde beenden, Stufe aufsteigen")
			if excessLevels>1 then
				setEndTurnText(joinLang({"{en}End Turn, Rnd & {it}Fine Turno, Round e {ru}Конец хода, Раунда и {zh-tw}結束回合，輪次 & {zh-cn}结束回合，轮次 & {ko}차례 및 라운드 종료 & {es}Fin de turno, ronda y {fr}Fin du tour, Rnd & {pt-br}Fim de turno, ronda & {de}Zug, Runde beenden & ", excessLevels, "{en} Level Ups{it} Avanzamenti{ru} Повышения уровня{zh-tw} 等提升{zh-cn} 等提升{ko} 레벨 업{es} Subidas de nivel{fr} Montée en niveau{pt-br} Subidas de nível{de}Stufenaufstiege"}))
			end
		end
	end


end

local function defeatedElementalistRampagerThisTurn()
	if gStates.gameScenario~="The Hidden Valley Blitz" then return false end
	for guid, gain in pairs(gStates.gainList or {}) do
		if gain.tokenDirection==1 and gStates.rampagingMonsters~=nil and gStates.rampagingMonsters[guid]==true and monsterEffectiveFaction(guid)=="Elem" then return true end
	end
	return false
end

function rewardClaimSoftLockTintRefresh(playerIndex)
	local rewardSoftLockTint=rewardClaimSoftLockPending~=nil and rewardClaimSoftLockPending(playerIndex)
	UI.setAttribute("PreEndTurnImage","color",rewardSoftLockTint and "rgb(1,0.86,0.68)" or "white")
	return rewardSoftLockTint
end

local function mainUIRefreshRewardChecklist(context,playerState)
	if playerState.automated==true then return end
	local currentPlayer=playerState.currentPlayer
	local avatarLocation=playerState.avatarLocation
	local gameOver=context.gameOver
	--Change Reward text to be player location sensitive
	local rewardChecklistActive=(gStates.preEndTurn==true and gStates.coopAssaultPhase~="combat") or gameOver==true
	if rewardChecklistActive then
		local count=1
		local rewardText="{en}Have you:-\n{it}Hai già:\n{ru}Проверьте, что вы:-\n{zh-tw}你是否已經：\n{zh-cn}你是否已经：\n{ko}차례 종료 과정 진행:-\n{es}Has:-\n{fr}Avez-vous:-\n{pt-br}Você já:-\n{de}Hast du:-\n"
		local linefeed=false
		local questRewardPending,_,questRewardAction=apocalypseQuestRewardCompletionPendingForPlayer(gStates.turnNumber)
		if questRewardPending==true then
			local questReminder=(questRewardAction=="Fail" or questRewardAction=="CompleteOrFail") and "{en}. Completed/Failed the Quest.{it}. Completato/Fallito la Missione.{ru}. Завершили/провалили задание.{zh-tw}. 完成／失敗任務。{zh-cn}. 完成/失败任务。{ko}. 퀘스트를 완료/실패 처리했습니다.{es}. Completaste/Fallaste la Misión.{fr}. Terminé/Échoué la Quête.{pt-br}. Concluiu/Falhou a Missão.{de}. Die Quest abgeschlossen/fehlgeschlagen." or "{en}. Completed/Progressed the Quest.{it}. Completato/Fatto avanzare la Missione.{ru}. Завершили/продвинули задание.{zh-tw}. 完成／推進任務。{zh-cn}. 完成/推进任务。{ko}. 퀘스트를 완료/진행했습니다.{es}. Completaste/Avanzaste la Misión.{fr}. Terminé/Progressé dans la Quête.{pt-br}. Concluiu/Avançou a Missão.{de}. Die Quest abgeschlossen/fortgesetzt."
			rewardText=joinLang({rewardText,count,questReminder})
			count=count+1 linefeed=true
		end
		if apocalypseIsHereActive~=nil and apocalypseIsHereActive()==true and gStates.apocalypseHereForcedRevealPending==true then
			rewardText=joinLang({rewardText,count,"{en}. Explored for Horsemen.{it}. Esplorato per i Cavalieri.{ru}. Исследовали местность для Всадников.{zh-tw}. 為騎士探索了地圖。{zh-cn}. 为骑士探索了地图。{ko}. 기마병을 위해 탐험했습니다.{es}. Exploraste para los Jinetes.{fr}. Exploré pour les Cavaliers.{pt-br}. Explorou para os Cavaleiros.{de}. Für die Reiter erkundet."})
			count=count+1 linefeed=true
		end
		if steadyTempoPendingForSeat~=nil and steadyTempoPendingForSeat(currentPlayer.seatPos)==true then
			rewardText=joinLang({rewardText,count,"{en}. Resolved Steady Tempo.{it}. Risolto Ritmo Costante.{ru}. Разыграли «Ровный темп».{zh-tw}. 已處理「穩定節奏」。{zh-cn}. 已处理“稳定节奏”。{ko}. 'Steady Tempo'를 처리했습니다.{es}. Resolviste Ritmo Constante.{fr}. Résolu Rythme Régulier.{pt-br}. Resolveu Ritmo Constante.{de}. Gleichmäßiges Tempo abgehandelt."})
			count=count+1 linefeed=true
		end
		local pendingCrystal=gStates.mineClaimPending
		if pendingCrystal~=nil and pendingCrystal.playerIndex==gStates.turnNumber then
			local crystalSource=pendingCrystal.source=="Quest" and "{en}Quest{it}Missione{ru}задания{zh-tw}任務{zh-cn}任务{ko}퀘스트{es}Misión{fr}Quête{pt-br}Missão{de}Quest" or "{en}Mine{it}Miniera{ru}шахты{zh-tw}礦山{zh-cn}矿山{ko}광산{es}Mina{fr}Mine{pt-br}Mina{de}Mine"
			rewardText=joinLang({rewardText,count,"{en}. Claimed your {it}. Preso il Cristallo {ru}. Получили кристалл {zh-tw}. 已領取你的{zh-cn}. 已领取你的{ko}. {es}. Reclamaste tu Cristal de {fr}. Récupéré votre Cristal de {pt-br}. Coletou seu Cristal de {de}. Deinen ",crystalSource,"{en} Crystal.{it}.{ru}.{zh-tw}水晶。{zh-cn}水晶。{ko} 크리스털을 획득했습니다.{es}.{fr}.{pt-br}.{de}-Kristall genommen."})
			count=count+1 linefeed=true
		end
		if linefeed==true then rewardText=joinLang({rewardText,"\n"}) linefeed=false end
		if gStates.gameScenario=="Mines Liberation" and gStates.endRoundCalled==true and gStates.turnForfeited==false then
			rewardText=joinLang({rewardText, count, "{en}. Collected 1 Crystal from your Liberated Mine(s){it}. Raccolto 1 Cristallo dalle tue Miniere Liberate.{ru}. Получили 1 кристалл из ваших освобожденных шахт{zh-tw}. 從你解放的礦山獲得 1 顆魔晶{zh-cn}. 从你解放的矿山获得 1 块魔晶{ko}. 해방한 광산에서 수정 1개 획득{es}. Obtenido 1 Cristal de tus Minas liberadas{fr}. Obtenu 1 cristal de vos Mines libérées{pt-br}. Ganhou 1 Cristal das suas Minas libertadas{de}. 1 Kristall aus deinen befreiten Minen erhalten"})
			count=count+1 linefeed=true
		end
		if gStates.gameScenario=="Druid Nights" and gStates.druidNightsSummon~=nil then
			local crystalReward=gStates.druidNightsCrystalReward or gStates.druidNightsSummon
			rewardText=joinLang({rewardText, count, "{en}. Gained {it}. Ottenuto {ru}. Получено {zh-tw}。獲得 {zh-cn}。获得 {ko}. 획득: {es}. Obtuvo {fr}. Gagné {pt-br}. Ganhou {de}. Erhalten: ", tostring(crystalReward), "{en} Random Crystal(s) from incantation{it} Cristalli Casuali dal rituale.{ru} случайных кристалла(ов) от заклинания{zh-tw} 個由咒語產生的隨機魔力水晶{zh-cn} 个由咒语产生的随机魔力水晶{ko}개의 주문으로 얻은 무작위 마나 수정{es} Cristal(es) aleatorio(s) por el encantamiento{fr} Cristal(aux) aléatoire(s) grâce à l’incantation{pt-br} Cristal(is) aleatório(s) da invocação{de} zufällige(n) Kristall(e) durch die Beschwörung"})
			count=count+1 linefeed=true
		end
		if defeatedElementalistRampagerThisTurn()==true then
			rewardText=joinLang({rewardText, count, "{en}. Explored (Defeated Elementalist){it}. Esplorato (Elementalista Sconfitto).{ru}. Исследовали (победили Элементалиста){zh-tw}. 已探索（擊敗元素使）{zh-cn}. 已探索（击败元素使）{ko}. 탐험 완료 (원소술사 처치){es}. Exploraste (Elementalista derrotado){fr}. Exploré (Élémentaliste vaincu){pt-br}. Explorou (Elementalista derrotado){de}. Erkundet (Elementarmagier besiegt)"})
			count=count+1 linefeed=true
		end
		if avatarLocation~=nil then
			--see if a matching shield is near the avatar
			local nearbyOwnShield=rewardNearbyOwnShield(gStates.turnNumber,avatarLocation)

			--Victory Shield
			if (avatarLocation=="glade" and gStates.gameScenario=="Druid Nights") then
				if nearbyOwnShield=="false" and gStates.turnForfeited==false then
					rewardText=joinLang({rewardText, count, "{en}. Placed a Victory Shield{it}. Posizionato uno Scudo Vittoria.{ru}. Разместили Жетон щита{zh-tw}. 放置勝利盾徽{zh-cn}. 放置胜利盾徽{ko}. 방패 토큰 놓기{es}. Colocado un Escudo de Conquista.{fr}. Placé un Bouclier de Victoire{pt-br}. Colocou um Escudo de Vitória.{de}. Einen Siegesschild platziert"})
					count=count+1 linefeed=true
				end
			end
			--Victory Shield
			if avatarLocation=="graveyard" and gStates.gameScenario=="The Realm of the Dead Blitz" and nearbyOwnShield=="false" and gStates.turnForfeited==false then
				rewardText=joinLang({rewardText, count, "{en}. Paid to Seal the Graveyard{it}. Pagato per Sigillare il Cimitero.{ru}. Заплатили за запечатывание Кладбища{zh-tw}. 支付魔力來封印墓地{zh-cn}. 支付魔力来封印墓地{ko}. 묘지 봉인 마나 지불(선택){es}. Pagado para Sellar el Cementerio{fr}. Payé pour Sceller le Cimetière{pt-br}Pago para Selar o Cemitério{de}. Für die Versiegelung des Friedhofs bezahlt."})
				count=count+1 linefeed=true
			end
			if linefeed==true then rewardText=joinLang({rewardText, "\n"}) linefeed=false end
			if rewardRetreatRequired(gStates.turnNumber,avatarLocation,nearbyOwnShield)==true then
				rewardText=joinLang({rewardText, count, "{en}. Retreated to a Safe space{it}. Effettuato la Ritirata in uno spazio Sicuro.{ru}. Отступили в Безопасное место{zh-tw}. 撤離到一個安全位置{zh-cn}. 撤离到一个安全位置{ko}. 안전한 칸으로 후퇴{es}. Acabado en un Espacio Seguro{fr}. Retraité dans un espace sûr{pt-br}. Recuou para um espaço seguro{de}. Dich in ein sicheres Feld zurückgezogen"})
				count=count+1 linefeed=true
			end
			if linefeed==true then rewardText=joinLang({rewardText, "\n"}) linefeed=false end
			if gStates.turnForfeited==false and scenarioRestLocationIsAvailable()==true and (avatarLocation=="glade" or avatarLocation=="hidden valley" or
			(gStates.gameScenario=="The War of Four" and (avatarLocation=="necropolis" or avatarLocation=="graveyard"))) then
				rewardText=joinLang({rewardText, count, "{en}. Removed One Wound{it}. Rimosso una Ferita.{ru}. Вернули в стопку одну рану{zh-tw}. 移除一點創傷{zh-cn}. 移除一点创伤{ko}. 부상 하나 제거{es}. Eliminado una Herida{fr}. Suppression d'une blessure{pt-br}. Removeu Um Ferimento{de}. Eine Wunde wurde entfernt"})
				count=count+1 linefeed=true
			end
			if linefeed==true then rewardText=joinLang({rewardText, "\n"}) linefeed=false end
			if gStates.turnForfeited==false and ((gStates.shieldsDropped[nearbyOwnShield]~=nil and (avatarLocation=="mage tower" or avatarLocation=="labyrinth"	or avatarLocation=="maze" or avatarLocation=="monastery" or avatarLocation=="monster den" or avatarLocation=="dungeon" or avatarLocation=="spawning grounds" or avatarLocation=="tomb" or avatarLocation=="ziggurat" or avatarLocation=="pyramid"
			or (avatarLocation=="ruin" and gStates.crytalRuin~=true)
			or ((avatarLocation=="graveyard" or avatarLocation=="glade") and gStates.gameScenario=="Life and Death")))
			or (avatarLocation=="graveyard" and gStates.gameScenario=="The Realm of the Dead Blitz")) then
				rewardText=joinLang({rewardText, count, "{en}. Gained Site Conquest Rewards{it}. Ottenuto le Ricompense di Conquista del Sito.{ru}. Получили награды за завоевание Места{zh-tw}. 獲得地點的征服獎勵{zh-cn}. 获得地点的征服奖励{ko}. 장소 정복 보상 획득{es}. Obtenido la Recompensa de Conquista{fr}. Récompenses de conquête de site obtenues{pt-br}. Ganhou As Recompensas de Conquista{de}. Gewonnene Eroberungsbelohnungen"})
				count=count+1 linefeed=true
			end
		end
		if linefeed==true then rewardText=joinLang({rewardText, "\n"}) linefeed=false end
		if gStates.levelingUp==true then
			if currentPlayer.skipHeroChallengeSkillReminder~=true then
				rewardText=joinLang({rewardText, count, "{en}. Gained a New Skill Token{it}. Ottenuto un nuovo segnalino Abilità.{ru}. Получили новый Жетон навыка{zh-tw}. 獲得新的技能{zh-cn}. 获得新的技能{ko}. 새로운 스킬 획득{es}. Obtuvo una ficha de habilidad nueva{fr}. Vous avez obtenu un nouveau jeton de compétence{pt-br}. Ganhou uma Nova Ficha de Habilidade{de}. Einen neuen Fertigkeitsmarker erhalten"})
				count=count+1 rewardText=joinLang({rewardText, "\n"})
			end
			rewardText=joinLang({rewardText, count, "{en}. Gained a New Advanced Action{it}. Ottenuto una nuova Azione Avanzata.{ru}. Получили новое Особое действие{zh-tw}. 獲得新的高級行動卡{zh-cn}. 获得新的高级行动卡{ko}. 새로운 상급 액션 획득{es}. Obtuvo una nueva acción avanzada{fr}. Vous avez obtenu une nouvelle action avancée{pt-br}. Ganhou uma Nova Ação Avançada{de}. Eine neue fortgeschrittene Aktion erhalten"})
			count=count+1 linefeed=true
		end
		if linefeed==true then rewardText=joinLang({rewardText, "\n"}) linefeed=false end
		if gStates.volkareArmyReduced==true and gStates.endGameAchieved=="false" and gStates.volkareState=="Attacking City" then
			if gStates.volkareModel~=nil and getObjectFromGUID(gStates.volkareModel)~=nil then getObjectFromGUID(gStates.volkareModel).unlock() end
		end
		if gStates.turnForfeited==true then
			rewardText=joinLang({rewardText, count, "{en}. Forfeit Turn, no site Rewards{it}. Rinunciato al Turno, senza Ricompense del sito.{ru}. Пропустили ход, и не получаете Награды за Места{zh-tw}. 放棄回合，無地點獎勵{zh-cn}. 放弃回合，无地点奖励{ko}. 차례 포기, 장소 혜택 사용불가{es}. Saltar Turno, sin Recompensas de Lugar{fr}. Forfait Turn, pas de récompenses de site{pt-br}. Desistir do Turno. Sem Recompensas de Local{de}. Zug ausgelassen, keine Ortsbelohnung"})
			count=count+1 linefeed=true
		end
		if linefeed==true then rewardText=joinLang({rewardText, "\n"}) linefeed=false end
		if gameOver==false then
			rewardText=joinLang({rewardText, count, "{en}. Confirmed your hand size{it}. Confermato il limite di mano.{ru}. Проверили предел карт в вашей руке{zh-tw}. 更新你的手牌上限{zh-cn}. 更新你的手牌上限{ko}. 카드 보유 제한 체크{es}. Confirmado tu tamaño de Mano{fr}. Confirmé votre taille de main{pt-br}. Confirmou seu tamanho de Mão{de}. Handkartenzahl bestätigt"})
		else
			rewardText=joinLang({rewardText, count, "{en}. Looked at your final Score{it}. Guardato il punteggio finale.{ru}. Посмотрели на ваш окончательный результат{zh-tw}. 查看你的最終分數{zh-cn}. 查看你的最终分数{ko}. 최종 점수 확인{es}. Revisado tu Puntuación Final{fr}. Regardé votre score final{pt-br}. Ollhou para a sua Pontuação Final{de}. Deine Endpunktzahl angesehen"})
		end
		UI.setAttribute("RewardNotes", "text", rewardText)
	end

end

local function mainUIRefreshTurnAvailability(context,playerState)
	if playerState.automated==true then return end
	local coopCombat=gStates.coopAssaultPhase=="combat"
	setEndTurnTooltip(coopCombat and "" or "At least one card must be played or discarded to 'End Your Turn'.")
	if gStates.endRoundCalled==true then setEndTurnTooltip("") end
	--Combat Complete is not a normal End Turn: a co-op participant may legitimately resolve combat
	--without playing a Deed card. During cleanup keep it locked only until the safe handoff boundary.
	--Match the click handler's live play-area check: event-cached counts can outlive an
	--object's physical zone membership and falsely display an available End Turn.
	local normalTurnActionLocked=coopCombat~=true and gStates.endRoundCalled~=true
		and endTurnPlayerHasAction(gStates.turnNumber)~=true
	local coopCombatButtonLocked=coopCombat==true and gStates.preEndTurn==true and gStates.coopCombatHandoffReady~=true
	if normalTurnActionLocked or coopCombatButtonLocked or gStates.tacticShown==true or gStates.tacticRemove==true then
		setUIButtonEnabled("EndTurnButton",false)
		setUIButtonEnabled("EndTurnButtonAlt",false)
		setUIButtonEnabled("ExtraTurnTacticButton",false)
	end
	return true
end

local function mainUIRefreshExtraTurn(context,playerState)
	--This renderer owns the human extra-turn panel. Automated/interstitial turns hide it again
	--through automatedMainPanelApply(spec), but a nil human spec must not undo this decision later.
	UI.setAttribute("ExtraTurnTactic", "active", "false")
	if playerState.automated==true or gStates.preEndTurn==true then
		UI.hide("ExtraTurnChoice")
		return
	end
	--Use the exact same eligibility check as the click handler so the UI cannot advertise a stale option.
	local tacticSixAvailable,timeBendingAvailable=extraTurnOptions(gStates.turnNumber)
	if tacticSixAvailable~=true or timeBendingAvailable~=true then UI.hide("ExtraTurnChoice") end
	if tacticSixAvailable or timeBendingAvailable then
		UI.setAttribute("ExtraTurnTactic", "active", "true")
		if tacticSixAvailable and timeBendingAvailable then
			UI.setAttribute("ExtraTurnTacticButtonText", "text", "{en}Extra Turn{it}Turno Extra{ru}Дополнительный ход{zh-tw}額外回合{zh-cn}额外回合{ko}추가 턴{es}Turno Extra{fr}Tour Supplémentaire{pt-br}Turno Extra{de}Extra-Zug")
		elseif timeBendingAvailable then
			UI.setAttribute("ExtraTurnTacticButtonText", "text", "{en}Time Bend{it}Distorsione Temporale{ru}Изгиб Времени{zh-tw}時間扭曲{zh-cn}时间扭曲{ko}시간 왜곡{es}Salto en el Tiempo{fr}Courbe du Temps{pt-br}Dobrar Tempo{de}Zeitkrümmung")
		else
			UI.setAttribute("ExtraTurnTacticButtonText", "text", "{en}Use Tactic{it}Usa Tattica{ru}Использовать Тактику{zh-tw}使用戰術卡{zh-cn}使用战术卡{ko}전략카드 사용{es}Usar la Táctica{fr}Utiliser la Tactique{pt-br}Usar Tática{de}Taktik Benutzen")
		end
	end
end

local function mainUIRefreshFameRepMenu(context,playerState)
	if playerState.automated==true then return end
	--Update Fame and Reputation menus only when their displayed values change.
	local fameRepPlayer=turnOrder[gStates.turnNumber]
	local fameRepKey=table.concat({gStates.turnNumber, fameRepPlayer.fameGain, fameRepPlayer.repGain, fameRepPlayer.reputation}, "|")
	if endTurnFameRepCache~=fameRepKey then
		endTurnFameRepCache=fameRepKey
		local limetedRepGain=fameRepPlayer.repGain
		if limetedRepGain<(-7-fameRepPlayer.reputation) then limetedRepGain=(-7-fameRepPlayer.reputation) end
		if limetedRepGain>(7-fameRepPlayer.reputation) then limetedRepGain=(7-fameRepPlayer.reputation) end
		UI.setAttribute("EndRoundPlusFameText", "text", joinLang({"{en}Gain {it}Ottieni {ru}Получить {zh-tw}增加 {zh-cn}增加 {ko}획득 {es}Ganar {fr}Gagner {pt-br}Ganhe {de}Erhalte ", tostring(fameRepPlayer.fameGain), "{en} Fame{it} Fama{ru} Славу(ы){zh-tw} 名望{zh-cn} 名望{ko} 명성{es} Fama{fr} Gloire{pt-br} Fama{de} Ruhm"}))
		local prefix="{en}Lose {it}Perdi {ru}Потерять {zh-tw}減少 {zh-cn}减少 {ko}감소 {es}Perder {fr}Perdez {pt-br}Perca {de}Verliere "
		if limetedRepGain>-1 then prefix="{en}Gain {it}Ottieni {ru}Получить {zh-tw}增加 {zh-cn}增加 {ko}획득 {es}Ganar {fr}Gagner {pt-br}Ganhe {de}Erhalte " end
		local sufix1="{en} Reputation{it} Reputazione{ru} Репутацию(и){zh-tw} 聲譽{zh-cn} 声誉{ko} 평판{es} Reputación{fr} Réputation{pt-br} Reputação{de} Ansehen"
		if limetedRepGain~=0 and (limetedRepGain<=(-7-fameRepPlayer.reputation) or limetedRepGain>=(7-fameRepPlayer.reputation)) then
			sufix1="{en} Rep. Max.{it} Rep. Massima{ru} Макс. Реп.{zh-tw} 聲譽到最底{zh-cn} 声誉到最底{ko} 최대 평판{es} Rep. Máx.{fr} Rép. Max.{pt-br} Rep. Máx.{de} Ruf Max."
		end
		local sufix2=""
		if limetedRepGain~=0 and reputationTable[fameRepPlayer.reputation+limetedRepGain]~=nil then
			sufix2=" ('"..reputationTable[fameRepPlayer.reputation+limetedRepGain].repDisplay.."')"
			if fameRepPlayer.reputation+limetedRepGain<=-7 then sufix2=" ('X')" end
		end
		UI.setAttribute("EndRoundPlusRepText", "text", joinLang({prefix, tostring(math.abs(limetedRepGain)), sufix1, sufix2}))
	end
end

local function mainUIRefreshEndRound(context)
	local source=context.source
	local playerAreaCardCount=context.playerAreaCardCount
	--Deed-pile events refresh End Round directly. During routine play/discard object updates,
	--played-card count only matters once the current deed pile is actually empty.
	local routineZoneUpdate=source=="Object entered into play area" or source=="Object removed from zone"
	local currentSeat=turnOrder[gStates.turnNumber].seatPos
	if routineZoneUpdate~=true or endRoundDeedHasCards[currentSeat]~=true then refreshEndRoundState(playerAreaCardCount) end
end

local function mainUIRefreshNoticeBoard(context)
	local nextPlayerEndCalled=context.nextPlayerEndCalled
	local notice=false
	--Display Info Pannel if pursuing monsters have two options.
	if gStates.pursuitTwoOption==true then
		UI.setAttribute("NoticeText", "Text", "{en}Pursuing Monster(s) have two Options for the current Player to decide between.{it}I Mostri Inseguitori hanno due opzioni tra cui deve scegliere il giocatore di turno.{ru}Игрок, чьего героя преследуют, решает, на какую из двух клеток переместится враг.{zh-tw}追击的怪物有两个选项供当前玩家选择. {zh-cn}追击的怪物有两个选项供当前玩家选择. {ko}현재 플레이어는 추적 중인 몬스터의 두 옵션 중 하나를 결정하세요.{es}Los Monstruos que persiguen tienen dos Opciones para que el Jugador actual decida entre ellas.{fr}Les Monstres Poursuivants ont deux Options entre lesquelles le Joueur actuel doit choisir.{pt-br}Monstro(s) Perseguidor(es) tem 2 opções para o jogador atual escolher.{de}Verfolgende Monster haben zwei Optionen, zwischen denen der aktuelle Spieler wählen kann.")
		setUIVisibility("NoticeBoard")
		UI.setAttribute("NoticeBoard", "height", "50")
		notice=true
	end

	--Display Info pannel if player needs to deploy a tomb or dungeon token
	if #gStates.locationPlace>0 then
		local pendingSecretName=dungeonLordsPendingSecretName(gStates.locationPlace[#gStates.locationPlace])
		local site="{en}Village{it}Villaggio{ru}Деревней{zh-tw}\n要求2: 挨着刚翻开的村庄{zh-cn}\n要求2: 挨着刚翻开的村庄{ko}마을{es}una Aldea{fr}Village{pt-br}Vila{de}Dorf"
		if pendingSecretName=="Secret Tomb" then site="{en}Monastery{it}Monastero{ru}Монастырем{zh-tw}\n要求2: 挨着刚翻开的修道院{zh-cn}\n要求2: 挨着刚翻开的修道院{ko}수도원{es}un Monasterio{fr}Monastère{pt-br}Mosteiro{de}Kloster" end
		UI.setAttribute("NoticeText", "Text", joinLang({"{en}Place a {it}Posiziona un segnalino {ru}Поместите жетон {zh-tw}在地图上放置一个{zh-cn}在地图上放置一个{ko}{es}Coloca una ficha de {fr}Placer un{pt-br}Coloque uma ficha de {de}Platziere ein ", translateWord[pendingSecretName], "{en} token on an accessible non-swamp, non-feature space next to the {it} su uno spazio accessibile, senza siti e non Palude, accanto a {ru} на любую доступную клетку без болота на которой нет никаких мест, соседнюю с {zh-tw}\n要求1: 可进入、非沼泽、上面无地点{zh-cn}\n要求1: 可进入、非沼泽、上面无地点{ko}을 비어있고, 늪이 아니면서 다음의 장소 주변인 칸에 설치하세요: {es} en un espacio accesible que no sea un pantano, o no tenga ningún elemento adyacente a {fr} jeton sur un espace non marécageux accessible à côté du {pt-br} em um espaço acessível sem ser pântano ou que já tenha algo próximo a {de} plättchen auf ein zugängliches Nicht-Sumpf-, Nicht-Feature-Feld neben dem ", site}))
		setUIVisibility("NoticeBoard")
		UI.setAttribute("NoticeBoard", "height", "50")
		notice=true
	end

	--Display Info pannel if End of round is immenant
	if ((nextPlayerEndCalled==true and gStates.playerCount>1) or (gStates.endRoundCalled==true and gStates.playerCount==1)) and
		(gStates.preEndTurn==true or turnOrder[gStates.turnNumber].mage==gStates.positionMageKnight[5]) and gStates.currentRound<gStates.rounds then
		local boxHeight=50
		local endRoundText="{en}The game is about to experience end of round updates.\nPut Banners in discard if desired.{it}Stanno per avvenire gli aggiornamenti di fine round.\nMetti gli Stendardi negli scarti, se desideri.{ru}Конец раунда. Скрипт произведет нужные обновления.\nЕсли хотите, можете сбросить знамёна с отрядов.{zh-tw}回合即将结束, 如果需要, 将清理弃牌区{zh-cn}回合即将结束, 如果需要, 将清理弃牌区{ko}이제 라운드가 종료됩니다.\n원한다면 지금 깃발 장착을 해제하세요.{es}El juego está a punto de experimentar actualizaciones de fin de ronda.\nDescarte los Banners si lo desea.{fr}Le jeu est sur le point de connaître des mises à jour de fin de manche.\nMettez les bannières au rebut si vous le souhaitez.{pt-br}O jogo está prestes a executar as atualizações de fim de Rodada.<size=6>\n\n</size>Coloque os Estandartes na pilha de descarte se assim desejar.{de}Das Spiel wird zum Ende der Runde aktualisiert.\nLegt die Banner auf den Ablagestapel, falls gewünscht."
		if gStates.playerCount==1 then endRoundText=joinLang({endRoundText, "{en}\nDiscard the 2nd offer if playing 'Control over the Offers'{it}\nScarta la seconda offerta se usi Controllo sulle Offerte.{ru}\nПри 'Контроле над доступными картами', сбросьте среднюю доступную карту{zh-tw}\n如果使用“控制供应区”变体规则, 弃掉最左侧两个供应的卡牌{zh-cn}\n如果使用“控制供应区”变体规则, 弃掉最左侧两个供应的卡牌{ko}\n변형 규칙 '공급처 갱신 조정'을 적용하려면 지금 하세요.{es}\nDescarta la segunda oferta si juegas 'Control sobre las Ofertas'{fr}\nJetez la 2e offre si vous jouez à 'Contrôle des Offres'{pt-br}\nDiscarte a 2a oferta se estiver jogando com 'Controle sobre ofertas'{de}\nWirf das 2. Angebot ab, wenn du 'Kontrolle über die Angebote' spielst."}) boxHeight=boxHeight+20 end
		if gStates.gameScenario=="Mines Liberation" then endRoundText=joinLang({endRoundText, "{en}\nCollect 1 Crystal from your liberated Mine(s).{it}\nRaccogli 1 Cristallo dalle tue Miniere Liberate.{ru}Получите 1 кристалл из каждой освобожденной вами шахты.{zh-tw}从你解放的每个矿山获得 1 块魔晶。{zh-cn}从你解放的每个矿山获得 1 块魔晶。{ko}\n해방한 각 광산에서 수정 1개를 얻으세요.{es}\nRecoge 1 Cristal de cada Mina que hayas liberado.{fr}\nRécupérez 1 cristal de chaque Mine que vous avez libérée.{pt-br}\nColete 1 Cristal de cada Mina que você libertou.{de}\nSammle 1 Kristall aus jeder Mine, die du befreit hast."}) boxHeight=boxHeight+20 end
		UI.setAttribute("NoticeBoard", "height", boxHeight)
		UI.setAttribute("NoticeText", "Text", endRoundText)
		setUIVisibility("NoticeBoard")
		notice=true
	end

	--Display Info pannel if tactics are shown
	setUIButtonEnabled("DrawOne",true)
	if gStates.tacticRemove==true or gStates.tacticShown==true then
		if gStates.tacticRemove==true then
			UI.setAttribute("NoticeText", "Text", "{en}Choose tactic(s) to be removed from the Game{it}Scegli le tattiche da rimuovere dalla partita{ru}Выберите тактику(и), которая будет удалена из игры{zh-tw}选择要从游戏中移除的战术卡{zh-cn}选择要从游戏中移除的战术卡{ko}게임에서 제거할 전략 카드를 고르세요.{es}Elige la táctica(s) que quieres eliminar del Juego{fr}Choisissez la tactique(s) à retirer du Jeu{pt-br}Escolha tática(s) a ser(em) removida(s) do jogo.{de}Wähle die Taktik(en), die aus dem Spiel entfernt werden sollen")
		else
			UI.setAttribute("NoticeText", "Text", joinLang({translateWord[turnOrder[gStates.turnNumber].mage], "{en} needs to choose a tactic from the center{it} deve scegliere una tattica dal centro{ru} должен(на) выбрать Тактику из центра{zh-tw}需要从中间选择一个战术{zh-cn}需要从中间选择一个战术{ko}의 전략 카드를 선택하세요.{es} necesita elegir una táctica del centro{fr} doit choisir une tactique du centre{pt-br} precisa escolher uma tática do centro.{de} muss eine Taktik aus dem Zentrum wählen"}))
		end
		setUIButtonEnabled("DrawOne",false)
		setUIVisibility("NoticeBoard")
		UI.setAttribute("NoticeBoard", "height", "50")
		notice=true
	else --turn off help notes after first round of tactic selection
		if gStates.help==true then DisplayHelp(nil, "-1", "Game Started") end
	end

	--Remove or Display the notice board as needed
	if notice==false and gStates.noticeShown==true then
		UI.hide("NoticeBoard")
		gStates.noticeShown=false
	end
	if notice==true and gStates.noticeShown==false then
		UI.show("NoticeBoard")
		gStates.noticeShown=true
	end
end

local function mainUIRefreshStatusPanel(context,playerState)
	local gameOver=context.gameOver
	local nextPlayerEndCalled=context.nextPlayerEndCalled
	local fameForUp=playerState.fameForUp or 0
	local UIColor=positionToColor(gStates.turnNumber)
	UI.setAttribute("RewardCheck", "active", "false")
	UI.setAttribute("EndGameButton", "active", "false")
	if (gStates.preEndTurn==true and gStates.coopAssaultPhase~="combat") or gameOver==true then
		UI.setAttribute("RewardCheck", "active", "true")
		UI.setAttribute("EndGameButton", "active", "true")
		if gStates.timeBending=="Started" and gStates.turnNumber==gStates.realTurn then--or (gStates.endRoundCalled==true and gStates.currentRound>=gStates.rounds)
			UI.setAttribute("EndGameButton", "active", "false")
		end
	end
	--Steady Tempo must resolve before Rewards Claimed can refresh the hand, because Top can be the next card drawn.
	if steadyTempoUpdateRewardGate~=nil and turnOrder[gStates.turnNumber]~=nil then steadyTempoUpdateRewardGate(turnOrder[gStates.turnNumber].seatPos) end
	--Rewards Claimed remains clickable during a soft lock; a faint orange tint shows that clicking it
	--will currently produce a reminder instead of advancing. The tint clears when the requirement is
	--resolved or when the shared soft-lock window expires.
	rewardClaimSoftLockTintRefresh(gStates.turnNumber)
	if UIColor=="Black" then UIColor="rgb(0,0,0)" end
	UI.setAttribute("MainGameNotes", "color", UIColor)
	UI.setAttribute("RewardNotes", "color", UIColor)


	local currentPlayer=turnOrder[gStates.turnNumber]
	local meditationBonus=(gStates.meditationDrawBonus~=nil and gStates.meditationDrawBonus[gStates.turnNumber]) or 0
	local pendingLoreBonus=gStates.mountainLoreDrawBonus~=nil
		and (gStates.mountainLoreDrawBonus[currentPlayer.seatPos] or 0) or 0
	--Preview Mountain Lore while the card is played and the avatar is on qualifying terrain.
	--End Turn still captures the final terrain/card state; the preview never grants an early draw.
	local previewLoreBonus=0
	local playState=playAreaObjectState[currentPlayer.seatPos] or syncPlayAreaObjectState(currentPlayer.seatPos)
	if playState["d3995b"]~=nil then
		previewLoreBonus=resourceCardsMountainLoreEndTurnBonus(currentPlayer.seatPos)
	end
	local loreBonus=math.max(pendingLoreBonus,previewLoreBonus)
	local drawHandSize=currentPlayer.hand+currentPlayer.handBonus+gStates.tactic4HandBonus+meditationBonus+loreBonus
	local cityShields=currentCityShieldInfluence(currentPlayer)
	local handMainKey=table.concat({gStates.turnNumber, currentPlayer.mage, currentPlayer.hand, currentPlayer.handBonus, gStates.tactic4HandBonus, meditationBonus,
		loreBonus, currentPlayer.baseHand, currentPlayer.reputation, cityShields, currentPlayer.fame, currentPlayer.level, fameForUp, gStates.positionMageKnight[5]}, "|")
	if handMainTextCache~=handMainKey then
		handMainTextCache=handMainKey
		UI.setAttribute("DrawHandText", "text", joinLang({"{en}Draw up to {it}Pesca fino a {ru}Добрать до {zh-tw}抽滿至 {zh-cn}抽满至 {ko}카드 보유 제한 {es}Roba hasta {fr}Piochez jusqu'à {pt-br}Compre até {de}Zieh auf ", tostring(drawHandSize), "{en} cards{it} carte{ru} карт{zh-tw} 張手牌{zh-cn} 张手牌{ko} 장{es} cartas{fr} cartes{pt-br} cartas{de} karten"}))
		UI.setAttribute("DrawHandText", "color", drawHandSize>currentPlayer.baseHand and "rgb(0.4, 0.1, 0.2)" or "Black")
		if currentPlayer.mage~=gStates.positionMageKnight[5] then
			local repDisplay=reputationTable[currentPlayer.reputation].repDisplay
			local repLabel="{en}'s Turn</size><size=6>\n\n</size>Reputation = {it}: Turno</size><size=6>\n\n</size>Reputazione = {ru} Ходит</size><size=6>\n\n</size>Репутация =  {zh-tw}的回合</size><size=6>\n\n</size>聲譽 = {zh-cn}的回合</size><size=6>\n\n</size>声誉 = {ko} 차례</size><size=6>\n\n</size>평판 = {es}</size><size=6>\n\n</size>Reputación = {fr}</size><size=6>\n\n</size>Réputation = {pt-br}</size><size=6>\n\n</size>Reputação = {de}'s Zug</size><size=6>\n\n</size>Ansehen = "
			if cityShields>0 and repDisplay~="No Interaction" then
				local repValue=tonumber(repDisplay) or 0
				repLabel="{en}'s Turn</size><size=6>\n\n</size>Rep Bonus = {it}: Turno</size><size=6>\n\n</size>Bonus Rep. = {ru} Ходит</size><size=6>\n\n</size>Бонус реп. = {zh-tw}的回合</size><size=6>\n\n</size>聲譽加成 = {zh-cn}的回合</size><size=6>\n\n</size>声誉加成 = {ko} 차례</size><size=6>\n\n</size>평판 보너스 = {es}</size><size=6>\n\n</size>Bonif. Rep. = {fr}</size><size=6>\n\n</size>Bonus Rép. = {pt-br}</size><size=6>\n\n</size>Bônus Rep. = {de}'s Zug</size><size=6>\n\n</size>Rufbonus = "
				repDisplay=joinLang({signedBonus(repValue+cityShields), " (", signedBonus(repValue), "{en} Rep + {it} Rep. + {ru} Реп. + {zh-tw} 聲譽 + {zh-cn} 声誉 + {ko} 평판 + {es} Rep. + {fr} Rép. + {pt-br} Rep. + {de} Ruf + ", cityShields, "{en} City){it} Città){ru} Город){zh-tw} 城市){zh-cn} 城市){ko} 도시){es} Ciudad){fr} Ville){pt-br} Cidade){de} Stadt)"})
			end
			local mainText=joinLang({"{en}<size=25>{it}<size=25>{ru}<size=25>{zh-tw}<size=25>{zh-cn}<size=25>{ko}<size=25>{es}<size=25>Turno de {fr}<size=25>Au tour de {pt-br}<size=25>Turno de {de}<size=25>", translateWord[currentPlayer.mage], repLabel, repDisplay, "{en}\nFame = {it}\nFama = {ru}\nСлава = {zh-tw}\n名望 = {zh-cn}\n名望 = {ko}\n명성 = {es}\nFama = {fr}\nGloire = {pt-br}\nFama = {de}\nRuhm = ", currentPlayer.fame})
			local levelUpType="{en}\n(Skill & Advanced Action){it}\n(Abilità e Azione Avanzata){ru}\n(Навык и Особое действие){zh-tw}\n（技能和高級行動）{zh-cn}\n（技能和高级行动）{ko}\n(스킬 및 상급 액션){es}\n(Habilidad y Acción Avanzada){fr}\n(Compétence et Action Avancée){pt-br}\n(Habilidade e Ação Avançada){de}\n(Fähigkeit & Fortgeschrittene Aktion)"
			if currentPlayer.level==2 or currentPlayer.level==4 or currentPlayer.level==6 or currentPlayer.level==8 or currentPlayer.level==10 or currentPlayer.level==12 then levelUpType="{en}\n(Command Token){it}\n(Segnalino Comando){ru}\n(Жетон командования){zh-tw}\n（指揮標記）{zh-cn}\n（指挥标记）{ko}\n(지휘 토큰){es}\n(Token de Comando){fr}\n(Jeton de Commande){pt-br}\n(Token de Comando){de}\n(Befehlsplättchen)" end
			if fameForUp>0 then mainText=joinLang({mainText, "{en}<size=6>\n\n</size>Next Level in {it}<size=6>\n\n</size>Prossimo Livello tra {ru}<size=6>\n\n</size>До повышения уровня {zh-tw}<size=6>\n\n</size>升級還需 {zh-cn}<size=6>\n\n</size>升级还需 {ko}<size=6>\n\n</size>다음 레벨까지 {es}<size=6>\n\n</size>Siguiente nivel en {fr}<size=6>\n\n</size>Niveau suivant dans {pt-br}<size=6>\n\n</size>Próximo Nível em {de}<size=6>\n\n</size>Nächstes Level in ", fameForUp, "{en} Fame{it} Fama{ru} Слава(ы){zh-tw} 名望{zh-cn} 名望{ko} 명성 남음{es} Fama{fr} Gloire{pt-br} Fama{de} Ruhm", levelUpType}) else mainText=joinLang({mainText, "\n "}) end
			UI.setAttribute("MainGameNotes", "text", mainText)
		else
			if proxyPlayerIsActive()==true then
				UI.setAttribute("MainGameNotes", "text", joinLang({"{en}<size=25>Proxy {it}<size=25>Proxy {ru}<size=25>Прокси {zh-tw}<size=25>代理玩家 {zh-cn}<size=25>代理玩家 {ko}<size=25>프록시 {es}<size=25>Proxy {fr}<size=25>Proxy {pt-br}<size=25>Proxy {de}<size=25>Proxy ", translateWord[currentPlayer.mage], "{en}'s Turn</size>{it}: Turno</size>{ru} Ходит</size>{zh-tw}的回合</size>{zh-cn}的回合</size>{ko} 차례</size>{es}</size>{fr}</size>{pt-br}</size>{de}'s Zug</size>"}))
			else
				UI.setAttribute("MainGameNotes", "text", joinLang({"{en}<size=25>Dummy {it}<size=25>Fittizio {ru}<size=25>Манекен {zh-tw}<size=25>虛擬玩家 {zh-cn}<size=25>虚拟玩家 {ko}<size=25>더미{es}<size=25>Turno de Maniquí {fr}<size=25>Au tour de Mannequin {pt-br}<size=25>Turno de Manequim {de}<size=25>Dummy ", translateWord[currentPlayer.mage], "{en}'s Turn</size>{it}: Turno</size>{ru} Ходит</size>{zh-tw}的回合</size>{zh-cn}的回合</size>{ko} 차례</size>{es}</size>{fr}</size>{pt-br}</size>{de}'s Zug</size>"}))
			end
		end
	end


	automatedMainPanelRefresh()

	UI.setAttribute("PreEndTurn", "onClick", "endTurn")
	if gStates.coopAssaultPhase=="combat" and gStates.preEndTurn==false then
		setEndTurnText("{en}Combat Complete{it}Combattimento Concluso{ru}Бой завершён{zh-tw}戰鬥完成{zh-cn}战斗完成{ko}전투 완료{es}Combate Completo{fr}Combat Terminé{pt-br}Combate Concluído{de}Kampf Abgeschlossen")
	elseif gStates.coopAssaultPhase=="rewards" then
		local nextText="{en}Finish Co-op Rewards{it}Concludi Ricompense Coop{ru}Завершить совместные награды{zh-tw}完成合作獎勵{zh-cn}完成合作奖励{ko}협력 보상 완료{es}Finalizar Recompensas Coop.{fr}Terminer les Récompenses Coop.{pt-br}Finalizar Recompensas Coop.{de}Koop-Belohnungen Beenden"
		if gStates.coopRewardIndex<#gStates.coopRewardQueue then nextText="{en}Rewards Claimed - Next Reward{it}Ricompense Prese - Prossima{ru}Награды получены - Следующая награда{zh-tw}獎勵完成－下一位{zh-cn}奖励完成－下一位{ko}보상 완료 - 다음 보상{es}Recompensas Reclamadas - Siguiente{fr}Récompenses Réclamées - Suivant{pt-br}Recompensas Coletadas - Próximo{de}Belohnungen Beansprucht - Weiter" end
		UI.setAttribute("PreEndTurnText", "text", nextText)
		setEndTurnText("{en}Co-op Rewards{it}Ricompense Coop{ru}Совместные награды{zh-tw}合作獎勵{zh-cn}合作奖励{ko}협력 보상{es}Recompensas Coop.{fr}Récompenses Coop.{pt-br}Recompensas Coop.{de}Koop-Belohnungen")
		setUIButtonEnabled("EndTurnButton",false)
		setUIButtonEnabled("EndTurnButtonAlt",false)
	end
	UI.setAttribute("ScoreButtonReal", "onClick", "toggleScorePanel")
	if gameOver==true then
		UI.setAttribute("PreEndTurn", "onClick", "layoutClaimedCards")
		UI.setAttribute("PreEndTurnText", "text", "{en}Game Over - Show Score{it}Partita Finita - Punteggio{ru}Игра окончена{zh-tw}遊戲結束{zh-cn}游戏结束{ko}게임 종료{es}Fin de Partida{fr}Jeu Terminé{pt-br}Fim de Jogo{de}Spiel Beendet")
		UI.setAttribute("DummyButton", "onClick", "layoutClaimedCards")
		UI.setAttribute("DummyButtonText", "Text", "{en}Game Over - Show Score{it}Partita Finita - Punteggio{ru}Игра окончена{zh-tw}遊戲結束{zh-cn}游戏结束{ko}게임 종료{es}Fin de Partida{fr}Jeu Terminé{pt-br}Fim de Jogo{de}Spiel Beendet")
		-- Score stays a toggle; the first final-score opening still lays out claimed cards.
		local noTurnsLeftToUndoInto=gStates.endRoundCalled==true and nextPlayerEndCalled==true and gStates.currentRound>=gStates.rounds
		local victoryRegistered=false
		for _, turnDetails in pairs(turnOrder) do if turnDetails.gameEnder==true then victoryRegistered=true break end end
		local canUndoVictory=victoryRegistered==true and noTurnsLeftToUndoInto==false
		UI.setAttribute("EndGameButton", "active", canUndoVictory and "true" or "false")
	end


	refreshGladeDiscardHealButton()
end

function uiMainUIUpdateBase(source,afterRefresh)
	if gStates.firstStarted~=true then
		if afterRefresh~=nil then afterRefresh(false) end
		return
	end
	if mainUIPause~=nil then Wait.stop(mainUIPause) end
	mainUIPause=safeWaitTime("UI",function()
		if refreshNightTactic6StoredCount~=nil then refreshNightTactic6StoredCount() end
		local context=mainUIBuildRefreshContext(source)
		if refreshUnitOfferHighlights~=nil then refreshUnitOfferHighlights() end
		if context==nil then
			mainUIPause=nil
			if afterRefresh~=nil then afterRefresh(false) end
			return
		end
		mainUIRefreshOutOfTurn(context)
		mainUIRefreshTurnControls(context)
		local playerState=mainUIRefreshPlayerState(context)
		mainUIRefreshLevelUpTurnText(context,playerState)
		mainUIRefreshRewardChecklist(context,playerState)
		if mainUIRefreshTurnAvailability(context,playerState)==false then
			mainUIPause=nil
			if afterRefresh~=nil then afterRefresh(true) end
			return
		end
		mainUIRefreshExtraTurn(context,playerState)
		mainUIRefreshFameRepMenu(context,playerState)
		mainUIRefreshEndRound(context)
		mainUIRefreshNoticeBoard(context)
		mainUIRefreshStatusPanel(context,playerState)
		UI.show("MainGame")
		mainUIPause=nil
		if afterRefresh~=nil then afterRefresh(true) end
	end,0.1)
end

--Add Icons to players Avatar and Rampaging Monsters
local avatarButtonRefreshPending=false
local avatarButtonRefreshQueued=false
avatarButtonXmlState={}
mapObjectScriptUIState={}
avatarButtonSpatialCell=3

local function mapObjectXmlHasContent(xml)
	for _,node in ipairs(xml or {}) do
		if node~=nil and node.tag~=nil then return true end
	end
	return false
end

--Map presentation UI is transient. Track writes from the common map UI paths so leaving the scripting
--zone can clear only objects that actually carry script UI. The exit helper still inspects untracked
--legacy/special-case UI before clearing, preserving the old catch-all behaviour without blind writes.
function setTrackedMapObjectUI(obj,xml)
	if obj==nil then return false end
	obj.UI.setXmlTable(xml)
	if mapObjectXmlHasContent(xml)==true then mapObjectScriptUIState[obj.guid]=true
	else mapObjectScriptUIState[obj.guid]=nil end
	return true
end

function clearMapObjectUIOnExit(obj)
	if obj==nil or obj.guid==nil then return false end
	local guid=obj.guid
	if mapObjectScriptUIState[guid]~=true then
		local existing=obj.UI.getXmlTable() or {}
		if mapObjectXmlHasContent(existing)~=true then
			avatarButtonXmlState[guid]=nil
			return false
		end
	end
	obj.UI.setXmlTable({{}})
	mapObjectScriptUIState[guid]=nil
	avatarButtonXmlState[guid]=nil
	return true
end

local function avatarButtonBucketKey(pos)
	return tostring(math.floor(pos[1]/avatarButtonSpatialCell))..":"..tostring(math.floor(pos[3]/avatarButtonSpatialCell))
end

local function avatarButtonNearbyObjects(buckets, pos)
	local nearby={}
	local baseX=math.floor(pos[1]/avatarButtonSpatialCell)
	local baseZ=math.floor(pos[3]/avatarButtonSpatialCell)
	for x=baseX-1, baseX+1 do
		for z=baseZ-1, baseZ+1 do
			local bucket=buckets[tostring(x)..":"..tostring(z)]
			if bucket~=nil then for _, details in ipairs(bucket) do nearby[#nearby+1]=details end end
		end
	end
	return nearby
end

local function avatarButtonXmlSignature(xml, scale, rotation)
	if xml==nil or xml[1]==nil or xml[1].tag==nil then return "empty" end
	local signature={tostring(scale), tostring(math.floor((rotation or 0)*10+0.5)/10)}
	for _, child in ipairs(xml[1].children or {}) do
		local attributes=child.attributes or {}
		local image=""
		if child.children~=nil and child.children[1]~=nil and child.children[1].attributes~=nil then image=child.children[1].attributes.image or "" end
		signature[#signature+1]=table.concat({child.tag or "", attributes.id or "", attributes.onClick or "", attributes.position or "", image}, "~")
	end
	return table.concat(signature, "|")
end

function applyAvatarButtonXml(obj, xml, signature)
	if obj==nil then return end
	local guid=obj.guid
	if avatarButtonXmlState[guid]~=signature then
		setTrackedMapObjectUI(obj,xml)
		avatarButtonXmlState[guid]=signature
	end
end

combatAttackOptionCounts=combatAttackOptionCounts or {}
combatAttackHorsemanOptionCounts=combatAttackHorsemanOptionCounts or {}

--A remote map action may outlive its owner's turn (notably when the Proxy follows a Mage Knight).
--Remove stale attack/restore controls without disturbing other object UI or doing empty writes.
local function clearStaleMapActionButtons(obj)
	local existing=obj.UI.getXmlTable() or {}
	local kept={}
	local removed=false
	for _,node in ipairs(existing) do
		local action=node.attributes~=nil and node.attributes.onClick or nil
		if node.tag=="Button" and (action=="global/attackLocation" or action=="global/restoreDestroyedSiteAtCurrentPlayer") then
			removed=true
		else
			kept[#kept+1]=node
		end
	end
	if removed==true then
		if #kept==0 then kept={{}} end
		setTrackedMapObjectUI(obj,kept)
	end
end

function addAvatarButtons()
	if avatarButtonRefreshPending==true then
		--Avatar pickup deliberately clears its old controls. Never discard a later location refresh just
		--because another rebuild is already waiting; one queued pass guarantees the settled hex wins.
		avatarButtonRefreshQueued=true
		return
	end
	avatarButtonRefreshPending=true
	safeWaitFrames("UI",function()
		local refreshAgain=avatarButtonRefreshQueued
		avatarButtonRefreshQueued=false
		avatarButtonRefreshPending=false
		--Schedule a coalesced follow-up before doing the current rebuild so even an unexpected error in
		--this pass cannot strand an avatar with the pickup-time empty UI.
		if refreshAgain==true then safeWaitFrames("UI",function() addAvatarButtons() end,1) end
		--Snapshot relevant map objects once. Nearby shield/marker/ruin checks use spatial buckets;
		--rampager/destroyed-site controls remain a small dedicated list because stale remote buttons must be cleared.
		local mapButtonBuckets={}
		local mapActionObjects={}
		--Map membership is already maintained by the shared runtime cache. Avoid asking the scripting
		--zone for its full object list again every time avatar controls refresh; sample positions only
		--for the small subset that can actually receive or influence map UI.
		local mapSnapshot=runtimeMapSnapshot()
		for _, playObj in pairs(mapSnapshot.objects or {}) do
			local guid=playObj.guid
			local name=scriptObjectId(playObj)
			local shield=isShieldObject(playObj)
			if shield or name:sub(-6)=="Marker" or monsterPugs[guid]~=nil or gStates.rampagingMonsters[guid]==true or (gStates.destroyedSites~=nil and gStates.destroyedSites[guid]~=nil) then
				local position=playObj.getPosition()
				local details={obj=playObj, guid=guid, name=shield and "Shield" or name, position=position, description=shield and shieldOwner(playObj) or nil}
				local key=avatarButtonBucketKey(position)
				if mapButtonBuckets[key]==nil then mapButtonBuckets[key]={} end
				mapButtonBuckets[key][#mapButtonBuckets[key]+1]=details
				if gStates.rampagingMonsters[guid]==true or (gStates.destroyedSites~=nil and gStates.destroyedSites[guid]~=nil) then mapActionObjects[#mapActionObjects+1]=details end
			end
		end

		local mapActionButtonsRefreshed={}
		--Only active turn-order Mage Knights can need avatar buttons. Resolve each physical avatar once.
		for order, player in pairs(turnOrder) do
			combatAttackOptionCounts[order]=0
			combatAttackHorsemanOptionCounts[order]=0
			local details=mageKnightsByName[player.mage]
			if details~=nil and playerDropoutInactive(order)==true then
				for _, avatarGUID in ipairs({details.model, details.token, details.standee}) do
					local inactiveAvatar=getObjectFromGUID(avatarGUID)
					if inactiveAvatar~=nil then applyAvatarButtonXml(inactiveAvatar, {{}}, "empty") end
				end
			end
			if details~=nil and details.shieldContainer~=nil and playerDropoutInactive(order)==false and player.mage~=gStates.positionMageKnight[5] then
				local modelObj=getObjectFromGUID(details.model)
				local tokenObj=getObjectFromGUID(details.token)
				local standeeObj=getObjectFromGUID(details.standee)
				local avatarObj=standeeObj or tokenObj or modelObj
				if avatarObj~=nil then
					local scale=standeeObj~=nil and 1 or (tokenObj~=nil and 0.53 or 0.9)
					local rotation=avatarObj.getRotation()[2]
					local avPos=avatarObj.getPosition()
					local mageShield=nil
					local mageMarker={}
					local avatarButton={{tag="Panel", attributes={id=details.markerContainer.."RotationPlane",
						height=300, width=300,
						position="0 0 "..tostring(-25/scale), rotation="0 0 "..tostring(rotation-180),
						color="rgba(0,0,0,0.0)"},
						children={}}}
					local cityHasMonsters=false
					local cityHasShields=true
					local turnTokenObj=getObjectFromGUID(player.turnOrderTokenGUID)
					local turnTokenFaceUp=turnTokenObj~=nil and turnTokenObj.is_face_down==false

					--Use City Model location as Avatar Location if in City.
					if player.avatarLocation~=nil and (player.avatarLocation:sub(1, 4)=="city" or player.avatarLocation=="Volkare's Camp") then
						for zoneGUID, citySearch in pairs(cityScriptZones) do
							local zoneObj=getObjectFromGUID(zoneGUID)
							if zoneObj~=nil then
								local mageFound=false
								for _, detail in pairs(zoneObj.getObjects()) do
									if joinLangEnglish(tostring(detail.getName() or ""))==player.mage then mageFound=true break end
								end
								if mageFound==true then
									if zoneGUID==volkare.discZone and (gStates.gameScenario=="Volkare's Return" or gStates.gameScenario=="Volkare's Return Blitz" or gStates.gameScenario=="Volkare's Quest" or gStates.gameScenario=="The War of Four") then
										local volkareObj=getObjectFromGUID(gStates.volkareModel)
										if volkareObj~=nil then avPos=volkareObj.getPosition() end
									else
										local cityObj=getObjectFromGUID(citySearch.cityGUID)
										if cityObj~=nil then avPos=cityObj.getPosition() end
									end
									local cityMonsters=gStates.cityMonsterQty[citySearch.cityGUID]
									if cityMonsters~=nil then
										for _, state in pairs(cityMonsters) do
											if state=="alive" then cityHasMonsters=true cityHasShields=false break end
										end
									end
									break
								end
							end
						end
					end

					--Only inspect objects in this avatar's neighbouring spatial buckets for local controls.
					local ruin="fight"
					local shieldCount=0
					for _, mapDetails in ipairs(avatarButtonNearbyObjects(mapButtonBuckets, avPos)) do
						local mapObject=mapDetails.obj
						local avatarToObjDistSquared=((mapDetails.position[1]-avPos[1])^2)+((mapDetails.position[3]-avPos[3])^2)
						if gStates.preEndTurn==false and monsterPugs[mapDetails.guid]~=nil and monsterPugs[mapDetails.guid].pugType=="yellow" and monsterPugs[mapDetails.guid].monsters==nil and avatarToObjDistSquared<1 and mapObject.is_face_down==false then
							ruin="offer"
							avatarButton[1].children[#avatarButton[1].children+1]={tag="Button", attributes={id="Attack"..details.mage,
								onClick="global/attackLocation",
								height=70/scale, width=50/scale,
								position="0 "..tostring(100/scale).." "..tostring(-25/scale), rotation="0 0 180",
								color="rgba(0,0,0,0.0)"},
								children={{tag="Image", attributes={image="Offer Button"}}}}
							combatAttackOptionCounts[order]=combatAttackOptionCounts[order]+1
						end
						if mapDetails.name=="Shield" and volkarePursuitShieldRegistered(mapObject)~=true and avatarToObjDistSquared<1.44 then
							if mageShield==nil then mageShield={} end
							mageShield[mapDetails.description]=true
							shieldCount=shieldCount+1
						end
						if mapDetails.name:sub(-6)=="Marker" and avatarToObjDistSquared<1 then
							mageMarker[mapDetails.name:sub(1, #mapDetails.name-7)]=true
						end
					end

					--Rampager and destroyed-site buttons can remain on remote objects, so refresh this small list for the active player.
					if order==gStates.turnNumber and gStates.preEndTurn==false then
						for _, mapDetails in ipairs(mapActionObjects) do
							local mapObject=mapDetails.obj
							local avatarToObjDistSquared=((mapDetails.position[1]-avPos[1])^2)+((mapDetails.position[3]-avPos[3])^2)
							if gStates.rampagingMonsters[mapDetails.guid]==true then
								mapActionButtonsRefreshed[mapDetails.guid]=true
								local existingButtons=mapObject.UI.getXmlTable() or {}
								local keptButtons={}
								for _, xmlParent in pairs(existingButtons) do if xmlParent.tag~="Button" then keptButtons[#keptButtons+1]=xmlParent end end
								existingButtons=keptButtons
								if player.combatIconHide~="Both" and turnTokenFaceUp==true and (avatarToObjDistSquared<9.61 or (avatarToObjDistSquared<26.01 and gStates.ambushingMonsters[mapDetails.guid]~=nil)) then
									existingButtons[#existingButtons+1]={tag="Button", attributes={id=mapDetails.guid..details.mage,
										onClick="global/attackLocation",
										height=70/0.9, width=70/0.9,
										position="0 "..tostring(120/0.9).." "..tostring(-20/0.9), rotation="0 0 180",
										color="rgba(0,0,0,0.0)"},
									children={{tag="Image", attributes={image="Attack Button"}}}}
									combatAttackOptionCounts[order]=combatAttackOptionCounts[order]+1
								end
								if #existingButtons==0 then existingButtons={{}} end
								setTrackedMapObjectUI(mapObject,existingButtons)
							end
							if gStates.gameScenario=="Against the Apocalypse Blitz" and gStates.destroyedSites~=nil and gStates.destroyedSites[mapDetails.guid]~=nil then
								mapActionButtonsRefreshed[mapDetails.guid]=true
								local existingButtons=mapObject.UI.getXmlTable() or {}
								local keptButtons={}
								for _, xmlParent in pairs(existingButtons) do if xmlParent.tag~="Button" then keptButtons[#keptButtons+1]=xmlParent end end
								existingButtons=keptButtons
								if player.combatIconHide~="Both" and turnTokenFaceUp==true and avatarToObjDistSquared<9.61 and avatarToObjDistSquared>1 then
									existingButtons[#existingButtons+1]={tag="Button", attributes={id=mapDetails.guid..details.mage,
										onClick="global/restoreDestroyedSiteAtCurrentPlayer",
										height=100/0.9, width=100/0.9,
										position="0 "..tostring(120/0.9).." "..tostring(-20/0.9), rotation="0 0 180",
										color="rgba(0,0,0,0.0)"},
									children={{tag="Image", attributes={image="Restore Button"}}}}
								end
								if #existingButtons==0 then existingButtons={{}} end
								setTrackedMapObjectUI(mapObject,existingButtons)
							end
						end
					end

					local dungeonLordsConqueredSite=gStates.gameScenario=="Dungeon Lords" and (player.avatarLocation=="dungeon" or player.avatarLocation=="tomb") and mageShield~=nil

					--Marker can be dropped
					if mageMarker[details.mage]==nil then
						avatarButton[1].children[#avatarButton[1].children+1]={tag="Button", attributes={id=details.markerContainer.."MarkerDrop",
							onClick="global/shieldDrop",
							height=70/scale, width=70/scale,
							position=tostring(-70/scale).." "..tostring(100/scale).." "..tostring(-25/scale), rotation="0 0 180",
							color="rgba(0,0,0,0.0)"},
							children={{tag="Image", attributes={image="Marker Button "..details.mage}}}}
					end
					--Shield can be dropped
					if player.avatarLocation~=nil and ((mageShield==nil and not (gStates.gameScenario=="Conquer and Hold" and mageKnightAlliedOwnedSiteAt(player.seatPos,avPos)) and (player.avatarLocation=="keep" or player.avatarLocation=="mage tower"
							or player.avatarLocation=="monastery" or player.avatarLocation=="ruin"
							or ((player.avatarLocation=="dungeon" or player.avatarLocation=="tomb") and gStates.gameScenario~="Dungeon Lords")
							or player.avatarLocation=="monster den" or player.avatarLocation=="spawning grounds"
							or (player.avatarLocation=="glade" and (gStates.gameScenario=="Life and Death" or gStates.gameScenario=="Druid Nights"))
							or (player.avatarLocation=="graveyard" and (gStates.gameScenario~="The Realm of the Dead Blitz" or realmDeadEnemiesAtPosition(avPos)~=true)))
						or ((player.avatarLocation=="maze" or player.avatarLocation=="labyrinth") and shieldCount<3 and (mageShield==nil or mageShield[details.mage]==nil))
						or ((player.avatarLocation=="ziggurat" or player.avatarLocation=="pyramid") and shieldCount<3 and (mageShield==nil or mageShield[details.mage]==nil))
						or (player.avatarLocation=="glade" and mageShield~=nil and mageShield[details.mage]==nil)
						or ((player.avatarLocation:sub(1, 4)=="city" or player.avatarLocation=="Volkare's Camp") and cityHasShields==false and scenarioList[gStates.scenarioRef][gStates.playersRef].cityLevels[#scenarioList[gStates.scenarioRef][gStates.playersRef].cityLevels]~=0))) then
						avatarButton[1].children[#avatarButton[1].children+1]={tag="Button", attributes={id=details.shieldContainer.."ShieldDrop",
							onClick="global/shieldDrop",
							height=70/scale, width=70/scale,
							position=tostring(62/scale).." "..tostring(100/scale).." "..tostring(-25/scale), rotation="0 0 180",
							color="rgba(0,0,0,0.0)"},
							children={{tag="Image", attributes={image="Shield Button "..details.mage}}}}
					end
					--Attack / Volkare Pursuit / Druid Ritual share one compact vertical stack.
					--Each available action takes the next 70-unit slot, so unavailable actions leave no gaps.
					local specialActionY=100
					--monster can be fought at avatar location
					if gStates.preEndTurn==false and player.avatarLocation~=nil and order==gStates.turnNumber and player.combatIconHide=="None" and turnTokenFaceUp==true
						and (((mageShield==nil or ((gStates.gameScenario=="Conquer and Hold" and player.avatarLocation=="mage tower" and mageShield[details.mage]==nil and not mageKnightAlliedOwnedSiteAt(player.seatPos,avPos))
                            or (gStates.gameScenario=="The Council versus the Apocalypse" and player.avatarLocation=="mage tower"
                                and mageShield[details.mage]==nil and councilApocalypseSiteOwnerAt(avPos)~=nil))) and (player.avatarLocation=="mage tower"
							or player.avatarLocation=="monster den" or player.avatarLocation=="spawning grounds"
							or (player.avatarLocation=="glade" and gStates.gameScenario=="Life and Death") or player.avatarLocation=="graveyard"
							or (player.avatarLocation=="mine" and gStates.gameScenario=="Mines Liberation")
							or (player.avatarLocation:sub(1, 4)=="city" and gStates.gameScenario=="The Lost Relic Blitz")
							or player.avatarLocation=="monastery" or (player.avatarLocation=="ruin" and ruin=="fight")))
						or (((player.avatarLocation=="dungeon" or player.avatarLocation=="tomb") and dungeonLordsConqueredSite~=true)
							or player.avatarLocation=="hidden valley"
							or player.avatarLocation=="necropolis"
							or (player.avatarLocation=="keep" and mageKnightAlliedKeepOccupied(player.seatPos,avPos)==false
								and (((mageShield==nil or mageShield[details.mage]==nil)
								and (gStates.coop==0 or gStates.WarOfFourComp==true))
									or (mageShield==nil and gStates.coop==1 and gStates.WarOfFourComp~=true)))
							or ((player.avatarLocation=="maze" or player.avatarLocation=="labyrinth") and shieldCount<3 and (mageShield==nil or mageShield[details.mage]==nil))
							or ((player.avatarLocation=="ziggurat" or player.avatarLocation=="pyramid") and shieldCount<3 and (mageShield==nil or mageShield[details.mage]==nil))
							or ((player.avatarLocation:sub(1, 4)=="city" or player.avatarLocation=="Volkare's Camp") and cityHasMonsters==true and scenarioList[gStates.scenarioRef][gStates.playersRef].cityLevels[#scenarioList[gStates.scenarioRef][gStates.playersRef].cityLevels]~=0))) then
						avatarButton[1].children[#avatarButton[1].children+1]={tag="Button", attributes={id="Attack"..details.mage,
							onClick="global/attackLocation",
							height=70/scale, width=70/scale,
							position="0 "..tostring(specialActionY/scale).." "..tostring(-25/scale), rotation="0 0 180",
							color="rgba(0,0,0,0.0)"},
							children={{tag="Image", attributes={image="Attack Button"}}}}
						combatAttackOptionCounts[order]=combatAttackOptionCounts[order]+1
						specialActionY=specialActionY+70
					end
					--Against the Horsemen: a Horseman can only be attacked from the same hex. Keep this as a
					--separate Avatar action so an unconquered site's normal Attack can be chosen without also
					--adding the Horseman. If the Horseman action is chosen on a fortified site, attackLocation
					--still brings that site's mandatory defenders into the same combat.
					if gStates.preEndTurn==false and order==gStates.turnNumber and player.combatIconHide~="Both" and turnTokenFaceUp==true then
						for _,horseOption in ipairs(horsemanAttackOptions(order,avPos)) do
							avatarButton[1].children[#avatarButton[1].children+1]={tag="Button",attributes={id="Horse|"..horseOption.key.."|"..details.mage,
								onClick="global/horsemanAttackAction",height=70/scale,width=70/scale,
								position="0 "..tostring(specialActionY/scale).." "..tostring(-25/scale),rotation="0 0 180",color="rgba(0,0,0,0.0)"},
								children={{tag="Image",attributes={image="Horseman Attack Button"}}}}
							combatAttackOptionCounts[order]=combatAttackOptionCounts[order]+1
							combatAttackHorsemanOptionCounts[order]=combatAttackHorsemanOptionCounts[order]+1
							specialActionY=specialActionY+70
						end
					end
					--Once the Volkare's Quest portal is closed it is an ordinary hex; if Volkare shares it with the active Mage Knight, use his dedicated army attack path.
					if gStates.preEndTurn==false and order==gStates.turnNumber and player.combatIconHide=="None" and turnTokenFaceUp==true
						and gStates.gameScenario=="Volkare's Quest" and gStates.volkarePortalClosed==true and player.avatarLocation=="portal"
						and gStates.volkareModel~=nil then
						local volkareObj=getObjectFromGUID(gStates.volkareModel)
						if volkareObj~=nil then
							local volkarePos=volkareObj.getPosition()
							if ((volkarePos[1]-avPos[1])^2)+((volkarePos[3]-avPos[3])^2)<1 then
								avatarButton[1].children[#avatarButton[1].children+1]={tag="Button", attributes={id="Volkar"..details.mage,
									onClick="global/attackLocation",
									height=70/scale, width=70/scale,
									position="0 "..tostring(specialActionY/scale).." "..tostring(-25/scale), rotation="0 0 180",
									color="rgba(0,0,0,0.0)"},
									children={{tag="Image", attributes={image="Attack Button"}}}}
								combatAttackOptionCounts[order]=combatAttackOptionCounts[order]+1
								specialActionY=specialActionY+70
							end
						end
					end
					--Conquered Camp-as-City Pursuit. The fourth slot is shared with Druid Nights; if both are legal, Druid moves one slot higher.
					local pursuitInfo=volkarePursuitActionInfo(order)
					if pursuitInfo~=nil then
						combatAttackOptionCounts[order]=combatAttackOptionCounts[order]+1
						if gStates.volkarePursuitChoicePlayer==order then
							local choices={{"Green",-58,"rgb(0.25,0.72,0.25)"},{"Red",0,"rgb(0.78,0.22,0.22)"},{"Both",58,"rgb(0.75,0.75,0.75)"}}
							for _,choice in ipairs(choices) do
								avatarButton[1].children[#avatarButton[1].children+1]={tag="Button",attributes={id="VPursuit"..choice[1].."|"..details.mage,onClick="global/volkarePursuitAction",
									height=58/scale,width=54/scale,position=tostring(choice[2]/scale).." "..tostring(specialActionY/scale).." "..tostring(-25/scale),rotation="0 0 180",color=choice[3]},
									children={{tag="Text",attributes={text=choice[1]=="Both" and "G+R" or choice[1]:sub(1,1),fontSize=24/scale,color="rgb(1,1,1)",alignment="MiddleCenter"}}}}
							end
						else
							avatarButton[1].children[#avatarButton[1].children+1]={tag="Button",attributes={id="VPursuitOpen|"..details.mage,onClick="global/volkarePursuitAction",
								height=70/scale,width=70/scale,position="0 "..tostring(specialActionY/scale).." "..tostring(-25/scale),rotation="0 0 180",color="rgba(0,0,0,0.0)"},
								children={{tag="Image",attributes={image=volkarePursuitButtonImageAsset}}}}
						end
						specialActionY=specialActionY+70
					end
					--Druid nights
					if player.avatarLocation~=nil and order==gStates.turnNumber and player.combatIconHide=="None" and turnTokenFaceUp==true and gStates.gameScenario=="Druid Nights" and #player.gladesMarked>=1 and gStates.dayRound==false and player.druidNightsLastRitualRound~=gStates.currentRound and druidNightsCanIncantHere(order)==true then
						avatarButton[1].children[#avatarButton[1].children+1]={tag="Button", attributes={id="Incant"..details.mage,
							onClick="global/druidNightsRitualAction",height=70/scale,width=70/scale,
							position="0 "..tostring(specialActionY/scale).." "..tostring(-25/scale),rotation="0 0 180",color="rgba(0,0,0,0.0)"},children={{tag="Image",attributes={image="Incantation Button"}}}}
					end
					--Restore Site. The Apocalypse expansion only permits restoration in Against the Apocalypse.
					if gStates.gameScenario=="Against the Apocalypse Blitz" and player.avatarLocation~=nil and order==gStates.turnNumber and player.combatIconHide=="None" and turnTokenFaceUp==true and player.avatarLocation=="destroyed" then
						avatarButton[1].children[#avatarButton[1].children+1]={tag="Button", attributes={id="Restor"..details.mage,
							onClick="global/restoreDestroyedSiteAtCurrentPlayer",
							height=70/scale, width=70/scale,
							position="0 "..tostring(100/scale).." "..tostring(-25/scale), rotation="0 0 180",
							color="rgba(0,0,0,0.0)"},
							children={{tag="Image", attributes={image="Restore Button"}}}}
					end
					if #avatarButton[1].children==0 then avatarButton={{}} end
					local avatarXmlSignature=avatarButtonXmlSignature(avatarButton, scale, rotation)
					applyAvatarButtonXml(modelObj, avatarButton, avatarXmlSignature)
					applyAvatarButtonXml(tokenObj, avatarButton, avatarXmlSignature)
					applyAvatarButtonXml(standeeObj, avatarButton, avatarXmlSignature)
				end
			end
		end
		--When the active turn is Proxy/Dummy/Volkare (or the human avatar cannot be refreshed),
		--no real Mage Knight rewrites these remote buttons. Explicitly remove last turn's controls.
		for _,mapDetails in ipairs(mapActionObjects) do
			if mapActionButtonsRefreshed[mapDetails.guid]~=true then clearStaleMapActionButtons(mapDetails.obj) end
		end
	end, 5)
end

--drop a shield or marker on avatar location

function refreshPlayerSeatColors()
	if gStates==nil or gStates.handColors==nil then return end
	for _, playerData in pairs(turnOrder) do
		if playerData.seatPos~=nil and playerData.mage~=gStates.positionMageKnight[5] then
			local color=nil
			for handColor, seatPos in pairs(gStates.handColors) do if seatPos==playerData.seatPos then color=handColor break end end
			if color~=nil then
				for _, mageData in pairs(mageKnights) do
					if mageData.mage==playerData.mage then
						local model=getObjectFromGUID(mageData.model)
						local standee=getObjectFromGUID(mageData.standee)
						local bar=getObjectFromGUID(colorBand[playerData.seatPos])
						if model~=nil then model.setColorTint(color) end
						if standee~=nil then standee.setColorTint(color) end
						if bar~=nil then bar.setColorTint(color) end
						break
					end
				end
			end
		end
	end
end

function applyColorBarButtons()
	for position, barGUID in pairs(colorBand) do
		local buttons={{tag="Button", attributes={id=barGUID.."changeMatDown",
			onClick="global/changeMatImage", onMouseDown="global/ButtonClickDown", onMouseUp="global/ButtonClickUp",
			height=29, width=3, color="rgba(0,0,0,0.0)",
			position="-90 30 -40", rotation="0 0 180"},
				children={{tag="Image", attributes={id=barGUID.."changeMatDownImage", image="Overkill Down"}}}},
			{tag="Button", attributes={id=barGUID.."changeMatUp",
			onClick="global/changeMatImage", onMouseDown="global/ButtonClickDown", onMouseUp="global/ButtonClickUp",
			height=29, width=3, color="rgba(0,0,0,0.0)",
			position="-95 30 -40", rotation="0 0 180"},
				children={{tag="Image", attributes={id=barGUID.."changeMatUpImage", image="Overkill Up"}}}}}
		if getObjectFromGUID(barGUID)~=nil then
			local barSkip=false
			local barPlayerIndex=nil
			local barPlayerData=nil
			for playerIndex, playerData in pairs(turnOrder) do
				if playerData.seatPos==position then
					if playerData.mage==gStates.positionMageKnight[5] then barSkip=true
					else barPlayerIndex=playerIndex barPlayerData=playerData end
					break
				end
			end
			local handColorList={"White", "Brown", "Red", "Orange", "Yellow", "Green", "Teal", "Blue", "Purple", "Pink"}
			local loopCount=1
			for _, handColor in pairs(handColorList) do
				local available=true
				for _, playerData in pairs(turnOrder) do
					for _, seat in pairs(Player.getAvailableColors()) do
						if playerData.mage~=gStates.positionMageKnight[5] and math.ceil((Player[seat].getHandTransform().position[1]+97.59)/40)==playerData.seatPos and seat==handColor then available=false break end
					end
				end
				if available==true then
					buttons[#buttons+1]={tag="Button", attributes={id=barGUID..handColor,
						onClick="global/changePositionColor",
						height=25, width=3,
						position=tostring(102-(loopCount*5)).." 30 -40", rotation="0 0 180",
						color=handColor}}
					loopCount=loopCount+1
				end
			end
			if barPlayerData~=nil then
				local dropText="{en}DROP OUT{it}RITIRATI{ru}ВЫЙТИ{zh-tw}退出{zh-cn}退出{ko}이탈{es}ABANDONAR{fr}ABANDONNER{pt-br}SAIR{de}AUSSTEIGEN"
				local dropVisible=false
				local dropInteractable=false
				local dropImage="Sliced Button/Button Object Active"
				if barPlayerData.dropoutState=="dropped" then
					dropText="{en}DROPPED OUT{it}RITIRATO{ru}ВЫШЕЛ{zh-tw}已退出{zh-cn}已退出{ko}이탈함{es}ABANDONÓ{fr}ABANDONNÉ{pt-br}SAIU{de}AUSGESTIEGEN" dropVisible=true dropImage="Sliced Button/Button Object Deactive"
				elseif barPlayerData.dropoutState=="pending" then
					dropText="{en}UNDO DROP OUT{it}ANNULLA RITIRO{ru}ОТМЕНИТЬ ВЫХОД{zh-tw}取消退出{zh-cn}取消退出{ko}이탈 취소{es}DESHACER ABANDONO{fr}ANNULER L’ABANDON{pt-br}DESFAZER SAÍDA{de}AUSSTIEG RÜCKGÄNGIG" dropVisible=dropoutCoopLocked()==false dropInteractable=dropVisible
				elseif gStates.firstStarted==true and barPlayerIndex~=gStates.turnNumber and dropoutCoopLocked()==false and activeMageKnightCount()>=3 then
					dropVisible=true dropInteractable=true
				end
				if dropVisible==true then
					--The color bar is a cube scaled {19.80, 0.01, 2.50}; counter-scale X/Z so this renders like a normal Claim-style button.
					buttons[#buttons+1]={tag="Button", attributes={id=barGUID.."DropOut", onClick="global/togglePlayerDropoutRequest", onMouseDown="global/ButtonClickDown", onMouseUp="global/ButtonClickUp",
						height=200, width=800, position="-70 30 -40", rotation="0 0 0", scale="0.01778 0.1408", interactable=dropInteractable},
						children={{tag="Image", attributes={id=barGUID.."DropOutImage", image=dropImage, type="Sliced"}},
							{tag="Text", attributes={id=barGUID.."DropOutText", font="Fonts/MKCardText", fontSize=90, fontStyle="Normal", alignment="MiddleCenter", resizeTextForBestFit="true", resizeTextMaxSize=90, text=dropText}}}}
				end
			end

            if barSkip==false then
                if barPlayerData~=nil and gStates.gameScenario=="The Council versus the Apocalypse" then
                    local side=councilApocalypseFactionAtSeat(position)
                    local factionLabel=side=="Council" and "{en}COUNCIL{it}CONSIGLIO{ru}СОВЕТ{zh-tw}議會{zh-cn}议会{ko}평의회{es}CONSEJO{fr}CONSEIL{pt-br}CONSELHO{de}RAT"
                        or (side=="Apocalypse" and "{en}APOCALYPSE{it}APOCALISSE{ru}АПОКАЛИПСИС{zh-tw}末日{zh-cn}末日{ko}아포칼립스{es}APOCALIPSIS{fr}APOCALYPSE{pt-br}APOCALIPSE{de}APOKALYPSE"
                        or (side=="Independent" and "{en}INDEPENDENT{it}INDIPENDENTE{ru}НЕЗАВИСИМЫЙ{zh-tw}獨立{zh-cn}独立{ko}독립{es}INDEPENDIENTE{fr}INDÉPENDANT{pt-br}INDEPENDENTE{de}UNABHÄNGIG"
                        or "{en}CHOOSE SIDE{it}SCEGLI FAZIONE{ru}ВЫБЕРИТЕ СТОРОНУ{zh-tw}選擇陣營{zh-cn}选择阵营{ko}세력 선택{es}ELIGE BANDO{fr}CHOISIR CAMP{pt-br}ESCOLHA UM LADO{de}SEITE WÄHLEN"))
                    buttons[#buttons+1]={tag="Button",attributes={id=barGUID.."FactionCycle",onClick="global/cycleCouncilApocalypseFaction",
                        height=200,width=800,position="50 30 -40",rotation="0 0 0",scale="0.01778 0.1408"},
                        children={{tag="Image",attributes={image="Sliced Button/Button Object Active",type="Sliced"}},
                            {tag="Text",attributes={font="Fonts/MKCardText",fontSize=90,fontStyle="Normal",alignment="MiddleCenter",
                                resizeTextForBestFit="true",resizeTextMaxSize=90,text=factionLabel}}}}
                elseif barPlayerData~=nil and ((gStates.coop==1 and (gStates.playerCount or 0)>=2)
                    or (gStates.coop==0 and (gStates.playerCount or 0)>=3)) then
                    local team=mageKnightSeatTeam(position)
                    local shareHands=gStates.coop==1
                    local teamLabel=team==0 and "{en}NO TEAM{it}NESSUNA SQUADRA{ru}БЕЗ КОМАНДЫ{zh-tw}無隊伍{zh-cn}无队伍{ko}팀 없음{es}SIN EQUIPO{fr}SANS ÉQUIPE{pt-br}SEM EQUIPE{de}KEIN TEAM" or ("{en}Team "..team.."{it}Squadra "..team.."{ru}Команда "..team.."{zh-tw}隊伍 "..team.."{zh-cn}队伍 "..team.."{ko}팀 "..team.."{es}Equipo "..team.."{fr}Équipe "..team.."{pt-br}Equipe "..team.."{de}Team "..team)
                    if shareHands then teamLabel=(gStates.coopShareHands or {})[position]==true and "{en}HIDE HAND{it}NASCONDI MANO{ru}СКРЫТЬ РУКУ{zh-tw}隱藏手牌{zh-cn}隐藏手牌{ko}손패 숨기기{es}OCULTAR MANO{fr}MASQUER MAIN{pt-br}OCULTAR MÃO{de}HAND VERBERGEN" or "{en}SHARE HAND{it}CONDIVIDI MANO{ru}ПОКАЗАТЬ РУКУ{zh-tw}分享手牌{zh-cn}共享手牌{ko}손패 공유{es}COMPARTIR MANO{fr}PARTAGER MAIN{pt-br}PARTILHAR MÃO{de}HAND TEILEN" end
                    buttons[#buttons+1]={tag="Button",attributes={id=barGUID.."TeamCycle",onClick="global/cycleMageKnightSeatTeam",
                        onMouseDown="global/ButtonClickDown",onMouseUp="global/ButtonClickUp",
                        height=200,width=800,position="50 30 -40",rotation="0 0 0",scale="0.01778 0.1408"},
                        children={{tag="Image",attributes={id=barGUID.."TeamCycleImage",image="Sliced Button/Button Object Active",type="Sliced"}},
                            {tag="Text",attributes={font="Fonts/MKCardText",fontSize=90,fontStyle="Normal",alignment="MiddleCenter",
                                resizeTextForBestFit="true",resizeTextMaxSize=90,text=teamLabel}}}}
                end
                getObjectFromGUID(barGUID).UI.setXmlTable(buttons)
            end
		end
	end
	refreshPlayAreaScaleControls()
end


function openBugReportPanel(player, value, id)
	if value~="-1" then return end
	local opened=UI.getAttribute("SendBugRequest","active")=="true"
	UI.setAttribute("SendBugRequest","active",opened and "false" or "true")
end

function setBugReportComment(player, value, id)
	UI.setAttribute(id, "text", value)
end

local LOWER_TABLE_GUID="3d4319"
local LOWER_TABLE_SURFACE_GUID="519f96"
local TABLE_LABELS_ROOT_ID="TableLabelsRoot"
local TABLE_TURN_ORDER_HELP_ID="TableTurnOrderHelp"
local TABLE_LABELS_EXTENSION_UP="0 0 -100"
local TABLE_LABELS_EXTENSION_DOWN="0 0 -120"

local function setTableLabelHeight(tableObj,position)
	if tableObj==nil or tableObj.UI.getAttribute(TABLE_LABELS_ROOT_ID,"position")==nil then return false end
	--The labels remain at roughly the same world height while the Table Extension itself moves 0.2.
	tableObj.UI.setAttribute(TABLE_LABELS_ROOT_ID,"position",position)
	return true
end

function tableExtensionUIReady()
	local tableObj=getObjectFromGUID(LOWER_TABLE_GUID)
	return tableObj~=nil and tableObj.UI.getAttribute(TABLE_LABELS_ROOT_ID,"position")~=nil
end

function refreshTurnOrderHelpVisibility()
	local tableObj=getObjectFromGUID(LOWER_TABLE_GUID)
	if tableObj==nil or tableObj.UI.getAttribute(TABLE_TURN_ORDER_HELP_ID,"active")==nil then return false end
	local visible=gStates==nil or gStates.turnOrderHelpDismissed~=true
	tableObj.UI.setAttribute(TABLE_TURN_ORDER_HELP_ID,"active",visible and "true" or "false")
	return true
end

local SITE_DESCRIPTION_HOST_GUID="03de4d"
local SITE_DESCRIPTION_LABEL_ID="TableSiteDescriptionsLabel"
local SITE_DESCRIPTION_TEXT="{en}Site Descriptions{it}Descrizioni dei Siti{ru}Описание Мест{zh-tw}地點說明{zh-cn}地点说明{ko}장소 참고 카드{es}Descripción de Lugares{fr}Descriptions du site{pt-br}Descrição de Local{de}Website-Beschreibungen"
local DISTRIBUTED_TABLE_LABEL_GUIDS={SITE_DESCRIPTION_HOST_GUID,"e0945c"}

function siteDescriptionObjectOnLoad()
	local host=getObjectFromGUID(SITE_DESCRIPTION_HOST_GUID)
	if host==nil then return false end
	--03de4d is the permanent Roll Dungeon Die bag near the Site Descriptions area.
	--Its transform is roughly {-65.23,1.03,-26.03}, scale 1, Y rotation 180. These local UI
	--coordinates start the label near the old F8 world position {-60.08,1.00,-25.07}.
	local xml=[=[
<Defaults>
    <Text font="Fonts/MKCardTittle" color="#FFFFFF" alignment="MiddleCenter"
          resizeTextForBestFit="true" resizeTextMinSize="30" raycastTarget="false"/>
</Defaults>
<Text id="TableSiteDescriptionsLabel"
      width="1100" height="200"
      position="-516 -20 -10"
      rotation="0 0 180"
      scale="0.91 0.91"
      resizeTextMaxSize="100">]=]..SITE_DESCRIPTION_TEXT..[=[</Text>
]=]
	host.UI.setXml(xml)
	return true
end

function siteDescriptionTranslationRefresh()
	local host=getObjectFromGUID(SITE_DESCRIPTION_HOST_GUID)
	if host==nil then return false end
	host.UI.setAttribute(SITE_DESCRIPTION_LABEL_ID,"text",SITE_DESCRIPTION_TEXT)
	return true
end

function refreshTableExtensionUI()
	local tableObj=getObjectFromGUID(LOWER_TABLE_GUID)
	if tableObj==nil or tableExtensionUIReady()~=true then return false end
	local tableY=tableObj.getPosition()[2]
	setTableLabelHeight(tableObj,tableY<0 and TABLE_LABELS_EXTENSION_DOWN or TABLE_LABELS_EXTENSION_UP)
	refreshTurnOrderHelpVisibility()
	--Static object XML does not resolve the mod's {en}/{ru}/... strings by itself. Re-setting those
	--Text values through the UI API uses the same translation path already used by Global XML.
	reapplyObjectXmlText(tableObj)
	for _,guid in ipairs(DISTRIBUTED_TABLE_LABEL_GUIDS) do
		local obj=getObjectFromGUID(guid)
		if obj~=nil then reapplyObjectXmlText(obj) end
	end
	--The Spell source owns both the moving deed labels and its offer-size controls.
	refreshDeedOfferAdjustUI()
	return true
end

function lowerTable(player, mouseButton, id)
	if mouseButton~="-1" then return end
	local tableObj=getObjectFromGUID(LOWER_TABLE_GUID)
	local surfaceObj=getObjectFromGUID(LOWER_TABLE_SURFACE_GUID)
	if tableObj==nil or surfaceObj==nil then return end
	local tableY=tableObj.getPosition()[2]
	if tableY==0 then
		tableObj.setPosition({0.00, -0.2, -5.00})
		surfaceObj.setScale({200, 1, 200})
		surfaceObj.setPosition({0.00, 0.77, -5.00})
		setTableLabelHeight(tableObj,TABLE_LABELS_EXTENSION_DOWN)
		skillButtonActivate()
		return
	end
	if tableY<0 then
		tableObj.setPosition({0.00, 0.0, -5.00})
		surfaceObj.setScale({1, 1, 1})
		surfaceObj.setPosition({0.00, -0.2, -5.00})
		setTableLabelHeight(tableObj,TABLE_LABELS_EXTENSION_UP)
		skillButtonActivate()
	end
end


cameraControlViewing=cameraControlViewing or {}
function cameraControl(player, mouseButton, id)
	if mouseButton=="-1" then
		--Expand Camera Control only for the players currently viewing its detail panel.
		if gStates.cameraControlTopDown==nil then gStates.cameraControlTopDown=75 end
		if type(gStates.cameraFollowEnemy)~="boolean" then gStates.cameraFollowEnemy=true end
		if id=="cameraControlStart" or id=="tacticChanged" then
			UI.setAttribute("followEnemyView", "isOn", gStates.cameraFollowEnemy and "true" or "false")
			local height=329--Base height without the optional Quest camera button; includes both checkbox rows.
			UI.setAttribute("tacticView", "active", "true")
			UI.setAttribute("dummyView", "active", "true")
			UI.setAttribute("questView", "active", "false")
			if apocalypseQuestsUsed()==true or gStates.questMod==true then height=height+28 UI.setAttribute("questView", "active", "true") end
			if gStates.tacticShown==false then height=height-28 UI.setAttribute("tacticView", "active", "false") end
			if gStates.coop==0 then height=height-28 UI.setAttribute("dummyView", "active", "false") end

			--tacticChanged only refreshes the contents/height; it must not change who has the menu open.
			if id=="cameraControlStart" then
				local alreadyViewing=false
				local temp={}
				for a=1, #cameraControlViewing, 1 do
					if cameraControlViewing[a]==player.color then
						alreadyViewing=true
					else
						temp[#temp+1]=cameraControlViewing[a]
					end
				end
				if alreadyViewing then cameraControlViewing=temp else cameraControlViewing[#cameraControlViewing+1]=player.color end
			end

			--As with the ScoreBoard, never use an empty visibility string: empty means visible to everyone.
			if #cameraControlViewing<1 then
				UI.setAttribute("cameraControlDetail", "active", "false")
				UI.setAttribute("cameraControl", "height", "35")
				UI.setAttribute("cameraControlDetail", "height", "0")
				return
			end

			setUIVisibility("cameraControlDetail",cameraControlViewing)
			UI.setAttribute("cameraControlDetail", "active", "true")
			UI.setAttribute("cameraControl", "height", tostring(height))
			UI.setAttribute("cameraControlDetail", "height", tostring(height-35))
			return
		end
		--move player camera to desired position
		if player.color~="Grey" then
			--Player Board and Follow Enemy deliberately share this exact resolver/focus point.
			if id=="playAreaView" then
				local view=cameraControlPlayerBoardView(player.color)
				if view~=nil then Player[player.color].lookAt(view) end
				return
			end
			local lookAtPos={0, 0, 0}
			if id=="dummyView" then
				local dummyObj=getObjectFromGUID(dummyBoard)
				if dummyObj~=nil then lookAtPos=dummyObj.getPosition() end
			end--dummy board position
			for turn, playerDetails in pairs(turnOrder) do
				if (player.color~="Black" and Player[player.color].getHandTransform()~=nil and playerDetails.seatPos==math.ceil((Player[player.color].getHandTransform().position[1]+97.59)/40)) or
				   (player.color=="Black" and turn==gStates.turnNumber) then
					if id=="mapView" then
						for indexMage=1, #mageKnights, 1 do
							if mageKnights[indexMage].mage==playerDetails.mage then--figures out which Mage is in that position
								local modelObj=getObjectFromGUID(mageKnights[indexMage].model)
								local standeeObj=getObjectFromGUID(mageKnights[indexMage].standee)
								local tokenObj=getObjectFromGUID(mageKnights[indexMage].token)
								if modelObj~=nil then lookAtPos=modelObj.getPosition() end
								if standeeObj~=nil then lookAtPos=standeeObj.getPosition() end
								if tokenObj~=nil then lookAtPos=tokenObj.getPosition() end
								if lookAtPos[1]<-42 then
									if gStates.gameScenario=="Against the Horsemen Blitz" then
										lookAtPos=againstHorsemenCentralGladePosition(0) or lookAtPos
									else
										local wedgeObj=getObjectFromGUID(startTerrain.wedge)
										local openObj=getObjectFromGUID(startTerrain.open)
										if wedgeObj~=nil then lookAtPos=wedgeObj.getPosition()
										elseif openObj~=nil then lookAtPos=openObj.getPosition() end
									end
								end
								break
							end
						end
					end
					break
				end
			end
			local offerPreset=cameraControlPresetView("offerView")
			local questPreset=cameraControlPresetView("questView")
			local data={["mapView"]={pos={lookAtPos[1]+4,0,lookAtPos[3]+1}, pitch=gStates.cameraControlTopDown, yaw=0, dist=20},--clicking players avatar
						["playAreaView"]={pos={lookAtPos[1]+4,0,lookAtPos[3]-1}, pitch=gStates.cameraControlTopDown, yaw=0, dist=27},--clicking player board
						["dummyView"]={pos={lookAtPos[1],0,lookAtPos[3]-1}, pitch=gStates.cameraControlTopDown, yaw=0, dist=20},--dummy board
						["offerView"]={pos=offerPreset.position, pitch=offerPreset.pitch, yaw=offerPreset.yaw, dist=offerPreset.distance},
						["questView"]={pos=questPreset.position, pitch=questPreset.pitch, yaw=questPreset.yaw, dist=questPreset.distance},--Quest setup area (Apocalypse Dragon or fan-made Quest Variant)
						["tacticView"]={pos={0, 0, -15.00}, pitch=gStates.cameraControlTopDown, yaw=0, dist=20},
						["fameView"]={pos={30.0, 0, 12.0}, pitch=gStates.cameraControlTopDown, yaw=0, dist=30},
						["rulesView"]={pos={63.12, 0, 34.0}, pitch=gStates.cameraControlTopDown, yaw=0, dist=20},
						["monsterInfoView"]={pos={-12.7, 0, 34.5}, pitch=gStates.cameraControlTopDown, yaw=0, dist=17},
						["siteInfoView"]={pos={-62.0, 0, -16.5}, pitch=gStates.cameraControlTopDown, yaw=0, dist=18}}
			local view=data[id]
			if view~=nil then Player[player.color].lookAt({position=view.pos, pitch=view.pitch, yaw=view.yaw, distance=view.dist}) end
		end
	end
end

function cameraControlFollowEnemy(player, value, id)
	gStates.cameraFollowEnemy=value=="True"
end

function cameraControlTopDown(player, value, id)
	if value=="True" then
		gStates.cameraControlTopDown=90
	else
		gStates.cameraControlTopDown=75
	end
end

local RESOURCE_TRACKER_EXPANDERS={["DisplayMoveCosts"]={"MoveCosts",240}}
local resourceTrackerVisibleHeight=140 -- Safe initial size before the first resource scan.
function resourceTrackerSyncLayout(expanded,changedPanel,changedActive)
    if expanded==nil then expanded=UI.getAttribute("ResourceTrackerDetail","active")=="true" end
    if changedPanel=="MoveCosts" then
        UI.setAttribute("MoveCosts","active",changedActive and "true" or "false")
    end
    local terrainVisible=changedPanel=="MoveCosts" and changedActive
        or (changedPanel~="MoveCosts" and UI.getAttribute("MoveCosts","active")=="true")
    local detailHeight=math.max(38,resourceTrackerVisibleHeight)+(terrainVisible and 240 or 0)
    local totalHeight=expanded and detailHeight+35 or 35
    UI.setAttribute("ResourceTracker","height",tostring(totalHeight))
    UI.setAttribute("ResourceTrackerDetail","height",tostring(detailHeight))
    if resourceTrackerExperimentActiveLayoutChanged~=nil then resourceTrackerExperimentActiveLayoutChanged(totalHeight) end
end

-- Restore geometry before revealing details after a TTS rewind.
function resourceTrackerRestoreExpandedLayout()
    UI.setAttribute("MoveCosts","active","false")
    resourceTrackerSyncLayout(true)
    UI.setAttribute("ResourceTrackerDetail","active","true")
end

local RESOURCE_TRACKER_FIELDS={	["MovemAmountPlain"]={"move", "move", "{en}Move : {it}Movimento : {ru}Движение: {zh-tw}移動：{zh-cn}移动：{ko}이동 : {es}Mover : {fr}Se déplacer : {pt-br}Mover : {de}Bewegen : "},
					["SiegeAmountPlain"]={"siege", "physical", "{en}Siege : {it}Assedio : {ru}Осадная: {zh-tw}攻城：{zh-cn}攻城：{ko}공성 : {es}Asedio : {fr}Siège : {pt-br}Cerco : {de}Belagerung : "},
					["SiegeAmountPhysi"]={"siege", "physical", "{en}Physical : {it}Fisico : {ru}Физическая(ий): {zh-tw}物理：{zh-cn}物理：{ko}물리 : {es}Físico : {fr}Physique : {pt-br}Físico : {de}Physikalisch : "},
					["SiegeAmountFirex"]={"siege", "fire", "{en}Fire : {it}Fuoco : {ru}Огненная(ый): {zh-tw}火焰：{zh-cn}火焰：{ko}불 : {es}Fuego : {fr}Feu : {pt-br}Fogo : {de}Feuer : "},
					["SiegeAmountIcexx"]={"siege", "ice", "{en}Ice : {it}Ghiaccio : {ru}Ледяная(ой): {zh-tw}寒冰：{zh-cn}寒冰：{ko}얼음 : {es}Hielo : {fr}Glace : {pt-br}Gelo : {de}Eis : "},
					["SiegeAmountColdF"]={"siege", "iceFire", "{en}Cold Fire : {it}Fuoco Freddo : {ru}Холодный огонь: {zh-tw}冰火：{zh-cn}冰火：{ko}차가운 불 : {es}Fuego Frío :{fr}Feu Froid : {pt-br}Fogo Frio : {de}Kaltes Feuer : "},
					["SiegeAmountPsych"]={"siege", "psychic", "{en}Psychic : {it}Psichico : {ru}Психическая : {zh-tw}心靈：{zh-cn}心灵：{ko}정신 : {es}Psíquico : {fr}Psychique : {pt-br}Psíquico : {de}Psychisch : "},
					["RangeAmountPlain"]={"ranged", "physical", "{en}Range : {it}Distanza : {ru}Дальняя: {zh-tw}遠程：{zh-cn}远程：{ko}원거리 : {es}Rango : {fr}Gamme : {pt-br}Distância : {de}Reichweite : "},
					["RangeAmountPhysi"]={"ranged", "physical", "{en}Physical : {it}Fisico : {ru}Физическая(ий): {zh-tw}物理：{zh-cn}物理：{ko}물리 : {es}Físico : {fr}Physique : {pt-br}Físico : {de}Physikalisch : "},
					["RangeAmountFirex"]={"ranged", "fire", "{en}Fire : {it}Fuoco : {ru}Огненная(ый): {zh-tw}火焰：{zh-cn}火焰：{ko}불 : {es}Fuego : {fr}Feu : {pt-br}Fogo : {de}Feuer : "},
					["RangeAmountIcexx"]={"ranged", "ice", "{en}Ice : {it}Ghiaccio : {ru}Ледяная(ой): {zh-tw}寒冰：{zh-cn}寒冰：{ko}얼음 : {es}Hielo : {fr}Glace : {pt-br}Gelo : {de}Eis : "},
					["RangeAmountColdF"]={"ranged", "iceFire", "{en}Cold Fire : {it}Fuoco Freddo : {ru}Холодный огонь: {zh-tw}冰火：{zh-cn}冰火：{ko}차가운 불 : {es}Fuego Frío :{fr}Feu Froid : {pt-br}Fogo Frio : {de}Kaltes Feuer : "},
					["RangeAmountPsych"]={"ranged", "psychic", "{en}Psychic : {it}Psichico : {ru}Психическая : {zh-tw}心靈：{zh-cn}心灵：{ko}정신 : {es}Psíquico : {fr}Psychique : {pt-br}Psíquico : {de}Psychisch : "},
					["BlockAmountPlain"]={"block", "physical", "{en}Block : {it}Blocco : {ru}Блок: {zh-tw}格擋：{zh-cn}格档：{ko}방어 : {es}Bloqueo : {fr}Blocage : {pt-br}Bloqueio : {de}Blockieren : "},
					["BlockAmountPhysi"]={"block", "physical", "{en}Physical : {it}Fisico : {ru}Физическая(ий): {zh-tw}物理：{zh-cn}物理：{ko}물리 : {es}Físico : {fr}Physique : {pt-br}Físico : {de}Physikalisch : "},
					["BlockAmountFirex"]={"block", "fire", "{en}Fire : {it}Fuoco : {ru}Огненная(ый): {zh-tw}火焰：{zh-cn}火焰：{ko}불 : {es}Fuego : {fr}Feu : {pt-br}Fogo : {de}Feuer : "},
					["BlockAmountIcexx"]={"block", "ice", "{en}Ice : {it}Ghiaccio : {ru}Ледяная(ой): {zh-tw}寒冰：{zh-cn}寒冰：{ko}얼음 : {es}Hielo : {fr}Glace : {pt-br}Gelo : {de}Eis : "},
					["BlockAmountColdF"]={"block", "iceFire", "{en}Cold Fire : {it}Fuoco Freddo : {ru}Холодный огонь: {zh-tw}冰火：{zh-cn}冰火：{ko}차가운 불 : {es}Fuego Frío :{fr}Feu Froid : {pt-br}Fogo Frio : {de}Kaltes Feuer : "},
					["BlockAmountPsych"]={"block", "psychic", "{en}Psychic : {it}Psichico : {ru}Психическая : {zh-tw}心靈：{zh-cn}心灵：{ko}정신 : {es}Psíquico : {fr}Psychique : {pt-br}Psíquico : {de}Psychisch : "},
					["AttacAmountPlain"]={"attack", "physical", "{en}Attack : {it}Attacco : {ru}Атака: {zh-tw}攻擊：{zh-cn}攻击：{ko}공격 : {es}Ataque : {fr}Attaque : {pt-br}Ataque : {de}Angriff : "},
					["AttacAmountPhysi"]={"attack", "physical", "{en}Physical : {it}Fisico : {ru}Физическая(ий): {zh-tw}物理：{zh-cn}物理：{ko}물리 : {es}Físico : {fr}Physique : {pt-br}Físico : {de}Physikalisch : "},
					["AttacAmountFirex"]={"attack", "fire", "{en}Fire : {it}Fuoco : {ru}Огненная(ый): {zh-tw}火焰：{zh-cn}火焰：{ko}불 : {es}Fuego : {fr}Feu : {pt-br}Fogo : {de}Feuer : "},
					["AttacAmountIcexx"]={"attack", "ice", "{en}Ice : {it}Ghiaccio : {ru}Ледяная(ой): {zh-tw}寒冰：{zh-cn}寒冰：{ko}얼음 : {es}Hielo : {fr}Glace : {pt-br}Gelo : {de}Eis : "},
					["AttacAmountColdF"]={"attack", "iceFire", "{en}Cold Fire : {it}Fuoco Freddo : {ru}Холодный огонь: {zh-tw}冰火：{zh-cn}冰火：{ko}차가운 불 : {es}Fuego Frío :{fr}Feu Froid : {pt-br}Fogo Frio : {de}Kaltes Feuer : "},
					["AttacAmountPsych"]={"attack", "psychic", "{en}Psychic : {it}Psichico : {ru}Психическая : {zh-tw}心靈：{zh-cn}心灵：{ko}정신 : {es}Psíquico : {fr}Psychique : {pt-br}Psíquico : {de}Psychisch : "},
					["InfluAmountPlain"]={"influence", "generated", "{en}Influence : {it}Influenza : {ru}Влияние: {zh-tw}影響力：{zh-cn}影响力：{ko}영향력 : {es}Influencia : {fr}Influence : {pt-br}Influência : {de}Einfluss : "},
					["InfluAmountPhysi"]={"influence", "generated", "{en}Generated : {it}Generato : {ru}Сгенерировано: {zh-tw}產生的：{zh-cn}产生的：{ko}사용 : {es}Generación : {fr}Généré : {pt-br}Gerado : {de}Erzeugt : "},
					["InfluAmountReput"]={"influence", "reputation", "{en}Reputation : {it}Reputazione : {ru}Репутация: {zh-tw}聲譽：{zh-cn}声誉：{ko}평판 : {es}Reputación : {fr}Réputation : {pt-br}Reputação : {de}Reputation : "},
					["InfluAmountCityS"]={"influence", "cityShields", "{en}City Shields : {it}Scudi nella Città : {ru}Щиты на городе: {zh-tw}城市的盾徽：{zh-cn}城市的盾徽：{ko}도시 방패 토큰 : {es}Escudos de la Ciudad : {fr}Boucliers de Ville : {pt-br}Escudos das Cidades : {de}Stadtschilde : "},
					["HealiAmountPlain"]={"healing", "healing", "{en}Healing : {it}Guarigione : {ru}Лечение: {zh-tw}治療：{zh-cn}治疗：{ko}치유 : {es}Curación : {fr}Guérison : {pt-br}Cura : {de}Heilung : "}}
local MOVE_COST_FIELDS={	["Plain"]={"plains", "{en}Plains : {it}Pianure : {ru}Равнины: {zh-tw}平原：{zh-cn}平原：{ko}평지 :{es}Llanuras : {fr}Plaines : {pt-br}Planícies : {de}Ebenen : "},
				["Hills"]={"hills", "{en}Hills : {it}Colline : {ru}Холмы: {zh-tw}丘陵：{zh-cn}丘陵：{ko}언덕 : {es}Colinas : {fr}Collines : {pt-br}Colinas : {de}Hügel : "},
				["Fores"]={"forest", "{en}Forests : {it}Foreste : {ru}Леса: {zh-tw}森林：{zh-cn}森林：{ko}숲 : {es}Bosques : {fr}Forêts : {pt-br}Florestas : {de}Wälder : "},
				["Waste"]={"wasteland", "{en}Wastelands : {it}Terre Desolate : {ru}Пустоши: {zh-tw}荒原：{zh-cn}荒原：{ko}황무지 : {es}Páramos : {fr}Terrains Vagues : {pt-br}Terras Devastadas : {de}Ödland : "},
				["Deser"]={"desert", "{en}Deserts : {it}Deserti : {ru}Пустыни: {zh-tw}沙漠：{zh-cn}沙漠：{ko}사막 : {es}Desiertos : {fr}Déserts : {pt-br}Desertos : {de}Wüsten : "},
				["Swamp"]={"swamp", "{en}Swamps : {it}Paludi : {ru}Болота: {zh-tw}沼澤：{zh-cn}沼泽：{ko}늪 : {es}Pantanos : {fr}Marécages : {pt-br}Pântanos : {de}Sümpfe : "},
				["Lakes"]={"lake", "{en}Lakes : {it}Laghi : {ru}Озера: {zh-tw}湖泊：{zh-cn}湖泊：{ko}호수 : {es}Lagos : {fr}Lacs : {pt-br}Lagos : {de}Seen : "},
				["Mount"]={"mountain", "{en}Mountains : {it}Montagne : {ru}Горы: {zh-tw}山脈：{zh-cn}山脉：{ko}산 : {es}Montañas : {fr}Montagnes : {pt-br}Montanhas : {de}Berge : "}}

function resourceTracker(player, mouseButton, id)
    if resourceTrackerToggleObserver~=nil and resourceTrackerToggleObserver(player,mouseButton,id) then return end
    if not resourceCardsPlayerCanEdit(player~=nil and player.color or nil) then return end
    -- Full-row adjustment targets share the existing +/- paths and their guards.
    if id=="MovemAmountPlainAdjust" or id=="InfluAmountPlainAdjust" or id=="HealiAmountPlainAdjust" then
        if mouseButton~="-1" and mouseButton~="-2" then return end
        id=id:sub(1,16)..(mouseButton=="-2" and "Down" or "Up")
        mouseButton="-1"
    end
    local cycleRow=type(id)=="string" and id:match("^CombatEnemyAttackCycle(%d+)$") or nil
    if cycleRow~=nil and (mouseButton=="-1" or mouseButton=="-2") then
        resourceCardsCombatCycleAttack(tonumber(cycleRow),mouseButton=="-2")
        return
    end
	if mouseButton=="-1" then--and legalPlayerCheck(player.color, turnOrder[gStates.turnNumber].seatPos)==true then
        -- Help is independent of the combat display, so it never triggers a rescan.
        if id=="DisplayCombatCalculatorHelp" or id=="CloseCombatCalculatorHelp" then
            local visible=UI.getAttribute("CombatCalculatorHelp","active")=="true"
            UI.setAttribute("CombatCalculatorHelp","active",visible and "false" or "true")
            return
        end
		--expand Resource Tracker
		if id=="DisplayResourceTrackerDetails" then
            local opening=UI.getAttribute("ResourceTrackerDetail","active")~="true"
            UI.setAttribute("ResourceTrackerDetail","active",opening and "true" or "false")
            -- A fresh open never retains hidden submenus or their old heights.
            for _,spec in pairs(RESOURCE_TRACKER_EXPANDERS) do
                UI.setAttribute(spec[1],"active","false")
            end
            resourceTrackerSyncLayout(opening)
            resourceCardsSetSeatEnabled(opening)
            if not opening then
                UI.setAttribute("CombatCalculatorHelp","active","false")
                resourceCardsPanelChanged(false)
            else
                -- The OFF latch clears only when the expanded panel is actually ready.
                resourceCardsOnLoad()
            end
            return
		end
        -- Confirmation belongs to the currently authorised player. Cancel
        -- also works if the tracker was collapsed after the dialog opened.
        if id=="CombatDamageConfirmApply" or id=="CombatDamageConfirmCancel" then
            resourceCardsConfirmCombatWounds(player,id)
            return
        end
        -- Stale hidden XML controls cannot revive calculations while OFF.
        if not resourceCardsPanelOpen() then return end
        if id=="CombatApplyWounds" then
            resourceCardsRequestCombatWounds(player)
            return
        end
		if id:match("^CombatSourceSlot")~=nil then
			resourceCardsCombatAssignmentClick(id,mouseButton)
			return
		end
		if id:match("^CombatEnemyJoin%d+$")~=nil then
			resourceCardsCombatToggleGroup(tonumber(id:match("%d+")))
			return
		end
        if id:match("^CombatEnemyResultToggle%d+$")~=nil then
            resourceCardsCombatToggleResult(tonumber(id:match("%d+$")))
            return
        end
        if id=="CombatEnemyPagePrev" or id=="CombatEnemyPageNext" then
            resourceCardsCombatPage(id=="CombatEnemyPagePrev" and -1 or 1)
            return
        end

		--expander buttons
		local expander=RESOURCE_TRACKER_EXPANDERS[id]
		if expander~=nil then
            local expanded=UI.getAttribute(expander[1],"active")~="true"
            UI.setAttribute(expander[1],"active",expanded and "true" or "false")
            resourceTrackerSyncLayout(true,expander[1],expanded)
			return
		end
		--Resource values shown to the player include detected cards plus saved manual offsets.
        local resourceField=RESOURCE_TRACKER_FIELDS[id:sub(1,16)]
        if resourceField~=nil then
            local category,field=resourceField[1],resourceField[2]
            if category=="attack" or category=="ranged" or category=="siege" or category=="block" then return end
            local isDown=id:sub(17,20)=="Down"
            local isUp=id:sub(17,18)=="Up" or id:sub(17,19)=="Add"
            local current=resourceCardsEffectiveValue(category,field)
            if (isDown and (current>0 or id:sub(1,16)=="InfluAmountReput" or id:sub(1,16)=="InfluAmountPlain"))
                or (isUp and (category~="move" or resourceCardsEffectiveMove()<99)) then
                gStates.resourceTracker[category][field]=gStates.resourceTracker[category][field]+(isDown and -1 or 1)
                if category=="influence" and field=="generated" then
                    -- Reprice existing Ready/Heal payments and refresh combat
                    -- reservations when manual purchases or corrections change.
                    resourceCardsSourceChanged()
                end
                refreshResourceTrackerText()
            end
        end
		--move costs
		if id:sub(1,8)=="MoveCost" then
			local temp="1"
			if id:sub(14,17)=="Down" then temp="-1" end
			local convert=MOVE_COST_FIELDS
			if (temp=="1" and gStates.moveCost[convert[id:sub(9,13)][1]]<900) or (temp=="-1" and gStates.moveCost[convert[id:sub(9,13)][1]]>0) then
				gStates.moveCost[convert[id:sub(9,13)][1]]=gStates.moveCost[convert[id:sub(9,13)][1]]+tonumber(temp)
			end
			if gStates.moveCost[convert[id:sub(9,13)][1]]==998 then gStates.moveCost[convert[id:sub(9,13)][1]]=6 end
			if gStates.moveCost[convert[id:sub(9,13)][1]]>6 then gStates.moveCost[convert[id:sub(9,13)][1]]=999 end
			temp=tostring(resourceCardsEffectiveTerrainCost(convert[id:sub(9,13)][1]))
			if resourceCardsEffectiveTerrainCost(convert[id:sub(9,13)][1])>900 then temp="X" end
			UI.setAttribute(id:sub(1,13).."Text", "text", joinLang({convert[id:sub(9,13)][2], temp}))
		end
		local movementChanged=id:sub(1,16)=="MovemAmountPlain" or id=="MovemAmountUpdate" or id:sub(1,8)=="MoveCost"
		if movementChanged==true then updateMoveDisplay(id) end
	end
end

local resourceTrackerDisplayCache={}
local resourceTrackerTextInputs={}
function invalidateResourceTrackerDisplayCache()
    resourceTrackerDisplayCache={}
    resourceTrackerTextInputs={}
end
local function setResourceTrackerDisplayAttribute(id,attribute,value)
    local key=id.."\0"..attribute
    if resourceTrackerDisplayCache[key]==value then return end
    UI.setAttribute(id,attribute,value)
    resourceTrackerDisplayCache[key]=value
end

-- joinLang emits every language in one string. Reuse unchanged inputs before
-- performing that translation work, rather than only skipping the final write.
local function setResourceTrackerText(id,parts)
    local first,second=tostring(parts[1]),tostring(parts[2])
    local previous=resourceTrackerTextInputs[id]
    if previous~=nil and previous.first==first and previous.second==second then return end
    setResourceTrackerDisplayAttribute(id,"text",joinLang(parts))
    resourceTrackerTextInputs[id]={first=first,second=second}
end

-- Return both the ordinary Influence pool (usable by Learning and other
-- special effects) and the separate Interaction-only amount. Never add
-- Reputation/City Shields to the headline Influence pool.
local function trackerSpendableInfluence()
    refreshResourceTrackerReputation()
    local combat=resourceCardsEnemyPresent~=nil and resourceCardsEnemyPresent() or false
    local current=turnOrder~=nil and turnOrder[gStates.turnNumber] or nil
    local raw=resourceCardsCurrentTotals() or {}
    local generated=tonumber(raw.influence) or 0
    local base=generated+(gStates.resourceTracker.influence.generated or 0)
    local specialAction=resourceCardsInfluenceActionActive~=nil and resourceCardsInfluenceActionActive()
    local canModifyInfluence=not combat and not specialAction and base>0
    local reputation=canModifyInfluence and (gStates.resourceTracker.influence.reputation or 0) or 0
    local shields=canModifyInfluence and currentCityShieldInfluence(current) or 0
    gStates.resourceTracker.influence.cityShields=shields
    local interactionTotal=math.max(0,base+(reputation==-99 and 0 or reputation)+shields)
    if reputation==-99 or specialAction or combat then interactionTotal=0 end
    -- Recruitment-only reductions must not inflate the headline or the
    -- ordinary Interaction total. Compute against the signed pool before
    -- flooring, so negative Reputation cannot be erased by the discount.
    local recruitDiscount=not combat and not specialAction
        and math.max(0,tonumber(raw.recruitDiscount) or 0) or 0
    local recruitmentTotal=interactionTotal
    if recruitDiscount>0 and base+recruitDiscount>0 then
        local recruitRep=gStates.resourceTracker.influence.reputation or 0
        local recruitShields=canModifyInfluence and shields or currentCityShieldInfluence(current)
        recruitmentTotal=recruitRep==-99 and 0
            or math.max(0,base+recruitDiscount+recruitRep+recruitShields)
    end
    return interactionTotal,base,generated,reputation,shields,canModifyInfluence,
        recruitmentTotal,recruitDiscount
end

-- nil: the Resource Tracker is closed, so show only site eligibility.
function resourceTrackerAvailableInfluence()
    if not resourceCardsPanelOpen() or gStates.resourceTracker==nil then return nil end
    -- A player with an enemy in the Play Area is in combat, not an
    -- interaction; combat Influence must not advertise affordable recruits.
    if resourceCardsEnemyPresent~=nil and resourceCardsEnemyPresent() then return nil end
    local _,_,_,_,_,_,recruitmentTotal=trackerSpendableInfluence()
    return recruitmentTotal
end

function refreshResourceTrackerText()
    if not resourceCardsPanelOpen() or gStates.resourceTracker==nil or gStates.moveCost==nil then return end
    local interactionTotal,influenceBase,influenceGenerated,reputation,shields,canModifyInfluence,
        recruitmentTotal,recruitDiscount=trackerSpendableInfluence()
    local rawTotals=resourceCardsCurrentTotals() or {}
    local valueSnapshot=resourceCardsEffectiveValueSnapshot~=nil and resourceCardsEffectiveValueSnapshot() or nil
    local healingGenerated=tonumber(rawTotals.healing) or 0
    local healingTotal=math.max(0,resourceCardsEffectiveValue("healing","healing",valueSnapshot))
    local moveTotal=resourceCardsEffectiveMove()
    local moveGenerated=resourceCardsGeneratedMove~=nil and resourceCardsGeneratedMove() or 0
    local moveState=gStates.resourceTracker.move or {}
    local exploreSpent=tonumber(moveState.exploreSpent) or 0
    local travelSpent=tonumber(moveState.travelSpent) or 0
    local exploreCount=tonumber(moveState.exploreCount) or 0
    local combatMove,agilityAttack,agilityRanged=0,0,0
    if resourceCardsEffectiveCombatMove~=nil then
        combatMove,agilityAttack,agilityRanged=resourceCardsEffectiveCombatMove()
    end
    agilityAttack,agilityRanged=agilityAttack or 0,agilityRanged or 0

    -- Terrain Costs is the final row. Do not add bottom breathing room: the
    -- tracker ends immediately after the last visible control.
    local visibleHeight=29 -- Terrain header, including top/bottom padding.
    local function showRow(id,visible,height)
        setResourceTrackerDisplayAttribute(id.."Row","active",visible and "true" or "false")
        if visible then visibleHeight=visibleHeight+(height or 22)+1 end
    end
    showRow("MovemAmountPlain",moveTotal>0 or exploreCount>0,34)
    setResourceTrackerText("MovemAmountPlainText",{RESOURCE_TRACKER_FIELDS.MovemAmountPlain[3],moveTotal})
    showRow("MovemGenerated",moveGenerated~=moveTotal)
    setResourceTrackerText("MovemGeneratedText",{RESOURCE_TRACKER_FIELDS.InfluAmountPhysi[3],moveGenerated})
    showRow("MovemSpent",travelSpent>0)
    setResourceTrackerText("MovemSpentText",{"{en}Spent : {it}Speso : {ru}Потрачено: {zh-tw}已花費：{zh-cn}已花费：{ko}사용 : {es}Gastado : {fr}Dépensé : {pt-br}Gasto : {de}Ausgegeben : ",
            travelSpent>0 and ("-"..tostring(travelSpent)) or "0"})
    showRow("MovemExplore",exploreCount>0)
    setResourceTrackerText("MovemExploreText",{"{en}Explore : {it}Esplorazione : {ru}Исследование: {zh-tw}探索：{zh-cn}探索：{ko}탐험 : {es}Explorar : {fr}Exploration : {pt-br}Exploração : {de}Erkunden : ",
            exploreSpent>0 and ("-"..tostring(exploreSpent)) or "0"})
    setResourceTrackerText("CombatMoveText",{"{en}Combat Move : {it}Movimento in combattimento : {ru}Движение в бою: {zh-tw}戰鬥移動：{zh-cn}战斗移动：{ko}전투 이동 : {es}Movimiento en combate : {fr}Déplacement en combat : {pt-br}Movimento em combate : {de}Bewegung im Kampf : ",combatMove})
    showRow("CombatMove",combatMove>0 or agilityAttack+agilityRanged>0)
    showRow("CombatMoveAgilityAttack",agilityAttack>0)
    setResourceTrackerText("CombatMoveAgilityAttackText",{"{en}Agility Attack : {it}Attacco Agilità : {ru}Атака Ловкость: {zh-tw}敏捷攻擊：{zh-cn}敏捷攻击：{ko}민첩 공격 : {es}Ataque Agilidad : {fr}Attaque Agilité : {pt-br}Ataque Agilidade : {de}Agilität Angriff : ","-"..tostring(agilityAttack)})
    showRow("CombatMoveAgilityRanged",agilityRanged>0)
    setResourceTrackerText("CombatMoveAgilityRangedText",{"{en}Agility Ranged : {it}Agilità a distanza : {ru}Дальняя атака Ловкость: {zh-tw}敏捷遠程攻擊：{zh-cn}敏捷远程攻击：{ko}민첩 원거리 공격 : {es}Agilidad a distancia : {fr}Agilité à distance : {pt-br}Agilidade à distância : {de}Agilität Fernangriff : ","-"..tostring(agilityRanged)})

    local elements={{"Physi","physical"},{"Firex","fire"},{"Icexx","ice"},
        {"ColdF","iceFire"},{"Psych","psychic"}}
    for _,category in ipairs({{"Siege","siege"},{"Range","ranged"},
        {"Block","block"},{"Attac","attack"}}) do
        local prefix,family=category[1],category[2]
        local values,total,nonzero={},0,0
        local only=nil
        for _,element in ipairs(elements) do
            local fieldName=prefix.."Amount"..element[1]
            local value=math.max(0,resourceCardsEffectiveValue(family,element[2],valueSnapshot))
            values[fieldName]=value
            total=total+value
            if value>0 then nonzero=nonzero+1 only=fieldName end
        end
        showRow(prefix.."AmountPlain",total>0,34)
        local spec=RESOURCE_TRACKER_FIELDS[prefix.."AmountPlain"]
        setResourceTrackerText(prefix.."AmountPlainText",{spec[3],total})
        local elementName=""
        if nonzero==1 and only~=nil then
            local label=joinLang({RESOURCE_TRACKER_FIELDS[only][3]})
            elementName=label:gsub("%s*:%s*(%b{})","%1"):gsub("%s*:%s*$","")
        end
        setResourceTrackerDisplayAttribute(prefix.."SingleElement","text",elementName)
        for _,element in ipairs(elements) do
            local id=prefix.."Amount"..element[1]
            local value=values[id]
            showRow(id,nonzero>1 and value>0)
            setResourceTrackerText(id.."Text",{RESOURCE_TRACKER_FIELDS[id][3],value})
        end
    end

    -- The headline excludes Interaction-only modifiers even when no enemy
    -- is present. Generated is a breakdown only when manually adjusted.
    showRow("InfluAmountPlain",influenceBase>0,34)
    setResourceTrackerText("InfluAmountPlainText",{RESOURCE_TRACKER_FIELDS.InfluAmountPlain[3],influenceBase})
    showRow("InfluAmountPhysi",influenceGenerated~=influenceBase)
    setResourceTrackerText("InfluAmountPhysiText",{RESOURCE_TRACKER_FIELDS.InfluAmountPhysi[3],influenceGenerated})
    local diplomacyBlock,psychicPool,combatInfluence
    if resourceCardsCombatInfluenceDisplay~=nil then
        diplomacyBlock,psychicPool,combatInfluence=resourceCardsCombatInfluenceDisplay()
    end
    showRow("CombatInfluence",(combatInfluence or 0)>0)
    setResourceTrackerText("CombatInfluenceText",{"{en}Combat Influence : {it}Influenza in combattimento : {ru}Влияние в бою: {zh-tw}戰鬥影響力：{zh-cn}战斗影响力：{ko}전투 영향력 : {es}Influencia en combate : {fr}Influence en combat : {pt-br}Influência em combate : {de}Einfluss im Kampf : ",combatInfluence or 0})
    showRow("InfluDiplomacyBlock",diplomacyBlock~=nil)
    setResourceTrackerText("InfluDiplomacyBlockText",{"{en}Diplomacy Block : {it}Blocco Diplomazia : {ru}Блок дипломатии: {zh-tw}外交格檔：{zh-cn}外交格挡：{ko}외교 방어 : {es}Bloqueo Diplomacia : {fr}Bloc Diplomatie : {pt-br}Bloqueio Diplomacia : {de}Diplomatie-Block : ",diplomacyBlock or 0})
    showRow("InfluPsychicPool",psychicPool~=nil and (psychicPool>0 or diplomacyBlock~=nil))
    setResourceTrackerText("InfluPsychicPoolText",{"{en}Psychic Block pool : {it}Riserva blocco psichico : {ru}Запас психич. блока: {zh-tw}心靈格檔池：{zh-cn}心灵格挡池：{ko}정신 방어 자원 : {es}Reserva bloqueo psíquico : {fr}Réserve bloc psychique : {pt-br}Reserva bloqueio psíquico : {de}Psychischer Blockvorrat : ",psychicPool or 0})
    showRow("InfluAmountReput",canModifyInfluence and reputation~=0)
    local repText=reputation==-99 and "No Interaction"
        or (reputation>0 and "+" or "")..tostring(reputation)
    setResourceTrackerText("InfluAmountReputText",{RESOURCE_TRACKER_FIELDS.InfluAmountReput[3],repText})
    showRow("InfluAmountCityS",canModifyInfluence and shields~=0 and reputation~=-99)
    setResourceTrackerText("InfluAmountCitySText",{RESOURCE_TRACKER_FIELDS.InfluAmountCityS[3],shields>0 and ("+"..shields) or shields})
    -- Separate Interaction total makes the modifier scope unambiguous.
    showRow("InfluInteractionTotal",canModifyInfluence and (reputation~=0 or shields~=0))
    local interactionDisplay=reputation==-99 and "No Interaction" or tostring(interactionTotal)
    setResourceTrackerText("InfluInteractionTotalText",{"{en}Interaction total : {it}Totale interazione : {ru}Итого взаимодействие: {zh-tw}互動總計：{zh-cn}互动总计：{ko}상호작용 합계 : {es}Total interacción : {fr}Total interaction : {pt-br}Total interação : {de}Interaktion gesamt : ",
            interactionDisplay})
    showRow("InfluRecruitmentTotal",recruitDiscount>0 and recruitmentTotal~=interactionTotal)
    setResourceTrackerText("InfluRecruitmentTotalText",{"{en}Recruitment total : {it}Totale reclutamento : {ru}Итого найм: {zh-tw}招募總計：{zh-cn}招募总计：{ko}모집 합계 : {es}Total reclutamiento : {fr}Total recrutement : {pt-br}Total recrutamento : {de}Rekrutierung gesamt : ",
            recruitmentTotal})

    showRow("HealiAmountPlain",healingTotal>0,34)
    setResourceTrackerText("HealiAmountPlainText",{RESOURCE_TRACKER_FIELDS.HealiAmountPlain[3],healingTotal})
    -- At zero, the main row disappears but an unobtrusive + button remains
    -- so the player can restore a manually reduced resource.
    local missing={MovemAmountPlain=moveTotal<=0 and exploreCount==0,
        InfluAmountPlain=influenceBase<=0,HealiAmountPlain=healingTotal<=0}
    local anyMissing=false
    for prefix,hidden in pairs(missing) do
        setResourceTrackerDisplayAttribute(prefix.."Add","active",hidden and "true" or "false")
        anyMissing=anyMissing or hidden
    end
    showRow("ResourceTrackerAdd",anyMissing,28)
    showRow("HealiGenerated",healingGenerated~=healingTotal)
    setResourceTrackerText("HealiGeneratedText",{RESOURCE_TRACKER_FIELDS.InfluAmountPhysi[3],healingGenerated})
    for id,spec in pairs(MOVE_COST_FIELDS) do
        local value=resourceCardsEffectiveTerrainCost(spec[1])
        setResourceTrackerText("MoveCost"..id.."Text",{spec[2],value>900 and "X" or tostring(value)})
    end
    resourceTrackerVisibleHeight=visibleHeight
    resourceTrackerSyncLayout(true)
    if refreshUnitOfferHighlights~=nil then refreshUnitOfferHighlights(recruitmentTotal) end
end

function resetResourceTrackerState()
        invalidateResourceTrackerDisplayCache()
		gStates.resourceTracker={move=		{move=0,exploreSpent=0,travelSpent=0,exploreCount=0},
								siege=		{physical=0, fire=0, ice=0, iceFire=0, psychic=0},
								ranged=		{physical=0, fire=0, ice=0, iceFire=0, psychic=0},
								block=		{physical=0, fire=0, ice=0, iceFire=0, psychic=0},
								attack=		{physical=0, fire=0, ice=0, iceFire=0, psychic=0},
								influence=	{generated=0, reputation=0, cityShields=0},
								healing=	{healing=0}}
		gStates.resourceCardMoveRoles={}
		gStates.resourceCardInfluenceRoles={}
		gStates.moveCost={["plains"]=2, ["hills"]=3, ["forest"]=5, ["wasteland"]=4, ["desert"]=3, ["swamp"]=5, ["lake"]=999, ["mountain"]=999, ["city"]=2, ["explore"]=2}
		if gStates.dayRound==true then gStates.moveCost={["plains"]=2, ["hills"]=3, ["forest"]=3, ["wasteland"]=4, ["desert"]=5, ["swamp"]=5, ["lake"]=999, ["mountain"]=999, ["city"]=2, ["explore"]=2} end
end

-- Record each accepted Explore plus the route already walked to the avatar.
-- The signed manual offset preserves overspending until more Move is played.
-- Once Explore commits, Movement.lua shifts the origin to the avatar, so later
-- explorations cannot charge that same journey again.
function resourceCardsSpendExplore(cost,travelCost)
    local move=gStates.resourceTracker~=nil and gStates.resourceTracker.move or nil
    if move==nil then return end
    cost=math.max(0,tonumber(cost) or 0)
    travelCost=math.max(0,tonumber(travelCost) or 0)
    move.move=(tonumber(move.move) or 0)-cost-travelCost
    move.exploreSpent=(tonumber(move.exploreSpent) or 0)+cost
    move.travelSpent=(tonumber(move.travelSpent) or 0)+travelCost
    move.exploreCount=(tonumber(move.exploreCount) or 0)+1
    if resourceCardsPanelOpen() then refreshResourceTrackerText() end
end

function refreshResourceTrackerReputation()
    if not resourceCardsPanelOpen() then return end
    local current=turnOrder~=nil and turnOrder[gStates.turnNumber] or nil
    local reputation=current~=nil and reputationTable[current.reputation] or nil
    if reputation==nil then return end
    -- Once flipped in the Play Area, Arcane Disguise cancels both negative
    -- Influence and the 'No Interaction' restriction, until this turn ends.
    if krangArcaneDisguiseReputationActive~=nil
        and krangArcaneDisguiseReputationActive(gStates.turnNumber) then
        gStates.resourceTracker.influence.reputation=0
    elseif reputation.repDisplay=="No Interaction" then
        gStates.resourceTracker.influence.reputation=-99
    else
        gStates.resourceTracker.influence.reputation=tonumber(reputation.repDisplay) or 0
    end
end

function refreshResourceTracker()
    if not resourceCardsPanelOpen() then return end
    updateMoveDisplay()
    refreshResourceTrackerReputation()
    refreshResourceTrackerText()
    -- Recalculate for the newly active Mage Knight only when automation is enabled.
    resourceCardsPanelChanged(true)
end
-- Momentary button artwork is independent of gameplay state. Only a completed
-- click may start recovery; a held or dragged-off press never starts a timer.
-- Each press owns a distinct record, so stale recovery cannot raise a new press.
buttonImageResetGeneration={}
do
    local raisedImages={
        ["Sliced Button/Button Object Active"]="Sliced Button/Button Object Deactive",
        ["Sliced Button/Button New Active"]="Sliced Button/Button New Deactive",
        ["Overkill Up"]="Overkill Up Deactive",
        ["Overkill Down"]="Overkill Down Deactive"
    }

    -- These IDs use the image as persistent state, not as a momentary press.
    -- Explicit opt-outs in XML remain the first line of protection; this also
    -- protects older saves that still name the generic animation callback.
    local function stateOwned(id)
        return id:match("^CombatSourceSlot") or id:match("^CombatEnemyRow")
            or id:match("^CombatEnemyJoin") or id:match("^CombatEnemyResultToggle")
            or id:match("AssaultJoin$")
            or (id:match("Selection$") and id~="Setup1Selection" and id~="Setup2Selection")
            or id=="RandomizedDragonHeadsButton" or id=="ApocalypseDragonCityRandomHeadsButton"
            or id=="ApocalypseDragonCityRandomButton" or id=="ApocalypseDragonCityLastButton"
            or id=="HorsemenHorsesButton"
    end

    local function buttonOwner(id)
        local seat=tonumber(id:match("^PlayAreaScale(%d+)"))
        local guid=(seat~=nil and playerBoard~=nil and playerBoard[seat])
            or id:match("^ResourceCardChoice_([0-9a-f]+)_")
            or id:match("^AttackAssignmentSource_([0-9a-f]+)_")
            or (id=="ResourceCardChoice_CureDraw" and "47e71c")
            or (id=="AgainstDragonAttackComplete" and apocalypseDragon~=nil and apocalypseDragon.roundOrder)
            or id:match("^([0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f])")
        local obj=guid~=nil and getObjectFromGUID(guid) or nil
        if obj~=nil and obj.UI~=nil then
            local image=obj.UI.getAttribute(id.."Image","image")
            if image~=nil and image~="" then return obj.UI,guid,image end
        end
        -- Some global controls (e.g. Motivation) also start with a GUID.
        if UI~=nil then return UI,nil,UI.getAttribute(id.."Image","image") end
    end

    local function enabled(ui,id)
        local value=ui.getAttribute(id,"interactable")
        return value~=false and value~="false"
    end

    local function restore(id,record)
        if buttonImageResetGeneration[id]~=record then return end
        buttonImageResetGeneration[id]=nil
        local ui=UI
        if record.guid~=nil then
            local obj=getObjectFromGUID(record.guid)
            if obj==nil or obj.UI==nil then return end
            ui=obj.UI
        end
        if ui~=nil and ui.getAttribute(id.."Image","image")==record.pressed
            and enabled(ui,id) then
            ui.setAttribute(id.."Image","image",record.raised)
        end
    end

    function ButtonClickDown(player,mouseButton,id)
        if (mouseButton~="-1" and mouseButton~="-2") or type(id)~="string" or stateOwned(id) then return end
        local ui,guid,image=buttonOwner(id)
        if ui==nil or not enabled(ui,id) then return end
        local previous=buttonImageResetGeneration[id]
        local raised=image
        -- A new press can supersede a stuck prior press, but never interpret
        -- an unowned recessed/disabled/state image as a momentary button.
        if previous~=nil and previous.guid==guid and image==previous.pressed then raised=previous.raised end
        local pressed=raisedImages[raised]
        if pressed==nil then return end
        local record={guid=guid,raised=raised,pressed=pressed,mouse=mouseButton}
        buttonImageResetGeneration[id]=record
        if image~=pressed then ui.setAttribute(id.."Image","image",pressed) end
    end

    function ButtonClickUp(player,mouseButton,id)
        if type(id)~="string" then return end
        local record=buttonImageResetGeneration[id]
        if record~=nil and record.mouse==mouseButton then restore(id,record) end
    end

    -- Compatibility for permanent artifact and scale arrow controls.
    function ButtonClickDownOverkill(player,mouseButton,id)
        if mouseButton=="-1" then ButtonClickDown(player,mouseButton,id) end
    end
    function ButtonClickUpOverkill(player,mouseButton,id)
        if mouseButton=="-1" then ButtonClickUp(player,mouseButton,id) end
    end

    -- Called at the public UI action boundary, never from a mouse-down event.
    -- If mouse-up already succeeded, there is no outstanding press to repair.
    function buttonAnimationCompleted(callback,mouseButton,id)
        if type(id)~="string" or stateOwned(id)
            or callback=="buttonClicked" or callback=="ButtonClickDown" or callback=="ButtonClickUp"
            or callback=="ButtonClickDownOverkill" or callback=="ButtonClickUpOverkill" then return end
        local record=buttonImageResetGeneration[id]
        if record==nil or record.mouse~=mouseButton or record.completed then return end
        record.completed=true
        safeWaitTime("UI",function() restore(id,record) end,0.35)
    end

    -- Saved XML can still reference the old same-handler toggle. No timer
    -- starts here either; newly built controls use distinct down/up handlers.
    function buttonClicked(player,mouseButton,id)
        local record=type(id)=="string" and buttonImageResetGeneration[id] or nil
        if record~=nil and record.mouse==mouseButton then ButtonClickUp(player,mouseButton,id)
        else ButtonClickDown(player,mouseButton,id) end
    end
end

function uiValueAdjustBase(player, mouseButton, id)
	if mouseButton=="-1" and legalPlayerCheck(player.color, turnOrder[gStates.turnNumber].seatPos)==true then
		if id=="GrowHand" and turnOrder[gStates.turnNumber].hand+turnOrder[gStates.turnNumber].handBonus+gStates.tactic4HandBonus<20 then turnOrder[gStates.turnNumber].handBonus=turnOrder[gStates.turnNumber].handBonus+1 end
		if id=="ShrinkHand" and turnOrder[gStates.turnNumber].hand+turnOrder[gStates.turnNumber].handBonus+gStates.tactic4HandBonus>turnOrder[gStates.turnNumber].baseHand then turnOrder[gStates.turnNumber].handBonus=turnOrder[gStates.turnNumber].handBonus-1 end
		if id=="GrowFame" then turnOrder[gStates.turnNumber].fameGain=turnOrder[gStates.turnNumber].fameGain+1 end
		if id=="ShrinkFame" and turnOrder[gStates.turnNumber].fameGain>0 then turnOrder[gStates.turnNumber].fameGain=turnOrder[gStates.turnNumber].fameGain-1 end
		if id=="GrowRep" and turnOrder[gStates.turnNumber].repGain< (7-turnOrder[gStates.turnNumber].reputation) then turnOrder[gStates.turnNumber].repGain=turnOrder[gStates.turnNumber].repGain+1 end
		if id=="ShrinkRep" and turnOrder[gStates.turnNumber].repGain>(-7-turnOrder[gStates.turnNumber].reputation) then turnOrder[gStates.turnNumber].repGain=turnOrder[gStates.turnNumber].repGain-1 end
		mainUIUpdate("Value Adjusted")
	end
end

function closeSplash() UI.hide("welcome") end

local function buildMageKnightFastLookups()
	mageKnightsByName={}
	mageKnightAvatarGUIDs={}
	for _, details in pairs(mageKnights) do
		mageKnightsByName[details.mage]=details
		if details.mage~="Volkare" and details.mage~="Random" and details.mage~="nobody" then
			if details.model~=nil and details.model~="" then mageKnightAvatarGUIDs[details.model]=true end
			if details.token~=nil and details.token~="" then mageKnightAvatarGUIDs[details.token]=true end
			if details.standee~=nil and details.standee~="" then mageKnightAvatarGUIDs[details.standee]=true end
		end
	end
end
buildMageKnightFastLookups()

local function mageKnightAvatarObjectByName(mage, preferStandee)
	local details=mageKnightsByName[mage]
	if details==nil then return nil end
	local first=preferStandee==true and details.standee or details.model
	local second=details.token
	local third=preferStandee==true and details.model or details.standee
	local avatar=first~=nil and first~="" and getObjectFromGUID(first) or nil
	if avatar~=nil then return avatar end
	avatar=second~=nil and second~="" and getObjectFromGUID(second) or nil
	if avatar~=nil then return avatar end
	return third~=nil and third~="" and getObjectFromGUID(third) or nil
end
function mageKnightAvatarPositionByName(mage)
	local avatar=mageKnightAvatarObjectByName(mage,true)
	return avatar~=nil and avatar.getPosition() or nil
end
function mageKnightAvatarObject(playerIndex, preferStandee)
	return turnOrder[playerIndex]~=nil and mageKnightAvatarObjectByName(turnOrder[playerIndex].mage,preferStandee) or nil
end
function mageKnightAvatarPosition(playerIndex)
	return turnOrder[playerIndex]~=nil and mageKnightAvatarPositionByName(turnOrder[playerIndex].mage) or nil
end


function applyAltViewAngle(obj)
	if obj==nil or obj.isDestroyed() then return end
	for _, cityGUID in pairs(cityModel) do
		if obj.guid==cityGUID then
			obj.alt_view_angle={CITY_ALT_VIEW_ANGLE[1], CITY_ALT_VIEW_ANGLE[2], CITY_ALT_VIEW_ANGLE[3]}
			return
		end
	end
	for _, details in pairs(mageKnights) do
		if details.mage~="Volkare" and details.mage~="Random" and details.mage~="nobody" and
			(obj.guid==details.model or obj.guid==details.token or obj.guid==details.standee) then
			obj.alt_view_angle={AVATAR_ALT_VIEW_ANGLE[1], AVATAR_ALT_VIEW_ANGLE[2], AVATAR_ALT_VIEW_ANGLE[3]}
			return
		end
	end
	--These bag meshes change their effective ALT axis at different stack-height thresholds. Y scale equals effective token count.
	if obj.guid==monsterPiles.rewardElem or obj.guid==monsterPiles.rewardDark or obj.guid==monsterPiles.rewardCouncil or obj.guid==monsterPiles.rewardApoc then
		local angle=REWARD_BAG_ALT_VIEW_ANGLE
		if obj.getScale()[2]<=11 then angle=REWARD_BAG_LOW_COUNT_ALT_VIEW_ANGLE end
		obj.alt_view_angle={angle[1], angle[2], angle[3]}
		return
	end
	if obj.guid==monsterPiles.yellow then
		local angle=RUIN_BAG_ALT_VIEW_ANGLE
		if obj.getScale()[2]<=10 then angle=RUIN_BAG_LOW_COUNT_ALT_VIEW_ANGLE end
		obj.alt_view_angle={angle[1], angle[2], angle[3]}
		return
	end
	if obj.guid==monsterPiles.possessed then
		obj.alt_view_angle={POSSESSED_BAG_ALT_VIEW_ANGLE[1], POSSESSED_BAG_ALT_VIEW_ANGLE[2], POSSESSED_BAG_ALT_VIEW_ANGLE[3]}
		return
	end
	if obj.guid==monsterPiles.zigguratTrap or obj.guid==monsterPiles.pyramidTrap then
		obj.alt_view_angle={ZIGGURAT_PYRAMID_BAG_ALT_VIEW_ANGLE[1], ZIGGURAT_PYRAMID_BAG_ALT_VIEW_ANGLE[2], ZIGGURAT_PYRAMID_BAG_ALT_VIEW_ANGLE[3]}
		return
	end
	for pileName, bagGUID in pairs(monsterPiles) do
		if pileName~="rewardElem" and pileName~="rewardDark" and pileName~="rewardCouncil" and pileName~="rewardApoc" and obj.guid==bagGUID then
			local angle=MONSTER_BAG_ALT_VIEW_ANGLE
			if obj.getScale()[2]<=11 then angle=MONSTER_BAG_LOW_COUNT_ALT_VIEW_ANGLE end
			obj.alt_view_angle={angle[1], angle[2], angle[3]}
			return
		end
	end
	--Discard stacks switch ALT axis as they grow. Ruin discard reaches the mesh boundary earlier than the other flipped discard bags.
	if obj.guid==GUID.bag.discard.ruin or obj.guid==GUID.bag.discard.possessed or
		obj.guid==GUID.bag.discard.darkReward or obj.guid==GUID.bag.discard.elementalistReward or
		obj.guid==GUID.bag.discard.apocReward or obj.guid==GUID.bag.discard.councilReward then
		local angle=FLIPPED_DISCARD_BAG_ALT_VIEW_ANGLE
		local highCountThreshold=obj.guid==GUID.bag.discard.ruin and 11 or 13
		if obj.getScale()[2]>=highCountThreshold then
			if obj.guid==GUID.bag.discard.ruin then angle=RUIN_DISCARD_BAG_HIGH_COUNT_ALT_VIEW_ANGLE
			elseif obj.guid==GUID.bag.discard.darkReward or obj.guid==GUID.bag.discard.elementalistReward or obj.guid==GUID.bag.discard.apocReward or obj.guid==GUID.bag.discard.councilReward then angle=REWARD_DISCARD_BAG_HIGH_COUNT_ALT_VIEW_ANGLE
			else angle=FLIPPED_DISCARD_BAG_HIGH_COUNT_ALT_VIEW_ANGLE end
		end
		obj.alt_view_angle={angle[1], angle[2], angle[3]}
		return
	end
	for _, bagGUID in pairs(GUID.bag.discard) do
		if obj.guid==bagGUID then
			local angle=DISCARD_BAG_ALT_VIEW_ANGLE
			if obj.getScale()[2]>=13 then angle=DISCARD_BAG_HIGH_COUNT_ALT_VIEW_ANGLE end
			obj.alt_view_angle={angle[1], angle[2], angle[3]}
			return
		end
	end
end

function refreshAltViewAngles()
	for _, cityGUID in pairs(cityModel) do applyAltViewAngle(getObjectFromGUID(cityGUID)) end
	for _, details in pairs(mageKnights) do
		if details.mage~="Volkare" and details.mage~="Random" and details.mage~="nobody" then
			if details.model~=nil and details.model~="" then applyAltViewAngle(getObjectFromGUID(details.model)) end
			if details.token~=nil and details.token~="" then applyAltViewAngle(getObjectFromGUID(details.token)) end
			if details.standee~=nil and details.standee~="" then applyAltViewAngle(getObjectFromGUID(details.standee)) end
		end
	end
	for _, bagGUID in pairs(monsterPiles) do applyAltViewAngle(getObjectFromGUID(bagGUID)) end
	for _, bagGUID in pairs(GUID.bag.discard) do applyAltViewAngle(getObjectFromGUID(bagGUID)) end
end

-- End-turn/end-round entry points are also callback boundaries. Most cleanup is synchronous, so wrapping
-- these catches errors from nested cleanup such as monster/Quest disposal that TTS UI callbacks would
-- otherwise report only locally. Keep the public names unchanged for XML and internal callers.

local function installExistingObjectUI(guid, xml)
	local obj=getObjectFromGUID(guid)
	if obj==nil then return false end
	obj.UI.setXml(xml)
	return true
end

local MONSTER_REPLENISH_TEXT="{en}Restock Empty Piles{it}Rifornisci Pile Vuote{ru}Восполнить пустые стопки{zh-tw}補齊抽空的標記{zh-cn}补齐抽空的标记{ko}빈 토큰더미채우기{es}Reabastecer Vacío Pilas{fr}Réapprovisionner Vider Les piles{pt-br}Reestocar Pilhas Vazias{de}Leere Stapel auffüllen"

--Monster Replenish no longer carries its own Lua/XML. Rebuild its physical Restock button from
--Global, and keep the old status ids as hidden targets for existing swap/status helpers.
function monsterReplenishObjectOnLoad()
	local xml=[=[
<Button id="d7a165replenishMonsterPiles" interactable="true"
    onClick="global/refillMonsterTokenPiles" onMouseDown="global/ButtonClickDown" onMouseUp="global/ButtonClickUp"
    tooltipPosition="Left" tooltipOffset="12"
    tooltipBackgroundColor="#24211DF2" tooltipBorderColor="#9E8665"
    tooltipTextColor="#F5E6CA" tooltipFontSize="15"
    width="900" height="200" color="#7F7F7F" textColor="#FFFFFF"
    position="200 270 -100" rotation="0 0 0" scale="0.48 0.48"
    shadow="rgb(0, 0, 0)" shadowDistance="0 -0">
    <Image id="d7a165replenishMonsterPilesImage" image="Sliced Button/Button Object Active" type="Sliced"/>
    <HorizontalLayout padding="30 30 30 30">
        <Text id="d7a165replenishMonsterPilesText" fontSize="90" font="Fonts/MKCardText" fontStyle="Normal"
            textColor="rgb(0, 0, 0)" offsetXY="0 1" alignment="MiddleCenter"
            resizeTextForBestFit="true" resizeTextMaxSize="90">]=]..MONSTER_REPLENISH_TEXT..[=[</Text>
    </HorizontalLayout>
</Button>
<Text id="d7a165swapMonsterImageText" active="false"></Text>
<Text id="d7a165swapTableText" active="false"></Text>
]=]
	return installExistingObjectUI(GUID.ui.monsterReplenish,xml)
end

function monsterReplenishTranslationRefresh()
	local obj=getObjectFromGUID(GUID.ui.monsterReplenish)
	if obj==nil then return false end
	obj.UI.setAttribute("d7a165replenishMonsterPilesText","text",MONSTER_REPLENISH_TEXT)
	return true
end

local ARTIFACT_GUID = "ac75c4"
local ARTIFACT_UI = [=[
<Button id="ac75c4ArtifactDown" active="false" onMouseDown="global/ButtonClickDownOverkill" onMouseUp="global/ButtonClickUpOverkill" onClick="global/artifactAdjust"
    height="150" width="150" color="rgba(0,0,0,0.0)" position="-120 190 5" rotation="0 180 180" scale="0.32 0.32">
    <Image id="ac75c4ArtifactDownImage" image="Overkill Down"></Image>
</Button>
<Button id="ac75c4ArtifactOffer" active="false" onMouseDown="global/ButtonClickDown" onMouseUp="global/ButtonClickUp" onClick="global/offerArtifacts"
    height="150" width="540" color="rgba(0,0,0,0.0)" position="0 190 5" rotation="0 180 180" scale="0.32 0.32">
    <Image id="ac75c4ArtifactOfferImage" image="Sliced Button/Button Object Active" type="Sliced"></Image>
    <Text id="ac75c4ArtifactOfferText" font="Fonts/MKCardText" fontSize="90" color="black" fontStyle="Normal" alignment="MiddleCenter">{en}Reward 1{it}Ricompensa 1{ru}Награда 1{zh-tw}獎勵1{zh-cn}奖励1{ko}보상 1{es}Recompensa 1{fr}Récompense 1{pt-br}Recompensa 1{de}Belohnung 1</Text>
</Button>
<Button id="ac75c4ArtifactUp" active="false" onMouseDown="global/ButtonClickDownOverkill" onMouseUp="global/ButtonClickUpOverkill" onClick="global/artifactAdjust"
    height="150" width="150" color="rgba(0,0,0,0.0)" position="120 190 5" rotation="0 180 180" scale="0.32 0.32">
    <Image id="ac75c4ArtifactUpImage" image="Overkill Up"></Image>
</Button>
]=]

local function installArtifactUI()
    --Keep the localization tags in the XML source; Callbacks performs the proven load-time
    --setAttribute refresh after TTS has built the object UI.
    return installExistingObjectUI(ARTIFACT_GUID,ARTIFACT_UI)
end

function artifactOnLoad()
    return installArtifactUI()
end

-- Day/night tint control
function nightTint(player, mouseButton, id)
	if mouseButton~="-1" then return end
	-- The button text is localized; the saved tint setting is the source of truth.
	gStates.nightTint=gStates.nightTint~=true
	local tintControl=getObjectFromGUID(GUID.ui.nightTint)
	if tintControl~=nil then
		local label=gStates.nightTint
			and "{en}No Tint{it}Nessuna Tinta{ru}Без оттенка{zh-tw}無色調{zh-cn}无色调{ko}색조 없음{es}Sin Tinte{fr}Sans Teinte{pt-br}Sem Tonalidade{de}Keine Tönung"
			or "{en}Add Tint{it}Aggiungi Tinta{ru}Добавить оттенок{zh-tw}加入色調{zh-cn}加入色调{ko}색조 추가{es}Añadir Tinte{fr}Ajouter une Teinte{pt-br}Adicionar Tonalidade{de}Tönung hinzufügen"
		tintControl.UI.setAttribute("43fa2eNightTintText", "text", label)
	end
	local tileColor=gStates.nightTint and {r=0.6, g=0.6, b=0.6} or {r=1.0, g=1.0, b=1.0}
	for guid, _ in pairs(terrainTiles) do
		local obj=getObjectFromGUID(guid)
		if obj~=nil then obj.setColorTint(tileColor) end
	end
	-- Preserve red invalid-placement highlights on predefined maps.
	refreshPredefinedTerrainTint()
end

-- Shared object claim button builder
function createClaimButton(objGUID, source, controlID)
	-- Claim controls on Cards belong to the visible front, not the discard
	-- back. Skill tokens and other objects keep their existing visibility.
	local obj=getObjectFromGUID(objGUID)
	local faceVisible=obj==nil or obj.type~="Card" or obj.is_face_down~=true
	local onClick="global/processCardClaim"
	local width=500
	local height=150
	local scale=0.32
	local position="0 190 -10"
	local rotation="0 0 180"
	local text="{en}^ CLAIM{it}^ PRENDI{ru}^ ЗАБРАТЬ{zh-tw}^ 選取{zh-cn}^ 选取{ko}^ 선택{es}^ RECLAMO{fr}^ Demande{pt-br}^ CLAMAR{de}^ ANSPRUCH"
	local fontSize="90"
    local outside=false
	-- Meditation uses the upper slots; Trance uses the lower slots.
	if source=="meditationTop" or source=="meditationBot" or source=="tranceTop" or source=="tranceBot" then
		outside=true
		onClick=(source=="meditationTop" or source=="tranceTop") and "global/meditationTranceTop" or "global/meditationTranceBot"
		text=(source=="meditationTop" or source=="tranceTop") and "Top" or "Bot"
		if source=="meditationTop" then position=sideActionButtonPosition(1) end
		if source=="meditationBot" then position=sideActionButtonPosition(2) end
		if source=="tranceTop" then position=sideActionButtonPosition(4) end
		if source=="tranceBot" then position=sideActionButtonPosition(5) end
	end
	-- A small confirmed draw helper for Cure, distinct from generic Draw Hand.
    if source=="cureDraw" then
        controlID=controlID or "ResourceCardChoice_CureDraw"
        outside=true
        position=sideActionButtonPosition(1)
        onClick="global/cureDrawOne"
        text="Draw 1"
    end
    --Steady Tempo reuses the same small object-button style. These sit beside the
	--upper, middle and lower sections of the card: Discard, Bottom, Top.
	if source=="steadyTempoDiscard" or source=="steadyTempoBot" or source=="steadyTempoTop" then
		outside=true
		onClick="global/steadyTempoChoice"
		if source=="steadyTempoDiscard" then text="{en}Dis{it}Scarti{ru}Сбр{zh-tw}棄{zh-cn}弃{ko}버림{es}Des{fr}Déf{pt-br}Des{de}Abl" position=sideActionButtonPosition(1) end
		if source=="steadyTempoBot" then text="{en}Bot{it}Fondo{ru}Низ{zh-tw}底{zh-cn}底{ko}아래{es}Inf{fr}Bas{pt-br}Inf{de}Unt" position=sideActionButtonPosition(3) end
		if source=="steadyTempoTop" then text="{en}Top{it}Cima{ru}Верх{zh-tw}頂{zh-cn}顶{ko}위{es}Sup{fr}Haut{pt-br}Sup{de}Oben" position=sideActionButtonPosition(5) end
	end
	for a=1, 32, 1 do
		if source==tostring(a) or source=="higherLevelSkill" then
			if source==tostring(a) then	onClick="global/skillMove" else onClick="global/higherLevelSkill" end
			width=175
			position="-270 0 -1"
			text="<"
			scale=scale*2.307692307692308
			break
		end
	end
	if source:sub(1,6)=="tactic" or source:sub(1,12)=="removeTactic" then
		position="0 130 -1"
		scale=scale*0.6521739130434783
		if source:sub(1,12)=="removeTactic" then
			text="{en}^ REMOVE{it}^ RIMUOVI{ru}^ УДАЛИТЬ{zh-tw}^ 移除{zh-cn}^ 移除{ko}^ 제거{es}^ QUITAR{fr}^ Supprimer{pt-br}^ REMOVER{de}^ ENTFERNEN"
			onClick="global/removeTactic"
		end
		if source=="tactic7" or source=="removeTactic5" then
			width=1200
			scale=scale*2.416666666666667
			rotation="180 180 180"
			if source=="tactic7" then
				position="0 211 -29"
				onClick=("global/"..automatedPlayerTurnFunction())
				text="{en}Pick Random for Dummy{it}Casuale per Fittizio{ru}Случайный для виртуального игрока{zh-tw}為虛擬玩家隨機選擇戰術卡{zh-cn}为虚拟玩家随机选择战术卡{ko}가상 플레이어 무작위 선택{es}Elija al Azar para el Maniquí{fr}Elija al Azar Para el Maniquí{pt-br}Escolha Aleatória para o Dummy{de}Zufallsauswahl für Dummy"
				if proxyPlayerIsActive()==true then text="{en}Pick Random for Proxy{it}Casuale per Proxy{ru}Случайная тактика для прокси{zh-tw}為代理玩家隨機選擇戰術卡{zh-cn}为代理玩家随机选择战术卡{ko}프록시 무작위 선택{es}Elegir al Azar para Proxy{fr}Tirer au Sort pour le Proxy{pt-br}Escolha Aleatória para o Proxy{de}Zufallsauswahl für Proxy" end
				if gStates.gameScenario=="Volkare's Return" or gStates.gameScenario=="Volkare's Return Blitz" or gStates.gameScenario=="Volkare's Quest" then
					text="{en}Pick Random for Volkare{it}Casuale per Volkare{ru}Случайный для Волкара{zh-tw}為沃卡里隨機選擇戰術卡{zh-cn}为沃卡里随机选择战术卡{ko}볼케어 무작위 선택{es}Elige al Azar para Volkare{fr}Tirez au Sort pour Volkare{pt-br}Escolha Aleatório para Volkare{de}Zufallsauswahl für Volkare"
				end
			else
				position="-400 211 -29"
				onClick="global/removeTactic"
				text="{en}^ Remove Both ^{it}^ Rimuovi Entrambe ^{ru}^ Удалить обе ^{zh-tw}^ 雙雙移除 ^{zh-cn}^ 双双移除 ^{ko}^ 둘 다 제거 ^{es}^ Quitar Ambos ^{fr}^ Supprimer les Deux ^{pt-br}^ Remover Ambos ^{de}^ Beide Entfernen ^"
			end
		end
	end
    if outside then
        local button=createOutsideCardButton(controlID or objGUID..source,onClick,text,position,rotation)
        button.attributes.active=faceVisible and "true" or "false"
        return button
    end
    return {tag="Button", attributes={id=objGUID..source, active=faceVisible and "true" or "false", onClick=onClick, onMouseDown="global/ButtonClickDown", onMouseUp="global/ButtonClickUp", height=height, width=width, position=position, rotation=rotation, scale=tostring(scale).." "..tostring(scale)},
		children={{tag="Image", attributes={id=objGUID..source.."Image", image="Sliced Button/Button Object Active", type="Sliced"}},
				  {tag="HorizontalLayout", attributes={padding="25 25 25 25"},
				  children={{tag="Text", attributes={id=objGUID..source.."Text", font="Fonts/MKCardText", fontSize=fontSize, fontStyle="Normal", alignment="MiddleCenter", resizeTextForBestFit="true", resizeTextMaxSize=fontSize, text=text}}}}}}
end

-- Player colour and board presentation controls
local COLOR_BAR_TO_SEAT={[colorBand[1]]=1, [colorBand[2]]=2, [colorBand[3]]=3, [colorBand[4]]=4}
local COLOR_BAR_TO_BOARD={[colorBand[1]]=playerBoard[1], [colorBand[2]]=playerBoard[2], [colorBand[3]]=playerBoard[3], [colorBand[4]]=playerBoard[4]}
local PLAYER_BOARD_IMAGES={	"https://steamusercontent-a.akamaihd.net/ugc/1684895445424376912/3EE3230EE7EDE9465FBACB66989433E76889EE1B/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445424553574/3C342119E5460E99D2CBA90E02703DEFE192A8D2/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445424553344/A14FCE5B44805580B609C6331AE493DBF57DFF16/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445424553120/FDF4B2E37BB40F81AD7A1DFC45FD3080EDBDD479/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445424552867/531D8782F39294923F405B4A8BD33749FFCDC397/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445424552298/DCE7288AD482269EF78E138258AEF64E02FB75F0/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445424551898/6ED5EFA1552854F7F03E318B5DF1181E4A6388F1/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445424551449/B2E1AD69C97515E4AA0B3B99B899DF3F00303E3A/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445424553771/4BC2365C114D1D2EFA40127F12FE662927D7A658/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445424553972/80BE3DDEAA19CADEAACE68ED263F52DB65465CF6/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445424554181/1E919EDF42F1F900A53EE84DC6B24E0CCAE551B0/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445424555147/6F7C91142DBDC2CC969E4C55760359791F0D89F8/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445424601741/960077146FB0A7EFA4F5F54B6BD5B477BDFF5A6F/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445424554674/5FC29A5A6972EED68545A897F9280FA3C954179F/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445424554433/5E1CAFCDD9764C7370E9CA387E1E250FFBE95EEA/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445424467915/9C5DD81B7345C49DB8ED3F9A5BA9E1E867855EF7/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445424555440/E6D119CAA5633518305C512D82D87D033BCD27F2/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445440810937/BD5AB7FC76EBA62C6041C19BEDFF187A191B9A3C/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445440811336/57CCCDB1CA59C7EC8D78F36A8F41D867232E751A/",
					"https://steamusercontent-a.akamaihd.net/ugc/1684895445440811734/D2494176727E75376EC01F16BBB70E8AE1799238/",
					"https://steamusercontent-a.akamaihd.net/ugc/2546304515596768692/19801470032E2AD7FBC69C3817AD64A01998963F/",
					"https://steamusercontent-a.akamaihd.net/ugc/2546304515596768226/A7A269B1B5492AF4E3692015A1588B3EBD7A0414/"}

function changePositionColor(player, mouseButton, id)
	local barConversion=COLOR_BAR_TO_SEAT
	local barGUID=id:sub(1,6)
	local newColor=id:sub(7, string.len(id))
	local currentColor=Hands.getHands()[barConversion[barGUID]].getValue()
	if mouseButton=="-1" and legalPlayerCheck(player.color, gStates.handColors[currentColor], "NoDummyException")==true then
		--swap an existing unused color to stop two hands having the same colour
		if gStates.handColors[newColor]~=nil then
			for _, freeHandColor in pairs(Player.getColors()) do
				if gStates.handColors[freeHandColor]==nil then
					Hands.getHands()[gStates.handColors[newColor]].setValue(freeHandColor)
					gStates.handColors[freeHandColor]=gStates.handColors[newColor]
					gStates.handColors[newColor]=nil
					break
				end
			end
		end
		--change hand colour
		gStates.handColors[newColor]=gStates.handColors[currentColor]
		gStates.handColors[currentColor]=nil
		Hands.getHands()[barConversion[barGUID]].setValue(newColor)
		Player[currentColor].changeColor(newColor)
		syncMageKnightSeatTeams()
		applyColorBarButtons()
		refreshPlayerSeatColors()
		outOfTurnUIStateKey=nil
		mainUIUpdate("Player Changed Colour")
		safeWaitFrames("UI",function()
			local barObj=getObjectFromGUID(barGUID)
			if barObj==nil then return end
			local barPos=barObj.getPosition()
			Player[newColor].lookAt({position={barPos[1],barPos[2],barPos[3]-10}, pitch=75, yaw=0, distance=30})
		end, 2)
	end
end

function changeMatImage(player, mouseButton, id)
	local barConversion=COLOR_BAR_TO_SEAT
	if mouseButton=="-1" and legalPlayerCheck(player.color, gStates.handColors[Hands.getHands()[barConversion[id:sub(1,6)]].getValue()], "NoDummyException")==true then
		local convert=COLOR_BAR_TO_BOARD
		local board=getObjectFromGUID(convert[id:sub(1, 6)])
		if board==nil then return end
		local direction=1
		local boardImages=PLAYER_BOARD_IMAGES
		if id:sub(7, 17)=="changeMatUp" then direction=-1 end
		local currentImage=board.getCustomObject().image
		for a=1, #boardImages, 1 do
			if boardImages[a]==currentImage and ((a>1 and direction==-1) or (a<#boardImages and direction==1)) then
				board.setCustomObject({image=boardImages[a+direction]})
				break
			end
			if boardImages[a]==currentImage and a==#boardImages then
				board.setCustomObject({image=boardImages[1]})
				break
			end
			if boardImages[a]==currentImage and a==1 then
				board.setCustomObject({image=boardImages[#boardImages]})
				break
			end
		end
		board.reload()
		local boardGUID=convert[id:sub(1, 6)]
		safeWaitTime("UI",function()
			local currentBoard=getObjectFromGUID(boardGUID)
			if currentBoard~=nil then currentBoard.interactable=false refreshPlayAreaScaleControls() end
		end, 0.2)
	end
end

function bannerOfCommandDecal()
	local token=getObjectFromGUID(GUID.card.bannerOfCommandToken)
	if token==nil then return end
	if token.is_face_down==true then
		token.UI.setXmlTable({{tag="Image", attributes={id="Command", image="Banner Command",
			height=240, width=125, position="0 -520 40", rotation="0 180 180"}}})
	else
		token.UI.setXmlTable({{tag="Image", attributes={id="Command", image="Banner Command",
			height=240, width=125, position="0 -1066 -40", rotation="0 0 180"}}})
	end
end

-- Monster image and auto-flip presentation controls
function monsterImageSwap(player, mouseButton, id)
	if mouseButton=="-1" then
		for monsterGuid, monsterDetails in pairs(monsterPugs) do
			if getObjectFromGUID(monsterGuid)~=nil then
				if gStates.useAlternatePugs==false and (monsterDetails.original~="" or monsterDetails.alternate~="") then
					getObjectFromGUID(monsterGuid).setCustomObject({image=monsterDetails.alternate})
				else
					getObjectFromGUID(monsterGuid).setCustomObject({image=monsterDetails.original})
				end
				getObjectFromGUID(monsterGuid).reload()
			end
		end
		local monsterRestockObject=getObjectFromGUID(GUID.ui.monsterReplenish)
		if gStates.useAlternatePugs==false then
			gStates.useAlternatePugs=true
			if monsterRestockObject~=nil then monsterRestockObject.UI.setAttribute("d7a165swapMonsterImageText", "text", "{en}Stefano Colombo's Monster Tokens - ON{it}Mostri di Stefano Colombo - SÌ{ru}Жетоны монстров Stefano Colombo — ВКЛ.{zh-tw}Stefano Colombo 的怪物標記－開{zh-cn}Stefano Colombo 的怪物标记－开{ko}Stefano Colombo 몬스터 토큰 - 켬{es}Fichas de Monstruo de Stefano Colombo - ACTIVADAS{fr}Jetons de Monstre de Stefano Colombo - ACTIVÉS{pt-br}Fichas de Monstro de Stefano Colombo - ATIVADAS{de}Stefano Colombos Monstermarker - AN") end
		else
			gStates.useAlternatePugs=false
			if monsterRestockObject~=nil then monsterRestockObject.UI.setAttribute("d7a165swapMonsterImageText", "text", "{en}Stefano Colombo's Monster Tokens - OFF{it}Mostri di Stefano Colombo - NO{ru}Жетоны монстров Stefano Colombo — ВЫКЛ.{zh-tw}Stefano Colombo 的怪物標記－關{zh-cn}Stefano Colombo 的怪物标记－关{ko}Stefano Colombo 몬스터 토큰 - 끔{es}Fichas de Monstruo de Stefano Colombo - DESACTIVADAS{fr}Jetons de Monstre de Stefano Colombo - DÉSACTIVÉS{pt-br}Fichas de Monstro de Stefano Colombo - DESATIVADAS{de}Stefano Colombos Monstermarker - AUS") end
		end
		--discard containers
		local discardContainers={GUID.bag.discard.towerGarrison, GUID.bag.discard.keepGarrison, GUID.bag.discard.cityGarrison, GUID.bag.discard.ruin, GUID.bag.discard.draconum, GUID.bag.discard.dungeon, GUID.bag.discard.orcs, GUID.bag.discard.darkDraconum, GUID.bag.discard.darkDungeon, GUID.bag.discard.darkMarauders, GUID.bag.discard.darkReward, GUID.bag.discard.elementalistDraconum, GUID.bag.discard.elementalistDungeon, GUID.bag.discard.elementalistOrcs, GUID.bag.discard.elementalistReward, GUID.bag.discard.apocReward, GUID.bag.discard.councilReward}
		for _, containerGuid in pairs(discardContainers) do
			if getObjectFromGUID(containerGuid)~=nil and getObjectFromGUID(containerGuid).getQuantity()>0 then
				temp=getObjectFromGUID(containerGuid).takeObject({position={getObjectFromGUID(containerGuid).getPosition()[1], 5, getObjectFromGUID(containerGuid).getPosition()[3]}, smooth=false})
			end
		end
	end
end

---------------
function refreshAutoFlipButton()
	local autoFlipOn=gStates~=nil and gStates.autoFlip==true
	local text=autoFlipOn
		and "{en}Auto Flip - On{it}Gira Automaticamente - Sì{ru}Авто-переворот - Вкл.{zh-tw}自動翻轉 - 開{zh-cn}自动翻转 - 开{ko}자동 공개 - 켜짐{es}Volteo Automático - Sí{fr}Retournement auto - Oui{pt-br}Auto-Virar - Ligado{de}Auto-Flip - An"
		or "{en}Auto Flip - Off{it}Gira Automaticamente - No{ru}Авто-переворот - Выкл.{zh-tw}自動翻轉 - 關{zh-cn}自动翻转 - 关{ko}자동 공개 - 꺼짐{es}Volteo Automático - No{fr}Retournement auto - Non{pt-br}Auto-Virar - Desligado{de}Auto-Flip - Aus"
	UI.setAttribute("AutoFlipButtonRealText","text",text)
	--Auto Flip is a normal clickable button; the label carries the state instead of a toggle/disabled look.
	setUIButtonEnabled("AutoFlipButtonReal",true)
end

function autoflip()
	if gStates.autoFlip==true then
		gStates.autoFlip=false
		broadcastToAll("{en}Monster tokens need to be flipped manually.{it}I segnalini Mostro devono essere girati manualmente.{ru}Жетоны врагов необходимо переворачивать вручную.{zh-tw}怪物标记需要手动翻转{zh-cn}怪物标记需要手动翻转{ko}규칙에 따라 직접 토큰을 뒤집어야 합니다{es}Las fichas de monstruo deben voltearse manualmente.{fr}Les jetons Monstre doivent être retournés manuellement.{pt-br}Fichas de Monstros precisam ser viradas manualmente{de}Monsterplättchen müssen manuell umgedreht werden.", {1,1,0.5})
	else
		gStates.autoFlip=true
		broadcastToAll("{en}Script will flip monster tokens for you.{it}Lo script girerà i segnalini Mostro per te.{ru}Скрипт будет переворачивать жетоны врагов за вас.{zh-tw}脚本将为你翻转怪物标记. {zh-cn}脚本将为你翻转怪物标记. {ko}스크립트가 자동으로 토큰을 뒤집습니다.{es}Script le dará la vuelta a las fichas de monstruos.{fr}Le script retournera les jetons monstre pour vous.{pt-br}O Script virará as fichas de Monstros por você.{de}Das Skript dreht die Monsterplättchen für dich um.", {1,1,0.5})
	end
	refreshAutoFlipButton()
end

-- Build monster hover descriptions outside the raw TTS event boundary.
local MONSTER_ATTACK_TYPE_TEXT={
	["P"]="{en}[00ff00]PHYSICAL ATTACK: [-]{it}[00ff00]ATTACCO FISICO: [-]{ru}[00ff00]ФИЗИЧЕСКАЯ АТАКА: [-]{zh-tw}[00ff00]物理攻击：[-]{zh-cn}[00ff00]物理攻击：[-]{ko}[00ff00]물리 공격: [-]{es}[00ff00]ATAQUE FÍSICO: [-]{fr}[00ff00]ATTAQUE PHYSIQUE : [-]{pt-br}[00ff00]ATAQUE FÍSICO: [-]{de}[00ff00]PHYSISCHER ANGRIFF: [-]",
	["F"]="{en}[ff0000]FIRE ATTACK: [-]{it}[ff0000]ATTACCO DI FUOCO: [-]{ru}[ff0000]ОГНЕННАЯ АТАКА: [-]{zh-tw}[ff0000]火焰攻击：[-]{zh-cn}[ff0000]火焰攻击：[-]{ko}[ff0000]불 공격: [-]{es}[ff0000]ATAQUE DE FUEGO: [-]{fr}[ff0000]ATTAQUE DE FEU : [-]{pt-br}[ff0000]ATAQUE DE FOGO: [-]{de}[ff0000]FEUERANSCHLAG: [-]",
	["I"]="{en}[5a5aff]ICE ATTACK: [-]{it}[5a5aff]ATTACCO DI GHIACCIO: [-]{ru}[5a5aff]ЛЕДЯНАЯ АТАКА: [-]{zh-tw}[5a5aff]寒冰攻击：[-]{zh-cn}[5a5aff]寒冰攻击：[-]{ko}[5a5aff]얼음 공격: [-]{es}[5a5aff]ATAQUE DE HIELO: [-]{fr}[5a5aff]ATTAQUE DE GLACE : [-]{pt-br}[5a5aff]ATAQUE DE GELO: [-]{de}[5a5aff]EISANGRIFF: [-]",
	["M"]="{en}[ffda00]PSYCHIC ATTACK: [-]{it}[ffda00]ATTACCO PSICHICO: [-]{ru}[ffda00]ПСИХИЧЕСКОЕ НАПАДЕНИЕ: [-]{zh-tw}[ffda00]心靈攻擊：[-]{zh-cn}[ffda00]心灵攻击：[-]{ko}[ffda00]정신 공격: [-]{es}[ffda00]ATAQUE PSÍQUICO: [-]{fr}[ffda00]ATTAQUE PSYCHIQUE : [-]{pt-br}[ffda00]ATAQUE PSÍQUICO: [-]{de}[ffda00]PSYCHISCHER ANGRIFF: [-]",
	["IF"]="{en}[ff00fe]COLD FIRE ATTACK: [-]{it}[ff00fe]ATTACCO DI FUOCO FREDDO: [-]{ru}[ff00fe]ОГНЕННО-ЛЕДЯНАЯ АТАКА: [-]{zh-tw}[ff00fe]冰火攻击：[-]{zh-cn}[ff00fe]冰火攻击：[-]{ko}[ff00fe]차가운불 공격: [-]{es}[ff00fe]ATAQUE DE FUEGO FRÍO: [-]{fr}[ff00fe]ATTAQUE DE FEU FROID : [-]{pt-br}[ff00fe]ATAQUE DE FOGO FRIO: [-]{de}[ff00fe]KALTER FEUERANSCHLAG: [-]"}

local MONSTER_ATTACK_TYPE_DESCRIPTION={
	["F"]="{en}(Your Physical and Fire Blocks are halved){it}(I tuoi Blocchi Fisici e di Fuoco sono dimezzati){ru}(Значения Физических и Огненных блоков делятся на 2, с округлением вниз){zh-tw}（您的物理和火焰属性减半）{zh-cn}（您的物理和火焰属性减半）{ko}(물리 및 불 방어가 절반으로 감소합니다.){es}(Tus Bloques Físicos y de Fuego se reducen a la mitad){fr}(Vos blocs de physique et de feu sont réduits de moitié){pt-br}(Seus bloqueios Físico e de Fogo são reduzidos à metade){de}(Deine Physikalischen und Feuer-Blöcke werden halbiert)",
	["I"]="{en}(Your Physical and Ice Blocks are halved){it}(I tuoi Blocchi Fisici e di Ghiaccio sono dimezzati){ru}(Значения Физических и Ледяных блоков делятся на 2, с округлением вниз){zh-tw}（您的物理和寒冰属性减半）{zh-cn}（您的物理和寒冰属性减半）{ko}(물리 및 얼음 방어가 절반으로 감소합니다.){es}(Tus Bloques Físicos y de Hielo se reducen a la mitad){fr}(Vos blocs de physique et de glace sont divisés par deux){pt-br}(Seus bloqueios Físico e de Gelo são reduzidos à metade){de}(Ihre physischen und Eis-Blöcke werden halbiert)",
	["M"]="{en}(All your Blocks are halved. Influence points may be spent as full Psychic Block){it}(Tutti i tuoi Blocchi sono dimezzati. Puoi spendere Influenza come Blocco Psichico a pieno valore){ru}(Все ваши блоки уменьшаются вдвое. Очки влияния можно тратить как полноценный психический блок){zh-tw}（你所有的格檔效果減半，影響力可以完全轉換成心靈格檔）{zh-cn}（你所有的格档效果减半，影响力可以完全转换成心灵格档）{ko}(모든 방어 수치가 절반으로 감소. 영향력을 지불하여 온전한 정신 방어로 사용 가능){es}(Todos tus bloqueos se reducen a la mitad. Los puntos de influencia se pueden gastar como un bloqueo psíquico completo){fr}(Tous vos blocages sont réduits de moitié. Les points d'influence peuvent être utilisés pour obtenir un blocage psychique complet.){pt-br}(Todos os seus bloqueios são reduzidos pela metade. Os pontos de influência podem ser usados como um bloqueio psíquico completo){de}(Alle deine Blöcke werden halbiert. Einflusspunkte können als vollständiger psychischer Block ausgegeben werden.)",
	["IF"]="{en}(Your Physical, Fire and Ice Blocks are halved){it}(I tuoi Blocchi Fisici, di Fuoco e di Ghiaccio sono dimezzati){ru}(Значения Физических, Ледяных и Огненных блоков делятся на 2, с округлением вниз){zh-tw}（你的物理、火焰和寒冰格挡减半）{zh-cn}（你的物理、火焰和寒冰格挡减半）{ko}(물리, 불, 얼음 방어가 절반으로 감소합니다.){es}(Tus Bloques Físico, Fuego y Hielo se reducen a la mitad){fr}(Vos blocs de physique, de feu et de glace sont réduits de moitié){pt-br}(Seus bloqueios Físico, de Fogo e de Gelo são reduzidos à metade){de}(Deine Physischen, Feuer- und Eis-Blöcke werden halbiert)"}

local MONSTER_BLOCK_TYPE_TEXT={
	["P"]="{en}[00ff00]PHYSICAL BLOCK: [-]{it}[00ff00]BLOCCO FISICO: [-]{ru}[00ff00]ФИЗИЧЕСКИЙ БЛОК: [-]{zh-tw}[00ff00]物理格挡：[-]{zh-cn}[00ff00]物理格挡：[-]{ko}[00ff00]물리 방어: [-]{es}[00ff00]BLOQUEO FÍSICO: [-]{fr}[00ff00]BLOC PHYSIQUE : [-]{pt-br}[00ff00]BLOQUEIO FÍSICO: [-]{de}[00ff00]PHYSISCHER BLOCK: [-]",
	["F"]="{en}[ff0000]FIRE BLOCK: [-]{it}[ff0000]BLOCCO DI FUOCO: [-]{ru}[ff0000]ОГНЕННЫЙ БЛОК: [-]{zh-tw}[ff0000]火焰格挡：[-]{zh-cn}[ff0000]火焰格挡：[-]{ko}[ff0000]불 방어: [-]{es}[ff0000]BLOQUEO DE FUEGO: [-]{fr}[ff0000]BLOC DE FEU : [-]{pt-br}[ff0000]BLOQUEIO DE FOGO: [-]{de}[ff0000]FEUER-BLOCK: [-]",
	["I"]="{en}[5a5aff]ICE BLOCK: [-]{it}[5a5aff]BLOCCO DI GHIACCIO: [-]{ru}[5a5aff]ЛЕДЯНОЙ БЛОК: [-]{zh-tw}[5a5aff]寒冰格挡：[-]{zh-cn}[5a5aff]寒冰格挡：[-]{ko}[5a5aff]얼음 방어: [-]{es}[5a5aff]BLOQUEO DE HIELO: [-]{fr}[5a5aff]BLOC DE GLACE : [-]{pt-br}[5a5aff]BLOQUEIO DE GELO: [-]{de}[5a5aff]EIS-BLOCK: [-]",
	["M"]="{en}[ffda00]PSYCHIC BLOCK: [-]{it}[ffda00]BLOCCO PSICHICO: [-]{ru}[ffda00]ПСИХИЧЕСКИЙ БЛОК: [-]{zh-tw}[ffda00]心靈格檔：[-]{zh-cn}[ffda00]心灵格挡：[-]{ko}[ffda00]정신 방어: [-]{es}[ffda00]BLOQUEO PSÍQUICO: [-]{fr}[ffda00]BLOC PSYCHIQUE : [-]{pt-br}[ffda00]BLOQUEIO PSÍQUICO: [-]{de}[ffda00]PSYCHISCHER BLOCK: [-]",
	["IF"]="{en}[ff00fe]COLD FIRE BLOCK: [-]{it}[ff00fe]BLOCCO DI FUOCO FREDDO: [-]{ru}[ff00fe]ОГНЕННО-ЛЕДЯНОЙ БЛОК: [-]{zh-tw}[ff00fe]冰火格挡：[-]{zh-cn}[ff00fe]冰火格挡：[-]{ko}[ff00fe]차가운불 방어: [-]{es}[ff00fe]BLOQUEO DE FUEGO FRÍO: [-]{fr}[ff00fe]BLOC DE FEU FROID : [-]{pt-br}[ff00fe]BLOQUEIO DE FOGO FRIO: [-]{de}[ff00fe]KALTFEUER-BLOCK: [-]"}

local MONSTER_COLOR_LABELS={
	["gray"]="{en}Keep Garison (Gray){it}Guarnigione della Fortezza (Grigio){ru}Гарнизон крепости (Серый){zh-tw}要塞守军（灰色）{zh-cn}要塞守军（灰色）{ko}성 수비대 (회색){es}Mantener Garison (Gris){fr}Garder Garison (Gris){pt-br}Forte Guarnição (Cinza){de}Garison behalten (Grau)",
	["tan"]="{en}Dungeon Monster (Tan){it}Mostro del Sotterraneo (Ocra){ru}Монстр из подземелья (Коричневый){zh-tw}地下城怪物（棕色）{zh-cn}地下城怪物（棕色）{ko}던전 몬스터 (갈색){es}Monstruo de Mazmorra (Marrón){fr}Monstre du donjon (Tan){pt-br}Monstro de Masmorra (Bronze){de}Kerkermonster (Braun)",
	["green"]="{en}Maraudering Orcs (Green){it}Orchi Predoni (Verde){ru}Орк-мародер (Зеленый){zh-tw}兽人劫掠队（绿色）{zh-cn}兽人劫掠队（绿色）{ko}오크 습격자 (녹색){es}Orkos Merodeadores (Verde){fr}Orques maraudeurs (Vert){pt-br}Orks saqueadores (Verde){de}Marodierende Orks (Grün)",
	["red"]="{en}Draconum (Red){it}Draconum (Rosso){ru}Драконум (красный){zh-tw}龍族（紅色）{zh-cn}龙族（红色）{ko}드라코넘 (적색){es}Draconum (Rojo){fr}Draconum (Rouge){pt-br}Draconum (Vermelho){de}Draconum (Rot)",
	["purple"]="{en}Mage Tower Garison (Purple){it}Guarnigione della Torre dei Maghi (Viola){ru}Гарнизон башни магов (Фиолетовый){zh-tw}法师塔守军（紫色）{zh-cn}法师塔守军（紫色）{ko}마법사 탑 수비대 (보라색){es}Torre de Mago Garison (Morado){fr}Tour des mages Garison (Violet){pt-br}Guarnição da Torre do Mago (Roxo){de}Magierturm Garison (Violett)",
	["white"]="{en}City Garison (white){it}Guarnigione della Città (Bianco){ru}Гарнизон города (Белый){zh-tw}城市守军（白色）{zh-cn}城市守军（白色）{ko}도시 수비대 (흰색){es}Ciudad Garison (Blanco){fr}Garison de la ville (Blanc){pt-br}Guarnição da cidade (Branco){de}Stadt Garison (Weiß)"}

local MONSTER_FACTION_TRANSLATE=({	["Dark"]="{en}Dark Crusader{it}Crociato Oscuro{ru}Тёмный крестоносец{zh-tw}黑暗遠征軍{zh-cn}黑暗远征军{ko}암흑 십자군{es}Cruzado Oscuro{fr}Croisé des ténèbres{pt-br}Cruzado das Trevas{de}Dunkler Kreuzritter",
							["Elem"]="{en}Elementalist{it}Elementalista{ru}Элементалист{zh-tw}元素之力{zh-cn}元素之力{ko}원소술사{es}Elementalista{fr}Élémentaliste{pt-br}Elementalista{de}Elementarist",
							["Apoc"]="{en}Apocalypse Cult{it}Culto dell'Apocalisse{ru}Культ Апокалипсиса{zh-tw}末日教團{zh-cn}末日教团{ko}아포칼립스 컬트{es}Culto del Apocalipsis{fr}Culte de l'Apocalypse{pt-br}Culto do Apocalipse{de}Apokalypse-Kult",
							["Coun"]="{en}Council of the Void{it}Consiglio del Vuoto{ru}Совет Пустоты{zh-tw}虛空議會{zh-cn}虚空议会{ko}공허 의회{es}Consejo del Vacío{fr}Conseil du Vide{pt-br}Conselho do Vazio{de}Rat der Leere"})

local SPECIAL_YELLOW_DEFENDER_DESCRIPTIONS={
	["f3c6e3"]="{en}[00ff00]ENEMIES DEFENDING: [-]Two Maraudering Orcs(Green).\n{it}[00ff00]NEMICI DIFENSORI: [-]Due Orchi Predoni (Verdi).\n{ru}[00ff00]ОХРАНА: [-]Два Орка-мародер (Зеленый).\n{zh-tw}[00ff00]驻守敌人：[-]两个兽人劫掠队（绿色）。\n{zh-cn}[00ff00]驻守敌人：[-]两个兽人劫掠队（绿色）。\n{ko}[00ff00]방어 중인 적: [-]2개의 오크(녹색).\n{es}[00ff00]ENEMIGOS DEFENDIENDO: [-]Dos Orkos Merodeadores(Verde).\n{fr}[00ff00]ENNEMIES DEFENDANTS : [-]Deux Orks maraudeurs (vert).\n{pt-br}[00ff00]INIMIGOS DEFENDENDO: [-]Dois Orks saqueadores(verde).\n{de}[00ff00]ENEMIES DEFENDING: [-]Zwei marodierende Orks(grün).\n",
	["28cc9c"]="{en}[00ff00]ENEMIES DEFENDING: [-]Two Mage Tower Garisons(Purple).\n{it}[00ff00]NEMICI DIFENSORI: [-]Due Guarnigioni di Torri dei Maghi (Viola).\n{ru}[00ff00]ОХРАНА: [-]Два Гарнизона башни магов (Фиолетовый).\n{zh-tw}[00ff00]驻守敌人：[-]两个法师塔守军（紫色）。\n{zh-cn}[00ff00]驻守敌人：[-]两个法师塔守军（紫色）。\n{ko}[00ff00]방어 중인 적: [-]2개의 마법사 탑 수비대(보라색).\n{es}[00ff00]ENEMIGOS DEFENDIENDO: [-]Dos Mage Tower Garisons(Purple).\n{fr}[00ff00]ENEMIS EN DEFENSE : [-]Deux Garisons de la Tour des Mages (Pourpre).\n{pt-br}[00ff00]INIMIGOS DEFENDENDO: [-]Duas Guarnições da Torre do Mago (Roxo).\n{de}[00ff00]ENEMIES DEFENDING: [-]Zwei Magierturm-Garisons(Lila).\n",
	["2f9a1f"]="{en}[00ff00]ENEMIES DEFENDING: [-]Three Maraudering Orcs(Green).\n{it}[00ff00]NEMICI DIFENSORI: [-]Tre Orchi Predoni (Verdi).\n{ru}[00ff00]ОХРАНА: [-]Три Орка-мародер (Зеленый).\n{zh-tw}[00ff00]驻守敌人：[-]三个兽人劫掠队（绿色）。\n{zh-cn}[00ff00]驻守敌人：[-]三个兽人劫掠队（绿色）。\n{ko}[00ff00]방어 중인 적: [-]3개의 오크(녹색).\n{es}[00ff00]ENEMIGOS DEFENDIENDO: [-]Tres Orkos Merodeadores(Verde).\n{fr}[00ff00]ENEMIS EN DEFENSE : [-]Trois Orks maraudeurs(Vert).\n{pt-br}[00ff00]INIMIGOS DEFENDENDO: [-]Três Orcs Saqueadores(Verde).\n{de}[00ff00]ENEMIES DEFENDING: [-]Drei marodierende Orks(Grün).\n"
}

function refreshMonsterHoverDescription(hover_object)
	if hover_object==nil then return end
	local guid=hover_object.guid
	local monsterData=monsterPugs[guid]
	local perkData=(gStates.monsterPerks or {})[guid]
	local summonState=(gStates.summonStates or {})[guid]
	--monster token tooltip update.
		if monsterData~=nil or perkData~=nil then
			local monsterDescription=""
			if hover_object.is_face_down==false then
				--Attack Descriptions
				--Trap Blurb
				if hover_object.getGMNotes()=="Trap Reminder Token" then
					monsterDescription="{en}(If flipped, this token will be removed when you Ascend)\n\n{it}(Se girato, questo segnalino verrà rimosso quando Risali)\n\n{ru}(Если этот жетон перевернуть, он будет удален при «Восхождении»)\n\n{zh-tw}（如果翻面，此標記會在你爬升至下一層時移除）\n\n{zh-cn}（如果翻面，此标记会在你爬升至下一层时移除）\n\n{ko}(뒤집은 함정 토큰은 다음 층 등반 시 제거)\n\n{es}(Si se da la vuelta a esta ficha, se retirará cuando asciendas)\n\n{fr}(Si cette carte est retournée, elle sera retirée lorsque vous atteindrez l'Ascension)\n\n{pt-br}(Se virada, esta ficha será removida quando você Ascender)\n\n{de}(Wenn diese Karte umgedreht wird, wird sie entfernt, sobald du aufsteigst)\n\n"
				end
				--Volkare Blurb
				if hover_object.getGMNotes()=="Volkare Reminder Token" then
					monsterDescription="{en}He can't be attacked directly, but Volkare attacks along with his army.\n\nDefeat Volkare's Army and you Defeat General Volkare.\n\n{it}Volkare non può essere attaccato direttamente, ma attacca insieme al suo esercito.\n\nSconfiggi il suo esercito per sconfiggere il Generale Volkare.\n\n{ru}Волкара нельзя атаковать напрямую, но он атакует вместе со своей армией.\n\nПобедите армию Волкара — и вы победите генерала Волкара.\n\n{zh-tw}不能直接攻擊沃卡里；他會與自己的軍隊一同進攻。\n\n擊敗沃卡里的軍隊，就能擊敗沃卡里將軍。\n\n{zh-cn}不能直接攻击沃卡里；他会与自己的军队一同进攻。\n\n击败沃卡里的军队，就能击败沃卡里将军。\n\n{ko}볼케어는 직접 공격할 수 없으며 그의 군대와 함께 공격합니다.\n\n볼케어의 군대를 물리치면 볼케어 장군도 패배합니다.\n\n{es}No puede ser atacado directamente, pero Volkare ataca junto con su ejército.\n\nDerrota al ejército de Volkare y derrotarás al general Volkare.\n\n{fr}Il ne peut pas être attaqué directement, mais Volkare attaque avec son armée.\n\nBattez l’armée de Volkare et vous vaincrez le général Volkare.\n\n{pt-br}Ele não pode ser atacado diretamente, mas Volkare ataca junto com seu exército.\n\nDerrote o Exército de Volkare e você derrotará o General Volkare.\n\n{de}Volkare kann nicht direkt angegriffen werden, greift aber gemeinsam mit seiner Armee an.\n\nBesiegt Volkares Armee und ihr besiegt General Volkare.\n\n"
				end
				--Leader Blurb
				if guid==darkCrusader.token or guid==elementalist.token then
					monsterDescription="{en}Faction Leaders are attacked and blocked in the same way as other enemies.\n\nDealing damage to beat the Leaders armor value will reduce his level by 1.\n\nYou may attack with enough damage to do multiple of the Leaders armor value and reduce his level more.\n\nThe leader will reduce level for the next fight if not reduced to zero level\n\n{it}I Capi Fazione si attaccano e si bloccano come gli altri nemici.\n\nInfliggere danni sufficienti a superarne l'armatura riduce il livello di 1.\n\nPuoi infliggere multipli dell'armatura per ridurre il livello di più punti.\n\nSe non arriva a zero, il capo avrà il livello ridotto nel prossimo combattimento.\n\n{ru}Лидеры фракций атакуются и блокируются так же, как и другие враги.\n\nНанесение урона, превышающего значение брони лидера, снизит его уровень на 1.\n\nВы можете нанести урон, превышающий значение брони лидера, и снизить его уровень еще больше.\n\nЛидер снизит уровень для следующего боя, если он не будет снижен до нуля.{zh-tw}派系首领的攻击与防御机制与其他敌人相同。\n\n造成超过首领护甲值的伤害可使其等级降低1级。\n\n若单次攻击伤害值达到首领护甲值的倍数，可使其等级多次递减。\n\n若首领未被降至零级，其等级将在下次战斗中继续递减。{zh-cn}派系首领的攻击与防御机制与其他敌人相同。\n\n造成超过首领护甲值的伤害可使其等级降低1级。\n\n若单次攻击伤害值达到首领护甲值的倍数，可使其等级多次递减。\n\n若首领未被降至零级，其等级将在下次战斗中继续递减。{ko}파벌 지도자는 다른 적과 동일한 방식으로 공격 및 차단됩니다.\n\n지도자의 방어력 수치를 초과하는 피해를 입히면 그의 레벨이 1 감소합니다.\n\n지도자의 방어력 수치보다 큰 피해를 입혀 레벨을 더 많이 감소시킬 수 있습니다.\n\n지도자의 레벨이 0이 되지 않은 경우, 다음 전투에서 레벨이 감소합니다.{es}Los líderes de facción son atacados y bloqueados de la misma manera que otros enemigos.\n\nInfligir daño que supere el valor de armadura del líder reducirá su nivel en 1.\n\nPuedes atacar con suficiente daño como para superar varias veces el valor de armadura del líder y reducir aún más su nivel.\n\nEl líder reducirá su nivel para la siguiente lucha si no se reduce a cero.{fr}Les chefs de faction sont attaqués et bloqués de la même manière que les autres ennemis.\n\nInfliger des dégâts supérieurs à la valeur d'armure du chef réduira son niveau de 1.\n\nVous pouvez attaquer en infligeant des dégâts supérieurs à la valeur d'armure du chef et réduire davantage son niveau.\n\nLe chef réduira son niveau pour le prochain combat s'il n'est pas réduit à zéro.{pt-br}Os líderes das facções são atacados e bloqueados da mesma forma que outros inimigos.\n\nCausar danos que superem o valor da armadura do líder reduzirá o seu nível em 1.\n\nPode atacar com danos suficientes para causar múltiplos do valor da armadura do líder e reduzir ainda mais o seu nível.\n\nO líder reduzirá o nível para a próxima luta se não for reduzido ao nível zero.{de}Fraktionsanführer werden genauso angegriffen und geblockt wie andere Gegner. \n\nWenn du Schaden verursachst, der den Rüstungswert des Anführers übersteigt, sinkt sein Level um 1. \n\nDu kannst mit ausreichend Schaden angreifen, um den Rüstungswert des Anführers mehrfach zu übertreffen und sein Level weiter zu senken. \n\nDer Anführer senkt sein Level für den nächsten Kampf, wenn es nicht auf Null gesunken ist. \n\n"
				end
				--Airborne Dragon attacks reuse the normal attack/ability renderer, but the heads are attackers only:
				--no Armor/resistance data is registered and the displayed Fame is the single Round reward.
				local airbornePerks=gStates.monsterPerks~=nil and perkData or nil
				if airbornePerks~=nil and airbornePerks.dragonAirborne==true then
					local airborneRound=tonumber(airbornePerks.dragonAirborneRound) or tonumber(gStates.currentRound) or 1
					monsterDescription=joinLang({monsterDescription,"{en}[ffda00]AIRBORNE DRAGON ATTACK — ROUND {it}[ffda00]ATTACCO DEL DRAGO IN VOLO — ROUND {ru}[ffda00]ВОЗДУШНАЯ АТАКА ДРАКОНА — РАУНД {zh-tw}[ffda00]空中巨龍攻擊 — 回合 {zh-cn}[ffda00]空中巨龙攻击 — 回合 {ko}[ffda00]공중 드래곤 공격 — 라운드 {es}[ffda00]ATAQUE AÉREO DEL DRAGÓN — RONDA {fr}[ffda00]ATTAQUE AÉRIENNE DU DRAGON — MANCHE {pt-br}[ffda00]ATAQUE AÉREO DO DRAGÃO — RODADA {de}[ffda00]LUFTANGRIFF DES DRACHEN — RUNDE ",tostring(airborneRound),"{en}[-]\n[i]This head is only attacking; it cannot be attacked or defeated in this combat. Flip the chosen heads face down if you are site fortified.[/i]\n\n[00ff00]DRAGON ATTACK REWARD: [-]{it}[-]\n[i]Questa testa attacca soltanto; non può essere attaccata o sconfitta in questo combattimento. Copri le teste scelte se sei fortificato dal sito.[/i]\n\n[00ff00]RICOMPENSA ATTACCO DEL DRAGO: [-]{ru}[-]\n[i]Эта голова только атакует; её нельзя атаковать или победить в этом бою. Переверните выбранные головы лицом вниз, если вы укреплены местом.[/i]\n\n[00ff00]НАГРАДА ЗА АТАКУ ДРАКОНА: [-]{zh-tw}[-]\n[i]此龍首只會攻擊；本次戰鬥中無法攻擊或擊敗它。若你受到地點防禦，將選中的龍首翻至背面。[/i]\n\n[00ff00]巨龍攻擊獎勵：[-]{zh-cn}[-]\n[i]此龙首只会攻击；本次战斗中无法攻击或击败它。若你受到地点防御，将选中的龙首翻至背面。[/i]\n\n[00ff00]巨龙攻击奖励：[-]{ko}[-]\n[i]이 머리는 공격만 하며 이번 전투에서 공격하거나 처치할 수 없습니다. 장소 요새화를 받고 있다면 선택한 머리를 뒷면으로 뒤집으십시오.[/i]\n\n[00ff00]드래곤 공격 보상: [-]{es}[-]\n[i]Esta cabeza solo ataca; no puede ser atacada ni derrotada en este combate. Voltea boca abajo las cabezas elegidas si estás fortificado por el sitio.[/i]\n\n[00ff00]RECOMPENSA DEL ATAQUE DEL DRAGÓN: [-]{fr}[-]\n[i]Cette tête ne fait qu’attaquer ; elle ne peut ni être attaquée ni vaincue pendant ce combat. Retournez face cachée les têtes choisies si le site vous fortifie.[/i]\n\n[00ff00]RÉCOMPENSE DE L’ATTAQUE DU DRAGON : [-]{pt-br}[-]\n[i]Esta cabeça apenas ataca; ela não pode ser atacada nem derrotada neste combate. Vire as cabeças escolhidas para baixo se o local estiver fortificando você.[/i]\n\n[00ff00]RECOMPENSA DO ATAQUE DO DRAGÃO: [-]{de}[-]\n[i]Dieser Kopf greift nur an; er kann in diesem Kampf weder angegriffen noch besiegt werden. Dreht die gewählten Köpfe auf die Rückseite, wenn ihr durch den Ort befestigt seid.[/i]\n\n[00ff00]BELOHNUNG FÜR DEN DRACHENANGRIFF: [-]",tostring(airborneRound),"{en} Fame\n\n{it} Fama\n\n{ru} Славы\n\n{zh-tw} 點名望\n\n{zh-cn} 点名望\n\n{ko} 명성\n\n{es} de Fama\n\n{fr} de Gloire\n\n{pt-br} de Fama\n\n{de} Ruhm\n\n"})
				end
				--Horseman priorities. Combat stats/abilities below continue through the normal monster hover renderer.
				local horsemanName=horsemanTokenToName~=nil and horsemanTokenToName[guid] or nil
				if horsemanName~=nil and gStates.gameScenario~="Against the Horsemen Blitz" then monsterDescription=joinLang({monsterDescription,apocalypseIsHereHorsemanPriorityDescription(horsemanName)}) end
				--Night Rules
				if perkData~=nil and perkData.nightRules~=nil and summonState~="summoned" then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]NIGHT RULES[-][i] - For this fight, Gold mana can't be used, Black mana can be used, and affected Skills use their night version.[/i]\n\n{it}[00ff00]REGOLE NOTTURNE[-][i] - In questo combattimento non puoi usare mana Oro, puoi usare mana Nero e le Abilità interessate usano la versione notturna.[/i]\n\n{ru}[00ff00]НОЧНЫЕ ПРАВИЛА[-][i] - Считайте, что битва проходит ночью: нельзя использовать золотую ману, можно использовать черную ману, а навыки используют свою ночную версию.[/i]\n\n{zh-tw}[00ff00]夜晚規則[-][i] - 在這場戰鬥中，金色法力不能使用，黑色法力可以使用，受影響的技能使用其夜間版本。[/i]\n\n{zh-cn}[00ff00]夜晚規則[-][i] - 在這場戰鬥中，金色法力不能使用，黑色法力可以使用，受影響的技能使用其夜間版本。[/i]\n\n{ko}[00ff00]밤 규칙[-][i] - 이 전투에서 금색 마나를 사용할 수 없고, 흑색 마나를 사용할 수 있으며, 스킬 또한 밤 효과로 사용합니다.[/i]\n\n{es}[00ff00]REGLAS NOCTURNAS[-][i] - Para este combate, no se puede usar Maná Dorado, se puede usar Maná Negro y las Habilidades afectadas usan su versión nocturna.[/i]\n\n{fr}[00ff00]RÈGLES DE LA NUIT[-][i] - Pour ce combat, le mana d'or ne peut pas être utilisé, le mana noir peut être utilisé et les compétences affectées utilisent leur version nocturne.[/i]\n\n{pt-br}[00ff00]REGRAS NOTURNAS[-][i] - Nesta luta, a mana dourada não pode ser usada, a mana preta pode ser usada e as habilidades afetadas usam sua versão noturna.[/i]\n\n{de}[00ff00]REGELN FÜR DIE NACHT[-][i] - Für diesen Kampf kann kein Goldmana verwendet werden, Schwarzmana kann verwendet werden, und die betroffenen Fertigkeiten verwenden ihre Nachtversion.[/i]\n\n"}) end
				--No Units
				if perkData~=nil and perkData.noUnits~=nil and summonState~="summoned" then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]NO UNITS[-][i] - No Units can be used for this Fight.[/i]\n\n{it}[00ff00]NESSUNA UNITÀ[-][i] - Non puoi usare Unità in questo combattimento.[/i]\n\n{ru}[00ff00]БЕЗ ОТРЯДОВ[-][i] - В этом бою герой не может использовать отряды.[/i]\n\n{zh-tw}[00ff00]禁用部队[-][i] - 本次战斗不能使用任何部队。[/i]\n\n{zh-cn}[00ff00]禁用部队[-][i] - 本次战斗不能使用任何部队。[/i]\n\n{ko}[00ff00]유닛 사용불가[-][i] - 이 전투에는 유닛을 사용할 수 없습니다.[/i]\n\n{es}[00ff00]SIN UNIDADES[-][i] - No se pueden utilizar unidades para este combate.[/i]\n\n{fr}[00ff00]PAS D'UNITÉS[-][i] - Aucune unité ne peut être utilisée pour ce combat.[/i]\n\n{pt-br}[00ff00]SEM UNIDADES[-][i] - Nenhuma unidade pode ser usada para essa luta.[/i]\n\n{de}[00ff00]KEINE EINHEITEN[-][i] - Für diesen Kampf können keine Einheiten verwendet werden.[/i]\n\n"}) end
				--One Unit
				if perkData~=nil and perkData.oneUnit~=nil and summonState~="summoned" then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]ONE UNIT[-][i] - Only one Unit can be used for this Fight[/i]\n\n{it}[00ff00]UNA UNITÀ[-][i] - Puoi usare una sola Unità in questo combattimento.[/i]\n\n{ru}[00ff00]ОДИН ОТРЯД[-][i] - В этом бою герой может использовать только один отряд.[/i]\n\n{zh-tw}[00ff00]单个部队[-][i] - 本场比赛只能使用一个部队。[/i]\n\n{zh-cn}[00ff00]单个部队[-][i] - 本场比赛只能使用一个部队。[/i]\n\n{ko}[00ff00]유닛 하나[-][i] - 이 전투에는 유닛 하나만 사용할 수 있습니다.[/i]\n\n{es}[00ff00]UNA UNIDAD[-][i] - Sólo se puede utilizar una unidad para este combate.[/i]\n\n{fr}[00ff00]UNE UNITÉ[-][i] - Une seule unité peut être utilisée pour ce combat.[/i]\n\n{pt-br}[00ff00]UMA UNIDADE[-][i] - Somente uma unidade pode ser usada para essa luta.[/i]\n\n{de}[00ff00]EINE EINHEIT[-][i] - Für diesen Kampf kann nur eine Einheit verwendet werden.[/i]\n\n"}) end
				--Attack values
				if ((monsterData~=nil and monsterData.attack~=nil and monsterData.monsters==nil) or (perkData~=nil and perkData.attack~=nil)) then
					local attackTypeConvert=MONSTER_ATTACK_TYPE_TEXT
					local attackTypeDescription=MONSTER_ATTACK_TYPE_DESCRIPTION
					--this method works as Volkare token, Trap Tokens and Possessed tokens don't overlap they're damage types. Suspect in future I may need to add the two.
					local boostDone=false
					for attackType, _ in pairs(attackTypeConvert) do
						if (monsterData~=nil and monsterData.attack~=nil and monsterData.attack[attackType]~=nil) or
							(perkData~=nil and perkData.attack~=nil and perkData.attack[attackType]~=nil) then
							local elementalBonus=0
							if perkData~=nil and perkData.elemental~=nil then if attackType=="IF" then elementalBonus=1 else elementalBonus=2 end end
							local damageToScan={}--monsterData.attack[attackType]
							if monsterData~=nil and monsterData.attack~=nil and monsterData.attack[attackType]~=nil then damageToScan=monsterData.attack[attackType] end
							if perkData~=nil and perkData.attack~=nil and perkData.attack[attackType]~=nil then damageToScan=perkData.attack[attackType] end
							for count, v in pairs(damageToScan) do
								local boost=0
								if count==1 and boostDone==false and perkData~=nil and perkData.boost~=nil then boost=perkData.boost boostDone=true end
								monsterDescription=joinLang({monsterDescription, attackTypeConvert[tostring(attackType)], tostring(v+elementalBonus+boost), "\n"})
							end
							if tostring(attackType)~="P" and hover_object.getGMNotes()~="Puppet Master" then monsterDescription=joinLang({monsterDescription, "[i]", attackTypeDescription[tostring(attackType)], "[/i]\n"}) end
						end
					end
				end
				--Block values. Puppet Master uses this generic monsterPerks field so kept tokens can reuse
				--the normal hover system without pretending the Puppet is still an enemy.
				if perkData~=nil and type(perkData.block)=="table" then
					--Puppets only show their usable Attack and Block values. Put the visual separator
					--between those groups instead of leaving an empty line at the bottom of the tooltip.
					if hover_object.getGMNotes()=="Puppet Master" then monsterDescription=joinLang({monsterDescription, "\n"}) end
					local blockTypeConvert=MONSTER_BLOCK_TYPE_TEXT
					for _, blockType in ipairs({"P","F","I","IF","M"}) do
						local values=perkData.block[blockType]
						if type(values)=="table" then for _, value in ipairs(values) do monsterDescription=joinLang({monsterDescription,blockTypeConvert[blockType],tostring(value),"\n"}) end end
					end
				end
				--summoners
				if monsterData~=nil and monsterData.monsters~=nil and monsterData.pugType~="yellow" then
					local count=0
					for _, summon in pairs(monsterData.monsters) do count=count+1 end
					if count>1 then
						monsterDescription=joinLang({monsterDescription, "{en}[00ff00]ENEMY SUMMONS: [-]{it}[00ff00]EVOCAZIONI NEMICHE: [-]{ru}[00ff00]ПРИЗЫВ: [-]{zh-tw}[00ff00]敌人召唤：[-]{zh-cn}[00ff00]敌人召唤：[-]{ko}[00ff00]적 소환수: [-]{es}[00ff00]CONVOCATORIA ENEMIGA: [-]{fr}[00ff00]SOMMES ENNEMIES: [-]{pt-br}[00ff00]CONVOCAÇÕES INIMIGAS: [-]{de}[00ff00]ENEMY SUMMONS: [-]", tostring(count), "\n"})
					else
						monsterDescription=joinLang({monsterDescription, "{en}[00ff00]ENEMY SUMMON: [-]1\n{it}[00ff00]EVOCAZIONE NEMICA: [-]1\n{ru}[00ff00]ПРИЗЫВ: [-]1\n{zh-tw}[00ff00]敌人召唤：[-]1\n{zh-cn}[00ff00]敌人召唤：[-]1\n{ko}[00ff00]적 소환수: [-]1\n{es}[00ff00]CONVOCATORIA ENEMIGA: [-]1\n{fr}[00ff00]SOMME DE L'ENNEMI : [-]1\n{pt-br}[00ff00]CONVOCAÇÃO DO INIMIGO: [-]1\n{de}[00ff00]Feindlicher SUMMON: [-]1\n"})
					end
				end
				--ruins
				if monsterData~=nil and monsterData.monsters~=nil and monsterData.pugType=="yellow" and SPECIAL_YELLOW_DEFENDER_DESCRIPTIONS[guid]==nil then
					colorConvert=MONSTER_COLOR_LABELS
					monsterDescription=joinLang({monsterDescription, "{en}[00ff00]ENEMIES DEFENDING: [-]One {it}[00ff00]NEMICI DIFENSORI: [-]Un {ru}[00ff00]ОХРАНА: [-]Один {zh-tw}[00ff00]防守的敌人：[-]一个{zh-cn}[00ff00]防守的敌人：[-]一个{ko}[00ff00]방어 중인 적: [-]1개의 {es}[00ff00]ENEMIGOS DEFENDIENDO: [-]Uno {fr}[00ff00]ENNEMIS EN DÉFENSE : [-]Un {pt-br}[00ff00]INIMIGOS DEFENDENDO: [-]Um {de}[00ff00]ENEMIES DEFENDING: [-]Einer ", colorConvert[monsterData.monsters[1]], "{en} and one {it} e un {ru} и один {zh-tw}和一个{zh-cn}和一个{ko} 그리고 1개의 {es} y uno {fr} et un {pt-br} e um {de} und einer ", colorConvert[monsterData.monsters[2]], "{en}.\n{it}.\n{zh-tw}。\n{zh-cn}。\n{ru}.\n{ko}.\n{es}.\n{fr}.\n{pt-br}.\n{de}.\n"})
				end
				local specialDefenderDescription=SPECIAL_YELLOW_DEFENDER_DESCRIPTIONS[guid]
				if specialDefenderDescription~=nil then monsterDescription=joinLang({monsterDescription,specialDefenderDescription}) end
				if monsterData~=nil and monsterData.required~=nil then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]ALTER REQUIRES: [-]{it}[00ff00]L'ALTARE RICHIEDE: [-]{ru}[00ff00]ПОДНОШЕНИЕ АЛТАРЮ: [-]{zh-tw}[00ff00]改变要求：[-]{zh-cn}[00ff00]改变要求：[-]{ko}[00ff00]재단 활성화: [-]{es}[00ff00]ALTER REQUIRE: [-]{fr}[00ff00]ALTER REQUIRES : [-]{pt-br}[00ff00]ALTERAR REQUISITOS: [-]{de}[00ff00]ALTER ERFORDERT: [-]", monsterData.required, "{en}.\n{it}.\n{zh-tw}。\n{zh-cn}。\n{ru}.\n{ko}.\n{es}.\n{fr}.\n{pt-br}.\n{de}.\n"}) end
				if hover_object.getGMNotes()~="Puppet Master" then monsterDescription=joinLang({monsterDescription, "\n"}) end
				if monsterData~=nil and monsterData.reward~=nil and monsterData.pugType=="yellow" then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]REWARD FOR DEFEATING: [-]{it}[00ff00]RICOMPENSA PER LA VITTORIA: [-]{ru}[00ff00]НАГРАДА ЗА ПОБЕДУ: [-]{zh-tw}[00ff00]击败奖励：[-]{zh-cn}[00ff00]击败奖励：[-]{ko}[00ff00]정복 보상: [-]{es}[00ff00]RECOMPENSA POR DERROTA: [-]{fr}[00ff00]RÉCOMPENSE POUR LA DÉFENSE : [-]{pt-br}[00ff00]RECOMPENSA PELA DEFESA: [-]{de}[00ff00]BELOHNUNG FÜR DIE BESIEGUNG: [-]", monsterData.reward, "{en}.{it}.{zh-tw}。{zh-cn}。{ru}.{ko}번째 턴을 준비하고 있습니다.{es}.{fr}.{pt-br}.{de} vor."}) end
				--swiftness
				if (monsterData~=nil and monsterData.swiftness~=nil) or (perkData~=nil and perkData.swiftness~=nil) then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]SWIFTNESS[-][i] - This enemy's attack is doubled when trying to Block it.[/i]\n\n{it}[00ff00]RAPIDO[-][i] - L'attacco di questo nemico raddoppia quando cerchi di Bloccarlo.[/i]\n\n{ru}[00ff00]БЫСТРАЯ АТАКА[-][i] - Блокирование атаки врага требует вдвое больше очков блока, чем обычно.[/i]\n\n{zh-tw}[00ff00]迅捷[-][i] - 当试图阻挡敌人时，该敌人的攻击力会加倍。[/i]\n\n{zh-cn}[00ff00]迅捷[-][i] - 当试图阻挡敌人时，该敌人的攻击力会加倍。[/i]\n\n{ko}[00ff00]신속[-][i] - 이 공격을 방어할 때는 두 배의 수치가 필요.[/i]\n\n{es}[00ff00]VELOCIDAD[-][i] - El ataque de este enemigo se duplica al intentar Bloquearlo[/i]\n\n{fr}[00ff00]SOUPLESSE[-][i] - L'attaque de cet ennemi est doublée lorsque l'on tente de le bloquer.[/i]\n\n{pt-br}[00ff00]AGILIDADE[-][i] - O ataque deste inimigo é dobrado ao tentar bloqueá-lo.[/i]\n\n{de}[00ff00]GESCHWINDIGKEIT[-][i] - Der Angriff dieses Gegners wird verdoppelt, wenn man versucht, ihn zu blocken.[/i]\n\n"}) end
				--cumbersome
				if (monsterData~=nil and monsterData.cumbersome~=nil) or (perkData~=nil and perkData.cumbersome~=nil) then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]CUMBERSOME[-][i] - This enemy's attack can be reduced by the amount of Move a player spends.[/i]\n\n{it}[00ff00]INGOMBRANTE[-][i] - Puoi ridurre l'attacco di questo nemico spendendo altrettanti punti Movimento.[/i]\n\n{ru}[00ff00]НЕПОВОРОТЛИВЫЙ[-][i] - В фазе блока вы можете потратить очки Движения, уменьшив значение Атаки врага на 1 за каждое очко. Атака, уменьшенная до 0, успешно заблокирована.[/i]\n\n{zh-tw}[00ff00]笨重[-][i] - 该敌人的攻击力可以被玩家消耗的移动力减少。[/i]\n\n{zh-cn}[00ff00]笨重[-][i] - 该敌人的攻击力可以被玩家消耗的移动力减少。[/i]\n\n{ko}[00ff00]육중함[-][i] - 플레이어가 소비한 이동력만큼 이 적의 공격력이 감소.[/i]\n\n{es}[00ff00]CUMBERSOME[-][i] - El ataque de este enemigo puede ser reducido por la cantidad de Movimiento que gaste el jugador.[/i]\n\n{fr}[00ff00]CUMBERSOME[-][i] - L'attaque de cet ennemi peut être réduite par la quantité de Mouvement dépensée par le joueur.[/i]\n\n{pt-br}[00ff00]CORPULENTO-][i] - O ataque desse inimigo pode ser reduzido pela quantidade de movimento que o jogador gasta.[/i]\n\n{de}[00ff00]GESCHWINDIGKEIT[-][i] - Der Angriff dieses Gegners kann um die Menge an Bewegung reduziert werden, die ein Spieler ausgibt.[/i]\n\n"}) end
				--poison
				if (monsterData~=nil and monsterData.poison~=nil) or (perkData~=nil and perkData.poison~=nil) then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]POISON[-][i] - The Player adds an extra wound to their discard pile for each wound from this enemy. Units get two wounds if taking a wound.[/i]\n\n{it}[00ff00]VELENO[-][i] - Per ogni Ferita inflitta al giocatore, aggiunge una Ferita agli scarti. Le Unità che subiscono una Ferita ne ricevono due.[/i]\n\n{ru}[00ff00]ЯДОВИТАЯ АТАКА[-][i] - Отряд получает две карты ран вместо одной от атаки ядовитого врага. За каждую рану, полученную героем от этой атаки, он также кладет одну карту раны в свой сброс.[/i]\n\n{zh-tw}[00ff00]剧毒[-][i] - 此敌人每造成一次伤害，玩家就会在弃牌堆中额外增加一次伤害。如果受伤，单位会获得两个伤口。[/i]\n\n{zh-cn}[00ff00]剧毒[-][i] - 此敌人每造成一次伤害，玩家就会在弃牌堆中额外增加一次伤害。如果受伤，单位会获得两个伤口。[/i]\n\n{ko}[00ff00]독성[-][i] - 이 적에게 받는 부상 하나당, 자신의 버린 카드 더미에 부상 하나를 추가. 유닛이 부상을 받을 경우 두 개를 받음.[/i]\n\n{es}[00ff00]VENENO[-][i] - El Jugador añade una herida extra a su pila de descartes por cada herida de este enemigo. Las unidades reciben dos heridas si reciben una herida.[/i]\n\n{fr}[00ff00]POISON[-][i] - Le joueur ajoute une blessure supplémentaire à sa pile de défausse pour chaque blessure infligée par cet ennemi.[/i]\n\n{pt-br}[00ff00]VENENO[-][i] - O jogador adiciona um ferimento extra à sua pilha de descarte para cada ferimento desse inimigo. As unidades recebem dois ferimentos se receberem um ferimento.[/i]\n\n{de}[00ff00]GIFT[-][i] - Der Spieler legt für jede Verwundung durch diesen Feind eine zusätzliche Wunde auf seinen Ablagestapel. Einheiten erhalten zwei Verwundungen, wenn sie eine Verwundung erleiden.[/i]\n\n"}) end
				--brutal
				if (monsterData~=nil and monsterData.brutal~=nil) or (perkData~=nil and perkData.brutal~=nil) then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]BRUTAL[-][i] - This enemy's attack is doubled if not blocked.[/i]\n\n{it}[00ff00]BRUTALE[-][i] - L'attacco di questo nemico raddoppia se non viene bloccato.[/i]\n\n{ru}[00ff00]ЖЕСТОКАЯ АТАКА[-][i] - Если враг не заблокирован, он наносит вдвое больше урона, чем его значение Атаки.[/i]\n\n{zh-tw}[00ff00]残暴[-][i] - 如果没有被阻挡，这个敌人的攻击会加倍。[/i]\n\n{zh-cn}[00ff00]残暴[-][i] - 如果没有被阻挡，这个敌人的攻击会加倍。[/i]\n\n{ko}[00ff00]난폭[-][i] - 방어하지 못하면, 공격력의 두 배만큼의 대미지를 받음.[/i]\n\n{es}[00ff00]BRUTAL[-][i] - El ataque de este enemigo se duplica si no es bloqueado.[/i]\n\n{fr}[00ff00]BRUTAL[-][i] - L'attaque de cet ennemi est doublée si elle n'est pas bloquée.[/i]\n\n{pt-br}[00ff00]BRUTAL[-][i] - O ataque desse inimigo é dobrado se não for bloqueado.[/i]\n\n{de}[00ff00]BRUTAL[-][i] - Der Angriff dieses Feindes wird verdoppelt, wenn er nicht geblockt wird.[/i]\n\n"}) end
				--vampiric
				if monsterData~=nil and monsterData.vampiric~=nil then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]VAMPIRIC[-][i] - Increase the armor of this enemy by the amount of wounds this enemy has dealt to the player and units.[/i]\n\n{it}[00ff00]VAMPIRICO[-][i] - Aumenta l'armatura di questo nemico del numero di Ferite che ha inflitto al giocatore e alle Unità.[/i]\n\n{ru}[00ff00]ВАМПИРИЗМ[-][i] - Броня врага с вампиризмом увеличивается на 1 до конца битвы каждый раз, когда в результате его атаки отряд получает рану или игрок берёт карту раны в руку.[/i]\n\n{zh-tw}[00ff00]吸血[-][i] - 增加该敌人的护甲，数值为该敌人对玩家和单位造成的伤害值。[/i]\n\n{zh-cn}[00ff00]吸血[-][i] - 增加该敌人的护甲，数值为该敌人对玩家和单位造成的伤害值。[/i]\n\n{ko}[00ff00]흡혈[-][i] - 이 적의 방어구가, 플레이어와 유닛에게 준 부상의 개수만큼 증가합니다.[/i]\n\n{es}[00ff00]VAMPÍRICO[-][i] - Aumenta la armadura de este enemigo por la cantidad de heridas que este enemigo haya infligido al jugador y a las unidades.[/i]\n\n{fr}[00ff00]VAMPIRIC[-][i] - Augmente l'armure de cet ennemi du nombre de blessures qu'il a infligées au joueur et à ses unités.[/i]\n\n{pt-br}[00ff00]VAMPÍRICO[-][i] - Aumenta a armadura desse inimigo pela quantidade de ferimentos que esse inimigo causou ao jogador e às unidades.[/i]\n\n{de}[00ff00]VAMPIRISCH[-][i] - Erhöht die Rüstung dieses Feindes um die Anzahl der Wunden, die dieser Feind dem Spieler und seinen Einheiten zugefügt hat.[/i]\n\n"}) end
				--Paralyse
				if (monsterData~=nil and monsterData.paralyse~=nil) or (perkData~=nil and perkData.paralyse~=nil) then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]PARALYZE[-][i] - Player discards all non-wound cards when taking a wound from this enemy. Units are destroyed if taking a wound.[/i]\n\n{it}[00ff00]PARALISI[-][i] - Se subisci una Ferita da questo nemico, scarta tutte le carte non Ferita. Le Unità ferite vengono distrutte.[/i]\n\n{ru}[00ff00]ПАРАЛИЗУЮЩАЯ АТАКА[-][i] - Отряд, получивший рану от такой атаки, немедленно уничтожается. Если герой получает раны от такой атаки, управляющий им игрок немедленно сбрасывает с руки все карты, кроме карт ран.[/i]\n\n{zh-tw}[00ff00]瘫痪[-][i] - 玩家在受到该敌人的伤害时会丢弃所有非受伤的牌。如果受伤，单位将被摧毁。[/i]\n\n{zh-cn}[00ff00]瘫痪[-][i] - 玩家在受到该敌人的伤害时会丢弃所有非受伤的牌。如果受伤，单位将被摧毁。[/i]\n\n{ko}[00ff00]마비[-][i] - 플레이어가 이 공격으로 한 장 이상의 부상을 받으면, 즉시 손에서 부상을 제외한 모든 카드를 버림. 부상을 받은 유닛은 게임에서 제거됨.[/i]\n\n{es}[00ff00]PARALYSE[-][i] - El jugador descarta todas las cartas no heridas al recibir una herida de este enemigo. Las unidades son destruidas si reciben una herida.[/i]\n\n{fr}[00ff00]PARALYSE[-][i] - Le joueur défausse toutes les cartes non blessées lorsqu'il est blessé par cet ennemi. Les unités sont détruites si elles subissent une blessure.[/i]\n\n{pt-br}[00ff00]PARALISIA[-][i] - O jogador descarta todas as cartas não feridas ao receber um ferimento desse inimigo. As unidades são destruídas se receberem um ferimento.[/i]\n\n{de}[00ff00]PARALYSE[-][i] - Der Spieler wirft alle Karten ab, die nicht verwundet sind, wenn er eine Verwundung durch diesen Feind erleidet. Einheiten werden zerstört, wenn sie eine Verwundung erleiden.[/i]\n\n"}) end
				--assassination
				if (monsterData~=nil and monsterData.assassination~=nil) or (perkData~=nil and perkData.assassination~=nil) then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]ASSASSINATION[-][i] - This enemy's attack damage can only be assigned to the player.[/i]\n\n{it}[00ff00]ASSASSINIO[-][i] - I danni di questo attacco possono essere assegnati solo al giocatore.[/i]\n\n{ru}[00ff00]НАЕМНЫЙ УБИЙЦА[-][i] - Урон от атаки врага не может быть распределён на отряды. Если враг не заблокирован, урон получает только герой.[/i]\n\n{zh-tw}[00ff00]刺杀[-][i] - 该敌人的攻击伤害只能分配给玩家。[/i]\n\n{zh-cn}[00ff00]刺杀[-][i] - 该敌人的攻击伤害只能分配给玩家。[/i]\n\n{ko}[00ff00]암살[-][i] - 이 적의 대미지는 유닛에게 할당 불가.[/i]\n\n{es}[00ff00]ASESINATO[-][i] - El daño de ataque de este enemigo sólo puede ser asignado al jugador.[/i]\n\n{fr}[00ff00]ASSASSINATION[-][i] - Les dégâts d'attaque de cet ennemi ne peuvent être attribués qu'au joueur.[/i]\n\n{pt-br}[00ff00]ASSASSINATO[-][i] - O dano de ataque desse inimigo só pode ser atribuído ao jogador.[/i]\n\n{de}[00ff00]ASSASSINATION[-][i] - Der Angriffsschaden dieses Feindes kann nur dem Spieler zugewiesen werden.[/i]\n\n"}) end
				if summonState~="summoned" then
					--armour
					local bonus=0
					if perkData~=nil and perkData.armour~=nil then bonus=perkData.armour end
					if monsterData~=nil and monsterData.armour~=nil and monsterData.elusive==nil then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]ARMOR: [-]{it}[00ff00]ARMATURA: [-]{ru}[00ff00]БРОНЯ: [-]{zh-tw}[00ff00]护甲：[-]{zh-cn}[00ff00]护甲：[-]{ko}[00ff00]방어구: [-]{es}[00ff00]ARMADURA: [-]{fr}[00ff00]ARMURE : [-]{pt-br}[00ff00] ARMADURA: [-]{de}[00ff00]RÜSTUNG: [-]", tostring(monsterData.armour+bonus), "\n\n"}) end
					if monsterData~=nil and monsterData.armour~=nil and monsterData.elusive~=nil then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]ARMOR: [-]{it}[00ff00]ARMATURA: [-]{ru}[00ff00]БРОНЯ: [-]{zh-tw}[00ff00]护甲：[-]{zh-cn}[00ff00]护甲：[-]{ko}[00ff00]방어구: [-]{es}[00ff00]ARMADURA: [-]{fr}[00ff00]ARMURE : [-]{pt-br}[00ff00] ARMADURA: [-]{de}[00ff00]RÜSTUNG: [-]", tostring(monsterData.armour+bonus), "[7b7b7b]/", tostring((monsterData.armour*2)+bonus), "[-]\n\n"}) end
					--Elusive
					if monsterData~=nil and monsterData.elusive~=nil then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]ELUSIVE[-][i] - This enemy's higher Armor value is used until successfully Blocked.[/i]\n\n{it}[00ff00]ELUSIVO[-][i] - Usa il valore di Armatura più alto di questo nemico finché non viene Bloccato con successo.[/i]\n\n{ru}[00ff00]НЕУЛОВИМЫЙ[-][i] - Меньшее значение брони используется только в фазе ближнего боя и только если все атаки этого врага были успешно заблокированы.[/i]\n\n{zh-tw}[00ff00]盾逸 [-][i]-该敌人的较高护甲值会被使用，直到成功阻挡。[/i]\n\n{zh-cn}[00ff00]盾逸 [-][i]-该敌人的较高护甲值会被使用，直到成功阻挡。[/i]\n\n{ko}[00ff00]은밀함[-][i] - 이 공격을 성공적으로 방어하기 전 까지, 더 높은 방어구 수치를 적용.[/i]\n\n{es}[00ff00]ELUSIVO[-][i] - El valor de Armadura más alto de este enemigo se utiliza hasta que es Bloqueado con éxito.[/i]\n\n{fr}[00ff00]ELUSIVE[-][i] - La valeur d'armure la plus élevée de cet ennemi est utilisée jusqu'à ce qu'il soit bloqué avec succès.[/i]\n\n{pt-br}[00ff00]ELUSIVO[-][i] - O valor mais alto de Armadura desse inimigo é usado até que ele seja bloqueado com sucesso[/i]\n\n{de}[00ff00]ELUSIV[-][i] - Der höhere Rüstungswert dieses Gegners wird verwendet, bis er erfolgreich geblockt wird[/i]\n\n"}) end
					--defender
					if monsterData~=nil and monsterData.defend~=nil then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]DEFENDER[-][i] - The first enemy attacked by the player gets {it}[00ff00]DIFENSORE[-][i] - Il primo nemico attaccato dal giocatore ottiene {ru}[00ff00]ПРИКРЫТИЕ[-][i] - Первый враг, атакованный игроком, получает {zh-tw}[00ff00]守护[-][i] - 第一个被玩家攻击的敌人会被增加护甲。{zh-cn}[00ff00]守护[-][i] - 第一个被玩家攻击的敌人会被增加护甲。{ko}[00ff00]수비[-][i] - 플레이어가 처음 공격하는 적에게{es}[00ff00]DEFENSOR[-][i] - El primer enemigo atacado por el jugador obtiene {fr}[00ff00]DEFENDER[-][i] - Le premier ennemi attaqué par le joueur voit son armure augmentée {pt-br}[00ff00]DEFENSOR[-][i] - O primeiro inimigo atacado pelo jogador recebe {de}[00ff00]VERTEIDIGER[-][i] - Der erste vom Spieler angegriffene Feind erhält ", monsterData.defend, "{en} added to its armor.[/i]\n\n{it} Armatura aggiuntiva.[/i]\n\n{ru} к его броне.[/i]\n\n{zh-tw}增加其护甲。[/i]\n\n{zh-cn}增加其护甲。[/i]\n\n{ko}방어구를 추가.[/i]\n\n{es} se añade a su armadura.[/i]\n\n{fr}ajouté à son armure.[/i]\n\n{pt-br} adicionado à sua armadura.[/i]\n\n{de} zu seiner Rüstung hinzugefügt.[/i]\n\n"}) end
					--Printed, site/city and wall fortifications are separate sources; display only their combined effect.
					local printedFortified=monsterData~=nil and monsterData.fortified~=nil
					local grantedFortified=perkData~=nil and perkData.fortified~=nil
					local wallFortified=perkData~=nil and perkData.wallFortified~=nil
					local fortificationCount=(printedFortified and 1 or 0)+(grantedFortified and 1 or 0)+(wallFortified and 1 or 0)
					--Fortified
					if fortificationCount==1 and not wallFortified then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]FORTIFIED[-][i] - This enemy can't be attacked with Ranged attacks in the Range phase.[/i]\n\n{it}[00ff00]FORTIFICATO[-][i] - Questo nemico non può essere colpito da Attacchi a Distanza nella relativa fase.[/i]\n\n{ru}[00ff00]УКРЕПЛЕННЫЙ[-][i] - Во время фазы боя на расстоянии против врага можно играть только Осадные атаки.[/i]\n\n{zh-tw}[00ff00]城防[-][i] - 在远程攻击阶段，该敌人无法受到远程攻击。[/i]\n\n{zh-cn}[00ff00]城防[-][i] - 在远程攻击阶段，该敌人无法受到远程攻击。[/i]\n\n{ko}[00ff00]요새화[-][i] - 이 적을 원거리 단계에서 원거리 공격으로 공격할 수 없음.[/i]\n\n{es}[00ff00]FORTIFICADO[-][i] - Este enemigo no puede ser atacado con ataques a distancia en la fase de Alcance.[/i]\n\n{fr}[00ff00]FORTIFIÉ[-][i] - Cet ennemi ne peut pas être attaqué avec des attaques à distance lors de la phase de portée.[/i]\n\n{pt-br}[00ff00]FORTIFICADO[-][i] - Esse inimigo não pode ser atacado com ataques de longo alcance na fase de alcance[/i]\n\n{de}[00ff00]VERTEIDIGT[-][i] - Dieser Gegner kann in der Fernkampfphase nicht mit Fernkampfangriffen angegriffen werden.[/i]\n\n"}) end
					--double Fortified
					if fortificationCount>=2 then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]DOUBLE FORTIFIED[-][i] - This enemy can't be attacked with Ranged or Siege attacks in the Range phase.[/i]\n\n{it}[00ff00]DOPPIAMENTE FORTIFICATO[-][i] - Questo nemico non può essere colpito da Attacchi a Distanza o d'Assedio nella relativa fase.[/i]\n\n{ru}[00ff00]ДВАЖДЫ УКРЕПЛЕННЫЙ[-][i] - Враг не может быть атакован во время фазы боя на расстоянии.[/i]\n\n{zh-tw}[00ff00]双重城防[-][i] - 在远程攻击阶段不能使用远程攻击或攻城攻击攻击该敌人。[/i]\n\n{zh-cn}[00ff00]双重城防[-][i] - 在远程攻击阶段不能使用远程攻击或攻城攻击攻击该敌人。[/i]\n\n{ko}[00ff00]이중 요새화[-][i] - 이 적을 원거리 단계에서 원거리 공격이나 공성 공격으로 공격할 수 없음.[/i]\n\n{es}[00ff00]DOBLE FORTIFICADO[-][i] - Este enemigo no puede ser atacado con ataques a distancia o de asedio en la fase de alcance.[/i]\n\n{fr}[00ff00]DOUBLE FORTIFIÉ[-][i] - Cet ennemi ne peut pas être attaqué avec des attaques à distance ou de siège lors de la phase à distance.[/i]\n\n{pt-br}[00ff00]DUPLAMENTE FORTIFICADO[-][i] - Esse inimigo não pode ser atacado com ataques de longo alcance ou de cerco na fase de alcance[/i]\n\n{de}[00ff00]DOPPELT BEFESTIGT[-][i] - Dieser Feind kann in der Fernkampfphase nicht mit Fernkampf- oder Belagerungsangriffen angegriffen werden[/i]\n\n"}) end
					--Wall Fortified
					if fortificationCount==1 and wallFortified then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]WALL FORTIFIED[-][i] - This enemy can't be attacked with Ranged attacks in the Range phase.[/i]\n\n{it}[00ff00]FORTIFICATO DA MURA[-][i] - Questo nemico non può essere colpito da Attacchi a Distanza nella relativa fase.[/i]\n\n{ru}[00ff00]УКРЕПЛЕННЫЙ ЗА СТЕНОЙ[-][i] - Во время фазы боя на расстоянии против врага можно играть только Осадные атаки.[/i]\n\n{zh-tw}[00ff00]城防[-][i] - 在远程攻击阶段，该敌人无法受到远程攻击。[/i]\n\n{zh-cn}[00ff00]城防[-][i] - 在远程攻击阶段，该敌人无法受到远程攻击。[/i]\n\n{ko}[00ff00]벽 요새화[-][i] - 이 적을 원거리 단계에서 원거리 공격으로 공격할 수 없음.[/i]\n\n{es}[00ff00]PARED FORTIFICADA[-][i] - Este enemigo no puede ser atacado con ataques a distancia en la fase de Alcance.[/i]\n\n{fr}[00ff00]FORTIFIÉ PAR UN MUR[-][i] - Cet ennemi ne peut pas être attaqué avec des attaques à distance lors de la phase de portée.[/i]\n\n{pt-br}[00ff00]PAREDE FORTIFICADA[-][i] - Esse inimigo não pode ser atacado com ataques de longo alcance na fase de alcance[/i]\n\n{de}[00ff00]DURCH MAUER BEFESTIGT[-][i] - Dieser Gegner kann in der Fernkampfphase nicht mit Fernkampfangriffen angegriffen werden.[/i]\n\n"}) end
					--Unfortified
					if monsterData~=nil and monsterData.unfortified~=nil then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]UN-FORTIFIED[-][i] - This enemy ignores site fortifications, and can be attacked with Range and Siege attacks.[/i]\n\n{it}[00ff00]NON FORTIFICATO[-][i] - Questo nemico ignora le fortificazioni del sito e può subire Attacchi a Distanza e d'Assedio.[/i]\n\n{ru}[00ff00]НЕУКРЕПЛЕННЫЙ[-][i] - Этот враг игнорирует все местные укрепления и может быть атакован с помощью Дальних и Осадных атак.[/i]\n\n{zh-tw}[00ff00]不设城防[-][i] - 该敌人无视地点城防，可以使用远程攻击和攻城攻击。[/i]\n\n{zh-cn}[00ff00]不设城防[-][i] - 该敌人无视地点城防，可以使用远程攻击和攻城攻击。[/i]\n\n{ko}[00ff00]무방비[-][i] - 이 적을 요새화를 무시하고 원거리 및 공성 공격으로 공격할 수 있음.[/i]\n\n{es}[00ff00]NO FORTIFICADO[-][i] - Este enemigo ignora las fortificaciones del sitio, y puede ser atacado con ataques de Alcance y Asedio.[/i]\n\n{fr}[00ff00]NON FORTIFIE[-][i] - Cet ennemi ignore les fortifications du site et peut être attaqué avec des attaques à distance et de siège.[/i]\n\n{pt-br}[00ff00]NÃO FORTIFICADO[-][i] - Esse inimigo ignora as fortificações do local e pode ser atacado com ataques de longo alcance e de cerco.[/i]\n\n{de}[00ff00]UNVERBESSERT[-][i] - Dieser Feind ignoriert Standortbefestigungen und kann mit Fernkampf- und Belagerungsangriffen angegriffen werden.[/i]\n\n"}) end
					--physical resistance
					if monsterData~=nil and monsterData.pResist~=nil then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]PHYSICAL RESISTANCE[-][i] - Physical attacks are halved against this enemy.[/i]\n\n{it}[00ff00]RESISTENZA FISICA[-][i] - Gli attacchi Fisici contro questo nemico sono dimezzati.[/i]\n\n{ru}[00ff00]ФИЗИЧЕСКОЕ СОПРОТИВЛЕНИЕ[-][i] - Значения Физических атак делятся на 2, с округлением вниз[/i]\n\n{zh-tw}[00ff00]物理抗性[-][i] - 对该敌人的物理攻击减半。[/i]\n\n{zh-cn}[00ff00]物理抗性[-][i] - 对该敌人的物理攻击减半。[/i]\n\n{ko}[00ff00]물리 저항[-][i] - 모든 물리 공격이 반감됨.[/i]\n\n{es}[00ff00]RESISTENCIA FÍSICA[-][i] - Los ataques físicos se reducen a la mitad contra este enemigo.[/i]\n\n{fr}[00ff00]RÉSISTANCE PHYSIQUE[-][i] - Les attaques physiques sont réduites de moitié contre cet ennemi.[/i]\n\n{pt-br}[00ff00]RESISTÊNCIA FÍSICA[-][i] - Os ataques físicos são reduzidos à metade contra esse inimigo.[/i]\n\n{de}[00ff00]PHYSISCHE RESISTENZ[-][i] - Physische Angriffe werden gegen diesen Feind halbiert.[/i]\n\n"}) end
					--fire resistance
					if monsterData~=nil and monsterData.fResist~=nil and monsterData.iResist==nil then monsterDescription=joinLang({monsterDescription, "{en}[ff0000]FIRE RESISTANCE[-][i] - Fire attacks are halved against this enemy. This enemy can't be targeted by Unit abilities powered by Red Mana, nor from non-attack effects of Red cards.[/i]\n\n{it}[ff0000]RESISTENZA AL FUOCO[-][i] - Gli attacchi di Fuoco sono dimezzati. Questo nemico non può essere bersaglio di abilità delle Unità alimentate da mana Rosso né di effetti non di attacco di carte Rosse.[/i]\n\n{ru}[ff0000]СОПРОТИВЛЕНИЕ ОГНЮ[-][i] - Значения Огненных атак делятся на 2, с округлением вниз. Этот отряд игнорирует все эффекты карт и способности отрядов, сыгранные за красную ману (кроме эффектов Атак).[/i]\n\n{zh-tw}[ff0000]火焰抗性[-][i] - 对该敌人的火焰攻击减半。该敌人无法成为由红色法力驱动的单位能力的目标，也无法成为红色卡牌的非攻击效果的目标。[/i]\n\n{zh-cn}[ff0000]火焰抗性[-][i] - 对该敌人的火焰攻击减半。该敌人无法成为由红色法力驱动的单位能力的目标，也无法成为红色卡牌的非攻击效果的目标。[/i]\n\n{ko}[ff0000]불 저항[-][i] - 모든 불 공격이 반감됨. 이 적은 적색 카드나 적색 마나로 강화한 유닛의 (공격이 아닌) 특수 효과를 무시함.[/i]\n\n{es}[ff0000]RESISTENCIA AL FUEGO[-][i] - Los ataques de fuego se reducen a la mitad contra este enemigo. Este enemigo no puede ser objetivo de habilidades de Unidad potenciadas con Maná Rojo, ni de efectos de no-ataque de cartas Rojas.[/i]\n\n{fr}[ff0000]RÉSISTANCE AU FEU[-][i] - Les attaques de feu sont réduites de moitié contre cet ennemi. Cet ennemi ne peut pas être ciblé par des capacités d'unité alimentées par du mana rouge, ni par des effets de cartes rouges qui n'attaquent pas.[/i]\n\n{pt-br}[ff0000]RESISTÊNCIA AO FOGO[-][i] - Os ataques de fogo são reduzidos à metade contra esse inimigo. Esse inimigo não pode ser alvo de habilidades de unidade alimentadas por Mana vermelha nem de efeitos de cartas vermelhas que não sejam de ataque.[/i]\n\n{de}[ff0000]FEUERWIDERSTAND[-][i] - Feuerangriffe werden gegen diesen Feind halbiert. Dieser Feind kann weder von Einheitenfähigkeiten, die durch rotes Mana angetrieben werden, noch von Nicht-Angriffseffekten roter Karten angegriffen werden.[/i]\n\n"}) end
					--ice resistance
					if monsterData~=nil and monsterData.iResist~=nil and monsterData.fResist==nil then monsterDescription=joinLang({monsterDescription, "{en}[5a5aff]ICE RESISTANCE[-][i] - Ice attacks are halved against this enemy. This enemy can't be targeted by Unit abilities powered by Blue Mana, nor from non-attack effects of Blue cards.[/i]\n\n{it}[5a5aff]RESISTENZA AL GHIACCIO[-][i] - Gli attacchi di Ghiaccio sono dimezzati. Questo nemico non può essere bersaglio di abilità delle Unità alimentate da mana Blu né di effetti non di attacco di carte Blu.[/i]\n\n{ru}[5a5aff]СОПРОТИВЛЕНИЕ ЛЬДУ[-][i] - Значения Ледяных атак делятся на 2, с округлением вниз. Этот отряд игнорирует все эффекты карт и способности отрядов, сыгранные за синюю ману (кроме эффектов Атак).[/i]\n\n{zh-tw}[5a5aff]寒冰抗性[-][i] - 此敌人受到的寒冰攻击减半。该敌人不能成为由蓝色法力驱动的单位异能的目标，也不能成为蓝色卡牌非攻击效果的目标。[/i]\n\n{zh-cn}[5a5aff]寒冰抗性[-][i] - 此敌人受到的寒冰攻击减半。该敌人不能成为由蓝色法力驱动的单位异能的目标，也不能成为蓝色卡牌非攻击效果的目标。[/i]\n\n{ko}[5a5aff]얼음 저항[-][i] - 모든 얼음 공격이 반감됨. 이 적은 청색 카드나 총색 마나로 강화한 유닛의 (공격이 아닌) 특수 효과를 무시함.[/i]\n\n{es}[5a5aff]RESISTENCIA AL HIELO[-][i] - Los ataques de hielo se reducen a la mitad contra este enemigo. Este enemigo no puede ser objetivo de habilidades de Unidad potenciadas con Maná Azul, ni de efectos de no-ataque de cartas Azules.[/i]\n\n{fr}[5a5aff]RÉSISTANCE À LA GLACE[-][i] - Les attaques de glace sont réduites de moitié contre cet ennemi. Cet ennemi ne peut pas être ciblé par les capacités d'unité alimentées par du mana bleu, ni par les effets non offensifs des cartes bleues.[/i]\n\n{pt-br}[5a5aff]RESISTÊNCIA AO GELO[-][i] - Os ataques de gelo são reduzidos à metade contra esse inimigo. Esse inimigo não pode ser alvo de habilidades de Unidade alimentadas por Mana Azul nem de efeitos de cartas Azuis que não sejam de ataque.[/i]\n\n{de}[5a5aff]EISWIDERSTAND[-][i] - Eisangriffe werden gegen diesen Feind halbiert. Dieser Feind kann weder von Einheitenfähigkeiten, die durch blaues Mana angetrieben werden, noch von Nicht-Angriffseffekten blauer Karten angegriffen werden.[/i]\n\n"}) end
					--cold fire resistance
					if monsterData~=nil and monsterData.iResist~=nil and monsterData.fResist~=nil then monsterDescription=joinLang({monsterDescription, "{en}[ff00fe]COLD FIRE RESISTANCE[-][i] - Fire, Ice and Cold Fire attacks are halved against this enemy. This enemy can't be targeted by Unit abilities powered by Red or Blue Mana, nor from non-attack effects of Red or Blue cards.[/i]\n\n{it}[ff00fe]RESISTENZA AL FUOCO FREDDO[-][i] - Gli attacchi di Fuoco, Ghiaccio e Fuoco Freddo sono dimezzati. Questo nemico non può essere bersaglio di abilità delle Unità alimentate da mana Rosso o Blu né di effetti non di attacco di carte Rosse o Blu.[/i]\n\n{ru}[ff00fe]СОПРОТИВЛЕНИЕ ОГНЮ И ЛЬДУ[-][i] - Значения Огненных, Ледяных и Огненно-ледяных атак делятся на 2, с округлением вниз. Этот отряд игнорирует все эффекты карт и способности отрядов, сыгранные за красную или синюю ману (кроме эффектов Атак).[/i]\n\n{zh-tw}[ff00fe]冰火抗性[-][i] - 此敌人受到的火、冰和冰火攻击减半。该敌人不能成为由红色或蓝色法力驱动的单位能力的目标，也不能成为红色或蓝色卡牌的非攻击效果的目标。[/i]\n\n{zh-cn}[ff00fe]冰火抗性[-][i] - 此敌人受到的火、冰和冰火攻击减半。该敌人不能成为由红色或蓝色法力驱动的单位能力的目标，也不能成为红色或蓝色卡牌的非攻击效果的目标。[/i]\n\n{ko}[ff00fe]차가운불 저항[-][i] - 모든 불, 얼음, 차가운 불 공격이 반감됨. 이 적은 청,적색 카드나 청,적색 마나로 강화한 유닛의 (공격이 아닌) 특수 효과를 무시함..[/i]\n\n{es}[ff00fe]RESISTENCIA AL FUEGO FRÍO[-][i] - Los ataques de Fuego, Hielo y Fuego Frío se reducen a la mitad contra este enemigo. Este enemigo no puede ser objetivo de habilidades de Unidad potenciadas con Maná Rojo o Azul, ni de efectos de no-ataque de cartas Rojas o Azules.[/i]\n\n{fr}[ff00fe]RÉSISTANCE AU FEU FROID[-][i] - Les attaques de Feu, de Glace et de Feu froid sont réduites de moitié contre cet ennemi. Cet ennemi ne peut pas être ciblé par des capacités d'unité alimentées par du mana rouge ou bleu, ni par des effets non offensifs de cartes rouges ou bleues.[/i]\n\n{pt-br}[ff00fe]RESISTÊNCIA A FOGO FRIO[-][i] - Os ataques de Fogo, Gelo e Fogo Frio são reduzidos à metade contra esse inimigo. Esse inimigo não pode ser alvo de habilidades de unidade alimentadas por Mana vermelha ou azul, nem de efeitos que não sejam de ataque de cartas vermelhas ou azuis.[/i]\n\n{de}[ff00fe]KALTE FEUERWIDERSTAND[-][i] - Feuer-, Eis- und Kältefeuer-Angriffe werden gegen diesen Feind halbiert. Dieser Feind kann weder von Einheitenfähigkeiten, die durch rotes oder blaues Mana angetrieben werden, noch von Nicht-Angriffseffekten roter oder blauer Karten angegriffen werden.[/i]\n\n"}) end
					--arcane immunity
					if (monsterData~=nil and monsterData.arcaneImmunity~=nil) or (perkData~=nil and perkData.arcaneImmunity~=nil) then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]ARCANE IMMUNITY[-][i] - This enemy can't be targeted by non-Attack or non-Block effects from any source. Effects that directly affect an enemy's attack(s) still apply.[/i]\n\n{it}[00ff00]IMMUNITÀ ARCANA[-][i] - Questo nemico non può essere bersaglio di effetti diversi da Attacco o Blocco, da qualsiasi fonte. Gli effetti che modificano direttamente i suoi attacchi si applicano comunque.[/i]\n\n{ru}[00ff00]ЗАЩИТА ОТ МАГИИ[-][i] - На врага не влияют никакие эффекты, кроме атак и блоков. Эффекты, действующие напрямую на атаку этого врага, по-прежнему можно использовать.[/i]\n\n{zh-tw}[00ff00]魔法免疫[-][i] - 该敌人无法成为任何来源的非攻击或非阻断效果的目标。直接影响敌人攻击的效果仍然适用。[/i]\n\n{zh-cn}[00ff00]魔法免疫[-][i] - 该敌人无法成为任何来源的非攻击或非阻断效果的目标。直接影响敌人攻击的效果仍然适用。[/i]\n\n{ko}[00ff00]마법 면역[-][i] - 이 적은 공격, 방어를 제외한 그 어떠한 특수 효과를 무시함. 적의 공격에 직접 영향을 주는 효과는 여전히 적용.[/i]\n\n{es}[00ff00]INMUNIDAD ARCANA[-][i] - Este enemigo no puede ser objetivo de efectos que no sean de Ataque o Bloqueo de ninguna fuente. Los efectos que afectan directamente a los ataques de un enemigo se siguen aplicando.[/i]\n\n{fr}[00ff00]IMMUNITÉ DE L'ARCANE[-][i] - Cet ennemi ne peut pas être ciblé par des effets autres qu'une attaque ou un blocage, quelle qu'en soit la source. Les effets qui affectent directement les attaques de l'ennemi s'appliquent toujours.[/i]\n\n{pt-br}[00ff00]IMUNIDADE ARCANA[-][i] - Esse inimigo não pode ser alvo de efeitos que não sejam de ataque ou de bloqueio de nenhuma fonte. Os efeitos que afetam diretamente o(s) ataque(s) de um inimigo ainda se aplicam.[/i]\n\n{de}[00ff00]ARKANE IMMUNITÄT[-][i] - Dieser Feind kann nicht durch Nicht-Angriffs- oder Nicht-Block-Effekte aus irgendeiner Quelle angegriffen werden. Effekte, die sich direkt auf die Attacke(n) des Feindes auswirken, gelten weiterhin.[/i]\n\n"}) end
					--reward
					local factionTranslate=MONSTER_FACTION_TRANSLATE
					local used=false
					local rewardLabel="{en}[00ff00]FACTION REWARD:[-] {it}[00ff00]RICOMPENSA DI FAZIONE:[-] {ru}[00ff00]НАГРАДЫ ФРАКЦИИ:[-] {zh-tw}[00ff00]派系奖励：[-] {zh-cn}[00ff00]派系奖励：[-] {ko}[00ff00]세력 보상:[-] {es}[00ff00]RECOMPENSA DE FACCIÓN:[-] {fr}[00ff00]RÉCOMPENSE DE FACTION:[-] {pt-br}[00ff00]RECOMPENSA DE FAÇÃO:[-] {de}[00ff00]FRAKTIONSBELOHNUNG:[-] "
					local printed=monsterData
					if printed~=nil and printed.pugType~="yellow" and type(printed.reward)=="number" and printed.reward>0 and factionRewardUsesJustFame(printed.faction)~=true then
						local faction=factionTranslate[printed.faction]
						if faction~=nil then monsterDescription=joinLang({monsterDescription,rewardLabel,faction}) used=true end
					end
					local perks=perkData
					if perks~=nil and type(perks.reward)=="number" and perks.reward>0 and factionRewardUsesJustFame(perks.faction)~=true then
						local faction=factionTranslate[perks.faction]
						if faction~=nil then
							if used==true then monsterDescription=joinLang({monsterDescription,"\n"}) end
							monsterDescription=joinLang({monsterDescription,rewardLabel,faction})
							used=true
						end
					end
					if used==true then monsterDescription=joinLang({monsterDescription,"\n\n"}) end
					--fame: each faction independently uses +1 Fame when its own reward pile has been removed.
					local rewardPug,rewardPerk=monsterFactionRewardFameFallback(guid)
					local reward=rewardPug+rewardPerk
					local bonus=0
					if perkData~=nil and perkData.fame~=nil then bonus=perkData.fame end
					if monsterData~=nil and monsterData.fame~=nil and monsterData.fame>0 then monsterDescription=joinLang({monsterDescription, "{en}[00ff00]FAME: [-]{it}[00ff00]FAMA: [-]{ru}[00ff00]СЛАВА: [-]{zh-tw}[00ff00]名望：[-]{zh-cn}[00ff00]名望：[-]{ko}[00ff00]명성: [-]{es}[00ff00]FAMA: [-]{fr}[00ff00]FAME : [-]{pt-br}[00ff00]FAMA: [-]{de}[00ff00]RUHM: [-]", tostring(monsterData.fame+reward+bonus)}) end
					if perkData~=nil and perkData.dragonGround==true then
						local headName=apocalypseDragonGroundHeadNameForGUID(guid)
						if headName=="Control" then monsterDescription=joinLang({monsterDescription,"{en}\n[00ff00]CONTROL HEAD[-] - This head may never be attacked.{it}\n[00ff00]TESTA CONTROLLO[-] - Questa testa non può mai essere attaccata.{ru}\n[00ff00]ГОЛОВА КОНТРОЛЯ[-] - Эту голову нельзя атаковать.{zh-tw}\n[00ff00]控制龍首[-] - 此龍首永遠不能被攻擊。{zh-cn}\n[00ff00]控制龙首[-] - 此龙首永远不能被攻击。{ko}\n[00ff00]통제 머리[-] - 이 머리는 공격할 수 없습니다.{es}\n[00ff00]CABEZA DE CONTROL[-] - Esta cabeza nunca puede ser atacada.{fr}\n[00ff00]TÊTE DE CONTRÔLE[-] - Cette tête ne peut jamais être attaquée.{pt-br}\n[00ff00]CABEÇA DE CONTROLE[-] - Esta cabeça nunca pode ser atacada.{de}\n[00ff00]KONTROLLKOPF[-] - Dieser Kopf kann niemals angegriffen werden."}) end
					end
				end
			end
			hover_object.setDescription(monsterDescription)
		end
end

-- Fame/Reputation accounting wraps these UI entry points explicitly rather than replacing globals by require order.
function mainUIUpdate(...)
	return fameReputationMainUIUpdate(...)
end

function valueAdjust(player, mouseButton, id)
	return fameReputationValueAdjust(player, mouseButton, id)
end

-- Public UI callback ownership: publish protected TTS/XML entry points from the module that implements them.
publishPublicUICallbacks({
	autoflip=autoflip,
	buttonClicked=buttonClicked,
	cameraControl=cameraControl,
	cameraControlFollowEnemy=cameraControlFollowEnemy,
	cameraControlTopDown=cameraControlTopDown,
	closeSplash=closeSplash,
	lowerTable=lowerTable,
	monsterImageSwap=monsterImageSwap,
	openBugReportPanel=openBugReportPanel,
	resourceTracker=resourceTracker,
	setBugReportComment=setBugReportComment,
	valueAdjust=valueAdjust,
	ButtonClickDown=ButtonClickDown,
	ButtonClickDownOverkill=ButtonClickDownOverkill,
	ButtonClickUp=ButtonClickUp,
	ButtonClickUpOverkill=ButtonClickUpOverkill,
	changeMatImage=changeMatImage,
	changePositionColor=changePositionColor,
	nightTint=nightTint
})
