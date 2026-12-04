-- Turn, round, tactic and final-turn runtime.

local dropoutMatImage="https://steamusercontent-a.akamaihd.net/ugc/9970617178500111609/C9D8D7517B7FAF114F10D8195AC38269F0504E37/"
local bannerGUIDs={"596cfa", "986216", "0b5b32", "e48e44", GUID.card.bannerOfCommandToken, "8e4b92", "75a627"}
local claimNightTactic6StoredCards

--Player seat colors only change during setup/load or when a player uses the color controls.
--Keep physical tinting out of mainUIUpdate so ordinary card play never recolors unchanged objects.
local function setDropoutMatImage(playerData, droppingOut)
	if playerData==nil or playerData.playerBoardGUID==nil then return end
	local board=getObjectFromGUID(playerData.playerBoardGUID)
	if board==nil then return end
	if droppingOut==true then
		local custom=board.getCustomObject()
		if playerData.preDropoutMatImage==nil and custom~=nil and custom.image~=nil then playerData.preDropoutMatImage=custom.image end
		board.setCustomObject({image=dropoutMatImage})
	elseif playerData.preDropoutMatImage~=nil then
		board.setCustomObject({image=playerData.preDropoutMatImage})
		playerData.preDropoutMatImage=nil
	else
		return
	end
	board.reload()
end

function togglePlayerDropoutRequest(player, mouseButton, id)
	if mouseButton~="-1" then return end
	local barGUID=id:sub(1,6)
	local playerIndex=nil
	local playerData=nil
	for position, testGUID in pairs(colorBand) do
		if testGUID==barGUID then
			for a, details in pairs(turnOrder) do
				if details.seatPos==position and details.mage~=gStates.positionMageKnight[5] then playerIndex=a playerData=details break end
			end
			break
		end
	end
	if playerData==nil or legalPlayerCheck(player.color, playerData.seatPos, "NoDummyException")~=true then return end
	if dropoutCoopLocked()==true then
		broadcastToAll("{en}Players cannot drop out while a cooperative assault or defense is being resolved.{it}Non puoi ritirarti mentre si risolve un assalto o una difesa cooperativa.{ru}Игроки не могут выйти из игры, пока разрешается совместный штурм или защита.{zh-tw}合作攻城或防禦結算期間，玩家不能退出。{zh-cn}合作攻城或防御结算期间，玩家不能退出。{ko}협동 공격 또는 방어를 해결하는 동안에는 플레이어가 이탈할 수 없습니다.{es}Los jugadores no pueden abandonar mientras se resuelve un asalto o defensa cooperativos.{fr}Les joueurs ne peuvent pas abandonner pendant la résolution d’un assaut ou d’une défense coopératifs.{pt-br}Os jogadores não podem sair enquanto um assalto ou defesa cooperativos estiverem sendo resolvidos.{de}Spieler können während der Abwicklung eines kooperativen Angriffs oder einer kooperativen Verteidigung nicht aussteigen.", positionToColor(playerIndex))
		applyColorBarButtons()
		return
	end
	if gStates.firstStarted==true and playerIndex==gStates.turnNumber then
		broadcastToAll("{en}You cannot drop out during your own turn.{it}Non puoi ritirarti durante il tuo turno.{ru}Нельзя выйти из игры во время собственного хода.{zh-tw}你不能在自己的回合中退出。{zh-cn}你不能在自己的回合中退出。{ko}자신의 턴에는 이탈할 수 없습니다.{es}No puedes abandonar durante tu propio turno.{fr}Vous ne pouvez pas abandonner pendant votre propre tour.{pt-br}Você não pode sair durante o seu próprio turno.{de}Du kannst während deines eigenen Zuges nicht aussteigen.", positionToColor(playerIndex))
		applyColorBarButtons()
		return
	end
	if playerData.dropoutState=="dropped" then return end
	if playerData.dropoutState=="pending" then
		playerData.dropoutState=nil
		setDropoutMatImage(playerData,false)
		if gStates.firstStarted==true then mirrorSourceUpdate("player dropout cancelled") end
		broadcastToAll(joinLang({translateWord[playerData.mage], "{en} cancelled dropping out.{it} ha annullato il ritiro.{ru} отменил выход из игры.{zh-tw} 取消了退出遊戲。{zh-cn} 取消了退出游戏。{ko} 게임 나가기를 취소했습니다.{es} canceló su abandono de la partida.{fr} a annulé son départ de la partie.{pt-br} cancelou a saída do jogo.{de} hat das Verlassen des Spiels abgebrochen."}), positionToColor(playerIndex))
	else
		--Never allow dropouts to reduce the game below two active Mage Knights.
		if activeMageKnightCount()<3 then
			broadcastToAll("{en}At least two Mage Knights must remain in the game.{it}Devono rimanere almeno due Mage Knight in partita.{ru}В игре должны остаться как минимум два Рыцаря-мага.{zh-tw}遊戲中至少必須保留兩名魔法騎士。{zh-cn}游戏中至少必须保留两名魔法骑士。{ko}게임에는 최소 두 명의 마법 기사가 남아 있어야 합니다.{es}Deben permanecer al menos dos Caballeros Mago en la partida.{fr}Au moins deux Chevaliers-Mages doivent rester dans la partie.{pt-br}Pelo menos dois Cavaleiros-Magos devem permanecer na partida.{de}Mindestens zwei Magieritter müssen im Spiel bleiben.", positionToColor(playerIndex))
			applyColorBarButtons()
			return
		end
		playerData.dropoutState="pending"
		setDropoutMatImage(playerData,true)
		if gStates.firstStarted==true then mirrorSourceUpdate("player dropout requested") end
		broadcastToAll(joinLang({translateWord[playerData.mage], "{en} will drop out when turn order next advances. Press Undo Drop Out before then to cancel.{it} si ritirerà al prossimo avanzamento dell'ordine dei turni. Premi Annulla Ritiro prima di allora per annullare.{ru} выйдет из игры при следующем переходе хода. До этого можно отменить выход.{zh-tw} 將在下一次推進回合順序時退出遊戲；在此之前可按撤銷退出。{zh-cn} 将在下一次推进回合顺序时退出游戏；在此之前可按撤销退出。{ko} 다음 차례 진행 시 게임에서 나갑니다. 그 전까지 나가기 취소를 누를 수 있습니다.{es} abandonará la partida cuando avance el orden de turno. Puede deshacerlo antes de entonces.{fr} quittera la partie au prochain changement de tour. Vous pouvez annuler avant cela.{pt-br} sairá do jogo quando a ordem de turno avançar. Você pode desfazer antes disso.{de} verlässt das Spiel beim nächsten Zugwechsel. Bis dahin kann der Austritt rückgängig gemacht werden."}), positionToColor(playerIndex))
	end
	applyColorBarButtons()
end


-- Capture the original missing-token state before turn order or physical objects move.
-- This is diagnostic-only: never fabricate a replacement or change turn ordering.
local function turnOrderTokenMissingSnapshot(missingIndex,missingGUID)
	local function objectPosition(obj)
		if obj==nil then return "?" end
		local pos=obj.getPosition()
		if pos==nil then return "?" end
		return string.format("(%.2f, %.2f, %.2f)",tonumber(pos.x or pos[1]) or 0,
			tonumber(pos.y or pos[2]) or 0,tonumber(pos.z or pos[3]) or 0)
	end
	local function objectStatus(guid)
		if type(guid)~="string" or guid=="" then return "GUID not assigned" end
		local obj=getObjectFromGUID(guid)
		if obj==nil then return "NOT FOUND" end
		return "FOUND type="..tostring(obj.type).." position="..objectPosition(obj)
			.." resting="..tostring(obj.resting)
	end
	local state=gStates or {}
	local entries={
		"Missing token index="..tostring(missingIndex).." expected GUID="..tostring(missingGUID),
		"Scenario="..tostring(state.gameScenario).." round="..tostring(state.currentRound)
			.." turn="..tostring(state.turnNumber).." realTurn="..tostring(state.realTurn),
		"tacticShown="..tostring(state.tacticShown).." dayRound="..tostring(state.dayRound)
			.." firstStarted="..tostring(state.firstStarted).." endRoundCalled="..tostring(state.endRoundCalled),
		"playerCount="..tostring(state.playerCount).." coop="..tostring(state.coop),
		"Expected object at failure: "..objectStatus(missingGUID),
		"Saved turnOrder entries (index, seat, mage, tactic, GUID, lookup):"
	}
	for index,details in ipairs(turnOrder or {}) do
		local guid=details~=nil and details.turnOrderTokenGUID or nil
		entries[#entries+1]=tostring(index)..": seat="..tostring(details and details.seatPos)
			.." mage="..tostring(details and details.mage)
			.." tactic="..tostring(details and details.tactic)
			.." guid="..tostring(guid).." "..objectStatus(guid)
	end
	local zone=type(turnOrderArea)=="string" and getObjectFromGUID(turnOrderArea) or nil
	if zone==nil then
		entries[#entries+1]="Turn-order zone "..tostring(turnOrderArea).." NOT FOUND"
	else
		local candidates={}
		for _,obj in ipairs(zone.getObjects()) do
			candidates[#candidates+1]=tostring(obj.guid).." type="..tostring(obj.type)
				.." position="..objectPosition(obj)
		end
		table.sort(candidates)
		entries[#entries+1]="Turn-order zone GUID="..tostring(turnOrderArea)
			.." objects="..tostring(#candidates)
		for index=1,math.min(#candidates,24) do
			entries[#entries+1]="Zone object: "..candidates[index]
		end
		if #candidates>24 then entries[#entries+1]="Additional zone objects omitted: "..tostring(#candidates-24) end
	end
	return table.concat(entries,"\n")
end

local function reportTurnOrderTokenMissing(index,guid)
	local ok,snapshot=pcall(turnOrderTokenMissingSnapshot,index,guid)
	if not ok then snapshot="Initial diagnostic snapshot failed: "..tostring(snapshot) end
	local summary="Missing turn-order token index="..tostring(index).." GUID="..tostring(guid)
	log("TURN ORDER TOKEN DIAGNOSTIC: "..summary)
	-- TTS can temporarily reinstantiate an object. Recheck without mutating the
	-- saved GUID so the report can distinguish transient lookup from loss.
	safeWaitFrames("Turn",function()
		local verified,detail=pcall(function()
			local obj=type(guid)=="string" and getObjectFromGUID(guid) or nil
			local found=obj~=nil
			local result=found and "REAPPEARED" or "STILL MISSING"
			local position=""
			if found then
				local p=obj.getPosition()
				position=" position="..tostring(p)
			end
			return "After 2 frames: "..result..position
		end)
		if not verified then detail="Two-frame lookup failed: "..tostring(detail) end
		reportAutomaticLuaDiagnostic("tacticToggle.turnOrderSort",summary,
			tostring(snapshot).."\n"..tostring(detail))
	end,2)
end

--Tactic Showing and Hiding
function tacticToggle()
	--rearanges the turn order tokens
	local function turnOrderSort()
		for a=1, #turnOrder, 1 do
			local details=turnOrder[a]
			local tokenGUID=details~=nil and details.turnOrderTokenGUID or nil
			local token=tokenGUID~=nil and getObjectFromGUID(tokenGUID) or nil
			if token~=nil then
				local target={-1.90, 1.2, -18.00-(1.4*a)}
				if protectedTurnOrderTokenScriptMove~=nil then protectedTurnOrderTokenScriptMove(token,target,"tactic sort") end
				token.unlock()
				token.setPositionSmooth(target,false,false)
			else
				-- Keep normal tactic selection moving, but send enough state to the
				-- bug-report Sheet to investigate why a protected token was unavailable.
				local who=details~=nil and (details.mage or details.seatPos) or a
				broadcastToAll("Missing turn-order token for "..tostring(who).."; continuing tactic selection.",warningColor)
				reportTurnOrderTokenMissing(a,tokenGUID)
			end
		end
		if againstDragonPositionRoundOrderToken~=nil then againstDragonPositionRoundOrderToken() end
		if furyDragonPositionRoundOrderToken~=nil then furyDragonPositionRoundOrderToken() end
		if apocalypseIsHerePositionRoundOrderToken~=nil then apocalypseIsHerePositionRoundOrderToken() end
	end

	if againstDragonRoundStart~=nil then againstDragonRoundStart() end
	if furyDragonRoundStart~=nil then furyDragonRoundStart() end

	--Show all tactics available
	if gStates.tacticShown==true then
        if gStates.gameScenario=="The Council versus the Apocalypse" and gStates.currentRound==1 then
            for seatPos=1,4 do
                if gStates.positionMageKnight[seatPos]~="nobody" and councilApocalypseFactionAtSeat(seatPos)==nil then
                    broadcastToAll("{en}Before Round 1 Tactics, each Mage Knight must choose a faction using the button on their color bar.{it}Prima delle Tattiche, scegli una fazione dalla barra colore.{ru}До выбора тактик выберите фракцию на цветной панели.{zh-tw}第一輪戰術前，請用顏色欄選擇陣營。{zh-cn}第一轮战术前，请用颜色栏选择阵营。{ko}첫 라운드 전 색상 바에서 세력을 선택하세요.{es}Antes de elegir tácticas, selecciona una facción en tu barra de color.{fr}Avant les tactiques, choisissez votre camp sur votre barre de couleur.{pt-br}Antes das Táticas, escolha uma facção na barra de cores.{de}Vor den Taktikkarten die Fraktion auf der Farbleiste wählen.",warningColor)
                    break
                end
            end
        end
		broadcastToAll("{en}Turn order Re-Organised based on tactic card selection{it}Ordine dei turni riorganizzato in base alle Tattiche scelte{ru}Порядок хода игроков изменился в соответствии с выбранными Тактиками{zh-tw}玩家行动顺序基于战术卡的选择改变了{zh-cn}玩家行动顺序基于战术卡的选择改变了{ko}라운드 순서가 전략 카드에 따라 배치되었습니다{es}Orden de turnos reorganizado según la selección de la tarjeta de táctica{fr}Ordre de tour réorganisé en fonction de la sélection de la carte tactique{pt-br}Ordem de Turno re-organizada baseada nas seleções de táticas{de}Zugreihenfolge neu organisiert basierend auf der Auswahl der Taktikkarten", {1,1,0.5})
		turnOrderSort()
		safeWaitTime("Turn",function()
			local depth=-8
			if gStates.dayRound==true then depth=-4 end
			for a=1, 6, 1 do
				for _, obj in pairs(getObjectFromGUID(tacticZones[a]).getObjects()) do
					if isTacticCard(obj) then
						obj.lock()
						obj.setPosition({obj.getPosition()[1], depth, obj.getPosition()[3]})
						break
					end
				end
			end
		end, 0.5)--allow time for the smooth claim to pull the cards out of the zone
		setUIButtonEnabled("ScoreButtonReal",true)
		gStates.tacticShown=false
		if apocalypseIsHereRoundStart~=nil then apocalypseIsHereRoundStart() end
		refreshTactic4HandBonus(true)
		--Day Tactic 2's button cannot replace the central tactic UI while tactics are being chosen.
		--Refresh it now that tactic selection has fully closed.
		safeWaitFrames("Turn",function()
			dayTactic2ButtonActivate()
		end, 5)
		--The initial turn-order helper replaces the old 0934f2 F8 text. Once the first tactic
		--selection is complete, keep it hidden for the rest of the game (including save/reload).
		if gStates.turnOrderHelpDismissed~=true then
			gStates.turnOrderHelpDismissed=true
			refreshTurnOrderHelpVisibility()
		end
	else
		gStates.tacticSixState="notClaimed"
		gStates.tacticShown=true
		refreshTactic4HandBonus(false)
		broadcastToAll("{en}Start of a Round. Please select a tactic Card for the round.{it}Inizio di un round. Scegli una carta Tattica per questo round.{ru}Начало раунда. Пожалуйста, выберите Тактику на этот раунд из центра.{zh-tw}轮次开始了, 请选择本轮战术卡.{zh-cn}轮次开始了, 请选择本轮战术卡.{ko}라운드가 시작되었습니다. 전략 카드를 고르세요.{es}Inicio de una Ronda. Selecciona una carta de táctica para la Ronda.{fr}Début d'une Manche. Veuillez sélectionner une carte tactique pour le Rounde.{pt-br}Início de Rodada. Por favor selecione uma carta de Tática para a Rodada.{de}Beginn einer Runde. Bitte wählen Sie eine taktische Karte für die Runde", {1,1,0.5})
		local hide=0
		local show=6
		local depth=-8
		if gStates.dayRound==true then hide=6 show=0 depth=-4 end
		for a=1, 6, 1 do
			if getObjectFromGUID(tacticCard[a+hide])~=nil then
				getObjectFromGUID(tacticCard[a+hide]).setPosition({-16.50+(4*a), depth, 24.00})
				getObjectFromGUID(tacticCard[a+hide]).lock()
			end
			if getObjectFromGUID(tacticCard[a+show])~=nil then
				getObjectFromGUID(tacticCard[a+show]).unlock()
				getObjectFromGUID(tacticCard[a+show]).setRotation({0.00, 180, 0.00})
				getObjectFromGUID(tacticCard[a+show]).setPosition({-16.50+(4*a), 1.5, -14.00})
				getObjectFromGUID(tacticCard[a+show]).lock()
			end
		end
		-- Scoring now uses a separate display order, so the Score button stays usable
		-- while tactics are being chosen.
		setUIButtonEnabled("ScoreButtonReal",true)
		--During the very first tactic selection, leave the randomly placed tokens alone so players
		--can still rearrange them manually. Later rounds can immediately return them to sorted slots.
		if gStates.turnOrderHelpDismissed==true then turnOrderSort() end
		mainUIUpdate("Tactic Togle")
	end
	claimButtonRefresh()
	cameraControl(nil, "-1", "tacticChanged")
end


function startOfTurn()
	--Setup is complete once the first real turn begins; token pile maintenance is safe from this point onward.
	gStates.tokenRefillEnabled=true
	if apocalypseQuestsUsed()==true then gStates.apocalypseQuestScoringChoiceLocked=true end
	local currentPlayer=turnOrder[gStates.turnNumber]
    -- A new turn starts a fresh, reversible play sequence for conditional
    -- starting-card effects. These tables remain in saved games mid-turn.
    gStates.startingCardSelections={}
    gStates.tranquilityDrawn={}
    gStates.turnUnitRecruitments={}
    gStates.turnUnitRecruitmentAdjustment=0
    gStates.resourceCardPlayOrder={}
    gStates.resourceCardPlaySerial=0
    gStates.resourceCardWoundSnapshots={}
    -- Ordinary turns start fresh. Verified cooperative damage receipts
    -- belong to their participant until the assault finishes.
    require("PlayingGame.PlayerBoard.ResourceTracker.Combat.WoundLedger").advanceTurn(gStates,turnOrder)
    gStates.zigguratPyramidEncounter=nil
	if currentPlayer~=nil then
        currentPlayer.puppetMasterUsed=false
        require("PlayingGame.PlayerBoard.ResourceTracker.Combat.CoopManaCommitment").beginSourceUseTurn(gStates,currentPlayer)
    end
	gStates.volkarePursuitEnemies={}
	gStates.volkarePursuitCombat=nil
	gStates.volkarePursuitChoicePlayer=nil
	--Camera-choice suppression belongs only to the combat choice that created it. A new turn always starts clean.
	combatCameraChoiceSuppressedPlayer=nil
	resetMeditationTranceState()
	--Quest Score markers are physical/unlocked so players can correct them manually. Revalidate them
	--once per turn in case board physics displaced one between score changes.
	apocalypseQuestRefreshScoreMarkers()
	local virtualCoopCombat=coopAssaultVirtualPlayer(gStates.turnNumber)
	local horsemenGladeReturned=false
	if virtualCoopCombat==false and currentPlayer~=nil and gStates.gameScenario=="Against the Horsemen Blitz" and gStates.againstHorsemenRitualStarted~=true and
		(againstHorsemenPlayerAtCentralGlade(currentPlayer)==true or currentPlayer.horsemenGladeParked==true) then
		portalSwap("startOfTurn", gStates.turnNumber)
		horsemenGladeReturned=true
	end
	local proxyStart=virtualCoopCombat==false and proxyPlayerIsActive()==true and currentPlayer~=nil and currentPlayer.mage==gStates.positionMageKnight[5]
	if virtualCoopCombat==false and currentPlayer~=nil and currentPlayer.mage==gStates.positionMageKnight[5] and gStates.positionMageKnight[5]~="Volkare" then
		currentPlayer.dummyProcessedThisTurn=false
		if proxyStart==true then gStates.proxyState="Start" end
	end
	--The Proxy has a turn in the order, but is not a normal Mage Knight player. Do only the shared turn
	--cleanup above plus the UI/avatar parking needed to process them. In particular, do not run Quest
	--start hooks, hand/discard/tactic bookkeeping, pursuit start-position tracking, or site benefits such
	--as Glades and Oases.
	if proxyStart==true then
		mainUIUpdate("New Turn")
		portalSwap("startOfTurn", gStates.turnNumber)
		return
	end
	if virtualCoopCombat==false then
		gStates.apocalypseQuestTurnSerial=(gStates.apocalypseQuestTurnSerial or 0)+1
		if gStates.apocalypseQuestConqueredThisTurn==nil then gStates.apocalypseQuestConqueredThisTurn={} end
		--Do Object-UI XML work after the turn-advance click callback has fully unwound.
		local questRefreshTurn=gStates.turnNumber
		safeWaitFrames("Turn",function()
			if gStates.turnNumber==questRefreshTurn then
				apocalypseQuestRichMerchantStartTurn()
				apocalypseQuestOfferRefresh()
			end
		end, 1)
	end
	safeWaitFrames("Turn",function() refreshFracturedLandsTeleportHighlights() end, 1)
	if gStates.gladeDiscardHealUsed==nil then gStates.gladeDiscardHealUsed={} end
	if virtualCoopCombat==false and turnOrder[gStates.turnNumber]~=nil then gStates.gladeDiscardHealUsed[turnOrder[gStates.turnNumber].seatPos]=nil end
	--Records current amount of discarded cards
	turnOrder[gStates.turnNumber].discardCount=0
	for _, b in pairs(getObjectFromGUID(deedDeckDiscardZones[turnOrder[gStates.turnNumber].seatPos]).getObjects()) do
		if b.type=="Card" then turnOrder[gStates.turnNumber].discardCount=1 break end
		if b.type=="Deck" then turnOrder[gStates.turnNumber].discardCount=b.getQuantity() break end
	end

	--remove the manual increase to hand size
	turnOrder[gStates.turnNumber].handBonus=0
	refreshTactic4HandBonus(false)

	--record avatar start location
	for b, details in pairs(mageKnights) do
		if details.mage==turnOrder[gStates.turnNumber].mage then
			if getObjectFromGUID(details.model)~=nil then turnOrder[gStates.turnNumber].turnStartLoc=getObjectFromGUID(details.model).getPosition() end
			if getObjectFromGUID(details.token)~=nil then turnOrder[gStates.turnNumber].turnStartLoc=getObjectFromGUID(details.token).getPosition() end
			if getObjectFromGUID(details.standee)~=nil then turnOrder[gStates.turnNumber].turnStartLoc=getObjectFromGUID(details.standee).getPosition() end
		end
	end
	if againstHorsemenPlayerAtCentralGlade(turnOrder[gStates.turnNumber])==true then
		local gladePos=againstHorsemenCentralGladePosition(1.5)
		if gladePos~=nil then turnOrder[gStates.turnNumber].turnStartLoc=gladePos end
	end
	if turnOrder[gStates.turnNumber].avatarLocation~=nil and (turnOrder[gStates.turnNumber].avatarLocation:sub(1, 4)=="city" or turnOrder[gStates.turnNumber].avatarLocation=="Volkare's Camp") then
		--figure out which city avatar is in
		for zone, citySearch in pairs(cityScriptZones) do
			for obj, detail in pairs(getObjectFromGUID(zone).getObjects()) do
				if joinLangEnglish(tostring(detail.getName() or ""))==turnOrder[gStates.turnNumber].mage then
					turnOrder[gStates.turnNumber].turnStartLoc=getObjectFromGUID(citySearch.cityGUID).getPosition()
					break
				end
			end
		end
	end

	--A co-op assistant's combat step is not a new turn at the temporary assault location.
	--Do not grant Glade/Hidden Valley/Necropolis/Graveyard/Oasis start-of-turn benefits.
	if virtualCoopCombat==false and (turnOrder[gStates.turnNumber].avatarLocation=="glade" or turnOrder[gStates.turnNumber].avatarLocation=="graveyard"
		or turnOrder[gStates.turnNumber].avatarLocation=="hidden valley" or turnOrder[gStates.turnNumber].avatarLocation=="necropolis") then
		--check if glade is conquered
		if scenarioRestLocationIsAvailable()==true then
			local params={position={(turnOrder[gStates.turnNumber].seatPos*40)-103, 1.65, -39}, rotation={0, 0, 0}, smooth=false}
			if gStates.dayRound==true and turnOrder[gStates.turnNumber].avatarLocation~="graveyard" and turnOrder[gStates.turnNumber].avatarLocation~="necropolis" then
				getObjectFromGUID("4a836f").takeObject(params)
				broadcastToAll(joinLang({translateWord[turnOrder[gStates.turnNumber].mage],"{en} gained a Gold Mana Token from the Magical Glade.{it} ha ottenuto un segnalino Mana Oro dalla Radura Magica.{ru} получает Золотой жетон маны от Магической поляны.{zh-tw}从魔法林地中获得一个金色魔晶{zh-cn}从魔法林地中获得一个金色魔晶{ko}: 마법 숲속 빈터에서 금색 마나 획득{es} ganó una ficha de Maná de Oro del Claro Mágico.{fr} gagné un jeton de Mana D'or de la Clairière Magique.{pt-br} marcador de Mana Dourada ganho da Clareira Mágica.{de} erhält ein goldenes Mana-Plättchen von der magischen Lichtung."}), positionToColor(gStates.turnNumber))
			end
			if gStates.dayRound==false then
				getObjectFromGUID("74d666").takeObject(params)
				if turnOrder[gStates.turnNumber].avatarLocation~="graveyard" and turnOrder[gStates.turnNumber].avatarLocation~="necropolis" then
					broadcastToAll(joinLang({translateWord[turnOrder[gStates.turnNumber].mage],"{en} gained a Black Mana Token from the Magical Glade.{it} ha ottenuto un segnalino Mana Nero dalla Radura Magica.{ru} получает Черный жетон маны от Магической поляны.{zh-tw}从魔法林地中获得一个黑色魔晶{zh-cn}从魔法林地中获得一个黑色魔晶{ko}: 마법 숲속 빈터에서 흑색 마나 획득{es} ganó una ficha de Maná Negra del Claro Mágico.{fr} gagné un jeton de Mana Noir de la Clairière Magique.{pt-br} marcador de Mana Preta ganho da Clareira Mágica.{de} ein schwarzes Mana-Plättchen von der Magischen Lichtung erhalten."}), positionToColor(gStates.turnNumber))
				else
					broadcastToAll(joinLang({translateWord[turnOrder[gStates.turnNumber].mage],"{en} gained a Black Mana Token from the Graveyard.{it} ha ottenuto un segnalino Mana Nero dal Cimitero.{ru} получает Черный жетон маны от Кладбища.{zh-tw}从墓地增加一个黑色魔力{zh-cn}从墓地增加一个黑色魔力{ko}: 묘지에서 흑색 마나 획득{es} ganó una ficha de Maná Negra del Cementerio.{fr} gagné un jeton de Mana Noir du Cimetière.{pt-br} marcador de Mana Preta ganho do Cemitério.{de} ein schwarzes Mana-Plättchen vom Friedhof erhalten."}), positionToColor(gStates.turnNumber))
				end
			end
		end
	end

	-- Conquer and Hold: owned towers grant gold/black mana at turn start.
	if virtualCoopCombat==false and gStates.gameScenario=="Conquer and Hold" then
		local towerCount,nearOwnTower=conquerHoldPersonalMageTowers(gStates.turnNumber)
		if nearOwnTower and towerCount>0 then
			local bag=getObjectFromGUID(gStates.dayRound==true and "4a836f" or "74d666")
			if bag~=nil then
				for manaIndex=1,towerCount do
					bag.takeObject({position={(turnOrder[gStates.turnNumber].seatPos*40)-103+((manaIndex-1)*0.35),1.65,-39},rotation={0,0,0},smooth=false})
				end
			end
		end
	end

	if oneToReturnEnsureChosenMages~=nil then oneToReturnEnsureChosenMages() end

	--Gain Reminder token from oasis
	if virtualCoopCombat==false and turnOrder[gStates.turnNumber].avatarLocation=="oasis" then
		getObjectFromGUID(GUID.token.oasisReminder).clone({position={(turnOrder[gStates.turnNumber].seatPos*40)-103, 1.65, -39}, rotation={0.00, 180.00, 0.00}, smooth=false}).unlock()
	end

	mainUIUpdate("New Turn")

	--During a co-op assault an assistant is only virtually at the assault location until the result is known.
	if virtualCoopCombat==false and horsemenGladeReturned==false then portalSwap("startOfTurn", gStates.turnNumber) end
end

function playerDropoutInactive(playerIndex)
	if turnOrder[playerIndex]==nil then return false end
	return turnOrder[playerIndex].dropoutState=="pending" or turnOrder[playerIndex].dropoutState=="dropped"
end

function dropoutCoopLocked()
	return dropoutCoopDefensePrompt==true or gStates.coopAssaultPhase~=nil or (gStates.coopAssaultCityGUID~=nil and gStates.assaultData~=nil and next(gStates.assaultData)~=nil)
end

function activeMageKnightCount()
	local count=0
	for a, playerData in pairs(turnOrder) do
		if playerData.mage~=gStates.positionMageKnight[5] and playerDropoutInactive(a)==false then count=count+1 end
	end
	return count
end


local function commitPendingDropouts()
	if dropoutCoopLocked()==true then return false end
	local changed=false
	for a, playerData in pairs(turnOrder) do
		if playerData.dropoutState=="pending" then
			playerData.dropoutState="dropped"
			gStates.skipTurn[a]=nil
			local token=getObjectFromGUID(playerData.turnOrderTokenGUID)
			if token~=nil and token.is_face_down==true then token.flip() end
			broadcastToAll(joinLang({translateWord[playerData.mage], "{en} has dropped out of the game.{it} si è ritirato dalla partita.{ru} вышел из игры.{zh-tw} 已退出遊戲。{zh-cn} 已退出游戏。{ko} 게임에서 나갔습니다.{es} ha abandonado la partida.{fr} a quitté la partie.{pt-br} saiu do jogo.{de} hat das Spiel verlassen."}), positionToColor(a))
			changed=true
		end
	end
	if changed==true then
		mirrorSourceUpdate("player dropout committed")
		applyColorBarButtons()
		volkareQuestCheckSkipTurn()
	end
	return changed
end

--Time Bending is set aside for the rest of the round when its extra-turn button is actually used.
--Keep its owner seat so the card can be recovered from the trash chest at round end or before final scoring.
timeBendingGUID=GUID.card.timeBending
local timeBendingRecoveryPending=false
function reclaimTimeBending(callback)
	if gStates==nil or gStates.timeBendingRemovedSeat==nil then if callback~=nil then callback() end return false end
	if timeBendingRecoveryPending==true then return true end
	local seatPos=gStates.timeBendingRemovedSeat
    local removedGUID=gStates.timeBendingRemovedGUID or timeBendingGUID
	local existing=getObjectFromGUID(removedGUID)
	if existing~=nil then
		gStates.timeBendingRemovedSeat=nil
        gStates.timeBendingRemovedGUID=nil
		if callback~=nil then callback() end
		return false
	end
	local trash=getObjectFromGUID(trashCan)
	local discardZone=deedDeckDiscardZones~=nil and deedDeckDiscardZones[seatPos]~=nil and getObjectFromGUID(deedDeckDiscardZones[seatPos]) or nil
	if trash==nil or discardZone==nil then
		log("Unable to reclaim Time Bending: trash chest or owner discard zone is missing.")
		return false
	end
	local inTrash=false
	for _, obj in pairs(trash.getObjects()) do if obj.guid==removedGUID then inTrash=true break end end
	if inTrash==false then
		gStates.timeBendingRemovedSeat=nil
        gStates.timeBendingRemovedGUID=nil
		if callback~=nil then callback() end
		return false
	end
	timeBendingRecoveryPending=true
	local pos=discardZone.getPosition()
	local recovered=safeTakeObject("Turn",trash,{guid=removedGUID, position={pos[1], pos[2]+1.5, pos[3]}, rotation={0,180,0}, smooth=false, callback_function=function()
		gStates.timeBendingRemovedSeat=nil
        gStates.timeBendingRemovedGUID=nil
		timeBendingRecoveryPending=false
		safeWaitFrames("Turn",function() if callback~=nil then callback() end end, 2)
	end})
	if recovered==nil then
		timeBendingRecoveryPending=false
		log("Unable to reclaim Time Bending from the trash chest.")
		return false
	end
	return true
end

--Returns which immediate extra-turn effects are currently available to the active player.
--The UI and click handlers both use this helper so they cannot disagree about eligibility.
function extraTurnOptions(playerIndex)
	local details=turnOrder[playerIndex]
	if details==nil then return false, false end
	local tacticSixAvailable=details.tactic==6 and gStates.dayRound==true and gStates.tacticSixState~="Used" and gStates.tacticRemove==false and gStates.tacticShown==false
	local timeBendingAvailable=false
	local playArea=getObjectFromGUID(playerPlayAreas[details.seatPos])
	if playArea~=nil then
		for _, obj in pairs(playArea.getObjects()) do
			if obj.guid==GUID.card.timeBending and obj.is_face_down==false
                and (trainingOfferReservedCard==nil or not trainingOfferReservedCard(obj.guid,details.seatPos))
                and (magicTalentInactivePreview==nil or not magicTalentInactivePreview(obj.guid))
                and cardEffectIsVertical(obj)==true
                and resourceCardsTimeBendingPaid(details.seatPos,obj)==true then
				timeBendingAvailable=true
				break
			end
		end
	end
	return tacticSixAvailable, timeBendingAvailable
end

--The normal extra-turn button opens a choice only when both effects are genuinely available.
function extraTurnButton(player, mouseButton, id)
	if mouseButton~="-1" or legalPlayerCheck(player.color, turnOrder[gStates.turnNumber].seatPos)~=true then return end
	local tacticSixAvailable, timeBendingAvailable=extraTurnOptions(gStates.turnNumber)
	if tacticSixAvailable and timeBendingAvailable then
		setUIVisibility("ExtraTurnChoice",{positionToColor(gStates.turnNumber),"Black"})
		UI.show("ExtraTurnChoice")
		return
	end
	UI.hide("ExtraTurnChoice")
	if tacticSixAvailable then
		preEndTurn(player, "-1", "ExtraTurnChoiceTactic6")
	elseif timeBendingAvailable then
		preEndTurn(player, "-1", "ExtraTurnChoiceTimeBending")
	end
end

function extraTurnChoice(player, mouseButton, id)
	if mouseButton~="-1" or legalPlayerCheck(player.color, turnOrder[gStates.turnNumber].seatPos)~=true then return end
	local tacticSixAvailable, timeBendingAvailable=extraTurnOptions(gStates.turnNumber)
	if id=="ExtraTurnChoiceTimeBending" and timeBendingAvailable then
		UI.hide("ExtraTurnChoice")
		preEndTurn(player, "-1", "ExtraTurnChoiceTimeBending")
	elseif id=="ExtraTurnChoiceTactic6" and tacticSixAvailable then
		UI.hide("ExtraTurnChoice")
		preEndTurn(player, "-1", "ExtraTurnChoiceTactic6")
	else
		--The card/tactic state can change while this chooser is open. Close stale choices and
		--let the normal UI refresh expose whichever option is still legal.
		UI.hide("ExtraTurnChoice")
		mainUIUpdate("Extra Turn Choice Changed")
	end
end

function rewardClaimSoftLockPending(playerIndex)
	if rewardClaimSoftLockActive()~=true or turnOrder[playerIndex]==nil then return false end
	local rewardSeat=turnOrder[playerIndex].seatPos
	local questRewardPending=apocalypseQuestRewardCompletionPendingForPlayer(playerIndex)
	if questRewardPending==true then return true end
	if gStates.preEndTurn==true and apocalypseIsHereActive~=nil and apocalypseIsHereActive()==true and gStates.apocalypseHereForcedRevealPending==true then return true end
	if steadyTempoPendingForSeat~=nil and steadyTempoPendingForSeat(rewardSeat)==true then return true end
	if gStates.mineClaimPending~=nil and (gStates.mineClaimPending.playerIndex==nil or gStates.mineClaimPending.playerIndex==playerIndex) then return true end
	if rewardRetreatRequired~=nil and rewardRetreatRequired(playerIndex)==true then return true end
	return (gStates.skillButtons or 0)>0
end

--Deals player Hand then increments turn
-- Turn-owned pre-end-turn work runs after Combat has opened the reward boundary but before
-- physical combat cleanup starts. Combat calls this service at runtime after all modules are loaded.
function turnPreparePreEndTurn(cleanupPlayer,playerColor,id)
	if id=="ExtraTurnTacticButton" or id=="ExtraTurnChoiceTactic6" or id=="ExtraTurnChoiceTimeBending" then
		local tacticSixAvailable,timeBendingAvailable=extraTurnOptions(cleanupPlayer)
		local useTactic=(id=="ExtraTurnChoiceTactic6" and tacticSixAvailable)
            or (id=="ExtraTurnTacticButton" and tacticSixAvailable and timeBendingAvailable==false)
        local useTimeBending=(id=="ExtraTurnChoiceTimeBending" and timeBendingAvailable)
            or (id=="ExtraTurnTacticButton" and timeBendingAvailable and tacticSixAvailable==false)
		local cleanupTurnToken=getObjectFromGUID(turnOrder[cleanupPlayer].turnOrderTokenGUID)
		if useTactic then
			gStates.tacticSixState="Started"
			getObjectFromGUID("2404f1").setRotationSmooth({0.00,180.00,180.00},false,false)
			if cleanupTurnToken~=nil and cleanupTurnToken.is_face_down==true then
				cleanupTurnToken.flip()
				gStates.tacticSixState="Used"
				gStates.skipTurn[cleanupPlayer]=nil
			end
		end
		if useTimeBending then
            -- Magic Talent takes Time Bending's place in the set-aside area.
            local seat=turnOrder[cleanupPlayer].seatPos
            gStates.timeBendingRemovedGUID=(magicTalentBorrowedTimeBendingSource~=nil
                and magicTalentBorrowedTimeBendingSource(seat)) or timeBendingGUID
			gStates.timeBending="Started"
			if cleanupTurnToken~=nil and cleanupTurnToken.is_face_down==true then
				cleanupTurnToken.flip()
				gStates.timeBending="Used"
				gStates.skipTurn[cleanupPlayer]=nil
			end
		end
	end
	if steadyTempoFreezePowerForSeat~=nil then
		steadyTempoFreezePowerForSeat(turnOrder[cleanupPlayer].seatPos)
	end
	mainUIUpdate("Pre End Turn")
	--Mine rewards are chosen alongside the normal Rewards Claimed stage and use its shared soft-lock window.
	local mineTurnEligible=turnOrder[cleanupPlayer].mage~=gStates.positionMageKnight[5] and turnOrder[cleanupPlayer].endCalled~=true
	if mineTurnEligible and gStates.coopAssaultPhase~="combat" then beginMineCrystalClaim(cleanupPlayer,playerColor) end
end

local function turnRewardClaimGate(player,rewindReady,rewardSoftLock,rewardSeat)
	local questRewardPending,_,questRewardAction=apocalypseQuestRewardCompletionPendingForPlayer(gStates.turnNumber)
	if rewardSoftLock==true and questRewardPending==true then
		apocalypseQuestRefreshOfferButtons()
		rewardReminderCameraFocus(player.color,"questView")
		local questGateMessage
		if questRewardAction=="Fail" or questRewardAction=="CompleteOrFail" then
			questGateMessage="{en}Complete or Fail the Quest first.{it}Prima Completa o Fallisci la Missione.{ru}Сначала завершите или провалите Задание.{zh-tw}請先完成或失敗任務。{zh-cn}请先完成或失败任务。{ko}먼저 퀘스트를 완료하거나 실패 처리하세요.{es}Completa o falla la Misión primero.{fr}Terminez ou échouez d’abord la Quête.{pt-br}Conclua ou falhe a Missão primeiro.{de}Schließe die Quest zuerst ab oder lasse sie scheitern."
		else
			questGateMessage="{en}Complete or Progress the Quest first.{it}Prima Completa o fai avanzare la Missione.{ru}Сначала завершите или продвиньте Задание.{zh-tw}請先完成或推進任務。{zh-cn}请先完成或推进任务。{ko}먼저 퀘스트를 완료하거나 진행하세요.{es}Completa o progresa la Misión primero.{fr}Terminez ou faites d’abord progresser la Quête.{pt-br}Conclua ou avance a Missão primeiro.{de}Schließe die Quest zuerst ab oder setze sie fort."
		end
		safeBroadcastToColor(questGateMessage,player.color,warningColor)
		if rewindReady==true then rewindTransactionFinish("End turn") end
		return true
	end
	if rewardSoftLock==true and gStates.preEndTurn==true and apocalypseIsHereActive~=nil and apocalypseIsHereActive()==true and gStates.apocalypseHereForcedRevealPending==true then
		cameraControl(player,"-1","mapView")
		safeBroadcastToColor("{en}Reveal the overdue Map tile(s) before claiming rewards.{it}Rivela le tessere Mappa in ritardo prima di prendere le ricompense.{ru}Откройте просроченные тайлы карты перед получением наград.{zh-tw}領取獎勵前，先揭示逾期的地圖板塊。{zh-cn}领取奖励前，先揭示逾期的地图板块。{ko}보상을 받기 전에 지연된 지도 타일을 공개하세요.{es}Revela las losetas de Mapa pendientes antes de reclamar recompensas.{fr}Révélez les tuiles Carte en retard avant de réclamer les récompenses.{pt-br}Revele as peças de Mapa atrasadas antes de receber as recompensas.{de}Decke die überfälligen Kartenteile auf, bevor du Belohnungen beanspruchst.",player.color,warningColor)
		if rewindReady==true then rewindTransactionFinish("End turn") end
		return true
	end
	if rewardSoftLock==true and steadyTempoPendingForSeat~=nil and steadyTempoPendingForSeat(rewardSeat)==true then
		steadyTempoRefreshAll() steadyTempoUpdateRewardGate(rewardSeat)
		cameraControl(player,"-1","playAreaView")
		broadcastToAll("{en}Resolve Steady Tempo before claiming rewards.{it}Risolvi Ritmo Costante prima di prendere le ricompense.{ru}Разрешите «Steady Tempo» перед получением наград.{zh-tw}領取獎勵前先結算「Steady Tempo」。{zh-cn}领取奖励前先结算“Steady Tempo”。{ko}보상을 받기 전에 Steady Tempo를 해결하십시오.{es}Resuelve Steady Tempo antes de reclamar recompensas.{fr}Résolvez Steady Tempo avant de réclamer les récompenses.{pt-br}Resolva Steady Tempo antes de receber as recompensas.{de}Führe Steady Tempo aus, bevor du Belohnungen beanspruchst.", positionToColor(gStates.turnNumber))
		if rewindReady==true then rewindTransactionFinish("End turn") end
		return true
	end
	if rewardSoftLock==true and gStates.mineClaimPending~=nil and (gStates.mineClaimPending.playerIndex==nil or gStates.mineClaimPending.playerIndex==gStates.turnNumber) then
		safeBroadcastToColor("{en}Resolve the pending crystal choice before proceeding to the next player.{it}Risolvi la scelta del cristallo prima di passare al prossimo giocatore.{ru}Сначала выберите ожидающий кристалл, прежде чем переходить к следующему игроку.{zh-tw}前往下一位玩家前，先完成尚未處理的水晶選擇。{zh-cn}前往下一位玩家前，先完成尚未处理的水晶选择。{ko}다음 플레이어로 넘어가기 전에 대기 중인 크리스털 선택을 해결하십시오.{es}Resuelve la elección de cristal pendiente antes de pasar al siguiente jugador.{fr}Résolvez le choix de cristal en attente avant de passer au joueur suivant.{pt-br}Resolva a escolha de cristal pendente antes de passar para o próximo jogador.{de}Schließe die ausstehende Kristallauswahl ab, bevor du zum nächsten Spieler wechselst.", player.color, warningColor)
		if rewindReady==true then rewindTransactionFinish("End turn") end
		return true
	end
	if rewardSoftLock==true and rewardRetreatRequired~=nil and rewardRetreatRequired(gStates.turnNumber)==true then
		cameraControl(player,"-1","mapView")
		safeBroadcastToColor("{en}Retreat to a safe space before claiming rewards.{it}Ritirati in uno spazio sicuro prima di prendere le ricompense.{ru}Отступите на безопасное поле перед получением наград.{zh-tw}領取獎勵前先撤退到安全空間。{zh-cn}领取奖励前先撤退到安全空间。{ko}보상을 받기 전에 안전한 칸으로 후퇴하십시오.{es}Retírate a un espacio seguro antes de reclamar recompensas.{fr}Retirez-vous vers un espace sûr avant de réclamer les récompenses.{pt-br}Recue para um espaço seguro antes de receber as recompensas.{de}Ziehe dich auf ein sicheres Feld zurück, bevor du Belohnungen beanspruchst.",player.color,warningColor)
		if rewindReady==true then rewindTransactionFinish("End turn") end
		return true
	end
	return false
end

local function completedTurnCanDrawHand()
	if gStates.timeBending=="Started" and gStates.turnNumber==gStates.realTurn then return false end
	local nextMage=nextTurnMerged("nextMage")
	local nextMageSkipDummy=nextTurnMerged("nextMageSkipDummy")
	return turnOrder[nextMage]~=nil and turnOrder[nextMage].endCalled~=true and
		turnOrder[nextMageSkipDummy]~=nil and turnOrder[nextMageSkipDummy].endCalled~=true
end

local function turnAdvanceCoopRewards(player,mouseButton,id,rewindReady,rewardSoftLock)
	if gStates.skillButtons==0 or rewardSoftLock~=true then
		if rewindReady~=true then
			rewindTransactionStart(function() endTurn(player,mouseButton,id,true) end,"End turn")
			return
		end
		local function finishCoopRewardAdvance()
			advanceCoopRewardPhase()
			safeWaitFrames("Turn",function() rewindTransactionFinish("End turn") end,10)
		end
		--Co-op hand draw is delayed until Rewards Claimed, after the city result has set the final hand limit.
		if completedTurnCanDrawHand()==true then drawUpTo(player, "-1", "DrawHand") end
		--Don't switch reward players while a visible Deed transfer is still travelling or queued.
		if cardClaim==true or deedTransferAnyBusy()==true then
			safeWaitCondition("Turn",finishCoopRewardAdvance,function() return cardClaim~=true and deedTransferAnyBusy()~=true end,10,finishCoopRewardAdvance)
		else
			finishCoopRewardAdvance()
		end
	else
		if rewindReady==true then rewindTransactionFinish("End turn") end
		rewardReminderCameraFocus(player.color,"offerView")
		broadcastToAll(joinLang({translateWord[turnOrder[gStates.turnNumber].mage],"{en} needs to select a skill before claiming these rewards.{it} deve scegliere un'abilità prima di prendere queste ricompense.{ru} должен выбрать Навык перед получением наград.{zh-tw}需要先选择一项技能再领取奖励.{zh-cn}需要先选择一项技能再领取奖励.{ko}: 보상을 받기 전에 스킬을 선택하세요.{es} necesita seleccionar una habilidad antes de reclamar estas recompensas.{fr} doit sélectionner une compétence avant de réclamer ces récompenses.{pt-br} precisa selecionar uma habilidade antes de pegar estas recompensas.{de} muss eine Fertigkeit auswählen, bevor diese Belohnungen beansprucht werden."}), warningColor)
	end
end

local function turnResetCompletedTurnState()
	apocalypseQuestMineDoomEndTurnCleanup(gStates.turnNumber)
	apocalypseQuestClearMarkerHighlights()
	UI.setAttribute("NightTacticSix", "active", "false")
	UI.setAttribute("zigguratPyramidInteract", "active", "false")
	gStates.preEndTurn=false
	gStates.playAreaCleanup=nil
	rewardClaimSoftLockClear()
	gStates.levelingUp=false
	gStates.crytalRuin=false
	gStates.volkareArmyReduced=false
	--The committed Fame/Reputation totals belong to the completed turn. Clear their
	--baseline before zeroing pending gains, otherwise a queued UI reconciliation
	--can mistake the reset (e.g. -1 to 0) for a new +1 reputation award.
	if gStates.fameRepCommitted~=nil then gStates.fameRepCommitted[gStates.turnNumber]=nil end
	resourceFameRepForget(gStates.turnNumber)
	turnOrder[gStates.turnNumber].fameGain=0 gStates.gainList={}
	turnOrder[gStates.turnNumber].repGain=0
	turnOrder[gStates.turnNumber].combatIconHide="None"
	turnOrder[gStates.turnNumber].pillagedVillage=false
	gStates.skippedMove=false
	gStates.druidNightsSummon=nil
	gStates.druidNightsCrystalReward=nil
	gStates.locationPlace={}
	gStates.summonStates={}
	gStates.summonPreventionSources=nil
	gStates.summonDrawPlans=nil
	gStates.shieldsDropped={}
	if gStates.endGameAchieved=="started" then gStates.endGameAchieved="true" end
	--Update all pursuing monsters, new deployed or stunned will be on the move.
	if gStates.pursuingMonsters[turnOrder[gStates.turnNumber].mage]~=nil then
		for guid, monster in pairs(gStates.pursuingMonsters[turnOrder[gStates.turnNumber].mage]) do
			if getObjectFromGUID(guid)~=nil then
				local monsterObj=getObjectFromGUID(guid)
				if monster.state=="Deployed" and monsterObj.is_face_down==true then monsterObj.flip() end
				if monster.state=="Stunned" then monster.stunned=true monster.state="Deployed" else if monster.state=="Deployed" then monster.stunned=nil setPursuitStunnedImage(monsterObj, false) end monster.state="Pursuing" end
				monster.location={monsterObj.getPosition()[1], monsterObj.getPosition()[2], monsterObj.getPosition()[3]}
				gStates.monsterPlayLocation[guid]=monster.location
			end
		end
		--delete the help arrows
		for guid, _ in pairs(gStates.arrowDelete) do
			if getObjectFromGUID(guid)~=nil then getObjectFromGUID(guid).destruct() end
		end
		gStates.arrowDelete={}
	end
end

local function turnDrawCompletedTurnHand(player)
	if gStates.coopAssaultPhase~="combat" and completedTurnCanDrawHand()==true then
		--Normal turns draw here. Co-op assault hands wait until that player clicks Rewards Claimed.
		drawUpTo(player, "-1", "DrawHand")
	end
end

local function turnCleanupCompletedTurnBoard()
	-- Preserve the existing Rewards Claimed manual Wound-removal gesture.
	-- Like explicit face-down throws, these use the infinite Wound supply.
	for _, playAreaObj in pairs(getObjectFromGUID(playerPlayAreas[turnOrder[gStates.turnNumber].seatPos]).getObjects()) do
		deedRemoveWoundCard(playAreaObj)
	end

	--re-enable night tactic six buttons
	if turnOrder[gStates.turnNumber].tactic==6 and gStates.tacticSixState~="Used" and gStates.tacticSixState~="Claiming" and gStates.dayRound==false then
		gStates.tacticSixState="notClaimed"
	end

	--A Motivation lock expires only after its OWNER has completed their next
	-- turn. The skill's once-per-round spent state remains a separate concern.
	motivationOwnerTurnCompleted(turnOrder[gStates.turnNumber].seatPos)
	for _,stats in pairs(gStates.motivationSkill) do
		if stats.state=="used" then stats.state="deactive" end
	end
end

local function turnAdvanceCompletedTurnLifecycle()
	--During a co-op Dragon assault this player's physical head tokens have now been read and
	--returned. Mark their combat complete before asking whether another assaulter remains.
	if gStates.coopAssaultPhase=="combat" and coopAssaultTargetType()=="dragon" and apocalypseDragonGroundPlayerFinished~=nil then apocalypseDragonGroundPlayerFinished(gStates.turnNumber) end
	--During a co-op assault finish every combat before starting the reward queue.
	if gStates.coopAssaultPhase=="combat" and coopAssaultPendingCombat()==false then
		startCoopRewardPhase()
	elseif gStates.volkareMovementStepPending==true and gStates.volkareMovementPaused==true and gStates.volkarePendingCombatMage==turnOrder[gStates.turnNumber].mage then
		--A first-half Volkare attack consumed this Mage Knight's turn. Release the second movement only now, after combat/rewards are finished.
		gStates.volkareMovementPaused=false
		gStates.volkareAdvanceAfterMovement=true
		gStates.volkarePendingCombatMage=nil
	elseif againstDragonFullAttendInProgress~=nil and againstDragonFullAttendInProgress(gStates.turnNumber)==true then
		--The target just took their normal turn in advance. Resolve the airborne attack and release
		--the suspended Dragon turn directly; do not return to a Dragon Processed interface.
		againstDragonFinishAttackForPlayer(gStates.turnNumber,true)
	elseif apocalypseDragonGroundCombatForPlayer~=nil and apocalypseDragonGroundCombatForPlayer(gStates.turnNumber)==true then
		--Dragon levels only move after the whole ground combat is over. The pre-end-turn pass has
		--already read every physical head token and placed the player's level-marking Shields.
		apocalypseDragonFinalizeGroundCombat(gStates.turnNumber)
		nextTurnMerged("incrementTurn")
	else
		volkareQuestCombatWithdrawalReminder(turnOrder[gStates.turnNumber].mage)
		nextTurnMerged("incrementTurn")
	end
end

local function turnFinishCompletedTurnUI()
    -- A pending full-board recruit is only a choice; no Unit was taken.
    -- Do not leave stale selection buttons on the next player's board.
    if unitReplacementClose~=nil then unitReplacementClose() end
    callOfferClose(false)
    magicTalentClose(false)
    gStates.ancientsOfferClaims=nil
    gStates.cardWoundPayments=nil
    trainingOfferClose(true)
	resourceUnitsResetTurn()
	resetResourceTrackerState()
	refreshResourceTracker()
	if gStates.coopAssaultPhase~="combat" then claimButtonRefresh() end
	addAvatarButtons()
	safeWaitFrames("Turn",function() rewindTransactionFinish("End turn") end,10)
end

local function turnSkillRewardBlocked(player,rewindReady)
	if rewindReady==true then rewindTransactionFinish("End turn") end
	rewardReminderCameraFocus(player.color,"offerView")
	broadcastToAll(joinLang({translateWord[turnOrder[gStates.turnNumber].mage],"{en} needs to select a skill before you can end their Turn.{it} deve scegliere un'abilità prima di poter terminare il turno.{ru} должен выбрать Навык перед окончанием хода.{zh-tw}需要先选择一项技能, 然后才能结束他们的回合. {zh-cn}需要先选择一项技能, 然后才能结束他们的回合. {ko}: 차례를 넘기기 전에 스킬을 선택하세요.{es} necesita seleccionar una habilidad antes de que pueda finalizar su turno.{fr} doit sélectionner une compétence avant de pouvoir terminer son tour.{pt-br} precisa selecionar uma habilidade antes que você possa encerrar seu turno.{de} muss eine Fertigkeit wählen, bevor du seinen Zug beenden kannst."}), warningColor)
end

function turnEndTurnRawBase(player, mouseButton, id, rewindReady)
	if legalPlayerCheck(player.color, turnOrder[gStates.turnNumber].seatPos)~=true then return end
	--A clicked/stale Rewards Claimed callback must not advance into a sorted new round
	--while Combat still owns asynchronous cleanup for this turn.
	if gStates.preEndTurn==true and gStates.combatPreEndTurnRecovery~=nil then return end
	local rewardSeat=turnOrder[gStates.turnNumber].seatPos
	local rewardSoftLock=rewardClaimSoftLockActive()
	if turnRewardClaimGate(player,rewindReady,rewardSoftLock,rewardSeat)==true then return end
	if rewindReady~=true and rewindTransactionOwnerActive("End turn")==true then return end

	if gStates.coopAssaultPhase=="rewards" then
		turnAdvanceCoopRewards(player,mouseButton,id,rewindReady,rewardSoftLock)
		return
	end

	--Skill reward soft-lock expires with the shared Rewards Claimed window.
	if gStates.skillButtons~=0 and rewardSoftLock==true then
		turnSkillRewardBlocked(player,rewindReady)
		return
	end
	if rewindReady~=true then
		rewindTransactionStart(function() endTurn(player,mouseButton,id,true) end,"End turn")
		return
	end

	-- Flush the saved Source queue at the final combat boundary, before
	-- resetting turn state or opening the reward queue. No final die required.
	if gStates.coopAssaultPhase=="combat" and coopAssaultPendingCombat()==false then
		local returned,reason=combatFlushCoopAssaultDice()
		if not returned then
			safeBroadcastToColor(reason,player.color,warningColor)
			rewindTransactionFinish("End turn")
			return
		end
		if not manaSourceCoopReturnsSettled() then
			local completed=gStates.turnNumber
			local function stillOwnsHandoff()
				return gStates.coopAssaultPhase=="combat" and gStates.turnNumber==completed
					and rewindTransactionOwnerActive("End turn")
			end
			safeWaitCondition("Turn",function()
				if stillOwnsHandoff() then
					mirrorSourceUpdate("co-op Source returns settled")
					endTurn(player,mouseButton,id,true)
				end
			end,function()
				return not stillOwnsHandoff() or manaSourceCoopReturnsSettled()
			end,12,function()
				if stillOwnsHandoff() then
					safeBroadcastToColor("Cooperative Source dice did not settle in the Source. Restore them or use Rewind Time, then complete combat.",player.color,warningColor)
					rewindTransactionFinish("End turn")
				end
			end)
			return
		end
	end

	-- Capture Mountain Lore while the played card and terrain are still visible.
	-- Co-op and end-of-round draws may occur later; save the pending bonus.
	local seat=turnOrder[gStates.turnNumber].seatPos
	local lore=resourceCardsMountainLoreEndTurnBonus(seat)
	if lore>0 then
		gStates.mountainLoreDrawBonus=gStates.mountainLoreDrawBonus or {}
		gStates.mountainLoreDrawBonus[seat]=math.max(
			gStates.mountainLoreDrawBonus[seat] or 0,lore)
	end
	-- An exhausted Command stays on its Unit across turns. Remember it before
	-- the turn/round handoff so reopening the tracker cannot spend it again.
	resourceUnitsRecordSpentCommands(seat)
	turnResetCompletedTurnState()
	turnDrawCompletedTurnHand(player)
	turnCleanupCompletedTurnBoard()
	turnAdvanceCompletedTurnLifecycle()
	turnFinishCompletedTurnUI()
end

--The first finish-line event owns the final-turn circuit.
--End of Round: stop when play returns to the caller; the caller gets no extra turn.
--Player victory: return to the victory player, give them one final turn, then stop.
--Volkare victory: Volkare is the owner but is never given a final turn.
function clearFinalTurnBoundary()
	gStates.finalTurnReason=nil
	gStates.finalTurnOwnerMage=nil
	gStates.finalTurnOwnerGetsTurn=nil
	gStates.finalTurnOwnerTurnStarted=false
end

function ensureFinalTurnBoundary()
	if gStates==nil or gStates.finalTurnReason==nil then return nil end
	if gStates.finalTurnOwnerMage==nil then
		local marker=gStates.finalTurnReason=="victory" and "gameEnder" or "endCalled"
		for _, details in pairs(turnOrder) do
			if details[marker]==true then gStates.finalTurnOwnerMage=details.mage break end
		end
	end
	if gStates.finalTurnOwnerGetsTurn==nil then
		gStates.finalTurnOwnerGetsTurn=gStates.finalTurnReason=="victory" and gStates.finalTurnOwnerMage~=nil and gStates.finalTurnOwnerMage~=gStates.positionMageKnight[5]
	end
	if gStates.finalTurnOwnerTurnStarted==nil then gStates.finalTurnOwnerTurnStarted=false end
	return gStates.finalTurnOwnerMage
end

function establishFinalTurnBoundary(reason, playerIndex)
	if gStates.finalTurnReason~=nil then ensureFinalTurnBoundary() return false end
	local details=turnOrder[playerIndex]
	if details==nil then return false end
	gStates.finalTurnReason=reason
	gStates.finalTurnOwnerMage=details.mage
	gStates.finalTurnOwnerGetsTurn=reason=="victory" and details.mage~=gStates.positionMageKnight[5]
	gStates.finalTurnOwnerTurnStarted=false
	return true
end

local function finalTurnOwnerIs(playerIndex)
	local owner=ensureFinalTurnBoundary()
	return owner~=nil and turnOrder[playerIndex]~=nil and turnOrder[playerIndex].mage==owner
end

local function finalTurnBoundaryActive()
	if gStates.finalTurnReason=="endRound" then return gStates.endRoundCalled==true end
	if gStates.finalTurnReason=="victory" then return gStates.endGameAchieved=="true" end
	return false
end

--Commit a Mage Knight/Dummy/Volkare turn after any interstitial scenario turn has finished.
function mergedTurnCommit(nextTurnNumber,newOutOfTurn,sameTurn)
    local outgoing=turnOrder~=nil and turnOrder[gStates.turnNumber] or nil
    local incoming=turnOrder~=nil and turnOrder[nextTurnNumber] or nil
    local outgoingSeat=outgoing~=nil and outgoing.seatPos or nil
    if resourceCardsBeforeTurnHandoff~=nil then
        resourceCardsBeforeTurnHandoff(incoming~=nil and incoming.seatPos or nil)
    end
	gStates.turnNumber=nextTurnNumber
    if resourceCardsAfterTurnHandoff~=nil then resourceCardsAfterTurnHandoff(outgoingSeat) end
	if newOutOfTurn==false then gStates.realTurn=gStates.turnNumber end
	if sameTurn==false and gStates.finalTurnReason=="victory" and gStates.finalTurnOwnerGetsTurn==true and
		finalTurnBoundaryActive()==true and finalTurnOwnerIs(gStates.turnNumber) then gStates.finalTurnOwnerTurnStarted=true end
	applyColorBarButtons()
	broadcastToAll(joinLang({"{en}It is now {it}Ora è {ru}Ходит {zh-tw}现在是{zh-cn}现在是{ko}{es}Ahora es el turno de {fr}C'est maintenant au tour de {pt-br}é agora turno de {de}Jetzt ist ", translateWord[turnOrder[gStates.turnNumber].mage], "{en}'s turn.{it}.{ru} {zh-tw}的回合{zh-cn}的回合{ko}의 차례입니다.{es}.{fr}.{pt-br}.{de} an der Reihe."}), positionToColor(gStates.turnNumber))
	if gStates.coopAssaultPhase=="combat" and coopAssaultTargetType~=nil and coopAssaultTargetType()=="dragon" and apocalypseDragonGroundCombatForPlayer~=nil and apocalypseDragonGroundCombatForPlayer(gStates.turnNumber)==true then apocalypseDragonRefreshGroundAttackSuppression() end
	if gStates.tacticShown==false then startOfTurn() else claimButtonRefresh() end
	scheduleAvatarDropRefresh()
	if gStates.tacticShown==false and protectedTurnOrderTurnCommitted~=nil then pcall(protectedTurnOrderTurnCommitted) end
	return gStates.turnNumber
end

--Return the value of the next turn
function nextTurnMerged(type)--"nextMage", "nextMageSkipDummy", "incrementTurn",
	local extraTurnStarted=gStates.tacticSixState=="Started" or gStates.timeBending=="Started"
	--A wrap while players are choosing Tactics closes tactic selection; it is not the end of a
	--real turn circuit and must not give the Dragon a turn before the first Mage Knight acts.
	local startedDuringTacticSelection=gStates.tacticShown==true
	ensureFinalTurnBoundary()

	--A real victory owner ends the game only after completing the extra final turn.
	if type=="incrementTurn" and gStates.finalTurnReason=="victory" and gStates.finalTurnOwnerGetsTurn==true and
		gStates.finalTurnOwnerTurnStarted==true and finalTurnOwnerIs(gStates.turnNumber) and extraTurnStarted==false then
		gStates.gameOver=true
		mainUIUpdate("Game Over")
		return gStates.turnNumber
	end

	--finds all players with a flipped down turn order token
	local nextTurnNumber=gStates.realTurn
	local wrappedCircuit=false
	local function advanceTurnNumber()
		nextTurnNumber=nextTurnNumber+1
		if nextTurnNumber>#turnOrder then
			nextTurnNumber=1
			wrappedCircuit=true
			--Work out new turn order from tactics after all active players have chosen.
			if gStates.tacticShown==true and type=="incrementTurn" then
				table.sort(turnOrder, function (k1, k2) return k1.tactic < k2.tactic end)
				tacticToggle()
			end
		end
	end
	local turnSearch=nextTurnNumber+1
	if turnSearch>#turnOrder then turnSearch=1 end
	local newOutOfTurn=false
	--I search in turn order for any new face down turn order tokens. If I find a new one, I record it and jump to it's turn imediately.
	for a=1, #turnOrder, 1 do
		local turnToken=nil
		if playerDropoutInactive(turnSearch)==false and gStates.skipTurn[turnSearch]==nil and gStates.firstStarted==true then turnToken=getObjectFromGUID(turnOrder[turnSearch].turnOrderTokenGUID) end
		if turnToken~=nil and turnToken.is_face_down==true then --and gStates.turnNumber~=turnSearch
			if type=="incrementTurn" then gStates.skipTurn[turnSearch]=true end
			if turnOrder[turnSearch].mage~="Volkare" then
				nextTurnNumber=turnSearch
				newOutOfTurn=true
				break
			end
		end
		turnSearch=turnSearch+1
		if turnSearch>#turnOrder then turnSearch=1 end
	end

	local finalBoundaryReached=false
	local function candidateEndsFinalCircuit()
		if type~="incrementTurn" or extraTurnStarted==true or finalTurnBoundaryActive()==false or finalTurnOwnerIs(nextTurnNumber)==false then return false end
		--End-of-Round owners and Volkare stop before receiving another turn.
		if gStates.finalTurnOwnerGetsTurn~=true then return true end
		--Never start the owner's final turn twice (important after save/load or unusual out-of-order play).
		if gStates.finalTurnOwnerTurnStarted==true then return true end
		--A dropped owner or an owner who already spent this turn out of order has no normal final turn left to start.
		if playerDropoutInactive(nextTurnNumber)==true or gStates.skipTurn[nextTurnNumber]==true then return true end
		return false
	end

	--if no new out of order mages find next legit mage's turn
	--A pending extra turn returns to the real-turn player before normal turn-order advancement.
	--This preserves co-op assistants' skipTurn markers until their actual positions in the later turn circuit.
	if newOutOfTurn==false and extraTurnStarted==false then
		if type=="incrementTurn" then gStates.volkareState="Start" end
		advanceTurnNumber()

		local function skipDummy()
			if candidateEndsFinalCircuit()==true then finalBoundaryReached=true return true end
			--Otherwise skip dummy during final turns as normal.
			if (type=="nextMageSkipDummy" or ((gStates.endGameAchieved=="true" or gStates.endRoundCalled==true) and type=="incrementTurn")) and gStates.tacticShown~=true and turnOrder[nextTurnNumber].mage==gStates.positionMageKnight[5] then
				if type=="incrementTurn" then broadcastToAll(joinLang({translateWord[turnOrder[nextTurnNumber].mage], "{en} isn't included in the final round of turns{it} non partecipa all'ultimo giro di turni{ru} не участвует в последнем ходе Раунда.{zh-tw}不包括在最后一轮的回合中{zh-cn}不包括在最后一轮的回合中{ko}: 마지막 턴 중에서 제외됨{es} no está incluido en la ronda final de turnos{fr} n'est pas inclus dans le dernier rounde de tours{pt-br} não está incluído na rodada final de turnos.{de} ist nicht in der letzten Runde dabei"}), {1,1,0.5}) end
				advanceTurnNumber()
				return false
			end
			return true
		end
		skipDummy()

		if finalBoundaryReached==false then
			--skip players who played out of turn or have dropped out
			for a=1, #turnOrder+1, 1 do
				local validTurn=true
				if playerDropoutInactive(nextTurnNumber)==true then
					validTurn=false
					advanceTurnNumber()
				elseif gStates.skipTurn[nextTurnNumber]==true then
					validTurn=false
					if type=="incrementTurn" then
						gStates.skipTurn[nextTurnNumber]=nil
						if turnOrder[nextTurnNumber].mage~="Volkare" then
							broadcastToAll(joinLang({translateWord[turnOrder[nextTurnNumber].mage], "{en} skips their turn. They played out of order. Turn order token flipped back upright.{it} salta il turno: ha giocato fuori ordine. Segnalino Ordine di Turno rimesso scoperto.{ru} пропускает ход. Их ход был сыгран не по порядку. Жетон порядка хода переворачивается обратно вверх.{zh-tw}跳过他们的回合. 他们打乱了顺序. 顺位指示标记翻转. {zh-cn}跳过他们的回合. 他们打乱了顺序. 顺位指示标记翻转. {ko}: 차례를 건너뜁니다. 다시 라운드 순서 토큰이 앞면으로 뒤집힙니다.{es} omite su turno. Jugaron fuera de orden. Ficha de orden de giro volteada hacia atrás.{fr} passe leur tour. Ils ont joué dans le désordre. Jeton d'ordre de tour retourné à la verticale.{pt-br} pule seus turnos. Eles jogaram fora de ordem. Marcador de ordem de turno virado de volta para cima.{de} überspringt seinen Zug. Sie haben außer der Reihe gespielt. Das Zugreihenfolgeplättchen wird wieder aufgedreht."}), positionToColor(nextTurnNumber))
						else
							broadcastToAll("{en}Volkare skips his turn. He's recovering from the battle.{it}Volkare salta il turno per riprendersi dalla battaglia.{ru}Волкар пропускает ход. Он восстанавливается после битвы.{zh-tw}沃尔卡雷跳过了他的回合. 他正在从战斗中恢复过来. {zh-cn}沃尔卡雷跳过了他的回合. 他正在从战斗中恢复过来. {ko}볼케어는 전투 후 정비 중입니다. 볼케어의 차례를 건너뜁니다.{es}Volkare se salta su turno. Se está recuperando de la batalla.{fr}Volkare passe son tour. Il se remet de la bataille.{pt-br}Volkare pula sua vez. Ele está se recuperando da batalha.{de}Volkare überspringt seinen Zug. Er erholt sich von dem Kampf.", positionToColor(nextTurnNumber))
						end
						local token=getObjectFromGUID(turnOrder[nextTurnNumber].turnOrderTokenGUID)
						if token~=nil and token.is_face_down==true then token.flip() end
					end
					advanceTurnNumber()
				end
				--Skip dummy if end of game started
				local dummyValidTurn=skipDummy()
				if finalBoundaryReached==true then break end
				if validTurn==true and dummyValidTurn==true then break end
			end
		end
	end

	if type=="incrementTurn" and finalBoundaryReached==true then
		for ownerIndex, details in pairs(turnOrder) do
			if details.mage==gStates.finalTurnOwnerMage then
				if gStates.skipTurn[ownerIndex]==true then
					gStates.skipTurn[ownerIndex]=nil
					local token=getObjectFromGUID(details.turnOrderTokenGUID)
					if token~=nil and token.is_face_down==true then token.flip() end
				end
				if gStates.finalTurnReason=="endRound" then details.endCalled=false end
				break
			end
		end
		if gStates.finalTurnReason=="endRound" then
			if gStates.endGameAchieved=="true" then
				if gStates.currentRound>=gStates.rounds and gStates.gameScenario=="One to Return" then oneToReturnResolveWinner() end
				if gStates.currentRound>=gStates.rounds and (gStates.gameScenario=="Volkare's Return" or gStates.gameScenario=="Volkare's Return Blitz") and volkareArmyStillAlive()==true then
					gStates.volkareWon=true
					gStates.volkareReturnTimeoutLoss=true
					gStates.blurb="{en}The final Round ended while Volkare still had an army.<size=6>\n\n</size>You have Lost.{it}L'ultimo round è finito e Volkare ha ancora un esercito.<size=6>\n\n</size>Avete perso.{ru}Последний раунд закончился, пока у Волкара еще оставалась армия.<size=6>\n\n</size>Вы проиграли.{zh-tw}最後一輪結束時沃卡里仍有軍隊。<size=6>\n\n</size>你輸了。{zh-cn}最后一轮结束时沃卡里仍有军队。<size=6>\n\n</size>你输了。{ko}마지막 라운드가 끝났지만 볼케어의 군대가 남아 있습니다.<size=6>\n\n</size>패배했습니다.{es}La Ronda final terminó mientras Volkare aún tenía un ejército.<size=6>\n\n</size>Has perdido.{fr}La dernière Manche s'est terminée alors que Volkare avait encore une armée.<size=6>\n\n</size>Vous avez perdu.{pt-br}A Rodada final terminou enquanto Volkare ainda tinha um exército.<size=6>\n\n</size>Você perdeu.{de}Die letzte Runde endete, während Volkare noch eine Armee hatte.<size=6>\n\n</size>Ihr habt verloren."
					UI.setAttribute("DummyNotes", "Text", gStates.blurb)
				end
				if gStates.currentRound>=gStates.rounds and gStates.gameScenario=="Against the Horsemen Blitz" then againstHorsemenRegisterTimeoutLoss() end
				gStates.gameOver=true
				mainUIUpdate("Game Over")
			else endRound() end
		else
			gStates.gameOver=true
			mainUIUpdate("Game Over")
		end
		return gStates.turnNumber
	end

	--have another turn option replaces found next turn.
	local sameTurn=false
	if extraTurnStarted==true then
		sameTurn=true
		if newOutOfTurn==false then
			nextTurnNumber=gStates.realTurn
			--Only consume the extra-turn effect when the turn engine actually returns to the real-turn player.
			--During a co-op assault, handoffs to face-down assisting players must leave it Started until combat/rewards finish.
			if type=="incrementTurn" then
				if gStates.timeBending=="Started" then gStates.timeBending="Used" end
				if gStates.tacticSixState=="Started" then gStates.tacticSixState="Used" end
			end
		end
	end
	--Pending dropouts become permanent only when play genuinely advances to another turn.
	if type=="incrementTurn" and sameTurn==false then commitPendingDropouts() end

	--Against the Dragon acts after each complete normal turn circuit. Out-of-order and extra turns do
	--not create extra Dragon turns, and End of Round / first lair attack suppresses them in the helper.
	if type=="incrementTurn" and sameTurn==false and newOutOfTurn==false and wrappedCircuit==true and startedDuringTacticSelection==false and gStates.tacticShown==false and againstDragonBeginTurn~=nil then
		if againstDragonBeginTurn(nextTurnNumber,newOutOfTurn,sameTurn)==true then return nextTurnNumber end
	end
	if type=="incrementTurn" and sameTurn==false and newOutOfTurn==false and wrappedCircuit==true and startedDuringTacticSelection==false and gStates.tacticShown==false and furyDragonBeginTurn~=nil then
		if furyDragonBeginTurn(nextTurnNumber,newOutOfTurn,sameTurn)==true then return nextTurnNumber end
	end
	if type=="incrementTurn" and sameTurn==false and newOutOfTurn==false and wrappedCircuit==true and startedDuringTacticSelection==false and gStates.tacticShown==false and apocalypseIsHereBeginHorsemenTurn~=nil then
		if apocalypseIsHereBeginHorsemenTurn(nextTurnNumber,newOutOfTurn,sameTurn)==true then return nextTurnNumber end
	end

	--increment the turn
	if type=="incrementTurn" then mergedTurnCommit(nextTurnNumber,newOutOfTurn,sameTurn) end
	return nextTurnNumber
end

--record the player who called end of round
function __PreEndRound_raw(player, mouseButton, id)
	if gStates.apocalypseHereHorsemenTurnActive==true then
		if player~=nil and player.color~=nil then safeBroadcastToColor("{en}Finish the Horsemen turn first.{it}Termina prima il turno dei Cavalieri.{ru}Сначала завершите ход Всадников.{zh-tw}請先完成騎士的回合。{zh-cn}请先完成骑士的回合。{ko}먼저 기사들의 턴을 끝내십시오.{es}Termina primero el turno de los Jinetes.{fr}Terminez d’abord le tour des Cavaliers.{pt-br}Termine primeiro o turno dos Cavaleiros.{de}Beende zuerst den Zug der Reiter.",player.color,warningColor) end
		return
	end
	if gStates.apocalypseDragonTurnActive==true then
		if player~=nil and player.color~=nil then safeBroadcastToColor("{en}Finish the Apocalypse Dragon turn first.{it}Termina prima il turno del Drago dell'Apocalisse.{ru}Сначала завершите ход Дракона Апокалипсиса.{zh-tw}請先完成末日巨龍的回合。{zh-cn}请先完成末日巨龙的回合。{ko}먼저 아포칼립스 드래곤의 턴을 끝내십시오.{es}Termina primero el turno del Dragón del Apocalipsis.{fr}Terminez d’abord le tour du Dragon de l’Apocalypse.{pt-br}Termine primeiro o turno do Dragão do Apocalipse.{de}Beende zuerst den Zug des Apokalypse-Drachen.",player.color,warningColor) end
		return
	end
	if gStates.endGameAchieved~="false" then
        -- This scenario's final circuit ends immediately if the Round is called first.
        if gStates.gameScenario=="The Council versus the Apocalypse" and gStates.gameOver~=true
            and mouseButton=="-1" and player~=nil and legalPlayerCheck(player.color,turnOrder[gStates.turnNumber].seatPos)==true then
            gStates.endGameAchieved="true"
            gStates.gameOver=true
            broadcastToAll("{en}Round ended during the final circuit. The scenario ends now.{it}Il round termina durante gli ultimi turni: fine scenario.{ru}Раунд завершён во время последних ходов: конец сценария.{zh-tw}最後回合期間本輪結束，劇本立即終止。{zh-cn}最后回合期间本轮结束，剧本立即终止。{ko}마지막 턴 중 라운드 종료, 시나리오 종료.{es}La ronda termina durante los últimos turnos: fin del escenario.{fr}La manche se termine pendant les derniers tours : fin du scénario.{pt-br}A rodada terminou durante os últimos turnos: fim do cenário.{de}Die Runde endet während der letzten Züge: Szenarioende.",{1,1,0.5})
            mainUIUpdate("Game Over")
        end
        return
    end
	if mouseButton=="-1" and legalPlayerCheck(player.color, turnOrder[gStates.turnNumber].seatPos)==true then
		turnOrder[gStates.turnNumber].endCalled=true
		gStates.endRoundCalled=true
		establishFinalTurnBoundary("endRound", gStates.turnNumber)
		--Show Game over Screen
		if gStates.currentRound==gStates.rounds and gStates.endGameAchieved~="true" then
		gStates.endGameAchieved="true"
			if gStates.gameScenario=="One to Return" then oneToReturnLockFinalWinner() end
		end

		--End of Round marks an advisory timing boundary only. Interactive skills advance through normal
		--completed-turn cleanup, so calling End of Round never gives active skills an artificial extra step.
		refreshCoopCompSkillWarnings()

		--Unlock the second card in each broad offer row for manual offer control.
		--The former per-slot scripting zones no longer exist.
		local actionCards=mainOfferCardsByType("Advanced Action")
		if actionCards[2]~=nil then actionCards[2].unlock() end
		local spellCards=mainOfferCardsByType("Spell")
		if spellCards[2]~=nil then spellCards[2].unlock() end

		if activeMageKnightCount()>1 or turnOrder[gStates.turnNumber].mage==gStates.positionMageKnight[5] then
			broadcastToAll(joinLang({translateWord[turnOrder[gStates.turnNumber].mage],"{en} called End of Round. Everyone else has one final turn.{it} ha dichiarato Fine Round. Tutti gli altri hanno un ultimo turno.{ru} объявил конец Раунда. Остальные делают по одному ходу.{zh-tw}宣布结束轮次, 所有其他玩家还有最后一回合{zh-cn}宣布结束轮次, 所有其他玩家还有最后一回合{ko}: 라운드 종료 선언. 모두 마지막 차례를 한 번씩 더 갖습니다.{es} llamado Fin de Ronda. Todos los demás tienen un turno final.{fr} appelé la Fin de Rounde. Tout le monde a un dernier tour.{pt-br} chamado o fim de Rodada. Todos outros tem um turno final.{de} ende der Runde ausgerufen. Alle anderen haben einen letzten Zug."}), positionToColor(gStates.turnNumber))
			--Delete mana token given by glade
			for a, playAreaObj in pairs(getObjectFromGUID(playerPlayAreas[turnOrder[gStates.turnNumber].seatPos]).getObjects()) do
				if playAreaObj.type=="Figurine" then playAreaObj.destruct() end
			end
			nextTurnMerged("incrementTurn")
		else
			preEndTurn({color="Black"}, "-1", "EndTurnButton")
		end
	end
end

--Run all the End of Round Tasks
local endRoundRewindRequestPending=false
local function turnEndRoundCheckpointAndInterrupts(rewindReady)
	if rewindReady~=true then
		if endRoundRewindRequestPending==true then return true end
		--Unlike the other protected actions, the true round-reset boundary has no player button to press
		--again after a rewind. Save a durable checkpoint marker so onLoad can resume this reset automatically.
		gStates.endRoundResetPending=true
		endRoundRewindRequestPending=true
		rewindTransactionStart(function()
			endRoundRewindRequestPending=false
			--The stored rewind state keeps the marker; the live game clears it before any reset mutation.
			gStates.endRoundResetPending=false
			endRound(true)
		end,"End of round",function()
			endRoundRewindRequestPending=false
			gStates.endRoundResetPending=false
		end)
		return true
	end
	--Time Bending returns before the round reset rebuilds and shuffles the owner's Deed deck.
	if gStates.timeBendingRemovedSeat~=nil then if reclaimTimeBending(endRound)==true then return true end end
	--Sparing Power cards are still part of the owner's Deed deck at round end. Return them before
	--the normal deck reset so cards merged under the Tactic cannot be orphaned when powerStored clears.
	if gStates.powerStored~=nil and #gStates.powerStored>0 then
		local storedSeat=nil
		for _, stored in ipairs(gStates.powerStored) do
			if stored.seatPos~=nil then storedSeat=stored.seatPos break end
		end
		if storedSeat==nil then
			for _, details in pairs(turnOrder) do
				if details.tactic==6 and details.mage~=gStates.positionMageKnight[5] then storedSeat=details.seatPos break end
			end
		end
		if storedSeat==nil then
			local tactic=getObjectFromGUID(tacticCard[12])
			if tactic~=nil then
				local inferredSeat=math.ceil((tactic.getPosition()[1]+78)/40)
				if inferredSeat>=1 and inferredSeat<=4 then storedSeat=inferredSeat end
			end
		end
		if storedSeat~=nil then
			local discardZone=getObjectFromGUID(deedDeckDiscardZones[storedSeat])
			local discardPos=discardZone~=nil and discardZone.getPosition() or {(storedSeat*40)-110.32,1.12,-43.20}
			claimNightTactic6StoredCards(storedSeat,function(failed)
				--The round reset must resume exactly once. At this point a failed GUID is genuinely missing
				--from the live table, so retaining it would just re-enter this recovery forever.
				if #failed>0 then log("Night Tactic 6 could not return "..tostring(#failed).." stored card(s) during end-of-round cleanup.") end
				gStates.powerStored={}
				refreshNightTactic6StoredCount()
				scheduleDeedPileDescriptionRefresh(storedSeat, "deed")
				safeWaitFrames("Turn",function() endRound(true) end,2)
			end,{discardPos[1],discardPos[2]+1.5,discardPos[3]})
			return true
		end
		log("Night Tactic 6 has stored cards but no owner seat could be resolved during end-of-round cleanup.")
	end
	--Against the Horsemen resolves its Round 1/2 approach, or the Round 3 ritual move, before tactics or the round reset.
	if againstHorsemenBeginEndRoundMovement()==true then return true end
	--A Proxy objective is part of its Deed deck between rounds, just like the physical rules.
	if proxyPlayerIsActive()==true and gStates.proxyObjectiveGUID~=nil then proxyClearObjective(true) end
	--One to Return closes the starting Portal after the first Day's final-turn circuit is complete.
	if gStates.gameScenario=="One to Return" and gStates.currentRound==1 then
		oneToReturnClosePortal()
		if gStates.gameOver==true then return true end
	end

	--Quest expiry is asynchronous because markers, tucked cards and the Quest cards themselves have to
	--finish physical container/deck moves. Treat it like the other round-reset interrupts: nothing from
	--the new round may start until the exact retirement queue has completed.
	if gStates.apocalypseQuestEndRoundCleanupDoneRound~=gStates.currentRound then
		local cleanupRound=gStates.currentRound
		local started=apocalypseQuestEndRoundCleanup(function()
			if gStates.currentRound~=cleanupRound then return end
			gStates.apocalypseQuestEndRoundCleanupDoneRound=cleanupRound
			safeWaitFrames("Turn",function()
				if gStates.currentRound==cleanupRound then endRound(true) end
			end,2)
		end)
		if started==true then return true end
		gStates.apocalypseQuestEndRoundCleanupDoneRound=cleanupRound
	end
	return false
end

local function turnEndRoundAdvanceWorld()
	-- Claimed Mana Source dice belong to the previous round only.
	manaClaimReturnHeldDice()
	--Update round count and check for end of game. Quest expiry has already completed at the
	--checkpoint barrier, so no old-round Quest object can overlap new-round offer/tactic/deck work.
	broadcastToAll("-------------------",{1,1,0.5})
	gStates.currentRound=gStates.currentRound+1
	apocalypseQuestRefreshStrayToken()
	for _, details in pairs(turnOrder) do if details.tactic==6 then scheduleDeedPileDescriptionRefresh(details.seatPos, "deed") end end

	--Switch Day/Night Objects for Darkness is Coming
	local dieValue={"{en}Red{it}Rosso{ru}Красный{zh-tw}红色的{zh-cn}红色的{ko}빨간색{es}Rojo{fr}Rouge{pt-br}Vermelho{de}Rote",
					"{en}Green{it}Verde{ru}Зеленый{zh-tw}绿色的{zh-cn}绿色的{ko}녹색{es}Verde{fr}Vert{pt-br}Verde{de}Grüne",
					"{en}Blue{it}Blu{ru}Синий{zh-tw}蓝色的{zh-cn}蓝色的{ko}파란색{es}Azul{fr}Bleu{pt-br}Azul{de}Blaue",
					"{en}White{it}Bianco{ru}Белый{zh-tw}白色的{zh-cn}白色的{ko}흰색{es}Blanco{fr}Blanc{pt-br}Branco{de}Weiße",
					"{en}Gold{it}Oro{ru}Золотой{zh-tw}金色的{zh-cn}金色的{ko}금색{es}Oro{fr}Or{pt-br}Ouro{de}Gold",
					"{en}Black{it}Nero{ru}Черный{zh-tw}黑色的{zh-cn}黑色的{ko}흑색{es}Negro{fr}Noir{pt-br}Preto{de}Schwarz"}
	local virtualDie1=math.random(1,6)
	local virtualDie2=math.random(1,6)
	if gStates.darknessComing==true then broadcastToAll(joinLang({"{en}Virtual Dice rolled {it}I dadi virtuali hanno ottenuto {ru}Виртуальный бросок кубика выпал на {zh-tw}投掷出{zh-cn}投掷出{ko}다음의 색 주사위 굴려짐: {es}Dados virtuales enrollados en {fr}Dés virtuels lancés {pt-br}Dados Virtuais Rolados {de}Virtuelle Würfel gewürfelt ", dieValue[virtualDie1], "{en} and {it} e {ru} и {zh-tw}和{zh-cn}和{ko}그리고{es} y {fr} et {pt-br} e {de} und ", dieValue[virtualDie2]}), {1,1,0.5}) end
	if gStates.darknessComing==true and (virtualDie1==6 or virtualDie2==6) then broadcastToAll("{en}Time of day has changed permanently{it}Il momento della giornata è cambiato definitivamente{ru}Время дня изменилось до конца игры{zh-tw}白昼/黑夜停止交替了{zh-cn}白昼/黑夜停止交替了{ko}낮 또는 밤이 영원히 지속됩니다{es}La hora del día ha cambiado permanentemente{fr}L'heure de la journée a changé en permanence{pt-br}Tempo do dia mudado permanentemente.{de}Die Tageszeit hat sich dauerhaft geändert", {1,1,0.5}) end
	if gStates.darknessComing==false or (gStates.darknessComing==true and (virtualDie1==6 or virtualDie2==6) and gStates.timeChanged==false) then
		gStates.timeChanged=true
		dayNight()
	end

	--return unused mana steal die
	if getObjectFromGUID("fbd7fd")~=nil then --day tactic 3
		getObjectFromGUID("fbd7fd").registerCollisions()
		getObjectFromGUID("fbd7fd").lock()
	end
	safeWaitFrames("Turn",function()
		if getObjectFromGUID("fbd7fd")~=nil then getObjectFromGUID("fbd7fd").unregisterCollisions() end

		--Reroll all mana dice
		broadcastToAll("{en}Mana Dice Reset{it}Dadi Mana Ripristinati{ru}Кубики маны переброшены{zh-tw}魔力骰子重置{zh-cn}魔力骰子重置{ko}마나 주사위 리셋{es}Reinicio de Dados de Maná{fr}Réinitialisation des dés de Mana{pt-br}Dado de Mana Reiniciado.{de}Manawürfel zurückgesetzt", {1,1,0.5})
		for a, die in pairs(getObjectFromGUID(GUID.zone.mana).getObjects()) do
			if scriptObjectId(die)=="Mana Dice" then
				die.randomize()
			end
		end
	end, 5)

end

local function turnEndRoundReplenishMap()
	--Rampage defeated sites
	if gStates.rampage>=1 then
		broadcastToAll("{en}Rampaging Tokens have been Replenished{it}Segnalini Nemico Errante Riforniti{ru}Клетки с яростными врагами получили новые жетоны{zh-tw}肆虐怪物标记已经补充{zh-cn}肆虐怪物标记已经补充{ko}광분하는 적 토큰이 보충되었습니다.{es}Se han reabastecido las fichas violentas.{fr}Les jetons déchaînés ont été réapprovisionnés{pt-br}Fichas Irascíveis foram Reabastecidas{de}Zornige Spielsteine wurden aufgefüllt", {1,1,0.5})
		local northBearing=40
		local startTileGUID=gStates.gameScenario=="Against the Horsemen Blitz" and GUID.tile.country01 or startTerrain.open
		if getObjectFromGUID(startTileGUID)==nil and gStates.gameScenario~="Against the Horsemen Blitz" then startTileGUID=startTerrain.wedge northBearing=70 end
		local startBearing=0
		for a, terrain in pairs(getObjectFromGUID(mapArea).getObjects()) do
			--Find terrain with rampaging or draconum
			if terrainTiles[terrain.guid]~=nil then
				if terrain.is_face_down==false then--check if terrain is face up
					for hexLocation, hexFeature in pairs(terrainTiles[terrain.guid].hexFeature) do
						if hexFeature=="rampaging" or hexFeature=="draconum" then
							startBearing=math.deg(math.atan2(terrain.getPosition()[3]-getObjectFromGUID(startTileGUID).getPosition()[3], terrain.getPosition()[1]-getObjectFromGUID(startTileGUID).getPosition()[1]))
							playRampagingTokens(terrain, startBearing, northBearing, hexLocation, hexFeature, false)
						end
					end
				end
			end
		end
	end

end

local function turnEndRoundRefreshOffers()
	--Update Dummy Player
	safeWaitTime("Turn",function()
		if gStates.positionMageKnight[5]~="nobody" and gStates.positionMageKnight[5]~="Volkare" then
			--Put advanced action in dummy deck
			broadcastToAll(proxyPlayerIsActive()==true and "{en}Proxy Collected The First Advanced Action Card{it}Il Proxy ha preso la prima Azione Avanzata{ru}Прокси получил первую карту Продвинутого действия{zh-tw}代理玩家拿到了第一张高级行动卡{zh-cn}代理玩家拿到了第一张高级行动卡{ko}프록시가 첫 번째 상급 액션 카드를 가져갔습니다{es}Proxy consiguió la primera carta de Acción Avanzada.{fr}Le Proxy a récupéré la première carte d’Action Avancée{pt-br}Proxy pegou a primeira Carta de Ação Avançada{de}Proxy hat die erste Fortgeschrittene Aktionskarte genommen" or "{en}Dummy Collected The First Advance Action Card{it}Il Fittizio ha preso la prima Azione Avanzata{ru}Нижняя карта из доступных Особых действий, добавлена в колоду деяний виртуального игрока{zh-tw}虚拟玩家拿到了第一张行动卡{zh-cn}虚拟玩家拿到了第一张行动卡{ko}마지막 상급 액션이 가상 플레이어 더미에 추가되었습니다{es}El muñeco ha conseguido la Primera carta de Acción Avanzada.{fr}Mannequin a récupéré la Première carte d'Action Avancée{pt-br}Jog. Fictício Clamou a primeira Carta de Ação{de}Dummy hat die erste Vorstoß-Aktionskarte gesammelt", {1,1,0.5})
			local firstAction=mainOfferFirstCardByType("Advanced Action")
			if firstAction~=nil then
				firstAction.unlock()
				firstAction.setRotationSmooth({0,180,180},false,false)
				firstAction.setPositionSmooth({getObjectFromGUID(dummyBoard).getPosition()[1]+4.5,1.17,getObjectFromGUID(dummyBoard).getPosition()[3]-5.2},false,false)
			end
			--Put spell colored crystal in the automated player's inventory. A damaged/empty Spell offer
			--must not leave obj pointing at a mana bag and then try to count the bag as a crystal.
			local spellColor=""--read information from the card in the first spell position
			local firstSpell=mainOfferFirstCardByType("Spell")
			if firstSpell~=nil then spellColor=gameCardPrimaryColor(firstSpell) or "" end
			if spellColor=="Red" or spellColor=="Blue" or spellColor=="Green" or spellColor=="White" then
				broadcastToAll(joinLang({proxyPlayerIsActive()==true and "{en}Proxy added a {it}Il Proxy ha aggiunto un cristallo {ru}Прокси получил {zh-tw}代理玩家添加了一个{zh-cn}代理玩家添加了一个{ko}프록시 저장 칸에 {es}Proxy agregó un cristal de maná {fr}Le Proxy a ajouté un cristal de mana {pt-br}Proxy adicionou um(a) {de}Der Proxy hat einen " or "{en}Dummy added a {it}Il Fittizio ha aggiunto un cristallo {ru}Виртуальный игрок получил {zh-tw}虚拟玩家添加了一个{zh-cn}虚拟玩家添加了一个{ko}가상 플레이어 저장 칸에 {es}Dummy agregó un cristal de maná {fr}Le mannequin a ajouté un cristal de mana {pt-br}Jog. Fictício adicionou um(a) {de}Die Puppe hat einen ", translateWord[spellColor], "{en} mana crystal to its inventory.{it} al proprio inventario.{ru} кристалл маны{zh-tw}魔晶到他的装备区. {zh-cn}魔晶到他的装备区. {ko}수정을 추가했습니다{es} a su inventario.{fr} à son inventaire.{pt-br} Cristal de Mana para seu inventário.{de} manakristall in sein Inventar aufgenommen."}), {1,1,0.5})
				local params={position={0, 1.65, 0}, rotation={0, 30, 0}, smooth=false}
				local obj=nil
				local crystalsPerRow=3
				if gStates.rounds>6 then crystalsPerRow=4 end
				if gStates.rounds>8 then crystalsPerRow=5 end
				params.position[1]=getObjectFromGUID(dummyBoard).getPosition()[1]-2.0+((3.4/(crystalsPerRow-1))*(gStates.currentRound-2))-(((3.4/(crystalsPerRow-1))*crystalsPerRow)*math.floor((gStates.currentRound-2)/crystalsPerRow))
				params.position[3]=getObjectFromGUID(dummyBoard).getPosition()[3]+0.3-(1.2*math.floor((gStates.currentRound-2)/crystalsPerRow))
				if spellColor=="Red" then obj=takeManaCrystal(getObjectFromGUID(GUID.bag.mana.red),params) end
				if spellColor=="Blue" then obj=takeManaCrystal(getObjectFromGUID(GUID.bag.mana.blue),params) end
				if spellColor=="Green" then obj=takeManaCrystal(getObjectFromGUID(GUID.bag.mana.green),params) end
				if spellColor=="White" then obj=takeManaCrystal(getObjectFromGUID(GUID.bag.mana.white),params) end
				if obj~=nil then
					obj.lock()
					for a=1, #turnOrder, 1 do
						if turnOrder[a].mage==gStates.positionMageKnight[5] then
							local b=manaTokenColor(obj)
							if b==nil then error("Dummy received a mana crystal without a recognized color.",2) end
							local crystals=turnOrder[a].dummyCrystals
							if crystals==nil then error("Dummy crystal inventory is missing during round setup.",2) end
							crystals[b]=(crystals[b] or 0)+1
							break
						end
					end
				end
			else
				broadcastToAll("{en}Automated player found no valid Spell card during round preparation; no crystal was added.{it}Il giocatore automatico non ha trovato Incantesimi validi durante la preparazione del round; nessun cristallo aggiunto.{ru}Автоматический игрок не нашёл подходящей карты Заклинания при подготовке раунда; кристалл не добавлен.{zh-tw}自動玩家在回合輪準備期間找不到有效的法術牌；未加入水晶。{zh-cn}自动玩家在回合轮准备期间找不到有效的法术牌；未加入水晶。{ko}자동 플레이어가 라운드 준비 중 유효한 주문 카드를 찾지 못해 크리스털을 추가하지 않았습니다.{es}El jugador automático no encontró una carta de Hechizo válida durante la preparación de la Ronda; no se añadió ningún cristal.{fr}Le joueur automatique n’a trouvé aucune carte Sort valide pendant la préparation de la Manche ; aucun cristal n’a été ajouté.{pt-br}O jogador automático não encontrou uma carta de Feitiço válida durante a preparação da Rodada; nenhum cristal foi adicionado.{de}Der automatisierte Spieler fand bei der Rundenvorbereitung keine gültige Zauberkarte; es wurde kein Kristall hinzugefügt.",{1,0.65,0.2})
			end
		else
			--Discards an Advance Action
			local MainDeck=standardDeckCycleObject("Advanced Action")
			local discard=mainOfferFirstCardByType("Advanced Action")
			if discard~=nil and MainDeck~=nil then
				standardDeckCycleMarkReturned("Advanced Action",discard)
				putCardAtBottom(MainDeck,discard)
			end
		end
		--Discards the last Spell
		local MainDeck=standardDeckCycleObject("Spell")
		local discard=mainOfferFirstCardByType("Spell")
		if discard~=nil and MainDeck~=nil then
			standardDeckCycleMarkReturned("Spell",discard)
			putCardAtBottom(MainDeck,discard)
		end

		--Fury delays Elite Units until exploration reaches a City or a Hero has entered one.
		if furyDragonPrepareEliteUnits~=nil then furyDragonPrepareEliteUnits() end

		--Turn on advanced units for last half of game in "Conquer and Hold"
		if gStates.currentRound > gStates.rounds/2 and gStates.gameScenario=="Conquer and Hold" then
			gStates.eliteUnitsUsed=true
			broadcastToAll("{en}Elite Units are included in the next Offer{it}Le Unità Élite saranno incluse nella prossima Offerta{ru}Элитные отряды будут добавлены в следующее предложение{zh-tw}下一次供應將加入精英部隊{zh-cn}下一次供应将加入精英部队{ko}다음 라운드부터 엘리트 유닛이 추가됩니다{es}Las Unidades Elite están incluidas en la próxima Oferta{fr}Les unités Elite sont incluses dans la prochaine Offre{pt-br}Unidades Elite estão incluídas na próxima oferta{de}Eliteeinheiten werden in das nächste Angebot aufgenommen", {1,1,0.5})
		end

		--Cycle all the offers
		safeWaitTime("Turn",function()
			broadcastToAll("{en}Unit Offer Refreshed{it}Offerta Unità Rinnovata{ru}Доступные отряды обновлены{zh-tw}部队供应区刷新了{zh-cn}部队供应区刷新了{ko}유닛 공급처가 갱신되었습니다{es}Oferta de Unidad Actualizada{fr}Offre Unitaire Rafraîchie{pt-br}Oferta de Unidades Atualizadas{de}Einheitenangebot aufgefrischt", {1,1,0.5})
			broadcastToAll("{en}Advanced Actions and Spells cycled.{it}Azioni Avanzate e Incantesimi ruotati.{ru}Особые действия и Заклинания обновлены.{zh-tw}高级动作卡和法术卡供应区更新了{zh-cn}高级动作卡和法术卡供应区更新了{ko}상급 액션과 마법 카드 공급처가 갱신되었습니다.{es}Acciones Avanzadas y Hechizos ciclados.{fr}Actions Avancées et Sorts cyclés.{pt-br}Ações Avançadas e Feitiços reciclados.{de}Fortgeschrittene Aktionen und Zaubersprüche gewirkt.", {1,1,0.5})
			broadcastToAll("-------------------", {1,1,0.5})
			unitOffer()
			compactAndRefillDeedOffer()
		end, 1)
	end, 1)
end

local function turnEndRoundRefreshSkillsAndUnits()
	-- A saved/interrupted turn must never carry this temporary Reputation
	-- immunity into the next round, even if regular cleanup was skipped.
	for _,player in pairs(turnOrder or {}) do
		player.krangArcaneDisguiseIgnoreReputation=nil
	end
	--Flip all skills
	broadcastToAll("{en}All Mage Knight Skills Reset{it}Tutte le Abilità dei Mage Knight Ripristinate{ru}Жетоны навыков снова готовы к использованию{zh-tw}所有魔法骑士的技能重置{zh-cn}所有魔法骑士的技能重置{ko}모든 스킬이 리셋 되었습니다{es}Restablecimiento de Todas las Habilidades de Mage Knight{fr}Réinitialisation de Toutes les Compétences de Mage Knight{pt-br}Todas as Hab. de MK Redefinidas{de}Alle Magier-Ritter-Fähigkeiten zurückgesetzt", {1,1,0.5})
	for skillGUID, skillDetails in pairs(skillTokens) do
		if getObjectFromGUID(skillGUID)~=nil then getObjectFromGUID(skillGUID).setRotationSmooth({0.0, 180.0, 0.0},false,false) end
	end
	--Update Motivation Skills status
	for a, stats in pairs(gStates.motivationSkill) do
		if stats.state~="notClaimed" then stats.state="active" end
	end
	--Reset Coop and Comp Skills at the real round boundary.
	for skillGUID, details in pairs(gStates.doingTheRounds) do
		doingTheRounds(skillGUID, "", 0, true)
	end
	for skillGUID, _ in pairs(gStates.competitiveSkillReminders or {}) do clearCompetitiveSkillReminders(skillGUID) end
	gStates.coopCompSkillActivation={}
	gStates.tomeSkillSwapPending={}

	--Ready all units
	broadcastToAll ("{en}All Units are Ready for combat again{it}Tutte le Unità sono di nuovo Pronte al combattimento{ru}Все отряды готовы к бою{zh-tw}所有部队准备好再次迎战了{zh-cn}所有部队准备好再次迎战了{ko}유닛이 다시 전투할 준비가 되었습니다{es}Todas las unidades están listas para el combate de nuevo.{fr}Toutes les unités sont à nouveau prêtes pour le combat{pt-br}Todas Unidades estão prontas para combater novamente{de}Alle Einheiten sind wieder bereit für den Kampf", {1,1,0.5})
	local commandTokens={"12e399", "87cff0", "7a2083", "4af106", "ab5b0d", "88f6c1",--Braevalar Command
						"07eec8", "d9f39d", "ea80e4", "dbc3f1", "442ad5", "4aa025",--Krang command
						"a0f780", "47d922", "a8f242", "d960d3", "493833", "6bfe5b",--Ymirgh command
						"104cff", "20a938", "2c51b2", "519062", "31e29d", "ab61c0",--Arythea command
						"a345a3", "77dd3d", "c53d0a", "d55244", "4c1c1b", "2eb846",--Norowas command
						"c5b17e", "7c0270", "4ea3a1", "4bbe27", "867634", "0162e7",--Goldyx command
						"aa0a9d", "fa99cf", "10295b", "92bd25", "7e91b7", "7e6c4f",--Tovak command
						"07661c", "bf879c", "6b7e70", "439a0a", "fb74bd", "361a24",--Wolfhawk command
						"005290", "10feb1", "ff9201", "af501e", "cc32e5", "2b6131",--Coral command
						"22a7bb", "bb619e", "6688df", "2a2da1", "f3f02c", "8e1952",--Jormund command
						"fbf2cb", "405221", "787513", "2e1d38", "832228", "4b661b",--Malek command
						GUID.skill.bondsOfLoyalty}--Norowas Skill is also a command token
	for _, commandGUID in pairs (commandTokens) do
		if getObjectFromGUID(commandGUID)~=nil then
			local token=getObjectFromGUID(commandGUID)
			if commandGUID~=GUID.skill.bondsOfLoyalty or (commandGUID==GUID.skill.bondsOfLoyalty and token.getPosition()[3]<-25) then token.setPosition({token.getPosition()[1],token.getPosition()[2],-31.19}) end
		end
	end

	--Flip banner Cards
	for _, bannerGUID in pairs(bannerGUIDs) do
		if getObjectFromGUID(bannerGUID)~=nil then getObjectFromGUID(bannerGUID).setRotationSmooth({0, 180, 0},false,false) end
	end
	if getObjectFromGUID(GUID.card.bannerOfCommandToken)~=nil then
		safeWaitFrames("Turn",function() safeWaitCondition("Turn",function()
			bannerOfCommandDecal()
		end, function() return getObjectFromGUID(GUID.card.bannerOfCommandToken).resting end) end, 10)
	end

	--Move any player claimed Magic familiars down to indicate they need a new crystal
	local magicFamiliars={"d8e49b", "0a2e0b"}
	local blurbed=false
	for _, magicFamiliarGUID in pairs(magicFamiliars) do
		if getObjectFromGUID(magicFamiliarGUID)~=nil and getObjectFromGUID(magicFamiliarGUID).getPosition()[3]<-30 then
			local pos=getObjectFromGUID(magicFamiliarGUID).getPosition()
			getObjectFromGUID(magicFamiliarGUID).setPositionSmooth({pos[1], pos[2], pos[3]-3},false,false)
			if blurbed==false then broadcastToAll("{en}Magic Familiars are looking for more Mana to sustain them.{it}I Famigli Magici cercano altro Mana per sostenersi.{ru}Магические фамильяры жаждут ману для поддержания своей жизни.{zh-tw}法师们正在寻找更多的法力来供能他们。 {zh-cn}法师们正在寻找更多的法力来供能他们。 {ko}마법 패밀리어가 힘을 유지하기 위한 마나를 요구합니다.{es}Los Familiares Mágicos buscan más Maná para sustentarlos.{fr}Les Familiers Magiques recherchent plus de Mana pour les soutenir.{pt-br}Familiares Mágicos estão procurando por mais Mana para sustentá-los.{de}Magische Vertraute suchen nach mehr Mana, um sie zu unterstützen.", {1,1,0.5}) blurbed=true end
		end
	end
end

local function turnEndRoundResetPlayerDecks()
	--Shuffle all discarded player decks and loose cards back to starting position and remove Magic Familiar Crystals
	for _, playerDetails in pairs(turnOrder) do
		--Volkare does not reset his deck
		if playerDetails.dropoutState==nil and getObjectFromGUID(deedDeckDiscardZones[playerDetails.seatPos])~=nil and playerDetails.mage~="Volkare" then
			local newDeck=nil
			local test=0
			for _, obj in pairs(getObjectFromGUID(deedDeckDiscardZones[playerDetails.seatPos]).getObjects()) do
				if obj.type=="Deck" then
					newDeck=obj
					newDeck.setRotationSmooth({0.0, 180.0, 180.0})
					newDeck.setPosition({getObjectFromGUID(deedDeckZones[playerDetails.seatPos]).getPosition()[1], 1.2, getObjectFromGUID(deedDeckZones[playerDetails.seatPos]).getPosition()[3]})
					test=1
					break
				end
			end
			--If testing (or cheating) their won't be a discard pile, so assign the normal deck as the destination for loose cards
			if test==0 then
				for _, obj in pairs(getObjectFromGUID(deedDeckZones[playerDetails.seatPos]).getObjects()) do
					if obj.type=="Deck" then
						newDeck=obj
						break
					end
				end
			end
			-- A previous undersized discard pile can become the new Deed Deck.
			-- Restore its physical scale before merging the remaining cards.
			if newDeck~=nil then newDeck.setScale({1.5,1,1.5}) end
			--remove crystals from unit area likely for magic familiars
			for _, obj in pairs(getObjectFromGUID(playerUnitAreas[playerDetails.seatPos]).getObjects()) do
				if obj.type=="Figurine" and obj.getGMNotes()~="Unit Wound" then getObjectFromGUID(trashCan).putObject(obj) end
			end

			--remove shields from glades in druid nights scenario
			if gStates.currentRound==3 or gStates.currentRound==5 or gStates.currentRound==7 then
				for _, shieldGuid in pairs(playerDetails.gladesMarked) do
					if getObjectFromGUID(shieldGuid)~=nil then
						getObjectFromGUID(shieldGuid).unlock()
						getObjectFromGUID(trashCan).putObject(getObjectFromGUID(shieldGuid))
					end
				end
				playerDetails.gladesMarked={}
			end

			--pull all the cards recorded as part of that players hand back to the floating deed deck, then it will fall into any existing cards
			for _, playerCard in pairs(playerDetails.deadDeckInventory) do
				if getObjectFromGUID(playerCard)~=nil then
					if ((gameCards[playerCard]~=nil and gameCards[playerCard].full==nil) or
						getObjectFromGUID(playerCard).getGMNotes()=="Wound") and newDeck~=nil then
						newDeck.putObject(getObjectFromGUID(playerCard))
					end
				end
			end
		end
	end
	broadcastToAll ("{en}Deed Decks reset and shuffled{it}Mazzi Gesta ripristinati e mescolati{ru}Колоды деяний собраны и перетасованы{zh-tw}功能牌区重置并洗牌{zh-cn}功能牌区重置并洗牌{ko}카드 더미를 셔플했습니다{es}Deed Decks reiniciados y barajados{fr}Deed Decks réinitialisés et mélangés{pt-br}Baralhos de Façanhas reiniciados e embaralhados{de}Deed Decks werden zurückgesetzt und neu gemischt", {1,1,0.5})

end

local function turnEndRoundPrepareTurnOrder()
    -- The round reorder is another real ownership handoff (not mergedTurnCommit).
    -- Clear the old seat before sorting changes the meaning of turnNumber.
    if resourceCardsBeforeTurnHandoff~=nil then resourceCardsBeforeTurnHandoff(nil) end
	--Work out new tactics picking order. Lower Fame chooses first; ties use the later
	--previous-round turn order (higher tactic number) first.
	table.sort(turnOrder, function(k1, k2)
		if k1.fame~=k2.fame then return k1.fame<k2.fame end
		return (k1.tactic or 0)>(k2.tactic or 0)
	end)
	gStates.turnNumber=1
	for a=1, #turnOrder, 1 do if playerDropoutInactive(a)==false then gStates.turnNumber=a break end end
	gStates.realTurn=gStates.turnNumber
	-- Planning from the previous round must not carry into the new hand deal.
	gStates.tactic4HandBonus=0
    if resourceCardsAfterTurnHandoff~=nil then resourceCardsAfterTurnHandoff(nil) end
	applyColorBarButtons()
	broadcastToAll(joinLang({"{en}It is now {it}Ora è {ru}Ходит {zh-tw}现在是{zh-cn}现在是{ko}{es}Ahora es el turno de {fr}C'est maintenant au tour de {pt-br}é agora turno de {de}Jetzt ist ", translateWord[turnOrder[gStates.turnNumber].mage], "{en}'s turn.{it}.{ru} {zh-tw}的回合{zh-cn}的回合{ko}의 차례입니다.{es}.{fr}.{pt-br}.{de} an der Reihe."}), positionToColor(gStates.turnNumber))
	gStates.tacticTwoState="notUsed"
	gStates.tacticFourState="notUsed"
	gStates.tacticSixState="notClaimed"
	gStates.timeBending="notUsed"
	gStates.endRoundCalled=false
	clearFinalTurnBoundary()
	for _, details in pairs(turnOrder) do details.endCalled=false end
	refreshCoopCompSkillWarnings()

end

local function turnEndRoundPrepareTactics()
	--Lay out tactics for removal
	safeWaitFrames("Turn",function()
		--No tactics removed Scenarios
		if gStates.darknessComing==true or gStates.discardTactics==0 or gStates.currentRound>gStates.rounds-1 then
			tacticToggle()
		else
			--Remove the player's tactic Scenarios
			gStates.tacticRemove=true
			-- A queued hand-zone refresh may have restored last round's Planning bonus.
			refreshTactic4HandBonus(false)
			local d=1
			for a=1, 6, 1 do
				for b=1, #turnOrder, 1 do
					local c=0
					if gStates.dayRound==true then c=6 end
					if turnOrder[b].tactic==a and ((turnOrder[b].mage~=gStates.positionMageKnight[5] and gStates.discardTactics==1) or gStates.discardTactics==2) then
						getObjectFromGUID(tacticCard[turnOrder[b].tactic+c]).setRotation({0.0, 180.0, 0.0})
						getObjectFromGUID(tacticCard[turnOrder[b].tactic+c]).setPosition({-12.50+(4*d), 1.5, -14.00})
						getObjectFromGUID(tacticCard[turnOrder[b].tactic+c]).lock()
						d=d+1
						break
					end
					if turnOrder[b].tactic==a and turnOrder[b].mage==gStates.positionMageKnight[5] then
						local depth=-8
						if gStates.dayRound==true then depth=-4 end
						getObjectFromGUID(tacticCard[turnOrder[b].tactic+c]).setPosition({-16.50+(4*a), depth, -14.00})
						getObjectFromGUID(tacticCard[turnOrder[b].tactic+c]).lock()
					end
				end
			end
			claimButtonRefresh()
		end
	end, 20)--long enough for dice collision on mana steal to complete

end

local function turnEndRoundDealHands()
	--shuffles, deals cards
	safeWaitTime("Turn",function()
		--shuffle and scale decks down for more room
		for a=1, #turnOrder, 1 do
			if getObjectFromGUID(deedDeckZones[turnOrder[a].seatPos])~=nil and turnOrder[a].mage~="Volkare" then
				for _, obj in pairs(getObjectFromGUID(deedDeckZones[turnOrder[a].seatPos]).getObjects()) do
					if obj.type=="Deck" then
						obj.shuffle()
						break
					end
				end
			end
		end
		--After shuffling, force Quick Witted back to the bottom of Coral's Deed Deck.
		coralSetAsideQuickWitted()

		--deal once Quick Witted is definitely back inside Coral's Deed Deck.
		safeWaitCondition("Turn",function()
			dealAllHands()
			safeWaitTime("Turn",function()
				--Records current amount of cards in deed deck
				for a=1, #turnOrder, 1 do
					turnOrder[a].deedCount=0
					for _, b in pairs(getObjectFromGUID(deedDeckZones[turnOrder[a].seatPos]).getObjects()) do
						if b.type=="Card" then turnOrder[a].deedCount=1 break end
						if b.type=="Deck" then turnOrder[a].deedCount=b.getQuantity() break end
					end
				end
				gStates.endRoundResetPending=false
				rewindTransactionFinish("End of round")
			end, 1)
		end, function() return coralQuickWittedReadyForDraw() end)
	end, 2)

end

local function turnEndRoundFinalizeImmediateState()
	--set discards count to 0
	for a, b in pairs(turnOrder) do	b.discardCount=0 end

	--Stops the button on last round
	if gStates.currentRound==gStates.rounds then broadcastToAll("{en}Final Round{it}Ultimo Round{ru}Последний Раунд{zh-tw}最终回合{zh-cn}最终回合{ko}마지막 라운드{es}Ronda Final{fr}Tour Final{pt-br}Rodada Final{de}Letzte Runde", {1,1,0.5}) end
end

function __endRound_raw(rewindReady)
	if turnEndRoundCheckpointAndInterrupts(rewindReady)==true then return end
	turnEndRoundAdvanceWorld()
	turnEndRoundReplenishMap()
	turnEndRoundRefreshOffers()
	turnEndRoundRefreshSkillsAndUnits()
	turnEndRoundResetPlayerDecks()
	turnEndRoundPrepareTurnOrder()
	turnEndRoundPrepareTactics()
	turnEndRoundDealHands()
	turnEndRoundFinalizeImmediateState()
end

function dayNight(targetDay, setupPreview)
	--With no target this remains the normal round transition. Setup can target a state directly so
	--Start at Night is visually/rules-correct before the map finishes building.
	local targetIsDay=targetDay
	if targetIsDay==nil then targetIsDay=gStates.dayRound~=true end
	if targetIsDay==true then gStates.dayRound=false else gStates.dayRound=true end
	--Swith day night board
	local tileColor={}
	if gStates.dayRound==false then
		tileColor={r=1.0, g=1.0, b=1.0}
		local nightObject={GUID.ui.nightTint, "0f95b7", "9e7de3", "ee9e66", "717bcc", "39ca3f", GUID.deck.nightWeather}
					--Day Board, 5 Weather Tokens, weather deck
		if setupPreview~=true then broadcastToAll("{en}Day has Risen{it}È Sorto il Giorno{ru}Наступает день{zh-tw}天亮了{zh-cn}天亮了{ko}아침이 밝았습니다{es}El Día ha Resucitado{fr}Le Jour s'est Levé{pt-br}A Manhã Chegou{de}Der Tag ist auferstanden", {1,1,0.5}) end
		for i=1, #nightObject, 1 do
			if getObjectFromGUID(nightObject[i])~=nil then getObjectFromGUID(nightObject[i]).setState(1) end
		end
		local ruinPugs=setupPreview~=true and {"2721c8", "3ac2d6", "3ae05e", "8ca894", "f3c6e3", "2f9a1f", "0e09cf", "a59f0b", "40fd40", "f172a4", "28cc9c", "58c5ab", "1e5666", "09a519", "21dc40"} or {}
					--Day Board, 5 Weather Tokens, weather deck
		local found=false
		for _, ruinGUID in pairs(ruinPugs) do
			local ruin=getObjectFromGUID(ruinGUID)
			if ruin~=nil and ruin.is_face_down==true then
				revealRuinAfterArrival(ruinGUID)
				found=true
			end
		end
		if found==true then broadcastToAll("{en}Ruins are revealed{it}Rovine rivelate{ru}Все руины были раскрыты{zh-tw}废墟被探索了{zh-cn}废墟被探索了{ko}유적 공개됨{es}Las Ruinas se Revelan{fr}Les Ruines sont Révélées{pt-br}Ruinas são Reveladas{de}Ruinen werden aufgedeckt", {1,1,0.5}) end
		if setupPreview~=true then
			safeWaitFrames("Turn",function()
				if getObjectFromGUID(GUID.deck.dayWeather)~=nil then getObjectFromGUID(GUID.deck.dayWeather).shuffle() end
				if getObjectFromGUID("a02b0f")~=nil then getObjectFromGUID("a02b0f").interactable=false end
			end, 5)--shuffle day weather
		end
		gStates.dayRound=true
		gStates.nightTint=false
		gStates.moveCost["forest"]=3
		gStates.moveCost["desert"]=5
		UI.setAttribute("MoveCostDeserText", "text", "{en}Deserts : 5{it}Deserti : 5{ru}Пустыни : 5{zh-tw}沙漠：5{zh-cn}沙漠：5{ko}사막 : 5{es}Desiertos : 5{fr}Déserts : 5{pt-br}Desertos : 5{de}Wüsten : 5")
		UI.setAttribute("MoveCostForesText", "text", "{en}Forests : 3{it}Foreste : 3{ru}Леса : 3{zh-tw}森林：3{zh-cn}森林：3{ko}숲 : 3{es}Bosques : 3{fr}Forêts : 3{pt-br}Florestas : 3{de}Wälder : 3")
		if setupPreview~=true then scheduleAvatarDropRefresh() end
	else
		tileColor={r=0.6, g=0.6, b=0.6}
		local dayObject={"a02b0f", GUID.bag.weather.blazingSun, GUID.bag.weather.overcast, GUID.bag.weather.snowfall, GUID.bag.weather.rain, GUID.bag.weather.thunder, GUID.deck.dayWeather}
					--Day Board, 5 Weather Tokens, weather deck
		if setupPreview~=true then broadcastToAll("{en}Night has Fallen{it}È Calata la Notte{ru}Наступает ночь{zh-tw}黑夜降临了{zh-cn}黑夜降临了{ko}밤이 되었습니다{es}La Noche ha Caído{fr}La Nuit est Tombée{pt-br}A Noite Caiu{de}Die Nacht ist hereingebrochen", {1,1,0.5}) end
		for i=1, #dayObject, 1 do
			if getObjectFromGUID(dayObject[i])~=nil then getObjectFromGUID(dayObject[i]).setState(2) end
		end
		local function configureNightBoard()
			if setupPreview~=true and getObjectFromGUID(GUID.deck.nightWeather)~=nil then getObjectFromGUID(GUID.deck.nightWeather).shuffle() end
			if getObjectFromGUID(GUID.ui.nightTint)~=nil then
				getObjectFromGUID(GUID.ui.nightTint).UI.setXmlTable({{tag="Button", attributes={id="43fa2eNightTint", active="true", onMouseDown="global/ButtonClickDown", onMouseUp="global/ButtonClickUp", onClick="global/nightTint", height="150", width="500", color="rgba(0,0,0,0.0)", position="70 -110 -6", rotation="0 0 180", scale="0.16 0.16"},
					children={	{tag="Image",  attributes={id="43fa2eNightTintImage", image="Sliced Button/Button Object Active", type="Sliced"}},
							{tag="Text",  attributes={id="43fa2eNightTintText", font="Fonts/MKCardText", fontSize="90", color="black", fontStyle="Normal", alignment="MiddleCenter", text="{en}No Tint{it}Nessuna Tinta{ru}Без оттенка{zh-tw}無色調{zh-cn}无色调{ko}색조 없음{es}Sin tinte{fr}Sans teinte{pt-br}Sem tonalidade{de}Keine Tönung"}}}}})
				getObjectFromGUID(GUID.ui.nightTint).interactable=false
			end
		end
		if setupPreview==true then configureNightBoard() else safeWaitFrames("Turn",configureNightBoard,5) end
		gStates.dayRound=false
		gStates.nightTint=true
		gStates.moveCost["forest"]=5
		gStates.moveCost["desert"]=3
		UI.setAttribute("MoveCostDeserText", "text", "{en}Deserts : 3{it}Deserti : 3{ru}Пустыни : 3{zh-tw}沙漠：3{zh-cn}沙漠：3{ko}사막 : 3{es}Desiertos : 3{fr}Déserts : 3{pt-br}Desertos : 3{de}Wüsten : 3")
		UI.setAttribute("MoveCostForesText", "text", "{en}Forests : 5{it}Foreste : 5{ru}Леса : 5{zh-tw}森林：5{zh-cn}森林：5{ko}숲 : 5{es}Bosques : 5{fr}Forêts : 5{pt-br}Florestas : 5{de}Wälder : 5")
	end

	--Make terrain tile light or dark
	for a, _ in pairs(terrainTiles) do
		local obj=getObjectFromGUID(a)
		if obj~=nil then obj.setColorTint(tileColor) end
	end
	--re tints red terrain tiles on predefined maps.
	refreshPredefinedTerrainTint()
end

function removeTactic(player, mouseButton, id)
	if mouseButton=="-1" then
		local testTactic=id:sub(1, 6)
		if id:sub(7,string.len(id))=="removeTactic5" then
			for b=1, 6, 1 do
				for _, obj in pairs(getObjectFromGUID(tacticZones[b]).getObjects()) do
					if isTacticCard(obj) then
						protectedObjectAllowScriptRemoval(obj.guid,trashCan,"End-of-round tactic removal")
						getObjectFromGUID(trashCan).putObject(obj)
						testTactic=obj.guid
						break
					end
				end
			end
		else
			local selected=getObjectFromGUID(testTactic)
			if selected~=nil then
				protectedObjectAllowScriptRemoval(testTactic,trashCan,"End-of-round tactic removal")
				getObjectFromGUID(trashCan).putObject(selected)
			end
		end
		gStates.tacticRemove=false
		safeWaitCondition("Turn",function() tacticToggle() end, function() return getObjectFromGUID(testTactic)==nil end)
	end
end


--Day Tactic 2 is fully Global-owned. The physical tactic card only hosts this XML-style button.
--Use the tactic card's actual board position to identify its owner. During tactic selection,
--turnOrder can temporarily contain duplicate tactic numbers until everybody has chosen.
local function dayTactic2Owner()
	local tactic=getObjectFromGUID(tacticCard[2])
	if tactic==nil or gStates.dayRound~=true or gStates.tacticRemove==true then return nil, nil end
	local tacticPos=tactic.getPosition()
	if tacticPos[3]>=-15 then return nil, nil end
	local seatPos=math.ceil((tacticPos[1]+78)/40)
	for a=1, #turnOrder, 1 do
		if turnOrder[a].seatPos==seatPos and turnOrder[a].tactic==2 and turnOrder[a].mage~=gStates.positionMageKnight[5] then return a, seatPos end
	end
	return nil, nil
end

function dayTactic2ButtonActivate()
	local tactic=getObjectFromGUID(tacticCard[2])
	if tactic==nil then return end
	--While the card is still in the tactic offer, leave its normal claim/remove UI alone.
	--Once it has reached its owner's board, Rethink can be available immediately even while
	--other players are still choosing tactics.
	local ownerIndex=dayTactic2Owner()
	if ownerIndex==nil then
		return
	end
	tactic.UI.setXmlTable({{}})
	safeWaitFrames("Turn",function()
		local card=getObjectFromGUID(tacticCard[2])
		local currentOwner=dayTactic2Owner()
		if card==nil or currentOwner==nil then return end
		if cardEffectIsVertical(card)==true and gStates.tacticTwoState~="Used" then
			local scale=0.32*0.6521739130434783
			local text="{en}Day Tactic 2\nClick after Card(s) have been discarded{it}Tattica Giorno 2\nPremi dopo aver scartato le carte{ru}Тактика дня 2\nЩелкните после сброса карт{zh-tw}白天战术卡2\n弃牌后单击此处{zh-cn}白天战术卡2\n弃牌后单击此处{ko}낮 전략 2\n버릴 카드를 놓고 클릭하세요.{es}Táctica del día 2\nHaz clic después de descartar carta(s){fr}Tactique de Jour 2\nCliquez après avoir défaussé la/les carte(s){pt-br}Tática do Dia 2\nClique depois de descartar a(s) carta(s){de}Tagestaktik 2\nNach dem Abwerfen der Karte(n) klicken"
			card.UI.setXmlTable({{tag="Button", attributes={id="a000a4DayTactic2Discard", onClick="global/dayTactic2Discarded", onMouseDown="global/ButtonClickDown", onMouseUp="global/ButtonClickUp", height="300", width="650", position="-317 -140 -1", rotation="0 0 180", scale=tostring(scale).." "..tostring(scale)},
				children={{tag="Image", attributes={id="a000a4DayTactic2DiscardImage", image="Sliced Button/Button Object Active", type="Sliced"}},
					{tag="HorizontalLayout", attributes={padding="20 20 20 20"}, children={{tag="Text", attributes={id="a000a4DayTactic2DiscardText", font="Fonts/MKCardText", fontSize="65", fontStyle="Normal", alignment="MiddleCenter", resizeTextForBestFit="true", resizeTextMaxSize="65", text=text}}}}}}})
		end
	end, 10)
end

local function dayTactic2SetUsed()
	if gStates.tacticTwoState=="Used" then return end
	gStates.tacticTwoState="Used"
	local tactic=getObjectFromGUID(tacticCard[2])
	if tactic~=nil and tactic.is_face_down==false then tactic.flip() end
	dayTactic2ButtonActivate()
end

--Rethink is only available before its owner has played a card. This is deliberately based on
--the tactic owner's play area, not the active turn, so the tactic can be used during another
--player's turn.
function dayTactic2ExpireIfCardPlayed(seatPos)
	if gStates.tacticTwoState=="Used" then return end
	local ownerIndex, ownerSeat=dayTactic2Owner()
	if ownerIndex==nil or ownerSeat~=seatPos then return end
	local cardCount=cachedPlayAreaCounts(ownerSeat)
	if cardCount<1 then return end
	dayTactic2SetUsed()
end

--Give replacement cards for Day Tactic 2, then shuffle the discarded cards back into the Deed Deck.
dayTactic2Discarded=function(player, mouseButton, id)
	if mouseButton~="-1" or player==nil or player.color=="Grey" then return end
	local tactic=getObjectFromGUID(tacticCard[2])
	if tactic==nil or cardEffectIsVertical(tactic)==false then return end
	if gStates.tacticTwoState=="Used" then dayTactic2ButtonActivate() return end
	local playerColor=player.color
	local playerPosition=math.ceil((tactic.getPosition()[1]+78)/40)
	if Player[playerColor]~=nil and Player[playerColor].seated==true and playerColor~="Black" and Player[playerColor].getHandTransform()~=nil then playerPosition=math.ceil((Player[playerColor].getHandTransform().position[1]+97.59)/40) end
	local tacticPosition=math.ceil((tactic.getPosition()[1]+78)/40)
	if playerPosition~=tacticPosition then broadcastToAll("{en}That’s not for you to decide.{it}Non spetta a te decidere.{ru}Это решаете не вы.{zh-tw}這不是由你決定的。{zh-cn}这不是由你决定的。{ko}당신이 결정할 일이 아닙니다.{es}Eso no te corresponde decidirlo.{fr}Ce n’est pas à vous de décider.{pt-br}Isso não cabe a você decidir.{de}Das entscheidest nicht du.", warningColor) return end
	local playerIndex=nil
	local playerMage=nil
	for a, details in pairs(turnOrder) do if details.seatPos==playerPosition then playerIndex=a playerMage=details.mage break end end
	if playerIndex==nil or turnOrder[playerIndex].tactic~=2 then return end

	--Clean that player's play area in case cards were discarded there instead of directly onto the discard pile.
	local cardDestination=nil
	local waitTime=0
	for _, playAreaObj in pairs(getObjectFromGUID(playerPlayAreas[playerPosition]).getObjects()) do
		if playAreaObj.tag=="Card" then
			local found=false
			for _, bannerGUID in pairs(bannerGUIDs) do if playAreaObj.guid==bannerGUID then found=true break end end
			if isQuestCardObject(playAreaObj) then found=true end
			if found==false then
				waitTime=1
				if cardDestination==nil then
					playAreaObj.setRotation({0,180,0})
					playAreaObj.setPosition({(playerPosition*40)-110.32, 1.12, -43.20})
					cardDestination=playAreaObj
				else
					playAreaObj.setPosition({playAreaObj.getPosition()[1], 1.9, playAreaObj.getPosition()[3]})
					cardDestination=cardDestination.putObject(playAreaObj)
				end
			end
		end
	end

	safeWaitTime("Turn",function()
		local discards=nil
		for _, possibleDiscards in pairs(getObjectFromGUID(deedDeckDiscardZones[playerPosition]).getObjects()) do
			if possibleDiscards.tag=="Deck" or possibleDiscards.tag=="Card" then discards=possibleDiscards break end
		end
		if discards==nil then return end
		local drawCount=discards.tag=="Deck" and discards.getQuantity() or 1
		if drawCount>3 then broadcastToAll("{en}You have discarded too many cards.{it}Hai scartato troppe carte.{ru}Вы сбросили слишком много карт.{zh-tw}你棄掉了太多牌。{zh-cn}你弃掉了太多牌。{ko}카드를 너무 많이 버렸습니다.{es}Has descartado demasiadas cartas.{fr}Vous avez défaussé trop de cartes.{pt-br}Você descartou cartas demais.{de}Du hast zu viele Karten abgeworfen.", warningColor) return end
		--The use is committed once a valid discard pile has been found. Remove the button now
		--rather than leaving a second click available while the replacement draws are resolving.
		dayTactic2SetUsed()

		local function finishDayTactic2()
			local deedDeck=nil
			for _, possibleDeck in pairs(getObjectFromGUID(deedDeckZones[playerPosition]).getObjects()) do if possibleDeck.tag=="Deck" or possibleDeck.tag=="Card" then deedDeck=possibleDeck break end end
			if deedDeck~=nil then
				safeWaitTime("Turn",function()
					if deedDeck~=nil and discards~=nil then deedDeck.putObject(discards) end
					safeWaitTime("Turn",function()
						local currentDeck=nil
						for _, possibleDeck in pairs(getObjectFromGUID(deedDeckZones[playerPosition]).getObjects()) do if possibleDeck.tag=="Deck" then currentDeck=possibleDeck break end end
						if currentDeck~=nil then currentDeck.shuffle() end
						if playerMage=="Coral" then safeWaitTime("Turn",function() coralSetAsideQuickWitted() end, 0.5) end
					end, 1)
				end, 0.5)
			else
				local deckPos=getObjectFromGUID(deedDeckZones[playerPosition]).getPosition()
				discards.setRotation({0,180,180})
				discards.setPosition({deckPos[1],1.5,deckPos[3]})
				safeWaitTime("Turn",function()
					if discards~=nil and discards.tag=="Deck" then discards.shuffle() end
					if playerMage=="Coral" then safeWaitTime("Turn",function() coralSetAsideQuickWitted() end, 0.5) end
				end, 1)
			end
			mainUIUpdate("Day Tactic 2 Used")
		end

		if playerMage=="Coral" then
			coralExternalQuickWittedDraw({seatPos=playerPosition, count=drawCount, sourceId="DrawOne"})
			safeWaitCondition("Turn",function() safeWaitTime("Turn",finishDayTactic2, 0.5) end, function() return coralExternalDrawPending({seatPos=playerPosition})~=true end)
		else
			local deedDeck=nil
			for _, possibleDeck in pairs(getObjectFromGUID(deedDeckZones[playerPosition]).getObjects()) do if possibleDeck.tag=="Deck" or possibleDeck.tag=="Card" then deedDeck=possibleDeck break end end
			if deedDeck~=nil then
				if deedDeck.tag=="Deck" then for a=1, drawCount, 1 do deedDeck.takeObject({position={(playerPosition*40)-100-(a*0.2), 4.59, -47.55}, rotation={0,180,0}}) end
				elseif drawCount>0 then deedDeck.setPositionSmooth({(playerPosition*40)-100, 4.59, -47.55},false,false) deedDeck.setRotationSmooth({0,180,0},false,false) end
			end
			safeWaitTime("Turn",finishDayTactic2, 0.5)
		end
	end, waitTime)
end

function nightTactic2(player, mouseButton, id)
	if mouseButton~="-1" then return end
	local seatPos=tonumber(id:sub(14,14))
	if seatPos==nil or legalPlayerCheck(player.color, seatPos)~=true then return end
	for a=1, #turnOrder, 1 do
		if turnOrder[a].seatPos==seatPos then
			--The UI only offers Long Night while this owner's Deed deck is empty, but revalidate here
			--as well so a stale button or delayed click cannot consume the tactic illegally.
			if turnOrder[a].tactic~=2 or gStates.dayRound~=false or gStates.tacticTwoState=="Used" or turnOrder[a].mage==gStates.positionMageKnight[5] then return end
			if readDeedPileCardCount(seatPos)>0 then
				mainUIUpdate("Night Tactic 2 unavailable")
				return
			end

			local discardZone=getObjectFromGUID(deedDeckDiscardZones[seatPos])
			local discards=nil
			if discardZone~=nil then
				for _, obj in pairs(discardZone.getObjects()) do
					if obj.type=="Deck" or obj.type=="Card" then discards=obj break end
				end
			end
			if discards==nil then
				safeBroadcastToColor("{en}Night Tactic 2: there are no discarded Deed cards to return.{it}Tattica Notte 2: nessuna carta Gesta scartata da recuperare.{ru}Ночная тактика 2: нет сброшенных карт Действий для возврата.{zh-tw}夜間戰術 2：沒有可放回的已棄行動牌。{zh-cn}夜间战术 2：没有可放回的已弃行动牌。{ko}야간 전술 2: 되돌릴 버린 행동 카드가 없습니다.{es}Táctica Nocturna 2: no hay cartas de Acción descartadas para devolver.{fr}Tactique Nocturne 2 : aucune carte Action défaussée ne peut être remise.{pt-br}Tática Noturna 2: não há cartas de Ação descartadas para devolver.{de}Nachttaktik 2: Es gibt keine abgeworfenen Aktionskarten zum Zurücklegen.",player.color,warningColor)
				return
			end

			--Consume the UI state before the animated resolver begins. This prevents a second click while
			--the three cards are visibly travelling back to the Deed deck.
			gStates.tacticTwoState="Used"
			mainUIUpdate("Night Tactic 2 Resolving")
			nightTacticTwoResolve(a,function(returned)
				if returned<1 then
					gStates.tacticTwoState="notUsed"
					mainUIUpdate("Night Tactic 2 Unused")
					return
				end
				broadcastToAll(joinLang({translateWord[turnOrder[a].mage], "{en} used Tactic 2 to return up to 3 random discards to their Deed Deck.{it} ha usato la Tattica 2 per rimettere fino a 3 scarti casuali nel mazzo Gesta.{ru} использует Тактику 2, чтобы вернуть до 3 случайных карт из сброса в Колоду деяний.{zh-tw}使用戰術 2，將最多 3 張隨機棄牌放回行動牌庫。{zh-cn}使用战术 2，将最多 3 张随机弃牌放回行动牌库。{ko}: 전술 2를 사용해 무작위 버린 카드 최대 3장을 행동 덱으로 되돌립니다.{es} usó la Táctica 2 para devolver hasta 3 descartes aleatorios a su mazo de Acciones.{fr} utilise la Tactique 2 pour remettre jusqu’à 3 cartes défaussées aléatoires dans son paquet Action.{pt-br} usou a Tática 2 para devolver até 3 descartes aleatórios ao Baralho de Ações.{de} verwendet Taktik 2, um bis zu 3 zufällige Abwürfe in das Aktionsdeck zurückzulegen."}), positionToColor(a))
				mainUIUpdate("Night Tactic 2 Used")
			end)
			break
		end
	end
end

function nightTactic4(player, mouseButton, id)
	if mouseButton=="-1" then
		local playerPosition=tonumber(id:sub(14,14))
		if legalPlayerCheck(player.color, playerPosition)==true then
			for a=1, #turnOrder, 1 do
				if turnOrder[a].seatPos==playerPosition then
					--find positions deed deck
					local deedDeck=nil
					for b, possibleDeck in pairs(getObjectFromGUID(deedDeckZones[playerPosition]).getObjects()) do
						if possibleDeck.type=="Deck" or possibleDeck.type=="Card" then deedDeck=possibleDeck break end
					end
					--Shuffle Deed Deck
					if deedDeck~=nil then
						--Record the redraw amount before Quick Witted is temporarily removed/reinserted.
						local deckQuantity=deedDeck.type=="Deck" and deedDeck.getQuantity() or 1
						local redrawCount=math.max(0, deckQuantity-turnOrder[a].deedCount)
						deedDeck.shuffle()
						if turnOrder[a].mage=="Coral" then scheduleCoralQuickWittedBottom(5) end
						safeWaitTime("Turn",function()
							--Run one redraw request for the full amount. For Coral this opens the Quick Witted choice
							--with the correct remaining count and keeps the Draw Full button available.
							if redrawCount>0 then coralTactic4Draw(a, redrawCount) end
							--flip Tactic face down
							if getObjectFromGUID(tacticCard[10]).is_face_down==false then getObjectFromGUID(tacticCard[10]).flip() end
							--Update states and buttons
							gStates.tacticFourState="Used"
							broadcastToAll(joinLang({translateWord[turnOrder[a].mage], "{en} used Tactic 4 to redraw hand{it} ha usato la Tattica 4 per ripescare la mano.{ru} использует Тактику 4 для добора{zh-tw}使用战术4重抽手牌{zh-cn}使用战术4重抽手牌{ko}: 전략 카드 4 사용. 카드를 다시 뽑습니다. {es} usé la Táctica 4 para volver a dibujar la mano{fr} utilisé Tactic 4 pour redessiner la main{pt-br} usou a Tática 4 para re-comprar mão.{de} taktik 4 verwendet, um die Hand neu zu ziehen"}), positionToColor(a))
							mainUIUpdate("night Tactic 4 Used")
						end, 1)
					end
				end
			end
		end
	end
end

--A small non-interactive counter lives on Sparing Power while cards are stored beneath it.
function nightTactic6StoredCountNoop() end

function refreshNightTactic6StoredCount()
	local tactic=getObjectFromGUID(tacticCard[12])
	if tactic==nil then return end
	local count=#(gStates.powerStored or {})
	local counterIndex=nil
	local counterLabel=nil
	for _, button in pairs(tactic.getButtons() or {}) do
		if button.click_function=="nightTactic6StoredCountNoop" then
			counterIndex=button.index
			counterLabel=button.label
			break
		end
	end
	if count<1 then
		if counterIndex~=nil then tactic.removeButton(counterIndex) end
		return
	end
	if counterIndex~=nil then
		if tostring(counterLabel)~=tostring(count) then tactic.editButton({index=counterIndex,label=tostring(count)}) end
	else
		tactic.createButton({
			click_function="nightTactic6StoredCountNoop",
			function_owner=Global,
			label=tostring(count),
			position={0.82,0.30,-1.18},
			rotation={0,0,0},
			width=0,
			height=0,
			font_size=220,
			font_color={1,1,1,1}
		})
	end
end

--Claim Night Tactic 6 cards from the GUIDs recorded when they were stored. Stored cards may
--be loose or may have merged into a Deck, so resolve one GUID at a time and reacquire its container.
--Normal claims use the same smooth hand destination/animation as drawUpTo(); end-of-round recovery
--can still provide a direct destination override for cleanup.
claimNightTactic6StoredCards=function(seatPos, callback, destinationOverride)
	local storedGUIDs={}
	for _, stored in ipairs(gStates.powerStored or {}) do
		if stored.guid~=nil then storedGUIDs[#storedGUIDs+1]=stored.guid end
	end
	local drawToHand=destinationOverride==nil
	local destination=destinationOverride
	local failed={}
	local function cardDestination(index)
		if drawToHand==true then return deedHandDrawPosition(seatPos,index) end
		return {destination[1]+((index-1)*0.15), destination[2], destination[3]}
	end
	--Each extraction can collapse or replace the Deck object that contained the remaining stored
	--cards. Resolve the live container again for every GUID instead of retaining stale Deck handles.
	local function findStoredContainer(guid)
		for _, object in pairs(getObjects()) do
			if object.type=="Deck" then
				for _, cardData in pairs(object.getObjects()) do
					if cardData.guid==guid then return object end
				end
			end
		end
		return nil
	end
	local function moveCard(card, index)
		if drawToHand==true then
			animateDeedCardToHand(card,seatPos,index)
		else
			local target=cardDestination(index)
			card.setPosition(target)
			card.setRotation({0, 180, 0})
		end
	end
	local function resolve(index)
		if index>#storedGUIDs then if callback~=nil then callback(failed) end return end
		local guid=storedGUIDs[index]
		local card=getObjectFromGUID(guid)
		if card~=nil and card.type=="Card" then
			moveCard(card, index)
			safeWaitFrames("Turn",function() resolve(index+1) end, 1)
			return
		end

		local container=findStoredContainer(guid)
		if container~=nil then
			local taken=safeTakeObject("Turn",container,{guid=guid, position=cardDestination(index), rotation={0,180,0}, smooth=drawToHand, callback_function=function(takenCard)
				moveCard(takenCard, index)
				safeWaitFrames("Turn",function() resolve(index+1) end, 1)
			end})
			if taken~=nil then return end
		end
		--A failed extraction must not strand the recursive resolver forever.
		failed[#failed+1]=guid
		safeWaitFrames("Turn",function() resolve(index+1) end,1)
	end
	resolve(1)
end

function nightTactic6(player, mouseButton, id)
	if mouseButton=="-1" then
		if legalPlayerCheck(player.color, tonumber(id:sub(18,18)))==true then
			if id:sub(1,17)=="NightTactic6Store" then
				local tactic=getObjectFromGUID(tacticCard[12])
				local seatPos=tonumber(id:sub(18,18)) or math.ceil((tactic.getPosition()[1]+78)/40)
				local playerIndex=nil
				for a, details in pairs(turnOrder) do if details.seatPos==seatPos then playerIndex=a break end end
				if playerIndex==nil then return end

				local function storeTopCard()
					local deedZone=getObjectFromGUID(deedDeckZones[seatPos])
					if deedZone==nil then return end
					local drawn=nil
					for _, deedZoneObj in pairs(deedZone.getObjects()) do
						if deedZoneObj.type=="Card" then
							--Quick Witted is set aside, so skip it and keep looking for a normal Deed card.
							if not (turnOrder[playerIndex].mage=="Coral" and deedZoneObj.guid==GUID.card.quickWitted) then
								deedZoneObj.setPositionSmooth({tactic.getPosition()[1], 1.2, tactic.getPosition()[3]})
								deedZoneObj.setRotation({0, 180, 180})
								drawn=deedZoneObj
								break
							end
						end
						if deedZoneObj.type=="Deck" then
							local normalCards=deedZoneObj.getQuantity()
							if turnOrder[playerIndex].mage=="Coral" then
								for _, cardData in pairs(deedZoneObj.getObjects()) do if cardData.guid==GUID.card.quickWitted then normalCards=normalCards-1 break end end
							end
							if normalCards>0 then
								drawn=deedZoneObj.takeObject({position={tactic.getPosition()[1], 1.2, tactic.getPosition()[3]}, rotation={0, 180, 180}})
								break
							end
						end
					end
					if drawn==nil then
						if turnOrder[playerIndex].mage=="Coral" then broadcastToAll("{en}Night Tactic 6: Coral has no normal Deed card available to store.{it}Tattica Notte 6: Coral non ha carte Gesta normali da conservare.{ru}Ночная тактика 6: у Coral нет обычной карты Действия, которую можно сохранить.{zh-tw}夜間戰術 6：Coral 沒有可儲存的一般行動牌。{zh-cn}夜间战术 6：Coral 没有可储存的一般行动牌。{ko}야간 전술 6: Coral에게 저장할 수 있는 일반 행동 카드가 없습니다.{es}Táctica Nocturna 6: Coral no tiene ninguna carta de Acción normal disponible para guardar.{fr}Tactique Nocturne 6 : Coral n’a aucune carte Action normale à conserver.{pt-br}Tática Noturna 6: Coral não tem nenhuma carta de Ação normal disponível para guardar.{de}Nachttaktik 6: Coral hat keine normale Aktionskarte zum Speichern.", positionToColor(playerIndex)) end
						return
					end

					--The stored card is no longer in the Deed deck and will later be claimed to hand.
					turnOrder[playerIndex].deedCount=math.max(0,(turnOrder[playerIndex].deedCount or 0)-1)
					gStates.powerStored[#gStates.powerStored+1]={guid=drawn.guid, seatPos=seatPos}
					gStates.tacticSixState="Stored"
					refreshNightTactic6StoredCount()
					scheduleDeedPileDescriptionRefresh(seatPos, "deed")
					mainUIUpdate("Night Tactic 6 Stored")
				end

				--Wait for Quick Witted to be physically back inside Coral's Deed Deck before taking the
				--top normal card. A fixed frame delay can race a slow host or a moving/collapsing Deck.
				if turnOrder[playerIndex].mage=="Coral" then
					coralSetAsideQuickWitted()
					safeWaitCondition("Turn",storeTopCard,function() return coralQuickWittedReadyForDraw()==true end,5,function()
						log("Night Tactic 6 could not store a card because Coral's Quick Witted did not return to the Deed Deck.")
					end)
				else
					storeTopCard()
				end
				tactic.setPositionSmooth({tactic.getPosition()[1], 4, tactic.getPosition()[3]},false,false)
			end
			if id:sub(1,17)=="NightTactic6Claim" then
				local seatPos=tonumber(id:sub(18,18))
				if seatPos==nil or gStates.tacticSixState=="Claiming" then return end
				gStates.tacticSixState="Claiming"
				claimNightTactic6StoredCards(seatPos, function(failed)
					if #failed>0 then
						gStates.tacticSixState="notClaimed"
						broadcastToAll(joinLang({"{en}Night Tactic 6 could not find {it}La Tattica Notte 6 non ha trovato {ru}Ночная тактика 6 не смогла найти {zh-tw}夜間戰術 6 找不到 {zh-cn}夜间战术 6 找不到 {ko}야간 전술 6에서 저장한 카드 {es}Táctica Nocturna 6 no pudo encontrar {fr}Tactique Nocturne 6 n’a pas pu retrouver {pt-br}Tática Noturna 6 não conseguiu encontrar {de}Nachttaktik 6 konnte ",tostring(#failed),"{en} stored card(s).{it} carte conservate.{ru} сохранённых карт(ы).{zh-tw} 張已儲存的牌。{zh-cn} 张已储存的牌。{ko}장을 찾지 못했습니다.{es} carta(s) guardada(s).{fr} carte(s) conservée(s).{pt-br} carta(s) guardada(s).{de} gespeicherte Karte(n) nicht finden."}), warningColor)
						outOfTurnUIStateKey=nil
						mainUIUpdate("Night Tactic 6 Claim Failed")
						return
					end
					--Only finish the tactic after every recorded stored card has actually been returned.
					gStates.powerStored={}
					refreshNightTactic6StoredCount()
					local tactic=getObjectFromGUID(tacticCard[12])
					if tactic~=nil and tactic.is_face_down==false then tactic.flip() end
					gStates.tacticSixState="Used"
					scheduleDeedPileDescriptionRefresh(seatPos, "deed")
					outOfTurnUIStateKey=nil
					mainUIUpdate("Night Tactic 6 Claimed")
				end)
			end
		end
	end
end

--Motivation Skill Usage. To run via script-motivation({color="Black"}, -1, skillGUID.."xxxxxxxxxxx"..PlayerPos)

local tactic4HandBonusPause=nil
function refreshTactic4HandBonus(updateUI)
	if gStates==nil or gStates.turnNumber==nil or turnOrder[gStates.turnNumber]==nil then return false end
	local playerData=turnOrder[gStates.turnNumber]
	local bonus=0
	if playerData.tactic==4 and gStates.dayRound==true and gStates.tacticShown==false and gStates.tacticRemove~=true and playerData.seatPos~=nil and playerData.seatPos<5 then
		local handZone=getObjectFromGUID(handZones[playerData.seatPos])
		if handZone~=nil then
			local cardsInHand=0
			for _, obj in pairs(handZone.getObjects()) do
				if obj.type=="Card" then
					cardsInHand=cardsInHand+1
					if cardsInHand>=2 then bonus=1 break end
				end
			end
		end
	end
	local changed=gStates.tactic4HandBonus~=bonus
	gStates.tactic4HandBonus=bonus
	if changed==true and updateUI==true and gStates.firstStarted==true then mainUIUpdate("Tactic 4 Hand Bonus Changed") end
	return changed
end
function scheduleTactic4HandBonusRefresh()
	if tactic4HandBonusPause~=nil then Wait.stop(tactic4HandBonusPause) end
	tactic4HandBonusPause=safeWaitTime("Turn",function()
		tactic4HandBonusPause=nil
		refreshTactic4HandBonus(true)
	end, 0.05)
end

--Add a row of buttons to allow changing of hand color

-- Preserve the public raw callback boundary while making the Fame/Reputation coordination explicit.
function __endTurn_raw(player, mouseButton, id, rewindReady)
	return fameReputationEndTurnRaw(player, mouseButton, id, rewindReady)
end

-- Public UI callback ownership: publish protected TTS/XML entry points from the module that implements them.
publishPublicUICallbacks({
	extraTurnButton=extraTurnButton,
	extraTurnChoice=extraTurnChoice,
	nightTactic2=nightTactic2,
	nightTactic4=nightTactic4,
	nightTactic6=nightTactic6,
	removeTactic=removeTactic,
	togglePlayerDropoutRequest=togglePlayerDropoutRequest,
	dayTactic2Discarded=dayTactic2Discarded,
	nightTactic6StoredCountNoop=nightTactic6StoredCountNoop
})
